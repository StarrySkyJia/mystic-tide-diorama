from PIL import Image, ImageDraw
from pathlib import Path
import json
import collections

root = Path(r"D:\AI\Project\godotGame")
r = json.loads((root / "tools_out" / "church_optimization_report.json").read_text(encoding="utf-8"))
names = ["JellyfishA", "JellyfishB", "JellyfishC", "JellyfishD", "JellyfishE", "SeaweedA", "SeaweedB", "SeaweedC", "SeaweedD", "SeaweedE"]
sheet = Image.new("RGB", (5 * 200, 2 * 220), (20, 24, 36))
d = ImageDraw.Draw(sheet)
for i, n in enumerate(names):
    p = r["parts"][n]
    matches = list((root / "assets").glob("church_ruins_pixel_*" + p["source_part"] + "_basecolor.png"))
    im = Image.open(matches[0]).convert("RGB")
    c = collections.Counter(im.get_flattened_data())
    print(n, p["source_part"], im.size, len(c), c.most_common(5))
    col = i % 5
    row = i // 5
    sheet.paste(im.resize((192, 192), Image.Resampling.NEAREST), (col * 200 + 4, row * 220 + 22))
    d.text((col * 200 + 6, row * 220 + 5), n, fill=(230, 220, 220))
sheet.save(root / "tools_out" / "church_organic_textures.png")
