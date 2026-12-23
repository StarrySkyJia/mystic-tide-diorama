# -*- coding: utf-8 -*-
"""Read-only audit of the original church-ruins GLB (scene B of mystic-sea).

Run:
    blender.exe -b --python tools/inspect_church_source.py

Writes tools_out/church_source_audit.json and prints a compact table. The
source GLB is imported into an empty in-memory scene and never modified.
"""
import json
import os
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(os.path.dirname(ROOT), "workSpace", "mystic-sea", "assets")
GLB = os.path.join(SOURCE, "scene_b.glb")
OUT = os.path.join(ROOT, "tools_out", "church_source_audit.json")


def audit_mesh(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    result = {
        "vertices": len(bm.verts),
        "edges": len(bm.edges),
        "faces": len(bm.faces),
        "triangles": sum(len(f.verts) - 2 for f in bm.faces),
        "boundary_edges": sum(1 for e in bm.edges if e.is_boundary),
        "non_manifold_edges": sum(1 for e in bm.edges if not e.is_manifold),
        "loose_vertices": sum(1 for v in bm.verts if not v.link_edges),
        "degenerate_faces": sum(1 for f in bm.faces if f.calc_area() < 1e-12),
        "uv_layers": len(bm.loops.layers.uv),
    }
    bm.free()
    return result


def texture_info(image):
    if image is None:
        return None
    return {
        "name": image.name,
        "size": list(image.size),
        "channels": image.channels,
        "depth": image.depth,
        "filepath": image.filepath,
        "packed": image.packed_file is not None,
        "colorspace": image.colorspace_settings.name,
    }


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
scene = bpy.context.scene
report = {
    "source_glb": GLB,
    "source_bytes": os.path.getsize(GLB),
    "blender_version": bpy.app.version_string,
    "objects": [],
    "images": [],
    "materials": [],
}
for obj in sorted(scene.objects, key=lambda o: o.name):
    entry = {"name": obj.name, "type": obj.type, "parent": obj.parent.name if obj.parent else None,
             "location": [round(v, 5) for v in obj.location],
             "rotation_euler_deg": [round(v * 57.29578, 3) for v in obj.rotation_euler],
             "scale": [round(v, 5) for v in obj.scale]}
    if obj.type == "MESH":
        mesh = obj.data
        world_corners = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
        lo = [round(min(c[i] for c in world_corners), 4) for i in range(3)]
        hi = [round(max(c[i] for c in world_corners), 4) for i in range(3)]
        entry.update({
            "mesh": mesh.name,
            "bounds_blender_min": lo,
            "bounds_blender_max": hi,
            "dimensions": [round(hi[i] - lo[i], 4) for i in range(3)],
            "audit": audit_mesh(mesh),
            "materials": [m.name if m else None for m in mesh.materials],
            "uv_layers": [l.name for l in mesh.uv_layers],
            "color_attributes": [a.name for a in mesh.color_attributes],
            "shape_keys": bool(mesh.shape_keys),
            "modifiers": [m.type for m in obj.modifiers],
        })
        for mat in mesh.materials:
            if not mat or not mat.use_nodes:
                continue
            for node in mat.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image:
                    info = texture_info(node.image)
                    info["used_as"] = "linked:" + ",".join(sorted({l.to_node.type + ":" + l.to_socket.name for l in node.outputs[0].links}))
                    entry.setdefault("textures", []).append(info)
    report["objects"].append(entry)

for image in sorted(bpy.data.images, key=lambda i: i.name):
    report["images"].append(texture_info(image))
for mat in sorted(bpy.data.materials, key=lambda m: m.name):
    if mat.use_nodes:
        report["materials"].append({
            "name": mat.name,
            "nodes": [n.type for n in mat.node_tree.nodes],
            "blend_method": getattr(mat, "blend_method", None),
        })

with open(OUT, "w", encoding="utf-8") as handle:
    json.dump(report, handle, ensure_ascii=False, indent=2)

print("CHURCH_SOURCE_AUDIT", OUT)
print("BLENDER", report["blender_version"], "objects", len(report["objects"]), "images", len(report["images"]), "materials", len(report["materials"]))
for e in report["objects"]:
    if e["type"] != "MESH":
        print("NONMESH", e["name"], e["type"], e["parent"])
        continue
    a = e["audit"]
    texs = ",".join("%s:%s" % (t["name"].split("_")[-1], "x".join(map(str, t["size"]))) for t in e.get("textures", []))
    print("%-11s v=%7d f=%6d tri=%6d bnd=%6d nm=%5d deg=%4d  min=%s max=%s  mats=%s tex=[%s]" % (
        e["name"], a["vertices"], a["faces"], a["triangles"], a["boundary_edges"], a["non_manifold_edges"], a["degenerate_faces"],
        e["bounds_blender_min"], e["bounds_blender_max"], e["materials"], texs))
print("TOTAL_VERTS", sum(e.get("audit", {}).get("vertices", 0) for e in report["objects"]))
print("TOTAL_TRIS", sum(e.get("audit", {}).get("triangles", 0) for e in report["objects"]))
