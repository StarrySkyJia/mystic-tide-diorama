"""Build the exterior tide's tileable random wave map.

Three independent, seeded Gaussian random fields live in R/G/B.  Colour is
band-limited directly in the Fourier domain, so the image tiles across the
endless ocean without seams and every sample is genuinely random, not a
table of hand-picked sine waves.  The shader scrolls the channels at different
speeds: R shapes broad basins, G rolling swells, B fine ripples and foam.

Run with the workspace Python (needs numpy + Pillow):
    python tools/generate_exterior_tide_noise.py
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image


DEFAULT_OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "church_exterior" / "tide_noise_map.png"
DEFAULT_SEED = 0x5EA51DE


def periodic_random_field(rng: np.random.Generator, size: int, sigma_x: float, sigma_y: float) -> np.ndarray:
    """A zero-mean, unit-variance random field that wraps at the image edge."""
    white = rng.standard_normal((size, size))
    spectrum = np.fft.fft2(white)
    frequency_y = np.fft.fftfreq(size)[:, None] * size
    frequency_x = np.fft.fftfreq(size)[None, :] * size
    # Soft spectral windows set the feature size without introducing rings.
    window = np.exp(-0.5 * ((frequency_x / sigma_x) ** 2 + (frequency_y / sigma_y) ** 2))
    field = np.fft.ifft2(spectrum * window).real
    field -= field.mean()
    return field / field.std()


def build_noise_map(size: int, seed: int) -> Image.Image:
    if size < 32 or size & (size - 1):
        raise ValueError("size must be a power of two and at least 32")
    rng = np.random.default_rng(seed)
    # R: wide, soft pools; G: broader swells drawn out along X; B: fine chop.
    layers = (
        periodic_random_field(rng, size, 2.8, 2.8),
        periodic_random_field(rng, size, 4.2, 7.0),
        periodic_random_field(rng, size, 10.0, 13.0),
    )
    # Store deviations around 0.5 with ~0.155 standard deviation.  The small
    # guard band keeps even rare extrema away from 0 and 1 before quantising.
    values = np.stack([np.clip(0.5 + layer * 0.155, 0.012, 0.988) for layer in layers], axis=-1)
    rgb = np.rint(values * 255.0).astype(np.uint8)
    return Image.fromarray(rgb, mode="RGB")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--size", type=int, default=128)
    parser.add_argument("--seed", type=lambda text: int(text, 0), default=DEFAULT_SEED)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    image = build_noise_map(args.size, args.seed)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    image.save(args.output, optimize=True)
    pixels = np.asarray(image, dtype=np.float32) / 255.0
    print(f"Wrote {args.output} ({args.size}x{args.size}), seed={args.seed}")
    for name, channel in zip("RGB", pixels.transpose(2, 0, 1)):
        # Compare opposite edges: the wrap discontinuity should look like any
        # other neighbouring pair of texels.
        seam = float(np.abs(channel[0, :] - channel[-1, :]).mean())
        inner = float(np.abs(channel[1:, :] - channel[:-1, :]).mean())
        print(f"  {name}: mean={channel.mean():.3f} std={channel.std():.3f} seam={seam:.4f} inner={inner:.4f}")


if __name__ == "__main__":
    main()
