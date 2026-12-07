"""Build crisp padded multi-atlas sprite sheets and metadata for Running Master.

Replaces the coarse single gameplay atlas and flickering baked road/scenery
layers with dedicated, bleed-padded runtime atlases, luminance-preserving
playable skin cycles, clean red enemy + balloon-pop sequences, purple castle
architecture with doorway depth masking, and seamless perspective road art.
"""
from __future__ import annotations

from collections import deque
import json
import math
from pathlib import Path
import shutil

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import mannequin
import worlds

# Crowd runner cells: 120 px, ~80 px tall standing figure, ground at 86%.
RUNNER_CELL = 120
RUNNER_PPU = RUNNER_CELL * 0.40

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'assets'
OUT = ASSETS / 'generated'
GENERATED = ROOT / 'tools/assets/generated'
PREVIEWS = ROOT / 'tools/assets/previews'
SUPPLIED = ROOT / 'tools/assets/supplied'

BG_RECTS = {
    'city': (14, 14, 349, 525),
    'snow': (376, 14, 712, 525),
    'desert': (739, 14, 1074, 525),
    'tropical': (1099, 14, 1434, 525),
    'sky': (14, 552, 349, 1063),
    'royal': (376, 552, 712, 1063),
    'neon': (739, 552, 1074, 1063),
    'lava': (1099, 552, 1434, 1063),
}

PLAYER_SKINS = {
    '': None,  # Classic Blue
    'mint_': (0x22, 0xc7, 0x8f),
    'gold_': (0xf8, 0xac, 0x23),
    'violet_': (0x99, 0x55, 0xeb),
}

ENEMY_RGB = (0xeb, 0x28, 0x43)


def _clamp_u8(arr: np.ndarray) -> np.ndarray:
    return np.clip(np.round(arr), 0, 255).astype(np.uint8)


