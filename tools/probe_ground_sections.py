import bpy, os
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_FBX = os.path.join(ROOT, "source", "yule_hearth_src", "raw", "手动拆分部件.fbx")
TEX = os.path.join(ROOT, "assets", "yule_hearth", "tex", "yule_atlas_2048.png")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=RAW_FBX)
obj = next(o for o in bpy.data.objects if o.type == 'MESH')
mw = obj.matrix_world
# Build ground-only mesh in world coords via component of vertex near (-0.49, 0.49, 0)
import bmesh
bm = bmesh.new(); bm.from_mesh(obj.data)
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
n = len(bm.verts)
par = list(range(n))
def find(a):
    while par[a] != a: par[a] = par[par[a]]; a = par[a]
    return a
for e in bm.edges:
    ra, rb = find(e.verts[0].index), find(e.verts[1].index)
    if ra != rb: par[rb] = ra
# find root of a vertex near (-0.49, 0.0, 0.005)
groot = None
for v in bm.verts:
    w = mw @ v.co
    if abs(w.x + 0.49) < 0.01 and abs(w.y) < 0.01 and w.z < 0.01:
        groot = find(v.index); break
gf = [f for f in bm.faces if min(find(v.index) for v in f.verts) == groot]
print("SECTION groot", groot, "faces", len(gf))
gbm = bmesh.new(); uv = gbm.loops.layers.uv.new("UVMap")
uv0 = bm.loops.layers.uv.active
rm = {}
for f in gf:
    for v in f.verts:
        if v.index not in rm: rm[v.index] = gbm.verts.new(mw @ v.co)
    try:
        nf = gbm.faces.new([rm[v.index] for v in f.verts])
        for nl, ol in zip(nf.loops, f.loops): nl[uv].uv = ol[uv0].uv
    except ValueError: pass
gm = bpy.data.meshes.new("g"); gbm.to_mesh(gm)
gobj = bpy.data.objects.new("g", gm); bpy.context.scene.collection.objects.link(gobj)
img = bpy.data.images.load(TEX)
W, H = img.size
px = img.pixels[:]
def rgb(u, v):
    x = min(W-1, max(0, int((u%1)*W))); y = min(H-1, max(0, int((v%1)*H)))
    i = (y*W+x)*4
    return (round(px[i],2), round(px[i+1],2), round(px[i+2],2))
uvd = gm.uv_layers.active.data
def probe(x, y):
    hit, loc, norm, idx = gobj.ray_cast(Vector((x, y, 2)), Vector((0,0,-1)))
    if not hit: return (None, None)
    poly = gm.polygons[idx]
    u = sum(uvd[li].uv[0] for li in poly.loop_indices)/len(poly.loop_indices)
    v = sum(uvd[li].uv[1] for li in poly.loop_indices)/len(poly.loop_indices)
    return (round(loc.z, 4), rgb(u, v))
print("SECTION front cross x=0 (y_bl from -0.50 to -0.38):")
for k in range(61):
    y = -0.50 + k*0.002
    print("S", round(y,3), probe(0.0, y))
print("SECTION back cross x=0 (y_bl from +0.38 to +0.50):")
for k in range(61):
    y = 0.38 + k*0.002
    print("S", round(y,3), probe(0.0, y))
print("SECTION left cross y=-0.1 (x from -0.50 to -0.38):")
for k in range(61):
    x = -0.50 + k*0.002
    print("S", round(x,3), probe(x, -0.10))
# Road cross section around x from -0.1 to +0.45 at y_bl=0.0 (Godot z=0.52)
print("SECTION road line y_bl=0.05 (x from -0.15 to 0.48):")
line = []
for k in range(64):
    x = -0.15 + k*(0.63/63)
    z, c = probe(x, 0.05)
    line.append((round(x,3), z, c))
for row in line:
    print("R", row)
