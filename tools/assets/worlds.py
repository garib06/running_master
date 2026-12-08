"""Generate the 7 painted worlds: backdrop, ground tile, road + wall tiles and
a scenery atlas of clean toy-style props per world. Called from build_all.py.

Backdrops are soft painted sunset/dusk scenes (layered silhouettes, smooth
gradients, sun glow and rays, no grain); props are chunky rounded "toy"
models rendered with render3d's toy mode. Every pixel is generated here.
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
import toy_props as T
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
    lamp: tuple[str, str, str] = ('classic', '#3b3f8f', '#ffe08a')  # style, metal, glow
    props: dict = field(default_factory=dict)


WORLDS: list[WorldSpec] = [
    WorldSpec('bay', 'Sunset Bay', ('#5b4fc4', '#e98aa0', '#ffd59a'), '#ff6f8a', '#ffd166', ('#ffffff', '#ff8fa3'), '#c2577a', ('#d8cdf2', '#efe8fc'), '#ffd2b8', 'sunsea', lamp=('orb', '#ffffff', '#fff1b0')),
    WorldSpec('valley', 'Lavender Valley', ('#3f43a8', '#a978d0', '#ffb59a'), '#8a5cff', '#ffd36b', ('#ffffff', '#9b6cff'), '#5e3fb0', ('#d6cdf2', '#eee8fc'), '#e8c4e6', 'lavender', lamp=('classic', '#5e3fb0', '#ffe08a')),
    WorldSpec('forest', 'Twilight Forest', ('#232a6e', '#4f58b0', '#d99ac0'), '#2fbf8a', '#ffe08a', ('#e9f0ff', '#2fbf8a'), '#2a5a6a', ('#c9c4ec', '#e4e0fa'), '#a8a3d8', 'grass', night=True, sun='moon', lamp=('classic', '#2a3a5a', '#ffd98a')),
    WorldSpec('candy', 'Candy Hills', ('#8fb0ff', '#ffb8dc', '#fff2cf'), '#ff5fae', '#7ee0d0', ('#ff5f8a', '#ffffff'), '#d9558f', ('#e2d0f2', '#f6eefc'), '#ffe2ef', 'candy', edge_stripes=True, lamp=('orb', '#ffffff', '#ffd1ec')),
    WorldSpec('frost', 'Frost Lake', ('#2c3a90', '#6f95e0', '#d6ecff'), '#3f8cff', '#bdf3ff', ('#ffffff', '#5fb4ff'), '#3a6ab8', ('#d2d4f2', '#ecebfb'), '#e6f2ff', 'snow', lamp=('classic', '#3a4f8f', '#ffe9b0')),
    WorldSpec('dunes', 'Desert Dusk', ('#4a3f9e', '#f08a9a', '#ffcf8a'), '#ff7a3d', '#ffd166', ('#ff7a5a', '#ffffff'), '#c0563a', ('#dccbec', '#f2e8f8'), '#ffd6b0', 'sand', edge_stripes=True, lamp=('torch', '#6a3a2a', '#ffb02e')),
    WorldSpec('starry', 'Starry Night', ('#0d0b33', '#23206a', '#5a45a0'), '#7b6cf6', '#ffe36b', ('#c9c4ff', '#ffd36b'), '#2a2466', ('#bdb6e8', '#dcd6f6'), '#4a3f8f', 'nightgrass', night=True, sun='moon', edge_glow=True, lamp=('orb', '#3b3f8f', '#ffe9a0')),
]


def _props(w: WorldSpec) -> dict[str, tuple[Callable[[], R.Scene], str, float]]:
    """prop key -> (scene builder, class, yaw)."""
    i = WORLDS.index(w) * 100
    style, metal, glow = w.lamp
    lamp = lambda: T.lamp(style, metal, glow)
    table = {
        'bay': {
            'tree_a': (lambda: T.toy_palm(i + 1), 'tree', 0),
            'tree_b': (lambda: T.toy_palm(i + 2, 3.6, -0.6), 'tree', 0),
            'tree_c': (lambda: T.round_tree(i + 3, '#5fd08a', fruit='#ff7a8a'), 'tree', 0),
            'building_a': (lambda: T.lighthouse(i + 4), 'building', 0),
            'building_b': (lambda: T.beach_hut(i + 5), 'building', 28),
            'small_a': (lambda: T.parasol(i + 6), 'small', 0),
            'small_b': (lambda: T.toy_rock(i + 7, '#d9a5c0'), 'small', 0),
        },
        'valley': {
            'tree_a': (lambda: T.round_tree(i + 1, '#7fd06a'), 'tree', 0),
            'tree_b': (lambda: T.round_tree(i + 2, '#b6e070', height=3.0, blobs=1), 'tree', 0),
            'tree_c': (lambda: T.toy_pine(i + 3, '#4fb07a', 3.6), 'tree', 0),
            'building_a': (lambda: T.windmill(i + 4), 'building', 0),
            'building_b': (lambda: T.cottage(i + 5, '#fff4e8', '#8a5cf0'), 'building', 28),
            'small_a': (lambda: T.lavender_bush(i + 6), 'small', 0),
            'small_b': (lambda: T.fence(i + 7), 'small', 0),
        },
        'forest': {
            'tree_a': (lambda: T.toy_pine(i + 1, '#2f9a7a'), 'tree', 0),
            'tree_b': (lambda: T.toy_pine(i + 2, '#3fae8a', 4.4, tiers=4), 'tree', 0),
            'tree_c': (lambda: T.round_tree(i + 3, '#4fae7a', blobs=2), 'tree', 0),
            'building_a': (lambda: T.cottage(i + 4, '#e8d0b0', '#5a6fd8', lit=True), 'building', 28),
            'building_b': (lambda: T.cottage(i + 5, '#cfe0f2', '#2fa07a', lit=True, w=2.0, h=1.5), 'building', 28),
            'small_a': (lambda: T.mushroom(i + 6), 'small', 0),
            'small_b': (lambda: T.stump(i + 7), 'small', 0),
        },
        'candy': {
            'tree_a': (lambda: T.lollipop_tree(i + 1, '#ff6fb5'), 'tree', 0),
            'tree_b': (lambda: T.lollipop_tree(i + 2, '#5fd8c8'), 'tree', 0),
            'tree_c': (lambda: T.candy_cane(i + 3), 'tree', 0),
            'building_a': (lambda: T.cupcake_hut(i + 4, '#ffb3d9'), 'building', 0),
            'building_b': (lambda: T.cupcake_hut(i + 5, '#fff0a8'), 'building', 0),
            'small_a': (lambda: T.gumdrop(i + 6, '#9b7cff'), 'small', 0),
            'small_b': (lambda: T.gumdrop(i + 7, '#ff8a6a'), 'small', 0),
        },
        'frost': {
            'tree_a': (lambda: T.toy_pine(i + 1, '#2fae8a', snow=True), 'tree', 0),
            'tree_b': (lambda: T.toy_pine(i + 2, '#3a9e9a', 3.2, snow=True), 'tree', 0),
            'tree_c': (lambda: T.round_tree(i + 3, '#cfeaff', trunk='#8a6a5a', blobs=2), 'tree', 0),
            'building_a': (lambda: T.igloo(i + 4), 'building', 0),
            'building_b': (lambda: T.cottage(i + 5, '#b07a4a', '#5a7ad8', lit=True, snow=True), 'building', 28),
            'small_a': (lambda: T.snowman(i + 6), 'small', 0),
            'small_b': (lambda: T.ice_crystal(i + 7), 'small', 0),
        },
        'dunes': {
            'tree_a': (lambda: T.cactus(i + 1), 'tree', 0),
            'tree_b': (lambda: T.cactus(i + 2, 2.0), 'tree', 0),
            'tree_c': (lambda: T.toy_palm(i + 3, 3.4, 0.3), 'tree', 0),
            'building_a': (lambda: T.adobe(i + 4), 'building', 28),
            'building_b': (lambda: T.rock_arch(i + 5), 'building', 0),
            'small_a': (lambda: T.pot(i + 6), 'small', 0),
            'small_b': (lambda: T.toy_rock(i + 7, '#f0a07a'), 'small', 0),
        },
        'starry': {
            'tree_a': (lambda: T.round_tree(i + 1, '#3f9aa8'), 'tree', 0),
            'tree_b': (lambda: T.toy_pine(i + 2, '#3a8a9a'), 'tree', 0),
            'tree_c': (lambda: T.star_lantern(i + 3), 'tree', 0),
            'building_a': (lambda: T.cottage(i + 4, '#cfc8f2', '#4a4fb8', lit=True), 'building', 28),
            'building_b': (lambda: T.cottage(i + 5, '#f2e0c8', '#7b6cf6', lit=True, w=2.0, h=1.5), 'building', 28),
            'small_a': (lambda: T.bush(i + 6, '#3f8a9a', '#ffe36b'), 'small', 0),
            'small_b': (lambda: T.toy_rock(i + 7, '#6a6fb0'), 'small', 0),
        },
    }[w.id]
    table['lamp'] = (lamp, 'pole', 0)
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
    img = R.render(scene, cam, outline=0.9, toy=True)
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
    """Calm, clean ground beside the road: soft low-contrast variation and a
    few crisp toy details, so it reads as a surface when stretched."""
    yy, xx = np.mgrid[0:size, 0:size] / size
    n = _periodic_noise(size, _seed(w.id) % 1000)
    n2 = _periodic_noise(size, 7 + _seed(w.id) % 1000, base=6)
    k = w.ground

    def blend(c1, c2, t):
        t = np.clip(t, 0, 1)[..., None]
        return hexrgb(c1) * (1 - t) + hexrgb(c2) * t

    def dots(seed: int, count: int, radius: float, color: str, img):
        rng = np.random.default_rng(seed)
        out = img
        for _ in range(count):
            cx, cy = rng.uniform(0, 1), rng.uniform(0, 1)
            dx = np.minimum(np.abs(xx - cx), 1 - np.abs(xx - cx))
            dy = np.minimum(np.abs(yy - cy), 1 - np.abs(yy - cy))
            m = np.clip((radius - np.sqrt(dx * dx + dy * dy * 1.6)) * size / 1.2, 0, 1)
            out = out * (1 - m[..., None]) + hexrgb(color) * m[..., None]
        return out

    if k == 'sunsea':
        rip = np.sin(2 * math.pi * (yy * 6 + n * 0.3)) * 0.5 + 0.5
        img = blend('#7d76d8', '#f2a3b8', 0.45 + 0.25 * n + 0.25 * rip ** 4)
        glint = (rip > 0.93) & (np.sin(2 * math.pi * (xx * 7 + n2 * 0.6)) > 0.55)
        img = np.where(glint[..., None], hexrgb('#ffe2c0'), img)
    elif k == 'lavender':
        rows = np.sin(2 * math.pi * (xx * 4)) * 0.5 + 0.5
        img = blend('#7d62c8', '#b394ec', rows ** 1.5 * 0.85 + 0.1 * n)
        stems = (rows < 0.18)
        img = np.where(stems[..., None], img * 0.55 + hexrgb('#5f9a5a') * 0.45, img)
    elif k == 'grass':
        img = blend('#2f7d72', '#46a084', 0.5 + 0.35 * n)
        img = dots(_seed(w.id) + 3, 16, 0.012, '#ffe58a', img)
    elif k == 'candy':
        img = blend('#ffc2dc', '#ffe3ef', 0.5 + 0.35 * n)
        rng = np.random.default_rng(5)
        for color in ('#7ee0d0', '#9b7cff', '#ffd36b', '#ff6f8a'):
            img = dots(int(rng.integers(1, 9999)), 7, 0.009, color, img)
    elif k == 'snow':
        img = blend('#d6e6fa', '#ffffff', 0.6 + 0.3 * n)
        img = dots(_seed(w.id) + 5, 10, 0.006, '#bfe6ff', img)
    elif k == 'sand':
        dunes = np.sin(2 * math.pi * (yy * 4 + xx * 1 + n * 0.2)) * 0.5 + 0.5
        img = blend('#eea27a', '#f8c99a', 0.35 + 0.4 * dunes + 0.15 * n)
    else:  # nightgrass
        img = blend('#23305e', '#2f4a72', 0.5 + 0.35 * n)
        img = dots(_seed(w.id) + 9, 14, 0.008, '#ffe36b', img)
    # Calm: pull a third of the way to the mean colour.
    img = img * 0.67 + img.reshape(-1, 3).mean(0) * 0.33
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


def _ridge(width: int, seed: int, base: float, amp: float, rough: float = 0.42, freq: int = 2) -> np.ndarray:
    """Smooth rolling silhouette (top y per column)."""
    rng = np.random.default_rng(seed)
    x = np.arange(width) / width
    y = np.zeros(width)
    a, f = amp, freq
    for _ in range(4):
        y += a * np.sin(2 * math.pi * (f * x + rng.uniform(0, 1))) * rng.uniform(0.7, 1.0)
        a *= rough
        f *= 2
    return base - y


def _bumps(width: int, seed: int, base: float, count: int, h: tuple[float, float], w: tuple[float, float]) -> np.ndarray:
    """Round hills (sum of smooth bumps), for candy hills and dunes."""
    rng = np.random.default_rng(seed)
    xs = np.arange(width, dtype=float)
    top = np.full(width, base)
    for _ in range(count):
        cx = rng.uniform(-100, width + 100)
        hh = rng.uniform(*h)
        ww = rng.uniform(*w)
        top = np.minimum(top, base - hh * np.exp(-((xs - cx) / ww) ** 2))
    return top


def _pines(width: int, seed: int, base: float, amp: float, size: tuple[float, float]) -> np.ndarray:
    """Jagged pine-forest silhouette: overlapping triangles on a soft ridge."""
    rng = np.random.default_rng(seed)
    xs = np.arange(width, dtype=float)
    ground = _ridge(width, seed, base, amp, 0.4, 1)
    top = ground.copy()
    x = -40.0
    while x < width + 40:
        hgt = rng.uniform(*size)
        half = hgt * 0.32
        g = ground[int(np.clip(x, 0, width - 1))]
        tri = g - hgt + np.abs(xs - x) / half * hgt
        top = np.minimum(top, np.where(np.abs(xs - x) < half, tri, np.inf))
        x += rng.uniform(half * 0.7, half * 1.4)
    return top


def _smooth(v: np.ndarray, k: float) -> np.ndarray:
    return np.clip(v, 0, 1) ** k * (3 - 2 * np.clip(v, 0, 1)) if k == 1 else np.clip(v, 0, 1) ** k


class _Painter:
    """Float RGB canvas with silhouette layers, haze and rim light."""

    def __init__(self, w: WorldSpec, cfg: dict):
        self.w, self.cfg = w, cfg
        W, H, Y = BACKDROP_W, BACKDROP_H, HORIZON_Y
        self.W, self.H, self.Y = W, H, Y
        zen, mid, hor = (hexrgb(c) for c in w.sky)
        r = np.arange(H, dtype=float)[:, None] / Y
        t1 = np.clip(r / 0.58, 0, 1) ** 1.1
        t2 = np.clip((r - 0.58) / 0.42, 0, 1) ** 1.3
        sky = zen * (1 - t1[..., None]) + mid * t1[..., None]
        sky = sky * (1 - t2[..., None]) + hor * t2[..., None]
        self.rgb = np.broadcast_to(sky, (H, W, 3)).copy()
        sx, sy, sr, sc = cfg['sun']
        self.sun = (sx * W, sy, sr, hexrgb(sc))
        yy, xx = np.mgrid[0:H, 0:W].astype(float)
        self.yy, self.xx = yy, xx
        d = np.sqrt((xx - self.sun[0]) ** 2 + ((yy - sy) * 1.15) ** 2)
        self.sun_d = d
        # Big soft glow + warm horizon bloom.
        glow = np.exp(-(d / (sr * 5.5)) ** 2) * 0.55 + np.exp(-(d / (sr * 2.2)) ** 2) * 0.35
        self.add(glow, self.sun[3])

    def add(self, amount: np.ndarray, color: np.ndarray) -> None:
        a = np.clip(amount, 0, 1)[..., None]
        self.rgb = self.rgb * (1 - a) + color * a

    def disc(self) -> None:
        sx, sy, sr, sc = self.sun
        if self.w.sun == 'moon':
            m = np.clip((sr - self.sun_d) / 1.5, 0, 1)
            self.add(m, hexrgb('#fffaf0'))
            # Soft crater shading.
            for ox, oy, rr in ((-0.3, -0.2, 0.22), (0.25, 0.15, 0.16), (0.05, 0.4, 0.12)):
                dd = np.sqrt((self.xx - sx - ox * sr) ** 2 + (self.yy - sy - oy * sr) ** 2)
                self.add(np.clip((rr * sr - dd) / 1.5, 0, 1) * 0.12 * m, hexrgb('#c9c0e8'))
        else:
            m = np.clip((sr - self.sun_d) / 1.5, 0, 1)
            self.add(m, hexrgb('#fff8e0'))

    def rays(self, count: int = 11, strength: float = 0.09) -> None:
        sx, sy, sr, sc = self.sun
        ang = np.arctan2(self.yy - sy, self.xx - sx)
        wav = np.cos(ang * count) * 0.5 + 0.5
        fall = np.exp(-(self.sun_d / (sr * 9)) ** 1.5) * (self.yy < self.Y)
        self.add(np.clip(wav - 0.55, 0, 1) * 2.2 * fall * strength, hexrgb('#fff4dc'))

    def stars(self, rng, count: int, top: float = 0.0, bottom: float = 0.7) -> None:
        img = Image.new('L', (self.W, self.H))
        d = ImageDraw.Draw(img)
        for _ in range(count):
            x, y = rng.uniform(0, self.W), rng.uniform(top * self.Y, bottom * self.Y)
            r = rng.choice([0.9, 1.3, 1.8, 2.6], p=[0.45, 0.3, 0.17, 0.08])
            d.ellipse([x - r, y - r, x + r, y + r], fill=int(rng.uniform(140, 255)))
            if r > 2.2:
                d.line([x - 7, y, x + 7, y], fill=120, width=1)
                d.line([x, y - 7, x, y + 7], fill=120, width=1)
        a = np.array(img.filter(ImageFilter.GaussianBlur(0.6))).astype(float) / 255
        self.add(a, hexrgb('#ffffff'))

    def clouds(self, rng, count: int, y_range, lit: str, shade: str, alpha: float = 0.9, scale: float = 1.0) -> None:
        """Long painterly cloud banks lit from below by the sun."""
        layer_lit = Image.new('L', (self.W, self.H))
        layer_body = Image.new('L', (self.W, self.H))
        dl, db = ImageDraw.Draw(layer_lit), ImageDraw.Draw(layer_body)
        for _ in range(count):
            cx = rng.uniform(-80, self.W + 80)
            cy = rng.uniform(*y_range)
            w = rng.uniform(220, 460) * scale
            h = w * rng.uniform(0.10, 0.16)
            for k in range(6):
                ox = rng.uniform(-w * 0.45, w * 0.45)
                rw = w * rng.uniform(0.18, 0.32)
                rh = h * rng.uniform(0.8, 1.6) * (1 - abs(ox) / w)
                db.ellipse([cx + ox - rw, cy - rh, cx + ox + rw, cy + rh * 0.5], fill=255)
                dl.ellipse([cx + ox - rw * 0.9, cy - rh * 0.1, cx + ox + rw * 0.9, cy + rh * 0.55], fill=255)
            db.rounded_rectangle([cx - w / 2, cy - h * 0.2, cx + w / 2, cy + h * 0.5], radius=h * 0.35, fill=255)
        body = np.array(layer_body.filter(ImageFilter.GaussianBlur(2.2))).astype(float) / 255
        litm = np.array(layer_lit.filter(ImageFilter.GaussianBlur(3.0))).astype(float) / 255
        self.add(body * alpha, hexrgb(shade))
        self.add(body * litm * alpha * 0.9, hexrgb(lit))

    def layer(self, top: np.ndarray, color: str, haze: float = 0.0, rim: float = 0.35, depth_dark: float = 0.12, bottom: float | None = None) -> None:
        """Fill below [top] with [color]: a vertical shade, haze toward the
        horizon colour and a warm rim light on the crest near the sun."""
        top2 = top[None, :]
        mask = np.clip(self.yy - top2 + 0.5, 0, 1)
        if bottom is not None:
            mask = mask * (self.yy < bottom)
        c = hexrgb(color)
        depth = np.clip((self.yy - top2) / 340.0, 0, 1)
        col = c[None, None, :] * (1 - depth_dark * depth[..., None])
        hz = hexrgb(self.w.sky[2])
        col = col * (1 - haze) + hz * haze
        sx = self.sun[0]
        near_sun = np.exp(-((self.xx - sx) / (self.W * 0.55)) ** 2)
        rimm = np.exp(-np.clip(self.yy - top2, 0, None) / 4.0) * (self.yy >= top2) * near_sun * rim
        col = col * (1 - rimm[..., None]) + self.sun[3] * rimm[..., None]
        self.rgb = self.rgb * (1 - mask[..., None]) + col * mask[..., None]

    def water(self, top: float, deep: str, light: str, sparkle: float = 0.9) -> None:
        """Calm water from [top] down: mirrored sky tint and a sun streak."""
        Y0 = int(top)
        H = self.H
        t = np.clip((self.yy[Y0:] - Y0) / (H - Y0), 0, 1)
        base = hexrgb(light) * (1 - t[..., None]) + hexrgb(deep) * t[..., None]
        sx, sy, sr, sc = self.sun
        streak = np.exp(-((self.xx[Y0:] - sx) / (sr * (1.0 + 1.2 * t))) ** 2)
        band = (np.sin((self.yy[Y0:] - Y0) * (0.35 - 0.2 * t) * 1.0) > 0.25).astype(float)
        rng = np.random.default_rng(3)
        jitter = rng.uniform(0.5, 1.0, (H - Y0, 1))
        refl = streak * band * jitter * sparkle * (1 - t * 0.6)
        col = base * (1 - refl[..., None]) + hexrgb('#fff2d0') * refl[..., None]
        # Soft horizontal ripple lines.
        rip = (np.sin((self.yy[Y0:] - Y0) ** 1.12 * 0.55 + self.xx[Y0:] * 0.004) > 0.96) * 0.18 * (t > 0.05)
        col = col * (1 - rip[..., None]) + hexrgb(light) * rip[..., None]
        self.rgb[Y0:] = col

    def poly(self, pts, color: str, alpha: float = 1.0, blur: float = 0.7) -> None:
        img = Image.new('L', (self.W, self.H))
        ImageDraw.Draw(img).polygon(pts, fill=255)
        a = np.array(img.filter(ImageFilter.GaussianBlur(blur))).astype(float) / 255
        self.add(a * alpha, hexrgb(color))

    def ellipse(self, box, color: str, alpha: float = 1.0, blur: float = 0.7) -> None:
        img = Image.new('L', (self.W, self.H))
        ImageDraw.Draw(img).ellipse(box, fill=255)
        a = np.array(img.filter(ImageFilter.GaussianBlur(blur))).astype(float) / 255
        self.add(a * alpha, hexrgb(color))

    def glow_dots(self, rng, count: int, y_range, color: str, r=(2.0, 4.0)) -> None:
        img = Image.new('L', (self.W, self.H))
        d = ImageDraw.Draw(img)
        for _ in range(count):
            x, y = rng.uniform(0, self.W), rng.uniform(*y_range)
            rr = rng.uniform(*r)
            d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=255)
        core = np.array(img.filter(ImageFilter.GaussianBlur(0.8))).astype(float) / 255
        halo = np.array(img.filter(ImageFilter.GaussianBlur(7))).astype(float) / 255
        self.add(halo * 0.9, hexrgb(color))
        self.add(core, hexrgb('#fffbe0'))

    def grass(self, rng, color: str, left: bool = True, right: bool = True, height: float = 230) -> None:
        """Dark foreground plant silhouettes in the bottom corners (seen on
        the Home screen only; the game covers below the horizon)."""
        img = Image.new('L', (self.W, self.H))
        d = ImageDraw.Draw(img)
        for side in ([0] if left else []) + ([1] if right else []):
            for _ in range(46):
                bx = rng.uniform(-30, 330) if side == 0 else rng.uniform(self.W - 330, self.W + 30)
                h = rng.uniform(0.35, 1.0) * height * (1.2 - abs((bx if side == 0 else self.W - bx)) / 420)
                lean = rng.uniform(-40, 40) + (25 if side == 0 else -25)
                w = rng.uniform(6, 13)
                d.polygon([(bx - w, self.H), (bx + w, self.H), (bx + lean, self.H - max(20, h))], fill=255)
            for _ in range(7):
                cx = rng.uniform(-60, 220) if side == 0 else rng.uniform(self.W - 220, self.W + 60)
                rr = rng.uniform(50, 95)
                d.ellipse([cx - rr, self.H - rr * 0.9, cx + rr, self.H + rr], fill=255)
        a = np.array(img.filter(ImageFilter.GaussianBlur(1.0))).astype(float) / 255
        self.add(a, hexrgb(color))

    def image(self) -> Image.Image:
        return Image.fromarray(np.clip(self.rgb, 0, 255).astype(np.uint8), 'RGB')


# Per world: sun (x fraction, y px, radius px, colour).
BACKDROPS: dict[str, dict] = {
    'bay': {'sun': (0.5, HORIZON_Y - 70, 92, '#ffe0a0')},
    'valley': {'sun': (0.64, HORIZON_Y - 190, 70, '#ffd0a0')},
    'forest': {'sun': (0.26, HORIZON_Y - 640, 58, '#e8d8ff')},
    'candy': {'sun': (0.72, HORIZON_Y - 470, 72, '#fff4d8')},
    'frost': {'sun': (0.3, HORIZON_Y - 150, 64, '#fff0d0')},
    'dunes': {'sun': (0.5, HORIZON_Y - 120, 128, '#ffe8a0')},
    'starry': {'sun': (0.73, HORIZON_Y - 640, 70, '#c9c0ff')},
}


def backdrop(w: WorldSpec) -> Image.Image:
    rng = np.random.default_rng(_seed(w.id))
    p = _Painter(w, BACKDROPS[w.id])
    W, H, Y = p.W, p.H, p.Y
    xs = np.arange(W, dtype=float)

    if w.id == 'bay':
        p.rays(12, 0.10)
        p.clouds(rng, 6, (Y * 0.15, Y * 0.62), '#ffd2a8', '#c58ab8', 0.85)
        p.disc()
        # Headlands left (with lighthouse) and right, sea in between.
        left = np.where(xs < 420, Y - 210 + (xs / 420) ** 1.6 * 230 - 30 * np.sin(xs / 60), np.inf)
        right = np.where(xs > 760, Y - 120 + ((W - xs) / 320) ** 1.5 * 140 - 18 * np.sin(xs / 45), np.inf)
        p.layer(np.minimum(left, H + 10), '#9a6ab0', haze=0.2, rim=0.45)
        p.layer(np.minimum(right, H + 10), '#b07ab8', haze=0.3, rim=0.45)
        lx = 150
        ty = Y - 230
        p.poly([(lx - 26, ty), (lx + 26, ty), (lx + 18, ty - 150), (lx - 18, ty - 150)], '#fff0f0', 0.95)
        for k in range(3):
            y0 = ty - 20 - k * 45
            p.poly([(lx - 25, y0), (lx + 25, y0), (lx + 24, y0 - 18), (lx - 24, y0 - 18)], '#ff7a8a')
        p.poly([(lx - 22, ty - 150), (lx + 22, ty - 150), (lx, ty - 190)], '#ff6b7a')
        p.ellipse([lx - 12, ty - 170, lx + 12, ty - 146], '#fff6c0', 1.0, 1.2)
        p.add(np.exp(-(np.sqrt((p.xx - lx) ** 2 + (p.yy - ty + 158) ** 2) / 70) ** 2) * 0.5, hexrgb('#fff2b0'))
        p.water(Y - 40, '#4a3f9e', '#f2a0a8')
        # Boat silhouette on the sea.
        bx, by = W * 0.68, Y + 30
        p.poly([(bx - 50, by), (bx + 50, by), (bx + 36, by + 18), (bx - 36, by + 18)], '#5a4090')
        p.poly([(bx, by - 2), (bx, by - 90), (bx + 40, by - 8)], '#fff4f0')
        p.poly([(bx - 4, by - 2), (bx - 4, by - 70), (bx - 34, by - 8)], '#ffe0e0')
        p.grass(rng, '#3b2a6e')
    elif w.id == 'valley':
        p.rays(10, 0.08)
        p.clouds(rng, 7, (Y * 0.12, Y * 0.6), '#ffd0b8', '#9a78c8', 0.85)
        p.disc()
        p.layer(_ridge(W, 11, Y - 300, 70), '#c79ad8', haze=0.35, rim=0.5)
        p.layer(_ridge(W, 12, Y - 200, 60), '#a97ad0', haze=0.2, rim=0.45)
        mx, my = W * 0.24, float(_ridge(W, 12, Y - 200, 60)[int(W * 0.24)]) + 6
        p.poly([(mx - 30, my), (mx + 30, my), (mx + 18, my - 120), (mx - 18, my - 120)], '#8a62b8')
        p.poly([(mx - 24, my - 120), (mx + 24, my - 120), (mx, my - 150)], '#7a52a8')
        for k in range(4):
            a = math.radians(30 + 90 * k)
            p.poly([(mx, my - 124), (mx + math.cos(a) * 90, my - 124 - math.sin(a) * 90), (mx + math.cos(a + 0.25) * 90, my - 124 - math.sin(a + 0.25) * 90)], '#7a52a8')
        p.layer(_ridge(W, 13, Y - 100, 46), '#8a5ec4', haze=0.08, rim=0.4)
        p.layer(_ridge(W, 14, Y - 30, 26), '#7650b4', haze=0.0, rim=0.35)
        # Lavender field rows converging to the horizon.
        t = np.clip((p.yy - (Y - 20)) / (H - Y + 20), 0, 1)
        rows = np.sin((p.xx - W / 2) / (14 + 90 * t) ) * 0.5 + 0.5
        field = (p.yy > Y - 20)
        col = hexrgb('#7a52c0') * (1 - rows[..., None] * 0.35) + hexrgb('#b394ec') * (rows[..., None] * 0.35)
        p.rgb = np.where(field[..., None], col * (0.85 + 0.15 * (1 - t[..., None])), p.rgb)
        path = np.abs(p.xx - (W * 0.5 + 120 * np.sin(t * 3.2))) < (6 + 90 * t)
        p.rgb = np.where((path & field)[..., None], hexrgb('#f2c6c0') * (0.9 + 0.1 * t[..., None]), p.rgb)
        p.grass(rng, '#3a2a78')
    elif w.id == 'forest':
        p.stars(rng, 140, 0.0, 0.55)
        p.disc()
        p.clouds(rng, 4, (Y * 0.35, Y * 0.65), '#e8b8d8', '#5a5ab0', 0.75)
        p.layer(_pines(W, 21, Y - 260, 40, (120, 220)), '#7a7ec8', haze=0.35, rim=0.25)
        p.layer(_pines(W, 22, Y - 150, 34, (140, 260)), '#5a5fae', haze=0.15, rim=0.2)
        p.layer(_pines(W, 23, Y - 40, 24, (170, 320)), '#3f4590', haze=0.0, rim=0.18)
        p.glow_dots(rng, 34, (Y - 300, Y + 80), '#ffe58a')
        p.water(Y - 10, '#232a6e', '#5a5fae', sparkle=0.35)
        p.grass(rng, '#1c1f4e')
    elif w.id == 'candy':
        p.rays(9, 0.07)
        p.clouds(rng, 9, (Y * 0.1, Y * 0.66), '#ffffff', '#ffd6ea', 0.95, 1.2)
        p.disc()
        p.layer(_bumps(W, 31, Y - 140, 9, (120, 260), (90, 170)), '#ffc6e0', haze=0.25, rim=0.35)
        for k in range(5):
            lx = rng.uniform(60, W - 60)
            ly = float(_bumps(W, 31, Y - 140, 9, (120, 260), (90, 170))[int(lx)]) + 40
            p.poly([(lx - 3, ly), (lx + 3, ly), (lx + 3, ly - 80), (lx - 3, ly - 80)], '#fff4fa')
            p.ellipse([lx - 26, ly - 128, lx + 26, ly - 76], ['#ff6fb5', '#7ee0d0', '#ffd36b', '#9b7cff', '#ff8a6a'][k])
        p.layer(_bumps(W, 32, Y - 50, 10, (80, 190), (80, 150)), '#ff9fca', haze=0.08, rim=0.3)
        p.layer(_bumps(W, 33, Y + 10, 8, (40, 110), (90, 160)), '#f77fb5', haze=0.0, rim=0.3)
        t = np.clip((p.yy - Y) / (H - Y), 0, 1)
        stripe = (np.sin((p.xx - W / 2) / (10 + 60 * t) + t * 9) > 0.55) & (p.yy > Y + 20)
        p.rgb = np.where(stripe[..., None], p.rgb * 0.85 + hexrgb('#ffffff') * 0.15, p.rgb)
        p.grass(rng, '#b04a8a')
    elif w.id == 'frost':
        p.stars(rng, 60, 0.0, 0.35)
        # Aurora ribbons.
        for k, (c, y0, amp) in enumerate((('#7affc8', Y * 0.22, 60), ('#7ad8ff', Y * 0.30, 50), ('#c08aff', Y * 0.16, 40))):
            cy = y0 + amp * np.sin(p.xx / (180 + 40 * k) + k)
            band = np.exp(-((p.yy - cy) / (26 + 10 * k)) ** 2) * (0.35 + 0.25 * np.sin(p.xx / 37 + k) ** 2)
            p.add(band * 0.55, hexrgb(c))
        p.disc()
        p.layer(_ridge(W, 41, Y - 360, 150, 0.45, 2), '#c9dcf6', haze=0.25, rim=0.5)
        top = _ridge(W, 41, Y - 360, 150, 0.45, 2)
        snowcap = (p.yy < np.percentile(top, 50) + 30 * np.sin(p.xx / 40)) & (p.yy >= top[None, :])
        p.rgb = np.where(snowcap[..., None], p.rgb * 0.3 + hexrgb('#ffffff') * 0.7, p.rgb)
        p.layer(_ridge(W, 42, Y - 190, 90, 0.45, 2), '#9cb8e8', haze=0.12, rim=0.4)
        p.layer(_pines(W, 43, Y - 30, 14, (60, 120)), '#6f8fd0', haze=0.0, rim=0.25)
        p.water(Y - 10, '#5a78c8', '#cfe2ff', sparkle=0.55)
        p.grass(rng, '#2c3a7a')
    elif w.id == 'dunes':
        p.rays(14, 0.10)
        p.clouds(rng, 5, (Y * 0.15, Y * 0.55), '#ffd8a8', '#c68aa8', 0.8)
        p.disc()
        mesas = np.full(W, float(H + 10))
        for _ in range(5):
            cx = rng.uniform(0, W)
            ww = rng.uniform(70, 170)
            hh = rng.uniform(120, 260)
            m = np.abs(xs - cx) < ww
            mesas = np.where(m, np.minimum(mesas, Y - 60 - hh + (np.abs(xs - cx) / ww) ** 8 * hh), mesas)
        p.layer(mesas, '#d9849a', haze=0.3, rim=0.5)
        p.layer(_bumps(W, 51, Y - 40, 7, (40, 130), (160, 300)), '#f2a072', haze=0.12, rim=0.55)
        p.layer(_bumps(W, 52, Y + 60, 6, (40, 140), (200, 340)), '#e88a5a', haze=0.0, rim=0.5)
        p.layer(_bumps(W, 53, Y + 190, 5, (40, 120), (200, 360)), '#d9744a', haze=0.0, rim=0.45)
        p.grass(rng, '#6a2f4a', height=200)
    else:  # starry
        p.stars(rng, 420, 0.0, 0.85)
        band = np.exp(-((p.yy - (0.35 * Y + (p.xx - W / 2) * 0.35)) / 90) ** 2) * 0.25
        p.add(band, hexrgb('#8a7ae6'))
        p.disc()
        p.layer(_ridge(W, 61, Y - 220, 60), '#2e2a6e', haze=0.15, rim=0.25)
        hill = _ridge(W, 62, Y - 120, 40)
        p.layer(hill, '#221f58', haze=0.05, rim=0.2)
        # Village: little houses with lit windows on the near hill.
        for k in range(8):
            hx = rng.uniform(80, W - 80)
            hy = float(hill[int(hx)]) + 20
            hw, hh = rng.uniform(34, 56), rng.uniform(30, 48)
            p.poly([(hx - hw / 2, hy), (hx + hw / 2, hy), (hx + hw / 2, hy - hh), (hx, hy - hh - hw * 0.5), (hx - hw / 2, hy - hh)], '#1a174a')
            p.ellipse([hx - 6, hy - hh * 0.7, hx + 6, hy - hh * 0.7 + 10], '#ffd36b', 1.0, 0.8)
            p.add(np.exp(-(np.sqrt((p.xx - hx) ** 2 + (p.yy - hy + hh * 0.6) ** 2) / 30) ** 2) * 0.35, hexrgb('#ffcf6a'))
        p.water(Y - 10, '#0d0b33', '#2e2a6e', sparkle=0.6)
        p.glow_dots(rng, 14, (Y + 10, Y + 120), '#ffd36b', (2.0, 3.5))
        p.grass(rng, '#0b0a26')

    img = p.image().convert('RGBA')
    # Horizon haze band to merge with the game's mist.
    haze = Image.new('RGBA', (W, H))
    hd = ImageDraw.Draw(haze)
    mc = tuple(int(c) for c in hexrgb(w.mist))
    for k in range(60):
        a = int(70 * math.exp(-((k - 30) / 16.0) ** 2))
        hd.line([0, Y - 60 + k * 2, W, Y - 60 + k * 2], fill=mc + (a,), width=2)
    img.alpha_composite(haze)
    return img.convert('RGB')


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
    return w.lamp[2]


def _lamp_head(w: WorldSpec) -> list[float]:
    """Lamp light position (x, y) in world units from the pole's base."""
    return {'classic': [0.45, 3.15], 'orb': [0.0, 3.65], 'bar': [0.0, 3.35], 'torch': [0.0, 3.75]}[w.lamp[0]]
