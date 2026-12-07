"""Procedural 360-degree runner sprites.

Renders a stylised crowd-runner mannequin (round head, pill torso, capsule
limbs) from any heading at the game's camera pitch, so every direction of every
clip shares exactly the same character, scale and ground anchor. Output frames
are straight-alpha RGBA on a fully transparent background.

Coordinates
-----------
Character space: x = character's right, y = up, z = character's forward.
Heading ``yaw`` (radians) turns the character clockwise seen from above:
0 = running straight away from the camera (back view), pi/2 = running to the
screen right, pi = running at the camera (front view), 3pi/2 = screen left.
Direction index ``d`` of ``DIRECTIONS`` maps to ``yaw = d * 2pi / DIRECTIONS``.
"""

from __future__ import annotations

import math

import numpy as np
from PIL import Image
from scipy import ndimage

DIRECTIONS = 16

# Camera pitch (looking down at the road). High enough that heads read as
# separate discs when hundreds of runners pack together.
PITCH = math.radians(34.0)

# Light direction (toward the light) in view space: x right, y up, z depth
# (into the screen). Upper-left, in front of the figures.
_L = np.array([-0.42, 0.78, -0.48])
LIGHT = _L / np.linalg.norm(_L)
_H = LIGHT + np.array([0.0, 0.0, -1.0])
HALF = _H / np.linalg.norm(_H)

SUPERSAMPLE = 3

# Proportions (character units; a standing runner is ~1.95 tall).
PELVIS_Y = 0.97
TORSO_LO, TORSO_HI, TORSO_R = 0.06, 0.34, 0.20
HEAD_Y, HEAD_R = 0.69, 0.275
SHOULDER_X, SHOULDER_Y = 0.20, 0.34
UPPER_ARM, FOREARM, ARM_R, HAND_R = 0.27, 0.25, 0.078, 0.088
HIP_X = 0.098
THIGH, SHIN, LEG_R = 0.40, 0.40, 0.095
FOOT_LEN, FOOT_R = 0.10, 0.082

# Part ids (for internal contour lines between overlapping limbs).
P_TORSO, P_HEAD, P_ARM_L, P_ARM_R, P_LEG_L, P_LEG_R = range(6)


def _rot_x(v: np.ndarray, a: float) -> np.ndarray:
    """Rotate about the x axis: positive tips +y toward +z (forward)."""
    c, s = math.cos(a), math.sin(a)
    return np.array([v[0], v[1] * c - v[2] * s, v[1] * s + v[2] * c])


def _rot_y(v: np.ndarray, a: float) -> np.ndarray:
    """Rotate about the y axis: positive turns +z toward +x (clockwise from above)."""
    c, s = math.cos(a), math.sin(a)
    return np.array([v[0] * c + v[2] * s, v[1], -v[0] * s + v[2] * c])


def _limb(angle: float, length: float, abduct: float = 0.0, side: float = 1.0) -> np.ndarray:
    """Vector of a limb hanging down, swung forward by [angle] (radians) and
    out to the [side] by [abduct]."""
    v = np.array([0.0, -length, 0.0])
    v = _rot_x(v, -angle)  # -angle: swing the hanging limb's end forward (+z)
    c, s = math.cos(abduct), math.sin(abduct)
    return np.array([v[0] * c + side * (-v[1]) * s * 1.0, v[1] * c, v[2]])


class Pose:
    """Joint angles (degrees) and body offsets for one frame."""

    def __init__(self, **kw):
        self.thigh = [0.0, 0.0]  # L, R swing forward
        self.knee = [5.0, 5.0]  # flex (shin swings back)
        self.arm = [4.0, 4.0]  # upper arm swing forward
        self.elbow = [15.0, 15.0]  # flex (forearm swings forward)
        self.abduct = [12.0, 12.0]
        self.lean = 0.0  # torso forward lean
        self.twist = 0.0  # shoulders turn (positive = right shoulder forward)
        self.lift = 0.0  # extra pelvis height above the foot-contact height
        self.tip = 0.0  # whole-body topple about the feet (positive = forward)
        self.head_nod = 0.0
        self.grounded = True
        for k, v in kw.items():
            setattr(self, k, v)


