# -*- coding: utf-8 -*-
"""Render the untouched source GLB in Blender for the A/B baseline, and
optionally a per-part identification sheet.

Run:
    blender.exe -b --python tools/render_church_baseline.py
Outputs to tools_out/before/.
"""
import math
import os

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(os.path.dirname(ROOT), "workSpace", "mystic-sea", "assets", "scene_b.glb")
OUT = os.path.join(ROOT, "tools_out", "before")
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SOURCE)
scene = bpy.context.scene
meshes = [o for o in scene.objects if o.type == "MESH"]

# Neutral warm morning studio that approximates the original scene's mood.
world = bpy.data.worlds.new("BaselineWorld")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.56, 0.55, 0.54, 1.0)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.85
scene.world = world

sun_data = bpy.data.lights.new("BaselineSun", "SUN")
sun_data.energy = 3.2
sun_data.color = (1.0, 0.9, 0.76)
sun_data.angle = math.radians(4.0)
sun = bpy.data.objects.new("BaselineSun", sun_data)
scene.collection.objects.link(sun)
sun.rotation_euler = (math.radians(48), math.radians(-8), math.radians(28))

fill_data = bpy.data.lights.new("BaselineFill", "SUN")
fill_data.energy = 1.1
fill_data.color = (0.66, 0.78, 1.0)
fill_data.use_shadow = False
fill = bpy.data.objects.new("BaselineFill", fill_data)
scene.collection.objects.link(fill)
fill.rotation_euler = (math.radians(58), math.radians(10), math.radians(-145))

cam_data = bpy.data.cameras.new("BaselineCam")
cam_data.type = "ORTHO"
cam = bpy.data.objects.new("BaselineCam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

scene.render.resolution_x = 900
scene.render.resolution_y = 900
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.film_transparent = False
scene.view_settings.view_transform = "Standard"
try:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
except Exception:
    scene.render.engine = "BLENDER_EEVEE"


def aim(camera, target, direction, ortho_scale):
    d = Vector(direction).normalized()
    camera.location = Vector(target) + d * 4.0
    camera.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    camera.data.ortho_scale = ortho_scale


def render(path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("BASELINE_RENDER", path, os.path.getsize(path) if os.path.exists(path) else "MISSING")


center = (0.0, 0.0, 0.0)
aim(cam, center, (1.0, -1.25, 0.85), 1.42)
render(os.path.join(OUT, "source_front_3q.png"))
aim(cam, center, (-1.25, 1.0, 0.8), 1.42)
render(os.path.join(OUT, "source_back_3q.png"))
aim(cam, center, (0.0, -1.0, 0.08), 1.42)
render(os.path.join(OUT, "source_front.png"))
aim(cam, center, (0.0, -1.0, 1.4), 1.42)
render(os.path.join(OUT, "source_top.png"))

# Per-part diagnostics: isolate each mesh and render a small Workbench card.
part_dir = os.path.join(OUT, "parts")
os.makedirs(part_dir, exist_ok=True)
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "TEXTURE"
scene.display.shading.show_shadows = False
scene.display.shading.show_cavity = True
scene.render.resolution_x = 300
scene.render.resolution_y = 300
for obj in meshes:
    for other in meshes:
        other.hide_render = other is not obj
    corners = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    lo = Vector((min(c[i] for c in corners) for i in range(3)))
    hi = Vector((max(c[i] for c in corners) for i in range(3)))
    mid = (lo + hi) * 0.5
    size = max((hi - lo).length * 0.95, 0.03)
    aim(cam, mid, (1.0, -1.25, 0.85), size)
    render(os.path.join(part_dir, obj.name + ".png"))
print("BASELINE_DONE")
