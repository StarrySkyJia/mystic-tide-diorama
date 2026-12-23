import bpy
import json
import os

ROOT = r"D:\AI\Project\workSpace\mystic-sea\assets"
OUT = r"D:\AI\Project\godotGame\tools_out"
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
report = {}

for label, filename in [("environment", "environment.glb"), ("boat", "boat.glb")]:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, filename))
    objects = [o for o in bpy.data.objects if o not in before]
    entries = []
    for obj in objects:
        if obj.type != "MESH":
            continue
        images = []
        for slot in obj.material_slots:
            mat = slot.material
            if not mat or not mat.use_nodes:
                continue
            for node in mat.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image:
                    images.append({
                        "image": node.image.name,
                        "size": list(node.image.size),
                        "filepath": node.image.filepath,
                    })
        entries.append({
            "name": obj.name,
            "vertices": len(obj.data.vertices),
            "polygons": len(obj.data.polygons),
            "dimensions": [round(v, 5) for v in obj.dimensions],
            "location": [round(v, 5) for v in obj.location],
            "materials": [slot.material.name if slot.material else "" for slot in obj.material_slots],
            "images": images,
        })
    report[label] = entries

path = os.path.join(OUT, "mystic_model_report.json")
with open(path, "w", encoding="utf-8") as handle:
    json.dump(report, handle, ensure_ascii=False, indent=2)
print("MYSTIC_MODEL_REPORT", path)
for label, entries in report.items():
    print(label.upper(), "meshes", len(entries), "vertices", sum(e["vertices"] for e in entries))
    for entry in entries:
        print(entry["name"], entry["vertices"], entry["dimensions"], entry["materials"])
