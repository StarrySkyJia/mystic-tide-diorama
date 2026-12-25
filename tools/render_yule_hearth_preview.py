"""Neutral daylight A/B renders of the raw FBX vs optimised .blend (EEVEE)."""
import bpy
import math
import os
import sys
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "tools_out", "yule_hearth")
FBX = os.path.join(ROOT, "source", "yule_hearth_src", "raw", "手动拆分部件.fbx")
BLEND = os.path.join(ROOT, "source", "yule_hearth_pixel.blend")
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MODE = args[0] if args else "optimized"
os.makedirs(OUT, exist_ok=True)
if MODE == "raw":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=FBX)
else:
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    coll = bpy.data.collections.get("00_BASELINE_RAW_DoNotExport")
    if coll:
        coll.hide_render = True
        bpy.data.collections.remove(coll)
scene = bpy.context.scene
world = bpy.data.worlds.new("NeutralAB_World")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.035, 0.045, 0.075, 1.0)
bg.inputs[1].default_value = 0.55

def add_light(name, kind, energy, color, rotation):
    data = bpy.data.lights.new(name, kind)
    data.energy = energy
    data.color = color
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    obj.rotation_euler = rotation
    return obj

add_light("AB_Key", "SUN", 2.8, (1.0, 0.93, 0.84), (math.radians(52), 0, math.radians(-32)))
add_light("AB_Fill", "SUN", 1.1, (0.58, 0.72, 1.0), (math.radians(64), 0, math.radians(130)))
cam_data = bpy.data.cameras.new("AB_Cam")
cam = bpy.data.objects.new("AB_Cam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
cam_data.type = "ORTHO"
scene.render.engine = "BLENDER_EEVEE"
scene.render.resolution_x = 900
scene.render.resolution_y = 900
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.film_transparent = False
scene.view_settings.view_transform = "Standard"
try:
    scene.eevee.taa_render_samples = 32
except Exception:
    pass
views = {
    "front": ((0.0, -3.0, 0.46), (0.0, 0.0, 0.42), 1.20),
    "iso": ((1.42, -2.7, 1.22), (0.0, 0.0, 0.36), 1.32),
}
for label, (location, target, scale) in views.items():
    cam.location = Vector(location)
    cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam_data.ortho_scale = scale
    scene.render.filepath = os.path.join(OUT, f"{MODE}_{label}.png")
    bpy.ops.render.render(write_still=True)
    print("YULE_RENDER", MODE, label, scene.render.filepath)
