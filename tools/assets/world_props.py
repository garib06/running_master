"""Procedural side-view scenery props for the 8 worlds (trees, buildings,
poles, small props), modelled with render3d primitives.

Every builder returns a render3d.Scene in world units (1 unit ~ a runner's
height / 2); the ground is y = 0 at x = z = 0, which becomes the sprite anchor.
"""

from __future__ import annotations

import math

import numpy as np

from render3d import Mat, Scene, mix, rgb

# ------------------------------------------------------------------ helpers


def _rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


def foliage(
    s: Scene,
    center: tuple[float, float, float],
    radii: tuple[float, float, float],
    light: tuple,
    dark: tuple,
    rng: np.random.Generator,
    count: int = 26,
    blob: float = 0.34,
    noise: float = 0.16,
    part: int | None = None,
) -> int:
    """Leafy canopy: a dark core plus clumps of small leaf balls spread over
    its surface. Clumps are darker underneath and inside, lighter on the sun
    side, with strong high-frequency mottling so they read as leaves rather
    than smooth balls."""
    cx, cy, cz = center
    rx, ry, rz = radii
    deep = mix(dark, (0, 0, 0), 0.25)
    core = s.ellipsoid(center, (rx * 0.72, ry * 0.72, rz * 0.72), Mat(deep, noise=0.3, noise_scale=16), part)
    clumps = int(count * 2.8)
    for _ in range(clumps):
        th = rng.uniform(0, 2 * math.pi)
        ph = math.acos(rng.uniform(-0.6, 1.0))
        dx = math.sin(ph) * math.cos(th)
        dy = math.cos(ph)
        dz = math.sin(ph) * math.sin(th) * 0.85 - 0.25
        base = blob * 0.55 * rng.uniform(0.7, 1.2) * (rx + ry) / 2
        t = float(np.clip(0.45 + 0.5 * dy - 0.2 * dx - 0.1 * dz + rng.uniform(-0.15, 0.15), 0, 1))
        col = mix(dark, light, t)
        rr = rng.uniform(0.62, 0.98)
        px, py, pz = cx + dx * rx * rr, cy + dy * ry * rr, cz + dz * rz * rr
        # Each clump = a few overlapping leaf balls.
        for j in range(4):
            o = rng.normal(0, base * 0.5, 3)
            cj = mix(col, light if j == 0 else dark, 0.12)
            s.sphere((px + o[0], py + o[1] * 0.8, pz + o[2]), base * rng.uniform(0.55, 0.85), Mat(cj, noise=0.32, noise_scale=22, spec=0.06), core)
    return core


def trunk(s: Scene, base, top, r0: float, r1: float, mat: Mat, segs: int = 4, bend=(0.0, 0.0), part=None) -> int:
    """Tapered (and optionally bent) trunk from capsules."""
    p = part
    bx, by, bz = base
    tx, ty, tz = top
    prev = np.array(base, float)
    for k in range(1, segs + 1):
        t = k / segs
        cur = np.array([bx + (tx - bx) * t + bend[0] * math.sin(math.pi * t), by + (ty - by) * t, bz + (tz - bz) * t + bend[1] * math.sin(math.pi * t)])
        r = r0 + (r1 - r0) * (t - 0.5 / segs)
        p = s.capsule(tuple(prev), tuple(cur), r, mat, p)
        prev = cur
    return p


BARK = Mat(rgb('#7a4a2a'), noise=0.22, noise_scale=14, spec=0.05)
BARK_DARK = Mat(rgb('#4a2c1c'), noise=0.25, noise_scale=14, spec=0.05)


# ------------------------------------------------------------------ trees


