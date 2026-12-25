#!/usr/bin/env python3
"""Palette-optimise the supplied Yule Village atlas and derive lit windows.

Run with the bundled Python (Pillow + NumPy):

    python tools/build_yule_textures.py
    python tools/build_yule_textures.py --size 128 --suffix _128 --out tools_out/yule_textures

The raw 4096x4096 atlas is never edited.  The output is a small, shared
albedo atlas and a matching emissive mask.  The atlas is deliberately kept at
256 for this village because one UV sheet covers four buildings, hundreds of
ornaments and the lamp glass; the guide's 128 example is for a single prop.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "source" / "yule_hearth_src" / "raw"
ASSETS = ROOT / "assets" / "yule_hearth" / "tex"
PALETTE_SIZE = 56
# Weighted RGB distance: green matters most, then red, blue least (guide).
WEIGHTS = np.array([3.0, 4.0, 2.0], dtype=np.float32)
SQRT_W = np.sqrt(WEIGHTS)


def srgb_to_linear(x: np.ndarray) -> np.ndarray:
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def smoothstep(lo: float, hi: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def raw_atlas_path() -> Path:
    candidates = list(RAW_DIR.rglob("*basecolor*.jpg")) + list(RAW_DIR.rglob("*basecolor*.png"))
    if not candidates:
        candidates = list((ROOT / "source").rglob("*basecolor*.jpg"))
    if not candidates:
        raise FileNotFoundError("raw basecolor atlas not found")
    return candidates[0]


def kmeans_palette(samples: np.ndarray, k: int, seed: int = 23, iters: int = 36) -> np.ndarray:
    """Weighted-RGB k-means++ with deterministic restarts. samples are sRGB 0..1."""
    rng = np.random.default_rng(seed)
    x = samples.astype(np.float32) * SQRT_W
    best_centers, best_inertia = None, np.inf
    for _ in range(3):
        # k-means++ init
        centers = [x[rng.integers(len(x))]]
        d2 = np.full(len(x), np.inf, dtype=np.float32)
        for _j in range(1, k):
            c = centers[-1]
            d2 = np.minimum(d2, ((x - c) ** 2).sum(axis=1))
            probs = d2 / max(float(d2.sum()), 1e-9)
            centers.append(x[rng.choice(len(x), p=probs)])
        c = np.stack(centers)
        for _it in range(iters):
            # assign in chunks to keep memory small
            labels = np.empty(len(x), dtype=np.int32)
            for start in range(0, len(x), 8192):
                chunk = x[start:start + 8192]
                dist = ((chunk[:, None, :] - c[None, :, :]) ** 2).sum(axis=2)
                labels[start:start + 8192] = np.argmin(dist, axis=1)
            new = c.copy()
            for j in range(k):
                mask = labels == j
                if mask.any():
                    new[j] = x[mask].mean(axis=0)
            if np.abs(new - c).max() < 0.00015:
                c = new
                break
            c = new
        inertia = float(((x - c[labels]) ** 2).sum())
        if inertia < best_inertia:
            best_centers, best_inertia = c.copy(), inertia
    return np.clip(best_centers / SQRT_W, 0.0, 1.0)


def nearest_palette(rgb: np.ndarray, palette: np.ndarray) -> np.ndarray:
    """rgb HxWx3 sRGB 0..1, palette Kx3. Returns palette indices."""
    flat = rgb.reshape(-1, 3).astype(np.float32)
    p = palette.astype(np.float32)
    out = np.empty(len(flat), dtype=np.int32)
    pnorm = (p * p * WEIGHTS).sum(axis=1)
    for start in range(0, len(flat), 2048):
        chunk = flat[start:start + 2048]
        # |x-p|^2 weighted = sum(w x^2) - 2 sum(w x p) + sum(w p^2)
        d = (chunk * chunk * WEIGHTS).sum(axis=1)[:, None] - 2.0 * (chunk * WEIGHTS) @ p.T + pnorm[None, :]
        out[start:start + 2048] = np.argmin(d, axis=1)
    return out.reshape(rgb.shape[:2])


def mode_filter(indices: np.ndarray, palette_size: int, min_support: int = 5) -> tuple[np.ndarray, int]:
    """Replace centre only when a colour covers >= min_support cells of its 3x3
    neighbourhood.  Isolated pixels are absorbed; clusters survive."""
    h, w = indices.shape
    pad = np.pad(indices, 1, mode="edge")
    counts = np.zeros((palette_size, h, w), dtype=np.uint8)
    for dy in range(3):
        for dx in range(3):
            layer = pad[dy:dy + h, dx:dx + w]
            for k in range(palette_size):
                counts[k] += (layer == k)
    dominant = np.argmax(counts, axis=0)
    support = np.take_along_axis(counts, dominant[None, :, :], axis=0)[0]
    cleaned = indices.copy()
    replace = (dominant != indices) & (support >= min_support)
    cleaned[replace] = dominant[replace]
    return cleaned, int(replace.sum())


def emissive_mask(rgb: np.ndarray) -> np.ndarray:
    """Warm painted window glass -> intensity 0..1.  Mirrors the project's
    selective lit-window derivation but works directly from RGB, not linear
    pre-multiplied colour."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    red_lit = smoothstep(0.72, 0.93, r)
    green_lit = smoothstep(0.52, 0.82, g)
    yellow_hue = 1.0 - smoothstep(0.07, 0.24, r - g)       # excludes orange/red
    low_blue_ratio = 1.0 - smoothstep(0.56, 0.80, b / (r + 1e-5))
    warm_ratio = smoothstep(0.42, 0.70, g / (r + 1e-5))
    return np.clip(red_lit * green_lit * yellow_hue * low_blue_ratio * warm_ratio, 0.0, 1.0)


