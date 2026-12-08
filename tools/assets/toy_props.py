"""Clean "toy" roadside props for the 7 painted worlds.

Chunky, rounded primitives with flat pastel materials (no mottling), meant to
be rendered with ``render3d.render(..., toy=True)``. Each builder returns a
Scene in world units with the ground at y = 0 under the origin.
"""

from __future__ import annotations

import math

import numpy as np

from render3d import Mat, Scene, mix, rgb


def _rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


def M(color: str, spec: float = 0.25, emissive: float = 0.0) -> Mat:
    return Mat(rgb(color), spec=spec, emissive=emissive)


def _shade(color: str, t: float) -> tuple:
    return mix(rgb(color), (0, 0, 0), t)


# ------------------------------------------------------------------ trees


def round_tree(seed: int, leaf: str, trunk: str = '#a0663f', height: float = 3.4, blobs: int = 3, fruit: str | None = None) -> Scene:
    """Lollipop tree: a straight trunk and 1-3 big smooth leaf balls."""
    rng = _rng(seed)
    s = Scene()
    h = height
    s.cylinder((0, 0, 0), h * 0.55, 0.2, 0.15, M(trunk, 0.1), segs=16)
    r = h * 0.30
    top = h * 0.62 + r * 0.6
    leaf_m = M(leaf, 0.3)
    core = s.sphere((0, top, 0), r, leaf_m)
    if blobs >= 2:
        s.sphere((-r * 0.75, top - r * 0.35, -0.1), r * 0.68, Mat(mix(rgb(leaf), (0, 0, 0), 0.06), spec=0.3), core)
    if blobs >= 3:
        s.sphere((r * 0.72, top - r * 0.25, 0.05), r * 0.62, Mat(mix(rgb(leaf), (1, 1, 1), 0.05), spec=0.3), core)
    if fruit:
        for _ in range(7):
            th = rng.uniform(-2.4, 0.6)
            ph = rng.uniform(0.4, 1.6)
            s.sphere((math.cos(th) * math.sin(ph) * r * 1.0, top + math.cos(ph) * r * 0.9, math.sin(th) * math.sin(ph) * r * 1.0), 0.13, M(fruit, 0.5))
    return s


def toy_pine(seed: int, color: str = '#2fae7a', height: float = 3.8, snow: bool = False, tiers: int = 3) -> Scene:
    s = Scene()
    h = height
    s.cylinder((0, 0, 0), h * 0.22, 0.17, 0.15, M('#8a5a3a', 0.1), segs=14)
    for k in range(tiers):
        base = h * (0.16 + 0.24 * k)
        r = h * (0.33 - 0.07 * k)
        th = h * 0.40
        col = mix(rgb(color), (1, 1, 1), 0.06 * k)
        p = s.cone((0, base, 0), th, r, Mat(col, spec=0.25), segs=24)
        s.cylinder((0, base - 0.06, 0), 0.12, r * 1.0, r * 0.98, Mat(mix(col, (0, 0, 0), 0.08), spec=0.2), segs=24, part=p)
        if snow:
            s.cone((0, base + th * 0.45, 0), th * 0.55, r * 0.56, M('#ffffff', 0.4), segs=24)
    return s