def oak(seed: int, light: str, dark: str, height: float = 3.2, bark: Mat = BARK, flowers: str | None = None) -> Scene:
    rng = _rng(seed)
    s = Scene()
    h = height
    tp = trunk(s, (0, 0, 0), (0.05, h * 0.52, 0), 0.17, 0.11, bark)
    # Branches.
    tips = []
    for k in range(3):
        a = -0.9 + k * 0.9 + rng.uniform(-0.2, 0.2)
        tip = (math.sin(a) * h * 0.26, h * (0.68 + 0.06 * rng.uniform()), rng.uniform(-0.15, 0.15))
        s.capsule((0.05, h * 0.46, 0), tip, 0.07, bark, tp)
        tips.append(tip)
    lc, dc = rgb(light), rgb(dark)
    foliage(s, (0.0, h * 0.74, 0.0), (h * 0.36, h * 0.27, h * 0.33), lc, dc, rng, count=30)
    for tip in tips:
        foliage(s, (tip[0] * 1.15, tip[1] + 0.12, tip[2]), (h * 0.2, h * 0.16, h * 0.19), lc, dc, rng, count=12)
    if flowers:
        fc = rgb(flowers)
        for _ in range(26):
            th = rng.uniform(0, 2 * math.pi)
            ph = math.acos(rng.uniform(-0.2, 1.0))
            s.sphere((math.sin(ph) * math.cos(th) * h * 0.38, h * 0.74 + math.cos(ph) * h * 0.29, math.sin(ph) * math.sin(th) * h * 0.3 - 0.1), 0.06, Mat(fc, spec=0.2))
    return s


def blossom(seed: int, height: float = 3.0) -> Scene:
    return oak(seed, '#ffc6e2', '#d9619f', height, bark=BARK_DARK)


def pine(seed: int, needles: str = '#2f7d4f', dark: str = '#174a33', snow: bool = False, height: float = 3.8) -> Scene:
    rng = _rng(seed)
    s = Scene()
    h = height
    trunk(s, (0, 0, 0), (0, h * 0.35, 0), 0.13, 0.11, BARK_DARK, segs=2)
    tiers = 4
    for k in range(tiers):
        t = k / tiers
        base_y = h * (0.18 + 0.19 * k)
        r = h * (0.34 - 0.065 * k)
        th = h * 0.36
        col = mix(rgb(dark), rgb(needles), 0.25 + 0.2 * k)
        p = s.cone((0, base_y, 0), th, r, Mat(col, noise=0.18, noise_scale=10, spec=0.06), segs=14)
        # Drooping tier skirt.
        s.cylinder((0, base_y - 0.05, 0), 0.1, r * 0.98, r * 0.96, Mat(mix(col, (0, 0, 0), 0.15), noise=0.15), segs=14, part=p)
        if snow:
            s.cone((0, base_y + th * 0.38, 0), th * 0.64, r * 0.66, Mat(rgb('#f4f9ff'), noise=0.05, spec=0.35), segs=14)
            for j in range(5):
                a = j * 2 * math.pi / 5 + rng.uniform(0, 0.6)
                s.ellipsoid((math.cos(a) * r * 0.82, base_y + 0.06, math.sin(a) * r * 0.82), (0.16, 0.07, 0.16), Mat(rgb('#eef6ff'), spec=0.3))
    if snow:
        s.ellipsoid((0, 0.04, 0), (0.7, 0.12, 0.55), Mat(rgb('#f2f8ff'), spec=0.3))
    return s


def cactus(seed: int, height: float = 2.8) -> Scene:
    rng = _rng(seed)
    s = Scene()
    green = Mat(rgb('#3f9a4e'), noise=0.1, noise_scale=20, spec=0.12)
    p = s.capsule((0, 0, 0), (0, height, 0), 0.26, green)
    for side, y0, up in ((-1, 0.38, 0.32), (1, 0.52, 0.28)):
        y = height * (y0 + rng.uniform(-0.05, 0.05))
        ex = side * 0.62
        s.capsule((0, y, 0), (ex, y, 0), 0.16, green, p)
        s.capsule((ex, y, 0), (ex, y + height * up, 0), 0.16, green, p)
    # Ribs (darker stripes) via thin capsules in front.
    for k in (-1, 0, 1):
        s.capsule((k * 0.12, 0.2, -0.22), (k * 0.12, height - 0.15, -0.22), 0.035, Mat(rgb('#2d7a3b'), spec=0.05), p)
    s.sphere((0.0, height + 0.18, 0.0), 0.12, Mat(rgb('#ff6f91'), spec=0.3))
    s.ellipsoid((0, 0.05, 0), (0.6, 0.12, 0.5), Mat(rgb('#d9a066'), noise=0.15))
    return s


