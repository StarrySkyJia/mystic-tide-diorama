# -*- coding: utf-8 -*-
"""Independent church-exterior pixel asset; never touches church_ruins_pixel.*.

Run: D:/software/Blender/blender.exe -b -P tools/optimize_church_exterior.py
Input is the read-only original scene_b.glb. The facade keeps a 256px map and
more geometry than the surrounding props so masonry and stained glass survive
the 480x360 render. All outputs use the church_exterior_* namespace.
"""
import bmesh
import bpy
import hashlib
import json
import os
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT.parent / "workSpace" / "mystic-sea" / "assets" / "scene_b.glb"
ASSET_DIR = ROOT / "assets" / "church_exterior"
SOURCE_DIR = ROOT / "source"
REPORT_DIR = ROOT / "tools_out" / "church_exterior"
for directory in (ASSET_DIR, SOURCE_DIR, REPORT_DIR):
    directory.mkdir(parents=True, exist_ok=True)

STONE = ["202534", "2b3343", "394457", "4b576c", "626f83", "7d899b", "9ba5b1", "bcc2c4", "d8d7ca", "f0e4c9"]
MOSS = ["152b2b", "1d3c35", "295043", "38664f", "4e805f", "6a9b70", "91b684", "c0d39d"]
VIOLET = ["251b3e", "382457", "523376", "70479b", "8d58ad", "ad7bc5", "d0addd"]
ROSE = ["3b203f", "5c2954", "853665", "ad4d7c", "ce7198", "eda2bc", "ffd2d5"]
GOLD = ["58353b", "875049", "b87358", "dc9b69", "f3bd7d", "ffe1a5"]
CYAN = ["173642", "20566a", "2c7d8f", "48a4af", "7bcac7", "c0ebe0"]
WATER = ["101c2d", "162b40", "1d3b53", "27516a", "356c80", "4b8b98", "74acb1", "add0c7"]
EARTH = ["241f28", "3b2d32", "584139", "775a45", "9b7c58", "c4a877"]
INK = ["0c1420", "131e2d", "1b2a3c", "25384c", "334c60", "496477"]
RAMPS = [STONE, MOSS, VIOLET, ROSE, GOLD, CYAN, WATER, EARTH, INK]
PALETTE_HEX = ["#" + color for ramp in RAMPS for color in ramp]
assert len(PALETTE_HEX) == 64
PALETTE = np.array([[int(color[i:i + 2], 16) for i in (0, 2, 4)] for ramp in RAMPS for color in ramp], dtype=np.float32) / 255.0

# ratio is applied after glTF seam welding. hole_limit=-1 closes a solid;
# zero preserves intentional openings; positive values close only small loops.
PARTS = {
    "tripo_part_0": ("Facade", "facade", 0.78, 10, 256),
    "tripo_part_2": ("TreeLeft", "tree", 0.58, 10, 128),
    "tripo_part_3": ("TreeRight", "tree", 0.58, 10, 128),
    "tripo_part_4": ("Weed0", "weed", 0.60, -1, 96),
    "tripo_part_5": ("Vine0", "vine", 0.78, 6, 96),
    "tripo_part_6": ("Statue", "statue", 0.72, 10, 128),
    "tripo_part_7": ("Jelly0", "jelly", 0.55, -1, 64),
    "tripo_part_8": ("Jelly1", "jelly", 0.55, -1, 64),
    "tripo_part_9": ("Jelly2", "jelly", 0.55, -1, 64),
    "tripo_part_10": ("Jelly3", "jelly", 0.55, -1, 64),
    "tripo_part_11": ("Jelly4", "jelly", 0.55, -1, 64),
    "tripo_part_12": ("Weed1", "weed", 0.60, -1, 64),
    "tripo_part_13": ("Weed2", "weed", 0.60, -1, 64),
    "tripo_part_14": ("Weed3", "weed", 0.60, -1, 64),
    "tripo_part_15": ("Vine1", "vine", 0.78, 6, 96),
    "tripo_part_16": ("Weed4", "weed", 0.60, -1, 64),
    "tripo_part_17": ("Vine2", "vine", 0.78, 6, 96),
    "tripo_part_18": ("Tuft0", "tuft", 0.60, -1, 64),
    "tripo_part_19": ("Tuft1", "tuft", 0.60, -1, 64),
}


