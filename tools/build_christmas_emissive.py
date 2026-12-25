"""Derive a selective lit-window atlas for the Christmas village.

The supplied base-colour atlas already paints warm, sunlit glazing. At blue
hour we reuse only those luminous, pale-gold texels as an emission mask so
the windows and lantern glass keep glowing while snow and walls stay dark.
The source OBJ/MTL/JPG are never modified.

Run with the bundled Python (NumPy + Pillow):
    python tools/build_christmas_emissive.py
"""

from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets/christmas_village"
SOURCE = ASSETS / "圣诞村落3d模型_basecolor.jpg"
OUTPUT = ASSETS / "christmas_village_lit.png"
WORK_SIZE = 1024


def smoothstep(low: float, high: float, values: np.ndarray) -> np.ndarray:
    t = np.clip((values - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def main() -> None:
    with Image.open(SOURCE) as image:
        atlas = np.asarray(image.convert("RGB"), dtype=np.float32) / 255.0
    r, g, b = atlas[..., 0], atlas[..., 1], atlas[..., 2]
    # Pale, luminous amber/lemon glass: green channel is high, red and green
    # are close, and blue is decidedly weaker. Orange masonry loses most of
    # its weight through the R-G term; white snow fails the blue-ratio test.
    red_lit = smoothstep(0.78, 0.96, r)
    green_lit = smoothstep(0.54, 0.84, g)
    yellow_hue = 1.0 - smoothstep(0.045, 0.21, r - g)
    blue_ratio = b / np.maximum(g, 1.0 / 255.0)
    low_blue = 1.0 - smoothstep(0.58, 0.82, blue_ratio)
    mask = red_lit * green_lit * yellow_hue * low_blue
    # Keep small warm ornaments and the star out: they are modelled colour,
    # not light sources. The lantern glass is handled by real light emitters.
    lit = np.clip(atlas * mask[..., None], 0.0, 1.0)
    out = Image.fromarray((lit * 255.0 + 0.5).astype(np.uint8), "RGB")
    out = out.resize((WORK_SIZE, WORK_SIZE), Image.Resampling.LANCZOS)
    out.save(OUTPUT, optimize=True)
    active = float((mask > 0.09).mean()) * 100.0
    print(f"CHRISTMAS_EMISSIVE_OK source={atlas.shape[1]}x{atlas.shape[0]} output={WORK_SIZE}x{WORK_SIZE} active={active:.2f}% bytes={OUTPUT.stat().st_size}")


if __name__ == "__main__":
    main()