def palm(seed: int, height: float = 4.2, lean: float = 0.9) -> Scene:
    rng = _rng(seed)
    s = Scene()
    ring = Mat(rgb('#8a5a32'), noise=0.25, noise_scale=30, spec=0.05)
    segs = 9
    prev = (0.0, 0.0, 0.0)
    for k in range(1, segs + 1):
        t = k / segs
        cur = (lean * t * t, height * t, 0.0)
        s.capsule(prev, cur, 0.16 - 0.04 * t, ring, 1)
        prev = cur
    top = prev
    leaf = Mat(rgb('#3fb055'), noise=0.15, noise_scale=12, spec=0.1)
    leaf_d = Mat(rgb('#23803a'), noise=0.15, noise_scale=12, spec=0.1)
    for k in range(8):
        a = k * 2 * math.pi / 8 + rng.uniform(-0.2, 0.2)
        L = 1.6 + rng.uniform(-0.2, 0.2)
        pts = []
        for j in range(6):
            u = j / 5
            pts.append((top[0] + math.cos(a) * L * u, top[1] + 0.35 * u - 1.1 * u * u, top[2] + math.sin(a) * L * u * 0.8))
        m = leaf if k % 2 == 0 else leaf_d
        p = None
        for j in range(5):
            w = 0.17 * (1 - j / 6) + 0.03
            p = s.capsule(pts[j], pts[j + 1], w, m, p)
            # leaflets
            mid = np.add(pts[j], pts[j + 1]) / 2
            for sgn in (-1, 1):
                off = (math.sin(a) * sgn * 0.28, -0.08, -math.cos(a) * sgn * 0.22)
                s.capsule(tuple(mid), tuple(mid + np.array(off)), 0.06, m, p)
    for k in range(3):
        a = k * 2.1
        s.sphere((top[0] + math.cos(a) * 0.16, top[1] - 0.18, top[2] + math.sin(a) * 0.16), 0.14, Mat(rgb('#6b4a22'), spec=0.2))
    return s


def floating_tree(seed: int) -> Scene:
    """Round tree on a small cloud-island chunk (sky world)."""
    rng = _rng(seed)
    s = oak(seed, '#7fe07a', '#2f9d4f', 2.6)
    # Island chunk under the tree (inverted rock cone + grass cap).
    s.cone((0, -0.05, 0), -1.4, 0.95, Mat(rgb('#9a7b5c'), noise=0.25, noise_scale=8), segs=16)
    s.ellipsoid((0, 0.0, 0), (1.0, 0.16, 0.8), Mat(rgb('#5fcf60'), noise=0.1, spec=0.1))
    for k in range(4):
        a = rng.uniform(0, 6.28)
        s.sphere((math.cos(a) * 1.05, -0.25 + rng.uniform(-0.2, 0.1), math.sin(a) * 0.6 - 0.25), 0.28, Mat(rgb('#ffffff'), spec=0.2))
    return s