def toy_palm(seed: int, height: float = 4.2, lean: float = 0.6) -> Scene:
    rng = _rng(seed)
    s = Scene()
    segs = 6
    prev = (0.0, 0.0, 0.0)
    bark = (M('#c98f5a', 0.15), M('#b07a48', 0.15))
    p = None
    for k in range(1, segs + 1):
        t = k / segs
        cur = (lean * t * t, height * t, 0.0)
        p = s.capsule(prev, cur, 0.2 - 0.05 * t, bark[k % 2], p)
        prev = cur
    top = prev
    for k in range(9):
        a = 2 * math.pi * k / 9 + rng.uniform(-0.12, 0.12)
        col = Mat(mix(rgb('#3fc07a'), rgb('#2f9a6a'), (k % 3) / 3), spec=0.3)
        reach = rng.uniform(1.5, 1.9)
        prev_p = top
        for j, (t, rad) in enumerate(((0.35, 0.17), (0.7, 0.13), (1.0, 0.07))):
            droop = 0.45 * t * t + 0.1
            cur_p = (top[0] + math.cos(a) * reach * t, top[1] + 0.35 * math.sin(math.pi * t * 0.6) - droop * 1.1, top[2] + math.sin(a) * reach * t * 0.75)
            # Flattened leaf: two parallel capsules side by side.
            nx, nz = -math.sin(a) * rad * 0.6, math.cos(a) * rad * 0.6
            s.capsule((prev_p[0] + nx, prev_p[1], prev_p[2] + nz), (cur_p[0] + nx, cur_p[1], cur_p[2] + nz), rad, col)
            s.capsule((prev_p[0] - nx, prev_p[1], prev_p[2] - nz), (cur_p[0] - nx, cur_p[1], cur_p[2] - nz), rad, col)
            prev_p = cur_p
    for k in range(3):
        a = 2 * math.pi * k / 3 + 0.4
        s.sphere((top[0] + math.cos(a) * 0.22, top[1] - 0.22, top[2] + math.sin(a) * 0.22 - 0.1), 0.17, M('#8a5a2a', 0.3))
    return s


def lollipop_tree(seed: int, candy: str, swirl: str = '#ffffff', height: float = 3.6) -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), height * 0.62, 0.11, 0.11, M('#ffffff', 0.4), segs=14)
    c = (0, height * 0.62 + 0.9, 0)
    s.ellipsoid(c, (1.05, 1.05, 0.42), M(candy, 0.6))
    # Swirl: rings of small beads on the front face.
    for k in range(26):
        t = k / 26
        a = t * 4.2 * math.pi
        rr = 0.15 + 0.75 * t
        s.sphere((c[0] + math.cos(a) * rr, c[1] + math.sin(a) * rr, c[2] - 0.36 + 0.12 * t * t), 0.1, M(swirl, 0.5))
    return s


def candy_cane(seed: int, a: str = '#ff4f6a', b: str = '#ffffff', height: float = 2.8) -> Scene:
    s = Scene()
    pts = [(0.0, y, 0.0) for y in np.linspace(0, height, 9)]
    for k in range(1, 8):
        ang = math.pi * k / 7
        pts.append((0.45 - math.cos(ang) * 0.45, height + math.sin(ang) * 0.45, 0.0))
    p = None
    for k, (p0, p1) in enumerate(zip(pts, pts[1:])):
        p = s.capsule(p0, p1, 0.17, M(a if k % 2 else b, 0.6), p)
    return s


def gumdrop(seed: int, color: str) -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 0.5, 0.62, 0.5, M(color, 0.7), segs=24)
    s.ellipsoid((0, 0.5, 0), (0.5, 0.42, 0.5), M(color, 0.7))
    rng = _rng(seed)
    for _ in range(8):
        a = rng.uniform(0, 2 * math.pi)
        s.sphere((math.cos(a) * 0.42, rng.uniform(0.2, 0.75), math.sin(a) * 0.42 - 0.05), 0.05, M('#ffffff', 0.6))
    return s


