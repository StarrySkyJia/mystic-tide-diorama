# -*- coding: utf-8 -*-
"""Read-only source audit and a fast textured overview of the remaining GLB."""

import json
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT.parent / "workSpace" / "mystic-sea" / "assets" / "scene_c.glb"
OUT = ROOT / "tools_out" / "scene_c"
OUT.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE))
objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
report = {"source": str(SOURCE), "mesh_count": len(objects), "meshes": []}
points = []
for obj in objects:
    bounds = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    points.extend(bounds)
    minimum = [min(point[i] for point in bounds) for i in range(3)]
    maximum = [max(point[i] for point in bounds) for i in range(3)]
    materials = []
    for slot in obj.material_slots:
        material = slot.material
        if not material:
            continue
        images = []
        if material.use_nodes:
            for node in material.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image:
                    images.append({"name": node.image.name, "size": list(node.image.size)})
        materials.append({"name": material.name, "images": images})
    entry = {
        "name": obj.name,
        "vertices": len(obj.data.vertices),
        "triangles": sum(max(1, len(face.vertices) - 2) for face in obj.data.polygons),
        "bounds_min": minimum,
        "bounds_max": maximum,
        "materials": materials,
    }
    report["meshes"].append(entry)
    print("SCENE_C_PART", obj.name, entry["vertices"], entry["triangles"], "bounds", minimum, maximum)

minimum = Vector([min(point[i] for point in points) for i in range(3)])
maximum = Vector([max(point[i] for point in points) for i in range(3)])
center = (minimum + maximum) * 0.5
extent = max(maximum - minimum)
report["bounds"] = {"min": list(minimum), "max": list(maximum), "center": list(center), "extent": extent}

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "TEXTURE"
scene.display.shading.show_shadows = True
scene.display.shading.show_cavity = True
scene.display.shading.cavity_type = "BOTH"
scene.display.shading.curvature_ridge_factor = 1.2
scene.display.shading.curvature_valley_factor = 1.0
scene.display.shading.background_type = "WORLD"
if scene.world is None:
    scene.world = bpy.data.worlds.new("AuditWorld")
scene.world.color = (0.025, 0.035, 0.055)
scene.render.resolution_x = 720
scene.render.resolution_y = 540
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.film_transparent = False
camera_data = bpy.data.cameras.new("SourceOverview")
camera = bpy.data.objects.new("SourceOverview", camera_data)
scene.collection.objects.link(camera)
camera.location = center + Vector((1.0, -1.15, 0.82)) * extent * 1.35
camera.rotation_euler = (center - camera.location).to_track_quat("-Z", "Y").to_euler()
camera_data.type = "ORTHO"
camera_data.ortho_scale = extent * 1.18
camera_data.clip_end = extent * 20.0
scene.camera = camera
scene.render.filepath = str(OUT / "source_overview.png")
bpy.ops.render.render(write_still=True)
(OUT / "source_audit.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
print("SCENE_C_AUDIT_OK", len(objects), "meshes", "extent", extent)
