"""Generate the 8 game worlds: backdrop, ground tile, road + wall tiles and a
scenery atlas of side-view props per world. Called from build_all.py.

Worlds follow the user's concept sheet (city, snow, desert, tropical, sky,
royal, neon, lava) for palette and composition; every pixel is generated here.
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import render3d as R
import world_props as P

BACKDROP_W, BACKDROP_H = 1080, 1400
HORIZON_Y = 1080  # backdrop pixel row that sits on the game's horizon
PROP_PPU = 112.0  # sprite pixels per world unit for every scenery prop
PROP_PITCH = 22.0


def _seed(name: str) -> int:
    return sum((k + 1) * ord(c) for k, c in enumerate(name)) * 7919


def hexrgb(h: str) -> np.ndarray:
    h = h.lstrip('#')
    return np.array([int(h[i : i + 2], 16) for i in (0, 2, 4)], np.float32)


@dataclass
class WorldSpec:
    id: str
    name: str
    sky: tuple[str, str, str]  # zenith, mid, horizon
    accent: str  # HUD / banner colour
    accent2: str
    edge: tuple[str, str]  # road curb, rail
    wall: str
    surface: tuple[str, str]  # road base, chevron light
    mist: str
    ground: str  # ground tile kind
    night: bool = False
    sun: str = 'sun'
    edge_glow: bool = False
    edge_stripes: bool = False
    props: dict = field(default_factory=dict)


WORLDS: list[WorldSpec] = [
    WorldSpec('city', 'Sunny City', ('#2f7fe0', '#62a9f2', '#bfe3ff'), '#7a4cff', '#ffc02e', ('#7a4cff', '#ffc02e'), '#5b36c9', ('#cfc5ec', '#e9e3fb'), '#d8ecff', 'water'),
    WorldSpec('snow', 'Snow Peaks', ('#3a86e0', '#7db6f0', '#dff0ff'), '#2f7bff', '#d9f1ff', ('#eaf6ff', '#4aa3ff'), '#3a74c9', ('#d2cdee', '#ece9fb'), '#eef7ff', 'snow'),
    WorldSpec('desert', 'Desert Canyon', ('#3d8fe0', '#86c0ee', '#ffe3b8'), '#ff7a1f', '#ffd166', ('#ff4a2e', '#ffffff'), '#c2452c', ('#d4c6e6', '#eee3f6'), '#ffe8c8', 'sand', edge_stripes=True),
    WorldSpec('tropical', 'Tropic Lagoon', ('#2f8be6', '#5fc0f0', '#c8f4ff'), '#14b8c8', '#ffd23f', ('#18d1d9', '#ffd23f'), '#1a8fa8', ('#d0c9ee', '#ebe7fb'), '#d6f6ff', 'lagoon'),
    WorldSpec('sky', 'Cloud Kingdom', ('#4a8ff0', '#8fc3fb', '#f1f8ff'), '#8a5cff', '#ffc94a', ('#8a5cff', '#ffc94a'), '#6a46d8', ('#d6cff2', '#f0ecfd'), '#f4f8ff', 'clouds'),
    WorldSpec('royal', 'Royal Valley', ('#3384e0', '#6fb2f0', '#d4efff'), '#2f6bff', '#ffc531', ('#2f6bff', '#ffc531'), '#2346b0', ('#cfc8ee', '#ebe6fb'), '#dff2ff', 'meadow'),
    WorldSpec('neon', 'Neon Metro', ('#0b0626', '#25125a', '#6a2a9c'), '#ff3cc7', '#36f1ff', ('#ff3cc7', '#36f1ff'), '#3a1470', ('#bdb3e6', '#ddd6f6'), '#5a2a8a', 'neon', night=True, sun='moon', edge_glow=True),
    WorldSpec('lava', 'Lava Lands', ('#2a0f2e', '#6b1f3a', '#ff8a4a'), '#ff4a1f', '#ffb347', ('#ff4a1f', '#ffb347'), '#5a1a1a', ('#c9bce0', '#e2d8f2'), '#7a3a3a', 'lava', night=True, sun='ember', edge_glow=True),
]


def _props(w: WorldSpec) -> dict[str, tuple[Callable[[], R.Scene], str, float]]:
    """prop key -> (scene builder, class, yaw)."""
    i = WORLDS.index(w) * 100
    city_lamp = lambda: P.lamp('classic', '#3b3f5c', '#ffe08a')
    table = {
        'city': {
            'tree_a': (lambda: P.oak(i + 1, '#8fe36a', '#2f8a3c'), 'tree', 0),
            'tree_b': (lambda: P.blossom(i + 2), 'tree', 0),
            'tree_c': (lambda: P.oak(i + 3, '#b4ec74', '#3f9a3a', 3.4), 'tree', 0),
            'building_a': (lambda: P.glass_tower(i + 4), 'building', 28),
            'building_b': (lambda: P.city_block(i + 5), 'building', 28),
            'small_a': (lambda: P.planter(i + 6, '#ece7f6', '#7ad35a', '#2f7d3c'), 'small', 0),
            'small_b': (lambda: P.bush(i + 7, '#7ad35a', '#2f7d3c', '#ff7ab6'), 'small', 0),
            'lamp': (city_lamp, 'pole', 0),
        },
        'snow': {
            'tree_a': (lambda: P.pine(i + 1, snow=True), 'tree', 0),
            'tree_b': (lambda: P.pine(i + 2, '#2f8a5f', '#164d39', snow=True, height=3.2), 'tree', 0),
            'tree_c': (lambda: P.pine(i + 3, '#3a9468', '#1b5a40', snow=False, height=3.4), 'tree', 0),
            'building_a': (lambda: P.house(i + 4, '#a8743f', '#6b4a2a', snow=True, logs=True), 'building', 28),
            'building_b': (lambda: P.ice_rocks(i + 5), 'building', 0),
            'small_a': (lambda: P.snowman(i + 6), 'small', 0),
            'small_b': (lambda: P.rock(i + 7, '#b9c8d8'), 'small', 0),
            'lamp': (lambda: P.lamp('classic', '#2a3550', '#ffd98a'), 'pole', 0),
        },
        'desert': {
            'tree_a': (lambda: P.cactus(i + 1), 'tree', 0),
            'tree_b': (lambda: P.cactus(i + 2, 2.2), 'tree', 0),
            'tree_c': (lambda: P.bush(i + 3, '#b9b35a', '#6b6a2a'), 'small', 0),
            'building_a': (lambda: P.mesa(i + 4), 'building', 18),
            'building_b': (lambda: P.adobe(i + 5), 'building', 28),
            'small_a': (lambda: P.rock(i + 6, '#c9895a'), 'small', 0),
            'small_b': (lambda: P.rock(i + 7, '#b07048'), 'small', 0),
            'lamp': (lambda: P.lamp('torch', '#5a3a2a', '#ffb02e'), 'pole', 0),
        },
        'tropical': {
            'tree_a': (lambda: P.palm(i + 1), 'tree', 0),
            'tree_b': (lambda: P.palm(i + 2, 3.6, -0.8), 'tree', 0),
            'tree_c': (lambda: P.oak(i + 3, '#7fe36a', '#2a8a3c', 3.0, flowers='#ff5c8a'), 'tree', 0),
            'building_a': (lambda: P.stilt_hut(i + 4), 'building', 28),
            'building_b': (lambda: P.palm(i + 5, 4.8, 1.2), 'tree', 0),
            'small_a': (lambda: P.bush(i + 6, '#6fdc5a', '#23803a', '#ff4f7a'), 'small', 0),
            'small_b': (lambda: P.rock(i + 7, '#a89a8a'), 'small', 0),
            'lamp': (lambda: P.lamp('orb', '#c99a4a', '#fff1b0'), 'pole', 0),
        },
        'sky': {
            'tree_a': (lambda: P.floating_tree(i + 1), 'island', 0),
            'tree_b': (lambda: P.oak(i + 2, '#9ff08a', '#3aa85a', 3.0), 'tree', 0),
            'tree_c': (lambda: P.cloud_puff(i + 3), 'small', 0),
            'building_a': (lambda: P.stone_tower(i + 4, '#f2eee6', '#8a5cff'), 'building', 0),
            'building_b': (lambda: P.float_island(i + 5), 'island', 0),
            'small_a': (lambda: P.cloud_puff(i + 6), 'small', 0),
            'small_b': (lambda: P.bush(i + 7, '#9ff08a', '#3aa85a', '#ffffff'), 'small', 0),
            'lamp': (lambda: P.lamp('orb', '#e8c25a', '#fff6c8'), 'pole', 0),
        },
        'royal': {
            'tree_a': (lambda: P.oak(i + 1, '#7fd860', '#2a7a34'), 'tree', 0),
            'tree_b': (lambda: P.pine(i + 2, '#358a52', '#1a5233', height=4.0), 'tree', 0),
            'tree_c': (lambda: P.oak(i + 3, '#9be070', '#348a3a', 3.2, flowers='#ffd1f0'), 'tree', 0),
            'building_a': (lambda: P.stone_tower(i + 4), 'building', 0),
            'building_b': (lambda: P.house(i + 5, '#f3e3c3', '#3f5fd8', trim='#ffd36b'), 'building', 28),
            'small_a': (lambda: P.bush(i + 6, '#7fd860', '#2a7a34', '#ff9ad8'), 'small', 0),
            'small_b': (lambda: P.rock(i + 7, '#a8a39a'), 'small', 0),
            'lamp': (city_lamp, 'pole', 0),
        },
        'neon': {
            'tree_a': (lambda: P.crystal_tree(i + 1, '#b06bff', '#7cf3ff'), 'tree', 0),
            'tree_b': (lambda: P.crystal_tree(i + 2, '#ff5ce1', '#ffe95c'), 'tree', 0),
            'tree_c': (lambda: P.crystal_tree(i + 3, '#36f1ff', '#ff5ce1'), 'tree', 0),
            'building_a': (lambda: P.neon_tower(i + 4), 'building', 28),
            'building_b': (lambda: P.neon_sign(i + 5), 'building', 0),
            'small_a': (lambda: P.planter(i + 6, '#2a2550', '#c58bff', '#5a2a9a'), 'small', 0),
            'small_b': (lambda: P.planter(i + 7, '#2a2550', '#7cf3ff', '#1e6a8a'), 'small', 0),
            'lamp': (lambda: P.lamp('bar', '#2a2a44', '#5ff6ff'), 'pole', 0),
        },
        'lava': {
            'tree_a': (lambda: P.dead_tree(i + 1), 'tree', 0),
            'tree_b': (lambda: P.dead_tree(i + 2), 'tree', 0),
            'tree_c': (lambda: P.lava_rock(i + 3), 'small', 0),
            'building_a': (lambda: P.basalt_spire(i + 4), 'building', 0),
            'building_b': (lambda: P.ruined_tower(i + 5), 'building', 0),
            'small_a': (lambda: P.lava_rock(i + 6), 'small', 0),
            'small_b': (lambda: P.rock(i + 7, '#4a3a40'), 'small', 0),
            'lamp': (lambda: P.lamp('torch', '#2a1a1a', '#ff8a2a'), 'pole', 0),
        },
    }[w.id]
    table['banner'] = (lambda: P.banner(w.accent), 'pole', 0)
    return table


# ------------------------------------------------------------ sprite render


def render_prop(scene: R.Scene, yaw: float, max_units: tuple[float, float] = (12.0, 11.0)) -> tuple[Image.Image, tuple[float, float]]:
    """Render on a generous canvas, then crop to content + padding. Returns
    the sprite and its anchor (ground point) as fractions of the sprite."""
    W = int(max_units[0] * PROP_PPU)
    H = int(max_units[1] * PROP_PPU)
    ay = 0.8
    cam = R.Camera(pitch_deg=PROP_PITCH, yaw_deg=yaw, ppu=PROP_PPU, size=(W, H), anchor=(0.5, ay), ss=2)
    img = R.render(scene, cam)
    bbox = img.getbbox()
    if bbox is None:
        raise ValueError('empty prop')
    pad = 4
    x0, y0, x1, y1 = bbox
    x0, y0 = max(0, x0 - pad), max(0, y0 - pad)
    x1, y1 = min(W, x1 + pad), min(H, y1 + pad)
    assert x0 > 0 and y0 > 0 and x1 < W and y1 < H, 'prop touches the render canvas edge'
    crop = img.crop((x0, y0, x1, y1))
    gx, gy = W * 0.5, H * ay
    anchor = ((gx - x0) / crop.width, (gy - y0) / crop.height)
    return crop, anchor


def soft_glow(size: int, color: str) -> Image.Image:
    yy, xx = np.mgrid[0:size, 0:size]
    d = np.sqrt((xx - size / 2 + 0.5) ** 2 + (yy - size / 2 + 0.5) ** 2) / (size * 0.5)
    a = np.clip(np.exp(-d * d * 3.4) - 0.033, 0.0, 1.0) * 235.0
    arr = np.zeros((size, size, 4), np.float32)
    arr[..., :3] = hexrgb(color)
    arr[..., 3] = a
    return Image.fromarray(arr.astype(np.uint8), 'RGBA')


# ------------------------------------------------------------ tiles


def _periodic_noise(size: int, seed: int, octaves: int = 4, base: int = 3) -> np.ndarray:
    """Seamlessly tiling noise in [-1, 1] (integer-frequency sinusoids)."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:size, 0:size] / size
    acc = np.zeros((size, size))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        f = base * (2 ** o)
        for _ in range(3):
            kx, ky = rng.integers(-f, f + 1), rng.integers(-f, f + 1)
            if kx == 0 and ky == 0:
                kx = f
            acc += amp * np.sin(2 * math.pi * (kx * xx + ky * yy) + rng.uniform(0, 6.28))
            tot += amp
        amp *= 0.55
    return acc / tot * 1.6


