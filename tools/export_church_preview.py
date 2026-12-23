from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
FRAME_DIR = ROOT / "render" / "church_frames"
OUT = ROOT / "render"

paths = sorted(FRAME_DIR.glob("frame_*.png"))
if not paths:
    raise SystemExit("No chapel frames found. Run scenes/church_preview.tscn first.")

frames = [Image.open(path).convert("RGB") for path in paths]
sizes = {frame.size for frame in frames}
if sizes != {(480, 360)}:
    raise SystemExit(f"Unexpected chapel frame sizes: {sorted(sizes)}")

# One shared 128-colour palette for every frame; no dithering, so the stepped
# pixel art and the palette-limited ruins texture stay crisp and flicker-free.
palette_source = frames[len(frames) // 2].quantize(
    colors=128,
    method=Image.Quantize.MEDIANCUT,
    dither=Image.Dither.NONE,
)
indexed = [frame.quantize(palette=palette_source, dither=Image.Dither.NONE) for frame in frames]

gif_path = OUT / "dawn_chapel_preview.gif"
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
poster.save(OUT / "dawn_chapel_native.png")
poster.resize((960, 720), Image.Resampling.NEAREST).save(OUT / "dawn_chapel_preview.png")

with Image.open(gif_path) as check:
    gif_frames = getattr(check, "n_frames", 1)
    gif_size = check.size
    gif_duration = check.info.get("duration", 0)
print(
    f"DAWN_CHAPEL_PREVIEW_OK frames={len(frames)} gif_frames={gif_frames} "
    f"size={gif_size[0]}x{gif_size[1]} duration_ms={gif_duration} bytes={gif_path.stat().st_size}"
)