def build_capsules(p: Pose) -> list[tuple[np.ndarray, np.ndarray, float, int]]:
    """Capsules (A, B, radius, part) in character space for pose [p]."""
    caps: list[tuple[np.ndarray, np.ndarray, float, int]] = []
    rad = math.radians
    lean = rad(p.lean)
    twist = rad(p.twist)

    def upper(v: np.ndarray) -> np.ndarray:
        # Upper body local -> pelvis frame: twist about y, then lean forward.
        return _rot_x(_rot_y(v, twist), lean)

    # Legs (pelvis frame, pelvis at origin).
    legs = []
    for i, side in ((0, -1.0), (1, 1.0)):
        hip = np.array([side * HIP_X, 0.0, 0.0])
        th = rad(p.thigh[i])
        knee = hip + _limb(th, THIGH, rad(3.0), side)
        shin_dir = _limb(th - rad(p.knee[i]), SHIN, rad(1.0), side)
        ankle = knee + shin_dir
        # Foot points forward, flattening as the shin swings back.
        foot_tip = ankle + np.array([0.0, -0.03, FOOT_LEN])
        legs.append((hip, knee, ankle, foot_tip, P_LEG_L if i == 0 else P_LEG_R))

    lowest = min(min(a[1], f[1]) for _, _, a, f, _ in legs) - FOOT_R
    pelvis_y = (-lowest if p.grounded else PELVIS_Y) + p.lift
    off = np.array([0.0, pelvis_y, 0.0])

    for hip, knee, ankle, foot_tip, part in legs:
        caps.append((hip + off, knee + off, LEG_R, part))
        caps.append((knee + off, ankle + off, LEG_R * 0.95, part))
        caps.append((ankle + off, foot_tip + off, FOOT_R, part))

    caps.append((upper(np.array([0.0, TORSO_LO, 0.0])) + off, upper(np.array([0.0, TORSO_HI, 0.0])) + off, TORSO_R, P_TORSO))
    head_c = upper(_rot_x(np.array([0.0, HEAD_Y, 0.0]), rad(p.head_nod)))
    caps.append((head_c + off, head_c + off, HEAD_R, P_HEAD))

    for i, side in ((0, -1.0), (1, 1.0)):
        sh = np.array([side * SHOULDER_X, SHOULDER_Y, 0.0])
        a = rad(p.arm[i])
        ab = rad(p.abduct[i])
        elbow = sh + _limb(a, UPPER_ARM, ab, side)
        hand = elbow + _limb(a + rad(p.elbow[i]), FOREARM, ab * 0.6, side)
        part = P_ARM_L if i == 0 else P_ARM_R
        caps.append((upper(sh) + off, upper(elbow) + off, ARM_R, part))
        caps.append((upper(elbow) + off, upper(hand) + off, ARM_R * 0.95, part))
        hc = upper(hand) + off
        caps.append((hc, hc, HAND_R, part))

    if p.tip:
        # Topple the whole figure about its feet.
        tip = rad(p.tip)
        caps = [(_rot_x(a, tip), _rot_x(b, tip), r, part) for a, b, r, part in caps]
        # Slide back so the toppling body stays centred over its anchor.
        torso = [c for c in caps if c[3] == P_TORSO][0]
        back = np.array([0.0, -0.10, (torso[0][2] + torso[1][2]) * 0.28])
        caps = [(a - back, b - back, r, part) for a, b, r, part in caps]
    return caps


# ---------------------------------------------------------------- poses


def run_pose(t: float) -> Pose:
    p = Pose()
    for i, ph in ((0, 0.0), (1, 0.5)):
        w = 2 * math.pi * (t + ph)
        p.thigh[i] = 34.0 * math.sin(w)
        p.knee[i] = 14.0 + 72.0 * max(0.0, math.cos(w)) ** 1.3
        # Arm swings against the same-side leg.
        p.arm[i] = -40.0 * math.sin(w)
        p.elbow[i] = 82.0 + 10.0 * math.sin(w)
        p.abduct[i] = 13.0
    p.lean = 13.0
    p.twist = -9.0 * math.sin(2 * math.pi * t)
    p.lift = 0.045 * (0.5 + 0.5 * math.cos(4 * math.pi * (t - 0.12)))
    p.head_nod = -5.0
    return p