def lavender_bush(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    base = s.ellipsoid((0, 0.35, 0), (0.85, 0.42, 0.7), M('#6cb86a', 0.2))
    for _ in range(16):
        x, z = rng.uniform(-0.7, 0.7), rng.uniform(-0.55, 0.4)
        h = rng.uniform(0.6, 1.0)
        s.capsule((x, 0.5, z), (x * 1.15, 0.5 + h, z), 0.1, Mat(mix(rgb('#a78bfa'), rgb('#7c5ce6'), rng.uniform(0, 1)), spec=0.3), base)
    return s


def bush(seed: int, color: str, flowers: str | None = None) -> Scene:
    rng = _rng(seed)
    s = Scene()
    core = s.sphere((0, 0.55, 0), 0.62, M(color, 0.25))
    s.sphere((-0.6, 0.42, 0.05), 0.46, Mat(mix(rgb(color), (0, 0, 0), 0.06), spec=0.25), core)
    s.sphere((0.6, 0.4, -0.05), 0.44, Mat(mix(rgb(color), (1, 1, 1), 0.05), spec=0.25), core)
    if flowers:
        for _ in range(8):
            a = rng.uniform(-2.6, 0.5)
            s.sphere((math.cos(a) * 0.6, 0.45 + rng.uniform(0, 0.55), math.sin(a) * 0.45 - 0.2), 0.09, M(flowers, 0.4))
    return s


def toy_rock(seed: int, color: str = '#a9a3c9') -> Scene:
    s = Scene()
    core = s.ellipsoid((0, 0.35, 0), (0.75, 0.42, 0.6), M(color, 0.15))
    s.ellipsoid((0.55, 0.22, 0.1), (0.42, 0.26, 0.38), Mat(mix(rgb(color), (0, 0, 0), 0.08), spec=0.15), core)
    return s


def mushroom(seed: int, cap: str = '#ff5a6a') -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 0.9, 0.3, 0.24, M('#fff4e2', 0.2), segs=20)
    s.ellipsoid((0, 0.95, 0), (0.85, 0.5, 0.85), M(cap, 0.5))
    for x, y, z in ((-0.35, 1.2, -0.55), (0.3, 1.25, -0.6), (0.0, 1.38, -0.35), (-0.6, 1.0, -0.45), (0.62, 1.02, -0.4)):
        s.sphere((x, y, z), 0.11, M('#ffffff', 0.3))
    return s


def stump(seed: int) -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 0.55, 0.48, 0.42, M('#a0663f', 0.1), segs=20)
    s.cylinder((0, 0.55, 0), 0.02, 0.42, 0.42, M('#f2c98a', 0.1), segs=20)
    return s


def cactus(seed: int, height: float = 2.6) -> Scene:
    s = Scene()
    g = M('#3fbf7a', 0.3)
    core = s.capsule((0, 0.2, 0), (0, height, 0), 0.38, g)
    s.capsule((0.3, height * 0.42, 0), (0.85, height * 0.5, 0), 0.22, g, core)
    s.capsule((0.85, height * 0.5, 0), (0.85, height * 0.78, 0), 0.22, g, core)
    s.capsule((-0.3, height * 0.55, 0), (-0.75, height * 0.6, 0), 0.2, g, core)
    s.capsule((-0.75, height * 0.6, 0), (-0.75, height * 0.82, 0), 0.2, g, core)
    s.sphere((0, height + 0.38, -0.05), 0.14, M('#ff7ab6', 0.4))
    return s


def pot(seed: int, color: str = '#e07a4a') -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 0.7, 0.32, 0.5, M(color, 0.3), segs=20)
    s.cylinder((0, 0.7, 0), 0.14, 0.56, 0.56, Mat(mix(rgb(color), (0, 0, 0), 0.08), spec=0.3), segs=20)
    s.cylinder((0, 0.84, 0), 0.02, 0.47, 0.47, M('#5a3a2a', 0.05), segs=20)
    return s


def snowman(seed: int) -> Scene:
    s = Scene()
    w = M('#ffffff', 0.35)
    s.sphere((0, 0.55, 0), 0.6, w)
    s.sphere((0, 1.38, 0), 0.42, w)
    s.sphere((0, 1.98, 0), 0.3, w)
    s.capsule((0, 1.98, -0.28), (0, 1.94, -0.52), 0.06, M('#ff8a2a', 0.3))
    s.cylinder((0, 2.18, 0), 0.08, 0.36, 0.36, M('#4a5ad8', 0.3), segs=18)
    s.cylinder((0, 2.24, 0), 0.32, 0.22, 0.22, M('#4a5ad8', 0.3), segs=18)
    s.capsule((-0.36, 1.64, -0.1), (0.36, 1.64, -0.1), 0.1, M('#ff5a6a', 0.3))
    return s


