"""Package native Godot frames and a source/optimized comparison."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[1]
FRAMES = ROOT / "render" / "undersea_temple_frames"
SOURCE = ROOT / "tools_out" / "scene_c" / "source_overview.png"
NATIVE = ROOT / "render" / "undersea_temple_native.png"
PREVIEW = ROOT / "render" / "undersea_temple_preview.png"
COMPARISON = ROOT / "render" / "undersea_temple_comparison.png"
GIF = ROOT / "render" / "undersea_temple_preview.gif"


def main() -> None:
    paths = [FRAMES / f"frame_{index:03d}.png" for index in range(72)]
    frames = [Image.open(path).convert("RGB") for path in paths]
    if any(image.size != (640, 360) for image in frames):
        raise RuntimeError("Every frame must remain at the native 640 x 360 viewport")
    frames[0].save(NATIVE)
    frames[0].resize((1280, 720), Image.Resampling.NEAREST).save(PREVIEW)

    source = Image.open(SOURCE).convert("RGB").resize((640, 360), Image.Resampling.LANCZOS)
    canvas = Image.new("RGB", (1280, 398), "#071520")
    canvas.paste(source, (0, 38))
    canvas.paste(frames[0], (640, 38))
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype(r"C:\Windows\Fonts\arial.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    draw.text((18, 10), "ORIGINAL SCENE C / 1.46M TRIANGLES", font=font, fill="#b8cbca")
    draw.text((658, 10), "OPTIMIZED GODOT / 35K TRIANGLES / FULL-SEA TIDE", font=font, fill="#d4e4d8")
    canvas.save(COMPARISON)

    gif_frames = [
        image.quantize(colors=128, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        for image in frames
    ]
    gif_frames[0].save(
        GIF,
        save_all=True,
        append_images=gif_frames[1:],
        duration=83,
        loop=0,
        optimize=False,
        disposal=2,
    )
    print(f"UNDERSEA_TEMPLE_PACKAGE_OK frames={len(frames)} gif={GIF.stat().st_size} bytes")


if __name__ == "__main__":
    main()
