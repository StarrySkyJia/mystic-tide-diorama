# -*- coding: utf-8 -*-
"""Build the 'mimic workshop' pixel-art demo scene in Blender (headless) and
export it as GLB for Godot.

Run:
    blender.exe -b -P build_blender_scene.py

Coordinate system: Blender Z-up. Floor at z=0, brick wall front face at
y=+1.6 (furnace niche cut into it), blob creature on the floor in front,
ribcage-cage flask standing to the right.
"""
import math
import os
import sys

import bmesh
import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
WS = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEX = os.path.join(WS, "assets", "textures")
OUT_GLB = os.path.join(WS, "assets", "meshes", "workshop.glb")
os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)

# ---------------------------------------------------------------- cleanup ---
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def rgb(r, g, b):
    return (r / 255.0, g / 255.0, b / 255.0, 1.0)


def solid_mat(name, color, roughness=0.9, emission=None, e_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = color
        bsdf.inputs["Emission Strength"].default_value = e_strength
    return m


def tex_mat(name, img_file, uv_scale=1.0, roughness=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(TEX, img_file))
    tex.image.colorspace_settings.name = "sRGB"
    tex.interpolation = "Closest"  # keep pixels crisp
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    coord = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(coord.outputs["UV"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = 0.1
    return m


def add_box(name, size, loc, mat=None, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
    if mat:
        o.data.materials.append(mat)
    return o


def add_plane(name, size, loc, mat=None):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2, size[1] / 2, 1)
    if mat:
        o.data.materials.append(mat)
    return o


def add_sphere(name, r, loc, mat=None, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=24, ring_count=16)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.shade_smooth()
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    if mat:
        o.data.materials.append(mat)
    return o


def add_cyl(name, r, depth, loc, mat=None, rot=(0, 0, 0), verts=24):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.active_object
    o.name = name
    if mat:
        o.data.materials.append(mat)
    return o


# ---------------------------------------------------------------- materials --
mat_floor = tex_mat("FloorTex", "floor.png", uv_scale=2.0)
mat_brick = tex_mat("BrickTex", "brick.png", uv_scale=2.0)
mat_brick_dark = tex_mat("BrickDark", "brick.png", uv_scale=1.0)
mat_fire = tex_mat("FireTex", "fire.png", uv_scale=1.0, roughness=1.0)
# make fire emissive
fbsdf = mat_fire.node_tree.nodes["Principled BSDF"]
nt = mat_fire.node_tree
nt.links.new(nt.nodes["Principled BSDF"].inputs["Base Color"].links[0].from_socket,
             fbsdf.inputs["Emission Color"]) if fbsdf.inputs["Base Color"].links else None
fbsdf.inputs["Emission Strength"].default_value = 4.5
fbsdf.inputs["Roughness"].default_value = 1.0

mat_blob = solid_mat("BlobGreen", rgb(95, 165, 62), roughness=0.85)
mat_dark = solid_mat("DarkEye", rgb(24, 20, 18), roughness=0.6)
mat_teal = solid_mat("Tear", rgb(126, 178, 224), roughness=0.5)
mat_bone = solid_mat("Bone", rgb(214, 194, 148), roughness=0.8)
mat_flask = solid_mat("FlaskGreen", rgb(110, 185, 125), roughness=0.35)
mat_wood = tex_mat("WoodTex", "wood.png", uv_scale=1.0)

# ------------------------------------------------------------------- floor ---
add_plane("Floor", (6, 6), (0, 1.0, 0), mat_floor)

# -------------------------------------------------------------------- wall ---
# wall with furnace arch cut out. Wall spans y in [1.6, 1.8].
wall = add_box("Wall", (6, 0.2, 3.0), (0, 1.7, 1.5), mat_brick)
# cutter: rectangular mouth + semicircular arch
cut1 = add_box("_cutMouth", (1.1, 0.5, 0.8), (0, 1.7, 0.4))
cut2 = bpy.ops.mesh.primitive_cylinder_add(radius=0.55, depth=0.5, location=(0, 1.7, 0.8), vertices=32)
cut2 = bpy.context.active_object
cut2.name = "_cutArch"
bpy.context.view_layer.objects.active = cut1
bpy.ops.object.modifier_add(type="BOOLEAN")
mod = cut1.modifiers[-1]
mod.operation = "UNION"
mod.object = cut2
bpy.ops.object.modifier_apply(modifier=mod.name)
bpy.data.objects.remove(cut2, do_unlink=True)
bpy.context.view_layer.objects.active = wall
bpy.ops.object.modifier_add(type="BOOLEAN")
mod = wall.modifiers[-1]
mod.operation = "DIFFERENCE"
mod.object = cut1
bpy.ops.object.modifier_apply(modifier=mod.name)
bpy.data.objects.remove(cut1, do_unlink=True)

# niche interior: side walls, top, dark floor, glowing fire back-plane
add_box("_nicheL", (0.06, 0.8, 1.4), (-0.56, 2.05, 0.7), mat_brick_dark)
add_box("_nicheR", (0.06, 0.8, 1.4), (0.56, 2.05, 0.7), mat_brick_dark)
add_box("_nicheTop", (1.2, 0.8, 0.06), (0, 2.05, 1.42), mat_brick_dark)
add_plane("NicheFloor", (1.15, 0.85), (0, 2.05, 0.005), mat_brick_dark)
fire = add_plane("Fire", (1.05, 1.0), (0, 2.42, 0.62), mat_fire)
fire.rotation_euler = (math.radians(90), 0, 0)  # stand up, facing -Y (camera)

# -------------------------------------------------------------- blob creature
BLOB = (0, 1.05, 0.30)
blob = add_sphere("Blob", 0.30, BLOB, mat_blob)
add_sphere("EyeL", 0.075, (BLOB[0] - 0.085, BLOB[1] - 0.252, BLOB[2] + 0.09), mat_dark, scale=(1, 0.5, 1.3))
add_sphere("EyeR", 0.075, (BLOB[0] + 0.085, BLOB[1] - 0.252, BLOB[2] + 0.09), mat_dark, scale=(1, 0.5, 1.3))
# tear streaks under the eyes
add_box("TearL", (0.024, 0.03, 0.15), (BLOB[0] - 0.085, BLOB[1] - 0.258, BLOB[2] - 0.03), mat_teal)
add_box("TearR", (0.024, 0.03, 0.15), (BLOB[0] + 0.085, BLOB[1] - 0.258, BLOB[2] - 0.03), mat_teal)
add_box("Mouth", (0.09, 0.03, 0.028), (BLOB[0], BLOB[1] - 0.268, BLOB[2] - 0.11), mat_dark)

# --------------------------------------------------- ribcage-cage flask prop --
CAGE = (0.92, 1.05, 0.0)
add_cyl("Stand", 0.11, 0.05, (CAGE[0], CAGE[1], 0.025), mat_bone)
add_sphere("Flask", 0.19, (CAGE[0], CAGE[1], 0.22), mat_flask)
add_cyl("Neck", 0.055, 0.18, (CAGE[0], CAGE[1], 0.42), mat_flask)
add_cyl("Cork", 0.062, 0.05, (CAGE[0], CAGE[1], 0.52), mat_bone)
for i, ang in enumerate((15, 105, 195, 285)):
    bpy.ops.mesh.primitive_torus_add(major_radius=0.22, minor_radius=0.032,
                                     location=(CAGE[0], CAGE[1], 0.22),
                                     rotation=(math.radians(90), 0, math.radians(ang)))
    rib = bpy.context.active_object
    rib.name = "Rib%d" % i
    rib.data.materials.append(mat_bone)
    # keep only the outward half (local +X), leaving a "C" that hugs the flask
    bm = bmesh.new()
    bm.from_mesh(rib.data)
    geoms = bm.verts, bm.edges, bm.faces
    del_faces = [f for f in bm.faces if f.calc_center_median().x < -0.001]
    bmesh.ops.delete(bm, geom=del_faces, context="FACES")
    bm.to_mesh(rib.data)
    bm.free()

# ------------------------------------------------------------------ export ---
# keep object transforms so each node keeps its own origin (needed for the
# per-node squash animation in Godot)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(
    filepath=OUT_GLB,
    export_format="GLB",
    export_yup=True,
    export_apply=True,
    export_animations=False,
    export_cameras=False,
)
print("GLB exported:", OUT_GLB)
