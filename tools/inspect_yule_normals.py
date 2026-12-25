"""Check custom normals vs winding in raw FBX and effect of clean/decimate."""
import bpy, bmesh, os
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fbx = os.path.join(ROOT, "source", "yule_hearth_src", "raw", "手动拆分部件.fbx")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=fbx)
obj = next(o for o in bpy.data.objects if o.type == "MESH")
me = obj.data
print("NORM custom_normals:", me.has_custom_normals, "polys:", len(me.polygons), "verts:", len(me.vertices))
mw = obj.matrix_world
inv_rot = mw.to_3x3().inverted()
bad_loop = 0
front_winding_back = 0
front_polys = 0
for poly in me.polygons:
    fn_local = (mw.to_3x3() @ poly.normal).normalized()
    for li in poly.loop_indices:
        ln_world = (mw.to_3x3() @ me.corner_normals[li].vector).normalized()
        if fn_local.dot(ln_world) < 0.3:
            bad_loop += 1
    if fn_local.y > 0.5:
        # check how many vertices have negative-Y front location
        pass
print("NORM loops_where_custom_normal_opposes_winding:", bad_loop, "of", len(me.loops))

# Compare per-component winding normal average direction and connected-neighbor consistency in raw vs clean/decimate
import sys
sys.path.insert(0, os.path.join(ROOT, "tools"))
import optimize_yule_hearth as opt

bm = bmesh.new(); bm.from_mesh(me)
bm.verts.ensure_lookup_table()
n = len(bm.verts)
parent = list(range(n))
def find(a):
    while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
    return a
for e in bm.edges:
    ra, rb = find(e.verts[0].index), find(e.verts[1].index)
    if ra != rb: parent[rb] = ra
comps = {}
for f in bm.faces:
    comps.setdefault(min(find(v.index) for v in f.verts), []).append(f)

# Measure "interior concavity / inconsistent adjacent normals" via shared-edge angle in raw (already triangulated)
# Also measure front-facing normal orientation of large nearly-planar wall faces (|normal.y| > 0.9)
# For back wall of a house, normal should point AWAY from house center; measure outward from local bbox center.
def outward_score(faces, mw):
    xs = [(mw @ v.co).x for f in faces for v in f.verts]
    ys = [(mw @ v.co).y for f in faces for v in f.verts]
    zs = [(mw @ v.co).z for f in faces for v in f.verts]
    cx, cy, cz = (min(xs)+max(xs))/2, (min(ys)+max(ys))/2, (min(zs)+max(zs))/2
    good = 0; bad = 0
    for f in faces:
        n = (mw.to_3x3() @ f.normal).normalized()
        if abs(n.z) > 0.85: # horizontal-ish
            if n.z > 0: good += 1
            else: bad += 1
        elif abs(n.x) > 0.9 or abs(n.y) > 0.9:
            c = mw @ f.calc_center_median()
            d = Vector((c.x - cx, c.y - cy, 0.0))
            if d.length < 0.005: continue
            dot = n.dot(d.normalized())
            if dot > 0.2: good += 1
            elif dot < -0.2: bad += 1
    return good, bad

raw_scores = {}
for r, faces in comps.items():
    if len(faces) >= 40:
        raw_scores[r] = outward_score(faces, mw)

# Test clean_bm + decimate on a subset of large Backdrop structural parts
for r in [25223, 9239, 18263, 23583, 9614, 25999, 27535, 12735, 12357, 12327, 23783]:
    faces = comps[r]
    me2 = bpy.data.meshes.new("test")
    verts = []
    vmap = {}
    fs = []
    uvs = []
    uvl0 = bm.loops.layers.uv.active
    for f in faces:
        for v in f.verts:
            if v.index not in vmap:
                vmap[v.index] = len(verts)
                verts.append(tuple(mw @ v.co))
        fs.append([vmap[v.index] for v in f.verts])
        uvs.extend([tuple(l[uvl0].uv) for l in f.loops])
    me2.from_pydata(verts, [], fs)
    uv2 = me2.uv_layers.new(name="UVMap")
    uv2.data.foreach_set("uv", [c for p in uvs for c in p])
    o2 = bpy.data.objects.new("t2", me2)
    bpy.context.scene.collection.objects.link(o2)
    bm2 = bmesh.new(); bm2.from_mesh(me2)
    raw_s = outward_score(list(bm2.faces), o2.matrix_world)
    opt.clean_bm(bm2, "static village", set(), False)
    clean_s = outward_score(list(bm2.faces), o2.matrix_world)
    bm2.to_mesh(me2); bm2.free()
    ratio, bucket = opt.policy_for("static village", len(fs), [])
    ratio = min(ratio, 1.0)
    # test actual policy role
    for r_role, r_tags in [("roof snow cap", ["roof_snow"])] if r in (9614, 25999, 27535) else [(("sculpted ground") , ["base_ground"])] if r==12735 else [("static village structure / prop", [])]:
        pr, pb = opt.policy_for(r_role, len(fs), r_tags)
        bpy.context.view_layer.objects.active = o2
        o2.select_set(True)
        mod = o2.modifiers.new("d", "DECIMATE"); mod.decimate_type="COLLAPSE"; mod.ratio=pr; mod.use_collapse_triangulate=True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        o2.select_set(False)
    bm3 = bmesh.new(); bm3.from_mesh(me2)
    opt.clean_bm(bm3, "static village structure / prop", [], False)
    dec_s = outward_score(list(bm3.faces), o2.matrix_world)
    # count horizontal upward vs downward area
    up_a = sum(f.calc_area() for f in bm3.faces if f.normal.z > 0.7)
    dn_a = sum(f.calc_area() for f in bm3.faces if f.normal.z < -0.7)
    print(f"NORM_CASE root={r} nf0={len(fs)} raw_out={raw_s} clean_out={clean_s} dec_out={dec_s} after_v={len(bm3.verts)} after_f={len(bm3.faces)} up_area={up_a:.5f} dn_area={dn_a:.5f}", flush=True)
    bm3.free()
    bpy.data.objects.remove(o2, do_unlink=True)
bm.free()