def idle_pose(t: float) -> Pose:
    b = math.sin(2 * math.pi * t)
    return Pose(
        thigh=[3.0, -3.0],
        knee=[6.0 + 3 * b, 6.0 + 3 * b],
        arm=[6.0 + 3 * b, 6.0 - 3 * b],
        elbow=[22.0, 22.0],
        abduct=[15.0 + 2 * b, 15.0 + 2 * b],
        lean=2.0,
        lift=-0.012 * (0.5 + 0.5 * b),
    )


def attack_pose(t: float) -> Pose:
    # Alternating punches; the right fist lands at t = .62 (the renderer's
    # impact phase), the left half a cycle earlier.
    c = math.cos(2 * math.pi * (t - 0.62))
    pr, pl = max(0.0, c) ** 1.5, max(0.0, -c) ** 1.5
    guard_a, guard_e = 38.0, 112.0
    punch_a, punch_e = 84.0, 6.0
    return Pose(
        thigh=[22.0, -18.0],
        knee=[26.0, 18.0],
        arm=[guard_a + (punch_a - guard_a) * pl, guard_a + (punch_a - guard_a) * pr],
        elbow=[guard_e + (punch_e - guard_e) * pl, guard_e + (punch_e - guard_e) * pr],
        abduct=[10.0, 10.0],
        lean=17.0,
        twist=-16.0 * (pr - pl),
        lift=-0.03,
    )


def fall_pose(t: float) -> Pose:
    e = 1 - (1 - t) ** 2
    return Pose(
        thigh=[12.0 + 30 * e, -8.0 + 34 * e],
        knee=[18.0 + 40 * e, 28.0 + 30 * e],
        arm=[30.0 + 120 * e, 20.0 + 140 * e],
        elbow=[30.0, 40.0],
        abduct=[30.0 - 70 * e, 30.0 - 70 * e],
        lean=-6.0,
        tip=62.0 * e,
        lift=0.05 * math.sin(math.pi * t),
    )


def cheer_pose(t: float) -> Pose:
    j = abs(math.sin(math.pi * t))
    w = math.sin(2 * math.pi * t)
    return Pose(
        thigh=[8.0 + 10 * j, 8.0 + 10 * j],
        knee=[14.0 + 26 * j, 14.0 + 26 * j],
        arm=[158.0 + 10 * w, 158.0 - 10 * w],
        elbow=[18.0, 18.0],
        abduct=[-26.0, -26.0],
        lean=-3.0,
        lift=0.14 * j,
    )


# ---------------------------------------------------------------- raster


def _to_view(v: np.ndarray, yaw: float) -> np.ndarray:
    w = _rot_y(v, yaw)
    c, s = math.cos(PITCH), math.sin(PITCH)
    return np.array([w[0], w[1] * c + w[2] * s, -w[1] * s + w[2] * c])


class Frame:
    """Geometry buffers of one rendered pose (shared by every colourway)."""

    def __init__(self, cover: np.ndarray, shade: np.ndarray, spec: np.ndarray, ink: np.ndarray, outline: np.ndarray):
        self.cover = cover
        self.shade = shade
        self.spec = spec
        self.ink = ink
        self.outline = outline