def rgb(hex_color):
    return np.array([int(hex_color[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255.0


def ramp_indices(luma, start, end, count):
    return np.clip(np.floor(np.clip((luma - start) / end, 0.0, 1.0) * (count - 1) + 0.5), 0, count - 1).astype(np.int32)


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
    # A replacement needs a strong local consensus; thin stained-glass lead
    # lines and masonry edges are not erased by a generic blur.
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
    rgb_values = np.clip(rgba[:, :3], 0.0, 1.0)
    r, g, b = rgb_values[:, 0], rgb_values[:, 1], rgb_values[:, 2]
    luma = r * 0.25 + g * 0.55 + b * 0.20
    maximum = rgb_values.max(axis=1)
    minimum = rgb_values.min(axis=1)
    saturation = (maximum - minimum) / np.maximum(maximum, 0.001)

    if kind in ("facade", "statue"):
        stone_idx = ramp_indices(luma, 0.030, 0.64, len(STONE))
        moss_idx = ramp_indices(luma, 0.030, 0.55, len(MOSS))
        indices = stone_idx.copy()
        # Most of the source is green-grey stone, not moss. Only saturated,
        # distinctly green texels enter the moss ramp.
        moss = (g > r * 1.12) & (g > b * 1.00) & (saturation > 0.24)
        indices[moss] = len(STONE) + moss_idx[moss]
        if kind == "facade":
            violet = (b > g * 1.13) & (b > r * 1.04) & (saturation > 0.19)
            rose = (r > g * 1.13) & (b > g * 1.10) & ~violet & (saturation > 0.18)
            gold = (r > g * 1.07) & (g > b * 1.15) & (saturation > 0.20)
            glass = violet | rose | gold
            glass_luma = ramp_indices(luma, 0.025, 0.56, len(VIOLET))
            offset = len(STONE) + len(MOSS)
            indices[violet] = offset + glass_luma[violet]
            indices[rose] = offset + len(VIOLET) + ramp_indices(luma, 0.025, 0.56, len(ROSE))[rose]
            indices[gold] = offset + len(VIOLET) + len(ROSE) + ramp_indices(luma, 0.025, 0.56, len(GOLD))[gold]
            # Saturated pixels which are visibly luminous glass but were not in
            # a hue branch remain violet rather than turning into grey stone.
            extra = glass & ~(violet | rose | gold)
            indices[extra] = offset + glass_luma[extra]
        threshold = 7
    elif kind == "tree":
        # The authored foliage is almost navy. Re-map its luminance to a
        # readable forest-green ramp while reserving brown for warmer bark.
        # Authored leaves occupy a narrow 0.20–0.25 luminance band. Expand
        # that band, but clamp to middle ramp entries to avoid neon tips.
        moss_idx = np.clip(ramp_indices(luma, 0.16, 0.13, len(MOSS)), 1, 6)
        indices = len(STONE) + moss_idx
        bark = (r > g * 1.04) & (r > b * 1.12) & (saturation > 0.18)
        earth_offset = len(STONE) + len(MOSS) + len(VIOLET) + len(ROSE) + len(GOLD) + len(CYAN) + len(WATER)
        indices[bark] = earth_offset + ramp_indices(luma, 0.030, 0.50, len(EARTH))[bark]
        threshold = 6
    else:
        lifted = np.power(rgb_values, 0.84)
        grey = (lifted * np.array([0.25, 0.55, 0.20])).sum(axis=1, keepdims=True)
        lifted = np.clip(grey + (lifted - grey) * 1.16, 0.0, 1.0)
        indices = nearest_palette(lifted)
        threshold = 6
    indices = mode_filter(indices, width, height, threshold)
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
            report = pixelize(node.image, size, kind)
            if report:
                reports.append(report)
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
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00006)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000006)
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
        if hole_limit < 0:
            selected = [edge for edge in bm.edges if edge.is_boundary]
        else:
            # Close only short accidental loops; facade openings and thin vine
            # ribbons deliberately remain open rather than becoming black caps.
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
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000006)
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
all_objects = list(bpy.context.scene.objects)
meshes = {obj.name: obj for obj in all_objects if obj.type == "MESH"}
missing = sorted(set(PARTS) - set(meshes))
if missing:
    raise RuntimeError("Missing expected source parts: " + str(missing))
for obj in list(bpy.context.scene.objects):
    if obj.type == "MESH" and obj.name not in PARTS:
        bpy.data.objects.remove(obj, do_unlink=True)

report = {
    "source": str(SOURCE),
    "source_sha256": hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
    "palette": PALETTE_HEX,
    "excluded": {"tripo_part_1": "square source water slab replaced in the independent Godot scene"},
    "parts": {},
}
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
    print("EXTERIOR_PART", name, stats["before"]["triangles"], "->", stats["after"]["triangles"], "triangles")

for image in list(bpy.data.images):
    if image.users == 0:
        bpy.data.images.remove(image)
for material in list(bpy.data.materials):
    if material.users == 0:
        bpy.data.materials.remove(material)

blend_path = SOURCE_DIR / "church_exterior_pixel.blend"
bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
bpy.ops.wm.open_mainfile(filepath=str(blend_path))
bpy.ops.object.select_all(action="SELECT")
output = ASSET_DIR / "church_exterior_pixel.glb"
bpy.ops.export_scene.gltf(
    filepath=str(output), export_format="GLB", use_selection=True,
    export_yup=True, export_apply=True, export_animations=False,
    export_materials="EXPORT", export_cameras=False, export_lights=False,
    export_tangents=False,
)
report["totals"] = totals
report["export"] = {"glb": str(output), "bytes": output.stat().st_size, "meshes": len(PARTS), "sha256": hashlib.sha256(output.read_bytes()).hexdigest()}
(REPORT_DIR / "optimization.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
print("CHURCH_EXTERIOR_OPTIMIZE_OK", output, output.stat().st_size, "bytes")
print("CHURCH_EXTERIOR_TOTALS", json.dumps(totals))
