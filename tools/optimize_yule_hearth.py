"""Yule Hearth / 炉窗雪集 -- repeatable Blender split + optimisation pipeline.

Usage (Blender 5.x, headless):
    blender -b --python-exit-code 1 --python tools/optimize_yule_hearth.py

Reads the untouched FBX zip extraction under source/yule_hearth_src/raw, splits
its 861 mesh islands into semantically named, independently-pivoted runtime
objects, cleans/decimates them with per-role ratios, assigns the quantised
shared atlas, exports GLBs + an editable .blend, and writes a per-part audit.

The raw FBX is never written to.  Run tools/build_yule_textures.py first.
"""
from __future__ import annotations

import bpy
import bmesh
import hashlib
import json
import math
import os
import time
from collections import defaultdict
from mathutils import Matrix, Vector

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(ROOT_DIR, "source", "yule_hearth_src", "raw")
ASSET_DIR = os.path.join(ROOT_DIR, "assets", "yule_hearth")
TEX_DIR = os.path.join(ASSET_DIR, "tex")
MODEL_DIR = os.path.join(ASSET_DIR, "models")
SOURCE_DIR = os.path.join(ROOT_DIR, "source")
OUT_DIR = os.path.join(ROOT_DIR, "tools_out", "yule_hearth")
REPORT_PATH = os.path.join(ROOT_DIR, "tools_out", "yule_hearth_optimization_report.json")
PARTS_PATH = os.path.join(ROOT_DIR, "tools_out", "yule_hearth_semantic_parts.json")
BLEND_PATH = os.path.join(SOURCE_DIR, "yule_hearth_pixel.blend")
ALBEDO_PATH = os.path.join(TEX_DIR, "yule_atlas_2048.png")
EMISSIVE_PATH = os.path.join(TEX_DIR, "yule_atlas_2048_emissive.png")
ATLAS_SIZE = 2048
DEGENERATE_DISTANCE = 0.00001
HARD_EDGE_ANGLE = math.radians(37.0)  # split normals on true creases only
SMALL_HOLE_MAX_SIDES = 8
SMALL_HOLE_MAX_SPAN = 0.012  # Blender units (~2.4 cm world); never cap big shells

# ---------------------------------------------------------------------------
# Semantic knowledge derived from connected-component + region analysis.
# FBX carries no semantic names; root = lowest raw vertex index in the island.
# ---------------------------------------------------------------------------
GROUND_ROOTS = {12735}
SNOWMAN_ROOTS = [366, 487, 13319, 332, 350, 438, 13290]  # body, hat+head, scarf, mitts/buttons
GIFT_BASE_ROOTS = [2690, 2855, 3045, 4687, 4263, 1342, 1445, 1245, 1055, 991, 1037]
# Assigned by checking that the accessory's centre is inside exactly one base-box
# footprint (the boxes overlap in Y, so nearest-box is not enough).
GIFT_ACCESSORY_ROOTS = {
    1109, 1203, 1238,                       # white ribbon folds + snow on G01
    1180, 2644, 1187,                       # G02
    1350, 1286,                             # G03
    1422, 4120,                             # G04
    1479, 4150,                             # G05
    2743, 2807,                             # G06 (blue box)
    958, 1061, 952,                         # G07
    2899, 15483,                            # G08
    4854, 4666, 16551,                      # G09
    4772, 16582,                            # G10
    4228, 4260,                             # G11
}
# Derived by region: axis (-0.26505,-0.31970), radius<0.185, zmax>0.15 after
# removing gifts/snowman/ground.  This includes trunk, star, every ornament,
# garland bead, flower and snow cap fused around the foliage.
TREE_CENTRE = (-0.26505, -0.31970)
TREE_RADIUS = 0.185
TREE_MIN_ZMAX = 0.15
# v3 correction: NEVER squash the sculpted roof blankets.  The raw roof snow is
# well-proportioned once the ground/backdrop share one transform; squashing it to
# 25% opened black eave gaps and flattened the roofline.  Keep the full relief.
ROOF_SNOW_CAPS = {9614: 1.0, 25999: 1.0, 27535: 1.0}
roof_snow_trim = {}