def build_palette(size: int = 384) -> tuple[np.ndarray, np.ndarray]:
    raw = Image.open(raw_atlas_path()).convert("RGB")
    preview = np.asarray(raw.resize((size, size), Image.Resampling.BOX), dtype=np.float32) / 255.0
    # Weight saturated chroma a little higher so red ribbons/green foliage survive k-means.
    chroma = preview.max(axis=2) - preview.min(axis=2)
    sample_rgb = preview.reshape(-1, 3)
    sample_chroma = chroma.reshape(-1)
    rng = np.random.default_rng(11)
    idx = np.arange(len(sample_rgb))
    # all pixels once + an equal-sized chroma-weighted draw
    extra = rng.choice(len(idx), size=len(idx) // 2, p=(sample_chroma + 0.015) / (sample_chroma + 0.015).sum())
    samples = np.concatenate([sample_rgb, sample_rgb[extra]], axis=0)
    pal = kmeans_palette(samples, PALETTE_SIZE)
    # Round to 8 bit, drop accidental duplicates.
    pal8 = np.unique((pal * 255.0 + 0.5).astype(np.uint8), axis=0)
    # Sort for a stable semantic reading: dark -> light, then hue.
    luma = (pal8.astype(np.float32) * np.array([0.3, 0.5, 0.2])).sum(axis=1)
    order = np.argsort(luma, kind="stable")
    return raw, pal8[order]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=256)
    ap.add_argument("--out", type=Path, default=None)
    ap.add_argument("--suffix", default="")
    ap.add_argument("--no-emissive", action="store_true")
    args = ap.parse_args()
    out_dir = args.out or ASSETS
    out_dir.mkdir(parents=True, exist_ok=True)
    size = args.size
    raw, pal8 = build_palette()
    pal = pal8.astype(np.float32) / 255.0
    small = raw.resize((size, size), Image.Resampling.BOX)
    rgb = np.asarray(small, dtype=np.float32) / 255.0
    idx = nearest_palette(rgb, pal)
    cleaned, replaced = mode_filter(idx, len(pal))
    albedo = (pal[cleaned] * 255.0 + 0.5).astype(np.uint8)
    albedo_path = out_dir / f"yule_atlas_{size}{args.suffix}.png"
    Image.fromarray(albedo, "RGB").save(albedo_path, optimize=True)
    # Emissive mask computed from the raw high-res atlas so fine window panes survive,
    # then area-averaged onto the same low-res texel grid.
    orig = np.asarray(raw, dtype=np.float32) / 255.0
    full_mask = emissive_mask(orig)
    mask_small = Image.fromarray((full_mask * 255.0 + 0.5).astype(np.uint8), "L").resize((size, size), Image.Resampling.BOX)
    mask = np.asarray(mask_small, dtype=np.float32) / 255.0
    # Only warm texels are allowed to glow: keeps mask aligned with the palette atlas.
    warm = pal[cleaned].copy()
    is_warm = (warm[..., 0] > 0.58) & (warm[..., 1] > 0.42) & ((warm[..., 0] - warm[..., 2]) > 0.12)
    mask = np.where(is_warm, mask, 0.0)
    # Zero out negligible averaging spill, keep antialiased fringe intentionally.
    mask = np.where(mask < 0.07, 0.0, mask)
    emissive = np.zeros_like(warm)
    emissive[..., 0] = np.clip(mask * (0.98 + 0.14 * warm[..., 0]), 0.0, 1.0)
    emissive[..., 1] = np.clip(mask * (0.80 + 0.12 * warm[..., 1]), 0.0, 1.0)
    emissive[..., 2] = np.clip(mask * (0.43 + 0.15 * warm[..., 2]), 0.0, 1.0)
    emissive_path = out_dir / f"yule_atlas_{size}{args.suffix}_emissive.png"
    Image.fromarray((emissive * 255.0 + 0.5).astype(np.uint8), "RGB").save(emissive_path, optimize=True)
    # Swatch for the docs.
    sw = Image.new("RGB", (len(pal8) * 16, 24), (15, 18, 30))
    for i, c in enumerate(pal8):
        px = Image.new("RGB", (16, 24), tuple(int(v) for v in c))
        sw.paste(px, (i * 16, 0))
    sw.save(out_dir / f"yule_palette_{args.suffix.strip('_') or 'swatch'}.png")
    stats = {
        "source_atlas": str(raw_atlas_path()),
        "source_size": list(raw.size),
        "output_size": [size, size],
        "palette_size": int(len(pal8)),
        "palette_hex": ["#" + "".join(f"{int(v):02x}" for v in c) for c in pal8],
        "weights_rgb": WEIGHTS.tolist(),
        "mode_filter_min_support": 5,
        "mode_filter_replaced_texels": replaced,
        "emissive_texels": int((mask > 0.0).sum()),
        "emissive_max": float(emissive.max()),
        "albedo_png_bytes": albedo_path.stat().st_size,
        "emissive_png_bytes": emissive_path.stat().st_size,
        "albedo": str(albedo_path),
        "emissive": str(emissive_path),
    }
    (out_dir / f"yule_texture_stats_{size}{args.suffix}.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print("YULE_TEXTURES_OK", json.dumps({k: stats[k] for k in ("output_size", "palette_size", "mode_filter_replaced_texels", "emissive_texels", "albedo_png_bytes", "emissive_png_bytes")}))


if __name__ == "__main__":
    main()
