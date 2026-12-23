# -*- coding: utf-8 -*-
"""Assemble the 72 lossless Godot frames into the Sunlit Atoll deliverables.

Run after scenes/atoll_preview.tscn has captured render/atoll_frames:
    python tools/export_atoll_preview.py
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
FRAME_DIR = ROOT / "render" / "atoll_frames"
OUT = ROOT / "render"
EXPECTED_FRAMES = 72
NATIVE = (640, 360)


def main() -> None:
    paths = sorted(FRAME_DIR.glob("frame_*.png"))
    if len(paths) != EXPECTED_FRAMES:
        raise SystemExit(f"Expected {EXPECTED_FRAMES} Sunlit Atoll frames, found {len(paths)}. Run scenes/atoll_preview.tscn first.")

    frames = [Image.open(path).convert("RGB") for path in paths]
    sizes = {frame.size for frame in frames}
    if sizes != {NATIVE}:
        raise SystemExit(f"Unexpected Sunlit Atoll frame sizes: {sorted(sizes)}")

    # One shared 160-colour palette for all frames, no dithering: the six
    # authored pixel textures and quantised lagoon bands stay crisp and do not
    # flicker between frames. The water animation comes from the shader.
    palette_source = frames[len(frames) // 2].quantize(
        colors=160,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.NONE,
    )
    indexed = [frame.quantize(palette=palette_source, dither=Image.Dither.NONE) for frame in frames]

    gif_path = OUT / "atoll_preview.gif"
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
    poster.save(OUT / "atoll_native.png")
    poster.resize((1280, 720), Image.Resampling.NEAREST).save(OUT / "atoll_preview.png")

    with Image.open(gif_path) as check:
        gif_frames = getattr(check, "n_frames", 1)
        gif_size = check.size
        gif_duration = check.info.get("duration", 0)
        gif_palette = len(check.getpalette() or []) // 3
    assert gif_frames == EXPECTED_FRAMES and gif_size == NATIVE
    assert (OUT / "atoll_native.png").exists() and (OUT / "atoll_preview.png").exists()
    print(
        f"ATOLL_PREVIEW_OK frames={len(frames)} gif_frames={gif_frames} "
        f"size={gif_size[0]}x{gif_size[1]} duration_ms={gif_duration} "
        f"palette_colours={gif_palette} gif_bytes={gif_path.stat().st_size}"
    )


if __name__ == "__main__":
    main()
