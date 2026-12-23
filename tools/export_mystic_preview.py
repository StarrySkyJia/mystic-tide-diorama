from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(r"D:\AI\Project\godotGame")
FRAME_DIR = ROOT / "render" / "mystic_frames"
OUT = ROOT / "render"
paths = sorted(FRAME_DIR.glob("frame_*.png"))
if not paths:
    raise SystemExit("No Godot frames found. Run scenes/island_preview.tscn first.")

frames = [Image.open(path).convert("RGB") for path in paths]
# One shared palette prevents palette flicker. Dither is explicitly disabled.
palette_source = frames[len(frames) // 2].quantize(
    colors=128,
    method=Image.Quantize.MEDIANCUT,
    dither=Image.Dither.NONE,
)
indexed = [
    frame.quantize(palette=palette_source, dither=Image.Dither.NONE)
    for frame in frames
]
gif_path = OUT / "mystic_island_preview.gif"
indexed[0].save(
    gif_path,
    save_all=True,
    append_images=indexed[1:],
    duration=83,
    loop=0,
    disposal=2,
    optimize=False,
)
poster = frames[len(frames) // 2]
poster.save(OUT / "mystic_island_native.png")
poster.resize((960, 720), Image.Resampling.NEAREST).save(OUT / "mystic_island_preview.png")
before_path = ROOT / "tools_out" / "mystic_before_mesh_repair.png"
if before_path.exists():
    comparison = Image.new("RGB", (960, 384), (16, 18, 29))
    comparison.paste(Image.open(before_path).convert("RGB"), (0, 24))
    comparison.paste(poster, (480, 24))
    draw = ImageDraw.Draw(comparison)
    draw.text((12, 7), "BEFORE - split vertices / holes", fill=(224, 220, 230))
    draw.text((492, 7), "AFTER - welded / repaired low-poly", fill=(224, 220, 230))
    comparison.save(OUT / "mystic_island_repair_comparison.png")
print(f"MYSTIC_PREVIEW_OK frames={len(frames)} gif={gif_path} bytes={gif_path.stat().st_size}")
