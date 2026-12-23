# -*- coding: utf-8 -*-
"""Sunlit Atoll (Tropical Diorama) - original low-poly pixel scene, built in Blender.

Run: blender.exe -b -P tools/build_sunlit_atoll.py
All geometry is authored from code; six palette-limited textures come from
tools/generate_atoll_textures.py. No stock/downloaded mesh and no animal geometry.
Blender Z-up -> glTF/Godot: (x, y, z) -> (x, z, -y).
Stage coordinates: s=screen right, c=toward camera, h=up.
"""
from __future__ import annotations
import hashlib
import json
import math
import random
from pathlib import Path
import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent.parent
ASSET_DIR = ROOT / "assets" / "sunlit_atoll"
SOURCE_DIR = ROOT / "source"
DIAG_DIR = ROOT / "tools_out"
for folder in (ASSET_DIR, SOURCE_DIR, DIAG_DIR):
    folder.mkdir(parents=True, exist_ok=True)
BLEND_PATH = SOURCE_DIR / "sunlit_atoll_pixel.blend"
GLB_PATH = ASSET_DIR / "atoll_pixel.glb"
AUDIT_PATH = DIAG_DIR / "sunlit_atoll_audit.json"
# The generated audit is also published beside the tracked design report so
# the budget/topology evidence is versioned with the source, not only in the
# git-ignored tools_out working folder.
PUBLISHED_AUDIT_PATH = ROOT / "docs" / "sunlit_atoll_audit.json"
COS_T, SIN_T = 0.766, 0.643
ROT = math.atan2(SIN_T, COS_T)
WATER_H = 0.592
WATER_RADIUS = 4.95 * 0.972
TRI_BUDGET = 12000
VERT_BUDGET = 8000

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
coll = scene.collection
PARTS = []
PART_META = {}
materials = {}


def stage_world(s, c, z=0.0):
    return (COS_T * s + SIN_T * c, SIN_T * s - COS_T * c, z)


def linear_colour(hex_colour):
    vals = []
    for i in (1, 3, 5):
        v = int(hex_colour[i:i + 2], 16) / 255.0
        vals.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (vals[0], vals[1], vals[2], 1.0)