def crystal_tree(seed: int, hue: str = '#b06bff', glow: str = '#7cf3ff') -> Scene:
    rng = _rng(seed)
    s = Scene()
    # Neon planter.
    s.box((0, 0.25, 0), (1.4, 0.5, 1.0), Mat(rgb('#2a2550'), spec=0.4), top_mat=Mat(rgb('#38306a')))
    s.box((0, 0.52, -0.5), (1.42, 0.06, 0.04), Mat(rgb(glow), emissive=1.0))
    s.capsule((0, 0.5, 0), (0, 1.6, 0), 0.09, Mat(rgb('#3a2a5a')))
    for k in range(9):
        a = k * 2 * math.pi / 9 + rng.uniform(0, 0.4)
        y = 1.4 + rng.uniform(0, 1.2)
        rr = rng.uniform(0.25, 0.75)
        c = rgb(hue) if k % 3 else rgb(glow)
        s.cone((math.cos(a) * rr, y, math.sin(a) * rr * 0.7), rng.uniform(0.5, 0.9), rng.uniform(0.16, 0.26), Mat(c, emissive=0.55, spec=0.6), segs=6)
    s.sphere((0, 2.2, 0), 0.55, Mat(rgb(hue), emissive=0.35, noise=0.1, spec=0.5))
    return s