def ground_tile(w: WorldSpec, size: int = 512) -> Image.Image:
    yy, xx = np.mgrid[0:size, 0:size] / size
    n = _periodic_noise(size, _seed(w.id) % 1000)
    n2 = _periodic_noise(size, 7 + _seed(w.id) % 1000, base=6)
    k = w.ground

    def blend(c1, c2, t):
        t = np.clip(t, 0, 1)[..., None]
        return hexrgb(c1) * (1 - t) + hexrgb(c2) * t

    if k in ('water', 'lagoon'):
        deep, light = ('#2a8fd6', '#7fd4ff') if k == 'water' else ('#13b5c9', '#8ff2f0')
        rip = np.sin(2 * math.pi * (yy * 6 + n * 0.35)) * 0.5 + 0.5
        img = blend(deep, light, 0.35 + 0.35 * n + 0.25 * rip ** 6)
        sparkle = (np.sin(2 * math.pi * (xx * 9 + yy * 5 + n2)) > 0.97) & (rip > 0.8)
        img = np.where(sparkle[..., None], np.array([255, 255, 255.0]), img)
    elif k == 'snow':
        img = blend('#cfe2f6', '#ffffff', 0.6 + 0.4 * n)
        img = img * (1 - 0.05 * (n2 > 0.6)[..., None])
    elif k == 'sand':
        dunes = np.sin(2 * math.pi * (yy * 5 + xx * 1 + n * 0.25)) * 0.5 + 0.5
        img = blend('#e0a868', '#f6d39a', 0.4 + 0.35 * dunes + 0.2 * n)
    elif k == 'clouds':
        puff = np.clip(0.55 + 0.6 * n + 0.3 * n2, 0, 1)
        img = blend('#c9d6f6', '#ffffff', puff)
    elif k == 'meadow':
        img = blend('#4fae3c', '#8fd860', 0.5 + 0.45 * n)
        flowers = (n2 > 0.82)
        img = np.where(flowers[..., None], hexrgb('#ffe86b'), img)
    elif k == 'neon':
        img = blend('#140a32', '#2a1460', 0.5 + 0.4 * n)
        gx = np.minimum(xx * 4 % 1.0, 1 - xx * 4 % 1.0)
        gy = np.minimum(yy * 4 % 1.0, 1 - yy * 4 % 1.0)
        line = np.exp(-(np.minimum(gx, gy) / 0.02) ** 2)
        img = img + line[..., None] * (hexrgb('#36f1ff') - img) * 0.85
    else:  # lava
        crack = np.abs(n) < 0.08
        glow = np.exp(-(np.abs(n) / 0.12) ** 2)
        img = blend('#2a1a1e', '#4a2e2e', 0.5 + 0.5 * n2)
        img = img + glow[..., None] * (hexrgb('#ff7a1f') - img) * 0.9
        img = np.where(crack[..., None], hexrgb('#ffd27a'), img)
    # Calmer, cleaner ground: pull a quarter of the way to the mean colour so
    # the texture reads as a surface, not noise, when stretched near camera.
    img = img * 0.75 + img.reshape(-1, 3).mean(0) * 0.25
    out = np.dstack([np.clip(img, 0, 255), np.full((size, size), 255.0)]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA')


def road_tile(w: WorldSpec, size: int = 512) -> Image.Image:
    """Road surface only (the curb and rail are separate edge strips drawn as
    their own geometry), wrapping in v. Spans the inner road, u 0..1."""
    s = size * 2
    yy, xx = np.mgrid[0:s, 0:s]
    u = xx / s
    v = yy / s
    e = np.minimum(u, 1 - u)
    base = hexrgb(w.surface[0])
    light = hexrgb(w.surface[1])
    # Chevrons pointing down the road (like the concepts), with crisp
    # anti-aliased band edges.
    chev = (v * 3.0 + np.abs(u - 0.5) * 0.9) % 1.0
    band = np.clip((np.abs(chev - 0.5) - 0.18) / 0.02, 0, 1)
    centre_dark = 1 - 0.05 * (1 - (np.abs(u - 0.5) * 2) ** 2)
    img = (base * (1 - band[..., None]) + light * band[..., None]) * centre_dark[..., None]
    # Contact shadow under the rails.
    shade = np.exp(-(e / 0.05) ** 2) * 0.20
    img *= (1 - shade)[..., None]
    out = np.dstack([np.clip(img, 0, 255), np.full((s, s), 255.0)]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA').resize((size, size), Image.Resampling.LANCZOS)


def edge_tile(w: WorldSpec, width: int = 128, height: int = 256) -> Image.Image:
    """Road edge texture, wrapping in v. u 0..0.5 = outer curb (u 0 at the
    road's outer edge), u 0.5..1 = coloured rail (u 1 meets the surface).
    Each half is mapped onto its own narrow strip, so lines stay straight."""
    s = 4
    yy, xx = np.mgrid[0:height * s, 0:width * s]
    u = (xx + 0.5) / (width * s)
    v = (yy + 0.5) / (height * s)
    curb = hexrgb(w.edge[0])
    rail = hexrgb(w.edge[1])
    if w.edge_stripes:
        stripe = ((v * 4) % 1.0) < 0.5
        curb_col = np.where(stripe[..., None], curb, hexrgb('#ffffff'))
    else:
        curb_col = np.broadcast_to(curb, (height * s, width * s, 3))
    cu = np.clip(u / 0.5, 0, 1)
    curb_shade = (0.70 + 0.42 * np.sin(cu * math.pi) ** 0.55)[..., None]
    ru = np.clip((u - 0.5) / 0.5, 0, 1)
    rail_shade = (0.74 + 0.46 * np.sin(ru * math.pi) ** 0.5)[..., None]
    img = np.where((u < 0.5)[..., None], curb_col * curb_shade, rail * rail_shade)
    # Thin dark grooves at the outer edge, between curb and rail, and where
    # the rail meets the surface.
    groove = (np.exp(-((u - 0.5) / 0.012) ** 2) * 0.45
              + np.exp(-((u - 0.0) / 0.012) ** 2) * 0.35
              + np.exp(-((u - 1.0) / 0.012) ** 2) * 0.35)
    img = img * (1 - groove)[..., None]
    if w.edge_glow:
        g = np.exp(-((u - 0.75) / 0.12) ** 2) * 0.45
        img = img + g[..., None] * (255 - img)
    out = np.dstack([np.clip(img, 0, 255), np.full(u.shape, 255.0)]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA').resize((width, height), Image.Resampling.LANCZOS)


def wall_tile(w: WorldSpec, width: int = 64, height: int = 256) -> Image.Image:
    """Road side wall: u = 0 at the road edge (top) .. 1 at the bottom."""
    yy, xx = np.mgrid[0:height, 0:width]
    u = xx / width
    v = yy / height
    top = hexrgb(w.edge[0])
    dark = hexrgb(w.wall)
    t = np.clip(u, 0, 1)[..., None]
    img = top * (1 - t) * 0.85 + dark * t * 0.75
    lip = np.exp(-(u / 0.08) ** 2)[..., None] * 0.35
    img = img + lip * (255 - img)
    if w.edge_stripes:
        stripe = ((v * 8) % 1.0) < 0.5
        img = np.where((stripe & (u < 0.6))[..., None], img * 0.82 + 40, img)
    seams = ((v * 4) % 1.0 < 0.03)[..., None]
    img = np.where(seams, img * 0.8, img)
    if w.edge_glow:
        g = np.exp(-((u - 0.5) / 0.06) ** 2)[..., None]
        img = img + g * (hexrgb(w.edge[1]) - img) * 0.9
    out = np.dstack([np.clip(img, 0, 255), np.full((height, width), 255.0)]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA')


# ------------------------------------------------------------ backdrop


def _ridge(width: int, seed: int, base: float, amp: float, rough: float = 0.5, freq: int = 3) -> np.ndarray:
    rng = np.random.default_rng(seed)
    x = np.arange(width) / width
    y = np.zeros(width)
    a = amp
    f = freq
    for _ in range(6):
        y += a * np.sin(2 * math.pi * (f * x + rng.uniform(0, 1))) * rng.uniform(0.6, 1.0)
        y += a * 0.6 * np.abs(np.sin(2 * math.pi * (f * 1.7 * x + rng.uniform(0, 1))))
        a *= rough
        f *= 2
    return base - y


def _paint_layer(img: np.ndarray, top_y: np.ndarray, c_top, c_bot, haze, haze_amt: float, snow: float | None = None, snow_col=None):
    H, W = img.shape[:2]
    rows = np.arange(H)[:, None]
    mask = rows >= top_y[None, :]
    depth = np.clip((rows - top_y[None, :]) / 260.0, 0, 1)
    col = np.array(c_top)[None, None, :] * (1 - depth[..., None]) + np.array(c_bot)[None, None, :] * depth[..., None]
    if snow is not None:
        # Snow caps the high ground: everything above a snowline, with a soft
        # wavy lower edge, plus a thin cap on lower ridges.
        line = np.percentile(top_y, 45) + 12 * np.sin(np.arange(W) / 17.0)
        cap = (rows < line[None, :]) | ((rows - top_y[None, :]) < snow * 0.35)
        col = np.where(cap[..., None], np.array(snow_col) * (0.88 + 0.12 * (1 - depth[..., None])), col)
    col = col * (1 - haze_amt) + np.array(haze) * haze_amt
    img[mask] = col[mask]


def _clouds(img: Image.Image, rng, count: int, y_range, color=(255, 255, 255), shade=(205, 222, 245), scale=1.0, alpha=235):
    layer = Image.new('RGBA', img.size)
    d = ImageDraw.Draw(layer)
    for _ in range(count):
        cx = rng.uniform(-60, img.width + 60)
        cy = rng.uniform(*y_range)
        w = rng.uniform(160, 320) * scale
        for k in range(7):
            r = w * rng.uniform(0.16, 0.28)
            x = cx + rng.uniform(-w / 2, w / 2)
            y = cy - rng.uniform(0, w * 0.18) * (1 - abs(x - cx) / w)
            d.ellipse([x - r, y - r + 6, x + r, y + r + 6], fill=shade + (alpha,))
            d.ellipse([x - r, y - r, x + r, y + r - 4], fill=color + (alpha,))
    layer = layer.filter(ImageFilter.GaussianBlur(1.6))
    img.alpha_composite(layer)


def _composite_prop(img: Image.Image, scene: R.Scene, x: float, y_ground: float, ppu: float, haze, haze_amt: float, yaw: float = 0):
    W, H = int(ppu * 9), int(ppu * 9)
    sprite = R.render(scene, R.Camera(pitch_deg=10, yaw_deg=yaw, ppu=ppu, size=(W, H), anchor=(0.5, 0.85), ss=2), outline=0.6)
    arr = np.array(sprite).astype(np.float32)
    arr[..., :3] = arr[..., :3] * (1 - haze_amt) + np.array(haze) * haze_amt
    sprite = Image.fromarray(arr.astype(np.uint8), 'RGBA')
    img.alpha_composite(sprite, (int(x - W * 0.5), int(y_ground - H * 0.85)))


def _castle(stone: str, roof: str, scale: float = 1.0) -> R.Scene:
    s = R.Scene()
    m = R.Mat(R.rgb(stone), noise=0.06)
    rm = R.Mat(R.rgb(roof), spec=0.3)
    s.box((0, 1.6, 0), (5.0, 3.2, 2.0), m)
    for x, h in ((-2.6, 4.4), (2.6, 4.4), (-1.0, 5.4), (1.0, 5.4), (0, 6.6)):
        s.cylinder((x, 0, -0.3), h, 0.55, 0.55, m, segs=14)
        s.cone((x, h, -0.3), 1.6, 0.7, rm, segs=14)
    s.box((0, 0.7, -1.02), (1.0, 1.4, 0.05), R.Mat(R.rgb('#4a3a5a')))
    return s


def backdrop(w: WorldSpec) -> Image.Image:
    W, H = BACKDROP_W, BACKDROP_H
    rng = np.random.default_rng(_seed(w.id))
    zen, mid, hor = (hexrgb(c) for c in w.sky)
    rows = np.arange(H)[:, None] / HORIZON_Y
    t1 = np.clip(rows / 0.62, 0, 1)
    t2 = np.clip((rows - 0.62) / 0.38, 0, 1)
    sky = zen * (1 - t1[..., None]) + mid * t1[..., None]
    sky = sky * (1 - t2[..., None]) + hor * t2[..., None]
    sky = np.broadcast_to(sky, (H, W, 3)).copy()
    img = Image.fromarray(np.dstack([sky, np.full((H, W), 255.0)]).astype(np.uint8), 'RGBA')

    # Sun / moon / ember glow.
    sx, sy = W * 0.78, HORIZON_Y * 0.30
    glow = Image.new('RGBA', (W, H))
    gd = ImageDraw.Draw(glow)
    if w.sun == 'sun':
        for r, a in ((260, 30), (170, 50), (110, 90)):
            gd.ellipse([sx - r, sy - r, sx + r, sy + r], fill=(255, 250, 220, a))
        gd.ellipse([sx - 62, sy - 62, sx + 62, sy + 62], fill=(255, 252, 235, 255))
    elif w.sun == 'moon':
        for r, a in ((220, 26), (140, 46)):
            gd.ellipse([sx - r, sy - r, sx + r, sy + r], fill=(220, 200, 255, a))
        gd.ellipse([sx - 56, sy - 56, sx + 56, sy + 56], fill=(250, 244, 255, 255))
        gd.ellipse([sx - 24, sy - 34, sx + 2, sy - 8], fill=(225, 215, 245, 255))
    else:
        for r, a in ((330, 40), (200, 70)):
            gd.ellipse([sx - r, sy + 120 - r, sx + r, sy + 120 + r], fill=(255, 150, 80, a))
    glow = glow.filter(ImageFilter.GaussianBlur(18))
    img.alpha_composite(glow)
    if w.night:
        stars = ImageDraw.Draw(img)
        for _ in range(140):
            x, y = rng.uniform(0, W), rng.uniform(0, HORIZON_Y * 0.65)
            r = rng.uniform(0.8, 2.4)
            stars.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, int(rng.uniform(120, 255))))

    hz = tuple(int(c) for c in hexrgb(w.sky[2]))
    if w.id != 'neon' and w.id != 'lava':
        _clouds(img, rng, 7, (HORIZON_Y * 0.12, HORIZON_Y * 0.5))
    elif w.id == 'lava':
        _clouds(img, rng, 6, (HORIZON_Y * 0.15, HORIZON_Y * 0.5), color=(120, 70, 90), shade=(80, 40, 60), alpha=200)

    arr = np.array(img).astype(np.float32)
    rgbf = arr[..., :3]
    Y = HORIZON_Y
    hazef = hexrgb(w.sky[2])

    def layer(top, c_top, c_bot, haze_amt, **kw):
        _paint_layer(rgbf, top, hexrgb(c_top), hexrgb(c_bot), hazef, haze_amt, **kw)

    if w.id == 'city':
        layer(_ridge(W, 1, Y - 60, 30, 0.4), '#8fb7e0', '#7aa6d6', 0.35)
        # Skyline blocks.
        x = -20
        while x < W:
            bw = rng.uniform(40, 110)
            bh = rng.uniform(120, 420) * (1.4 if abs(x - W / 2) > 260 else 0.8)
            top = np.full(W, np.inf)
            xs = slice(max(0, int(x)), min(W, int(x + bw)))
            top[xs] = Y - 30 - bh
            col = hexrgb('#4f7fc8') * rng.uniform(0.85, 1.1)
            layer(np.where(np.isfinite(top), top, H + 10), '#6c9be0', '#3f6db8', 0.18)
            # Windows.
            wx0, wx1 = xs.start, xs.stop
            for yy in range(int(Y - 40 - bh), int(Y - 40), 14):
                for xx in range(wx0 + 6, wx1 - 6, 12):
                    if rng.uniform() < 0.55:
                        rgbf[yy : yy + 6, xx : xx + 6] = rgbf[yy : yy + 6, xx : xx + 6] * 0.4 + np.array([200, 235, 255]) * 0.6
            x += bw + rng.uniform(4, 26)
        layer(np.full(W, Y - 24.0), '#3a7fc0', '#2a6aa8', 0.0)
    elif w.id == 'snow':
        layer(_ridge(W, 2, Y - 330, 140, 0.36, 2), '#c7dcf4', '#9fbfe6', 0.30, snow=80, snow_col=hexrgb('#ffffff'))
        layer(_ridge(W, 3, Y - 170, 80, 0.36, 2), '#a9c6ea', '#86a9da', 0.15, snow=46, snow_col=hexrgb('#f4f9ff'))
        layer(_ridge(W, 4, Y - 40, 20, 0.4), '#f2f8ff', '#dfeaf8', 0.0)
    elif w.id == 'desert':
        mesas = np.full(W, float(H + 10))
        for _ in range(6):
            cx = rng.uniform(0, W)
            ww = rng.uniform(80, 220)
            hh = rng.uniform(140, 330)
            xs = np.arange(W)
            m = np.abs(xs - cx) < ww
            mesas = np.where(m, np.minimum(mesas, Y - 40 - hh + (np.abs(xs - cx) / ww) ** 6 * hh), mesas)
        layer(mesas, '#d9764a', '#b8553a', 0.22)
        layer(_ridge(W, 5, Y - 60, 26, 0.4), '#f0b77a', '#e09a5e', 0.05)
    elif w.id == 'tropical':
        island = np.full(W, float(H + 10))
        xs = np.arange(W)
        island = np.where(np.abs(xs - W * 0.3) < 260, Y - 60 - 300 * np.exp(-((xs - W * 0.3) / 150.0) ** 2), island)
        layer(island, '#3fa86a', '#2a7d52', 0.25)
        rgbf[int(Y - 340) : int(Y - 60), int(W * 0.3 + 30) : int(W * 0.3 + 52)] = np.array([235, 250, 255.0])
        layer(np.full(W, Y - 58.0), '#4fd6ea', '#19b2d2', 0.0)
    elif w.id == 'sky':
        layer(np.full(W, Y - 70.0), '#ffffff', '#e6eeff', 0.0)
    elif w.id == 'royal':
        layer(_ridge(W, 6, Y - 300, 110, 0.36, 2), '#a9c3ea', '#8aa8da', 0.35, snow=56, snow_col=hexrgb('#ffffff'))
        layer(_ridge(W, 7, Y - 120, 60, 0.45, 2), '#6fbf5a', '#4a9a44', 0.1)
        layer(np.full(W, Y - 30.0), '#4aa6e0', '#2f86c8', 0.0)
    elif w.id == 'neon':
        x = -20
        while x < W:
            bw = rng.uniform(50, 120)
            bh = rng.uniform(160, 520)
            top = np.full(W, float(H + 10))
            xs = slice(max(0, int(x)), min(W, int(x + bw)))
            top[xs] = Y - 30 - bh
            layer(top, '#2a1a5a', '#160d36', 0.08)
            edge_col = hexrgb('#ff3cc7') if rng.uniform() < 0.5 else hexrgb('#36f1ff')
            y0 = int(Y - 30 - bh)
            rgbf[y0 : y0 + 4, xs] = edge_col
            for yy in range(y0 + 16, int(Y - 40), 18):
                for xx in range(xs.start + 8, xs.stop - 8, 14):
                    if rng.uniform() < 0.4:
                        rgbf[yy : yy + 5, xx : xx + 7] = edge_col * 0.85
            x += bw + rng.uniform(6, 30)
        layer(np.full(W, Y - 24.0), '#2a1460', '#140a32', 0.0)
    elif w.id == 'lava':
        xs = np.arange(W)
        volcano = Y - 40 - np.clip(520 - np.abs(xs - W * 0.55) * 1.35, 0, None)
        volcano = np.where(np.abs(xs - W * 0.55) < 70, np.maximum(volcano, Y - 40 - 430), volcano)
        layer(_ridge(W, 8, Y - 200, 90, 0.5, 3), '#4a2a3a', '#3a1f2e', 0.25)
        layer(volcano, '#3a2230', '#2a1622', 0.1)
        for k in range(5):
            x0 = W * 0.55 + rng.uniform(-50, 50)
            for yy in range(int(Y - 470), int(Y - 40), 2):
                x0 += rng.uniform(-2.2, 2.6)
                rgbf[yy : yy + 2, int(x0) : int(x0) + 5] = np.array([255, 150 + rng.uniform(0, 80), 60])
        layer(np.full(W, Y - 26.0), '#ff7a2a', '#c8401a', 0.0)

    arr[..., :3] = rgbf
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), 'RGBA')

    # Hero landmarks rendered in 3D and hazed into the distance.
    hzc = tuple(hexrgb(w.sky[2]))
    if w.id == 'snow':
        _composite_prop(img, _castle('#e6f3ff', '#7fc4ff'), W * 0.5, Y - 150, 26, hzc, 0.35)
        for k in range(9):
            _composite_prop(img, P.pine(900 + k, snow=True), rng.uniform(0, W), Y - 30 + rng.uniform(-10, 10), 16, hzc, 0.25)
    elif w.id == 'royal':
        _composite_prop(img, _castle('#efe7da', '#3f5fd8'), W * 0.5, Y - 110, 34, hzc, 0.25)
        for k in range(10):
            _composite_prop(img, P.oak(950 + k, '#7fd860', '#2a7a34', 3.0), rng.uniform(0, W), Y - 36 + rng.uniform(-6, 6), 14, hzc, 0.25)
    elif w.id == 'sky':
        for k, (x, y, s) in enumerate(((W * 0.14, Y - 300, 40), (W * 0.88, Y - 360, 44), (W * 0.3, Y - 150, 26), (W * 0.72, Y - 140, 26))):
            _composite_prop(img, P.float_island(970 + k), x, y, s, hzc, 0.2)
        big = P.float_island(975)
        _composite_prop(img, big, W * 0.5, Y - 330, 70, hzc, 0.12)
        _composite_prop(img, _castle('#ffffff', '#ffc94a'), W * 0.5, Y - 336, 26, hzc, 0.12)
        _clouds(img, rng, 10, (Y - 140, Y - 40), scale=1.4)
    elif w.id == 'tropical':
        for k in range(6):
            _composite_prop(img, P.palm(980 + k, 4.2, rng.uniform(-1, 1)), rng.choice([rng.uniform(0, W * 0.2), rng.uniform(W * 0.8, W)]), Y - 50, 22, hzc, 0.15)
        _composite_prop(img, P.stilt_hut(990), W * 0.78, Y - 56, 18, hzc, 0.2, yaw=20)
    elif w.id == 'desert':
        for k in range(8):
            _composite_prop(img, P.cactus(1000 + k), rng.uniform(0, W), Y - 50 + rng.uniform(-8, 8), 14, hzc, 0.15)
    elif w.id == 'city':
        for k in range(10):
            _composite_prop(img, P.oak(1010 + k, '#8fe36a', '#2f8a3c', 3.0) if k % 3 else P.blossom(1010 + k, 2.8), rng.uniform(0, W), Y - 26, 14, hzc, 0.15)
    elif w.id == 'lava':
        _composite_prop(img, _castle('#4a3a46', '#8a2a2a'), W * 0.25, Y - 60, 22, hzc, 0.25)
        _clouds(img, rng, 4, (Y - 560, Y - 430), color=(90, 70, 80), shade=(60, 45, 55), alpha=210, scale=0.9)
    elif w.id == 'neon':
        rd = ImageDraw.Draw(img)
        rd.ellipse([W * 0.5 - 150, Y - 520, W * 0.5 + 150, Y - 470], outline=(54, 241, 255, 255), width=5)
        rd.line([W * 0.5, Y - 700, W * 0.5, Y - 40], fill=(255, 60, 199, 255), width=6)

    # Horizon haze band to merge with the game's mist.
    haze = Image.new('RGBA', (W, H))
    hd = ImageDraw.Draw(haze)
    mc = tuple(int(c) for c in hexrgb(w.mist))
    for k in range(60):
        a = int(110 * math.exp(-((k - 30) / 16.0) ** 2))
        hd.line([0, Y - 60 + k * 2, W, Y - 60 + k * 2], fill=mc + (a,), width=2)
    img.alpha_composite(haze)
    # Below the horizon: plain ground colour (covered by the ground layer).
    out = np.array(img)
    out[Y + 40 :, :, :3] = np.array(out[Y + 39, :, :3])
    return Image.fromarray(out, 'RGBA').convert('RGB')


