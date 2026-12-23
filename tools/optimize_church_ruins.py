# -*- coding: utf-8 -*-
"""Build the pixel-art ruin diorama asset from the original church GLB.

Run (Blender 4.x / 5.x headless):
    blender.exe -b -P tools/optimize_church_ruins.py

Input : <workspace>/mystic-sea/assets/scene_b.glb  (read-only, never modified)
Output: assets/church_ruins_pixel.glb, source/church_ruins_pixel.blend,
        tools_out/church_optimization_report.json

The baked square water slab (tripo_part_1) is intentionally dropped: the
Godot scene rebuilds the sea as a stepped pixel-art base. The two small green
offshoots (part_18 / part_19) are kept as static foliage rather than jellyfish.

Pipeline: weld glTF seam-split vertices -> remove duplicate/degenerate faces
-> close only the intended accidental holes -> conservative per-part Decimate
-> triangulate + angle-weighted normals -> nearest-neighbour palette-limited
base colour maps -> strip normal/roughness/metallic maps -> export one GLB.
"""
import bpy
import bmesh
import json
import os

ROOT = r"D:\AI\Project\godotGame"
SOURCE = os.path.join(os.path.dirname(ROOT), "workSpace", "mystic-sea", "assets")
DEST = os.path.join(ROOT, "assets")
SOURCE_OUT = os.path.join(ROOT, "source")
REPORT_OUT = os.path.join(ROOT, "tools_out")
for folder in (DEST, SOURCE_OUT, REPORT_OUT):
    os.makedirs(folder, exist_ok=True)

# 48 swatches: deep tide blues, stone lavenders, moss/teal foliage, jellyfish
# cyan, warm cream mist and the rose-window stained glass accent ramp.
PALETTE_HEX = [
    "#0d1422", "#131d2e", "#1a283c", "#22364c", "#2b465c", "#365a6c",
    "#102a45", "#163b5c", "#1e5072", "#27698a", "#35849f", "#4da0b3", "#78bdc5", "#a8d9d2",
    "#cfe6d8", "#e9efd9", "#fff3d2",
    "#252a3b", "#343b50", "#485069", "#5f6882", "#7c869c", "#9ba5b4", "#bcc4c8", "#d9d7cc",
    "#162b2d", "#1f3c3a", "#2c5449", "#3a6d55", "#4f8963", "#70a875", "#98c58c", "#c0d9a0",
    "#0f1e25", "#152e32", "#1d413f", "#2a5a4e",
    "#3b1f3e", "#632750", "#96375f", "#c9536c", "#ec7a78", "#f7a67a", "#ffc98f", "#ffe6b0",
    "#45c4d4", "#7fe3e8", "#c2f6f0",
]
assert len(PALETTE_HEX) == 48, len(PALETTE_HEX)
PALETTE = [tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) for h in PALETTE_HEX]

