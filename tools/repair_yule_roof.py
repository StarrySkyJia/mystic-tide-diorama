"""Locally close the authored front-gable gap in the Yule Hearth backdrop.

Run with Blender, for example:
  blender -b --python tools/repair_yule_roof.py

The final asset is never overwritten. Existing vertices, normals and UVs are not
edited: the repair is a separate, closed mesh exported beside the original.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import shutil
import struct
import sys
from collections import defaultdict

import bpy
import bmesh
from mathutils import Vector


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_INPUT = os.path.join(ROOT, "assets", "yule_hearth", "models", "yule_backdrop_pixel.glb")
DEFAULT_SOURCE = os.path.join(ROOT, "source", "yule_hearth_pixel.blend")
DEFAULT_OUTPUT = os.path.join(ROOT, "tools_out", "yule_roof_repair", "yule_backdrop_pixel_roof_repair.glb")
DEFAULT_REPORT = os.path.join(ROOT, "tools_out", "yule_roof_repair", "repair_report.json")
DEFAULT_BACKUP_DIR = os.path.join(ROOT, "tools_out", "yule_roof_repair", "backups")

# Measured on Yule_Backdrop in Blender Z-up coordinates. These guards prevent
# running this asset-specific patch on a different silhouette or optimization.
EXPECTED_SNOW_MIN = Vector((-0.3133854, 0.0266244, 0.605276))
EXPECTED_SNOW_MAX = Vector((-0.0412799, 0.3456278, 0.7440156))
EXPECTED_SNOW_TRIS = 452
EXPECTED_ORIGINAL_TRIS = 26516
FRONT_Y = 0.053492989
BASE_Z = 0.604787469
TOP_TUCK = 0.0025
THICKNESS = 0.004


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", default=DEFAULT_INPUT)
    parser.add_argument("--source-blend", default=DEFAULT_SOURCE)
    parser.add_argument("--output", default=DEFAULT_OUTPUT)
    parser.add_argument("--report", default=DEFAULT_REPORT)
    parser.add_argument("--backup-dir", default=DEFAULT_BACKUP_DIR)
    parser.add_argument("--apply-input", action="store_true", help="Explicitly replace the actual runtime GLB after backup")
    parser.add_argument("--apply-source-blend", action="store_true", help="Explicitly add the patch to the editable source after backup")
    return parser.parse_args(argv)


def bounds(vertices):
    return (
        Vector(tuple(min(v[i] for v in vertices) for i in range(3))),
        Vector(tuple(max(v[i] for v in vertices) for i in range(3))),
    )


def close_vec(a, b, tolerance=2e-5):
    return all(abs(a[i] - b[i]) <= tolerance for i in range(3))


def extract_measurements(source_path):
    """Read the exact snow-eave contour and an existing wooden-wall UV island."""
    bpy.ops.wm.open_mainfile(filepath=source_path)
    obj = bpy.data.objects.get("Yule_Backdrop")
    if obj is None or obj.type != "MESH":
        raise RuntimeError("Yule_Backdrop mesh was not found in the editable source")
    world = obj.matrix_world.copy()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    bm.normal_update()
    original_boundary_edges = sum(edge.is_boundary for edge in bm.edges)
    original_triangles = sum(len(face.verts) - 2 for face in bm.faces)
    if original_triangles != EXPECTED_ORIGINAL_TRIS:
        raise RuntimeError(f"Unexpected source triangle count: {original_triangles}")

    parent = list(range(len(bm.verts)))

    def find(index):
        while parent[index] != index:
            parent[index] = parent[parent[index]]
            index = parent[index]
        return index

    for edge in bm.edges:
        a, b = (find(v.index) for v in edge.verts)
        if a != b:
            parent[b] = a
    components = defaultdict(list)
    for face in bm.faces:
        components[min(find(v.index) for v in face.verts)].append(face)

    snow = None
    for faces in components.values():
        if len(faces) != EXPECTED_SNOW_TRIS:
            continue
        vertices = {v for face in faces for v in face.verts}
        minimum, maximum = bounds([world @ v.co for v in vertices])
        if close_vec(minimum, EXPECTED_SNOW_MIN) and close_vec(maximum, EXPECTED_SNOW_MAX):
            snow = faces
            break
    if snow is None:
        raise RuntimeError("The expected tall-house snow cap could not be identified safely")

    # The only front eave chain in this Y band has 13 vertices and 12 edges.
    front_edges = []
    for face in snow:
        for edge in face.edges:
            if not edge.is_boundary:
                continue
            a, b = (world @ v.co for v in edge.verts)
            if all(
                -0.271 <= p.x <= -0.088
                and 0.047 <= p.y <= 0.051
                and 0.608 <= p.z <= 0.713
                for p in (a, b)
            ):
                front_edges.append(edge)
    contour_set = {v for edge in front_edges for v in edge.verts}
    contour = sorted((world @ v.co for v in contour_set), key=lambda p: p.x)
    if len(front_edges) != 12 or len(contour) != 13:
        raise RuntimeError(
            f"Unexpected front eave topology: {len(front_edges)} edges / {len(contour)} vertices"
        )
    if any(contour[i + 1].x <= contour[i].x for i in range(len(contour) - 1)):
        raise RuntimeError("Front eave contour is not a single X-monotone chain")
    if abs(contour[0].x + 0.260625303) > 2e-5 or abs(contour[-1].x + 0.097948216) > 2e-5:
        raise RuntimeError("Front eave endpoints do not match the diagnosed asset")

    # Reuse only the existing rear wooden-gable UV island. Both triangles are
    # on the rear wall plane Y=0.316805 and share the atlas material.
    uv_layer = bm.loops.layers.uv.active
    if uv_layer is None:
        raise RuntimeError("Source UV layer is missing")
    rear_uvs = []
    rear_faces = 0
    for face in bm.faces:
        normal = world.to_3x3() @ face.normal
        points = [world @ v.co for v in face.verts]
        if normal.y < 0.999 or any(abs(p.y - 0.31680514) > 2e-5 for p in points):
            continue
        minimum, maximum = bounds(points)
        if (
            close_vec(minimum, Vector((-0.26893014, 0.31680512, 0.55446988)), 3e-5)
            and close_vec(maximum, Vector((-0.10723009, 0.31680516, 0.62090856)), 3e-5)
        ):
            rear_faces += 1
            rear_uvs.extend(tuple(loop[uv_layer].uv) for loop in face.loops)
    if rear_faces != 2 or not rear_uvs:
        raise RuntimeError(f"Expected two rear gable triangles for UV reuse, found {rear_faces}")
    uv_min = [min(uv[i] for uv in rear_uvs) for i in range(2)]
    uv_max = [max(uv[i] for uv in rear_uvs) for i in range(2)]
    result = {
        "contour": [list(p) for p in contour],
        "rear_uv_min": uv_min,
        "rear_uv_max": uv_max,
        "source_original_triangles": original_triangles,
        "source_original_boundary_edges": original_boundary_edges,
        "source_snow_triangles": len(snow),
    }
    bm.free()
    return result


def build_patch(measurements):
    """Create one closed prism; no operator touches the original mesh."""
    contour = [Vector(p) for p in measurements["contour"]]
    left, right = contour[0], contour[-1]
    # Front winding gives normal -Y. The top is tucked 2.5 mm behind the snow.
    front = [Vector((left.x, FRONT_Y, BASE_Z)), Vector((right.x, FRONT_Y, BASE_Z))]
    front.extend(Vector((p.x, FRONT_Y, p.z + TOP_TUCK)) for p in reversed(contour))
    count = len(front)
    vertices = front + [p + Vector((0, THICKNESS, 0)) for p in front]
    faces = [list(range(count)), list(reversed(range(count, 2 * count)))]
    for i in range(count):
        j = (i + 1) % count
        faces.append([j, i, i + count, j + count])

    mesh = bpy.data.meshes.new("Yule_RoofRepair_FrontGable_Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    if mesh.polygons[0].normal.y > -0.999 or mesh.polygons[1].normal.y < 0.999:
        raise RuntimeError("Local patch winding validation failed")

    uv_layer = mesh.uv_layers.new(name="UVMap")
    rear_min = measurements["rear_uv_min"]
    rear_max = measurements["rear_uv_max"]
    span = [rear_max[i] - rear_min[i] for i in range(2)]
    if min(span) <= 0:
        raise RuntimeError("Degenerate source UV island")
    # Stay 2% inside the source island to avoid atlas-edge bleeding.
    uv_lo = [rear_min[i] + span[i] * 0.02 for i in range(2)]
    uv_hi = [rear_max[i] - span[i] * 0.02 for i in range(2)]
    uv_span = [uv_hi[i] - uv_lo[i] for i in range(2)]
    min_x, max_x = left.x, right.x
    min_z = BASE_Z
    max_z = max(p.z + TOP_TUCK for p in front)

    def front_uv(co):
        tx = (co.x - min_x) / (max_x - min_x)
        tz = (co.z - min_z) / (max_z - min_z)
        # Match the rear gable's U direction and use its existing wood colors.
        return (uv_hi[0] - tx * uv_span[0], uv_lo[1] + tz * uv_span[1])

    for poly in mesh.polygons:
        if poly.index < 2:
            for loop_index in poly.loop_indices:
                co = mesh.vertices[mesh.loops[loop_index].vertex_index].co
                uv_layer.data[loop_index].uv = front_uv(co)
        else:
            # Each thickness face receives a small, non-degenerate wood UV quad.
            ids = [mesh.loops[li].vertex_index for li in poly.loop_indices]
            a, b = ids[0] % count, ids[1] % count
            edge_mid = (vertices[a] + vertices[b]) * 0.5
            for loop_index in poly.loop_indices:
                vid = mesh.loops[loop_index].vertex_index
                front_id = vid % count
                t = 1.0 - ((vertices[front_id] - vertices[a]).length / max((vertices[b] - vertices[a]).length, 1e-9))
                depth = 1.0 if vid >= count else 0.0
                uv_layer.data[loop_index].uv = (
                    uv_lo[0] + uv_span[0] * (0.25 + 0.25 * t),
                    uv_lo[1] + uv_span[1] * (0.25 + 0.25 * depth),
                )
        poly.use_smooth = False

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.normal_update()  # Computes normals for the new mesh only; no re-winding.
    patch_boundary_edges = sum(edge.is_boundary for edge in bm.edges)
    patch_nonmanifold_edges = sum(not edge.is_manifold for edge in bm.edges)
    patch_triangles = sum(len(face.verts) - 2 for face in bm.faces)
    signed_volume = bm.calc_volume(signed=True)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    if patch_boundary_edges != 0 or patch_nonmanifold_edges != 0 or signed_volume <= 0:
        raise RuntimeError(
            f"Patch is not a closed outward solid: boundary={patch_boundary_edges}, "
            f"nonmanifold={patch_nonmanifold_edges}, signed_volume={signed_volume}"
        )

    repair = bpy.data.objects.new("Yule_RoofRepair_FrontGable", mesh)
    bpy.context.scene.collection.objects.link(repair)
    return repair, {
        "vertices_before_export_split": len(vertices),
        "triangles": patch_triangles,
        "open_boundary_edges": patch_boundary_edges,
        "nonmanifold_edges": patch_nonmanifold_edges,
        "signed_volume_blender_units3": signed_volume,
        "front_y": FRONT_Y,
        "back_y": FRONT_Y + THICKNESS,
        "base_z": BASE_Z,
        "top_tuck": TOP_TUCK,
        "uv_min_rear_source": rear_min,
        "uv_max_rear_source": rear_max,
        "bbox_min": list(bounds(vertices)[0]),
        "bbox_max": list(bounds(vertices)[1]),
    }


def read_glb(path):
    data = open(path, "rb").read()
    magic, version, total_length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or total_length != len(data):
        raise RuntimeError(f"Invalid GLB: {path}")
    offset = 12
    document = None
    binary = None
    while offset < len(data):
        chunk_length, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        chunk = data[offset:offset + chunk_length]
        offset += chunk_length
        if chunk_type == 0x4E4F534A:
            document = json.loads(chunk.decode("utf-8"))
        elif chunk_type == 0x004E4942:
            binary = chunk
    if document is None or binary is None:
        raise RuntimeError(f"GLB is missing JSON or BIN: {path}")
    return document, binary


def write_glb(path, document, binary):
    json_bytes = json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    json_bytes += b" " * ((-len(json_bytes)) % 4)
    binary = bytes(binary) + b"\0" * ((-len(binary)) % 4)
    total_length = 12 + 8 + len(json_bytes) + 8 + len(binary)
    with open(path, "wb") as handle:
        handle.write(struct.pack("<4sII", b"glTF", 2, total_length))
        handle.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        handle.write(json_bytes)
        handle.write(struct.pack("<II", len(binary), 0x004E4942))
        handle.write(binary)


def merge_patch_without_reexport(original_path, patch_path, output_path):
    """Append only patch geometry; every original accessor and BIN byte stays intact."""
    original_doc, original_bin = read_glb(original_path)
    patch_doc, patch_bin = read_glb(patch_path)
    if len(original_doc.get("buffers", [])) != 1 or len(patch_doc.get("buffers", [])) != 1:
        raise RuntimeError("The byte-preserving merger expects one BIN buffer per GLB")
    document = copy.deepcopy(original_doc)
    merged_bin = bytearray(original_bin)
    patch_node = next(
        node for node in patch_doc["nodes"] if node.get("name") == "Yule_RoofRepair_FrontGable"
    )
    patch_mesh = patch_doc["meshes"][patch_node["mesh"]]
    buffer_view_map = {}
    accessor_map = {}

    def copy_accessor(old_index):
        if old_index in accessor_map:
            return accessor_map[old_index]
        accessor = copy.deepcopy(patch_doc["accessors"][old_index])
        if "sparse" in accessor:
            raise RuntimeError("Sparse patch accessors are not supported")
        old_view_index = accessor["bufferView"]
        if old_view_index not in buffer_view_map:
            old_view = patch_doc["bufferViews"][old_view_index]
            if old_view.get("buffer", 0) != 0:
                raise RuntimeError("Unexpected external patch buffer")
            start = old_view.get("byteOffset", 0)
            payload = patch_bin[start:start + old_view["byteLength"]]
            merged_bin.extend(b"\0" * ((-len(merged_bin)) % 4))
            new_view = copy.deepcopy(old_view)
            new_view["buffer"] = 0
            new_view["byteOffset"] = len(merged_bin)
            merged_bin.extend(payload)
            buffer_view_map[old_view_index] = len(document["bufferViews"])
            document["bufferViews"].append(new_view)
        accessor["bufferView"] = buffer_view_map[old_view_index]
        accessor_map[old_index] = len(document["accessors"])
        document["accessors"].append(accessor)
        return accessor_map[old_index]

    new_mesh = copy.deepcopy(patch_mesh)
    for primitive in new_mesh["primitives"]:
        for semantic, old_index in list(primitive["attributes"].items()):
            primitive["attributes"][semantic] = copy_accessor(old_index)
        if "indices" in primitive:
            primitive["indices"] = copy_accessor(primitive["indices"])
        # Reuse the original atlas material/image; do not append duplicate textures.
        primitive["material"] = 0
    new_mesh_index = len(document["meshes"])
    document["meshes"].append(new_mesh)
    new_node = copy.deepcopy(patch_node)
    new_node["mesh"] = new_mesh_index
    new_node.pop("children", None)
    new_node.setdefault("extras", {})["repair"] = "Local closed front-gable insert; original GLB buffers preserved"
    new_node_index = len(document["nodes"])
    document["nodes"].append(new_node)
    scene_index = document.get("scene", 0)
    document["scenes"][scene_index]["nodes"].append(new_node_index)
    merged_bin.extend(b"\0" * ((-len(merged_bin)) % 4))
    document["buffers"][0]["byteLength"] = len(merged_bin)
    document["buffers"][0].pop("uri", None)
    write_glb(output_path, document, merged_bin)
    return {
        "method": "patch-only export followed by GLB accessor append",
        "original_bin_prefix_bytes_preserved": len(original_bin),
        "new_accessors": len(document["accessors"]) - len(original_doc["accessors"]),
        "new_buffer_views": len(document["bufferViews"]) - len(original_doc["bufferViews"]),
    }


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def backup_file(path, backup_dir, suffix):
    os.makedirs(backup_dir, exist_ok=True)
    digest = sha256(path)
    base = os.path.splitext(os.path.basename(path))[0]
    backup_path = os.path.join(backup_dir, f"{base}.{suffix}.{digest[:12]}.bak")
    if os.path.exists(backup_path):
        if sha256(backup_path) != digest:
            raise RuntimeError(f"Backup hash mismatch: {backup_path}")
    else:
        shutil.copy2(path, backup_path)
    return backup_path


def apply_to_source_blend(source_path, measurements, backup_dir):
    backup_path = backup_file(source_path, backup_dir, "pre_roof_repair")
    bpy.ops.wm.open_mainfile(filepath=source_path)
    source = bpy.data.objects.get("Yule_Backdrop")
    if source is None or source.type != "MESH":
        raise RuntimeError("Yule_Backdrop disappeared from the editable source")
    if bpy.data.objects.get("Yule_RoofRepair_FrontGable") is not None:
        raise RuntimeError("Source already contains the roof repair; refusing to duplicate it")
    original_uvs = [tuple(loop.uv) for loop in source.data.uv_layers.active.data]
    original_vertices = [tuple(vertex.co) for vertex in source.data.vertices]
    repair, patch_stats = build_patch(measurements)
    repair.data.materials.append(source.data.materials[0])
    if original_uvs != [tuple(loop.uv) for loop in source.data.uv_layers.active.data]:
        raise RuntimeError("Source UVs changed while adding the independent patch")
    if original_vertices != [tuple(vertex.co) for vertex in source.data.vertices]:
        raise RuntimeError("Source vertices changed while adding the independent patch")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=source_path, check_existing=False)
    return backup_path, patch_stats


def main():
    args = parse_args()
    input_path = os.path.abspath(args.input)
    output_path = os.path.abspath(args.output)
    if input_path == output_path:
        raise RuntimeError("Refusing to overwrite the input GLB")
    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    os.makedirs(os.path.dirname(args.report), exist_ok=True)

    measurements = extract_measurements(os.path.abspath(args.source_blend))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=input_path)
    original = bpy.data.objects.get("Yule_Backdrop")
    if original is None or original.type != "MESH":
        raise RuntimeError("Yule_Backdrop was not found in the final GLB")
    original_triangles = sum(len(p.vertices) - 2 for p in original.data.polygons)
    if original_triangles != EXPECTED_ORIGINAL_TRIS:
        raise RuntimeError(f"Unexpected final GLB triangle count: {original_triangles}")
    original_uv_signature = [tuple(loop.uv) for loop in original.data.uv_layers.active.data]
    original_vertex_signature = [tuple(v.co) for v in original.data.vertices]

    repair, patch_stats = build_patch(measurements)
    repair.data.materials.append(original.data.materials[0])
    if original.data.uv_layers.active.data[:] and original_uv_signature != [tuple(loop.uv) for loop in original.data.uv_layers.active.data]:
        raise RuntimeError("An original UV changed unexpectedly")
    if original_vertex_signature != [tuple(v.co) for v in original.data.vertices]:
        raise RuntimeError("An original vertex changed unexpectedly")

    patch_only_path = os.path.splitext(output_path)[0] + "_patch_only.glb"
    bpy.ops.object.select_all(action="DESELECT")
    repair.select_set(True)
    bpy.context.view_layer.objects.active = repair
    bpy.ops.export_scene.gltf(
        filepath=patch_only_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_cameras=False,
        export_lights=False,
        export_animations=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
    )
    merge_stats = merge_patch_without_reexport(input_path, patch_only_path, output_path)
    report = {
        "input": os.path.relpath(input_path, ROOT),
        "output": os.path.relpath(output_path, ROOT),
        "coordinate_system": "Blender Z-up; authored front facade faces -Y; glTF export converts to Y-up",
        "original_object": original.name,
        "repair_object": repair.name,
        "original_triangles": original_triangles,
        "candidate_triangles": original_triangles + patch_stats["triangles"],
        "triangle_delta": patch_stats["triangles"],
        "source_original_open_boundary_edges": measurements["source_original_boundary_edges"],
        "candidate_open_boundary_edges_same_shared_vertex_topology": measurements["source_original_boundary_edges"],
        "open_boundary_delta": 0,
        "open_boundary_note": "The visible gap is closed by an independent watertight insert; no original open edge is welded or removed.",
        "existing_vertices_and_uvs_unchanged": True,
        "original_glb_accessors_and_bin_prefix_unchanged": True,
        "merge": merge_stats,
        "patch": patch_stats,
        "eave_contour_blender": measurements["contour"],
        "bytes": os.path.getsize(output_path),
    }
    if args.apply_input or args.apply_source_blend:
        applied = {"runtime_glb": None, "source_blend": None}
        if args.apply_input:
            backup_path = backup_file(input_path, args.backup_dir, "pre_roof_repair")
            shutil.copy2(output_path, input_path)
            if sha256(input_path) != sha256(output_path):
                raise RuntimeError("Applied runtime GLB does not match the validated candidate")
            applied["runtime_glb"] = {"path": input_path, "backup": backup_path}
        if args.apply_source_blend:
            backup_path, source_patch_stats = apply_to_source_blend(
                os.path.abspath(args.source_blend), measurements, args.backup_dir
            )
            if source_patch_stats != patch_stats:
                raise RuntimeError("Source patch differs from the GLB patch")
            applied["source_blend"] = {"path": os.path.abspath(args.source_blend), "backup": backup_path}
        report["applied"] = applied
    with open(args.report, "w", encoding="utf-8") as handle:
        json.dump(report, handle, ensure_ascii=False, indent=2)
    print("YULE_ROOF_REPAIR", json.dumps(report, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