def sha256(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def locate_raw():
    fbx = jpg = None
    for base, _dirs, files in os.walk(RAW_DIR):
        for name in files:
            lower = name.lower()
            if lower.endswith(".fbx"):
                fbx = os.path.join(base, name)
            elif lower.endswith(".jpg") and "basecolor" in lower:
                jpg = os.path.join(base, name)
    if not fbx or not jpg:
        raise FileNotFoundError("FBX / basecolor JPG missing under " + RAW_DIR)
    return fbx, jpg


def policy_for(role: str, faces: int, tags: list[str]) -> tuple[float, str]:
    """UV-safe planar dissolve budget.  Returns (angle_limit_deg, policy bucket).

    Why dissolve_limit instead of COLLAPSE Decimate:
      - COLLAPSE crosses UV seams, dragging road/cobble triangles into white
        snow atlas patches (the "road disappeared" failure) and cracks open
        architectural shells.
      - `dissolve_limit(delimit={"UV"})` NEVER merges across UV islands and never
        dissolves edges whose dihedral angle exceeds `angle_limit`, so sharp
        window frames, roof ridges, curbs and road markings keep their exact
        vertices and interpolated UVs while coplanar triangles merge.
    """
    tagset = set(tags)
    if "base_ground" in tagset:
        return 14.0, "ground/road/curbs: 14 deg UV-safe dissolve (road UV islands intact)"
    if "tree_foliage" in tagset:
        return 16.0, "evergreen tiers: 16 deg UV-safe dissolve"
    if "tree_star" in tagset:
        return 0.0, "golden star: full 200 tris protected (never simplify silhouette)"
    if "tree_trunk" in tagset:
        return 16.0, "trunk: 16 deg UV-safe dissolve"
    if "tree_ornament" in tagset:
        if faces >= 70:
            return 14.0, "large ornament/snow pillow: 14 deg UV-safe"
        return 0.0, "small garland/bead/snow patch: protect (<70 faces)"
    if "gift_base" in tagset:
        return 14.0, "gift box base: 14 deg UV-safe dissolve (crisp box silhouette)"
    if "gift_accessory" in tagset:
        if faces >= 40:
            return 10.0, "bow/snow lid: gentle 10 deg UV-safe dissolve"
        return 0.0, "ribbon strip: protect (<40 faces)"
    if "snowman_body" in tagset:
        return 14.0, "snowman body/hat: 14 deg UV-safe dissolve"
    if "snowman_scarf" in tagset:
        return 10.0, "snowman scarf/accessories: gentle 10 deg UV-safe"
    # static village
    if "roof_snow" in tagset:
        return 14.0, "roof snow blanket: 14 deg UV-safe (full sculpted height kept)"
    if "lamp_post" in tagset:
        return 14.0, "street lantern post: 14 deg UV-safe"
    if faces >= 60:
        return 18.0, "building wall/roof: 18 deg UV-safe dissolve"
    if faces >= 30:
        return 12.0, "static feature 30-59 faces: gentle 12 deg UV-safe"
    return 0.0, "tiny architectural trim <30 faces: protect"


def audit_bm(bm) -> dict:
    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    tris = sum(len(f.verts) - 2 for f in bm.faces)
    return {
        "vertices": len(bm.verts),
        "polygons": len(bm.faces),
        "triangles": tris,
        "edges": len(bm.edges),
        "boundary_edges": sum(1 for e in bm.edges if e.is_boundary),
        "non_manifold_edges": sum(1 for e in bm.edges if not e.is_manifold),
        "wire_edges": sum(1 for e in bm.edges if e.is_wire),
        "loose_vertices": sum(1 for v in bm.verts if not v.link_faces),
    }


def _boundary_loops(bm):
    """Connected boundary-edge chains, each as (edges, bbox_span)."""
    boundary = {e for e in bm.edges if e.is_boundary}
    loops = []
    while boundary:
        seed = boundary.pop()
        stack = [seed]
        group = [seed]
        verts = set(seed.verts)
        while stack:
            edge = stack.pop()
            for v in edge.verts:
                for nxt in v.link_edges:
                    if nxt in boundary:
                        boundary.remove(nxt)
                        stack.append(nxt)
                        group.append(nxt)
                        verts.update(nxt.verts)
        span = max((max(co[i] for co in (v.co for v in verts)) - min(co[i] for co in (v.co for v in verts))) for i in range(3))
        loops.append((group, span))
    return loops


def _uvs_match_at_vertex(e, f1, f2, v, uv_layer) -> bool:
    uv1 = uv2 = None
    for l in f1.loops:
        if l.vert == v:
            uv1 = l[uv_layer].uv
            break
    for l in f2.loops:
        if l.vert == v:
            uv2 = l[uv_layer].uv
            break
    return uv1 is not None and uv2 is not None and (uv1 - uv2).length <= 1e-4


def _edge_uv_continuous(e, uv_layer) -> bool:
    if len(e.link_faces) != 2 or uv_layer is None:
        return False
    f1, f2 = e.link_faces
    return all(_uvs_match_at_vertex(e, f1, f2, v, uv_layer) for v in e.verts)


def clean_and_optimize_island(bm, angle_deg: float, allow_small_holes: bool) -> int:
    """UV-safe topology cleanup + planar dissolve.  NEVER flips winding globally.

    Raw FBX winding is the authored truth (99.4% of custom normals agree with it).
    `recalc_face_normals` was flipping open architectural shells and snow caps,
    producing invisible backfaces and pitch-black triangles.
    """
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=DEGENERATE_DISTANCE)
    bm.verts.index_update()
    seen, duplicate = set(), []
    for face in bm.faces:
        key = tuple(sorted(v.index for v in face.verts))
        if key in seen:
            duplicate.append(face)
        else:
            seen.add(key)
    if duplicate:
        bmesh.ops.delete(bm, geom=duplicate, context="FACES_ONLY")
    for geom, kind in (([e for e in bm.edges if not e.link_faces], "EDGES"), ([v for v in bm.verts if not v.link_faces], "VERTS")):
        if geom:
            bmesh.ops.delete(bm, geom=geom, context=kind)

    holes_filled = 0
    if allow_small_holes:
        small_edges = []
        for edges, span in _boundary_loops(bm):
            if len(edges) <= SMALL_HOLE_MAX_SIDES and span <= SMALL_HOLE_MAX_SPAN:
                small_edges.extend(edges)
        if small_edges:
            before_faces = set(bm.faces)
            try:
                bmesh.ops.holes_fill(bm, edges=small_edges, sides=SMALL_HOLE_MAX_SIDES)
                new_faces = [f for f in bm.faces if f not in before_faces]
                for f in new_faces:
                    neighbors = [e.link_faces[1] if e.link_faces[0] == f else e.link_faces[0]
                                 for e in f.edges if len(e.link_faces) == 2
                                 and (e.link_faces[1] if e.link_faces[0] == f else e.link_faces[0]) in before_faces]
                    if neighbors:
                        avg_n = Vector((0, 0, 0))
                        for nf in neighbors:
                            avg_n += nf.normal
                        if avg_n.length > 1e-8 and f.normal.dot(avg_n.normalized()) < 0.0:
                            f.normal_flip()
                holes_filled = len(new_faces)
            except Exception:
                pass

    if angle_deg > 0.0 and len(bm.faces) >= 4:
        bmesh.ops.dissolve_limit(
            bm, angle_limit=math.radians(angle_deg), use_dissolve_boundaries=False,
            verts=list(bm.verts), edges=list(bm.edges), delimit={"UV"},
        )

    bmesh.ops.triangulate(bm, faces=list(bm.faces), quad_method="BEAUTY", ngon_method="BEAUTY")
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=DEGENERATE_DISTANCE)
    for geom, kind in (([e for e in bm.edges if not e.link_faces], "EDGES"), ([v for v in bm.verts if not v.link_faces], "VERTS")):
        if geom:
            bmesh.ops.delete(bm, geom=geom, context=kind)

    # Smooth normals ONLY inside UV islands and across shallow creases; UV seams
    # and hard edges (>37 deg) get split normals so facades never smear dark.
    uv_layer = bm.loops.layers.uv.active
    for face in bm.faces:
        face.smooth = True
    for edge in bm.edges:
        ok = False
        if len(edge.link_faces) == 2 and _edge_uv_continuous(edge, uv_layer):
            try:
                ok = edge.calc_face_angle(0.0) < HARD_EDGE_ANGLE
            except ValueError:
                ok = False
        edge.smooth = ok
    bm.normal_update()
    return holes_filled


