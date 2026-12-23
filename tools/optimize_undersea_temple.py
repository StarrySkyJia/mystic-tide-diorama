# -*- coding: utf-8 -*-
"""Build the independent low-poly undersea-temple asset from scene_c.glb.

Run: D:/software/Blender/blender.exe -b -t 8 --python-exit-code 1 -P tools/optimize_undersea_temple.py
The original GLB is read-only. Geometry, palette textures and outputs all use
the undersea_temple namespace and never overwrite another diorama.
"""

import bmesh
import bpy
import hashlib
import json
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT.parent / "workSpace" / "mystic-sea" / "assets" / "scene_c.glb"
ASSET_DIR = ROOT / "assets" / "undersea_temple"
SOURCE_DIR = ROOT / "source"
REPORT_DIR = ROOT / "tools_out" / "undersea_temple"
for directory in (ASSET_DIR, SOURCE_DIR, REPORT_DIR):
    directory.mkdir(parents=True, exist_ok=True)

STONE = ["101c29", "172b3a", "233d4b", "34515e", "496875", "62808a", "7e98a0", "9db1b5", "c1cdca", "e1dfcf"]
TEAL = ["0d2933", "123e49", "195561", "226d76", "2e8790", "43a1a5", "64babb", "8bd1ca", "b1e3d7", "e1f2df"]
CYAN = ["12303e", "174b5e", "1c687c", "25899a", "39a9b2", "62c7c5", "94e0d2", "c9f2df"]
GOLD = ["332c2b", "584433", "80613d", "aa844c", "cca765", "e5c989", "f4dfa9", "fff0c9"]
MOSS = ["102a2b", "183b34", "255043", "346852", "488363", "629d73", "84b789", "adcda1"]
VIOLET = ["191e31", "282942", "3b3a58", "504d6d", "6b6485", "897e9e", "aa9db5", "c6bac7"]
INK = ["07121e", "0c1c2a", "132939", "1d3646", "294756", "355764"]
FOAM = ["24444e", "38636b", "52868a", "75a8a7", "9cc6bc", "c8dfcf"]
RAMPS = [STONE, TEAL, CYAN, GOLD, MOSS, VIOLET, INK, FOAM]
PALETTE_HEX = ["#" + color for ramp in RAMPS for color in ramp]
assert len(PALETTE_HEX) == 64
PALETTE = np.array([[int(color[i:i + 2], 16) for i in (0, 2, 4)] for ramp in RAMPS for color in ramp], dtype=np.float32) / 255.0
OFFSETS = {}
_offset = 0
for _name, _ramp in zip(("stone", "teal", "cyan", "gold", "moss", "violet", "ink", "foam"), RAMPS):
    OFFSETS[_name] = _offset
    _offset += len(_ramp)

# Ratios are applied after glTF seam welding. The two hero meshes retain more
# geometry; tiny props use aggressive reduction because they occupy few pixels.
PARTS = {
    "tripo_part_0": ("SeaGuardian", "stone", 0.008, 10, 256),
    "tripo_part_2": ("SunkenAltar", "stone", 0.012, 10, 256),
    "tripo_part_5": ("Trident", "accent", 0.040, 0, 128),
    "tripo_part_6": ("SacredRelic", "accent", 0.040, 0, 128),
    "tripo_part_7": ("TempleRelic", "accent", 0.080, 0, 96),
    "tripo_part_8": ("CoralClusterA", "prop", 0.100, 0, 96),
    "tripo_part_9": ("RuneStoneA", "prop", 0.100, 0, 96),
    "tripo_part_10": ("LanternA", "accent", 0.120, 0, 64),
    "tripo_part_12": ("AltarFlame", "accent", 0.060, 0, 128),
    "tripo_part_13": ("TideRipple", "prop", 0.100, 0, 96),
    "tripo_part_14": ("CoralClusterB", "prop", 0.140, 0, 64),
    "tripo_part_15": ("CoralClusterC", "prop", 0.140, 0, 64),
    "tripo_part_16": ("LanternB", "accent", 0.160, 0, 64),
    "tripo_part_17": ("RuneStoneB", "prop", 0.160, 0, 64),
    "tripo_part_18": ("RuneStoneC", "prop", 0.160, 0, 64),
    "tripo_part_19": ("RuneStoneD", "prop", 0.160, 0, 64),
    "tripo_part_20": ("ShellFragment", "prop", 0.160, 0, 64),
    "tripo_part_21": ("SeaweedA", "prop", 0.160, 0, 64),
    "tripo_part_22": ("RuneStoneE", "prop", 0.160, 0, 64),
    "tripo_part_23": ("LanternC", "accent", 0.160, 0, 64),
    "tripo_part_24": ("SeaweedB", "prop", 0.160, 0, 64),
}


def ramp_indices(luma, start, span, count):
    return np.clip(np.floor(np.clip((luma - start) / span, 0.0, 1.0) * (count - 1) + 0.5), 0, count - 1).astype(np.int32)


