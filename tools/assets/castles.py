"""Themed finish castles, one per world, in three tower layouts each.

Each castle is modelled with render3d primitives (keep, gatehouse, towers,
roofs, crenellations, windows, banners) and rendered head-on from the chase
camera. The doorway is modelled with a marker material, found in the render
and cut out, so the game can layer interior glow -> swinging doors ->
runners -> facade exactly as with the old castle.

Per world atlas ``atlases/castle_<id>.png`` holds:
  castle_<id>_facade_t2 / _t3 / _t4   facade with 2, 3 or 4 towers
  castle_<id>_interior                 doorway glow (portal-sized)
  castle_<id>_door_left / _right       door leaves (portal-sized)
  castle_<id>_flag                     white waving flag (tinted at runtime)
The portal rectangle (fractions of the facade cell) goes to the world
metadata as ``castle.portal``.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import render3d as R
from render3d import Mat, Scene, rgb

CELL_W, CELL_H = 512, 600
CELL = CELL_W
PPU = 44.0
PITCH = 12.0
ANCHOR = (0.5, (0.86 * 512 + 88) / 600)
MARK = (1.0, 0.0, 1.0)


@dataclass(frozen=True)
class Theme:
    wall: str
    wall_dark: str
    roof: str
    trim: str
    door: str
    door_trim: str
    glow: str  # interior light
    window: str
    roof_kind: str = 'cone'  # cone | dome | flat | spire
    base: str | None = None  # cloud / rock plinth colour
    emissive_trim: bool = False
    banner: str = '#d8262e'


THEMES: dict[str, Theme] = {
    'city': Theme('#8a5ad8', '#6a3fb8', '#f2b928', '#ffd75a', '#6a2fc0', '#f2ba22', '#ffcf6a', '#ffe9a0', 'cone', banner='#f2b928'),
    'snow': Theme('#cfeaff', '#9ccbf0', '#f6fbff', '#7fd0ff', '#3a7fc8', '#e8f6ff', '#bff0ff', '#8fe0ff', 'spire', banner='#3aa0ff'),
    'desert': Theme('#e6b878', '#c9965a', '#d8703a', '#fff0c8', '#8a4a22', '#f2c45a', '#ffcf6a', '#5a3218', 'dome', banner='#e05a2a'),
    'tropical': Theme('#a8a890', '#86866e', '#d9b25a', '#6b4a2b', '#6b4a2b', '#d9b25a', '#ffd88a', '#3a2a18', 'cone', base='#7a5a3a', banner='#18b8a0'),
    'sky': Theme('#f6f4ff', '#d8d4f0', '#4f86ff', '#ffd75a', '#4f6fe0', '#ffd75a', '#fff3b0', '#9fd8ff', 'cone', base='#ffffff', banner='#7a5cff'),
    'royal': Theme('#ece4d2', '#c9bfa8', '#2f5fd8', '#f2c230', '#2f4fb8', '#f2c230', '#ffd88a', '#2b2340', 'cone', banner='#2f5fd8'),
    'neon': Theme('#2d2352', '#1c1638', '#25e8ff', '#ff4fc0', '#1a1240', '#25e8ff', '#c06bff', '#ff7ae0', 'spire', emissive_trim=True, banner='#ff4fc0'),
    'lava': Theme('#4a3c44', '#2e252c', '#9a2a1e', '#ff7a1a', '#2a1a16', '#ff7a1a', '#ff8a2a', '#ff9a3a', 'flat', base='#2a2026', emissive_trim=True, banner='#ff5a1a'),
}


def _bricks(color: str, rows: float = 9, cols: float = 6):
    c = np.array(rgb(color))

    def tex(u, v):
        line = ((v * rows) % 1.0 < 0.08) | (((u * cols + 0.5 * np.floor(v * rows)) % 1.0) < 0.05)
        return np.where(line[..., None], c * 0.82, c)

    return tex


def _crenels(s: Scene, x0: float, x1: float, y: float, z: float, depth: float, m: Mat) -> None:
    n = max(2, int((x1 - x0) / 0.62))
    w = (x1 - x0) / (2 * n - 1)
    for k in range(n):
        cx = x0 + w * (2 * k + 0.5)
        s.box((cx, y + 0.22, z), (w, 0.44, depth), m)


def _tower(s: Scene, th: Theme, x: float, z: float, h: float, r: float, wall: Mat, roof: Mat, trim: Mat) -> None:
    s.cylinder((x, 0, z), h, r, r * 0.94, wall, segs=22)
    s.cylinder((x, h, z), 0.28, r * 1.14, r * 1.14, wall, segs=22)
    s.cylinder((x, h + 0.26, z), 0.06, r * 1.16, r * 1.16, trim, segs=22)
    top = h + 0.32
    if th.roof_kind == 'cone':
        s.cone((x, top, z), r * 2.3, r * 1.25, roof, segs=22)
        flag_y = top + r * 2.3
    elif th.roof_kind == 'spire':
        s.cone((x, top, z), r * 3.2, r * 1.0, roof, segs=18)
        flag_y = top + r * 3.2
    elif th.roof_kind == 'dome':
        s.ellipsoid((x, top + 0.05, z), (r * 1.08, r * 1.15, r * 1.08), roof)
        s.cone((x, top + r * 1.1, z), 0.5, 0.12, trim, segs=10)
        flag_y = top + r * 1.1 + 0.5
    else:  # flat, crenellated
        for k in range(8):
            a = 2 * math.pi * k / 8
            s.box((x + math.cos(a) * r * 0.98, top + 0.22, z + math.sin(a) * r * 0.98), (0.34, 0.44, 0.34), wall)
        s.cone((x, top, z), r * 1.4, r * 0.55, roof, segs=12)
        flag_y = top + r * 1.4
    s.capsule((x, flag_y - 0.1, z), (x, flag_y + 0.55, z), 0.035, Mat(rgb('#d8d8e0'), spec=0.5))
    s.quad((x, flag_y + 0.55, z), (x + 0.6, flag_y + 0.45, z), (x + 0.6, flag_y + 0.2, z), (x, flag_y + 0.26, z), Mat(rgb(th.banner), emissive=0.15))
    # Arrow-slit windows.
    win = Mat(rgb(th.window), emissive=0.8 if th.emissive_trim else 0.25)
    for wy in (h * 0.45, h * 0.72):
        s.box((x, wy, z - r * 0.93), (0.22, 0.55, 0.08), win)


def castle_scene(world: str, towers: int) -> Scene:
    th = THEMES[world]
    s = Scene()
    wall = Mat(rgb(th.wall), tex=_bricks(th.wall), noise=0.04, spec=0.15)
    wall_side = Mat(rgb(th.wall_dark), tex=_bricks(th.wall_dark), noise=0.04, spec=0.12)
    roof = Mat(rgb(th.roof), spec=0.4, noise=0.05, emissive=0.35 if th.emissive_trim else 0.0)
    trim = Mat(rgb(th.trim), spec=0.6, emissive=0.7 if th.emissive_trim else 0.05)
    if th.base:
        if world == 'sky':
            for k in range(9):
                x = -4.4 + k * 1.1
                s.sphere((x, -0.15, -0.6 + 0.4 * math.sin(k)), 0.9 + 0.25 * math.cos(k * 1.7), Mat(rgb(th.base), spec=0.1))
        else:
            s.box((0, -0.05, 0.2), (11.4, 0.5, 4.6), Mat(rgb(th.base), noise=0.08))
    # Keep (back wall) with crenellations and windows.
    keep_h = 4.6
    s.box((0, keep_h / 2, 1.2), (7.0, keep_h, 2.6), wall, wall_side, Mat(rgb(th.wall_dark)))
    _crenels(s, -3.5, 3.5, keep_h, -0.1 + 0.0, 0.4, wall)
    s.box((0, keep_h + 0.02, -0.08), (7.0, 0.06, 0.42), trim)
    win = Mat(rgb(th.window), emissive=0.85 if th.emissive_trim else 0.3)
    for wx in (-2.3, -1.4, 1.4, 2.3):
        s.box((wx, 3.2, -0.12), (0.42, 0.7, 0.06), win)
    # Gatehouse with the doorway.
    gh_w, gh_h, gz = 3.4, 3.6, -1.2
    s.box((0, gh_h / 2, gz), (gh_w, gh_h, 1.6), wall, wall_side, Mat(rgb(th.wall_dark)))
    _crenels(s, -gh_w / 2, gh_w / 2, gh_h, gz - 0.6, 0.4, wall)
    s.box((0, gh_h + 0.02, gz - 0.62), (gh_w, 0.06, 0.42), trim)
    front = gz - 0.8
    # Doorway (marker): rounded arch made of a box and an ellipse cap.
    dw, dh = 1.5, 2.25
    mark = Mat(MARK, emissive=1.0, spec=0.0)
    s.box((0, dh / 2 - 0.01, front - 0.02), (dw, dh, 0.04), mark)
    s.ellipsoid((0, dh, front - 0.02), (dw / 2, dw * 0.42, 0.02), mark)
    # Arch trim (door-trim colour, never close to the magenta marker).
    arch = Mat(rgb(th.door_trim), spec=0.6, emissive=0.6 if th.emissive_trim else 0.05)
    pts = [(math.cos(a) * (dw / 2 + 0.1), dh + math.sin(a) * (dw * 0.42 + 0.1)) for a in np.linspace(0, math.pi, 9)]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        s.capsule((x0, y0, front - 0.06), (x1, y1, front - 0.06), 0.085, arch)
    for sx in (-1, 1):
        s.capsule((sx * (dw / 2 + 0.1), 0, front - 0.06), (sx * (dw / 2 + 0.1), dh, front - 0.06), 0.085, arch)
    # Banners either side of the door.
    ban = Mat(rgb(th.banner), emissive=0.2 if th.emissive_trim else 0.05, spec=0.1)
    for sx in (-1, 1):
        x = sx * 1.25
        s.quad((x - 0.26, 3.2, front - 0.05), (x + 0.26, 3.2, front - 0.05), (x + 0.26, 1.7, front - 0.05), (x - 0.26, 1.7, front - 0.05), ban)
        s.mesh(np.array([(x - 0.26, 1.7, front - 0.05), (x + 0.26, 1.7, front - 0.05), (x, 1.42, front - 0.05)]), [(0, 1, 2)], ban, two_sided=True)
        s.capsule((x - 0.32, 3.22, front - 0.07), (x + 0.32, 3.22, front - 0.07), 0.04, trim)
    # Towers.
    _tower(s, th, -4.0, 0.2, 5.6, 1.0, wall, roof, trim)
    _tower(s, th, 4.0, 0.2, 5.6, 1.0, wall, roof, trim)
    if towers >= 3:
        _tower(s, th, 0.0, 1.9, 6.4, 1.05, wall, roof, trim)
    if towers >= 4:
        _tower(s, th, -2.1, 1.7, 5.6, 0.75, wall, roof, trim)
        _tower(s, th, 2.1, 1.7, 5.6, 0.75, wall, roof, trim)
    return s


def _render(world: str, towers: int) -> Image.Image:
    cam = R.Camera(pitch_deg=PITCH, yaw_deg=0.0, ppu=PPU, size=(CELL_W, CELL_H), anchor=ANCHOR, ss=3)
    img = R.render(castle_scene(world, towers), cam)
    assert img.getbbox() is not None
    a = np.array(img.getchannel('A'))
    assert a[0, :].max() == 0 and a[-1, :].max() == 0 and a[:, 0].max() == 0 and a[:, -1].max() == 0, f'castle {world} t{towers} clipped'
    return img


def _portal_mask(img: Image.Image) -> np.ndarray:
    arr = np.array(img).astype(np.int32)
    mag = (arr[..., 0] > 200) & (arr[..., 1] < 90) & (arr[..., 2] > 200) & (arr[..., 3] > 0)
    from scipy import ndimage

    # Keep only the doorway (largest blob): themes with magenta trim (neon)
    # must not leak into the mask.
    labels, n = ndimage.label(mag)
    if n > 1:
        sizes = ndimage.sum(mag, labels, range(1, n + 1))
        mag = labels == (int(np.argmax(sizes)) + 1)
    # Grow over the anti-aliased rim so no pink fringe survives.
    return ndimage.binary_dilation(mag, iterations=2)


def _door_leaves(th: Theme, w: int, h: int) -> tuple[Image.Image, Image.Image]:
    full = Image.new('RGBA', (w, h))
    d = ImageDraw.Draw(full)
    door, trim = rgb(th.door), rgb(th.door_trim)
    c = tuple(int(v * 255) for v in door) + (255,)
    t = tuple(int(v * 255) for v in trim) + (255,)
    dark = tuple(int(v * 255 * 0.62) for v in door) + (255,)
    arch = round(w * 0.84)
    d.rectangle([0, arch // 2, w - 1, h - 1], fill=c)
    d.pieslice([0, 0, w - 1, arch], 180, 360, fill=c)
    # Planks and studs.
    for k in range(1, 6):
        x = round(w * k / 6)
        d.line([(x, arch // 3), (x, h - 2)], fill=dark, width=max(1, w // 60))
    for y in (0.42, 0.75):
        yy = round(h * y)
        d.rectangle([2, yy - max(2, h // 50), w - 3, yy + max(2, h // 50)], fill=t)
        for k in range(1, 6):
            x = round(w * k / 6)
            d.ellipse([x - 3, yy - 3, x + 3, yy + 3], fill=dark)
    d.line([(w // 2, 2), (w // 2, h - 1)], fill=dark, width=max(2, w // 40))
    # Ring handles.
    for sx in (w // 2 - w // 8, w // 2 + w // 8):
        r = max(4, w // 22)
        d.ellipse([sx - r, round(h * 0.58) - r, sx + r, round(h * 0.58) + r], outline=t, width=max(2, r // 2))
    left = Image.new('RGBA', (w, h))
    left.alpha_composite(full.crop((0, 0, w // 2, h)), (0, 0))
    right = Image.new('RGBA', (w, h))
    right.alpha_composite(full.crop((w // 2, 0, w, h)), (w // 2, 0))
    return left, right


def _interior(th: Theme, mask: np.ndarray) -> Image.Image:
    h, w = mask.shape
    g = np.array(rgb(th.glow))
    yy, xx = np.mgrid[0:h, 0:w]
    cx, cy = w / 2, h * 0.72
    r = np.sqrt(((xx - cx) / (w * 0.55)) ** 2 + ((yy - cy) / (h * 0.7)) ** 2)
    k = np.clip(1.0 - r, 0, 1) ** 1.4
    deep = np.array([0.10, 0.06, 0.16])
    col = deep[None, None, :] * (1 - k[..., None]) + g[None, None, :] * k[..., None] * 1.05
    out = np.dstack([np.clip(col * 255, 0, 255), mask * 255.0]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA')


def flag_frames(count: int = 6, w: int = 96, h: int = 128) -> list[Image.Image]:
    """White waving pennant on a pole (tinted with the level colour in game)."""
    frames = []
    for i in range(count):
        ss = 3
        im = Image.new('RGBA', (w * ss, h * ss))
        d = ImageDraw.Draw(im)
        px = 10 * ss
        d.rounded_rectangle([px - 3 * ss, 6 * ss, px + 3 * ss, h * ss - 2], radius=3 * ss, fill=(214, 214, 224, 255), outline=(70, 70, 86, 255), width=ss)
        d.ellipse([px - 6 * ss, 0, px + 6 * ss, 12 * ss], fill=(255, 214, 72, 255), outline=(120, 80, 10, 255), width=ss)
        ph = 2 * math.pi * i / count
        top, bot = [], []
        n = 14
        for k in range(n + 1):
            u = k / n
            x = px + 3 * ss + u * (w - 18) * ss
            wave = math.sin(ph - u * 4.2) * 6 * ss * u
            top.append((x, 12 * ss + wave + u * 6 * ss))
            bot.append((x, 58 * ss + wave - u * 10 * ss))
        poly = top + bot[::-1]
        d.polygon(poly, fill=(250, 250, 255, 255), outline=(60, 60, 80, 255), width=ss)
        # Soft fold shading.
        for k in range(n):
            u = k / n
            shade = int(30 * (0.5 + 0.5 * math.cos(ph - u * 4.2)))
            if shade > 14:
                d.polygon([top[k], top[k + 1], bot[k + 1], bot[k]], fill=(255 - shade, 255 - shade, 255 - shade // 2, 255))
        d.line(top, fill=(60, 60, 80, 255), width=ss)
        d.line(bot, fill=(60, 60, 80, 255), width=ss)
        frames.append(im.resize((w, h), Image.Resampling.LANCZOS))
    return frames


def build_world_castle(world: str) -> tuple[list[tuple], dict]:
    """Atlas items and portal metadata for one world's castle."""
    th = THEMES[world]
    items: list[tuple] = []
    portal = None
    for towers in (2, 3, 4):
        img = _render(world, towers)
        mask = _portal_mask(img)
        ys, xs = np.nonzero(mask)
        x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
        arr = np.array(img)
        arr[mask, 3] = 0
        arr[arr[..., 3] == 0, :3] = 0
        items.append((f'castle_{world}_facade_t{towers}', [Image.fromarray(arr, 'RGBA')], 1, True, ANCHOR))
        if portal is None:
            portal = (int(x0), int(y0), int(x1), int(y1))
            pmask = mask[y0:y1, x0:x1].astype(np.float32)
            # Soft 1px edge.
            pm = Image.fromarray((pmask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.6))
            pmask = np.array(pm).astype(np.float32) / 255.0
    x0, y0, x1, y1 = portal
    pw, ph = x1 - x0, y1 - y0
    interior = _interior(th, pmask)
    left, right = _door_leaves(th, pw, ph)
    # Keep the leaves inside the arch shape.
    for leaf in (left, right):
        a = np.array(leaf)
        a[..., 3] = (a[..., 3].astype(np.float32) * pmask).astype(np.uint8)
        leaf.paste(Image.fromarray(a, 'RGBA'))
    items += [
        (f'castle_{world}_interior', [interior], 1, True, (0.5, 1.0)),
        (f'castle_{world}_door_left', [left], 1, True, (0.0, 1.0)),
        (f'castle_{world}_door_right', [right], 1, True, (1.0, 1.0)),
        (f'castle_{world}_flag', flag_frames(), 10, True, (0.1, 0.98)),
    ]
    meta = {
        'portal': [x0 / CELL_W, y0 / CELL_H, x1 / CELL_W, y1 / CELL_H],
        'facades': [f'castle_{world}_facade_t{t}' for t in (2, 3, 4)],
        'banner': th.banner,
    }
    return items, meta