def make_material():
    mat = bpy.data.materials.new("Yule_PalettePaintedSnow")
    mat.use_nodes = True
    mat.use_backface_culling = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (440, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (80, 0)
    bsdf.inputs["Roughness"].default_value = 0.95
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
    albedo = bpy.data.images.load(ALBEDO_PATH, check_existing=True)
    albedo.name = "YuleAtlas_Quantised_2048"
    albedo.colorspace_settings.name = "sRGB"
    tex = nodes.new("ShaderNodeTexImage")
    tex.name = "Pixel albedo (56 colours)"
    tex.image = albedo
    tex.interpolation = "Closest"
    tex.location = (-380, 120)
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if os.path.exists(EMISSIVE_PATH):
        emissive = bpy.data.images.load(EMISSIVE_PATH, check_existing=True)
        emissive.name = "YuleAtlas_WarmWindows"
        emissive.colorspace_settings.name = "sRGB"
        etex = nodes.new("ShaderNodeTexImage")
        etex.name = "Warm window emissive mask"
        etex.image = emissive
        etex.interpolation = "Closest"
        etex.location = (-380, -180)
        links.new(etex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mat.diffuse_color = (0.82, 0.84, 0.9, 1.0)
    return mat


def main():
    started = time.time()
    for folder in (MODEL_DIR, TEX_DIR, SOURCE_DIR, OUT_DIR):
        os.makedirs(folder, exist_ok=True)
    if not os.path.exists(ALBEDO_PATH):
        raise FileNotFoundError("Run tools/build_yule_textures.py first: " + ALBEDO_PATH)
    fbx_path, atlas_raw_path = locate_raw()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=fbx_path)
    imported = next(o for o in bpy.data.objects if o.type == "MESH")
    raw_mesh = imported.data
    world_matrix = imported.matrix_world.copy()
    raw_report = {
        "imported_object": imported.name,
        "verts_raw": len(raw_mesh.vertices),
        "polygons_raw": len(raw_mesh.polygons),
        "raw_uv_layers": [u.name for u in raw_mesh.uv_layers],
        "raw_matrix_world": [list(row) for row in world_matrix],
        "fbx_sha256": sha256(fbx_path),
        "raw_atlas_sha256": sha256(atlas_raw_path),
        "source_fbx_bytes": os.path.getsize(fbx_path),
        "raw_atlas_bytes": os.path.getsize(atlas_raw_path),
    }
    print("YULE raw", json.dumps({k: raw_report[k] for k in ("verts_raw", "polygons_raw", "imported_object")}))

    # Pull raw topology/UV into plain Python once.  FBX transform is applied here
    # so every later object lives in final world (Blender Z-up) coordinates.
    bm_raw = bmesh.new()
    bm_raw.from_mesh(raw_mesh)
    bm_raw.verts.ensure_lookup_table()
    bm_raw.faces.ensure_lookup_table()
    uv_layer = bm_raw.loops.layers.uv.active
    nverts = len(bm_raw.verts)
    parent = list(range(nverts))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for edge in bm_raw.edges:
        ra, rb = find(edge.verts[0].index), find(edge.verts[1].index)
        if ra != rb:
            parent[rb] = ra
    comp_faces = defaultdict(list)
    for face in bm_raw.faces:
        root = min(find(v.index) for v in face.verts)
        comp_faces[root].append(face.index)
    comp_verts = defaultdict(set)
    for root, face_ids in comp_faces.items():
        for fid in face_ids:
            comp_verts[root].update(v.index for v in bm_raw.faces[fid].verts)
    raw_report["source_components"] = len(comp_faces)
    raw_report["source_triangles"] = sum(len(f.verts) - 2 for f in bm_raw.faces)
    print("YULE source islands", raw_report["source_components"], "triangles", raw_report["source_triangles"])

    # Extract faces & loops data before deleting bmesh reference.
    raw_co_world = [world_matrix @ v.co for v in bm_raw.verts]
    extracted = {}
    for root, face_ids in comp_faces.items():
        verts_local_index = {vi: k for k, vi in enumerate(sorted(comp_verts[root]))}
        verts = [tuple(raw_co_world[vi]) for vi in sorted(comp_verts[root])]
        faces, uvs, mat_ids = [], [], []
        for fid in face_ids:
            face = bm_raw.faces[fid]
            faces.append([verts_local_index[v.index] for v in face.verts])
            uvs.extend([tuple(l[uv_layer].uv) for l in face.loops])
            mat_ids.append(face.material_index)
        extracted[root] = {"verts": verts, "faces": faces, "uvs": uvs, "mat_ids": mat_ids}
    bm_raw.free()
    raw_mesh.use_fake_user = True
    bpy.data.objects.remove(imported, do_unlink=True)

    # Archive untouched, world-space raw mesh in its own hidden collection.
    raw_archive_mesh = raw_mesh
    raw_archive_mesh.name = "YuleVillage_RawBaseline"
    raw_archive = bpy.data.objects.new("YuleVillage_RawBaseline", raw_archive_mesh)
    archive_collection = bpy.data.collections.new("00_BASELINE_RAW_DoNotExport")
    bpy.context.scene.collection.children.link(archive_collection)
    archive_collection.objects.link(raw_archive)
    raw_archive.matrix_world = world_matrix
    archive_collection.hide_render = True
    archive_collection.hide_viewport = True

    work_collection = bpy.data.collections.new("_WorkParts")
    bpy.context.scene.collection.children.link(work_collection)
    for coll in list(bpy.data.collections):
        if coll.name == "Collection":
            bpy.data.collections.remove(coll)
    mat = make_material()

    # ---------------- classification ----------------
    tree_roots = set()
    for root, data in extracted.items():
        if root in GROUND_ROOTS or root in SNOWMAN_ROOTS or root in GIFT_BASE_ROOTS or root in GIFT_ACCESSORY_ROOTS:
            continue
        xs = [v[0] for v in data["verts"]]
        ys = [v[1] for v in data["verts"]]
        zs = [v[2] for v in data["verts"]]
        cx, cy = (min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5
        if math.hypot(cx - TREE_CENTRE[0], cy - TREE_CENTRE[1]) < TREE_RADIUS and max(zs) > TREE_MIN_ZMAX:
            tree_roots.add(root)
    # Which gift owns each accessory was resolved by footprint containment; recreate it dynamically.
    gift_members = {r: [] for r in GIFT_BASE_ROOTS}
    for r in GIFT_BASE_ROOTS:
        gift_members[r].append(r)
    base_bounds = {}
    for r in GIFT_BASE_ROOTS:
        d = extracted[r]
        mn = [min(v[i] for v in d["verts"]) for i in range(3)]
        mx = [max(v[i] for v in d["verts"]) for i in range(3)]
        base_bounds[r] = (mn, mx)
    for a in GIFT_ACCESSORY_ROOTS:
        d = extracted[a]
        xs = [v[0] for v in d["verts"]]
        ys = [v[1] for v in d["verts"]]
        cx, cy = (min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5
        owners = []
        for r in GIFT_BASE_ROOTS:
            mn, mx = base_bounds[r]
            if mn[0] - 0.004 <= cx <= mx[0] + 0.004 and mn[1] - 0.004 <= cy <= mx[1] + 0.004:
                owners.append((math.hypot(cx - (mn[0] + mx[0]) * 0.5, cy - (mn[1] + mx[1]) * 0.5), r))
        if not owners:
            raise RuntimeError(f"accessory {a} has no gift owner")
        owners.sort()
        gift_members[owners[0][1]].append(a)
    # Sort gifts spatially (front-left -> back-right, then depth) and relabel G01..G11.
    def gift_sort_key(r):
        mn, mx = base_bounds[r]
        return (round((mn[1] + mx[1]) * 0.5, 1), (mn[0] + mx[0]) * 0.5)
    ordered_bases = sorted(GIFT_BASE_ROOTS, key=gift_sort_key)
    root_to_gift = {}
    for index, r in enumerate(ordered_bases, 1):
        for member in gift_members[r]:
            root_to_gift[member] = f"Yule_Gift_{index:02d}"

    assignments = {}
    for root, data in extracted.items():
        zs = [v[2] for v in data["verts"]]
        xs = [v[0] for v in data["verts"]]
        ys = [v[1] for v in data["verts"]]
        if root in GROUND_ROOTS:
            group, role, tags = "Ground", "snow ground / base plate", ["base_ground", "static_archival"]
        elif root in ROOF_SNOW_CAPS:
            group, role, tags = "Backdrop", "sculpted roof snow blanket", ["roof_snow"]
        elif root in SNOWMAN_ROOTS:
            group = "Snowman"
            role = "snowman red hat + head" if root == 487 else "snowman snowy body" if root == 366 else "snowman scarf" if root == 13319 else "snowman mitten/button"
            tags = ["snowman_body"] if root in (487, 366) else ["snowman_scarf"]
            # hat/head shell is the biggest snowman island; treat it as primary body
        elif root in root_to_gift:
            group = root_to_gift[root]
            if root in GIFT_BASE_ROOTS:
                role, tags = "gift box base", ["gift_base"]
            else:
                role = "gift ribbon / bow / snow lid"
                tags = ["gift_accessory"]
        elif root in tree_roots:
            # v2: the golden topper gets its own always-on emissive material.
            # It shares the trunk pivot so it still rides the wind shader.
            group = "Star" if root == 6053 else "Tree"
            if root == 5903:
                role, tags = "main evergreen foliage", ["tree_foliage"]
            elif root == 15683:
                role, tags = "inner evergreen tier", ["tree_foliage"]
            elif root == 6053:
                role, tags = "golden top star", ["tree_star"]
            elif root == 14551:
                role, tags = "wooden trunk", ["tree_trunk"]
            else:
                role, tags = "tree ornament / garland / snow cap", ["tree_ornament"]
        else:
            group, role, tags = "Backdrop", "static village structure / prop", []
            if root in (223, 14271):
                role, tags = "street lantern post", ["lamp_post"]
            elif len(data["faces"]) >= 120 and max(zs) > 0.48 and (min(zs) > 0.40):
                role, tags = "roof snow cap", ["roof_snow"]
        assignments[root] = {"group": group, "role": role, "tags": tags}

    # Summaries before modification (polygons and triangles).
    raw_face_count = sum(len(d["faces"]) for d in extracted.values())
    raw_tri_count = sum(sum(len(f) - 2 for f in d["faces"]) for d in extracted.values())
    assert len(extracted) == 861, f"expected 861 islands, got {len(extracted)}"
    assert len(gift_members) == 11 and all(len(v) >= 2 for v in gift_members.values())

    # ---------------- per-island geometry optimisation ----------------
    parts = []
    objects_by_group = defaultdict(list)
    for order_index, (root, data) in enumerate(sorted(extracted.items())):
        info = assignments[root]
        tags = info["tags"]
        me = bpy.data.meshes.new(f"YulePart_{root:05d}")
        verts = list(data["verts"])
        if root == 6053:
            # Star is sculpted as a flat relief lying in the Blender YZ plane
            # (thin along Blender X -> edge-on to Godot's front camera).  Rotate
            # its local XY footprint 90 deg around its own centre so its face
            # looks along +Z toward the player, while keeping vertices relative
            # to the Tree trunk pivot (so wind deformation matches vertex-for-vertex).
            cx = sum(v[0] for v in verts) / len(verts)
            cy = sum(v[1] for v in verts) / len(verts)
            verts = [(cx + (v[1] - cy), cy - (v[0] - cx), v[2]) for v in verts]
            data["verts_baked"] = verts
        me.from_pydata(verts, [], data["faces"])
        uv = me.uv_layers.new(name="UVMap")
        flat_uv = [coord for pair in data["uvs"] for coord in pair]
        uv.data.foreach_set("uv", flat_uv)
        me.materials.append(mat)
        for poly, mat_id in zip(me.polygons, data["mat_ids"]):
            poly.material_index = 0  # one shared palette material slot
        me.update()
        bm = bmesh.new()
        bm.from_mesh(me)
        before = audit_bm(bm)
        # Only genuinely closed solid primitives receive tiny-pinhole caps
        # (body, trunk, box bases, lamp housings).  NEVER snow blankets, roof caps
        # or architectural shells -- capping those is what deleted snow earlier.
        allow_holes = (root in (366, 14551) or root in GIFT_BASE_ROOTS or root in (223, 14271))
        angle_deg, bucket = policy_for(info["role"], before["polygons"], tags)
        holes = clean_and_optimize_island(bm, angle_deg, allow_holes)
        after = audit_bm(bm)
        bm.to_mesh(me)
        bm.free()
        me.update()
        obj = bpy.data.objects.new(f"part_{root:05d}", me)
        work_collection.objects.link(obj)
        obj["yule_role"] = info["role"]
        obj["yule_group"] = info["group"]
        objects_by_group[info["group"]].append(obj)
        ratio = round(after["triangles"] / max(1, before["triangles"]), 4)
        parts.append({
            "root": root, "object": obj.name, "group": info["group"], "role": info["role"], "tags": tags,
            "ratio": ratio, "angle_limit_deg": angle_deg, "policy": bucket, "decimated": angle_deg > 0.0,
            "decimator": "bmesh dissolve_limit(UV-safe)", "holes_filled": holes,
            "bbox_min": [round(min(v[i] for v in verts), 5) for i in range(3)],
            "bbox_max": [round(max(v[i] for v in verts), 5) for i in range(3)],
            "before": before, "after_weld": before, "after": after,
        })
        if (order_index + 1) % 100 == 0:
            print(f"YULE processed {order_index + 1}/{len(extracted)} parts")

    # ---------------- join semantic runtime objects ----------------
    runtime_collection = bpy.data.collections.new("01_YULE_RUNTIME_EXPORT")
    bpy.context.scene.collection.children.link(runtime_collection)
    archive_collection.objects.unlink(raw_archive)
    archive_collection.objects.link(raw_archive)  # stays archived

    def join_group(name, group_names):
        objs = []
        for g in group_names:
            objs.extend(objects_by_group.get(g, []))
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        result = bpy.context.view_layer.objects.active
        result.name = name
        result.data.name = name + "_Mesh"
        # Move from work collection to runtime collection.
        for c in list(result.users_collection):
            c.objects.unlink(result)
        runtime_collection.objects.link(result)
        result["yule_source_parts"] = len(objs)
        return result

    final_objects = {}
    final_objects["Ground"] = join_group("Yule_Ground", ["Ground"])
    final_objects["Backdrop"] = join_group("Yule_Backdrop", ["Backdrop"])
    final_objects["Tree"] = join_group("Yule_Tree", ["Tree"])
    final_objects["Star"] = join_group("Yule_Star", ["Star"])
    final_objects["Snowman"] = join_group("Yule_Snowman", ["Snowman"])
    # Set pivots: tree at trunk bottom centre, snowman at base centre, each gift at its box base centre.
    def bounds_of_object(obj):
        coords = [obj.matrix_world @ v.co for v in obj.data.vertices]
        mn = Vector((min(c[i] for c in coords) for i in range(3)))
        mx = Vector((max(c[i] for c in coords) for i in range(3)))
        return mn, mx

    pivots = {}
    # Tree: base at trunk footprint centre; trunk root 14551 bounds known/measured from parts.
    trunk_bounds = next(p for p in parts if p["root"] == 14551)
    tmn, tmx = trunk_bounds["bbox_min"], trunk_bounds["bbox_max"]
    pivots["Tree"] = Vector(((tmn[0] + tmx[0]) * 0.5, (tmn[1] + tmx[1]) * 0.5, tmn[2]))
    for key in ("Tree", "Snowman", "Star"):
        obj = final_objects[key]
        if key == "Snowman":
            # assembled bounds were captured before origin changes; compute now at origin
            mn, mx = bounds_of_object(obj)
            pivot = Vector(((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, mn.z))
        else:
            pivot = pivots["Tree"]
        obj.data.transform(Matrix.Translation(-pivot))
        obj.location = pivot
        obj.data.update()
        pivots[key] = pivot
    # Gifts: join each, pivot from its base box footprint plus group min z.
    for index, base_root in enumerate(ordered_bases, 1):
        gname = f"Yule_Gift_{index:02d}"
        obj = join_group(gname, [gname])
        member_roots = gift_members[base_root]
        all_pts = [v for r in member_roots for v in extracted[r]["verts"]]
        zmin = min(v[2] for v in all_pts)
        bmn, bmx = base_bounds[base_root]
        pivot = Vector(((bmn[0] + bmx[0]) * 0.5, (bmn[1] + bmx[1]) * 0.5, zmin))
        obj.data.transform(Matrix.Translation(-pivot))
        obj.location = pivot
        obj.data.update()
        pivots[gname] = pivot
        final_objects[gname] = obj

    # Remove now-empty work collection.
    bpy.data.collections.remove(work_collection)

    # ---------------- computed totals ----------------
    def obj_stats(obj):
        me = obj.data
        me.calc_loop_triangles()
        return {"vertices": len(me.vertices), "polygons": len(me.polygons), "triangles": len(me.loop_triangles), "loose_edges": sum(1 for e in me.edges if e.is_loose)}

    groups_summary = defaultdict(lambda: {"parts": 0, "before": {"vertices": 0, "polygons": 0, "triangles": 0}, "after": {"vertices": 0, "polygons": 0, "triangles": 0}, "holes_filled": 0})
    for p in parts:
        g = "Gift" if p["group"].startswith("Yule_Gift") else p["group"]
        s = groups_summary[g]
        s["parts"] += 1
        s["holes_filled"] += p["holes_filled"]
        for field in ("vertices", "polygons", "triangles"):
            s["before"][field] += p["before"][field]
            s["after"][field] += p["after"][field]
    per_object = {}
    for name, obj in final_objects.items():
        st = obj_stats(obj)
        per_object[name] = {**st, "pivot_blender": [round(v, 5) for v in obj.location], "source_parts": int(obj["yule_source_parts"])}
    # Reconcile group totals with Blender's final validated meshes (after the join
    # pass, which can discard a stray degenerate face).
    for g in groups_summary:
        groups_summary[g]["after"] = {field: 0 for field in ("vertices", "polygons", "triangles")}
    for name, st in per_object.items():
        g = "Gift" if name.startswith("Yule_Gift") else name.replace("Yule_", "")
        if g in groups_summary:
            for field in ("vertices", "polygons", "triangles"):
                groups_summary[g]["after"][field] += st[field]
    total_before = {"vertices": sum(p["before"]["vertices"] for p in parts), "polygons": sum(p["before"]["polygons"] for p in parts), "triangles": sum(p["before"]["triangles"] for p in parts)}
    total_after = {"vertices": sum(v["vertices"] for v in per_object.values()), "polygons": sum(v["polygons"] for v in per_object.values()), "triangles": sum(v["triangles"] for v in per_object.values())}

    # ---------------- export GLBs ----------------
    def export_glb(name, objs):
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        path = os.path.join(MODEL_DIR, name + ".glb")
        bpy.ops.export_scene.gltf(
            filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
            export_materials="EXPORT", export_cameras=False, export_lights=False, export_animations=False,
            export_texcoords=True, export_normals=True, export_tangents=False,
        )
        return {"file": os.path.relpath(path, ROOT_DIR).replace("\\", "/"), "bytes": os.path.getsize(path), "objects": [o.name for o in objs]}

    exports = {}
    exports["Yule_Ground"] = export_glb("yule_ground_pixel", [final_objects["Ground"]])
    exports["Yule_Backdrop"] = export_glb("yule_backdrop_pixel", [final_objects["Backdrop"]])
    exports["Yule_Tree"] = export_glb("yule_tree_pixel", [final_objects["Tree"]])
    exports["Yule_Star"] = export_glb("yule_star_pixel", [final_objects["Star"]])
    exports["Yule_Snowman"] = export_glb("yule_snowman_pixel", [final_objects["Snowman"]])
    gift_list = [final_objects[f"Yule_Gift_{i:02d}"] for i in range(1, 12)]
    exports["Yule_Gifts"] = export_glb("yule_gifts_pixel", gift_list)

    # Editable source .blend, with runtime objects and the hidden baseline raw object.
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.scene.render.engine = "BLENDER_EEVEE"
    bpy.context.scene["yule_notes"] = "Optional: hide 01_YULE_RUNTIME_EXPORT to inspect 00_BASELINE_RAW_DoNotExport."
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)

    # Building footprints in Blender world XY (before pivot translation: Backdrop
    # stays at origin), used by Godot to keep draggable gifts out of walls.
    footprints = []
    for p in parts:
        if p["group"] != "Backdrop" or "lamp_post" in p["tags"] or "roof_snow" in p["tags"]:
            continue
        b0, b1 = p["bbox_min"], p["bbox_max"]
        sx, sy, sz = b1[0] - b0[0], b1[1] - b0[1], b1[2] - b0[2]
        if sz > 0.20 and b0[2] < 0.085 and sx > 0.06 and sy > 0.06:
            footprints.append({"min_x": round(b0[0], 5), "max_x": round(b1[0], 5), "min_y": round(b0[1], 5), "max_y": round(b1[1], 5), "root": p["root"]})
    report_footprints = footprints

    report = {
        "schema": "yule_hearth.optimization.v1",
        "source": {"fbx": os.path.relpath(fbx_path, ROOT_DIR).replace("\\", "/"), "atlas": os.path.relpath(atlas_raw_path, ROOT_DIR).replace("\\", "/")},
        "raw": raw_report,
        "guide_params": {
            "cross_seam_weld": False, "global_normal_recalc": False,
            "dissolve_distance": DEGENERATE_DISTANCE,
            "hard_edge_angle_rad": HARD_EDGE_ANGLE, "small_hole_max_sides": SMALL_HOLE_MAX_SIDES,
            "small_hole_max_span": SMALL_HOLE_MAX_SPAN,
            "decimator": "bmesh.ops.dissolve_limit(delimit={'UV'}, angle_limit per role); no cross-seam vertex merge; original winding preserved",
            "triangulation": "BEAUTY after UV-safe dissolve", "material": {"roughness": 0.95, "metallic": 0.0, "specular": 0.0, "cull_mode": "CULL_BACK", "sampler": "nearest + mipmaps in Godot"},
        },
        "texture": {"atlas_png": os.path.relpath(ALBEDO_PATH, ROOT_DIR).replace("\\", "/"), "size": [ATLAS_SIZE, ATLAS_SIZE], "palette_size": 56, "emissive_png": os.path.relpath(EMISSIVE_PATH, ROOT_DIR).replace("\\", "/")},
        "classification_rules": {
            "ground_root": sorted(GROUND_ROOTS), "snowman_roots": SNOWMAN_ROOTS,
            "gift_base_roots_spatial_order": ordered_bases, "gift_members": {f"Yule_Gift_{i:02d}": sorted(gift_members[r]) for i, r in enumerate(ordered_bases, 1)},
            "tree_rule": {"centre_xy": TREE_CENTRE, "radius": TREE_RADIUS, "min_bbox_zmax": TREE_MIN_ZMAX, "root_count": len(tree_roots)},
            "roof_snow_trim": roof_snow_trim,
        },
        "totals": {"before": total_before, "after": total_after,
                   "reduction": {field: round(1.0 - total_after[field] / total_before[field], 4) for field in ("vertices", "polygons", "triangles")},
                   "island_count": len(parts)},
        "groups": dict(groups_summary),
        "pivots_blender": {k: [round(x, 5) for x in v] for k, v in pivots.items()},
        "per_object": per_object,
        "house_footprints_blender": report_footprints,
        "exports": exports,
        "blend": os.path.relpath(BLEND_PATH, ROOT_DIR).replace("\\", "/"),
        "elapsed_seconds": round(time.time() - started, 1),
    }
    with open(REPORT_PATH, "w", encoding="utf-8") as handle:
        json.dump(report, handle, ensure_ascii=False, indent=1)
    with open(PARTS_PATH, "w", encoding="utf-8") as handle:
        json.dump({"schema": "yule_hearth.semantic_parts.v1", "parts": parts}, handle, ensure_ascii=False, indent=1)
    print("YULE_OPTIMIZE_OK", json.dumps({"before": total_before, "after": total_after, "reduction": report["totals"]["reduction"], "exports": {k: v["bytes"] for k, v in exports.items()}}, ensure_ascii=False))


if __name__ == "__main__":
    main()