def dead_tree(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    char = Mat(rgb('#2b2222'), noise=0.25, noise_scale=12, spec=0.05)
    p = trunk(s, (0, 0, 0), (0.1, 2.4, 0), 0.18, 0.07, char, bend=(0.25, 0))
    for k in range(5):
        y = 1.0 + k * 0.32
        side = -1 if k % 2 else 1
        tip = (side * rng.uniform(0.6, 1.0), y + rng.uniform(0.4, 0.8), rng.uniform(-0.2, 0.2))
        s.capsule((0.05, y, 0), tip, 0.06, char, p)
        s.capsule(tip, (tip[0] + side * 0.3, tip[1] + 0.3, tip[2]), 0.035, char, p)
    # Glowing ember cracks.
    for k in range(4):
        y = 0.3 + k * 0.45
        s.capsule((-0.05, y, -0.17), (0.07, y + 0.2, -0.17), 0.03, Mat(rgb('#ff8a2a'), emissive=1.0))
    s.ellipsoid((0, 0.05, 0), (0.7, 0.14, 0.5), Mat(rgb('#3a2a2a'), noise=0.3))
    return s


def lava_rock(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    rock = Mat(rgb('#3b2f33'), noise=0.3, noise_scale=6, spec=0.1)
    for k in range(5):
        s.ellipsoid((rng.uniform(-0.6, 0.6), 0.3 + rng.uniform(0, 0.5), rng.uniform(-0.3, 0.3)), (rng.uniform(0.4, 0.7), rng.uniform(0.35, 0.6), 0.45), rock, 1)
    for k in range(5):
        x = rng.uniform(-0.6, 0.6)
        s.capsule((x, 0.15, -0.5), (x + rng.uniform(-0.2, 0.2), 0.75, -0.48), 0.035, Mat(rgb('#ffb347'), emissive=1.0))
    s.ellipsoid((0, 0.04, -0.3), (1.0, 0.08, 0.5), Mat(rgb('#ff6a1a'), emissive=0.9))
    return s


# ------------------------------------------------------------------ buildings


def _windows_tex(wall: str, lit: str, cols: int, rows: int, frame: float = 0.18, night: bool = False):
    wc, lc = np.array(rgb(wall)), np.array(rgb(lit))

    def tex(u, v):
        fu = (u * cols) % 1.0
        fv = (v * rows) % 1.0
        win = (fu > frame) & (fu < 1 - frame) & (fv > frame * 1.2) & (fv < 1 - frame * 0.8)
        # Vary lit windows a little.
        flick = (np.sin(np.floor(u * cols) * 12.9898 + np.floor(v * rows) * 78.233) * 43758.5) % 1.0
        glass = lc * (0.75 + 0.35 * flick[..., None]) if not night else lc * (0.4 + 0.9 * (flick[..., None] > 0.35))
        return np.where(win[..., None], glass, wc)

    return tex


def tower(seed: int, w: float, h: float, wall: str, glass: str, roof: str, night: bool = False) -> Scene:
    s = Scene()
    d = w * 0.8
    floors = max(3, int(h / 0.55))
    front = Mat(rgb(wall), tex=_windows_tex(wall, glass, max(2, int(w / 0.5)), floors, night=night), emissive=0.25 if night else 0.0, spec=0.35)
    side = Mat(rgb(wall), tex=_windows_tex(wall, glass, max(2, int(d / 0.5)), floors, night=night), emissive=0.25 if night else 0.0, spec=0.35)
    s.box((0, h / 2, 0), (w, h, d), front, side, Mat(rgb(roof)))
    s.box((0, h + 0.12, 0), (w * 0.7, 0.24, d * 0.7), Mat(rgb(roof), spec=0.3))
    s.capsule((w * 0.2, h + 0.24, 0), (w * 0.2, h + 0.9, 0), 0.04, Mat(rgb('#d7dbe8')))
    return s


def glass_tower(seed: int) -> Scene:
    return tower(seed, 1.6, 6.5, '#5d7fb8', '#bfe8ff', '#3b5486')


def city_block(seed: int) -> Scene:
    s = tower(seed, 2.2, 3.0, '#e8d6c0', '#8fd3ff', '#b5644a')
    s.box((0, 0.35, -0.95), (2.3, 0.1, 0.3), Mat(rgb('#d94f5c')))  # awning
    return s


def neon_tower(seed: int) -> Scene:
    s = tower(seed, 1.7, 6.0, '#262048', '#ff5ce1', '#1a1636', night=True)
    for y in (2.0, 4.0, 6.0):
        s.box((0, y, -0.69), (1.74, 0.07, 0.04), Mat(rgb('#5ff6ff'), emissive=1.0))
    return s


def neon_sign(seed: int) -> Scene:
    s = Scene()
    s.capsule((0, 0, 0), (0, 2.4, 0), 0.07, Mat(rgb('#3a3560')))
    s.box((0, 2.9, 0), (2.2, 1.1, 0.12), Mat(rgb('#1c1838')))
    s.box((0, 2.9, -0.07), (1.9, 0.12, 0.02), Mat(rgb('#ff5ce1'), emissive=1.0))
    s.box((0, 3.2, -0.07), (1.5, 0.12, 0.02), Mat(rgb('#5ff6ff'), emissive=1.0))
    s.box((0, 2.6, -0.07), (1.2, 0.12, 0.02), Mat(rgb('#ffe95c'), emissive=1.0))
    return s


def house(seed: int, wall: str, roof: str, trim: str = '#ffffff', w: float = 2.4, h: float = 1.6, snow: bool = False, logs: bool = False) -> Scene:
    s = Scene()
    d = 1.8
    if logs:
        wallm = Mat(rgb(wall), tex=lambda u, v: np.where(((v * 8) % 1.0 < 0.15)[..., None], np.array(rgb('#5a3a22')), np.array(rgb(wall))), noise=0.12, noise_scale=10)
    else:
        wallm = Mat(rgb(wall), noise=0.06, noise_scale=8)
    s.box((0, h / 2, 0), (w, h, d), wallm, top_mat=Mat(rgb(roof)))
    s.gable_roof((0, h, 0), w, d, 1.0, 0.18, Mat(rgb(roof), noise=0.12, noise_scale=12, spec=0.2))
    if snow:
        s.gable_roof((0, h + 0.1, 0), w, d, 1.0, 0.22, Mat(rgb('#f3f8ff'), spec=0.4))
    # Door + windows on the front.
    s.box((0, 0.45, -d / 2 - 0.02), (0.5, 0.9, 0.05), Mat(rgb('#6b3f22')))
    for x in (-0.75, 0.75):
        s.box((x, 0.95, -d / 2 - 0.02), (0.5, 0.42, 0.05), Mat(rgb('#ffe9a3'), emissive=0.6))
        s.box((x, 0.95, -d / 2 - 0.04), (0.58, 0.06, 0.04), Mat(rgb(trim)))
    s.box((0.7, h + 0.6, 0.3), (0.28, 0.9, 0.28), Mat(rgb('#8a5a4a'), noise=0.1))  # chimney
    return s


def stone_tower(seed: int, stone: str = '#c9c2b8', roof: str = '#3f5fd8') -> Scene:
    s = Scene()
    bricks = lambda u, v: np.where((((v * 10) % 1.0 < 0.1) | (((u * 8 + 0.5 * np.floor(v * 10)) % 1.0) < 0.06))[..., None], np.array(rgb(stone)) * 0.75, np.array(rgb(stone)))
    s.cylinder((0, 0, 0), 4.0, 0.8, 0.75, Mat(rgb(stone), tex=bricks, noise=0.08), segs=20)
    s.cylinder((0, 4.0, 0), 0.25, 0.95, 0.95, Mat(rgb(stone), tex=bricks), segs=20)
    s.cone((0, 4.25, 0), 1.8, 1.05, Mat(rgb(roof), spec=0.35, noise=0.08), segs=20)
    s.capsule((0, 6.05, 0), (0, 6.6, 0), 0.03, Mat(rgb('#888888')))
    s.quad((0, 6.6, 0), (0.6, 6.5, 0), (0.6, 6.25, 0), (0, 6.3, 0), Mat(rgb('#ffcc33')))
    for y in (1.6, 2.8):
        s.box((0, y, -0.8), (0.32, 0.5, 0.06), Mat(rgb('#2b2340')))
    return s


def stilt_hut(seed: int) -> Scene:
    s = Scene()
    wood = Mat(rgb('#a8743f'), noise=0.15, noise_scale=12)
    for x in (-0.9, 0.9):
        for z in (-0.6, 0.6):
            s.capsule((x, -0.2, z), (x, 1.1, z), 0.08, wood)
    s.box((0, 1.15, 0), (2.4, 0.15, 1.7), Mat(rgb('#c08a4e'), noise=0.1))
    s.box((0, 1.75, 0), (1.9, 1.1, 1.3), Mat(rgb('#e3b778'), noise=0.1, noise_scale=10), top_mat=Mat(rgb('#c48a3c')))
    s.cone((0, 2.25, 0), 1.4, 1.75, Mat(rgb('#d9b25a'), noise=0.3, noise_scale=18), segs=4)
    s.box((0, 1.6, -0.67), (0.45, 0.75, 0.05), Mat(rgb('#5a3a20')))
    return s


def mesa(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    layers = ['#c8653f', '#d9814f', '#b9563a', '#e09a62', '#c46a44']
    y = 0.0
    w = 3.2
    for k, c in enumerate(layers):
        hh = 0.65 + rng.uniform(-0.1, 0.15)
        s.box((rng.uniform(-0.1, 0.1), y + hh / 2, 0), (w, hh, 1.8), Mat(rgb(c), noise=0.18, noise_scale=6), part=1)
        y += hh
        w *= 0.9
    s.ellipsoid((0, 0.1, -0.4), (1.9, 0.25, 0.9), Mat(rgb('#e7b97f'), noise=0.15))
    return s


def adobe(seed: int) -> Scene:
    s = Scene()
    wall = Mat(rgb('#e2b47d'), noise=0.1, noise_scale=8)
    s.box((0, 0.9, 0), (2.4, 1.8, 1.8), wall)
    s.box((0.4, 2.2, 0.2), (1.4, 0.9, 1.3), wall)
    s.box((0, 0.6, -0.92), (0.5, 1.0, 0.05), Mat(rgb('#5d8fa8')))
    for x in (-0.8, 0.8):
        s.box((x, 1.2, -0.92), (0.38, 0.38, 0.05), Mat(rgb('#3d2a1a')))
    for x in (-1.0, -0.3, 0.4):
        s.capsule((x, 1.6, -0.9), (x, 1.6, -1.15), 0.05, Mat(rgb('#7a4a2a')))
    return s


def ice_rocks(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    for k in range(5):
        x = rng.uniform(-1.0, 1.0)
        h = rng.uniform(0.8, 2.0)
        s.cone((x, 0, rng.uniform(-0.3, 0.3)), h, rng.uniform(0.3, 0.55), Mat(rgb('#9fd6ff'), spec=0.7, noise=0.08), segs=5)
    s.ellipsoid((0, 0.05, 0), (1.4, 0.18, 0.8), Mat(rgb('#f4f9ff'), spec=0.3))
    return s


def float_island(seed: int) -> Scene:
    s = floating_tree(seed)
    s.box((0.9, -0.6, -0.5), (0.22, 1.4, 0.05), Mat(rgb('#bfefff'), emissive=0.5, spec=0.5))  # waterfall
    return s


def basalt_spire(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    rock = Mat(rgb('#3a2e36'), noise=0.25, noise_scale=7, spec=0.1)
    s.cone((0, 0, 0), 4.6, 1.0, rock, segs=7)
    s.cone((0.8, 0, 0.3), 2.6, 0.6, rock, segs=6)
    for k in range(6):
        y = 0.3 + k * 0.6
        x = rng.uniform(-0.3, 0.3) * (1 - y / 4.6)
        s.capsule((x, y, -0.75 + y * 0.15), (x + 0.15, y + 0.5, -0.66 + y * 0.15), 0.04, Mat(rgb('#ff9a3a'), emissive=1.0))
    return s


def ruined_tower(seed: int) -> Scene:
    s = stone_tower(seed, '#5a4a52', '#7a2b2b')
    return s


# ------------------------------------------------------------------ poles & small props


def lamp(style: str, metal: str, glow: str) -> Scene:
    s = Scene()
    m = Mat(rgb(metal), spec=0.5)
    s.cylinder((0, 0, 0), 0.25, 0.28, 0.22, m, segs=16)
    s.capsule((0, 0.2, 0), (0, 3.4, 0), 0.075, m)
    if style == 'classic':
        s.capsule((0, 3.3, 0), (0.45, 3.55, 0), 0.05, m)
        s.cylinder((0.45, 3.0, 0), 0.5, 0.16, 0.22, Mat(rgb(glow), emissive=1.0), segs=12)
        s.cone((0.45, 3.5, 0), 0.25, 0.28, m, segs=12)
    elif style == 'orb':
        s.sphere((0, 3.65, 0), 0.3, Mat(rgb(glow), emissive=1.0))
        s.cylinder((0, 3.32, 0), 0.08, 0.2, 0.2, m, segs=12)
    elif style == 'bar':
        s.box((0, 2.1, -0.09), (0.09, 2.6, 0.04), Mat(rgb(glow), emissive=1.0))
        s.sphere((0, 3.5, 0), 0.16, Mat(rgb(glow), emissive=1.0))
    elif style == 'torch':
        s.cylinder((0, 3.2, 0), 0.3, 0.12, 0.24, m, segs=12)
        s.cone((0, 3.45, 0), 0.6, 0.2, Mat(rgb(glow), emissive=1.0), segs=10)
    return s


RUNNER_MARK = None


def _flag_tex(color: str):
    c = np.array(rgb(color))
    w = np.array([1.0, 1.0, 1.0])

    def tex(u, v):
        # Rounded white running-figure emblem on the banner.
        x = (u - 0.5) * 2
        y = (v - 0.55) * 2
        head = (x - 0.08) ** 2 + (y - 0.42) ** 2 < 0.03
        body = (np.abs(x - 0.02 + (y - 0.1) * 0.35) < 0.09) & (y > -0.15) & (y < 0.3)
        leg1 = (np.abs(x + 0.15 + (y + 0.4) * 0.6) < 0.07) & (y > -0.6) & (y < -0.1)
        leg2 = (np.abs(x - 0.15 - (y + 0.4) * 0.5) < 0.07) & (y > -0.6) & (y < -0.1)
        arm = (np.abs(y - 0.15 - x * 0.4) < 0.06) & (np.abs(x) < 0.35)
        mark = head | body | leg1 | leg2 | arm
        trim = (v < 0.06) | (v > 0.94)
        base = np.where(trim[..., None], c * 0.65, c)
        return np.where(mark[..., None], w, base)

    return tex


def banner(color: str, metal: str = '#e8c25a') -> Scene:
    s = Scene()
    m = Mat(rgb(metal), spec=0.5)
    s.cylinder((0, 0, 0), 0.22, 0.24, 0.2, Mat(rgb('#55506a')), segs=12)
    s.capsule((0, 0.1, 0), (0, 4.3, 0), 0.06, m)
    s.capsule((0, 4.1, 0), (0.95, 4.1, 0), 0.04, m)
    s.sphere((0, 4.35, 0), 0.1, m)
    # Banner hangs off the crossbar, facing the camera.
    s.quad((0.08, 2.5, -0.02), (0.92, 2.5, -0.02), (0.92, 4.02, -0.02), (0.08, 4.02, -0.02), Mat(rgb(color), tex=_flag_tex(color), spec=0.1))
    return s


def bush(seed: int, light: str, dark: str, flowers: str | None = None) -> Scene:
    rng = _rng(seed)
    s = Scene()
    foliage(s, (0, 0.45, 0), (0.8, 0.5, 0.6), rgb(light), rgb(dark), rng, count=16, blob=0.42)
    if flowers:
        for _ in range(9):
            a = rng.uniform(0, 6.28)
            s.sphere((math.cos(a) * 0.65, 0.55 + rng.uniform(0, 0.35), math.sin(a) * 0.4 - 0.25), 0.08, Mat(rgb(flowers), spec=0.3))
    return s


def planter(seed: int, box: str, light: str, dark: str) -> Scene:
    rng = _rng(seed)
    s = Scene()
    s.box((0, 0.35, 0), (2.0, 0.7, 1.1), Mat(rgb(box), noise=0.05, spec=0.3), top_mat=Mat(rgb('#6b4a2a')))
    foliage(s, (0, 0.95, 0), (0.95, 0.42, 0.5), rgb(light), rgb(dark), rng, count=18, blob=0.4)
    return s


def rock(seed: int, color: str = '#9a948c') -> Scene:
    rng = _rng(seed)
    s = Scene()
    m = Mat(rgb(color), noise=0.22, noise_scale=7, spec=0.1)
    for k in range(3):
        s.ellipsoid((rng.uniform(-0.4, 0.4), 0.3, rng.uniform(-0.2, 0.2)), (rng.uniform(0.35, 0.6), rng.uniform(0.28, 0.45), 0.4), m, 1)
    return s


def snowman(seed: int) -> Scene:
    s = Scene()
    w = Mat(rgb('#f6faff'), spec=0.3)
    s.sphere((0, 0.5, 0), 0.5, w, 1)
    s.sphere((0, 1.25, 0), 0.36, w, 1)
    s.sphere((0, 1.85, 0), 0.26, w, 1)
    s.cone((0, 1.85, -0.24), 0.07, 0.05, Mat(rgb('#ff8a2a')), segs=8)
    s.cylinder((0, 2.05, 0), 0.3, 0.2, 0.2, Mat(rgb('#2a2a3a')), segs=12)
    return s


def cloud_puff(seed: int) -> Scene:
    rng = _rng(seed)
    s = Scene()
    for k in range(7):
        s.sphere((rng.uniform(-0.9, 0.9), 0.4 + rng.uniform(0, 0.35), rng.uniform(-0.3, 0.3)), rng.uniform(0.35, 0.55), Mat(rgb('#ffffff'), spec=0.15), 1)
    return s