# Per-part art direction. Ratios are conservative on purpose: the source is
# already a low-poly asset (17k triangles), so the main savings come from
# welding seams and replacing 60 PBR maps with 19 tiny palette maps.
#   ratio      : Decimate collapse ratio applied after welding / hole repair
#   hole_limit : 0 closes every boundary loop (solid organics, statue);
#                otherwise only loops up to that edge count are capped, which
#                protects the open back of the facade and thin vine ribbons.
#   kind       : semantic label written to the report / used by Godot.
PARTS = {
    "tripo_part_0":  {"ratio": 0.58, "hole_limit": 12, "kind": "facade", "name": "GothicFacade"},
    "tripo_part_2":  {"ratio": 0.48, "hole_limit": 0,  "kind": "tree", "name": "TreeNear"},
    "tripo_part_3":  {"ratio": 0.48, "hole_limit": 0,  "kind": "tree", "name": "TreeFar"},
    "tripo_part_4":  {"ratio": 0.52, "hole_limit": 0,  "kind": "seaweed", "name": "SeaweedA"},
    "tripo_part_5":  {"ratio": 0.86, "hole_limit": 12, "kind": "vine", "name": "VineLeft"},
    "tripo_part_6":  {"ratio": 0.62, "hole_limit": 0,  "kind": "statue", "name": "AngelStatue"},
    "tripo_part_7":  {"ratio": 0.48, "hole_limit": 0,  "kind": "jellyfish", "name": "JellyfishA"},
    "tripo_part_8":  {"ratio": 0.48, "hole_limit": 0,  "kind": "jellyfish", "name": "JellyfishB"},
    "tripo_part_9":  {"ratio": 0.48, "hole_limit": 0,  "kind": "jellyfish", "name": "JellyfishC"},
    "tripo_part_10": {"ratio": 0.48, "hole_limit": 0,  "kind": "jellyfish", "name": "JellyfishD"},
    "tripo_part_11": {"ratio": 0.48, "hole_limit": 0,  "kind": "jellyfish", "name": "JellyfishE"},
    "tripo_part_12": {"ratio": 0.52, "hole_limit": 0,  "kind": "seaweed", "name": "SeaweedB"},
    "tripo_part_13": {"ratio": 0.52, "hole_limit": 0,  "kind": "seaweed", "name": "SeaweedC"},
    "tripo_part_14": {"ratio": 0.52, "hole_limit": 0,  "kind": "seaweed", "name": "SeaweedD"},
    "tripo_part_15": {"ratio": 0.86, "hole_limit": 12, "kind": "vine", "name": "VineDrape"},
    "tripo_part_16": {"ratio": 0.52, "hole_limit": 0,  "kind": "seaweed", "name": "SeaweedE"},
    "tripo_part_17": {"ratio": 0.86, "hole_limit": 12, "kind": "vine", "name": "VineRight"},
    "tripo_part_18": {"ratio": 0.52, "hole_limit": 0,  "kind": "foliage", "name": "FoliageTuftA"},
    "tripo_part_19": {"ratio": 0.52, "hole_limit": 0,  "kind": "foliage", "name": "FoliageTuftB"},
}
EXCLUDED = {"tripo_part_1": "baked square water slab - replaced by procedural pixel sea"}


def pixelize_image(image, max_size):
    """Downsample to a tiny nearest-neighbour texture and snap every texel to
    the shared 48-colour palette. No dithering: stable, readable colour blocks.
    """
    if image is None or image.size[0] == 0:
        return (0, 0)
    width, height = list(image.size)
    scale = min(1.0, max_size / max(width, height))
    new_size = (max(16, int(width * scale)), max(16, int(height * scale)))
    if tuple(image.size) != new_size:
        image.scale(*new_size)
    pixels = list(image.pixels[:])
    indices = []
    for i in range(0, len(pixels), 4):
        rgb = [max(0, min(255, int(pixels[i + c] * 255 + 0.5))) for c in range(3)]
        nearest = min(range(len(PALETTE)), key=lambda p: (PALETTE[p][0] - rgb[0]) ** 2 * 3 + (PALETTE[p][1] - rgb[1]) ** 2 * 4 + (PALETTE[p][2] - rgb[2]) ** 2 * 2)
        indices.append(nearest)
    # Neighbourhood mode filter: remove isolated specks of source texture noise
    # but keep edges (only replace a texel when a 5+ neighbourhood agrees).
    width, height = new_size
    cleaned = indices[:]
    for y in range(1, height - 1):
        for x in range(1, width - 1):
            window = [indices[(y + dy) * width + x + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)]
            dominant = max(set(window), key=window.count)
            if window.count(dominant) >= 5:
                cleaned[y * width + x] = dominant
    for pixel_index, palette_index in enumerate(cleaned):
        for c in range(3):
            pixels[pixel_index * 4 + c] = PALETTE[palette_index][c] / 255.0
    image.pixels.foreach_set(pixels)
    image.file_format = "PNG"
    image.pack()
    image.update()
    return new_size