def render_geometry(pose: Pose, yaw: float, cell: int, px_per_unit: float, anchor=(0.5, 0.86)) -> Frame:
    ss = SUPERSAMPLE
    W = H = cell * ss
    scale = px_per_unit * ss
    cx, cy = anchor[0] * W, anchor[1] * H
    depth = np.full((H, W), np.inf, dtype=np.float32)
    nrm = np.zeros((H, W, 3), dtype=np.float32)
    height = np.zeros((H, W), dtype=np.float32)
    part = np.full((H, W), -1, dtype=np.int8)

    for a_c, b_c, r, pid in build_capsules(pose):
        a = _to_view(a_c, yaw)
        b = _to_view(b_c, yaw)
        ax, ay = cx + a[0] * scale, cy - a[1] * scale
        bx, by = cx + b[0] * scale, cy - b[1] * scale
        rp = r * scale
        x0 = max(0, int(math.floor(min(ax, bx) - rp - 1)))
        x1 = min(W, int(math.ceil(max(ax, bx) + rp + 2)))
        y0 = max(0, int(math.floor(min(ay, by) - rp - 1)))
        y1 = min(H, int(math.ceil(max(ay, by) + rp + 2)))
        if x0 >= x1 or y0 >= y1:
            continue
        ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float64)
        xs += 0.5
        ys += 0.5
        # Exact orthographic ray (+z) vs capsule intersection, in pixels with
        # y flipped to point up so normals come out in view space.
        A = np.array([ax, -ay, a[2] * scale])
        B = np.array([bx, -by, b[2] * scale])
        ba = B - A
        baba = float(ba @ ba)
        ox, oy = xs - A[0], -ys - A[1]
        oz = -A[2] - 1e4  # ray origin far in front of the camera
        if baba < 1e-9:
            bz = oz
            cc = ox * ox + oy * oy + bz * bz - rp * rp
            hh = bz * bz - cc
            hit = hh >= 0
            tt = -bz - np.sqrt(np.maximum(hh, 0))
        else:
            bard = ba[2]
            baoa = ba[0] * ox + ba[1] * oy + ba[2] * oz
            rdoa = oz
            oaoa = ox * ox + oy * oy + oz * oz
            qa = baba - bard * bard
            qb = baba * rdoa - baoa * bard
            qc = baba * oaoa - baoa * baoa - rp * rp * baba
            hh = qb * qb - qa * qc
            tt = np.full(xs.shape, np.inf)
            hit = np.zeros(xs.shape, dtype=bool)
            if abs(qa) > 1e-9:
                tc = (-qb - np.sqrt(np.maximum(hh, 0))) / qa
                yv = baoa + tc * bard
                body = (hh >= 0) & (yv > 0) & (yv < baba)
                tt = np.where(body, tc, tt)
                hit |= body
            else:
                yv = baoa
            # End caps.
            for cap in (0, 1):
                cx_, cy_, cz_ = (ox, oy, oz) if cap == 0 else (ox - ba[0], oy - ba[1], oz - ba[2])
                b2 = cz_
                c2 = cx_ * cx_ + cy_ * cy_ + cz_ * cz_ - rp * rp
                h2 = b2 * b2 - c2
                t2 = -b2 - np.sqrt(np.maximum(h2, 0))
                ok = (h2 >= 0) & (t2 < tt)
                tt = np.where(ok, t2, tt)
                hit |= ok
        pz = oz + tt  # relative to A[2]
        px_, py_ = ox, oy
        hproj = np.clip((px_ * ba[0] + py_ * ba[1] + pz * ba[2]) / max(baba, 1e-9), 0, 1)
        nx = (px_ - hproj * ba[0]) / rp
        ny = (py_ - hproj * ba[1]) / rp
        nz = (pz - hproj * ba[2]) / rp
        best_z = np.where(hit, pz + A[2], np.inf).astype(np.float32)
        best_n = np.stack([nx, ny, nz], axis=-1).astype(np.float32)
        best_h = (a_c[1] + hproj * (b_c[1] - a_c[1])).astype(np.float32)
        sub = depth[y0:y1, x0:x1]
        win = best_z < sub
        sub[win] = best_z[win]
        nrm[y0:y1, x0:x1][win] = best_n[win]
        height[y0:y1, x0:x1][win] = best_h[win]
        part[y0:y1, x0:x1][win] = pid

    cover = np.isfinite(depth)
    n = nrm
    ndl = n @ LIGHT
    wrap = np.clip((ndl + 0.38) / 1.38, 0, 1)
    shade = 0.40 + 0.74 * wrap
    facing = np.clip(-n[..., 2], 0, 1)
    shade *= 1.0 - 0.34 * (1.0 - facing) ** 2.2  # rim darkening
    shade *= 0.80 + 0.20 * np.clip(height / 0.55, 0, 1)  # ground occlusion
    shade += 0.10 * np.clip(n[..., 1], 0, 1)  # sky fill on tops (heads read)
    spec = 0.30 * np.clip(n @ HALF, 0, 1) ** 26

    # Internal contour where an overlapping limb sits well in front of what
    # is behind it (arm over torso, leg over leg).
    ink = np.zeros((H, W), dtype=bool)
    dz = 0.11 * scale
    for sy, sx in ((0, 1), (1, 0), (1, 1), (1, -1)):
        pa = part
        pb = np.roll(np.roll(part, sy, 0), sx, 1)
        da = depth
        db = np.roll(np.roll(depth, sy, 0), sx, 1)
        with np.errstate(invalid='ignore'):
            diff = np.where(np.isfinite(da) & np.isfinite(db), da - db, 0)
        edge = cover & (pb >= 0) & (pa != pb) & (np.abs(diff) > dz)
        # Ink the farther pixel so the nearer limb keeps its full shape.
        ink |= edge & (da > db)
        ink |= np.roll(np.roll(edge & (db > da), -sy, 0), -sx, 1)
    ink = ndimage.binary_dilation(ink, iterations=1) & cover

    # Silhouette outline (outside the figure), ~1.1 px at final size.
    r_out = 1.15 * ss
    yy, xx = np.mgrid[-3:4, -3:4]
    disk = (xx * xx + yy * yy) <= r_out * r_out
    outline = ndimage.binary_dilation(cover, structure=disk) & ~cover
    return Frame(cover, shade.astype(np.float32), spec.astype(np.float32), ink, outline)


