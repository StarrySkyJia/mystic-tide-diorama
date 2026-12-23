# -*- coding: utf-8 -*-
"""Generate the complete pixel-texture set for 晴汐礁湾 / SUNLIT ATOLL.

Every written texture is RGB and every texel is one of the 64 colours in
TROPICAL_PALETTE.  There is no dithering, no antialiasing and no runtime
image synthesis: the PNGs can be inspected, edited and re-packed at will.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "sunlit_atoll"
DIAG = ROOT / "tools_out"
OUT.mkdir(parents=True, exist_ok=True)
DIAG.mkdir(parents=True, exist_ok=True)

# 48 palette colours (shared by all scene textures) + 16 canonical accent
# colours used by the UI, flowers and water shader.  Kept deliberately tight.
TROPICAL_PALETTE = [
    # limestone / chalk (12)
    "#fff9ea", "#fff4d9", "#f8e9c7", "#f1ddb8", "#e8d1a8", "#dcc49e",
    "#d2b892", "#c6ad8f", "#bba592", "#d8e0dc", "#c4d4d4", "#b1c8cc",
    # sand and basin strata (6)
    "#f4e4b8", "#ead39c", "#dcc087", "#cfb27b", "#c1a16b", "#b39463",
    # moss, grass, lime leaves (12)
    "#f0f58a", "#dcf078", "#c2e763", "#a9da55", "#90ce4a", "#77be42",
    "#60aa3d", "#4e963b", "#3e8240", "#326f48", "#275d49", "#1f4e49",
    # sunlit palm fronds (8)
    "#e9ee78", "#d4e460", "#b7d54c", "#98c33f", "#7cac35", "#658f2f",
    "#507b33", "#3e6638",
    # cool understorey blades (4)
    "#7ed7b2", "#4cb3a1", "#2d8e93", "#206b7e",
    # palm trunk, coconuts (6)
    "#f1d28a", "#e3bb6b", "#d19f51", "#b98345", "#99683d", "#7a5137",
    # lagoon palette (8)
    "#c9fbf3", "#9ceff0", "#72e1e8", "#50d0df", "#2bb8d4", "#1c9dc2",
    "#1686ae", "#156e92",
    # blossoms (8)
    "#fffdf0", "#fff6cf", "#ffd95a", "#ffc13f", "#ffab45", "#ff9180",
    "#ff7380", "#f25d78",
]
assert len(TROPICAL_PALETTE) == 64 and len(set(TROPICAL_PALETTE)) == 64
HEX_TO_RGB = {h: np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], dtype=np.uint8) for h in TROPICAL_PALETTE}


def rgb(hex_colour: str) -> np.ndarray:
    return HEX_TO_RGB[hex_colour]


def arr(base: str, w: int, h: int) -> np.ndarray:
    out = np.empty((h, w, 3), dtype=np.uint8)
    out[:] = rgb(base)
    return out


def tile_noise(size: tuple[int, int], cells_x: int, cells_y: int, seed: int) -> np.ndarray:
    """Periodic value noise: edges tile seamlessly in both directions."""
    w, h = size
    rng = np.random.default_rng(seed)
    grid = rng.random((cells_y, cells_x))
    xs = np.arange(w) * (cells_x / w)
    ys = np.arange(h) * (cells_y / h)
    x0 = np.floor(xs).astype(int) % cells_x
    y0 = np.floor(ys).astype(int) % cells_y
    x1 = (x0 + 1) % cells_x
    y1 = (y0 + 1) % cells_y
    fx = xs - np.floor(xs)
    fy = ys - np.floor(ys)
    fx = fx * fx * (3.0 - 2.0 * fx)
    fy = fy * fy * (3.0 - 2.0 * fy)
    a = grid[y0[:, None], x0[None, :]]
    b = grid[y0[:, None], x1[None, :]]
    c = grid[y1[:, None], x0[None, :]]
    d = grid[y1[:, None], x1[None, :]]
    return (a * (1 - fx)[None, :] + b * fx[None, :]) * (1 - fy)[:, None] + (c * (1 - fx)[None, :] + d * fx[None, :]) * fy[:, None]


def save(name: str, image: np.ndarray, report: dict) -> Image.Image:
    img = Image.fromarray(np.clip(image, 0, 255).astype(np.uint8), "RGB")
    path = OUT / name
    img.save(path, format="PNG")
    pixels = np.asarray(img).reshape(-1, 3)
    uniq = set(tuple(int(v) for v in p) for p in np.unique(pixels, axis=0))
    allowed = set(tuple(int(v) for v in c) for c in HEX_TO_RGB.values())
    assert uniq <= allowed, f"{name}: unauthorized colour generated"
    report[name] = {
        "size": list(img.size),
        "bytes": path.stat().st_size,
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "unique_colours": len(uniq),
        "all_palette": True,
    }
    return img


def make_limestone(report: dict) -> Image.Image:
    w = h = 128
    yy, xx = np.mgrid[0:h, 0:w]
    # Tileable, gently buckled chalk strata.
    buckle = (
        np.sin(xx / w * 2 * np.pi * 1.0 + 0.4) * 5.0
        + np.sin(xx / w * 2 * np.pi * 3.0 + yy * 0.05) * 2.0
        + np.sin(yy / h * 2 * np.pi * 2.0 + xx * 0.04) * 2.0
    )
    band = (yy + buckle) % h
    strata = [
        (0, "#fff9ea"), (20, "#fff4d9"), (38, "#f8e9c7"), (54, "#fff4d9"),
        (66, "#f1ddb8"), (82, "#f8e9c7"), (98, "#fff9ea"), (110, "#f1ddb8"),
        (122, "#fff4d9"),
    ]
    image = arr("#fff4d9", w, h)
    for y in range(h):
        colour = "#fff4d9"
        for threshold, value in strata:
            if band[y].max() >= 0 and True:
                pass
        row_band = band[y]
        for idx, (threshold, value) in enumerate(strata):
            nxt = strata[(idx + 1) % len(strata)][0]
            if nxt > threshold:
                mask = (row_band >= threshold) & (row_band < nxt)
            else:
                mask = (row_band >= threshold) | (row_band < nxt)
            image[y, mask] = rgb(value)
    # Soft cool/dirty band clusters give the chalk some carved volume.
    noise_a = tile_noise((w, h), 8, 8, 11)
    noise_b = tile_noise((w, h), 16, 16, 13)
    shade = noise_a * 0.65 + noise_b * 0.35
    image[(shade < 0.30) & (image[:, :, 0] == 248)] = rgb("#f1ddb8")
    image[(shade < 0.235)] = rgb("#ead4ad") if False else image[(shade < 0.235)]
    image[(shade < 0.195)] = rgb("#e8d1a8")
    image[(shade > 0.775)] = rgb("#fff9ea")

    pil = Image.fromarray(image, "RGB")
    draw = ImageDraw.Draw(pil)
    # Deliberate stepping cracks, drawn wrapped so the tile stays seamless.
    rng = np.random.default_rng(573)
    cracks = [
        (-8, 14, 1, -1, 34), (32, 46, 1, 1, 28), (72, 8, 1, 1, 40),
        (104, 46, -1, 1, 32), (14, 84, 1, 1, 26), (56, 102, 1, -1, 30),
        (86, 70, 1, 1, 22), (120, 104, -1, -1, 26),
    ]
    for cx, cy, dx, dy, length in cracks:
        x, y = cx, cy
        for i in range(length):
            def put(px: int, py: int, col: str) -> None:
                draw.point((px % w, py % h), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
            tone = "#dcc49e" if i % 5 else "#d2b892"
            put(x, y, tone)
            if i % 3 == 1 and i + 1 < length:
                put(x + (1 if dx > 0 else -1), y, "#e8d1a8")
            x += dx
            y += dy
            if rng.random() < 0.23:
                x += 1 if rng.random() < 0.5 else -1
    # Small chiselled chips: two-pixel warm flecks and cool shadow nicks.
    for _ in range(42):
        x, y = int(rng.integers(0, w)), int(rng.integers(0, h))
        tone = ["#e8d1a8", "#f1ddb8", "#d8e0dc", "#dcc49e", "#fff9ea"][int(rng.integers(0, 5))]
        draw.point((x, y), fill=tuple(int(v) for v in HEX_TO_RGB[tone]))
        if rng.random() < 0.4:
            draw.point(((x + 1) % w, y), fill=tuple(int(v) for v in HEX_TO_RGB[tone]))
    # A handful of pale chamfer highlights near the top band.
    for _ in range(14):
        x, y = int(rng.integers(0, w)), int(rng.integers(0, 22))
        draw.line((x, y, (x + int(rng.integers(2, 8))) % w, y), fill=tuple(int(v) for v in HEX_TO_RGB["#fff9ea"]))
    return save("atoll_limestone.png", np.array(pil), report)


def make_moss(report: dict) -> Image.Image:
    w = h = 128
    n1 = tile_noise((w, h), 6, 6, 41)
    n2 = tile_noise((w, h), 12, 12, 43)
    n3 = tile_noise((w, h), 24, 24, 47)
    val = n1 * 0.50 + n2 * 0.32 + n3 * 0.18
    # Mid-bright lime field with larger sunlit clumps.
    ramp = ["#4e963b", "#60aa3d", "#77be42", "#90ce4a", "#a9da55", "#b7d54c", "#c2e763", "#dcf078"]
    thresholds = [0.37, 0.43, 0.49, 0.55, 0.61, 0.68, 0.75]
    image = arr(ramp[0], w, h)
    for lo, col in zip(thresholds, ramp[1:]):
        image[val >= lo] = rgb(col)
    # Tileable rounded clover blotches: little clusters of 3 lobes.
    pil = Image.fromarray(image, "RGB")
    draw = ImageDraw.Draw(pil)
    rng = np.random.default_rng(83)
    for _ in range(44):
        cx = int(rng.integers(0, w))
        cy = int(rng.integers(0, h))
        kind = int(rng.integers(0, 3))
        if kind == 0:
            # bright little clover
            col = ["#dcf078", "#c2e763", "#d4e460"][int(rng.integers(0, 3))]
            for ox, oy in ((0, 0), (3, 0), (1, 2)):
                draw.rectangle(((cx + ox) % w, (cy + oy) % h, (cx + ox + 1) % w, (cy + oy + 1) % h), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
            draw.point(((cx + 2) % w, (cy + 3) % h), fill=tuple(int(v) for v in HEX_TO_RGB["#60aa3d"]))
        elif kind == 1:
            # deep leafy dent
            col = ["#3e8240", "#326f48", "#4e963b"][int(rng.integers(0, 3))]
            draw.ellipse(((cx - 3) % w if False else cx - 3, cy - 1, cx + 1, cy + 2), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
            draw.point(((cx + 1) % w, (cy - 2) % h), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
        else:
            # short bright sprout strokes
            col = ["#f0f58a", "#dcf078", "#a9da55"][int(rng.integers(0, 3))]
            for k in range(int(rng.integers(2, 5))):
                draw.point(((cx + k) % w, (cy + (k // 2)) % h), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
    # Very small pale dew pixels used sparingly.
    for _ in range(22):
        draw.point((int(rng.integers(0, w)), int(rng.integers(0, h))), fill=tuple(int(v) for v in HEX_TO_RGB["#fff6cf"]))
    return save("atoll_moss.png", np.array(pil), report)


def make_leaf(name: str, ramp: list[str], vein: str, rib: str, outline: str, seed: int, report: dict) -> Image.Image:
    w, h = 64, 128
    image = arr(ramp[0], w, h)
    rng = np.random.default_rng(seed)
    # v=0 is the petiole at the image bottom; v=1 is the pointed tip.
    for y in range(h):
        v = 1.0 - y / (h - 1)
        for x in range(w):
            u = (x - 31.5) / 31.5
            au = abs(u)
            base = v * 0.78 + (1.0 - au) * 0.22
            # Sun catches the lamina in broad stepped bands.
            if base < 0.23:
                col = ramp[0]
            elif base < 0.36:
                col = ramp[1]
            elif base < 0.50:
                col = ramp[2]
            elif base < 0.63:
                col = ramp[3]
            elif base < 0.76:
                col = ramp[4]
            elif base < 0.88:
                col = ramp[5]
            else:
                col = ramp[6] if len(ramp) > 6 else ramp[-1]
            # Folded sides: outer edges a little deeper than the lit centre.
            if au > 0.76:
                col = ramp[min(ramp.index(col), 2)]
            # Chevron veins run from the midrib toward the tip, like banana ribs.
            phase = (v * 8.2 - au * 3.4) % 1.0
            if au > 0.10 and phase < 0.135:
                col = vein if au < 0.86 else outline
            if au > 0.90:
                col = outline
            # Crinkled margin: occasional diagonal notches.
            if au > 0.84 and ((x * 13 + y * 7 + seed) % 19) < 4:
                col = outline
            image[y, x] = rgb(col)
    # Warm luminous rib with a dark-green flank.
    for y in range(h):
        v = 1.0 - y / (h - 1)
        rib_col = rib if v < 0.86 else vein
        half = 1 if v < 0.78 else 0
        for dx in range(-half, half + 1):
            image[y, 31 + dx] = rgb(rib_col)
        image[y, 30 - half] = rgb(outline)
        image[y, 32 + half] = rgb(outline)
    # Break the perfect symmetry with a few lighter / darker pixels.
    for _ in range(46):
        x, y = int(rng.integers(1, w - 1)), int(rng.integers(1, h - 1))
        if abs(x - 31) < 3:
            continue
        tone = ramp[4] if rng.random() < 0.5 else ramp[1]
        image[y, x] = rgb(tone)
    return save(name, image, report)


def make_trunk(report: dict) -> Image.Image:
    w, h = 64, 128
    image = arr("#b98345", w, h)
    rng = np.random.default_rng(509)
    ramp = ["#99683d", "#b98345", "#d19f51", "#e3bb6b", "#f1d28a"]
    # Horizontal growth rings: darkest grooves and lit ridges.
    ring_positions = [0, 10, 25, 37, 53, 68, 81, 96, 108, 121]
    for y in range(h):
        v = y / h
        wave = (np.sin(v * 2 * np.pi * 6.0) * 0.5 + 0.5)
        if y < 3 or y > h - 4:
            col = "#7a5137"
        elif any(abs(y - p) <= 1 for p in ring_positions):
            col = "#99683d"
        elif any(abs(y - p - 2) <= 0 for p in ring_positions):
            col = "#7a5137"
        elif wave > 0.78:
            col = "#e3bb6b"
        elif wave > 0.42:
            col = "#d19f51"
        elif wave > 0.18:
            col = "#b98345"
        else:
            col = "#99683d"
        image[y, :] = rgb(col)
    # Lit left side facing the sun, darker right flank, pleasing on a round trunk.
    for x in range(w):
        lit = np.exp(-((x - 19) / 14.0) ** 2)
        for y in range(h):
            if image[y, x].tolist() == rgb("#7a5137").tolist():
                continue
            if lit > 0.70 and rng.random() < 0.55:
                image[y, x] = rgb("#f1d28a")
            elif lit > 0.48 and rng.random() < 0.28:
                image[y, x] = rgb("#e3bb6b")
            elif lit < 0.12 and rng.random() < 0.38:
                image[y, x] = rgb("#99683d")
    pil = Image.fromarray(image, "RGB")
    draw = ImageDraw.Draw(pil)
    for _ in range(34):
        x, y = int(rng.integers(0, w)), int(rng.integers(0, h))
        draw.point((x, y), fill=tuple(int(v) for v in HEX_TO_RGB["#7a5137"]))
    return save("atoll_palm_trunk.png", np.array(pil), report)


def make_basin(report: dict) -> Image.Image:
    """Agate / sandstone cutaway strata. v=0 bottom, v=1 waterline."""
    w = h = 128
    image = arr("#c1a16b", w, h)
    xx, yy = np.meshgrid(np.arange(w), np.arange(h))
    # v at each pixel (image row 0 is top = waterline).
    v = 1.0 - yy / (h - 1)
    buckle = np.sin(xx / w * 2 * np.pi * 2.0) * 0.014 + np.sin(xx / w * 2 * np.pi * 5.0 + 1.2) * 0.007
    vv = v + buckle
    bands = [
        (0.00, "#99683d"), (0.035, "#b39463"), (0.10, "#c1a16b"), (0.19, "#cfb27b"),
        (0.28, "#b39463"), (0.325, "#dcc087"), (0.42, "#ead39c"), (0.50, "#f4e4b8"),
        (0.57, "#ead39c"), (0.605, "#c4d4d4"), (0.66, "#b1c8cc"), (0.73, "#72e1e8"),
        (0.80, "#9ceff0"), (0.865, "#c9fbf3"), (0.925, "#f4e4b8"), (0.965, "#fff4d9"),
    ]
    for i, (lo, col) in enumerate(bands):
        hi = bands[i + 1][0] if i + 1 < len(bands) else 2.0
        mask = (vv >= lo) & (vv < hi)
        image[mask] = rgb(col)
    pil = Image.fromarray(image, "RGB")
    draw = ImageDraw.Draw(pil)
    # Sandstone pebble loops in the warm bottom strata (hand-plotted pixels).
    def loop(cx: int, cy: int, r: int, colour: str, squash: float = 0.62) -> None:
        for a in range(0, 360, 8):
            px = int(round(cx + np.cos(np.radians(a)) * r))
            py = int(round(cy + np.sin(np.radians(a)) * r * squash))
            if 0 <= py < h:
                draw.point((px % w, py), fill=tuple(int(v) for v in HEX_TO_RGB[colour]))
    for cx, cy, r, sq, col in [
        (14, 116, 11, 0.62, "#dcc087"), (42, 106, 13, 0.70, "#ead39c"),
        (70, 113, 9, 0.60, "#dcc087"), (96, 108, 12, 0.66, "#ead39c"),
        (122, 117, 7, 0.66, "#cfb27b"), (28, 94, 7, 0.60, "#f4e4b8"),
        (82, 94, 8, 0.70, "#ead39c"), (110, 97, 6, 0.55, "#dcc087"),
        (55, 120, 5, 0.5, "#f4e4b8"), (4, 103, 5, 0.6, "#dcc087"),
    ]:
        loop(cx, cy, r, col, sq)
    # Rounded pebbles filled inside some loops.
    for cx, cy, r, sq, inner in [(42, 106, 9, 0.62, "#ead39c"), (96, 108, 8, 0.58, "#dcc087"), (28, 94, 5, 0.55, "#fff4d9")]:
        draw.ellipse((cx - r, int(cy - r * sq), cx + r, int(cy + r * sq)), fill=tuple(int(v) for v in HEX_TO_RGB[inner]))
    # Caustic ribbons in the pale aqua section: bright sinuous pixel strokes.
    rng = np.random.default_rng(704)
    for band_y, col, amp in [(39, "#c9fbf3", 2.4), (44, "#9ceff0", 1.7), (51, "#c9fbf3", 2.0), (56, "#c9fbf3", 1.4)]:
        for x in range(w):
            y = int(round(band_y + np.sin(x / w * 2 * np.pi * 2.0 + band_y) * amp + np.sin(x / w * 2 * np.pi * 5.0) * 0.6))
            if abs((x - int(rng.integers(0, 38))) % 41) > 6:
                draw.point((x, y % h), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
    # Cream / aqua rim droplets at waterline.
    for _ in range(26):
        x = int(rng.integers(0, w))
        y = int(rng.choice([9, 10, 11, 12, 13, 14, 16, 18]))
        draw.point((x % w, y), fill=tuple(int(v) for v in HEX_TO_RGB["#9ceff0" if y > 11 else "#fff4d9"]))
    # Fine grain flecks in sandstone.
    for _ in range(95):
        x = int(rng.integers(0, w))
        y = int(rng.integers(72, 126))
        current = pil.getpixel((x, y))
        col = "#dcc087" if y < 94 else "#cfb27b"
        draw.point((x, y), fill=tuple(int(v) for v in HEX_TO_RGB[col]))
    return save("atoll_basin.png", np.array(pil), report)


def main() -> None:
    report: dict = {}
    images = [
        make_limestone(report),
        make_moss(report),
        make_leaf("atoll_palm_leaf.png", ["#507b33", "#658f2f", "#7cac35", "#98c33f", "#b7d54c", "#d4e460", "#e9ee78"], "#e9ee78", "#f0f58a", "#326f48", 7, report),
        make_leaf("atoll_teal_blade.png", ["#206b7e", "#206b7e", "#2d8e93", "#2d8e93", "#4cb3a1", "#7ed7b2", "#7ed7b2"], "#c9fbf3", "#9ceff0", "#1f4e49", 19, report),
        make_trunk(report),
        make_basin(report),
    ]
    # Human-readable texture sheet at 3x nearest for review and docs.
    sheet = Image.new("RGB", (sum(im.width for im in images) * 3 + 20 * (len(images) + 1) + 160, 430), (13, 29, 42))
    x = 20
    draw = ImageDraw.Draw(sheet)
    for im in images:
        big = im.resize((im.width * 3, im.height * 3), Image.Resampling.NEAREST)
        sheet.paste(big, (x, 34))
        x += big.width + 20
    # 64-colour swatch strip.
    for i, hexc in enumerate(TROPICAL_PALETTE):
        sx = 20 + (i % 16) * 28
        sy = 34 + im.height * 3 + 18 + (i // 16) * 20
    sheet = sheet.crop((0, 0, x, 34 + 128 * 3 + 16))
    sheet.save(DIAG / "sunlit_atoll_texture_sheet.png")
    # Swatch card separately so the row of 64 stays crisp and labeled.
    sw = Image.new("RGB", (64 * 8, 22), (13, 29, 42))
    for i, hexc in enumerate(TROPICAL_PALETTE):
        sw.paste(tuple(tuple(int(v) for v in HEX_TO_RGB[hexc])), (i * 8, 0, i * 8 + 8, 22))
    sw.save(DIAG / "sunlit_atoll_palette.png")
    out = {"palette": TROPICAL_PALETTE, "textures": report, "used_colours": len({tuple(rgb(h).tolist()) for h in TROPICAL_PALETTE})}
    (DIAG / "sunlit_atoll_textures.json").write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
    print("ATOLL_TEXTURES_OK", len(report), "files; palette", len(TROPICAL_PALETTE))
    for name, info in report.items():
        print(" ", name, info["size"], info["unique_colours"], "colours", info["bytes"], "bytes")


if __name__ == "__main__":
    main()