# ------------------------------------------------------------ build


def build_all(out_root: Path, previews: Path, pack_atlas) -> list[dict]:
    """Writes every world's files under assets/generated and returns the
    metadata list for animations.json['worlds']."""
    meta: list[dict] = []
    review_rows: list[list[Image.Image]] = []
    for w in WORLDS:
        wdir = out_root / 'worlds' / w.id
        wdir.mkdir(parents=True, exist_ok=True)
        bd = backdrop(w)
        bd.save(wdir / 'backdrop.jpg', quality=90)
        ground_tile(w).save(wdir / 'ground.png', optimize=True)
        road_tile(w).save(wdir / 'road.png', optimize=True)
        edge_tile(w).save(wdir / 'edge.png', optimize=True)
        wall_tile(w).save(wdir / 'road_wall.png', optimize=True)

        items = []
        sprites = []
        props_meta: dict[str, dict] = {}
        for key, (builder, cls, yaw) in _props(w).items():
            img, anchor = render_prop(builder(), yaw)
            name = f'{w.id}_{key}'
            items.append((name, [img], 1, True, anchor))
            sprites.append(img)
            props_meta[key] = {'clip': name, 'class': cls}
        lamp_glow = soft_glow(128, '#' + ''.join(f'{int(c):02x}' for c in hexrgb(_lamp_glow_color(w))))
        items.append((f'{w.id}_glow', [lamp_glow], 1, True, (0.5, 0.5)))
        atlas_rel = f'atlases/world_{w.id}.png'
        clips = pack_atlas(items, atlas_rel)
        meta.append({
            'id': w.id,
            'name': w.name,
            'night': w.night,
            'backdrop': f'worlds/{w.id}/backdrop.jpg',
            'backdrop_size': [BACKDROP_W, BACKDROP_H],
            'horizon_y': HORIZON_Y,
            'ground': f'worlds/{w.id}/ground.png',
            'road': f'worlds/{w.id}/road.png',
            'road_wall': f'worlds/{w.id}/road_wall.png',
            'edge': f'worlds/{w.id}/edge.png',
            'atlas': atlas_rel,
            'clips': clips,
            'props': props_meta,
            'prop_ppu': PROP_PPU,
            'lamp_head': _lamp_head(w),
            'mist': w.mist,
            'accent': w.accent,
            'accent2': w.accent2,
            'sky': list(w.sky),
        })
        review_rows.append([bd.convert('RGBA').resize((216, 280)), ground_tile(w).resize((140, 140)), road_tile(w).resize((140, 140))] + sprites)

    # Review sheet: per world, backdrop + tiles + every sprite on a checkerboard.
    cell = 150
    width = 216 + 140 * 2 + cell * 11 + 40
    board = Image.new('RGBA', (width, len(review_rows) * 290), (40, 40, 52, 255))
    for r, row in enumerate(review_rows):
        x = 4
        y = r * 290 + 4
        for k, im in enumerate(row):
            if k >= 3:
                bg = Image.new('RGBA', (cell, cell), (200, 200, 210, 255))
                cd = ImageDraw.Draw(bg)
                for yy in range(0, cell, 15):
                    for xx in range(0, cell, 15):
                        if (xx + yy) // 15 % 2:
                            cd.rectangle([xx, yy, xx + 14, yy + 14], fill=(170, 170, 185, 255))
                t = im.copy()
                t.thumbnail((cell - 6, cell - 6))
                bg.alpha_composite(t, ((cell - t.width) // 2, cell - t.height - 3))
                board.alpha_composite(bg, (x, y + 120))
                x += cell + 2
            else:
                board.alpha_composite(im, (x, y))
                x += im.width + 4
    board.convert('RGB').save(previews / 'worlds-review.jpg', quality=88)
    return meta


def _lamp_glow_color(w: WorldSpec) -> str:
    return {
        'city': '#ffe08a', 'snow': '#ffd98a', 'desert': '#ffb02e', 'tropical': '#fff1b0',
        'sky': '#fff6c8', 'royal': '#ffe08a', 'neon': '#5ff6ff', 'lava': '#ff8a2a',
    }[w.id]


def _lamp_head(w: WorldSpec) -> list[float]:
    """Lamp light position (x, y) in world units from the pole's base."""
    style = {'city': 'classic', 'snow': 'classic', 'royal': 'classic', 'desert': 'torch', 'lava': 'torch', 'tropical': 'orb', 'sky': 'orb', 'neon': 'bar'}[w.id]
    return {'classic': [0.45, 3.25], 'orb': [0.0, 3.65], 'bar': [0.0, 3.5], 'torch': [0.0, 3.75]}[style]