def nearest_palette(colors):
    result = np.empty(colors.shape[0], dtype=np.int32)
    weights = np.array([0.28, 0.52, 0.20], dtype=np.float32)
    for begin in range(0, colors.shape[0], 4096):
        chunk = colors[begin:begin + 4096]
        distance = ((chunk[:, None, :] - PALETTE[None, :, :]) ** 2 * weights).sum(axis=2)
        result[begin:begin + chunk.shape[0]] = distance.argmin(axis=1)
    return result


def mode_filter(indices, width, height, threshold):
    padded = np.pad(indices.reshape(height, width), 1, mode="edge")
    windows = np.stack([padded[1 + dy:height + 1 + dy, 1 + dx:width + 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)], axis=-1)
    output = indices.reshape(height, width).copy()
    for color in np.unique(indices):
        count = (windows == color).sum(axis=-1)
        output[count >= threshold] = color
    return output.reshape(-1)


def pixelize(image, size, kind):
    if image is None or not image.size[0]:
        return None
    image.scale(size, size)
    width, height = image.size
    pixels = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    rgba = pixels.reshape(-1, 4)
    values = np.clip(rgba[:, :3], 0.0, 1.0)
    r, g, b = values[:, 0], values[:, 1], values[:, 2]
    luma = r * 0.25 + g * 0.55 + b * 0.20
    saturation = (values.max(axis=1) - values.min(axis=1)) / np.maximum(values.max(axis=1), 0.001)
    stone = ramp_indices(luma, 0.025, 0.66, len(STONE))
    indices = OFFSETS["stone"] + stone
    # Blue-grey stone must stay stone. Only genuinely green/cyan accents
    # enter the teal ramp; the previous broad blue test tinted every mesh.
    teal = (g > b * 0.94) & (g > r * 1.25) & (b > r * 1.15) & (saturation > 0.38)
    gold = (r > g * 1.02) & (g > b * 1.13) & (saturation > 0.24)
    moss = (g > r * 1.18) & (g > b * 1.03) & ~teal & (saturation > 0.30)
    violet = (b > g * 1.14) & (r > g * 1.03) & (saturation > 0.20)
    indices[teal] = OFFSETS["teal"] + ramp_indices(luma, 0.020, 0.58, len(TEAL))[teal]
    bright_cyan = teal & (luma > 0.26) & (g > b * 0.82)
    indices[bright_cyan] = OFFSETS["cyan"] + ramp_indices(luma, 0.12, 0.55, len(CYAN))[bright_cyan]
    indices[gold] = OFFSETS["gold"] + ramp_indices(luma, 0.025, 0.62, len(GOLD))[gold]
    indices[moss] = OFFSETS["moss"] + ramp_indices(luma, 0.020, 0.52, len(MOSS))[moss]
    indices[violet] = OFFSETS["violet"] + ramp_indices(luma, 0.020, 0.55, len(VIOLET))[violet]
    if kind == "prop":
        lifted = np.power(values, 0.86)
        grey = (lifted * np.array([0.25, 0.55, 0.20])).sum(axis=1, keepdims=True)
        indices = nearest_palette(np.clip(grey + (lifted - grey) * 1.12, 0.0, 1.0))
    indices = mode_filter(indices, width, height, 7 if kind == "stone" else 6)
    if kind == "stone":
        # A second consensus pass removes isolated source-noise pixels while
        # preserving continuous masonry, statue planes and coloured accents.
        indices = mode_filter(indices, width, height, 7)
    rgba[:, :3] = PALETTE[indices]
    rgba[:, 3] = 1.0
    image.pixels.foreach_set(rgba.reshape(-1))
    image.file_format = "PNG"
    image.pack()
    image.update()
    return {"name": image.name, "size": [width, height], "colors": int(len(np.unique(indices)))}


def simplify_material(material, size, kind):
    if not material or not material.use_nodes:
        return []
    material.roughness = 0.94
    material.metallic = 0.0
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = next((node for node in nodes if node.type == "BSDF_PRINCIPLED"), None)
    if principled is None:
        return []
    principled.inputs["Roughness"].default_value = 0.94
    principled.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in principled.inputs:
        principled.inputs["Specular IOR Level"].default_value = 0.0
    for socket_name in ("Normal", "Roughness", "Metallic", "Emission Color", "Emission Strength", "Alpha"):
        socket = principled.inputs.get(socket_name)
        if socket:
            for link in list(socket.links):
                links.remove(link)
    base = principled.inputs["Base Color"]
    upstream = set()

    def collect(socket):
        for link in socket.links:
            if link.from_node in upstream:
                continue
            upstream.add(link.from_node)
            for child in link.from_node.inputs:
                collect(child)

    collect(base)
    for node in list(nodes):
        if node.type == "TEX_IMAGE" and node not in upstream:
            nodes.remove(node)
    reports = []
    for node in upstream:
        if node.type == "TEX_IMAGE" and node.image:
            node.interpolation = "Closest"
            result = pixelize(node.image, size, kind)
            if result:
                reports.append(result)
    return reports