def clean_rgba(
    image: Image.Image,
    *,
    alpha_floor: float = 42.0,
    alpha_ceil: float = 215.0,
    keep_components: str = 'main',
    defringe: bool = True,
) -> Image.Image:
    """Scrub faint background mats, isolate main components, and defringe edges."""
    rgba = image.convert('RGBA')
    arr = np.array(rgba, dtype=np.float32)
    a = arr[..., 3]
    a_clean = np.clip((a - alpha_floor) / (alpha_ceil - alpha_floor), 0.0, 1.0)
    arr[..., 3] = a_clean * 255.0

    if keep_components in {'main', 'near_main'}:
        mask = arr[..., 3] > 28.0
        h, w = mask.shape
        seen = np.zeros_like(mask, dtype=bool)
        comps: list[tuple[int, np.ndarray]] = []
        for y in range(h):
            for x in range(w):
                if not mask[y, x] or seen[y, x]:
                    continue
                q = deque([(x, y)])
                seen[y, x] = True
                pts = []
                while q:
                    cx, cy = q.popleft()
                    pts.append((cy, cx))
                    for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
                        if 0 <= nx < w and 0 <= ny < h and mask[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True
                            q.append((nx, ny))
                comp_mask = np.zeros_like(mask, dtype=bool)
                ys, xs = zip(*pts)
                comp_mask[ys, xs] = True
                comps.append((len(pts), comp_mask))

        if comps:
            comps.sort(key=lambda item: item[0], reverse=True)
            best_area = comps[0][0]
            kept = np.zeros_like(mask, dtype=bool)
            for area, cmask in comps:
                if keep_components == 'main' and area == best_area:
                    kept |= cmask
                elif keep_components == 'near_main' and area >= max(16, int(best_area * 0.035)):
                    kept |= cmask
            arr[~kept, 3] = 0.0

    if defringe:
        rgb = arr[..., :3]
        alpha = arr[..., 3]
        solid = alpha >= 190.0
        fringe = (alpha > 0.0) & (alpha < 190.0)
        if np.any(solid) and np.any(fringe):
            # Replace semi-opaque halo RGB with nearest solid interior tint (2 passes)
            for _ in range(2):
                h, w = alpha.shape
                acc = np.zeros_like(rgb)
                cnt = np.zeros((h, w, 1), dtype=np.float32)
                for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    shifted_solid = np.roll(solid, shift=(dy, dx), axis=(0, 1))
                    shifted_rgb = np.roll(rgb, shift=(dy, dx), axis=(0, 1))
                    acc += np.where(shifted_solid[..., None], shifted_rgb, 0.0)
                    cnt += np.where(shifted_solid[..., None], 1.0, 0.0)
                fillable = fringe & (cnt[..., 0] > 0)
                if not np.any(fillable):
                    break
                rgb[fillable] = acc[fillable] / np.maximum(cnt[fillable], 1.0)
                solid = solid | fillable
            arr[..., :3] = rgb

    out = Image.fromarray(_clamp_u8(arr), 'RGBA')
    bbox = out.getchannel('A').getbbox()
    return out.crop(bbox) if bbox else Image.new('RGBA', (16, 16), (0, 0, 0, 0))


def recolor_blue_sprite(image: Image.Image, target_rgb: tuple[int, int, int]) -> Image.Image:
    """Recolor glossy blue sprites cleanly while keeping highlights & shadows."""
    arr = np.array(image.convert('RGBA'), dtype=np.float32) / 255.0
    r, g, b, a = arr[..., 0], arr[..., 1], arr[..., 2], arr[..., 3]
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    delta = mx - mn
    sat = np.divide(delta, mx, out=np.zeros_like(mx), where=mx > 1e-4)

    tr, tg, tb = [c / 255.0 for c in target_rgb]
    spec = np.clip(1.0 - sat * 1.12, 0.0, 1.0) * (mx ** 2) * 0.54
    base_scale = mx * (0.44 + 0.72 * sat)
    nr = np.clip(tr * base_scale + spec, 0.0, 1.0)
    ng = np.clip(tg * base_scale + spec, 0.0, 1.0)
    nb = np.clip(tb * base_scale + spec, 0.0, 1.0)
    blend = np.clip((sat - 0.12) * 3.0, 0.0, 1.0)
    out = np.stack(
        [
            r * (1.0 - blend) + nr * blend,
            g * (1.0 - blend) + ng * blend,
            b * (1.0 - blend) + nb * blend,
            a,
        ],
        axis=-1,
    )
    return Image.fromarray(_clamp_u8(out * 255.0), 'RGBA')


def fit_in_cell(
    sprite: Image.Image,
    cell_size: int | tuple[int, int],
    *,
    pad: int = 6,
    anchor: tuple[float, float] = (0.5, 0.90),
    scale: float | None = None,
) -> tuple[Image.Image, float]:
    """Fit a cleaned sprite into a padded cell aligned to its anchor."""
    cw, ch = (cell_size, cell_size) if isinstance(cell_size, int) else cell_size
    if sprite.width <= 0 or sprite.height <= 0:
        return Image.new('RGBA', (cw, ch)), 1.0
    anchor_y = round(ch * anchor[1])
    avail_w = max(8, cw - pad * 2)
    avail_h = max(8, anchor_y - pad)
    if scale is None:
        scale = min(avail_w / sprite.width, avail_h / sprite.height)
    nw = max(1, min(avail_w, round(sprite.width * scale)))
    nh = max(1, min(avail_h, round(sprite.height * scale)))
    resized = sprite.resize((nw, nh), Image.Resampling.LANCZOS)
    cell = Image.new('RGBA', (cw, ch))
    x = max(pad, min(cw - pad - nw, round(cw * anchor[0] - nw / 2)))
    y = max(pad, min(ch - pad - nh, anchor_y - nh))
    cell.alpha_composite(resized, (x, y))
    return cell, scale


def fit_clip_sequence(
    sprites: list[Image.Image],
    cell_size: int | tuple[int, int],
    *,
    pad: int = 6,
    anchor: tuple[float, float] = (0.5, 0.90),
    per_frame_fit: bool = False,
) -> list[Image.Image]:
    """Normalize a list of frames onto one consistent scale and ground anchor."""
    cw, ch = (cell_size, cell_size) if isinstance(cell_size, int) else cell_size
    anchor_y = round(ch * anchor[1])
    avail_w = max(8, cw - pad * 2)
    avail_h = max(8, anchor_y - pad)
    if per_frame_fit:
        return [
            fit_in_cell(s, (cw, ch), pad=pad, anchor=anchor)[0]
            for s in sprites
        ]
    max_w = max(s.width for s in sprites)
    max_h = max(s.height for s in sprites)
    shared_scale = min(avail_w / max(1, max_w), avail_h / max(1, max_h))
    return [
        fit_in_cell(s, (cw, ch), pad=pad, anchor=anchor, scale=shared_scale)[0]
        for s in sprites
    ]


def strip_frames(path: Path, count: int) -> list[Image.Image]:
    sheet = Image.open(path).convert('RGBA')
    return [
        clean_rgba(
            sheet.crop((round(i * sheet.width / count), 0, round((i + 1) * sheet.width / count), sheet.height)),
            alpha_floor=38.0,
            keep_components='main',
        )
        for i in range(count)
    ]


def interleave(primary: list[Image.Image], between: list[Image.Image]) -> list[Image.Image]:
    result = []
    for i, base in enumerate(primary):
        result.append(base)
        if i < len(between):
            result.append(between[i])
    return result


def make_swell_frames(base: Image.Image, cell_size: int, count: int = 6) -> list[Image.Image]:
    """Synthesize elastic spherical balloon-inflation + warning glow frames."""
    frames: list[Image.Image] = []
    pad_w = round(base.width * 0.45)
    pad_h = round(base.height * 0.45)
    padded = Image.new('RGBA', (base.width + pad_w * 2, base.height + pad_h * 2))
    padded.alpha_composite(base.convert('RGBA'), (pad_w, pad_h))
    arr0 = np.array(padded, dtype=np.float32)
    h, w = arr0.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    nx = (xx - w / 2.0) / max(1.0, base.width * 0.55)
    ny = (yy - h * 0.48) / max(1.0, base.height * 0.55)
    r = np.sqrt(nx * nx + ny * ny)

    for i in range(count):
        t = i / max(1, count - 1)
        bulge = 0.34 * (t ** 1.15)
        scale_radial = 1.0 + bulge * np.clip(1.0 - r * 0.45, 0.0, 1.0)
        sx = (nx / np.maximum(scale_radial, 0.60)) * (base.width * 0.55) + w / 2.0
        sy = (ny / np.maximum(scale_radial, 0.68)) * (base.height * 0.55) + h * 0.48
        ix = np.clip(np.round(sx).astype(int), 0, w - 1)
        iy = np.clip(np.round(sy).astype(int), 0, h - 1)
        warped = arr0[iy, ix].copy()
        glow = max(0.0, (t - 0.35) / 0.65)
        warped[..., 0] = np.clip(warped[..., 0] + glow * 85.0, 0, 255)
        warped[..., 1] = np.clip(warped[..., 1] + glow * 75.0, 0, 255)
        warped[..., 2] = np.clip(warped[..., 2] + glow * 45.0, 0, 255)
        w_img = Image.fromarray(warped.astype(np.uint8), 'RGBA')
        bbox = w_img.getchannel('A').getbbox()
        if bbox:
            w_img = w_img.crop(bbox)
        scale_w = round(w_img.width * (1.0 + 0.30 * (t ** 1.05)))
        scale_h = round(w_img.height * (1.0 + 0.18 * math.sin(t * math.pi * 0.65)))
        stretched = w_img.resize((max(8, scale_w), max(8, scale_h)), Image.Resampling.LANCZOS)
        cell, _ = fit_in_cell(
            stretched,
            cell_size,
            pad=6,
            anchor=(0.5, 0.90 - 0.06 * t),
        )
        frames.append(cell)
    return frames


def make_spin_frames(sprite: Image.Image, cell_size: int, count: int = 8, gleam_color=(255, 250, 200)) -> list[Image.Image]:
    """Create smooth horizontal turn + specular sheen sweep frames for coins/gems."""
    frames: list[Image.Image] = []
    # Fit base once at full width
    base_cell, scale = fit_in_cell(sprite, cell_size, pad=8, anchor=(0.5, 0.88))
    bw = max(6, round(sprite.width * scale))
    bh = max(6, round(sprite.height * scale))
    scaled_base = sprite.resize((bw, bh), Image.Resampling.LANCZOS)
    for i in range(count):
        phase = i / count * math.pi * 2.0
        cos_a = abs(math.cos(phase))
        w_i = max(max(6, round(bw * 0.20)), round(bw * (0.20 + 0.80 * cos_a)))
        squashed = scaled_base.resize((w_i, bh), Image.Resampling.LANCZOS)
        # Add subtle diagonal specular highlight sweep
        arr = np.array(squashed, dtype=np.float32)
        yy, xx = np.mgrid[0:bh, 0:w_i]
        diag = (xx / max(1.0, w_i)) * 0.7 + (yy / max(1.0, bh)) * 0.3
        band = np.exp(-(((diag - (i / count)) / 0.14) ** 2)) * 0.32
        alpha = arr[..., 3] > 20
        for ch, gc in enumerate(gleam_color):
            arr[..., ch] = np.where(alpha, np.clip(arr[..., ch] + band * gc, 0, 255), 0)
        gleam_img = Image.fromarray(arr.astype(np.uint8), 'RGBA')
        cell = Image.new('RGBA', (cell_size, cell_size))
        cx = (cell_size - w_i) // 2
        cy = round(cell_size * 0.88) - bh
        # Rim thickness extrusion when angled
        if w_i < bw * 0.92:
            rim = gleam_img.copy()
            r_arr = np.array(rim, dtype=np.float32)
            r_arr[..., :3] *= 0.74
            rim = Image.fromarray(_clamp_u8(r_arr), 'RGBA')
            offset = max(2, round((1.0 - cos_a) * 5))
            cell.alpha_composite(rim, (max(4, cx - offset), cy))
        cell.alpha_composite(gleam_img, (cx, cy))
        frames.append(cell)
    return frames


def make_runner_shadow(size: int = 128) -> Image.Image:
    """Soft radial elliptical shadow baked once so gameplay skips runtime blur filters."""
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    nx = (xx - size * 0.5) / (size * 0.42)
    ny = (yy - size * 0.5) / (size * 0.24)
    d = np.sqrt(nx * nx + ny * ny)
    alpha = np.clip(1.0 - d, 0.0, 1.0) ** 1.75 * 145.0
    arr[..., :3] = 12.0
    arr[..., 3] = alpha
    return Image.fromarray(_clamp_u8(arr), 'RGBA')


def make_road_tile(size: int = 256) -> Image.Image:
    """Build a seamlessly wrapping purple-lavender glossy chevron road plank."""
    s = size * 2  # 2x supersample
    arr = np.zeros((s, s, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:s, 0:s]
    u = xx / float(s)  # 0..1 across track + rails
    v = yy / float(s)  # 0..1 wraps modulo 1 vertically!

    # Normalized track coordinate: outer curbs 0..0.04 & 0.96..1.0, gold rails 0.04..0.085 & 0.915..0.96
    rail_dist = np.minimum(u, 1.0 - u)

    # Base lavender purple gradient (darker soft bounce toward center, lighter rails)
    center_t = np.abs(u - 0.5) * 2.0
    base_r = 160.0 - 18.0 * (1.0 - center_t ** 2)
    base_g = 126.0 - 16.0 * (1.0 - center_t ** 2)
    base_b = 224.0 - 10.0 * (1.0 - center_t ** 2)

    # Smooth wide horizontal / subtle chevron light bars matching target night road
    chev_phase = (v * 2.0 + np.abs(u - 0.5) * 0.34) % 1.0
    stripe = 0.5 + 0.5 * np.sin((chev_phase - 0.25) * math.pi * 2.0)
    stripe = np.clip((stripe - 0.30) / 0.55, 0.0, 1.0) ** 1.35
    r = base_r + stripe * 44.0
    g = base_g + stripe * 42.0
    b = base_b + stripe * 28.0

    # Side glossy specular sheen inside rails
    side_sheen = np.exp(-(((rail_dist - 0.145) / 0.055) ** 2)) * 28.0
    r += side_sheen
    g += side_sheen
    b += side_sheen * 0.85

    # Gold inner raised guard rails [0.042 .. 0.084]
    gold_u = np.clip((rail_dist - 0.042) / 0.042, 0.0, 1.0)
    is_gold = (rail_dist >= 0.042) & (rail_dist <= 0.084)
    gold_hl = np.sin(gold_u * math.pi) ** 0.65
    r = np.where(is_gold, 224.0 + 31.0 * gold_hl, r)
    g = np.where(is_gold, 138.0 + 96.0 * gold_hl, g)
    b = np.where(is_gold, 12.0 + 62.0 * gold_hl, b)

    # Purple outer bevel curb [0.0 .. 0.042]
    is_curb = rail_dist < 0.042
    curb_u = np.clip(rail_dist / 0.042, 0.0, 1.0)
    curb_hl = np.sin(curb_u * math.pi) ** 0.8
    r = np.where(is_curb, 86.0 + 48.0 * curb_hl, r)
    g = np.where(is_curb, 38.0 + 34.0 * curb_hl, g)
    b = np.where(is_curb, 178.0 + 58.0 * curb_hl, b)

    # Crisp dark groove line between road & gold rail and soft shadow under rail
    groove = np.exp(-(((rail_dist - 0.086) / 0.006) ** 2)) * 0.35
    r *= (1.0 - groove)
    g *= (1.0 - groove)
    b *= (1.0 - groove)

    arr[..., 0] = r
    arr[..., 1] = g
    arr[..., 2] = b
    arr[..., 3] = 255.0
    return Image.fromarray(_clamp_u8(arr), 'RGBA').resize((size, size), Image.Resampling.LANCZOS)


def make_finish_strip(w: int = 256, h: int = 64) -> Image.Image:
    im = Image.new('RGBA', (w, h))
    draw = ImageDraw.Draw(im)
    cols, rows = 16, 4
    cw, ch = w / cols, h / rows
    for ry in range(rows):
        for rx in range(cols):
            light = (rx + ry) % 2 == 0
            color = (250, 248, 255, 240) if light else (68, 36, 138, 240)
            draw.rectangle([round(rx * cw), round(ry * ch), round((rx + 1) * cw), round((ry + 1) * ch)], fill=color)
    return im


def make_night_tree(size: int = 192) -> list[Image.Image]:
    """Generate crisp stylized rounded teal-blue 3D roadside trees matching target art."""
    variants: list[Image.Image] = []
    for idx, (top_rgb, bot_rgb, width_bias) in enumerate([
        ((62, 168, 178), (15, 58, 86), 1.0),
        ((52, 148, 165), (14, 48, 78), 0.94),
    ]):
        s = size * 2
        im = Image.new('RGBA', (s, s))
        draw = ImageDraw.Draw(im)
        # Trunk with golden lantern bounce at bottom
        tw = round(s * 0.12)
        cx = s // 2
        trunk_top = round(s * 0.50)
        trunk_bot = round(s * 0.91)
        for y in range(trunk_top, trunk_bot):
            ty = (y - trunk_top) / max(1, trunk_bot - trunk_top)
            tr = round(108 + 90 * (ty ** 2))
            tg = round(68 + 65 * (ty ** 2))
            tb = round(38 + 20 * (ty ** 2))
            draw.rectangle([cx - tw // 2, y, cx + tw // 2, y + 1], fill=(tr, tg, tb, 255))
        # Dark blue shadow bush under trunk
        draw.ellipse([cx - round(s * 0.18), trunk_bot - round(s * 0.08), cx + round(s * 0.18), trunk_bot + round(s * 0.04)], fill=(14, 48, 70, 225))
        # Main spherical glossy lollipop canopy
        rx = round(s * 0.36 * width_bias)
        ry = round(s * 0.33)
        cy = round(s * 0.36)
        arr = np.array(im, dtype=np.float32)
        yy, xx = np.mgrid[0:s, 0:s]
        nx = (xx - cx) / max(1.0, rx)
        ny = (yy - cy) / max(1.0, ry)
        r = np.sqrt(nx * nx + ny * ny)
        inside = r <= 1.0
        # 3D sphere normal shading (moonlight top-right + warm bottom bounce)
        nz = np.sqrt(np.clip(1.0 - r * r, 0.0, 1.0))
        lx, ly, lz = 0.35, -0.58, 0.72
        diff = np.clip(nx * lx + ny * ly + nz * lz, 0.0, 1.0)
        spec = (np.clip(nx * 0.30 + ny * -0.55 + nz * 0.78, 0.0, 1.0) ** 12) * 0.48
        warm_bounce = np.clip((ny - 0.35) / 0.65, 0.0, 1.0) * (1.0 - np.abs(nx) * 0.6) * 0.24
        cr = bot_rgb[0] + (top_rgb[0] - bot_rgb[0]) * diff + spec * 180 + warm_bounce * 230
        cg = bot_rgb[1] + (top_rgb[1] - bot_rgb[1]) * diff + spec * 220 + warm_bounce * 155
        cb = bot_rgb[2] + (top_rgb[2] - bot_rgb[2]) * diff + spec * 235 + warm_bounce * 45
        edge_a = np.clip((1.0 - r) * rx * 0.45, 0.0, 1.0) * 255.0
        arr[..., 0] = np.where(inside, cr, arr[..., 0])
        arr[..., 1] = np.where(inside, cg, arr[..., 1])
        arr[..., 2] = np.where(inside, cb, arr[..., 2])
        arr[..., 3] = np.where(inside, np.maximum(arr[..., 3], edge_a), arr[..., 3])
        variants.append(Image.fromarray(_clamp_u8(arr), 'RGBA').resize((size, size), Image.Resampling.LANCZOS))
    return variants


def make_lantern_post(w: int = 96, h: int = 160) -> Image.Image:
    """Purple pedestal lantern post with warm glowing golden orb."""
    sw, sh = w * 2, h * 2
    im = Image.new('RGBA', (sw, sh))
    draw = ImageDraw.Draw(im)
    cx = sw // 2
    # Warm radial glow halo around orb
    arr = np.array(im, dtype=np.float32)
    yy, xx = np.mgrid[0:sh, 0:sw]
    gx, gy = cx, sh * 0.36
    dist = np.sqrt((xx - gx) ** 2 + (yy - gy) ** 2) / (sw * 0.46)
    halo = np.exp(-dist * dist * 3.2) * 0.78
    arr[..., 0] = 255.0
    arr[..., 1] = 204.0
    arr[..., 2] = 74.0
    arr[..., 3] = halo * 220.0
    im = Image.fromarray(_clamp_u8(arr), 'RGBA')
    draw = ImageDraw.Draw(im)
    # Purple pedestal column
    pw = round(sw * 0.34)
    top_y = round(sh * 0.46)
    bot_y = round(sh * 0.91)
    draw.rounded_rectangle([cx - pw // 2, top_y, cx + pw // 2, bot_y], radius=12, fill=(104, 48, 206, 255), outline=(175, 130, 255, 255), width=4)
    # Gold collar ring
    draw.rounded_rectangle([cx - pw // 2 - 6, top_y - 8, cx + pw // 2 + 6, top_y + 12], radius=8, fill=(248, 186, 28, 255), outline=(255, 236, 130, 255), width=3)
    # Glowing amber-cream bulb orb
    orad = round(sw * 0.21)
    oy = top_y - orad + 4
    draw.ellipse([cx - orad, oy - orad, cx + orad, oy + orad], fill=(255, 214, 78, 255))
    inner = round(orad * 0.70)
    draw.ellipse([cx - inner, oy - inner - 4, cx + inner, oy + inner - 4], fill=(255, 248, 198, 255))
    return im.resize((w, h), Image.Resampling.LANCZOS)


def make_soft_glow(size: int = 128, rgb: tuple[int, int, int] = (255, 206, 92)) -> Image.Image:
    """Soft radial halo sprite (tinted/flickered at runtime via drawAtlas colors)."""
    yy, xx = np.mgrid[0:size, 0:size]
    d = np.sqrt((xx - size / 2 + 0.5) ** 2 + (yy - size / 2 + 0.5) ** 2) / (size * 0.5)
    a = np.clip(np.exp(-d * d * 3.4) - 0.033, 0.0, 1.0) * 235.0
    arr = np.zeros((size, size, 4), dtype=np.float32)
    arr[..., 0], arr[..., 1], arr[..., 2] = rgb
    arr[..., 3] = a
    return Image.fromarray(_clamp_u8(arr), 'RGBA')


def make_gate_pillar(s32: Image.Image, w: int = 80, h: int = 200) -> Image.Image:
    """Clean 3D-shaded purple & gold sphere-capped gate pillar (zero glass bleed)."""
    sw, sh = w * 2, h * 2
    arr = np.zeros((sh, sw, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:sh, 0:sw]
    cx = sw * 0.5

    shaft_rx = sw * 0.22
    shaft_top = sh * 0.26
    shaft_bot = sh * 0.89
    in_shaft = (np.abs(xx - cx) <= shaft_rx) & (yy >= shaft_top) & (yy <= shaft_bot)
    u_shaft = (xx - cx) / max(1.0, shaft_rx)
    cyl_nz = np.sqrt(np.clip(1.0 - u_shaft * u_shaft, 0.0, 1.0))
    cyl_lit = np.clip(0.32 + 0.58 * cyl_nz - 0.18 * u_shaft, 0.0, 1.0)
    cyl_spec = (np.clip(0.86 * cyl_nz - 0.36 * u_shaft, 0.0, 1.0) ** 8) * 0.45

    base_rx = sw * 0.31
    in_base = (np.abs(xx - cx) <= base_rx) & (yy >= sh * 0.83) & (yy <= sh * 0.915)
    neck_rx = sw * 0.26
    in_neck = (np.abs(xx - cx) <= neck_rx) & (yy >= sh * 0.25) & (yy <= sh * 0.295)
    mid_rx = sw * 0.255
    in_mid = (np.abs(xx - cx) <= mid_rx) & (yy >= sh * 0.56) & (yy <= sh * 0.60)
    in_ring = in_base | in_neck | in_mid
    ring_rx = np.where(in_base, base_rx, np.where(in_neck, neck_rx, mid_rx))
    u_ring = (xx - cx) / np.maximum(1.0, ring_rx)
    r_nz = np.sqrt(np.clip(1.0 - u_ring * u_ring, 0.0, 1.0))
    r_lit = np.clip(0.35 + 0.58 * r_nz - 0.16 * u_ring, 0.0, 1.0)

    cap_cy = sh * 0.175
    cap_rad = sw * 0.29
    snx = (xx - cx) / cap_rad
    sny = (yy - cap_cy) / cap_rad
    sr = np.sqrt(snx * snx + sny * sny)
    in_cap = sr <= 1.0
    snz = np.sqrt(np.clip(1.0 - sr * sr, 0.0, 1.0))
    s_lit = np.clip(0.30 + 0.62 * snz - 0.25 * snx - 0.42 * sny, 0.0, 1.0)
    s_spec = (np.clip(-0.30 * snx - 0.45 * sny + 0.84 * snz, 0.0, 1.0) ** 10) * 0.72

    arr[..., 0] = np.where(in_shaft, 72.0 + 96.0 * cyl_lit + cyl_spec * 200.0, 0.0)
    arr[..., 1] = np.where(in_shaft, 28.0 + 52.0 * cyl_lit + cyl_spec * 185.0, 0.0)
    arr[..., 2] = np.where(in_shaft, 168.0 + 78.0 * cyl_lit + cyl_spec * 255.0, 0.0)
    arr[..., 3] = np.where(in_shaft, 255.0, 0.0)

    arr[..., 0] = np.where(in_ring, 198.0 + 57.0 * r_lit, arr[..., 0])
    arr[..., 1] = np.where(in_ring, 128.0 + 104.0 * r_lit, arr[..., 1])
    arr[..., 2] = np.where(in_ring, 10.0 + 68.0 * r_lit, arr[..., 2])
    arr[..., 3] = np.where(in_ring, 255.0, arr[..., 3])

    cap_a = np.clip((1.0 - sr) * cap_rad * 0.45, 0.0, 1.0) * 255.0
    arr[..., 0] = np.where(in_cap, np.clip(200.0 + 55.0 * s_lit + s_spec * 140.0, 0, 255), arr[..., 0])
    arr[..., 1] = np.where(in_cap, np.clip(132.0 + 96.0 * s_lit + s_spec * 160.0, 0, 255), arr[..., 1])
    arr[..., 2] = np.where(in_cap, np.clip(12.0 + 52.0 * s_lit + s_spec * 180.0, 0, 255), arr[..., 2])
    arr[..., 3] = np.where(in_cap, np.maximum(arr[..., 3], cap_a), arr[..., 3])

    return Image.fromarray(_clamp_u8(arr), 'RGBA').resize((w, h), Image.Resampling.LANCZOS)


def make_gate_panel(kind: str, targeted: bool, w: int = 160, h: int = 160) -> Image.Image:
    """Translucent frosted glossy glass panel (+ green, x blue, -/div red)."""
    palettes = {
        'add': ((44, 240, 128), (12, 168, 74), (175, 255, 212)),
        'mul': ((54, 182, 255), (14, 108, 232), (175, 238, 255)),
        'bad': ((255, 76, 114), (206, 22, 68), (255, 182, 200)),
    }
    top_rgb, bot_rgb, rim_rgb = palettes[kind]
    sw, sh = w * 2, h * 2
    pad = 16
    gw, gh = sw - pad * 2, sh - pad * 2
    arr = np.zeros((sh, sw, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:sh, 0:sw]
    u = np.clip((xx - pad) / max(1.0, gw), 0.0, 1.0)
    v = np.clip((yy - pad) / max(1.0, gh), 0.0, 1.0)
    inside = (xx >= pad) & (xx < sw - pad) & (yy >= pad) & (yy < sh - pad)
    for c in range(3):
        arr[..., c] = top_rgb[c] * (1.0 - v) + bot_rgb[c] * v
    # Crisp diagonal glass sheen bar + radial glow
    sheen = np.exp(-(((u * 0.72 + v * 0.55 - 0.42) / 0.14) ** 2)) * 0.35
    center_glow = np.exp(-(((u - 0.5) ** 2 + (v - 0.5) ** 2) / 0.16)) * (0.28 if targeted else 0.14)
    for c in range(3):
        arr[..., c] = np.clip(arr[..., c] + (sheen + center_glow) * 255.0, 0, 255)
    base_alpha = 205.0 if targeted else 168.0
    arr[..., 3] = np.where(inside, base_alpha, 0.0)
    panel = Image.fromarray(_clamp_u8(arr), 'RGBA')
    draw = ImageDraw.Draw(panel)
    # Bright neon top/bottom/side edges
    edge_w = 8 if targeted else 5
    draw.rectangle([pad, pad, sw - pad, pad + edge_w], fill=(*rim_rgb, 245))
    draw.rectangle([pad, sh - pad - edge_w, sw - pad, sh - pad], fill=(*rim_rgb, 230))
    draw.rectangle([pad, pad, pad + 3, sh - pad], fill=(*rim_rgb, 180))
    draw.rectangle([sw - pad - 3, pad, sw - pad, sh - pad], fill=(*rim_rgb, 180))
    return panel.resize((w, h), Image.Resampling.LANCZOS)


def make_home_pedestal(w: int = 256, h: int = 128) -> Image.Image:
    """Two-tier glossy purple & gold pedestal matching Home hero stage."""
    sw, sh = w * 2, h * 2
    im = Image.new('RGBA', (sw, sh))
    draw = ImageDraw.Draw(im)
    cx = sw // 2
    # Soft drop shadow
    draw.ellipse([cx - 230, sh - 108, cx + 230, sh - 12], fill=(12, 16, 48, 125))
    # Lower purple tier side + top
    draw.ellipse([cx - 216, sh - 142, cx + 216, sh - 34], fill=(78, 36, 178, 255))
    draw.rectangle([cx - 216, sh - 166, cx + 216, sh - 88], fill=(92, 44, 198, 255))
    draw.ellipse([cx - 216, sh - 216, cx + 216, sh - 108], fill=(138, 86, 242, 255), outline=(255, 212, 68, 255), width=6)
    # Upper gold rim disc + royal violet top inlay
    draw.ellipse([cx - 178, sh - 208, cx + 178, sh - 120], fill=(248, 196, 44, 255), outline=(255, 244, 166, 255), width=4)
    draw.ellipse([cx - 152, sh - 198, cx + 152, sh - 128], fill=(116, 54, 224, 255), outline=(255, 218, 88, 255), width=3)
    return im.resize((w, h), Image.Resampling.LANCZOS)


def make_castle_parts(s36: Image.Image) -> dict[str, Image.Image]:
    """Extract Purple+Gold castle with openable doorway mask, interior, and hinged doors."""
    raw_castle = clean_rgba(s36.crop((438, 4, 800, 362)), alpha_floor=40.0, keep_components='near_main')
    cw, ch = raw_castle.size
    arr = np.array(raw_castle, dtype=np.float32)

    door_cx = cw * 0.501
    door_rx = cw * 0.086
    arch_y0 = round(ch * 0.625)
    arch_y1 = round(ch * 0.892)
    yy, xx = np.mgrid[0:ch, 0:cw]
    is_rect_portal = (np.abs(xx - door_cx) <= door_rx) & (yy >= arch_y0 + door_rx * 0.72) & (yy <= arch_y1)
    arch_cy = arch_y0 + door_rx * 0.76
    is_arch_cap = (((xx - door_cx) / max(1.0, door_rx)) ** 2 + ((yy - arch_cy) / max(1.0, door_rx * 0.84)) ** 2 <= 1.0) & (yy <= arch_cy)
    is_portal = is_rect_portal | is_arch_cap

    interior_arr = np.zeros_like(arr)
    v_portal = np.clip((yy - arch_y0) / max(1.0, arch_y1 - arch_y0), 0.0, 1.0)
    interior_arr[..., 0] = 28.0 + 48.0 * (1.0 - v_portal)
    interior_arr[..., 1] = 14.0 + 20.0 * (1.0 - v_portal)
    interior_arr[..., 2] = 66.0 + 68.0 * (1.0 - v_portal)
    interior_arr[..., 3] = np.where(is_portal, 255.0, 0.0)
    interior = Image.fromarray(_clamp_u8(interior_arr), 'RGBA')

    facade_arr = arr.copy()
    facade_arr[is_portal, 3] = 0.0
    facade = Image.fromarray(_clamp_u8(facade_arr), 'RGBA')

    door_w = round(door_rx * 2) + 10
    door_h = (arch_y1 - arch_y0) + 8
    full_door = Image.new('RGBA', (door_w, door_h))
    d_draw = ImageDraw.Draw(full_door)
    d_draw.rounded_rectangle([0, round(door_h * 0.24), door_w - 1, door_h - 1], radius=4, fill=(88, 38, 178, 255), outline=(242, 186, 34, 255), width=3)
    d_draw.pieslice([0, 0, door_w - 1, round(door_h * 0.62)], 180, 360, fill=(98, 44, 194, 255), outline=(242, 186, 34, 255), width=3)
    mid = door_w // 2
    d_draw.line([(mid, 4), (mid, door_h - 2)], fill=(54, 18, 118, 255), width=3)
    for sx in (mid - max(6, door_w // 5), mid + max(6, door_w // 5)):
        d_draw.ellipse([sx - 4, round(door_h * 0.56) - 4, sx + 4, round(door_h * 0.56) + 4], outline=(255, 214, 72, 255), width=2)

    door_left_leaf = Image.new('RGBA', full_door.size)
    door_left_leaf.alpha_composite(full_door.crop((0, 0, mid, door_h)), (0, 0))
    door_right_leaf = Image.new('RGBA', full_door.size)
    door_right_leaf.alpha_composite(full_door.crop((mid, 0, door_w, door_h)), (mid, 0))

    cell_scale = min((384 - 16) / cw, (round(384 * 0.93) - 8) / ch)
    facade_cell, _ = fit_in_cell(facade, 384, pad=8, anchor=(0.5, 0.93), scale=cell_scale)
    interior_cell, _ = fit_in_cell(interior, 384, pad=8, anchor=(0.5, 0.93), scale=cell_scale)

    def place_door(leaf: Image.Image) -> Image.Image:
        canvas = Image.new('RGBA', (cw, ch))
        canvas.alpha_composite(leaf, (round(door_cx - door_rx) - 5, arch_y0 - 3))
        return fit_in_cell(canvas, 384, pad=8, anchor=(0.5, 0.93), scale=cell_scale)[0]

    # Separate crisp torch flame + bush + purple flag
    torch = clean_rgba(s36.crop((864, 788, 942, 916)), alpha_floor=44.0, keep_components='near_main')
    bush = clean_rgba(s36.crop((1004, 982, 1118, 1068)), alpha_floor=44.0, keep_components='near_main')
    flag_purple = clean_rgba(s36.crop((145, 798, 248, 942)), alpha_floor=44.0, keep_components='near_main')

    return {
        'facade': facade_cell,
        'interior': interior_cell,
        'door_left': place_door(door_left_leaf),
        'door_right': place_door(door_right_leaf),
        'torch': fit_in_cell(torch, 128, pad=6, anchor=(0.5, 0.92))[0],
        'bush': fit_in_cell(bush, 128, pad=6, anchor=(0.5, 0.90))[0],
        'flag_purple': fit_in_cell(flag_purple, 128, pad=6, anchor=(0.5, 0.92))[0],
    }


def make_shockwave_frames(cell_size: int = 160, count: int = 4) -> list[Image.Image]:
    """Expanding neon pop shockwave ring + droplet flash for balloon pops."""
    frames: list[Image.Image] = []
    for i in range(count):
        t = i / max(1, count - 1)
        s = cell_size * 2
        arr = np.zeros((s, s, 4), dtype=np.float32)
        yy, xx = np.mgrid[0:s, 0:s]
        dx = (xx - s * 0.5) / (s * 0.45)
        dy = (yy - s * 0.5) / (s * 0.45)
        r = np.sqrt(dx * dx + dy * dy)
        ring_r = 0.22 + 0.68 * t
        ring_w = 0.14 * (1.0 - 0.45 * t)
        ring = np.exp(-(((r - ring_r) / max(0.03, ring_w)) ** 2)) * (1.0 - t * 0.72)
        arr[..., 0] = 255.0
        arr[..., 1] = 175.0 + 70.0 * (1.0 - t)
        arr[..., 2] = 68.0 + 90.0 * (1.0 - t)
        arr[..., 3] = np.clip(ring * 240.0, 0, 255)
        frames.append(Image.fromarray(_clamp_u8(arr), 'RGBA').resize((cell_size, cell_size), Image.Resampling.LANCZOS))
    return frames


def make_paint_splat(size: int = 128, count: int = 3) -> list[Image.Image]:
    """White paint-splat ground decals (tinted per team at draw time).

    A lumpy core blob with radial drips and loose droplets, slightly
    flattened so it reads as lying on the road.
    """
    frames: list[Image.Image] = []
    rng = np.random.default_rng(23)
    ss = 4
    big = size * ss
    for _ in range(count):
        im = Image.new('L', (big, big), 0)
        d = ImageDraw.Draw(im)
        cx = cy = big / 2
        base = big * 0.20
        pts = []
        lobes = rng.uniform(0.7, 1.25, 14)
        for k in range(64):
            a = 2 * math.pi * k / 64
            lobe = np.interp(k / 64 * 14, np.arange(15), np.append(lobes, lobes[0]))
            r = base * lobe
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        d.polygon(pts, fill=255)
        for _ in range(9):
            a = rng.uniform(0, 2 * math.pi)
            length = base * rng.uniform(1.15, 1.9)
            w = base * rng.uniform(0.12, 0.22)
            ex, ey = cx + math.cos(a) * length, cy + math.sin(a) * length
            d.line([(cx, cy), (ex, ey)], fill=255, width=int(w))
            d.ellipse([ex - w * 0.8, ey - w * 0.8, ex + w * 0.8, ey + w * 0.8], fill=255)
        for _ in range(12):
            a = rng.uniform(0, 2 * math.pi)
            dist = base * rng.uniform(1.6, 2.3)
            r = base * rng.uniform(0.05, 0.13)
            x, y = cx + math.cos(a) * dist, cy + math.sin(a) * dist
            d.ellipse([x - r, y - r, x + r, y + r], fill=255)
        im = im.filter(ImageFilter.GaussianBlur(ss * 0.8)).resize((size, size), Image.Resampling.LANCZOS)
        a = np.array(im, dtype=np.float32)
        a = np.clip((a - 60) * 255 / 140, 0, 255)
        # Gentle inner sheen so the tint keeps some depth.
        yy, xx = np.mgrid[0:size, 0:size]
        sheen = 1.0 - 0.18 * np.clip(((xx - size * 0.42) ** 2 + (yy - size * 0.40) ** 2) / (size * 0.3) ** 2, 0, 1)
        rgb = np.dstack([np.full_like(a, 255) * sheen] * 3)
        # Flattened onto the road plane (drawn at uniform scale so it tints).
        flat = Image.fromarray(_clamp_u8(np.dstack([rgb, a])), 'RGBA')
        frames.append(flat.resize((size, size // 2), Image.Resampling.LANCZOS))
    return frames


def make_sparkle_frames(cell_size: int = 128, count: int = 4) -> list[Image.Image]:
    frames: list[Image.Image] = []
    for i in range(count):
        s = cell_size * 2
        im = Image.new('RGBA', (s, s))
        draw = ImageDraw.Draw(im)
        cx = cy = s // 2
        outer = round(s * (0.24 + 0.14 * math.sin((i / count) * math.pi)))
        inner = max(6, round(outer * 0.24))
        pts = [
            (cx, cy - outer), (cx + inner, cy - inner),
            (cx + outer, cy), (cx + inner, cy + inner),
            (cx, cy + outer), (cx - inner, cy + inner),
            (cx - outer, cy), (cx - inner, cy - inner),
        ]
        draw.polygon(pts, fill=(255, 248, 168, 240))
        draw.ellipse([cx - inner, cy - inner, cx + inner, cy + inner], fill=(255, 255, 255, 255))
        frames.append(im.resize((cell_size, cell_size), Image.Resampling.LANCZOS))
    return frames


def make_crown(size: int = 128) -> Image.Image:
    s = size * 2
    im = Image.new('RGBA', (s, s))
    draw = ImageDraw.Draw(im)
    pts = [
        (s * 0.20, s * 0.74), (s * 0.14, s * 0.34), (s * 0.34, s * 0.50),
        (s * 0.50, s * 0.22), (s * 0.66, s * 0.50), (s * 0.86, s * 0.34),
        (s * 0.80, s * 0.74),
    ]
    draw.polygon([(round(x), round(y)) for x, y in pts], fill=(255, 208, 28, 255), outline=(255, 246, 178, 255), width=6)
    draw.rounded_rectangle([round(s * 0.18), round(s * 0.70), round(s * 0.82), round(s * 0.86)], radius=10, fill=(246, 166, 12, 255), outline=(255, 246, 178, 255), width=5)
    # Center purple gem
    draw.ellipse([round(s * 0.45), round(s * 0.52), round(s * 0.55), round(s * 0.66)], fill=(138, 64, 242, 255), outline=(204, 240, 255, 255), width=3)
    return im.resize((size, size), Image.Resampling.LANCZOS)


def make_front_idle(
    base: Image.Image,
    crown: Image.Image,
    *,
    recolor: tuple[int, int, int] | None = None,
    cell: tuple[int, int] = (184, 220),
    count: int = 12,
    anchor: tuple[float, float] = (0.5, 0.92),
    pad: int = 6,
) -> list[Image.Image]:
    """Front-facing Home hero breathing loop with the crown seated on the head.

    The crown is composited after the luminance-preserving skin recolor so it
    stays gold on every skin, and it is re-seated on every breathing frame so it
    rides the head instead of floating.
    """
    body_src = base if recolor is None else recolor_blue_sprite(base, recolor)
    crown_bbox = crown.getchannel('A').getbbox()
    crown_c = crown.crop(crown_bbox) if crown_bbox else crown

    alpha = np.array(base.getchannel('A'))
    rows = np.where(alpha.max(axis=1) > 40)[0]
    head_top = int(rows[0]) if len(rows) else 0
    probe = min(base.height - 1, head_top + max(2, round(base.height * 0.11)))
    cols = np.where(alpha[probe] > 40)[0]
    if len(cols) >= 2:
        head_w = float(cols[-1] - cols[0] + 1)
        head_cx = float(cols[0] + cols[-1]) / 2.0
    else:
        head_w = base.width * 0.5
        head_cx = base.width / 2.0

    crown_w = head_w * 0.74
    crown_h = crown_w * crown_c.height / max(1, crown_c.width)
    crown_sink = head_w * 0.31  # crown band seats onto the curve of the head
    above = max(0.0, crown_h - crown_sink)

    cw, ch = cell
    anchor_y = round(ch * anchor[1])
    breath = 0.024
    scale = min(
        (anchor_y - pad) / ((base.height + above) * (1.0 + breath)),
        (cw - pad * 2) / (base.width * (1.0 + breath)),
    )

    frames: list[Image.Image] = []
    for k in range(count):
        ph = math.sin(2.0 * math.pi * k / count)
        sy = 1.0 + breath * ph
        sx = 1.0 - breath * 0.5 * ph
        bw = max(1, round(base.width * scale * sx))
        bh = max(1, round(base.height * scale * sy))
        body = body_src.resize((bw, bh), Image.Resampling.LANCZOS)
        frame = Image.new('RGBA', (cw, ch))
        bx = round(cw * anchor[0] - bw / 2)
        by = anchor_y - bh
        frame.alpha_composite(body, (bx, by))

        cwpx = max(4, round(crown_w * scale))
        chpx = max(4, round(cwpx * crown_c.height / max(1, crown_c.width)))
        crown_im = crown_c.resize((cwpx, chpx), Image.Resampling.LANCZOS)
        head_top_px = by + head_top * bh / base.height
        head_x = bx + head_cx * bw / base.width
        cx = round(head_x - cwpx / 2)
        cy = max(0, round(head_top_px + crown_sink * scale - chpx))
        frame.alpha_composite(crown_im, (cx, cy))
        frames.append(frame)
    return frames


# --- Directional runner frames ------------------------------------------------
# The Sheet-7 run is a high-resolution back view (heading away from camera).
# Collection-4 carries small front-view rows in the same matte style; these are
# keyed off their light matte and upscaled for the toward-camera clips.
CROWD_SHEET = 'characters/Crowd Runner Asset Sprite Sheet Collection-4.png'
C4_FRONT_RUN = (157, 228, [(362, 402), (415, 454), (469, 506), (520, 556), (572, 609), (625, 663)])
C4_FRONT_IDLE = (58, 135, [(367, 400), (418, 451), (470, 503), (522, 555), (575, 606), (625, 658)])

# Base hue of the Sheet-7 blue runner expressed as a recolor target, so the
# front clips recoloured from the red source match the back-view blue.
BLUE_RGB = (0x29, 0x80, 0xF5)


def bleed_rgb(arr: np.ndarray, passes: int = 6) -> np.ndarray:
    """Spread opaque colour into transparent pixels so resampling adds no halo."""
    rgb = arr[..., :3].copy()
    known = arr[..., 3] > 200
    for _ in range(passes):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(known.shape, dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
            k = np.roll(known, (dy, dx), (0, 1))
            acc += np.where(k[..., None], np.roll(rgb, (dy, dx), (0, 1)), 0)
            cnt += k
        grow = (~known) & (cnt > 0)
        if not np.any(grow):
            break
        rgb[grow] = acc[grow] / cnt[grow][:, None]
        known = known | grow
    out = arr.copy()
    out[..., :3] = rgb
    return out


def key_light_matte(crop: Image.Image) -> Image.Image:
    """Cut a saturated figure off a near-white matte and un-premultiply its edge."""
    a = np.array(crop.convert('RGBA'), dtype=np.float32)
    rgb = a[..., :3]
    sat = rgb.max(-1) - rgb.min(-1)
    cov = np.clip((sat - 22.0) / 70.0, 0.0, 1.0)
    al = np.maximum(cov, 1e-3)[..., None]
    fg = np.clip((rgb - (1.0 - al) * 248.0) / al, 0, 255)
    img = Image.fromarray(_clamp_u8(np.dstack([fg, cov * 255.0])), 'RGBA')
    return clean_rgba(img, alpha_floor=20.0, alpha_ceil=230.0, keep_components='main')


def upscale_sprite(img: Image.Image, factor: float) -> Image.Image:
    """Halo-free upscale: bled colour + Lanczos, softly re-firmed alpha edge."""
    arr = bleed_rgb(np.array(img.convert('RGBA'), dtype=np.float32))
    w, h = round(img.width * factor), round(img.height * factor)
    rgb = Image.fromarray(_clamp_u8(arr[..., :3]), 'RGB').resize((w, h), Image.Resampling.LANCZOS)
    rgb = rgb.filter(ImageFilter.UnsharpMask(radius=2.0, percent=70, threshold=2))
    alpha = Image.fromarray(_clamp_u8(arr[..., 3]), 'L').resize((w, h), Image.Resampling.LANCZOS)
    an = np.clip((np.array(alpha, dtype=np.float32) - 25.0) * 255.0 / 200.0, 0, 255)
    rgb.putalpha(Image.fromarray(_clamp_u8(an), 'L').filter(ImageFilter.GaussianBlur(1.1)))
    return rgb


def crowd_sheet_row(row: tuple[int, int, list[tuple[int, int]]], factor: float = 2.1) -> list[Image.Image]:
    y0, y1, segs = row
    src = Image.open(ASSETS / CROWD_SHEET).convert('RGBA')
    return [
        upscale_sprite(key_light_matte(src.crop((x0 - 4, y0 - 4, x1 + 5, y1 + 6))), factor)
        for x0, x1 in segs
    ]


def match_tone(frames: list[Image.Image], reference: list[Image.Image]) -> list[Image.Image]:
    """Scale each channel so the frames' median body colour matches the reference.

    The front clips are recoloured from a lighter red source; this pulls them
    onto the exact body tone of the back-view clips they are mixed with.
    """
    def median_rgb(imgs: list[Image.Image]) -> np.ndarray:
        px = np.concatenate([
            np.array(i.convert('RGBA'), dtype=np.float32).reshape(-1, 4) for i in imgs
        ])
        px = px[px[:, 3] > 220]
        return np.median(px[:, :3], axis=0) if len(px) else np.ones(3) * 128

    gain = median_rgb(reference) / np.maximum(median_rgb(frames), 1.0)
    out = []
    for f in frames:
        a = np.array(f.convert('RGBA'), dtype=np.float32)
        a[..., :3] *= gain
        out.append(Image.fromarray(_clamp_u8(a), 'RGBA'))
    return out


def turn_frame(img: Image.Image, direction: int, amount: float = 1.0) -> Image.Image:
    """Angle a runner toward its travel side (direction -1 = screen left, +1 = right).

    Foreshortens the body, shears the upper body toward the heading while the
    feet stay planted on the anchor, and shades the far flank / lights the
    near flank so the figure reads as turned rather than merely leaning.
    """
    arr = bleed_rgb(np.array(img.convert('RGBA'), dtype=np.float32))
    h, w = arr.shape[:2]
    shear = 0.16 * amount * direction
    squeeze = 1.0 - 0.09 * amount
    pad = int(abs(shear) * h) + 8
    out_w = w + pad * 2
    src = Image.fromarray(_clamp_u8(arr), 'RGBA')
    cx = w / 2.0
    coeffs = (1.0 / squeeze, shear, cx - (pad + cx) / squeeze - shear * h, 0, 1, 0)
    out = src.transform((out_w, h), Image.Transform.AFFINE, coeffs, resample=Image.Resampling.BICUBIC)
    o = np.array(out, dtype=np.float32)
    al = o[..., 3]
    xs = np.arange(out_w, dtype=np.float32)
    for y in np.where(al.max(1) > 30)[0]:
        cols = np.where(al[y] > 30)[0]
        if len(cols) < 2:
            continue
        t = (xs - cols[0]) / max(1.0, cols[-1] - cols[0])
        far = t if direction < 0 else 1.0 - t
        o[y, :, :3] *= (1.0 - 0.22 * amount * np.clip(far - 0.35, 0, 1) / 0.65)[:, None]
        o[y, :, :3] += (18.0 * amount * np.clip((1.0 - far) - 0.6, 0, 1) / 0.4)[:, None]
    res = Image.fromarray(_clamp_u8(o), 'RGBA')
    bbox = res.getchannel('A').getbbox()
    return res.crop(bbox) if bbox else res


def pack_atlas(
    items: list[tuple[str, list[Image.Image], float, bool, tuple[float, float]]],
    atlas_rel_path: str,
    *,
    cols: int = 10,
    gap: int = 4,
) -> dict:
    """Pack uniform-or-variable-size clips cleanly with empty inter-cell gaps."""
    # Pack row by row cleanly allowing variable clip cell widths/heights
    x_cur = gap
    y_cur = gap
    row_h = 0
    max_w = 2048
    placements: dict[str, dict] = {}
    placed_images: list[tuple[int, int, Image.Image]] = []

    for name, frames, fps, loop, anchor in items:
        rects = []
        for idx, frame in enumerate(frames):
            fw, fh = frame.size
            if x_cur + fw + gap > max_w or (idx == 0 and x_cur > gap and len(frames) > 1 and x_cur + fw * min(len(frames), 4) > max_w):
                x_cur = gap
                y_cur += row_h + gap
                row_h = 0
            rects.append([x_cur, y_cur, fw, fh])
            placed_images.append((x_cur, y_cur, frame))
            x_cur += fw + gap
            row_h = max(row_h, fh)
        placements[name] = {
            'atlas': atlas_rel_path,
            'fps': fps,
            'loop': loop,
            'anchor': [anchor[0], anchor[1]],
            'frames': rects,
        }

    total_w = min(max_w, max([r[0] + r[2] + gap for c in placements.values() for r in c['frames']] + [gap]))
    total_h = y_cur + row_h + gap
    sheet = Image.new('RGBA', (total_w, total_h))
    for px, py, img in placed_images:
        sheet.alpha_composite(img, (px, py))

    out_path = OUT / atlas_rel_path
    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, optimize=True)

    # Strict validation: verify non-bleed border around each frame inside atlas
    a_chan = np.array(sheet.getchannel('A'))
    for cname, meta in placements.items():
        for rx, ry, rw, rh in meta['frames']:
            assert rx >= 2 and ry >= 2 and rx + rw + 2 <= total_w and ry + rh + 2 <= total_h, f'Out of bounds {cname}'
            # Verify at least 1px clean border around packed frame
            top_strip = a_chan[ry - 1, rx : rx + rw]
            bot_strip = a_chan[ry + rh, rx : rx + rw]
            left_strip = a_chan[ry : ry + rh, rx - 1]
            right_strip = a_chan[ry : ry + rh, rx + rw]
            if any(np.any(s > 0) for s in (top_strip, bot_strip, left_strip, right_strip)):
                raise ValueError(f'Bleed detected around {cname} in {atlas_rel_path}')

    return placements


def build_backgrounds(metadata: dict) -> list[str]:
    bg_dir = OUT / 'backgrounds'
    bg_dir.mkdir(parents=True, exist_ok=True)
    world_sheet = Image.open(ASSETS / 'background/ChatGPT Image Dec 5, 2026, 08_34_31 PM-1.png').convert('RGB')
    paths = []
    for name, rect in BG_RECTS.items():
        cropped = world_sheet.crop(rect)
        # Upgrade portrait aspect ratio crisp resolution (540x960)
        hi = cropped.resize((540, round(540 * cropped.height / cropped.width)), Image.Resampling.BICUBIC)
        out = Image.new('RGB', (540, 960))
        out.paste(hi.resize((540, 960), Image.Resampling.LANCZOS), (0, 0))
        rel = f'backgrounds/{name}.jpg'
        out.save(OUT / rel, quality=92)
        if name == 'city':
            out.save(OUT / 'backgrounds/city-layer.jpg', quality=92)
        paths.append(rel)
    metadata['backgrounds'] = paths
    return paths


def save_contact_preview(atlas_paths: list[Path], out_path: Path) -> None:
    thumbs = []
    for p in atlas_paths:
        with Image.open(p) as im:
            cp = im.convert('RGBA')
            cp.thumbnail((420, 420), Image.Resampling.LANCZOS)
            thumbs.append((p.name, cp))
    cols = 4
    rows = math.ceil(len(thumbs) / cols)
    board = Image.new('RGBA', (cols * 440, rows * 460), (21, 25, 43, 255))
    draw = ImageDraw.Draw(board)
    for i, (label, thumb) in enumerate(thumbs):
        x, y = (i % cols) * 440 + 10, (i // cols) * 460 + 28
        board.alpha_composite(thumb, (x, y))
        draw.text((x, y - 20), label, fill='white')
    board.convert('RGB').save(out_path, quality=92)


def save_direction_review(clips: dict, loaded: dict, out_path: Path) -> None:
    """360-degree review: every skin and the enemy at all 16 headings (top
    half: one mid-stride frame per heading) and the full run cycle at the
    four cardinal headings, on the road's night tone."""
    rows: list[str] = [p for p in PLAYER_SKINS] + ['enemy_']
    view = 96
    n = 16
    board = Image.new('RGBA', (80 + n * view, 22 + len(rows) * (view + 4) * 2 + 24), (52, 44, 92, 255))
    d = ImageDraw.Draw(board)
    for k in range(n):
        d.text((80 + k * view + 30, 4), f'{k * 360 // n} deg', fill=(255, 220, 140))

    def put(cname: str, idx: int, x: int, y: int) -> None:
        meta = clips[cname]
        fx, fy, fw, fh = meta['frames'][idx % len(meta['frames'])]
        fr = loaded[meta['atlas']].crop((fx, fy, fx + fw, fy + fh)).resize((view, view), Image.Resampling.LANCZOS)
        board.alpha_composite(fr, (x, y))

    for ri, prefix in enumerate(rows):
        y = 22 + ri * (view + 4)
        d.text((6, y + view // 2 - 6), prefix.rstrip('_') or 'blue', fill='white')
        for k in range(n):
            put(f'{prefix}run_d{k:02d}', 3, 80 + k * view, y)
    y0 = 22 + len(rows) * (view + 4) + 24
    d.text((6, y0 - 18), 'run cycle at 0 / 90 / 180 / 270 deg (gold)', fill=(255, 220, 140))
    for ri, dirn in enumerate((0, 4, 8, 12)):
        for k in range(12):
            put(f'gold_run_d{dirn:02d}', k, 80 + k * view, y0 + ri * (view + 4))
    board.convert('RGB').save(out_path, quality=92)


def main() -> None:
    regions = json.loads((ROOT / 'tools/assets/source_regions.json').read_text(encoding='utf-8'))

    # Remove stale legacy atlases that are no longer part of Flame multi-atlas architecture
    for stale in ('gameplay.png', 'road-layers.png', 'road-motion.png', 'scenery-layers.png'):
        p = OUT / 'atlases' / stale
        if p.exists():
            p.unlink()

    def extract_clean(clip_name: str, keep: str = 'main') -> list[Image.Image]:
        entry = regions[clip_name]
        src = Image.open(ASSETS / entry['file']).convert('RGBA')
        return [
            clean_rgba(src.crop(tuple(r)), alpha_floor=42.0, keep_components=keep)
            for r in entry['rects']
        ]

    # 1. Core Blue sprites from Sheet-7 + in-betweens (highest crispness, zero stripes)
    # Home hero pose still comes from the Sheet-7 cheer art (crown baked on).
    blue_cheer_raw = extract_clean('cheer')

    # 1. Crowd runners + enemies: one procedural mannequin rendered from 16
    # headings around 360 degrees (tools/assets/mannequin.py). Every frame
    # shares one fixed scale and ground anchor (no per-frame fitting), so a
    # runner keeps exactly the same size whichever way it faces.
    geo: dict[tuple[str, int], list] = {}
    for d in range(mannequin.DIRECTIONS):
        geo[('run', d)] = mannequin.render_clip_geometry('run', d, RUNNER_CELL, RUNNER_PPU)
    for d in range(0, mannequin.DIRECTIONS, 2):
        geo[('idle', d)] = mannequin.render_clip_geometry('idle', d, RUNNER_CELL, RUNNER_PPU)
        geo[('attack', d)] = mannequin.render_clip_geometry('attack', d, RUNNER_CELL, RUNNER_PPU)
    # Falls topple diagonally away from the camera (reads clearly from the
    # chase camera and stays inside the cell).
    geo[('fall', 2)] = mannequin.render_clip_geometry('fall', 2, RUNNER_CELL, RUNNER_PPU)
    geo[('fall', 14)] = mannequin.render_clip_geometry('fall', 14, RUNNER_CELL, RUNNER_PPU)
    geo[('cheer', 0)] = mannequin.render_clip_geometry('cheer', 0, RUNNER_CELL, RUNNER_PPU)

    def mannequin_items(prefix: str, rgb: tuple[int, int, int], fall_dir: int, cheer: bool) -> list[tuple]:
        items: list[tuple] = []
        for (kind, d), frames in geo.items():
            if kind == 'fall' and d != fall_dir:
                continue
            if kind == 'cheer' and not cheer:
                continue
            _, _, fps, loop = mannequin.CLIP_SPECS[kind]
            name = f'{prefix}{kind}' if kind in ('fall', 'cheer') else f'{prefix}{kind}_d{d:02d}'
            items.append((name, [mannequin.colorize(f, rgb) for f in frames], fps, loop, (0.5, 0.86)))
        return items

    # One atlas per skin: a crowd only ever draws its own skin, so every
    # direction, attack and fall of that crowd batches into one drawAtlas.
    skin_atlases: dict[str, list[tuple]] = {}
    for prefix, rgb in PLAYER_SKINS.items():
        skin_atlases[prefix] = mannequin_items(prefix, rgb or BLUE_RGB, 2, True)

    # Front-facing Home hero pose: Sheet-7 cheer frame 1 (symmetric fists-up
    # stance facing the camera) with a breathing loop and the crown baked on.
    crown_img = make_crown(128)
    front_base = blue_cheer_raw[1]
    hero_items: list[tuple] = []
    for prefix, rgb in PLAYER_SKINS.items():
        hero_items.append(
            (f'{prefix}idle_front', make_front_idle(front_base, crown_img, recolor=rgb), 7, True, (0.5, 0.92))
        )

    # 2. Collectible showcase skins (from Colorful 3D Character Sheet-6)
    skin_items: list[tuple] = list(hero_items)
    for k in regions:
        if k.startswith('skin_'):
            raw = extract_clean(k, keep='near_main')
            skin_items.append((k, fit_clip_sequence(raw, 192, pad=6, anchor=(0.5, 0.90)), 8, True, (0.5, 0.90)))

    # 3. Enemies: the same mannequin in crimson, plus the balloon-pop swell.
    enemy_items = mannequin_items('enemy_', ENEMY_RGB, 14, False)
    enemy_idle_front = mannequin.colorize(geo[('idle', 8)][0], ENEMY_RGB)
    enemy_items.append(('enemy_swell', make_swell_frames(enemy_idle_front, RUNNER_CELL, count=6), 16, False, (0.5, 0.86)))

    # 4. Boss Guardian (Purple + Gold Armored Knight from 08_34_32 PM-2)
    s32 = Image.open(ASSETS / 'background/ChatGPT Image Dec 5, 2026, 08_34_32 PM-2.png').convert('RGBA')
    boss_boxes = [
        (908, 258, 1016, 394),
        (1020, 258, 1149, 394),
        (1150, 258, 1289, 394),
        (1292, 258, 1432, 394),
    ]
    boss_poses = [clean_rgba(s32.crop(b), alpha_floor=44.0, keep_components='main') for b in boss_boxes]
    boss_cycle = [boss_poses[0], boss_poses[1], boss_poses[2], boss_poses[3], boss_poses[2], boss_poses[1]]
    boss_swell = make_swell_frames(boss_poses[0], 256, count=6)
    boss_items = [
        ('boss', fit_clip_sequence(boss_cycle, 256, pad=8, anchor=(0.5, 0.90)), 10, True, (0.5, 0.90)),
        ('boss_attack', fit_clip_sequence([boss_poses[1], boss_poses[2], boss_poses[3], boss_poses[2]], 256, pad=8, anchor=(0.5, 0.90)), 12, True, (0.5, 0.90)),
        ('boss_swell', boss_swell, 14, False, (0.5, 0.90)),
    ]

    # 5. Purple Castle with doorway mask, swinging doors, + legacy castle clips cleaned
    s36 = Image.open(ASSETS / 'castel/ChatGPT Image Dec 5, 2026, 08_33_36 PM-1.png').convert('RGBA')
    c_parts = make_castle_parts(s36)
    castle_items = [
        ('castle_facade', [c_parts['facade']], 1, True, (0.5, 0.93)),
        ('castle_interior', [c_parts['interior']], 1, True, (0.5, 0.93)),
        ('castle_door_left', [c_parts['door_left']], 1, True, (0.5, 0.93)),
        ('castle_door_right', [c_parts['door_right']], 1, True, (0.5, 0.93)),
        ('castle_torch', [c_parts['torch']], 1, True, (0.5, 0.92)),
        ('castle_bush', [c_parts['bush']], 1, True, (0.5, 0.90)),
        ('flag', [c_parts['flag_purple']], 8, True, (0.5, 0.92)),
    ]
    for legacy_c in ('castle_open', 'portcullis', 'castle_flag', 'castle_win'):
        raw_c = extract_clean(legacy_c, keep='near_main')
        castle_items.append((legacy_c, fit_clip_sequence(raw_c, 224, pad=6, anchor=(0.5, 0.92)), 10, False, (0.5, 0.92)))

    # 6. Gates & Finish Arch
    gate_items = [
        ('gate_post', [make_gate_pillar(s32, 80, 200)], 1, True, (0.5, 0.92)),
        ('gate_add', [make_gate_panel('add', False, 160, 160)], 1, True, (0.5, 0.92)),
        ('gate_add_target', [make_gate_panel('add', True, 160, 160)], 1, True, (0.5, 0.92)),
        ('gate_mul', [make_gate_panel('mul', False, 160, 160)], 1, True, (0.5, 0.92)),
        ('gate_mul_target', [make_gate_panel('mul', True, 160, 160)], 1, True, (0.5, 0.92)),
        ('gate_bad', [make_gate_panel('bad', False, 160, 160)], 1, True, (0.5, 0.92)),
        ('gate_bad_target', [make_gate_panel('bad', True, 160, 160)], 1, True, (0.5, 0.92)),
    ]

    # 7. Props, Pickups, Scenery, and Road Tile
    coin_raw = clean_rgba(s32.crop((162, 845, 244, 924)), alpha_floor=44.0, keep_components='main')
    diamond_raw = clean_rgba(s32.crop((254, 846, 350, 922)), alpha_floor=44.0, keep_components='main')
    spikes_raw = clean_rgba(s32.crop((654, 725, 824, 812)), alpha_floor=44.0, keep_components='near_main')
    road_tile = make_road_tile(256)
    (OUT / 'atlases').mkdir(parents=True, exist_ok=True)
    road_tile.save(OUT / 'atlases/road_tile.png', optimize=True)
    props_items = [
        ('coin', make_spin_frames(coin_raw, 128, count=8, gleam_color=(255, 250, 190)), 14, True, (0.5, 0.88)),
        ('diamond', make_spin_frames(diamond_raw, 128, count=6, gleam_color=(210, 248, 255)), 12, True, (0.5, 0.88)),
        ('spikes', fit_clip_sequence([spikes_raw], 160, pad=6, anchor=(0.5, 0.90)), 1, True, (0.5, 0.90)),
        ('lantern_glow', [make_soft_glow(128)], 1, True, (0.5, 0.50)),
        ('home_pedestal', [make_home_pedestal(256, 128)], 1, True, (0.5, 0.50)),
        ('road_tile', [road_tile], 1, True, (0.5, 0.50)),
        ('finish_strip', [make_finish_strip(256, 64)], 1, True, (0.5, 0.50)),
        ('crown', [crown_img], 8, True, (0.5, 0.95)),
        ('runner_shadow', [make_runner_shadow(128)], 1, True, (0.5, 0.50)),
    ]

    # 8. Effects (Clean Dust, Burst, Shockwave, Confetti, Sparkles, Streak)
    dust_raw = clean_rgba(s32.crop((734, 842, 858, 928)), alpha_floor=36.0, keep_components='near_main')
    burst_raw = clean_rgba(s32.crop((1042, 838, 1154, 928)), alpha_floor=40.0, keep_components='main')
    confetti_raw = clean_rgba(s32.crop((1298, 825, 1446, 938)), alpha_floor=40.0, keep_components='near_main')
    streak_raw = clean_rgba(s32.crop((876, 846, 1028, 920)), alpha_floor=36.0, keep_components='main')

    dust_frames = [
        fit_in_cell(dust_raw.resize((max(8, round(dust_raw.width * s)), max(8, round(dust_raw.height * s))), Image.Resampling.LANCZOS), 128, pad=6, anchor=(0.5, 0.65))[0]
        for s in (0.75, 1.0, 1.15, 0.85)
    ]
    burst_frames = [
        fit_in_cell(burst_raw.rotate(i * 15, expand=True), 160, pad=6, anchor=(0.5, 0.50))[0]
        for i in range(4)
    ]
    confetti_frames = [
        fit_in_cell(confetti_raw.rotate((i - 1.5) * 10, expand=True), 160, pad=6, anchor=(0.5, 0.50))[0]
        for i in range(4)
    ]
    effects_items = [
        ('dust_puff', dust_frames, 14, True, (0.5, 0.65)),
        ('burst', burst_frames, 18, True, (0.5, 0.50)),
        ('pop_ring', make_shockwave_frames(160, 4), 16, False, (0.5, 0.50)),
        ('confetti', confetti_frames, 12, True, (0.5, 0.50)),
        ('sparkle', make_sparkle_frames(128, 4), 14, True, (0.5, 0.50)),
        ('swipe_streak', [fit_in_cell(streak_raw, 160, pad=6, anchor=(0.5, 0.50))[0]], 1, True, (0.5, 0.50)),
        ('paint_splat', [fit_in_cell(f, (128, 72), pad=4, anchor=(0.5, 0.50))[0] for f in make_paint_splat(128, 3)], 1, True, (0.5, 0.50)),
    ]

    clips: dict = {}
    atlas_files: list[Path] = []
    skin_atlas_names = {'': 'blue', 'mint_': 'mint', 'gold_': 'gold', 'violet_': 'violet'}
    stale_players = OUT / 'atlases/players.png'
    if stale_players.exists():
        stale_players.unlink()
    packs = [
        *[(f'atlases/players_{skin_atlas_names[p]}.png', items) for p, items in skin_atlases.items()],
        ('atlases/skins.png', skin_items),
        ('atlases/enemies.png', enemy_items),
        ('atlases/boss.png', boss_items),
        ('atlases/castle.png', castle_items),
        ('atlases/gates.png', gate_items),
        ('atlases/props_and_pickups.png', props_items),
        ('atlases/effects.png', effects_items),
    ]
    for atlas_rel, items in packs:
        clips.update(pack_atlas(items, atlas_rel))
        atlas_files.append(OUT / atlas_rel)

    # Aliases share frames (no extra atlas pixels). Headings: d00 = away from
    # the camera, d04 = screen right, d08 = toward the camera, d12 = left.
    def alias(name: str, target: str) -> None:
        clips[name] = dict(clips[target])

    for prefix in PLAYER_SKINS:
        alias(f'{prefix}run', f'{prefix}run_d00')
        alias(f'{prefix}run_back', f'{prefix}run_d00')
        alias(f'{prefix}run_left', f'{prefix}run_d14')
        alias(f'{prefix}run_right', f'{prefix}run_d02')
        alias(f'{prefix}run_front', f'{prefix}run_d08')
        alias(f'{prefix}idle', f'{prefix}idle_d00')
        alias(f'{prefix}attack', f'{prefix}attack_d04')
        alias(f'{prefix}attack_left', f'{prefix}attack_d12')
    for name, target in (
        ('enemy', 'enemy_run_d08'),
        ('enemy_run_front', 'enemy_run_d08'),
        ('enemy_run_left', 'enemy_run_d10'),
        ('enemy_run_right', 'enemy_run_d06'),
        ('enemy_run_back', 'enemy_run_d00'),
        ('enemy_idle_front', 'enemy_idle_d08'),
        ('enemy_idle', 'enemy_idle_d08'),
        ('enemy_attack', 'enemy_attack_d08'),
        ('enemy_attack_right', 'enemy_attack_d06'),
    ):
        alias(name, target)

    metadata: dict = {
        'version': 2,
        'atlases': [f'atlases/{p.name}' for p in atlas_files],
        'road_tile': 'atlases/road_tile.png',
        'clips': clips,
    }
    # Per-level worlds: backdrop, ground/road/wall tiles and a scenery atlas each.
    metadata['worlds'] = worlds.build_all(OUT, PREVIEWS, pack_atlas)

    meta_path = OUT / 'metadata/animations.json'
    meta_path.parent.mkdir(parents=True, exist_ok=True)
    meta_path.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')

    PREVIEWS.mkdir(parents=True, exist_ok=True)
    save_contact_preview(atlas_files, PREVIEWS / 'atlases-dark.jpg')

    # Save uniform frame strip review for motion & foot pinning inspection
    review_clips = ['idle_front', 'gold_idle_front', 'run', 'run_d04', 'run_d08', 'attack', 'fall', 'cheer', 'enemy', 'enemy_attack', 'enemy_swell', 'boss', 'boss_swell', 'coin']
    cell_view = 96
    max_len = max(len(clips[n]['frames']) for n in review_clips)
    strip = Image.new('RGBA', (max_len * cell_view + 140, len(review_clips) * (cell_view + 22)), (21, 25, 43, 255))
    sdraw = ImageDraw.Draw(strip)
    loaded = {f'atlases/{p.name}': Image.open(p).convert('RGBA') for p in atlas_files}
    for row_idx, cname in enumerate(review_clips):
        cmeta = clips[cname]
        atlas_im = loaded[cmeta['atlas']]
        y0 = row_idx * (cell_view + 22)
        sdraw.text((8, y0 + 36), cname, fill='white')
        sdraw.line([(135, y0 + round(cell_view * 0.90)), (strip.width, y0 + round(cell_view * 0.90))], fill=(255, 110, 60, 140))
        for col_idx, (fx, fy, fw, fh) in enumerate(cmeta['frames']):
            fr = atlas_im.crop((fx, fy, fx + fw, fy + fh)).resize((cell_view, cell_view), Image.Resampling.LANCZOS)
            strip.alpha_composite(fr, (135 + col_idx * cell_view, y0))
    strip.convert('RGB').save(PREVIEWS / 'animation-review.jpg', quality=92)
    save_direction_review(clips, loaded, PREVIEWS / 'directions-review.jpg')

    total_frames = sum(len(c['frames']) for c in clips.values())
    print(f'Packed {len(clips)} clips ({total_frames} frames) across {len(atlas_files)} padded atlases.')
    for p in atlas_files:
        with Image.open(p) as im:
            print(f'  {p.name}: {im.size[0]}x{im.size[1]} ({p.stat().st_size / 1024:.1f} KB)')


if __name__ == '__main__':
    main()
