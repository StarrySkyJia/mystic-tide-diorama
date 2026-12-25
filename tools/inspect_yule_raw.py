"""Read-only diagnostic of raw FBX topology, road/ground and flipped/open faces."""
import bpy, bmesh, json, math, os
from collections import defaultdict, Counter
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(ROOT, "source", "yule_hearth_src", "raw")
fbx = None
for base, _, files in os.walk(RAW_DIR):
    for n in files:
        if n.lower().endswith(".fbx"):
            fbx = os.path.join(base, n)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=fbx)
obj = next(o for o in bpy.data.objects if o.type == "MESH")
mw = obj.matrix_world.copy()
bm = bmesh.new()
bm.from_mesh(obj.data)
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
uvl = bm.loops.layers.uv.active
n = len(bm.verts)
parent = list(range(n))
def find(a):
    while parent[a] != a:
        parent[a] = parent[parent[a]]; a = parent[a]
    return a
for e in bm.edges:
    ra, rb = find(e.verts[0].index), find(e.verts[1].index)
    if ra != rb: parent[rb] = ra
comps = defaultdict(list)
for f in bm.faces:
    comps[min(find(v.index) for v in f.verts)].append(f)
print("YULE_INSP components", len(comps))

# World-space bounds + exact duplicate (same vertex set) detection
rev_dups_total = 0
dup_roots = []
comp_summary = []
for root, faces in sorted(comps.items()):
    vids = sorted(set(v.index for f in faces for v in f.verts))
    pts = [mw @ bm.verts[i].co for i in vids]
    mn = [round(min(p[k] for p in pts), 4) for k in range(3)]
    mx = [round(max(p[k] for p in pts), 4) for k in range(3)]
    local_idx = {vi: k for k, vi in enumerate(vids)}
    keys = Counter(tuple(sorted(v.index for v in f.verts)) for f in faces)
    dups = sum(c - 1 for c in keys.values() if c > 1)
    rev_dups_total += dups
    # boundary loops count via bmesh copy of just this component
    cbm = bmesh.new()
    remap = {}
    for i in vids:
        remap[i] = cbm.verts.new(mw @ bm.verts[i].co)
    for f in faces:
        try: cbm.faces.new([remap[v.index] for v in f.verts])
        except ValueError: pass
    # count connected boundary loops by walking boundary edges
    b_edges = set(e for e in cbm.edges if e.is_boundary)
    loops = 0
    loop_sizes = []
    while b_edges:
        seed = next(iter(b_edges)); b_edges.remove(seed)
        stack = [seed.verts[0], seed.verts[1]]
        seen_v = set(stack); cnt = 1
        frontier = list(stack)
        while frontier:
            cur = frontier.pop()
            for e in cur.link_edges:
                if e in b_edges:
                    b_edges.remove(e); cnt += 1
                    nv = e.other_vert(cur)
                    if nv not in seen_v:
                        seen_v.add(nv); frontier.append(nv)
        loops += 1; loop_sizes.append(cnt)
    # signed volume (closedness indicator) & upward/downward facing area ratio
    up_area = 0.0; down_area = 0.0
    cbm.normal_update()
    for f in cbm.faces:
        a = f.normal.z * f.calc_area()
        if a > 0: up_area += a
        else: down_area += -a
    cbm.free()
    uvs = [tuple(l[uvl].uv) for f in faces for l in f.loops]
    uc = [round(sum(u[0] for u in uvs)/len(uvs), 3), round(sum(u[1] for u in uvs)/len(uvs), 3)] if uvs else [0,0]
    comp_summary.append({"root": root, "nf": len(faces), "nv": len(vids), "mn": mn, "mx": mx,
                         "dups": dups, "loops": len(loop_sizes), "loop_sizes": sorted(loop_sizes, reverse=True)[:8],
                         "up_area": round(up_area, 5), "down_area": round(down_area, 5), "uv_c": uc})

print("YULE_INSP reversed_or_dup_faces_total", rev_dups_total)
# Big components / low flat components / roof snow caps
big = sorted([c for c in comp_summary if c["nf"] >= 60], key=lambda c: -c["nf"])
print("YULE_INSP big_count", len(big))
for c in big[:95]:
    print("YULE_BIG", json.dumps(c))
# Ground and star and trunk specific
for r in [12735, 6053, 5903, 15683, 14551, 9614, 25999, 27535, 223, 14271]:
    c = next(x for x in comp_summary if x["root"] == r)
    print("YULE_KEY", json.dumps(c))
# Ground height histogram
g = next(comps[k] for k in comps if k == 12735)
zvals = sorted(round((mw @ v.co).z, 3) for v in set(v for f in g for v in f.verts))
zc = Counter(zvals)
print("YULE_GROUND_Z_HIST", sorted(zc.items(), key=lambda kv: -kv[1])[:25])
# Flat horizontal low-z islands (candidate roads / sidewalks / ground trims)
roads = []
for c in comp_summary:
    h = c["mx"][2] - c["mn"][2]
    sx = c["mx"][0] - c["mn"][0]
    sy = c["mx"][1] - c["mn"][1]
    if c["mx"][2] < 0.12 and h < 0.03 and max(sx, sy) > 0.04:
        roads.append(c)
print("YULE_LOW_FLAT", len(roads), json.dumps(sorted(roads, key=lambda c: -c["nf"])[:45]))
# Global bounds of raw model
all_pts = [mw @ v.co for v in bm.verts]
print("YULE_GLOBAL_BBOX", [round(min(p[k] for p in all_pts),4) for k in range(3)], [round(max(p[k] for p in all_pts),4) for k in range(3)])
bm.free()