def textured_material(name, filename, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.roughness = roughness
    mat.metallic = 0.0
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
    image = bpy.data.images.load(str(ASSET_DIR / filename), check_existing=False)
    image.colorspace_settings.name = "sRGB"
    image.pack()
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.interpolation = "Closest"
    tex.extension = "REPEAT"
    tex.location = (-340, 180)
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    materials[name] = mat
    return mat


def flat_material(name, hex_colour, roughness=0.9, emission=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.roughness = roughness
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = linear_colour(hex_colour)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
    if emission > 0.0:
        bsdf.inputs["Emission Color"].default_value = linear_colour(hex_colour)
        bsdf.inputs["Emission Strength"].default_value = emission
    materials[name] = mat
    return mat


MAT = {
    "limestone": textured_material("AtollLimestone", "atoll_limestone.png", 0.95),
    "moss": textured_material("AtollMoss", "atoll_moss.png", 0.96),
    "palm_leaf": textured_material("AtollPalmLeaf", "atoll_palm_leaf.png", 0.86),
    "teal_blade": textured_material("AtollTealBlade", "atoll_teal_blade.png", 0.86),
    "trunk": textured_material("AtollPalmTrunk", "atoll_palm_trunk.png", 0.93),
    "basin": textured_material("AtollBasin", "atoll_basin.png", 0.90),
    "water_placeholder": flat_material("AtollWater", "#2bb8d4", 0.32),
    "petal_white": flat_material("AtollPetalWhite", "#fffdf0", 0.88),
    "petal_coral": flat_material("AtollPetalCoral", "#ff9180", 0.88),
    "gold": flat_material("AtollBlossomGold", "#ffd95a", 0.80, 0.12),
    "coconut": flat_material("AtollCoconut", "#99683d", 0.94),
}


def new_mesh_object(name, verts, faces, uvs, material, loc=(0.0, 0.0, 0.0), rot=0.0, smooth=False, kind="rock", group=""):
    mesh = bpy.data.meshes.new(name + "_mesh")
    mesh.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
    mesh.update()
    if uvs is not None:
        layer = mesh.uv_layers.new(name="UVMap")
        for loop in mesh.loops:
            uv = uvs[loop.vertex_index]
            layer.data[loop.index].uv = (float(uv[0]), float(uv[1]))
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    if material is not None:
        mesh.materials.append(material)
    if smooth:
        for poly in mesh.polygons:
            poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    coll.objects.link(obj)
    obj.location = Vector(loc)
    obj.rotation_euler = (0.0, 0.0, rot)
    PARTS.append(obj)
    PART_META[name] = {"kind": kind, "group": group}
    return obj


# ---------------------------------------------------------------------------
# Closed faceted rock spires: stacked irregular rings with a lifted top fan.
# ---------------------------------------------------------------------------
# The crown narrows in two stepped shoulders so the moss canopy reads as a
# draped, overhanging meadow instead of a smooth egg-shaped dome.
PROFILE_CROWN = [(0.00, 0.78), (0.10, 0.95), (0.26, 1.058), (0.43, 1.085), (0.58, 1.035), (0.71, 0.985), (0.82, 0.895), (0.915, 0.775), (0.968, 0.68), (1.00, 0.565)]
PROFILE_SHOULDER = [(0.00, 0.80), (0.12, 0.99), (0.33, 1.06), (0.55, 1.035), (0.75, 0.95), (0.90, 0.81), (0.975, 0.64), (1.00, 0.48)]
PROFILE_ROUND = [(0.00, 0.82), (0.15, 1.00), (0.38, 1.06), (0.62, 1.02), (0.82, 0.88), (0.94, 0.70), (1.00, 0.44)]
PROFILE_STOUT = [(0.00, 0.84), (0.16, 1.00), (0.40, 1.055), (0.64, 0.97), (0.84, 0.78), (0.95, 0.60), (1.00, 0.38)]


def add_spire(name, s, c, bottom, top, rx, ry, profile, segments, seed, lean=(0.0, 0.0), twist=0.10, wobble=0.085, group="cliff"):
    rng = random.Random(seed)
    phases = [rng.random() * math.tau for _ in range(5)]
    verts, uvs, faces = [], [], []
    ru, rv = 2.0, 1.45
    v_shift = rng.random()
    lx, lz = lean[0], -lean[1]
    for j, (t, rs) in enumerate(profile):
        z = bottom + (top - bottom) * t
        cx = lx * (t ** 1.35)
        cy = lz * (t ** 1.35)
        peak_jitter = 0.0 if j in (0, len(profile) - 1) else (top - bottom) * 0.014
        for i in range(segments):
            angle = math.tau * i / segments + twist * t
            mod = 1.0 + wobble * (0.55 * math.sin(3 * angle + phases[0]) + 0.30 * math.sin(5 * angle + phases[1] + j * 0.44) + 0.15 * math.sin(2 * angle + phases[2] + j * 0.7)) + rng.uniform(-0.040, 0.040)
            verts.append((cx + rx * rs * mod * math.cos(angle), cy + ry * rs * mod * math.sin(angle), z + rng.uniform(-peak_jitter, peak_jitter)))
            uvs.append((ru * i / segments + rng.uniform(-0.03, 0.03), rv * t + v_shift))
    bottom_index = len(verts)
    verts.append((0.0, 0.0, bottom))
    uvs.append((ru * 0.5, v_shift))
    top_index = len(verts)
    verts.append((lx, lz, top + (top - bottom) * 0.012))
    uvs.append((ru * 0.5, rv + v_shift))
    for j in range(len(profile) - 1):
        for i in range(segments):
            i2 = (i + 1) % segments
            a = j * segments + i
            b = j * segments + i2
            c2 = (j + 1) * segments + i2
            d = (j + 1) * segments + i
            faces.append((a, b, c2, d))
    last = (len(profile) - 1) * segments
    for i in range(segments):
        i2 = (i + 1) % segments
        faces.append((bottom_index, i2, i))
        faces.append((top_index, last + i, last + i2))
    loc = stage_world(s, c, 0.0)
    return new_mesh_object(name, verts, faces, uvs, MAT["limestone"], loc=loc, rot=ROT, smooth=False, kind="spire", group=group)


def triangulate_and_recalc(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    ngons = [f for f in bm.faces if len(f.verts) > 3]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def tri_count(mesh):
    return sum(max(1, len(poly.vertices) - 2) for poly in mesh.polygons)


# ---------------------------------------------------------------------------
# Main massif and the carved-through sea arch.
# ---------------------------------------------------------------------------
crown = add_spire("Cliff_CrownMain", -0.28, 0.12, -0.15, 4.86, 2.05, 1.60, PROFILE_CROWN, 18, 101, lean=(0.05, 0.02), twist=0.13, wobble=0.078, group="massif")
crown_before_tris = tri_count(crown.data)
cutter_center = stage_world(-0.42, 0.93, 1.27)
bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1.0, location=cutter_center, rotation=(0.0, 0.0, ROT))
cutter = bpy.context.active_object
cutter.name = "_TunnelCutter"
cutter.scale = (0.635, 1.78, 0.94)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
modifier = crown.modifiers.new("Hand-carved sea arch", "BOOLEAN")
modifier.operation = "DIFFERENCE"
modifier.solver = "EXACT"
modifier.object = cutter
bpy.ops.object.select_all(action="DESELECT")
crown.select_set(True)
bpy.context.view_layer.objects.active = crown
bpy.ops.object.modifier_apply(modifier=modifier.name)
bpy.data.objects.remove(cutter, do_unlink=True)
triangulate_and_recalc(crown)
crown_after_tris = tri_count(crown.data)
assert crown_after_tris > 100, "Boolean sea-arch carve unexpectedly removed the crown"

add_spire("Cliff_LeftShoulder", -1.95, 0.15, -0.25, 3.72, 1.30, 1.35, PROFILE_SHOULDER, 12, 202, lean=(-0.12, 0.0), twist=0.13, wobble=0.08, group="massif")
add_spire("Cliff_FarLeft", -3.10, 0.35, -0.25, 2.06, 1.15, 1.20, PROFILE_ROUND, 11, 203, lean=(-0.11, 0.05), twist=0.10, wobble=0.085, group="massif")
add_spire("Cliff_RightShoulder", 1.40, -0.35, -0.20, 4.06, 1.28, 1.26, PROFILE_SHOULDER, 13, 204, lean=(0.13, -0.04), twist=0.14, wobble=0.082, group="massif")
add_spire("Cliff_RightOuterWing", 2.62, 0.10, -0.25, 2.36, 1.05, 1.10, PROFILE_ROUND, 11, 205, lean=(0.10, 0.0), twist=0.10, wobble=0.085, group="massif")
add_spire("Cliff_RightFrontButtress", 1.74, 1.20, -0.20, 2.74, 0.82, 0.80, PROFILE_SHOULDER, 11, 206, lean=(0.05, 0.05), twist=0.10, wobble=0.08, group="massif")
add_spire("Cliff_FrontMossRock", 0.36, 2.38, -0.20, 1.34, 0.84, 0.80, PROFILE_STOUT, 12, 207, lean=(0.03, 0.07), twist=0.08, wobble=0.09, group="foreground")
add_spire("Cliff_LeftRearTerrace", -2.58, 1.55, -0.22, 1.52, 0.80, 0.78, PROFILE_STOUT, 11, 208, lean=(-0.05, 0.03), twist=0.09, wobble=0.085, group="foreground")
add_spire("Cliff_FrontLeftGarden", -4.32, 1.48, -0.22, 1.27, 0.74, 0.71, PROFILE_STOUT, 11, 209, lean=(-0.05, 0.04), twist=0.10, wobble=0.085, group="foreground")
add_spire("Cliff_RightSeaStack", 4.55, 1.25, -0.24, 1.96, 0.81, 0.78, PROFILE_ROUND, 12, 210, lean=(0.08, 0.0), twist=0.11, wobble=0.085, group="sea_stack")
add_spire("Cliff_RightSeaStackShard", 5.12, 1.62, -0.20, 1.08, 0.38, 0.35, PROFILE_STOUT, 9, 211, lean=(0.03, 0.02), twist=0.06, wobble=0.08, group="sea_stack")


# ---------------------------------------------------------------------------
# Rounded icosahedral reef pebbles (closed, low-poly worn stones).
# ---------------------------------------------------------------------------
def add_pebble(name, s, c, top, rx, ry, rz, seed, rot_offset=0.0, subdiv=2, group="reef_pebble"):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    rng = random.Random(seed)
    phases = [rng.random() * math.tau for _ in range(5)]
    for v in bm.verts:
        d = v.co.normalized()
        mod = 1.0 + 0.14 * math.sin(3.2 * d.x + phases[0]) * math.sin(2.7 * d.y + phases[1]) + 0.08 * math.sin(4.5 * d.y + d.z * 2.1 + phases[2]) + rng.uniform(-0.055, 0.055)
        v.co = Vector((d.x * rx * mod, d.y * ry * mod, d.z * rz * mod))
    verts, uvs, faces = [], [], []
    for v in bm.verts:
        verts.append(tuple(v.co))
        nx, ny, nz = v.co.x / rx, v.co.y / ry, v.co.z / rz
        u = (math.atan2(ny, nx) / math.tau + 0.5) * 2.0 + phases[3]
        denom = max(1e-6, math.sqrt(nx * nx + ny * ny + nz * nz))
        w = (math.asin(max(-1.0, min(1.0, nz / denom))) / math.pi + 0.5) * 1.5
        uvs.append((u, w))
    bm.verts.index_update()
    for f in bm.faces:
        faces.append([v.index for v in f.verts])
    bm.free()
    loc = stage_world(s, c, top - rz)
    return new_mesh_object(name, verts, faces, uvs, MAT["limestone"], loc=loc, rot=ROT + rot_offset, smooth=False, kind="pebble", group=group)


add_pebble("ReefPebble_Warm", 3.58, 2.08, 0.98, 0.43, 0.37, 0.41, 301, -0.25)
add_pebble("ReefPebble_West", -1.42, 2.46, 0.83, 0.31, 0.27, 0.29, 302, 0.6)
add_pebble("ReefPebble_Center", 1.45, 2.80, 0.79, 0.25, 0.24, 0.22, 303, 0.2)
add_pebble("ReefPebble_East", 3.94, 2.94, 0.76, 0.21, 0.20, 0.19, 304, -0.6)


# ---------------------------------------------------------------------------
# Pillowy moss caps with scalloped skirts and analytic top surface for flowers.
# ---------------------------------------------------------------------------
ZF_TABLE = [(0.0, 0.47), (0.36, 0.445), (0.64, 0.33), (0.86, 0.14), (1.0, -0.15)]


def dome_zf(rho):
    rho = max(0.0, min(1.0, rho))
    for (r0, z0), (r1, z1) in zip(ZF_TABLE, ZF_TABLE[1:]):
        if rho <= r1:
            k = (rho - r0) / (r1 - r0)
            return z0 + (z1 - z0) * k
    return ZF_TABLE[-1][1]


def add_moss_cap(name, s, c, top_z, rx, ry, thickness, seed, segments=15, group="moss_cap"):
    rng = random.Random(seed)
    phases = [rng.random() * math.tau for _ in range(4)]
    theta0 = rng.random() * math.tau
    verts = [(0.0, 0.0, top_z + thickness * 0.475)]
    uvs = [(0.57, 0.57)]
    faces = []
    rings = [(0.36, 0.445), (0.64, 0.33), (0.86, 0.14), (1.0, -0.15), (1.045, -0.48)]
    for j, (rho, zf) in enumerate(rings):
        for i in range(segments):
            theta = theta0 + math.tau * i / segments
            lobes = 1.0 + 0.088 * math.sin(3 * theta + phases[0]) + 0.055 * math.sin(5 * theta + phases[1]) + 0.030 * math.sin(2 * theta + phases[2])
            lx = rx * rho * lobes * math.cos(theta)
            ly = ry * rho * lobes * math.sin(theta)
            z = top_z + thickness * (zf + 0.075 * math.sin(4 * theta + phases[3]) * (rho ** 1.7))
            if j >= 2:
                z += rng.uniform(-0.035, 0.035) * thickness
            verts.append((lx, ly, z))
            uvs.append((0.5 + (lx / rx) * 0.84 + phases[0] * 0.03, 0.5 + (ly / ry) * 0.84 + phases[1] * 0.03))
    for i in range(segments):
        i2 = (i + 1) % segments
        faces.append((0, 1 + i, 1 + i2))
    for j in range(len(rings) - 1):
        for i in range(segments):
            i2 = (i + 1) % segments
            a = 1 + j * segments + i
            b = 1 + j * segments + i2
            c2 = 1 + (j + 1) * segments + i2
            d = 1 + (j + 1) * segments + i
            faces.append((a, b, c2, d))
    under_index = len(verts)
    verts.append((0.0, 0.0, top_z - thickness * 0.57))
    uvs.append((0.5, 0.5))
    last = 1 + (len(rings) - 1) * segments
    for i in range(segments):
        i2 = (i + 1) % segments
        faces.append((under_index, last + i2, last + i))
    loc = stage_world(s, c, 0.0)
    obj = new_mesh_object(name, verts, faces, uvs, MAT["moss"], loc=loc, rot=ROT, smooth=False, kind="moss_cap", group=group)
    return {"object": obj, "s": s, "c": c, "top_z": top_z, "rx": rx, "ry": ry, "thickness": thickness}


moss_caps = {}
moss_caps["crown"] = add_moss_cap("Moss_Crown", -0.255, 0.11, 4.735, 1.67, 1.50, 0.56, 401, 17)
moss_caps["left_shoulder"] = add_moss_cap("Moss_LeftShoulder", -2.04, 0.14, 3.765, 0.80, 0.76, 0.32, 402, 13)
moss_caps["far_left"] = add_moss_cap("Moss_FarLeft", -3.20, 0.34, 2.075, 0.66, 0.62, 0.27, 403, 12)
moss_caps["right_shoulder"] = add_moss_cap("Moss_RightShoulder", 1.47, -0.335, 4.075, 0.86, 0.82, 0.33, 404, 13)
moss_caps["right_wing"] = add_moss_cap("Moss_RightWing", 2.70, 0.12, 2.355, 0.72, 0.68, 0.29, 405, 13)
moss_caps["right_buttress"] = add_moss_cap("Moss_RightButtress", 1.78, 1.18, 2.755, 0.67, 0.64, 0.27, 406, 13)
moss_caps["front_rock"] = add_moss_cap("Moss_FrontRock", 0.39, 2.34, 1.385, 0.91, 0.84, 0.395, 407, 15)
moss_caps["left_terrace"] = add_moss_cap("Moss_LeftTerrace", -2.60, 1.545, 1.585, 0.70, 0.66, 0.29, 408, 13)
moss_caps["left_garden"] = add_moss_cap("Moss_LeftGarden", -4.35, 1.47, 1.32, 0.66, 0.62, 0.27, 409, 12)
moss_caps["sea_stack"] = add_moss_cap("Moss_SeaStack", 4.62, 1.23, 1.995, 0.72, 0.68, 0.285, 410, 13)


# ---------------------------------------------------------------------------
# Tiny geometric blossoms: 5 diamond petals + raised 6-gon gold eye.
# ---------------------------------------------------------------------------
PETALS = {"white": {"verts": [], "faces": []}, "coral": {"verts": [], "faces": []}}
CENTERS = {"verts": [], "faces": []}


def push_blossom(pos, radius, bucket, phase, petals_n=5):
    target = PETALS[bucket]
    # `phase` comes from the caller's explicitly seeded RNG. Never draw from
    # the global random stream here: blossom rotation used to vary between
    # otherwise identical script runs, changing GLB bytes and frame hashes.
    for k in range(petals_n):
        a = phase + math.tau * k / petals_n
        d = Vector((math.cos(a), math.sin(a), 0.0))
        p = Vector((-math.sin(a), math.cos(a), 0.0))
        base = len(target["verts"])
        pts = [pos + d * radius * 0.10 + Vector((0, 0, 0.020)), pos + d * radius * 0.55 + p * radius * 0.36 + Vector((0, 0, 0.016)), pos + d * radius * 1.00 + Vector((0, 0, 0.011)), pos + d * radius * 0.55 - p * radius * 0.36 + Vector((0, 0, 0.022))]
        target["verts"].extend(tuple(v) for v in pts)
        target["faces"].append((base, base + 1, base + 2, base + 3))
    base = len(CENTERS["verts"])
    CENTERS["verts"].append(tuple(pos + Vector((0, 0, 0.038))))
    for k in range(6):
        a = phase + math.tau * k / 6
        rr = radius * 0.31
        CENTERS["verts"].append(tuple(pos + Vector((math.cos(a) * rr, math.sin(a) * rr, 0.037))))
    for k in range(6):
        CENTERS["faces"].append((base, base + 1 + k, base + 1 + ((k + 1) % 6)))


def scatter_blossoms(cap, seed, white, coral):
    rng = random.Random(seed)
    top_z, thickness, rx, ry, s, c = cap["top_z"], cap["thickness"], cap["rx"], cap["ry"], cap["s"], cap["c"]
    ground = Vector(stage_world(s, c, 0.0))
    for bucket, count in (("white", white), ("coral", coral)):
        for _ in range(count):
            rho = rng.uniform(0.10, 0.73)
            angle = rng.uniform(0.0, math.tau)
            dx = rx * rho * math.cos(angle)
            dy = ry * rho * math.sin(angle)
            wx = dx * COS_T - dy * SIN_T
            wy = dx * SIN_T + dy * COS_T
            z = top_z + thickness * dome_zf(rho) + 0.052
            pos = Vector((ground.x + wx, ground.y + wy, z))
            radius = rng.uniform(0.098, 0.132) if bucket == "white" else rng.uniform(0.078, 0.100)
            push_blossom(pos, radius, bucket, rng.uniform(0.0, math.tau), 5)


scatter_blossoms(moss_caps["crown"], 501, white=8, coral=3)
scatter_blossoms(moss_caps["left_shoulder"], 502, white=3, coral=1)
scatter_blossoms(moss_caps["far_left"], 503, white=2, coral=1)
scatter_blossoms(moss_caps["right_shoulder"], 504, white=4, coral=2)
scatter_blossoms(moss_caps["right_wing"], 505, white=2, coral=1)
scatter_blossoms(moss_caps["right_buttress"], 506, white=3, coral=1)
scatter_blossoms(moss_caps["front_rock"], 507, white=5, coral=2)
scatter_blossoms(moss_caps["left_terrace"], 508, white=3, coral=1)
scatter_blossoms(moss_caps["left_garden"], 509, white=2, coral=1)
scatter_blossoms(moss_caps["sea_stack"], 510, white=3, coral=1)
new_mesh_object("Blossoms_WhitePetals", PETALS["white"]["verts"], PETALS["white"]["faces"], None, MAT["petal_white"], kind="blossom", group="blossoms")
new_mesh_object("Blossoms_CoralPetals", PETALS["coral"]["verts"], PETALS["coral"]["faces"], None, MAT["petal_coral"], kind="blossom", group="blossoms")
new_mesh_object("Blossoms_GoldCenters", CENTERS["verts"], CENTERS["faces"], None, MAT["gold"], kind="blossom", group="blossoms")


# ---------------------------------------------------------------------------
# Curved segmented palm trunks and banana-like folded fronds.
# ---------------------------------------------------------------------------
def add_palm_trunk(name, base, crown, bend, r_base, r_tip, levels=12, sides=8, group="palm"):
    verts, uvs, faces = [], [], []

    def centre(t):
        k = math.sin(math.pi * t)
        return (base[0] + (crown[0] - base[0]) * t + bend[0] * k, base[1] + (crown[1] - base[1]) * t + bend[1] * k, base[2] + (crown[2] - base[2]) * t + bend[2] * k)

    for j in range(levels + 1):
        t = j / levels
        cs, cc, ch = centre(t)
        lx, ly, lz = cs - base[0], -(cc - base[1]), ch - base[2]
        radius = r_base + (r_tip - r_base) * t
        radius *= 1.0 + 0.27 * (1.0 - t) ** 5
        radius *= 1.0 + (0.052 if j % 2 == 0 else -0.024)
        for i in range(sides):
            a = math.tau * i / sides
            verts.append((lx + math.cos(a) * radius, ly + math.sin(a) * radius, lz))
            uvs.append((i / sides + 0.37, t))
    bottom_centre = len(verts)
    verts.append((0.0, 0.0, 0.0))
    uvs.append((0.5, 0.0))
    cs, cc, ch = centre(1.0)
    top_centre = len(verts)
    verts.append((cs - base[0], -(cc - base[1]), ch - base[2] + 0.015))
    uvs.append((0.5, 1.0))
    for j in range(levels):
        for i in range(sides):
            i2 = (i + 1) % sides
            a, b = j * sides + i, j * sides + i2
            c2, d = (j + 1) * sides + i2, (j + 1) * sides + i
            faces.append((a, b, c2, d))
    top_start = levels * sides
    for i in range(sides):
        i2 = (i + 1) % sides
        faces.append((bottom_centre, i2, i))
        faces.append((top_centre, top_start + i, top_start + i2))
    loc = Vector(stage_world(base[0], base[1], base[2]))
    new_mesh_object(name, verts, faces, uvs, MAT["trunk"], loc=loc, rot=ROT, smooth=False, kind="palm_trunk", group=group)


def add_fronds(prefix, origin, configs, material, group, rows=9):
    made = []
    t_min, t_max = 0.035, 0.985
    loc = Vector(stage_world(origin[0], origin[1], origin[2]))
    for idx, cfg in enumerate(configs):
        az = math.radians(cfg["az"])
        elev = math.radians(cfg["elev"])
        length = cfg["len"]
        droop = cfg["droop"]
        width = cfg["width"]
        twist = cfg.get("twist", 0.0)
        cup = cfg.get("cup", 0.17)
        radial = Vector((math.cos(az), math.sin(az), 0.0))
        cross = Vector((-math.sin(az), math.cos(az), 0.0))
        up = Vector((0.0, 0.0, 1.0))
        verts, uvs, faces = [], [], []
        for r in range(rows):
            t = t_min + (t_max - t_min) * r / (rows - 1)
            dist = length * math.cos(elev) * t
            height = length * math.sin(elev) * t - length * droop * t * t
            ctr = radial * dist + up * height
            w = width * (math.sin(math.pi * t) ** 1.05)
            tw = twist * t
            cross_rot = cross * math.cos(tw) + up * math.sin(tw)
            left = ctr - cross_rot * w - up * cup * w
            right = ctr + cross_rot * w - up * cup * w
            verts.extend([tuple(left), tuple(ctr), tuple(right)])
            uvs.extend([(0.02, t), (0.5, t), (0.98, t)])
        for r in range(rows - 1):
            a = r * 3
            nxt = a + 3
            faces.append((a, a + 1, nxt + 1, nxt))
            faces.append((a + 1, a + 2, nxt + 2, nxt + 1))
        obj = new_mesh_object(prefix + "_Frond%02d" % (idx + 1), verts, faces, uvs, material, loc=loc, rot=ROT, smooth=True, kind="frond", group=group)
        made.append(obj)
    return made


def add_coconut(name, origin, offset, radius, group):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
    bm.verts.ensure_lookup_table()
    bm.verts.index_update()
    verts = [(v.co.x * radius, v.co.y * radius * 0.96, v.co.z * radius * 1.08) for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    loc = Vector(stage_world(origin[0] + offset[0], origin[1] + offset[1], origin[2] + offset[2]))
    new_mesh_object(name, verts, faces, None, MAT["coconut"], loc=loc, rot=ROT, smooth=False, kind="coconut", group=group)


# Left palm: compact, rises behind the left shoulder, leaning out to screen-left.
LEFT_BASE = (-2.52, 0.10, 1.02)
LEFT_CROWN = (-3.38, -0.06, 3.52)
add_palm_trunk("PalmLeft_Trunk", LEFT_BASE, LEFT_CROWN, (-0.16, -0.06, -0.04), 0.165, 0.108, levels=12, sides=8, group="palm_left")
left_fronds = [
    {"az": 100, "len": 1.75, "elev": 66, "droop": 0.72, "width": 0.32, "twist": 0.10, "cup": 0.15},
    {"az": 150, "len": 2.00, "elev": 46, "droop": 0.68, "width": 0.34, "twist": 0.18, "cup": 0.17},
    {"az": 176, "len": 2.15, "elev": 22, "droop": 0.46, "width": 0.35, "twist": -0.14, "cup": 0.18},
    {"az": -162, "len": 1.80, "elev": 16, "droop": 0.52, "width": 0.31, "twist": 0.22, "cup": 0.16},
    {"az": -35, "len": 1.65, "elev": 24, "droop": 0.56, "width": 0.30, "twist": -0.22, "cup": 0.16},
    {"az": 5, "len": 1.95, "elev": 32, "droop": 0.62, "width": 0.33, "twist": 0.15, "cup": 0.18},
    {"az": 50, "len": 1.80, "elev": 50, "droop": 0.74, "width": 0.30, "twist": -0.12, "cup": 0.16},
    {"az": 125, "len": 1.70, "elev": 58, "droop": 0.78, "width": 0.28, "twist": 0.10, "cup": 0.15},
    {"az": -68, "len": 1.38, "elev": 12, "droop": 0.44, "width": 0.25, "twist": 0.22, "cup": 0.17},
]
add_fronds("PalmLeft", LEFT_CROWN, left_fronds, MAT["palm_leaf"], group="palm_left")
add_coconut("PalmLeft_Coconut1", LEFT_CROWN, (-0.08, 0.12, -0.155), 0.118, "palm_left")
add_coconut("PalmLeft_Coconut2", LEFT_CROWN, (0.105, 0.065, -0.17), 0.106, "palm_left")

# Right palm: taller and broader, leaning outward above the isolated sea stack.
RIGHT_BASE = (2.98, 0.12, 0.98)
RIGHT_CROWN = (4.16, 0.33, 3.76)
add_palm_trunk("PalmRight_Trunk", RIGHT_BASE, RIGHT_CROWN, (0.16, -0.05, -0.06), 0.205, 0.126, levels=14, sides=8, group="palm_right")
right_fronds = [
    {"az": 95, "len": 2.15, "elev": 68, "droop": 0.74, "width": 0.39, "twist": 0.24, "cup": 0.16},
    {"az": 152, "len": 2.55, "elev": 48, "droop": 0.68, "width": 0.43, "twist": 0.16, "cup": 0.18},
    {"az": 172, "len": 2.85, "elev": 25, "droop": 0.48, "width": 0.45, "twist": -0.22, "cup": 0.19},
    {"az": -150, "len": 2.35, "elev": 18, "droop": 0.42, "width": 0.41, "twist": 0.20, "cup": 0.18},
    {"az": -25, "len": 2.20, "elev": 20, "droop": 0.58, "width": 0.40, "twist": 0.28, "cup": 0.16},
    {"az": -5, "len": 2.45, "elev": 15, "droop": 0.64, "width": 0.42, "twist": -0.10, "cup": 0.17},
    {"az": 18, "len": 2.60, "elev": 42, "droop": 0.66, "width": 0.43, "twist": -0.18, "cup": 0.18},
    {"az": 55, "len": 2.20, "elev": 60, "droop": 0.78, "width": 0.38, "twist": 0.14, "cup": 0.15},
    {"az": 120, "len": 2.25, "elev": 52, "droop": 0.76, "width": 0.39, "twist": -0.16, "cup": 0.16},
    {"az": -156, "len": 1.78, "elev": 9, "droop": 0.48, "width": 0.335, "twist": -0.24, "cup": 0.19},
]
add_fronds("PalmRight", RIGHT_CROWN, right_fronds, MAT["palm_leaf"], group="palm_right")
add_coconut("PalmRight_Coconut1", RIGHT_CROWN, (-0.155, 0.125, -0.158), 0.157, "palm_right")
add_coconut("PalmRight_Coconut2", RIGHT_CROWN, (0.138, 0.085, -0.178), 0.146, "palm_right")
add_coconut("PalmRight_Coconut3", RIGHT_CROWN, (-0.020, 0.185, -0.23), 0.152, "palm_right")

# Cool blue-green understorey plant on the right ledge (no trunk, just broad blades).
SHRUB_ORIGIN = (2.76, 0.40, 2.285)
teal_fronds = [
    {"az": 15, "len": 0.92, "elev": 48, "droop": 0.60, "width": 0.195, "twist": 0.18, "cup": 0.17},
    {"az": 65, "len": 0.98, "elev": 62, "droop": 0.75, "width": 0.185, "twist": -0.14, "cup": 0.16},
    {"az": 110, "len": 0.94, "elev": 55, "droop": 0.70, "width": 0.180, "twist": 0.16, "cup": 0.18},
    {"az": 160, "len": 0.89, "elev": 40, "droop": 0.62, "width": 0.175, "twist": -0.20, "cup": 0.17},
    {"az": 215, "len": 0.82, "elev": 28, "droop": 0.50, "width": 0.165, "twist": 0.20, "cup": 0.18},
    {"az": 280, "len": 0.78, "elev": 22, "droop": 0.42, "width": 0.155, "twist": -0.18, "cup": 0.17},
    {"az": 330, "len": 0.86, "elev": 32, "droop": 0.50, "width": 0.165, "twist": 0.12, "cup": 0.16},
]
add_fronds("ShrubTeal", SHRUB_ORIGIN, teal_fronds, MAT["teal_blade"], group="understorey", rows=8)

# Smaller sunlit lime sprout tucked behind the left terraces.
SPROUT_ORIGIN = (-2.86, 0.80, 1.72)
sprout_fronds = [
    {"az": 32, "len": 0.64, "elev": 58, "droop": 0.72, "width": 0.138, "twist": 0.15, "cup": 0.16},
    {"az": 96, "len": 0.72, "elev": 66, "droop": 0.78, "width": 0.142, "twist": -0.12, "cup": 0.17},
    {"az": 152, "len": 0.68, "elev": 52, "droop": 0.68, "width": 0.135, "twist": 0.17, "cup": 0.16},
    {"az": 206, "len": 0.56, "elev": 38, "droop": 0.48, "width": 0.122, "twist": -0.2, "cup": 0.17},
    {"az": 322, "len": 0.60, "elev": 44, "droop": 0.55, "width": 0.128, "twist": 0.16, "cup": 0.16},
]
add_fronds("ShrubLime", SPROUT_ORIGIN, sprout_fronds, MAT["palm_leaf"], group="understorey", rows=8)


# ---------------------------------------------------------------------------
# Geological cutaway plinth (closed) and the complete top water surface.
# ---------------------------------------------------------------------------
def superellipse(i, count, a, b, exponent):
    ang = math.tau * i / count
    ct, st = math.cos(ang), math.sin(ang)
    return (a * math.copysign(abs(ct) ** (2.0 / exponent), ct), b * math.copysign(abs(st) ** (2.0 / exponent), st))


def add_basin():
    M = 44
    a = b = 4.95
    exponent = 4.2
    tiers = [(-1.215, 0.838), (-1.055, 0.903), (-0.875, 0.956), (-0.655, 0.985), (-0.38, 0.995), (-0.10, 0.990), (0.16, 0.982), (0.36, 0.975), (0.48, 0.968)]
    top_z = tiers[-1][0]
    bottom_z = tiers[0][0]
    verts, uvs, faces = [], [], []
    for z, scale in tiers:
        v = (z - bottom_z) / (top_z - bottom_z)
        for i in range(M):
            x, y = superellipse(i, M, a * scale, b * scale, exponent)
            verts.append((x, y, z))
            uvs.append((4.0 * i / M, v))
    bottom_idx = len(verts)
    verts.append((0.0, 0.0, bottom_z))
    uvs.append((0.5, 0.0))
    top_idx = len(verts)
    verts.append((0.0, 0.0, top_z))
    uvs.append((0.5, 1.0))
    for j in range(len(tiers) - 1):
        for i in range(M):
            i2 = (i + 1) % M
            a0, b0 = j * M + i, j * M + i2
            c0, d0 = (j + 1) * M + i2, (j + 1) * M + i
            faces.append((a0, b0, c0, d0))
    last = (len(tiers) - 1) * M
    for i in range(M):
        i2 = (i + 1) % M
        faces.append((bottom_idx, i2, i))
        faces.append((top_idx, last + i, last + i2))
    obj = new_mesh_object("Atoll_Basin", verts, faces, uvs, MAT["basin"], rot=0.0, smooth=False, kind="basin", group="plinth")
    layer = obj.data.uv_layers.active
    boundary_loops = len(tiers) * M
    # Fix per-loop UVs on the single face that wraps around the perimeter.
    for poly in obj.data.polygons:
        if poly.loop_total != 4:
            continue
        ring_indices = [obj.data.loops[li].vertex_index % M for li in poly.loop_indices]
        if 0 in ring_indices and M - 1 in ring_indices:
            for li in poly.loop_indices:
                vi = obj.data.loops[li].vertex_index
                if vi < boundary_loops and vi % M == 0:
                    layer.data[li].uv = (4.0, layer.data[li].uv.y)
    return obj


add_basin()


def add_water():
    M = 44
    scales = [0.16, 0.33, 0.51, 0.69, 0.86, 1.0]
    verts = [(0.0, 0.0, WATER_H)]
    uvs = [(0.5, 0.5)]
    faces = []
    for rho in scales:
        for i in range(M):
            x, y = superellipse(i, M, WATER_RADIUS * rho, WATER_RADIUS * rho, 4.2)
            verts.append((x, y, WATER_H))
            uvs.append((0.5 + x / (2.0 * WATER_RADIUS), 0.5 + y / (2.0 * WATER_RADIUS)))
    for i in range(M):
        i2 = (i + 1) % M
        faces.append((0, 1 + i, 1 + i2))
    for j in range(len(scales) - 1):
        for i in range(M):
            i2 = (i + 1) % M
            a0 = 1 + j * M + i
            b0 = 1 + j * M + i2
            c0 = 1 + (j + 1) * M + i2
            d0 = 1 + (j + 1) * M + i
            faces.append((a0, b0, c0, d0))
    return new_mesh_object("TideSurface", verts, faces, uvs, MAT["water_placeholder"], rot=0.0, smooth=True, kind="water", group="water")


add_water()


# ---------------------------------------------------------------------------
# Audit, save, export. Geometry audit is measured AFTER the real carve/modifiers.
# ---------------------------------------------------------------------------
bpy.context.view_layer.update()


def measure(obj, meta):
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    triangles = sum(max(1, len(f.verts) - 2) for f in bm.faces)
    boundaries = sum(1 for e in bm.edges if e.is_boundary)
    non_manifold = sum(1 for e in bm.edges if not e.is_manifold)
    degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-12)
    verts = len(bm.verts)
    bm.free()
    pts_godot = []
    for vert in mesh.vertices:
        w = obj.matrix_world @ vert.co
        pts_godot.append((w.x, w.z, -w.y))
    mins = [min(p[k] for p in pts_godot) for k in range(3)]
    maxs = [max(p[k] for p in pts_godot) for k in range(3)]
    return {"kind": meta["kind"], "group": meta["group"], "vertices": verts, "triangles": triangles, "boundary_edges": boundaries, "non_manifold_edges": non_manifold, "degenerate_faces": degenerate, "material": mesh.materials[0].name if mesh.materials else None, "bounds_godot": {"min": [round(v, 4) for v in mins], "max": [round(v, 4) for v in maxs]}}


parts_report = {}
totals = {"vertices": 0, "triangles": 0, "boundary_edges": 0, "non_manifold_edges": 0, "degenerate_faces": 0}
group_totals = {}
for obj in PARTS:
    meta = PART_META[obj.name]
    info = measure(obj, meta)
    parts_report[obj.name] = info
    group = meta["group"]
    gt = group_totals.setdefault(group, {"vertices": 0, "triangles": 0, "objects": 0})
    gt["vertices"] += info["vertices"]
    gt["triangles"] += info["triangles"]
    gt["objects"] += 1
    for key in totals:
        totals[key] += info[key]
    print("ATOLL_PART %-30s %5dv %5dt boundary=%d nonmanifold=%d" % (obj.name, info["vertices"], info["triangles"], info["boundary_edges"], info["non_manifold_edges"]))

print("ATOLL_TOTALS", json.dumps(totals))
print("ATOLL_GROUPS", json.dumps(group_totals))

closed_kinds = {"spire", "pebble", "moss_cap", "palm_trunk", "coconut", "basin"}
closed_issues = {name: {"boundary": info["boundary_edges"], "non_manifold": info["non_manifold_edges"]} for name, info in parts_report.items() if info["kind"] in closed_kinds and (info["boundary_edges"] or info["non_manifold_edges"])}
print("ATOLL_CLOSED_MESH_ISSUES", json.dumps(closed_issues))
assert totals["triangles"] <= TRI_BUDGET, "triangle budget exceeded: %d" % totals["triangles"]
assert totals["vertices"] <= VERT_BUDGET, "vertex budget exceeded: %d" % totals["vertices"]
assert not closed_issues, "closed rock/moss/trunk/coconut/plinth mesh has open or non-manifold edges: %s" % closed_issues
for forbidden in ("bird", "gull", "crab", "turtle", "starfish", "fish", "dolphin", "whale", "animal"):
    assert not any(forbidden in obj.name.lower() for obj in PARTS), "animal geometry forbidden: " + forbidden


def audit_water_surface():
    """Measure that TideSurface is one planar, hole-free presentation disc.

    A connected orientable surface with Euler characteristic 1 and exactly one
    boundary loop is topologically a disc (genus 0, zero holes). The polar grid
    is a single mesh covering the whole basin rim; rocks only intersect it.
    """
    obj = PARTS_BY_NAME["TideSurface"]
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    # Connected components over mesh vertices.
    visited = set()
    components = 0
    for start in bm.verts:
        if start.index in visited:
            continue
        components += 1
        visited.add(start.index)
        stack = [start]
        while stack:
            current = stack.pop()
            for edge in current.link_edges:
                other = edge.other_vert(current)
                if other.index not in visited:
                    visited.add(other.index)
                    stack.append(other)
    boundary_edges = [edge for edge in bm.edges if edge.is_boundary]
    non_manifold_non_boundary = sum(1 for edge in bm.edges if not edge.is_boundary and not edge.is_manifold)
    boundary_adjacency = {}
    for edge in boundary_edges:
        for vert in edge.verts:
            boundary_adjacency.setdefault(vert.index, []).append(edge.other_vert(vert).index)
    seen_boundary = set()
    boundary_loops = 0
    for start_index in boundary_adjacency:
        if start_index in seen_boundary:
            continue
        boundary_loops += 1
        seen_boundary.add(start_index)
        stack = [start_index]
        while stack:
            for neighbour in boundary_adjacency[stack.pop()]:
                if neighbour not in seen_boundary:
                    seen_boundary.add(neighbour)
                    stack.append(neighbour)
    boundary_degree_ok = all(len(neighbours) == 2 for neighbours in boundary_adjacency.values())
    euler = len(bm.verts) - len(bm.edges) + len(bm.faces)
    degenerate = sum(1 for face in bm.faces if face.calc_area() < 1e-12)
    planar_error = max(abs(vert.co.z - WATER_H) for vert in bm.verts)
    outer_radii = [math.hypot(bm.verts[index].co.x, bm.verts[index].co.y) for index in boundary_adjacency]
    triangles = sum(len(face.verts) - 2 for face in bm.faces)
    result = {
        "objects": ["TideSurface"],
        "components": components,
        "vertices": len(bm.verts),
        "polygon_faces": len(bm.faces),
        "edges": len(bm.edges),
        "triangles": triangles,
        "boundary_edges": len(boundary_edges),
        "boundary_loops": boundary_loops,
        "boundary_is_closed_rings": boundary_degree_ok,
        "non_manifold_non_boundary_edges": non_manifold_non_boundary,
        "degenerate_faces": degenerate,
        "euler_characteristic": euler,
        "holes": boundary_loops - 1 if components == 1 else None,
        "planar": planar_error < 1e-6,
        "max_planar_error": round(planar_error, 8),
        "full_surface": components == 1 and boundary_loops == 1 and boundary_degree_ok and euler == 1 and degenerate == 0 and planar_error < 1e-6 and non_manifold_non_boundary == 0,
        "boundary_radius_min": round(min(outer_radii), 4),
        "boundary_radius_max": round(max(outer_radii), 4),
        "max_radius": WATER_RADIUS,
        "level": WATER_H,
        "triangles_drawn": triangles,
        "runtime_material": "res://shaders/atoll_sea.gdshader",
        "notes": "One continuous polar-grid sea across the entire basin at constant height; headland/rocks intersect but never split the mesh. Open outer rim is the intended presentation edge.",
    }
    bm.free()
    return result


PARTS_BY_NAME = {obj.name: obj for obj in PARTS}
water_audit = audit_water_surface()
assert water_audit["full_surface"], "water must be one continuous planar surface without holes: %s" % water_audit
assert water_audit["max_radius"] - water_audit["boundary_radius_min"] < 0.03, "water outer rim should reach the basin edge all around"
print("ATOLL_WATER_AUDIT", json.dumps(water_audit))

report = {
    "scene": "Sunlit Atoll / Tropical Diorama",
    "method": "authored from scratch as faceted low-poly geometry in Blender Python; not a decimation of a downloaded or stock asset",
    "generator": "tools/build_sunlit_atoll.py",
    "texture_generator": "tools/generate_atoll_textures.py",
    "reference": "docs/reference/atoll_reference.png (user-supplied composition guide only; no pixels traced into textures)",
    "blender_version": bpy.app.version_string,
    "budget": {"triangles_max": TRI_BUDGET, "vertices_max": VERT_BUDGET},
    "totals": totals,
    "group_totals": group_totals,
    "sea_arch": {"before_triangles": crown_before_tris, "after_triangles": crown_after_tris, "method": "Boolean EXACT difference with closed ellipsoid cutter, then triangulate/recalculate normals"},
    "closed_mesh_issues": closed_issues,
    "open_surface_notes": "Fronds, blossoms and the single top TideSurface are intentionally thin presentation surfaces (double-sided at runtime). All rock/moss/trunk/coconut/plinth meshes are watertight and manifold.",
    "fauna": {"animals_included": [], "excluded_reference_animals": ["seagulls", "crab", "sea turtle", "starfish", "fish"], "rule": "Only flora, rock, water and the cutaway basin are modelled. No animal geometry, animal textures, boats or tentacles."},
    "materials": [mat.name for mat in bpy.data.materials if mat.users > 0],
    "textures": sorted(p.name for p in ASSET_DIR.glob("*.png") if p.name.startswith("atoll_")),
    "water": water_audit,
    "parts": parts_report,
}
for img in bpy.data.images:
    if img.users == 0:
        bpy.data.images.remove(img)
bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH))
bpy.ops.wm.open_mainfile(filepath=str(BLEND_PATH))
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=str(GLB_PATH), export_format="GLB", use_selection=True, export_yup=True, export_apply=True, export_animations=False, export_materials="EXPORT", export_cameras=False, export_lights=False, export_tangents=False)
report["export"] = {"glb": str(GLB_PATH), "glb_bytes": GLB_PATH.stat().st_size, "glb_sha256": hashlib.sha256(GLB_PATH.read_bytes()).hexdigest(), "blend": str(BLEND_PATH), "blend_bytes": BLEND_PATH.stat().st_size, "blend_sha256": hashlib.sha256(BLEND_PATH.read_bytes()).hexdigest()}
AUDIT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
PUBLISHED_AUDIT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
print("ATOLL_BUILD_OK", GLB_PATH, GLB_PATH.stat().st_size, "bytes", "triangles", totals["triangles"], "vertices", totals["vertices"])
