import bpy
import bmesh
import json
import os

SOURCE = r"D:\AI\Project\workSpace\mystic-sea\assets"
DEST = r"D:\AI\Project\godotGame\assets"
SOURCE_OUT = r"D:\AI\Project\godotGame\source"
REPORT_OUT = r"D:\AI\Project\godotGame\tools_out"
os.makedirs(DEST, exist_ok=True)
os.makedirs(SOURCE_OUT, exist_ok=True)
os.makedirs(REPORT_OUT, exist_ok=True)

# A compact, coherent palette: blue-black sea, lavender stone, muted moss,
# warm timber/sails, and a few concentrated portal accents.
PALETTE_HEX = [
    "#10121d", "#171a2a", "#202238", "#292b43", "#35364f", "#42435c",
    "#50516a", "#62627a", "#74748a", "#898898", "#a09eaa", "#b8b4bc",
    "#1c2130", "#26313c", "#35433f", "#465344", "#5a614c", "#71745b",
    "#2c2029", "#402a31", "#583732", "#70483a", "#895c43", "#a17250",
    "#b98c63", "#d0aa7a", "#e3c995", "#f1e1b5",
    "#241b34", "#342143", "#472a55", "#5d3468", "#75417c", "#8d508f",
    "#a464a4", "#bb7eb7", "#d09ac6", "#e2b8d7",
    "#43233f", "#682d58", "#923b78", "#bd4f98", "#e36fba", "#f49bd0",
    "#315465", "#47788a", "#6b9ca8", "#9bc3c5",
]
PALETTE = [tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) for h in PALETTE_HEX]


def pixelize_image(image, max_size):
    if image is None or image.size[0] == 0:
        return
    width, height = list(image.size)
    scale = min(1.0, max_size / max(width, height))
    new_size = (max(16, int(width * scale)), max(16, int(height * scale)))
    if tuple(image.size) != new_size:
        image.scale(*new_size)
    # Blender 5.x exposes an Image.pixels NumPy proxy through foreach_get.
    # A normal Python tuple is sufficient at these deliberately tiny sizes.
    pixels = list(image.pixels[:])
    indices = []
    for i in range(0, len(pixels), 4):
        rgb = [max(0, min(255, int(pixels[i + c] * 255 + 0.5))) for c in range(3)]
        nearest = min(range(len(PALETTE)), key=lambda p: (PALETTE[p][0] - rgb[0]) ** 2 * 3 + (PALETTE[p][1] - rgb[1]) ** 2 * 4 + (PALETTE[p][2] - rgb[2]) ** 2 * 2)
        indices.append(nearest)
    # Remove isolated dark/light texels instead of turning original texture
    # noise into permanent black pixels. Keep clusters of five or more intact.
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


def simplify_material(material):
    if not material or not material.use_nodes:
        return
    material.roughness = 0.95
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
    if principled:
        principled.inputs["Roughness"].default_value = 0.95
        principled.inputs["Metallic"].default_value = 0.0
        if "Specular IOR Level" in principled.inputs:
            principled.inputs["Specular IOR Level"].default_value = 0.0
        for socket_name in ["Normal", "Roughness", "Metallic", "Emission Color", "Emission Strength"]:
            socket = principled.inputs.get(socket_name)
            if socket:
                for link in list(socket.links):
                    links.remove(link)
    for node in nodes:
        if node.type == "TEX_IMAGE" and node.image:
            node.interpolation = "Closest"
            size = 128 if max(node.image.size) >= 512 else 96 if max(node.image.size) >= 256 else 64
            pixelize_image(node.image, size)


def audit_mesh(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    result = {
        "vertices": len(bm.verts),
        "faces": len(bm.faces),
        "boundary_edges": sum(1 for edge in bm.edges if edge.is_boundary),
        "non_manifold_edges": sum(1 for edge in bm.edges if not edge.is_manifold),
    }
    bm.free()
    return result


def clean_mesh(obj, hole_edge_limit=0):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    # glTF splits vertices at UV/normal seams. Welding first is essential:
    # decimating those split islands is what creates many tiny open cracks.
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
    # Island pieces are solid rocks/coral/tentacles, so closing every boundary
    # is safe and also caps their hidden undersides. Boat and sail retain large
    # intentional openings; only their tiny loops are closed.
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


def decimate_object(obj, ratio):
    before = audit_mesh(obj.data)
    hole_limit = 12 if obj.name in ["tripo_part_3", "tripo_part_5"] else 0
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
report = {"source": SOURCE, "palette": PALETTE_HEX, "exports": {}}

environment_collection, environment = import_collection("environment.glb", "Mystic_Island_Pixel")
boat_collection, boat = import_collection("boat.glb", "Mystic_Boat_Pixel")

stats = []
for obj in environment + boat:
    original = len(obj.data.vertices)
    if obj.name == "tripo_part_2":
        ratio = 0.040
    elif obj.name == "tripo_part_1":
        ratio = 0.035
    elif obj.name == "tripo_part_3":
        ratio = 0.060
    elif obj.name == "tripo_part_5":
        ratio = 0.10
    elif obj.name in ["tripo_part_15", "tripo_part_16"]:
        ratio = 0.40
    elif obj.name in ["tripo_part_6", "tripo_part_7"]:
        ratio = 0.070
    else:
        ratio = 0.080
    geometry_report = decimate_object(obj, ratio)
    for material in obj.data.materials:
        simplify_material(material)
    stats.append({"name": obj.name, "vertices_before": original, "vertices_after": len(obj.data.vertices), "polygons_after": len(obj.data.polygons), "ratio": ratio, "geometry": geometry_report})

# Export the two reusable assets independently while preserving source transforms.
for filename, collection, meshes in [
    ("mystic_island_pixel.glb", environment_collection, environment),
    ("mystic_boat_pixel.glb", boat_collection, boat),
]:
    bpy.ops.object.select_all(action="DESELECT")
    for obj in collection.all_objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    path = os.path.join(DEST, filename)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_cameras=False,
        export_lights=False,
    )
    report["exports"][filename] = {"bytes": os.path.getsize(path), "meshes": len(meshes)}

# Keep an editable Blender source with both clean collections.
bpy.ops.object.select_all(action="DESELECT")
bpy.context.scene.render.engine = "BLENDER_EEVEE"
blend_path = os.path.join(SOURCE_OUT, "mystic_island_pixel.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path)
report["blend_source"] = blend_path
report["stats"] = stats
report["vertices_before"] = sum(s["vertices_before"] for s in stats)
report["vertices_after"] = sum(s["vertices_after"] for s in stats)
report_path = os.path.join(REPORT_OUT, "mystic_optimization_report.json")
with open(report_path, "w", encoding="utf-8") as handle:
    json.dump(report, handle, ensure_ascii=False, indent=2)
print("MYSTIC_OPTIMIZED", json.dumps({"before": report["vertices_before"], "after": report["vertices_after"], "exports": report["exports"], "blend": blend_path}, ensure_ascii=False))