def simplify_material(material):
    """Keep only the palette-limited base colour; drop normal / roughness /
    metallic PBR maps so the GLB carries one tiny PNG per material."""
    if not material or not material.use_nodes:
        return []
    material.roughness = 0.95
    material.metallic = 0.0
    try:
        material.blend_method = "OPAQUE"
    except Exception:
        pass
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
    if principled:
        principled.inputs["Roughness"].default_value = 0.95
        principled.inputs["Metallic"].default_value = 0.0
        if "Specular IOR Level" in principled.inputs:
            principled.inputs["Specular IOR Level"].default_value = 0.0
        for socket_name in ["Normal", "Roughness", "Metallic", "Emission Color", "Emission Strength", "Alpha"]:
            socket = principled.inputs.get(socket_name)
            if socket:
                for link in list(socket.links):
                    links.remove(link)
    result = []
    base_color = principled.inputs.get("Base Color") if principled else None
    keep_nodes = set()

    def collect_upstream(socket):
        for link in socket.links:
            source_node = link.from_node
            if source_node in keep_nodes:
                continue
            keep_nodes.add(source_node)
            for child in source_node.inputs:
                collect_upstream(child)

    if base_color is not None:
        collect_upstream(base_color)
    # Only the base-colour map survives. Normal / roughness / metallic /
    # emissive image nodes are removed from the material entirely.
    for node in list(nodes):
        if node.type == "TEX_IMAGE" and node not in keep_nodes:
            nodes.remove(node)
    for node in keep_nodes:
        if node.type == "TEX_IMAGE" and node.image:
            node.interpolation = "Closest"
            longest = max(node.image.size)
            size = 128 if longest >= 512 else 96 if longest >= 256 else 64
            new_size = pixelize_image(node.image, size)
            result.append({"image": node.image.name, "size": list(new_size)})
    return result


def audit_mesh(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    result = {
        "vertices": len(bm.verts),
        "edges": len(bm.edges),
        "faces": len(bm.faces),
        "triangles": sum(max(1, len(face.verts) - 2) for face in bm.faces),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
    }
    bm.free()
    return result


def boundary_loop_sizes(bm):
    """Return sizes of open boundary loops (undirected edge walk)."""
    boundary = [edge for edge in bm.edges if edge.is_boundary]
    adjacency = {}
    for edge in boundary:
        a, b = edge.verts
        adjacency.setdefault(a.index, []).append(b.index)
        adjacency.setdefault(b.index, []).append(a.index)
    seen = set()
    sizes = []
    for start in adjacency:
        if start in seen:
            continue
        stack = [start]
        count = 0
        while stack:
            current = stack.pop()
            if current in seen:
                continue
            seen.add(current)
            count += 1
            stack.extend(adjacency.get(current, []))
        sizes.append(count)
    return sorted(sizes, reverse=True)


def clean_mesh(obj, hole_edge_limit=0):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    # glTF splits vertices at UV/normal seams. Welding first is essential:
    # decimating those split islands is what creates tiny open cracks.
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00008)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000008)
    bm.verts.index_update()
    seen_faces = set()
    duplicate_faces = []
    for face in bm.faces:
        key = tuple(sorted(vert.index for vert in face.verts))
        if key in seen_faces:
            duplicate_faces.append(face)
        else:
            seen_faces.add(key)
    if duplicate_faces:
        bmesh.ops.delete(bm, geom=duplicate_faces, context="FACES_ONLY")
    loose_edges = [edge for edge in bm.edges if not edge.link_faces]
    if loose_edges:
        bmesh.ops.delete(bm, geom=loose_edges, context="EDGES")
    loose_vertices = [vert for vert in bm.verts if not vert.link_faces]
    if loose_vertices:
        bmesh.ops.delete(bm, geom=loose_vertices, context="VERTS")
    bm.verts.index_update()
    if hole_edge_limit == 0:
        boundary = [edge for edge in bm.edges if edge.is_boundary]
        if boundary:
            bmesh.ops.holes_fill(bm, edges=boundary, sides=0)
    else:
        for side_count in range(3, hole_edge_limit + 1):
            boundary = [edge for edge in bm.edges if edge.is_boundary]
            if not boundary:
                break
            bmesh.ops.holes_fill(bm, edges=boundary, sides=side_count)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()


def decimate_object(obj, ratio, hole_limit):
    before = audit_mesh(obj.data)
    clean_mesh(obj, hole_limit)
    welded = audit_mesh(obj.data)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("Pixel silhouette decimation", "DECIMATE")
    modifier.ratio = ratio
    modifier.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    clean_mesh(obj, hole_limit)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000008)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    for face in bm.faces:
        face.smooth = True
    for edge in bm.edges:
        if edge.is_manifold:
            edge.smooth = edge.calc_face_angle(0.0) < 0.65
        else:
            edge.smooth = False
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()
    after = audit_mesh(obj.data)
    obj.select_set(False)
    return {"before": before, "welded": welded, "after": after}


def import_collection(filename, collection_name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(SOURCE, filename))
    objects = [o for o in bpy.data.objects if o not in before]
    collection = bpy.data.collections.new(collection_name)
    bpy.context.scene.collection.children.link(collection)
    for obj in objects:
        for old_collection in list(obj.users_collection):
            old_collection.objects.unlink(obj)
        collection.objects.link(obj)
    return collection, [o for o in objects if o.type == "MESH"]