def ice_crystal(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    for k in range(4):
        x = (k - 1.5) * 0.4 + rng.uniform(-0.1, 0.1)
        h = rng.uniform(1.2, 2.2)
        s.cylinder((x, 0, rng.uniform(-0.2, 0.2)), h, 0.22, 0.0, Mat(mix(rgb('#9fe0ff'), rgb('#e6f8ff'), rng.uniform(0, 1)), spec=0.8, emissive=0.15), segs=6)
    return s


# ------------------------------------------------------------------ buildings


def cottage(seed: int, wall: str, roof: str, door: str = '#8a5a3a', lit: bool = False, w: float = 2.4, h: float = 1.7, snow: bool = False) -> Scene:
    s = Scene()
    s.box((0, h / 2, 0), (w, h, 1.8), M(wall, 0.15), Mat(mix(rgb(wall), (0, 0, 0), 0.1), spec=0.15))
    s.gable_roof((0, h, 0), w, 1.8, 1.15, 0.2, M(roof, 0.3))
    if snow:
        s.gable_roof((0, h + 0.12, 0), w * 0.92, 1.7, 1.05, 0.12, M('#ffffff', 0.4))
    s.box((0.75, h + 0.9, 0.3), (0.32, 0.8, 0.32), M('#c9b8e8', 0.1))
    s.box((-0.3, 0.55, -0.92), (0.55, 1.1, 0.05), M(door, 0.2))
    win = Mat(rgb('#ffe58a' if lit else '#bfe6ff'), spec=0.5, emissive=0.85 if lit else 0.1)
    s.box((0.55, 0.95, -0.92), (0.5, 0.48, 0.05), win)
    s.box((0.55, 0.95, -0.94), (0.06, 0.5, 0.04), M('#ffffff', 0.2))
    return s


def lighthouse(seed: int) -> Scene:
    s = Scene()
    for k in range(5):
        y0 = k * 0.95
        r0 = 0.82 - 0.08 * k
        s.cylinder((0, y0, 0), 0.95, r0, r0 - 0.08, M('#ff6b7a' if k % 2 == 0 else '#ffffff', 0.3), segs=26)
    top = 4.75
    s.cylinder((0, top, 0), 0.14, 0.66, 0.66, M('#3b3f8f', 0.3), segs=26)
    s.cylinder((0, top + 0.14, 0), 0.62, 0.42, 0.42, Mat(rgb('#fff1a8'), spec=0.6, emissive=0.85), segs=26)
    s.cone((0, top + 0.76, 0), 0.62, 0.6, M('#ff6b7a', 0.4), segs=26)
    s.sphere((0, top + 1.42, 0), 0.1, M('#ffd36b', 0.5))
    s.box((0, 0.45, -0.78), (0.42, 0.9, 0.05), M('#3b3f8f', 0.2))
    return s


def beach_hut(seed: int, wall: str = '#7fd8e8', roof: str = '#ff8a7a') -> Scene:
    s = Scene()
    for x in (-0.9, 0.9):
        for z in (-0.6, 0.6):
            s.cylinder((x, 0, z), 0.55, 0.09, 0.09, M('#c98f5a', 0.1), segs=10)
    s.box((0, 0.6, 0), (2.3, 0.12, 1.6), M('#e8b07a', 0.1))
    s.box((0, 1.35, 0.1), (2.0, 1.35, 1.3), M(wall, 0.15), Mat(mix(rgb(wall), (0, 0, 0), 0.1), spec=0.15))
    s.gable_roof((0, 2.02, 0.1), 2.0, 1.3, 0.85, 0.22, M(roof, 0.3))
    s.box((-0.35, 1.2, -0.57), (0.5, 0.95, 0.05), M('#ffffff', 0.2))
    s.box((0.5, 1.45, -0.57), (0.42, 0.38, 0.05), M('#fff1a8', 0.4, 0.2))
    return s


def parasol(seed: int, a: str = '#ff6b7a', b: str = '#ffffff') -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 1.9, 0.05, 0.05, M('#ffffff', 0.3), segs=10)
    s.cone((0, 1.55, 0), 0.55, 1.15, M(a, 0.4), segs=8)
    s.cone((0, 1.58, 0), 0.52, 0.6, M(b, 0.4), segs=8)
    s.ellipsoid((0.0, 0.18, 0.15), (0.45, 0.18, 0.3), M('#ffd36b', 0.3))
    return s


