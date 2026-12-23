# -*- coding: utf-8 -*-
"""Generate palette-limited pixel-art textures for the mimic workshop demo.

Outputs 64x64 PNGs into ../assets/textures/. All textures are drawn in a
limited warm palette so the posterize+dither post pass has an easy job.
"""
import os
import random
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "textures")
os.makedirs(OUT, exist_ok=True)
random.seed(7)


def clamp(v):
    return max(0, min(255, int(v)))


def jitty(base, amt=3):
    r, g, b = base
    d = random.randint(-amt, amt)
    return (clamp(r + d), clamp(g + d), clamp(b + d))


# ---------------------------------------------------------------- bricks ----
def make_bricks():
    W = H = 64
    BW, BH = 16, 8          # brick cell 16x8 px -> 4x8 bricks
    mortar = (32, 18, 14)
    img = Image.new("RGB", (W, H), mortar)
    px = img.load()
    bricks = [(122, 58, 32), (146, 74, 40), (104, 48, 28), (160, 88, 48)]
    for row in range(H // BH):
        off = (row % 2) * (BW // 2)
        for col in range(-1, W // BW + 1):
            c = random.choice(bricks)
            x0 = col * BW + off
            y0 = row * BH
            for x in range(x0, x0 + BW):
                for y in range(y0, y0 + BH):
                    if x < 0 or x >= W or y >= H:
                        continue
                    # 1px mortar gap, shading rows
                    if x == x0 + BW - 1 or y == y0 + BH - 1:
                        px[x, y] = jitty((72, 36, 24), 6)
                    else:
                        px[x, y] = jitty(c, 3)
    # a few darker soot patches near bottom
    for _ in range(12):
        x = random.randint(0, W - 3)
        y = random.randint(H - 24, H - 1)
        for dx in range(random.randint(1, 3)):
            for dy in range(random.randint(1, 3)):
                if x + dx < W and y + dy < H:
                    px[x + dx, y + dy] = (62, 34, 24)
    img.save(os.path.join(OUT, "brick.png"))


# ----------------------------------------------------------------- floor ----
def make_floor():
    W = H = 64
    T = 32                   # 32px slabs -> 2x2
    img = Image.new("RGB", (W, H), (66, 70, 86))
    px = img.load()
    slabs = [(78, 82, 100), (70, 74, 92), (86, 90, 110)]
    for row in range(H // T):
        for col in range(W // T):
            base = random.choice(slabs)
            for x in range(col * T, (col + 1) * T):
                for y in range(row * T, (row + 1) * T):
                    px[x, y] = jitty(base, 2)
            # slab border (darker seam)
            for x in range(col * T, (col + 1) * T):
                px[x, row * T] = (24, 26, 34)
                px[x, min(row * T + 1, H - 1)] = (30, 32, 40)
            for y in range(row * T, (row + 1) * T):
                px[col * T, y] = (24, 26, 34)
                px[min(col * T + 1, W - 1), y] = (30, 32, 40)
    # A few intentional pixels, not a layer of random static.
    for _ in range(28):
        x, y = random.randint(0, W - 1), random.randint(0, H - 1)
        px[x, y] = random.choice([(58, 61, 76), (82, 86, 102), (48, 51, 64)])
    for _ in range(6):
        x, y = random.randint(4, W - 8), random.randint(4, H - 8)
        for i in range(random.randint(4, 9)):
            px[x, y] = (20, 22, 30)
            x = min(W - 1, x + random.choice((0, 1)))
            y = min(H - 1, y + random.choice((1, 0)))
    img.save(os.path.join(OUT, "floor.png"))


# ------------------------------------------------------------------ fire ----
def make_fire():
    W = H = 64
    img = Image.new("RGB", (W, H), (0, 0, 0))
    px = img.load()
    ramp = [
        (18, 6, 2), (60, 16, 4), (120, 34, 6), (196, 74, 10),
        (240, 128, 20), (255, 196, 60), (255, 240, 150),
    ]
    cx, cy = W // 2, H // 2
    maxr = 30.0
    for x in range(W):
        for y in range(H):
            # wobbling radial gradient
            ang = (x - cx) / maxr * 2.2
            wob = 2.0 * ((x * 7 + y * 3) % 5) / 5.0
            r = ((x - cx) ** 2 + ((y - cy) * 1.35) ** 2) ** 0.5 + wob + (ang % 1.0)
            t = min(1.0, r / maxr)
            idx = max(0, len(ramp) - 1 - int(t * len(ramp)))
            px[x, y] = ramp[idx]
    img.save(os.path.join(OUT, "fire.png"))


# ------------------------------------------------------------------ wood ----
def make_wood():
    W = H = 64
    img = Image.new("RGB", (W, H), (92, 58, 34))
    px = img.load()
    for x in range(W):
        shade = random.choice([(92, 58, 34), (104, 66, 40), (80, 50, 30)])
        for y in range(H):
            n = (x * 13 + y * 5) % 17
            c = shade if n != 0 else (70, 44, 26)
            px[x, y] = jitty(c, 2)
    for i, yy in enumerate(range(0, H, 16)):
        for x in range(W):
            px[x, yy] = (56, 34, 22)
    img.save(os.path.join(OUT, "wood.png"))


make_bricks()
make_floor()
make_fire()
make_wood()
print("textures written to", os.path.abspath(OUT))