bpy.ops.wm.read_factory_settings(use_empty=True)
source_collection, meshes = import_collection("scene_b.glb", "SourceSceneB")
meshes_by_name = {mesh.name: mesh for mesh in meshes}
missing = [name for name in PARTS if name not in meshes_by_name]
if missing:
    raise RuntimeError("Missing expected parts in scene_b.glb: %s" % missing)

# Keep only the selected parts in the active scene collection for export.
export_collection = bpy.data.collections.new("ChurchRuinsPixel")
bpy.context.scene.collection.children.link(export_collection)

report = {
    "source": os.path.join(SOURCE, "scene_b.glb"),
    "palette": PALETTE_HEX,
    "excluded": EXCLUDED,
    "parts": {},
}
total = {"before": {"vertices": 0, "triangles": 0}, "welded": {"vertices": 0, "triangles": 0}, "after": {"vertices": 0, "triangles": 0}}
images_report = {}

for mesh in meshes:
    name = mesh.name
    if name not in PARTS:
        # Drop excluded slab and its material/images from the working file.
        bpy.data.objects.remove(mesh, do_unlink=True)
        continue
    policy = PARTS[name]
    original_materials = [slot.material for slot in mesh.material_slots if slot.material]
    stats = decimate_object(mesh, policy["ratio"], policy["hole_limit"])
    maps = []
    for material in original_materials:
        maps.extend(simplify_material(material))
    mesh.data.materials.clear()
    for material in original_materials:
        mesh.data.materials.append(material)
    for old_collection in list(mesh.users_collection):
        old_collection.objects.unlink(mesh)
    export_collection.objects.link(mesh)
    mesh.name = policy["name"]
    mesh.data.name = policy["name"] + "_Mesh"
    report["parts"][policy["name"]] = {
        "source_part": name, "kind": policy["kind"], "ratio": policy["ratio"],
        "hole_edge_limit": policy["hole_limit"], "stats": stats, "maps": maps,
    }
    for key in total:
        total[key]["vertices"] += stats[key]["vertices"]
        total[key]["triangles"] += stats[key]["triangles"]
    for item in maps:
        images_report[item["image"]] = item["size"]
    print("CHURCH_PART", policy["name"], stats["before"]["vertices"], "->", stats["after"]["vertices"], "verts /", stats["before"]["triangles"], "->", stats["after"]["triangles"], "tris")

# Remove now-unused images (normal / roughness maps) and the empty source collection.
for image in list(bpy.data.images):
    if image.users == 0:
        bpy.data.images.remove(image)
for material in list(bpy.data.materials):
    if material.users == 0:
        bpy.data.materials.remove(material)
bpy.data.collections.remove(source_collection)

# Save the editable source first: this also gives the exporter a stable,
# fully evaluated dependency graph with every optimised part in the view layer.
blend_path = os.path.join(SOURCE_OUT, "church_ruins_pixel.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path)
bpy.ops.wm.open_mainfile(filepath=blend_path)

# Export the optimised ruin meshes, with object transforms preserved so every
# part keeps its original pivot and placement.
bpy.ops.object.select_all(action="SELECT")
reloaded_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
bpy.context.view_layer.objects.active = reloaded_meshes[0]
out_glb = os.path.join(DEST, "church_ruins_pixel.glb")
bpy.ops.export_scene.gltf(
    filepath=out_glb,
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_apply=True,
    export_animations=False,
    export_materials="EXPORT",
    export_cameras=False,
    export_lights=False,
    export_tangents=False,
)
report["totals"] = total
report["export"] = {
    "glb": out_glb,
    "bytes": os.path.getsize(out_glb),
    "meshes": len(report["parts"]),
    "textures": len(images_report),
    "images": images_report,
}
report_path = os.path.join(REPORT_OUT, "church_optimization_report.json")
with open(report_path, "w", encoding="utf-8") as handle:
    json.dump(report, handle, ensure_ascii=False, indent=2)
print("CHURCH_OPTIMIZE_OK", out_glb, report["export"]["bytes"], "bytes", report["export"]["meshes"], "meshes", report["export"]["textures"], "textures")
print("CHURCH_TOTALS", json.dumps(total))