def audit(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    result = {
        "vertices": len(bm.verts),
        "triangles": sum(max(1, len(face.verts) - 2) for face in bm.faces),
        "boundary_edges": sum(edge.is_boundary for edge in bm.edges),
        "non_manifold_edges": sum(not edge.is_manifold for edge in bm.edges),
        "degenerate_faces": sum(face.calc_area() < 1e-12 for face in bm.faces),
    }
    bm.free()
    return result


def clean(obj, hole_limit):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00005)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000005)
    bm.verts.index_update()
    seen = set()
    duplicates = []
    for face in bm.faces:
        key = tuple(sorted(vertex.index for vertex in face.verts))
        if key in seen:
            duplicates.append(face)
        else:
            seen.add(key)
    if duplicates:
        bmesh.ops.delete(bm, geom=duplicates, context="FACES_ONLY")
    loose_edges = [edge for edge in bm.edges if not edge.link_faces]
    if loose_edges:
        bmesh.ops.delete(bm, geom=loose_edges, context="EDGES")
    loose_vertices = [vertex for vertex in bm.verts if not vertex.link_faces]
    if loose_vertices:
        bmesh.ops.delete(bm, geom=loose_vertices, context="VERTS")
    if hole_limit:
        adjacency = {}
        for edge in bm.edges:
            if edge.is_boundary:
                a, b = edge.verts
                adjacency.setdefault(a, []).append(edge)
                adjacency.setdefault(b, []).append(edge)
        visited = set()
        selected = []
        for edge in bm.edges:
            if not edge.is_boundary or edge in visited:
                continue
            stack = [edge]
            component = []
            vertices = set()
            while stack:
                current = stack.pop()
                if current in visited:
                    continue
                visited.add(current)
                component.append(current)
                for vertex in current.verts:
                    vertices.add(vertex)
                    stack.extend(adjacency.get(vertex, []))
            if len(vertices) <= hole_limit:
                selected.extend(component)
        if selected:
            bmesh.ops.holes_fill(bm, edges=selected, sides=0)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()


def optimize_mesh(obj, ratio, hole_limit):
    before = audit(obj.data)
    clean(obj, hole_limit)
    welded = audit(obj.data)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("Controlled silhouette reduction", "DECIMATE")
    modifier.ratio = ratio
    modifier.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    clean(obj, hole_limit)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000005)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    for face in bm.faces:
        face.smooth = True
    for edge in bm.edges:
        edge.smooth = edge.is_manifold and edge.calc_face_angle(0.0) < 0.60
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()
    obj.select_set(False)
    return {"before": before, "welded": welded, "after": audit(obj.data)}


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE))
meshes = {obj.name: obj for obj in bpy.context.scene.objects if obj.type == "MESH"}
missing = sorted(set(PARTS) - set(meshes))
if missing:
    raise RuntimeError("Missing expected source parts: " + str(missing))
for obj in list(bpy.context.scene.objects):
    if obj.type == "MESH" and obj.name not in PARTS:
        bpy.data.objects.remove(obj, do_unlink=True)

report = {"source": str(SOURCE), "source_sha256": hashlib.sha256(SOURCE.read_bytes()).hexdigest(), "palette": PALETTE_HEX, "parts": {}}
totals = {stage: {"vertices": 0, "triangles": 0} for stage in ("before", "welded", "after")}
for source_name, (name, kind, ratio, hole_limit, size) in PARTS.items():
    obj = meshes[source_name]
    stats = optimize_mesh(obj, ratio, hole_limit)
    maps = []
    for slot in obj.material_slots:
        if slot.material:
            maps.extend(simplify_material(slot.material, size, kind))
    obj.name = name
    obj.data.name = name + "Mesh"
    report["parts"][name] = {"source_part": source_name, "kind": kind, "ratio": ratio, "hole_limit": hole_limit, "stats": stats, "maps": maps}
    for stage in totals:
        for metric in totals[stage]:
            totals[stage][metric] += stats[stage][metric]
    print("TEMPLE_PART", name, stats["before"]["triangles"], "->", stats["after"]["triangles"], "triangles", flush=True)

for image in list(bpy.data.images):
    if image.users == 0:
        bpy.data.images.remove(image)
for material in list(bpy.data.materials):
    if material.users == 0:
        bpy.data.materials.remove(material)

blend_path = SOURCE_DIR / "undersea_temple_pixel.blend"
bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
bpy.ops.wm.open_mainfile(filepath=str(blend_path))
bpy.ops.object.select_all(action="SELECT")
output = ASSET_DIR / "undersea_temple_pixel.glb"
bpy.ops.export_scene.gltf(
    filepath=str(output), export_format="GLB", use_selection=True,
    export_yup=True, export_apply=True, export_animations=False,
    export_materials="EXPORT", export_cameras=False, export_lights=False,
    export_tangents=False,
)
report["totals"] = totals
report["export"] = {"glb": str(output), "bytes": output.stat().st_size, "meshes": len(PARTS), "sha256": hashlib.sha256(output.read_bytes()).hexdigest()}
(REPORT_DIR / "optimization.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
print("UNDERSEA_TEMPLE_OPTIMIZE_OK", output, output.stat().st_size, "bytes", flush=True)
print("UNDERSEA_TEMPLE_TOTALS", json.dumps(totals), flush=True)
