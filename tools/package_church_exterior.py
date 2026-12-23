"""Package the independent exterior preview without resizing the pixel art."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[1]
FRAMES = ROOT / "render" / "church_exterior_frames"
OLD_FRAME = ROOT / "render" / "church_frames" / "frame_000.png"
PREVIEW = ROOT / "render" / "church_exterior_preview.png"
COMPARISON = ROOT / "render" / "church_exterior_comparison.png"
GIF = ROOT / "render" / "church_exterior_preview.gif"


def main() -> None:
    paths = [FRAMES / f"frame_{index:03d}.png" for index in range(72)]
    frames = [Image.open(path).convert("RGB") for path in paths]
    if any(image.size != (480, 360) for image in frames):
        raise RuntimeError("Every frame must remain at the native 480 x 360 viewport")
    frames[0].save(PREVIEW)
    old = Image.open(OLD_FRAME).convert("RGB")
    if old.size != (480, 360):
        raise RuntimeError(f"Unexpected comparison frame size: {old.size}")
    canvas = Image.new("RGB", (960, 398), "#0c1424")
    canvas.paste(old, (0, 38))
    canvas.paste(frames[0], (480, 38))
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype(r"C:\Windows\Fonts\arial.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    draw.text((18, 10), "EXISTING CHURCH", font=font, fill="#d8d7ca")
    draw.text((498, 10), "NEW CHURCH EXTERIOR", font=font, fill="#f0e4c9")
    canvas.save(COMPARISON)
    gif_frames = [
        image.quantize(colors=128, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        for image in frames
    ]
    gif_frames[0].save(
        GIF,
        save_all=True,
        append_images=gif_frames[1:],
        duration=55,
        loop=0,
        optimize=False,
        disposal=2,
    )
    print(f"CHURCH_EXTERIOR_PACKAGE_OK frames={len(frames)} gif={GIF.stat().st_size} bytes")


if __name__ == "__main__":
    main()
