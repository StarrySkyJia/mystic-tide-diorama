"""Render raw FBX & current GLB parts in Cycles CPU to diagnose missing faces, roads, snow."""
import bpy, bmesh, math, os, json
from mathutils import Vector
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "tools_out", "blender_diag_v3")
os.makedirs(OUT, exist_ok=True)
RAW_FBX = os.path.join(ROOT, "source", "yule_hearth_src", "raw", "手动拆分部件.fbx")
RAW_TEX = os.path.join(ROOT, "source", "yule_hearth_src", "raw", "手动拆分部件.fbm", "手动拆分部件_basecolor.jpg")

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = 12
scene.cycles.use_denoising = False
scene.render.resolution_x = 900
scene.render.resolution_y = 700
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'

world = bpy.data.worlds.new("DiagWorld")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.62, 0.78, 1.0)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.85

cam_data = bpy.data.cameras.new("DiagCam")
cam_data.type = 'ORTHO'
cam = bpy.data.objects.new("DiagCam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

def make_mat(name, tex_path, emission_boost=0.55):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    em = nt.nodes.new('ShaderNodeEmission')
    dif = nt.nodes.new('ShaderNodeBsdfDiffuse')
    add = nt.nodes.new('ShaderNodeAddShader')
    tex = nt.nodes.new('ShaderNodeTexImage')
    tex.image = bpy.data.images.load(tex_path, check_existing=True)
    tex.interpolation = 'Closest'
    nt.links.new(tex.outputs['Color'], dif.inputs[0])
    nt.links.new(tex.outputs['Color'], em.inputs[0])
    em.inputs[1].default_value = emission_boost
    mix = nt.nodes.new('ShaderNodeMixShader')
    mix.inputs[0].default_value = 0.62
    nt.links.new(dif.outputs[0], mix.inputs[1])
    nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    # Use two-sided (no backface culling in Cycles anyway)
    return m

def light_at(loc, energy=2.0, size=5.0):
    ld = bpy.data.lights.new("Sun", 'SUN')
    ld.energy = energy
    ld.angle = 0.2
    lo = bpy.data.objects.new("Sun", ld)
    lo.location = loc
    scene.collection.objects.link(lo)
    direction = Vector((0, 0, 0)) - Vector(loc)
    lo.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
    return lo

sun1 = light_at((2.0, -3.0, 5.0), 2.2)
sun2 = light_at((-2.0, 3.0, 4.0), 1.2)

VIEWS = {
    "front_iso": (Vector((1.8, -3.2, 1.75)), Vector((0.0, 0.0, 0.30)), 1.42),
    "back_iso": (Vector((-2.2, 3.0, 1.75)), Vector((0.0, 0.05, 0.30)), 1.42),
    "front_low": (Vector((0.4, -3.8, 0.85)), Vector((0.0, 0.0, 0.30)), 1.42),
    "top": (Vector((0.0, -0.02, 5.0)), Vector((0.0, 0.0, 0.0)), 1.18),
}

def render_views(prefix, target_override=None):
    for vname, (loc, target, ortho) in VIEWS.items():
        cam.location = loc
        cam.data.ortho_scale = ortho
        d = target - loc
        cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(OUT, f"{prefix}_{vname}.png")
        bpy.ops.render.render(write_still=True)
        print("YULE_RENDERED", scene.render.filepath, flush=True)

# 1. Raw FBX
bpy.ops.import_scene.fbx(filepath=RAW_FBX)
raw_obj = next(o for o in bpy.data.objects if o.type == 'MESH')
raw_obj.data.materials.clear()
raw_mat = make_mat("RawMat", RAW_TEX, 0.55)
raw_obj.data.materials.append(raw_mat)
if not os.path.exists(os.path.join(OUT, "raw_top.png")):
    render_views("raw")

# Ground raycast height + color grid in raw coords (X in [-0.5,0.5], Y in [-0.5,0.5])
deps = bpy.context.evaluated_depsgraph_get()
matrices = []
img = bpy.data.images.load(RAW_TEX)
w, h = img.size
px = img.pixels[:]
def sample_img(u, v):
    x = min(w - 1, max(0, int((u % 1.0) * w)))
    y = min(h - 1, max(0, int((v % 1.0) * h)))
    i = (y * w + x) * 4
    return (px[i], px[i+1], px[i+2])

bm = bmesh.new(); bm.from_mesh(raw_obj.data)
mw = raw_obj.matrix_world
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
uvl = bm.loops.layers.uv.active
# Build face centroid -> uv list for ground island root 12735 only via BVH of ground object
# Simpler: make temporary ground-only mesh
gv = list(range(len(bm.verts)))
parent = list(range(len(bm.verts)))
def find(a):
    while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
    return a
for e in bm.edges:
    ra, rb = find(e.verts[0].index), find(e.verts[1].index)
    if ra != rb: parent[rb] = ra
gfaces = [f for f in bm.faces if min(find(v.index) for v in f.verts) == min(find(v.index) for v in gfaces0) ] if False else None
# find root for ground via vertex 0 of component near (0,0)
gcomp_roots = set()
gfaces_list = []
for f in bm.faces:
    # test membership in ground via face center inside ground z<0.145 and component of a known ground vert
    pass
# compute components once
comps = {}
for f in bm.faces:
    comps.setdefault(min(find(v.index) for v in f.verts), []).append(f)
ground_faces = comps.get(12735, [])
gbm = bmesh.new()
gbm_uv = gbm.loops.layers.uv.new("UVMap")
rmap = {}
for f in ground_faces:
    for v in f.verts:
        if v.index not in rmap:
            rmap[v.index] = gbm.verts.new(mw @ v.co)
    try:
        nf = gbm.faces.new([rmap[v.index] for v in f.verts])
        nf.smooth = False
        for l_new, l_old in zip(nf.loops, f.loops):
            l_new[gbm_uv].uv = l_old[uvl].uv
    except ValueError:
        pass
gbm.verts.ensure_lookup_table(); gbm.faces.ensure_lookup_table()
# easier: raycast on gbm via mathutils.bvhtree
from mathutils.bvhtree import BVHTree
g_bvh = BVHTree.FromBMesh(gbm)
# map ground faces to average RGB
face_cols = []
for f in ground_faces:
    uvs = [l[uvl].uv for l in f.loops]
    u = sum(u_.x for u_ in uvs)/len(uvs); v = sum(u_.y for u_ in uvs)/len(uvs)
    face_cols.append(sample_img(u, v))
# rebuild bvh with per-polygon colors via object ray_cast on hidden mesh object
gmesh = bpy.data.meshes.new("GroundOnly")
gbm.to_mesh(gmesh)
gbm.free()
gobj = bpy.data.objects.new("GroundOnly", gmesh)
scene.collection.objects.link(gobj)
# Grid sample using ray_cast from above
N = 48
grid_ascii = []
grid_z = []
for j in range(N):
    y = -0.5 + (j + 0.5) / N
    row_a = []
    row_z = []
    for i in range(N):
        x = -0.5 + (i + 0.5) / N
        hit, loc, norm, idx = gobj.ray_cast(Vector((x, y, 2.0)), Vector((0, 0, -1)))
        if hit:
            z = loc.z
            row_z.append(round(z, 3))
            # classify height/color via polygon material UV
            poly = gmesh.polygons[idx]
            # get uv
            uvl_g = gmesh.uv_layers.active.data
            u = sum(uvl_g[li].uv[0] for li in poly.loop_indices)/len(poly.loop_indices)
            v = sum(uvl_g[li].uv[1] for li in poly.loop_indices)/len(poly.loop_indices)
            r, g, b = sample_img(u, v)
            if r < 0.45 and g < 0.32 and b < 0.25:
                ch = '#' # brown road/dirt
            elif r < 0.62 and g < 0.58:
                ch = '+' # gray/darker
            else:
                ch = '.' # snow
            # mark if open hole (z lower or none)
            if z < 0.02:
                ch = '_'
            row_a.append(ch)
        else:
            row_z.append(None)
            row_a.append(' ')
    grid_ascii.append(f"y={y:+.3f} " + "".join(row_a))
    grid_z.append(row_z)
print("YULE_GROUND_ASCII_TOP_TO_BOTTOM (top of output = +Y far/back):", flush=True)
for line in reversed(grid_ascii):
    print("YULE_MAP " + line, flush=True)
with open(os.path.join(OUT, "ground_z_grid.json"), "w") as fp:
    json.dump({"n": N, "grid_z_bottom_first": grid_z}, fp)
# note: ground_z_grid stores j from y=-0.5 (first row) to +0.5 (last row)
bm.free()
gbm.free() if False else None

# Hide raw, import exported GLBs
for o in [raw_obj, gobj, cam]:
    pass
raw_obj.hide_render = True
gobj.hide_render = True
MODELS = os.path.join(ROOT, "assets", "yule_hearth", "models")
for part in ["ground", "backdrop", "tree", "star", "snowman"]:
    fp = os.path.join(MODELS, f"yule_{part}_pixel.glb")
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=fp)
    new = [o for o in bpy.data.objects if o not in before]
    # GLB exported from Blender at scale 1 with location pivots (no 1.96 yet) -> render in Blender pivot units (divide by 1.96 for view or scale rig)
    rig = bpy.data.objects.new(f"Rig_{part}", None)
    scene.collection.objects.link(rig)
    rig.scale = (1.96, 1.96, 1.96)
    # place like Godot LAYOUT_ORIGIN: Godot (x, y_up, z_front) -> Blender (x, -y_up?, ...) careful: we want front (Godot +z) = Blender -Y
    # Godot world (x, y, z) maps to Blender (x, -z, y). LAYOUT_ORIGIN=(0,-0.30,0.52) Godot -> Blender (0, -0.52, -0.30)
    rig.location = (0.0, -0.52, -0.30)
    for o in new:
        if o.parent is None:
            o.parent = rig
        if o.type == 'MESH':
            o.data.materials.clear()
            o.data.materials.append(raw_mat)
    print("YULE_GLB_LOADED", part, [(o.name, tuple(round(c,3) for c in o.location)) for o in new if o.type=='MESH'][:15], flush=True)

# Update view targets for rig at Blender (0, -0.52, -0.30), height z from -0.30 up to ~0.28
for vname, (loc, _, ortho) in VIEWS.items():
    dloc = loc - Vector((0, 0, 0.30)) + Vector((0, -0.52, -0.30))
    target = Vector((0.0, -0.52, -0.12))
    cam.location = dloc
    cam.data.ortho_scale = ortho
    cam.rotation_euler = (target - dloc).to_track_quat('-Z', 'Y').to_euler()
    if vname == "top":
        cam.location = Vector((0, -0.52, 5.0))
        cam.rotation_euler = (0, 0, 0)
    scene.render.filepath = os.path.join(OUT, f"opt5_{vname}.png")
    bpy.ops.render.render(write_still=True)
    print("YULE_RENDERED", scene.render.filepath, flush=True)