def windmill(seed: int) -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 3.0, 0.95, 0.65, M('#fff4e8', 0.15), segs=26)
    s.cone((0, 3.0, 0), 1.0, 0.85, M('#8a5cf0', 0.35), segs=26)
    s.box((0, 0.5, -0.88), (0.5, 1.0, 0.05), M('#8a5a3a', 0.2))
    s.box((0, 1.9, -0.76), (0.38, 0.4, 0.05), M('#bfe6ff', 0.4))
    hub = (0, 2.8, -0.85)
    s.sphere(hub, 0.16, M('#5a3a2a', 0.2))
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        tip = (hub[0] + math.cos(a) * 2.0, hub[1] + math.sin(a) * 2.0, hub[2] - 0.05)
        s.capsule(hub, tip, 0.06, M('#8a5a3a', 0.1))
        # Sail: a quad along the arm.
        nx, ny = -math.sin(a) * 0.38, math.cos(a) * 0.38
        p0 = (hub[0] + math.cos(a) * 0.5, hub[1] + math.sin(a) * 0.5, hub[2] - 0.08)
        s.quad(p0, tip[:2] + (tip[2] - 0.03,), (tip[0] + nx, tip[1] + ny, tip[2] - 0.03), (p0[0] + nx, p0[1] + ny, p0[2]), M('#ffffff', 0.2))
    return s


def fence(seed: int, color: str = '#ffffff') -> Scene:
    s = Scene()
    m = M(color, 0.2)
    for x in (-1.0, 0.0, 1.0):
        s.box((x, 0.5, 0), (0.18, 1.0, 0.18), m)
        s.cone((x, 1.0, 0), 0.18, 0.13, m, segs=4)
    for y in (0.35, 0.75):
        s.box((0, y, -0.02), (2.3, 0.14, 0.1), m)
    return s


def cupcake_hut(seed: int, frosting: str = '#ffb3d9') -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 1.5, 1.05, 1.3, M('#8fd8f2', 0.2), segs=28)
    for k in range(14):
        a = 2 * math.pi * k / 14
        s.capsule((math.cos(a) * 1.08, 0.08, math.sin(a) * 1.08), (math.cos(a) * 1.32, 1.45, math.sin(a) * 1.32), 0.05, M('#6cc0e0', 0.2))
    s.ellipsoid((0, 1.6, 0), (1.45, 0.65, 1.45), M(frosting, 0.45))
    s.ellipsoid((0, 2.1, 0), (0.95, 0.5, 0.95), Mat(mix(rgb(frosting), (1, 1, 1), 0.15), spec=0.45))
    s.sphere((0, 2.75, 0), 0.3, M('#ff4f6a', 0.7))
    s.box((0, 0.55, -1.12), (0.55, 1.1, 0.05), M('#ffffff', 0.2))
    return s


def igloo(seed: int) -> Scene:
    s = Scene()
    s.ellipsoid((0, 0, 0.2), (1.5, 1.35, 1.5), M('#f4fbff', 0.35))
    s.cylinder((0, 0, -1.15), 0.01, 0.0, 0.0, M('#ffffff'), segs=4, cap=False)
    s.box((0, 0.45, -1.35), (0.9, 0.9, 0.7), M('#eaf6ff', 0.3))
    s.box((0, 0.38, -1.71), (0.5, 0.74, 0.04), M('#5a7ab8', 0.1))
    return s