def colorize(frame: Frame, rgb: tuple[int, int, int]) -> Image.Image:
    ss = SUPERSAMPLE
    base = np.array(rgb, dtype=np.float32) / 255.0
    col = base[None, None, :] * frame.shade[..., None]
    # Lift saturated bases toward white on the lit side so they don't clip flat.
    col = col + frame.spec[..., None] + np.clip(frame.shade[..., None] - 1.0, 0, None) * (1 - base) * 0.35
    ink_col = base * 0.46
    line_col = base * 0.34
    col = np.where(frame.ink[..., None], col * 0.35 + ink_col * 0.65, col)
    alpha = frame.cover.astype(np.float32)
    col = np.where(frame.outline[..., None], line_col, col)
    alpha = np.where(frame.outline, 0.92, alpha)
    col = np.clip(col, 0, 1)
    # Premultiplied box downsample, then un-premultiply: clean edges, no halo.
    H, W = alpha.shape
    pm = col * alpha[..., None]
    pm = pm.reshape(H // ss, ss, W // ss, ss, 3).mean(axis=(1, 3))
    a = alpha.reshape(H // ss, ss, W // ss, ss).mean(axis=(1, 3))
    rgb_out = np.where(a[..., None] > 1e-4, pm / np.maximum(a[..., None], 1e-4), 0)
    out = np.dstack([np.clip(rgb_out * 255 + 0.5, 0, 255), np.clip(a * 255 + 0.5, 0, 255)]).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    return Image.fromarray(out, 'RGBA')


def yaw_of(direction: int) -> float:
    return direction * 2 * math.pi / DIRECTIONS


CLIP_SPECS = {
    # name: (pose fn, frames, fps, loop)
    'run': (run_pose, 12, 28, True),
    'idle': (idle_pose, 4, 6, True),
    'attack': (attack_pose, 6, 12, True),
    'fall': (fall_pose, 6, 14, False),
    'cheer': (cheer_pose, 6, 12, True),
}


def render_clip_geometry(kind: str, direction: int, cell: int, px_per_unit: float) -> list[Frame]:
    fn, count, _, loop = CLIP_SPECS[kind]
    out = []
    for k in range(count):
        t = k / count if loop else k / max(1, count - 1)
        out.append(render_geometry(fn(t), yaw_of(direction), cell, px_per_unit))
    return out