def adobe(seed: int) -> Scene:
    s = Scene()
    s.box((0, 0.9, 0), (2.4, 1.8, 1.8), M('#f2b98a', 0.1), Mat(mix(rgb('#f2b98a'), (0, 0, 0), 0.1), spec=0.1))
    s.box((0.4, 2.1, 0.2), (1.3, 0.6, 1.2), M('#f6c79e', 0.1))
    s.ellipsoid((-0.7, 1.8, 0.0), (0.45, 0.4, 0.45), M('#e8a070', 0.2))
    s.box((-0.35, 0.55, -0.92), (0.55, 1.1, 0.05), M('#3fb8c8', 0.2))
    s.box((0.6, 1.1, -0.92), (0.42, 0.42, 0.05), M('#5a3a2a', 0.1))
    return s


def rock_arch(seed: int) -> Scene:
    s = Scene()
    m = M('#f0946a', 0.1)
    core = s.capsule((-1.0, 0, 0), (-0.9, 2.0, 0), 0.45, m)
    s.capsule((1.0, 0, 0), (0.9, 2.0, 0), 0.45, m, core)
    s.capsule((-0.9, 2.0, 0), (0.9, 2.0, 0), 0.42, m, core)
    return s


def star_lantern(seed: int, color: str = '#ffd36b') -> Scene:
    s = Scene()
    s.cylinder((0, 0, 0), 2.6, 0.06, 0.06, M('#3b3f8f', 0.3), segs=10)
    c = (0.0, 2.9, -0.05)
    glow = Mat(rgb(color), spec=0.5, emissive=0.9)
    pts = []
    for k in range(10):
        a = math.pi / 2 + k * math.pi / 5
        r = 0.55 if k % 2 == 0 else 0.24
        pts.append((c[0] + math.cos(a) * r, c[1] + math.sin(a) * r, c[2] - 0.08))
    verts = np.array([(c[0], c[1], c[2] - 0.16)] + pts)
    tris = [(0, 1 + k, 1 + (k + 1) % 10) for k in range(10)]
    s.mesh(verts, tris, glow, two_sided=True)
    s.sphere(c, 0.2, glow)
    return s


def lamp(style: str, metal: str, glow: str) -> Scene:
    """Pole lamps with the same head heights as world_props.lamp."""
    s = Scene()
    m = M(metal, 0.4)
    g = Mat(rgb(glow), spec=0.5, emissive=0.9)
    s.cylinder((0, 0, 0), 0.2, 0.22, 0.18, m, segs=16)
    if style == 'classic':
        s.cylinder((0, 0.2, 0), 3.0, 0.07, 0.06, m, segs=12)
        s.capsule((0, 3.15, 0), (0.45, 3.35, 0), 0.05, m)
        s.cylinder((0.45, 3.0, 0), 0.3, 0.12, 0.17, g, segs=14)
        s.cone((0.45, 3.28, 0), 0.18, 0.22, m, segs=14)
    elif style == 'orb':
        s.cylinder((0, 0.2, 0), 3.2, 0.07, 0.06, m, segs=12)
        s.sphere((0, 3.65, 0), 0.3, g)
    elif style == 'bar':
        s.cylinder((0, 0.2, 0), 3.5, 0.06, 0.06, m, segs=12)
        s.capsule((0, 3.0, -0.08), (0, 3.7, -0.08), 0.08, g)
    else:  # torch
        s.cylinder((0, 0.2, 0), 3.2, 0.08, 0.07, m, segs=12)
        s.cylinder((0, 3.35, 0), 0.25, 0.14, 0.2, m, segs=12)
        s.cone((0, 3.55, 0), 0.45, 0.14, g, segs=12)
    return s
