"""Fifteen original costumed runner characters, rendered from 16 headings.

Every character shares the mannequin skeleton (``mannequin.build_capsules``),
its poses, clip specs and camera, so all of them animate, turn and stand on
the ground exactly like the classic runner. On top of the body each design
adds per-part materials (suit, trousers, boots, gloves, hair) and accessories
attached to the posed joints: helmets, hoods, hats, horns, capes, armour
plates, visors, crystal and flame shells.

The rasterizer is a small orthographic ray caster over two primitive kinds:
capsules (spheres when both ends coincide) and flat triangles (capes, brims,
facets). It supersamples 3x and downsamples with premultiplied alpha, giving
clean edges with a thin dark silhouette line.

Frames are ``CELL_W`` x ``CELL_H`` (taller than wide so plumes, horns and
raised arms never clip) with the ground anchor at ``ANCHOR``.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Callable

import numpy as np
from PIL import Image
from scipy import ndimage

import mannequin as mq

CELL_W, CELL_H = 120, 144
PPU = 48.0  # same pixels-per-unit as the classic runner sheet
# Ground sits at the same pixel row as the classic 120x120 sheet (0.86 * 120).
ANCHOR = (0.5, (0.86 * 120 + (CELL_H - 120)) / CELL_H)
SS = mq.SUPERSAMPLE

Vec = np.ndarray


def _n(v: Vec) -> Vec:
    n = float(np.linalg.norm(v))
    return v / n if n > 1e-9 else v


def hexrgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip('#')
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


@dataclass(frozen=True)
class Mat:
    rgb: tuple[int, int, int]
    spec: float = 0.22
    gloss: float = 24.0
    emissive: float = 0.0
    metal: bool = False
    rim: float = 0.0  # glassy edge brightening (ice, crystal)

    @staticmethod
    def of(h: str, **kw) -> 'Mat':
        return Mat(hexrgb(h), **kw)


# --------------------------------------------------------------------- rig


class Rig:
    """Posed joints and the upper-body frame (right / up / forward)."""

    def __init__(self, pose: mq.Pose):
        c = mq.build_capsules(pose)
        self.hip = [c[0][0], c[3][0]]
        self.knee = [c[0][1], c[3][1]]
        self.ankle = [c[1][1], c[4][1]]
        self.toe = [c[2][1], c[5][1]]
        self.pelvis = c[6][0]
        self.chest = c[6][1]
        self.head = c[7][0]
        self.shoulder = [c[8][0], c[11][0]]
        self.elbow = [c[8][1], c[11][1]]
        self.hand = [c[10][0], c[13][0]]
        up = _n(self.chest - self.pelvis)
        right = self.shoulder[1] - self.shoulder[0]
        right = _n(right - up * float(right @ up))
        self.up, self.right = up, right
        self.fwd = _n(np.cross(right, up))
        # Ground frame of the hips (stays upright while the torso leans).
        self.leg_up = _n(self.pelvis - (self.ankle[0] + self.ankle[1]) / 2)

    def at(self, base: Vec, x: float = 0.0, y: float = 0.0, z: float = 0.0) -> Vec:
        return base + self.right * x + self.up * y + self.fwd * z

    def head_at(self, x: float = 0.0, y: float = 0.0, z: float = 0.0) -> Vec:
        return self.at(self.head, x, y, z)


# ---------------------------------------------------------------- builder


class Build:
    """Collects primitives: ('cap', a, b, r, mat, group) / ('tri', p0, p1, p2, mat, group)."""

    G_TORSO, G_HEAD, G_ARM_L, G_ARM_R, G_LEG_L, G_LEG_R, G_CAPE, G_BACK = range(8)

    def __init__(self) -> None:
        self.prims: list[tuple] = []
        self.mats: list[Mat] = []
        self._mat_ids: dict[Mat, int] = {}

    def mid(self, m: Mat) -> int:
        if m not in self._mat_ids:
            self._mat_ids[m] = len(self.mats)
            self.mats.append(m)
        return self._mat_ids[m]

    def cap(self, a: Vec, b: Vec, r: float, m: Mat, g: int) -> None:
        self.prims.append(('cap', np.asarray(a, float), np.asarray(b, float), float(r), self.mid(m), g))

    def ball(self, c: Vec, r: float, m: Mat, g: int) -> None:
        self.cap(c, c, r, m, g)

    def chain(self, pts: list[Vec], radii: list[float], m: Mat, g: int) -> None:
        for i in range(len(pts) - 1):
            self.cap(pts[i], pts[i + 1], radii[min(i, len(radii) - 1)], m, g)

    def tri(self, p0: Vec, p1: Vec, p2: Vec, m: Mat, g: int) -> None:
        self.prims.append(('tri', np.asarray(p0, float), np.asarray(p1, float), np.asarray(p2, float), self.mid(m), g))

    def quad(self, p0: Vec, p1: Vec, p2: Vec, p3: Vec, m: Mat, g: int) -> None:
        self.tri(p0, p1, p2, m, g)
        self.tri(p0, p2, p3, m, g)

    def fan(self, center: Vec, ring: list[Vec], m: Mat, g: int) -> None:
        for i in range(len(ring)):
            self.tri(center, ring[i], ring[(i + 1) % len(ring)], m, g)

    def pyramid(self, base: Vec, axis: Vec, radius: float, height: float, m: Mat, g: int, sides: int = 4, spin: float = 0.0) -> None:
        axis = _n(np.asarray(axis, float))
        t = _n(np.cross(axis, [0.31, 0.83, 0.47]))
        s = np.cross(axis, t)
        ring = [
            base + (t * math.cos(spin + 2 * math.pi * k / sides) + s * math.sin(spin + 2 * math.pi * k / sides)) * radius
            for k in range(sides)
        ]
        apex = base + axis * height
        for k in range(sides):
            self.tri(ring[k], ring[(k + 1) % sides], apex, m, g)
        self.fan(base - axis * 0.001, ring, m, g)

    def box(self, c: Vec, ax: Vec, ay: Vec, az: Vec, m: Mat, g: int) -> None:
        """Oriented box with half-extent vectors ax, ay, az."""
        corners = {}
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    corners[(sx, sy, sz)] = c + ax * sx + ay * sy + az * sz
        k = corners
        for face in (
            [(-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)],
            [(1, -1, -1), (-1, -1, -1), (-1, 1, -1), (1, 1, -1)],
            [(1, -1, 1), (1, -1, -1), (1, 1, -1), (1, 1, 1)],
            [(-1, -1, -1), (-1, -1, 1), (-1, 1, 1), (-1, 1, -1)],
            [(-1, 1, 1), (1, 1, 1), (1, 1, -1), (-1, 1, -1)],
            [(-1, -1, -1), (1, -1, -1), (1, -1, 1), (-1, -1, 1)],
        ):
            self.quad(*(k[f] for f in face), m, g)

    def ring(self, center: Vec, u: Vec, v: Vec, radius: float, tube: float, m: Mat, g: int, segs: int = 12, arc: float = 2 * math.pi, start: float = 0.0) -> None:
        pts = [center + (u * math.cos(start + arc * k / segs) + v * math.sin(start + arc * k / segs)) * radius for k in range(segs + 1)]
        self.chain(pts, [tube], m, g)


# ----------------------------------------------------------------- styles


@dataclass
class Style:
    skin: Mat
    shirt: Mat
    pants: Mat
    shoes: Mat
    outline: tuple[int, int, int]
    sleeves: str = 'long'  # long | short
    arms: Mat | None = None  # sleeve colour when it differs from the shirt
    gloves: Mat | None = None  # None -> bare hands (skin)
    boots: Mat | None = None  # None -> trousers down to the shoes
    belt: Mat | None = None
    hair: Mat | None = None
    head: Mat | None = None  # whole head material (masks, robots, skulls)
    eyes: bool = True
    torso_r: float = 1.0
    limb_r: float = 1.0
    head_r: float = 1.0


EYE = Mat.of('#1a1830', spec=0.55, gloss=40)
SKIN = Mat.of('#f5c49c', spec=0.10)
SKIN_DARK = Mat.of('#c98d62', spec=0.10)
WHITE = Mat.of('#f4f6fb', spec=0.25)
BLACK = Mat.of('#26242e', spec=0.30, gloss=30)
GOLD = Mat.of('#f6bf2a', spec=0.75, gloss=34, metal=True)
STEEL = Mat.of('#97a6bd', spec=0.8, gloss=38, metal=True)
LEATHER = Mat.of('#7a4a2a', spec=0.12)


def body(b: Build, r: Rig, s: Style) -> None:
    """The shared figure, dressed in [s]."""
    G = Build
    lr = s.limb_r
    for i, g in ((0, G.G_LEG_L), (1, G.G_LEG_R)):
        knee, ankle = r.knee[i], r.ankle[i]
        b.cap(r.hip[i], knee, mq.LEG_R * lr, s.pants, g)
        cuff = knee + (ankle - knee) * 0.45
        b.cap(knee, cuff, mq.LEG_R * 0.95 * lr, s.pants, g)
        b.cap(cuff, ankle, mq.LEG_R * (1.04 if s.boots else 0.95) * lr, s.boots or s.pants, g)
        b.cap(ankle, r.toe[i], mq.FOOT_R * (1.05 if s.boots else 1.0), s.shoes, g)
    b.cap(r.hip[0], r.hip[1], 0.125 * s.torso_r, s.pants, G.G_TORSO)
    b.cap(r.pelvis, r.chest, mq.TORSO_R * s.torso_r, s.shirt, G.G_TORSO)
    if s.belt:
        b.cap(r.at(r.pelvis, y=0.035), r.at(r.pelvis, y=0.085), mq.TORSO_R * s.torso_r + 0.014, s.belt, G.G_TORSO)
    head_m = s.head or s.skin
    b.ball(r.head, mq.HEAD_R * s.head_r, head_m, G.G_HEAD)
    if s.hair:
        b.ball(r.head_at(0, 0.055, -0.05), mq.HEAD_R * s.head_r * 1.03, s.hair, G.G_HEAD)
    if s.eyes:
        for side in (-1, 1):
            b.ball(r.head_at(side * 0.098, 0.02, 0.238 * s.head_r), 0.043, EYE, G.G_HEAD)
    arm_m = s.arms or s.shirt
    for i, g in ((0, G.G_ARM_L), (1, G.G_ARM_R)):
        sh, el, hd = r.shoulder[i], r.elbow[i], r.hand[i]
        b.cap(sh, el, mq.ARM_R * lr, arm_m, g)
        wrist = el + (hd - el) * 0.72
        fore = arm_m if s.sleeves == 'long' else s.skin
        b.cap(el, wrist, mq.ARM_R * 0.95 * lr, fore, g)
        if s.gloves:
            b.cap(wrist, hd, mq.ARM_R * 1.08 * lr, s.gloves, g)
            b.ball(hd, mq.HAND_R * 1.05 * lr, s.gloves, g)
        else:
            b.cap(wrist, hd, mq.ARM_R * 0.9 * lr, s.skin, g)
            b.ball(hd, mq.HAND_R * lr, s.skin, g)


def cape(b: Build, r: Rig, m: Mat, t: float, kind: str, length: float = 0.55, width: float = 0.26) -> None:
    """Two-segment cape hanging from the shoulders, swept back by motion."""
    sweep = {'run': 0.30 + 0.05 * math.sin(4 * math.pi * t), 'attack': 0.16, 'fall': 0.22, 'cheer': 0.10}.get(kind, 0.05)
    flutter = 0.03 * math.sin(2 * math.pi * t * 2 + 1.0) if kind == 'run' else 0.0
    top = [r.at(r.chest, sx * 0.15, 0.03, -0.17) for sx in (-1, 1)]
    mid = [r.at(r.pelvis, sx * (width - 0.02), 0.05, -0.23 - sweep * 0.45 + sx * flutter) for sx in (-1, 1)]
    bot = [r.at(r.pelvis, sx * width, -length + sweep * 0.5, -0.24 - sweep - sx * flutter) for sx in (-1, 1)]
    b.quad(top[0], top[1], mid[1], mid[0], m, Build.G_CAPE)
    b.quad(mid[0], mid[1], bot[1], bot[0], m, Build.G_CAPE)
    # Collar roll across the shoulders.
    b.cap(top[0], top[1], 0.05, m, Build.G_CAPE)


def shoulder_pads(b: Build, r: Rig, m: Mat, size: float = 0.115, g_offset: float = 0.0) -> None:
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        sh = r.shoulder[i]
        b.ball(r.at(sh, (-1 if i == 0 else 1) * 0.02, 0.02 + g_offset, 0), size, m, g)


# -------------------------------------------------------------- characters


def _classic(b: Build, r: Rig, t: float, kind: str) -> Style:
    s = Style(
        skin=SKIN, shirt=Mat.of('#2f86f6'), pants=Mat.of('#1d3f8f'), shoes=WHITE,
        outline=hexrgb('#0c1d48'), sleeves='short', hair=Mat.of('#5a3418', spec=0.18),
        belt=Mat.of('#18306e'),
    )
    body(b, r, s)
    # Cap with a peak.
    capm = Mat.of('#2f86f6')
    b.ball(r.head_at(0, 0.10, -0.02), mq.HEAD_R * 1.02, capm, Build.G_HEAD)
    b.fan(r.head_at(0, 0.11, 0.16), [r.head_at(x, 0.11 - abs(x) * 0.1, 0.16 + z) for x, z in ((-0.2, 0.0), (-0.12, 0.17), (0.0, 0.22), (0.12, 0.17), (0.2, 0.0))], capm, Build.G_HEAD)
    return s


def _hero(b: Build, r: Rig, t: float, kind: str) -> Style:
    red = Mat.of('#e23a3a', spec=0.28)
    s = Style(
        skin=SKIN, shirt=red, pants=Mat.of('#2346b8'), shoes=Mat.of('#e23a3a'), boots=red,
        outline=hexrgb('#4a0b12'), gloves=GOLD, belt=GOLD, hair=Mat.of('#2b1a10', spec=0.2),
    )
    cape(b, r, Mat.of('#c7202e', spec=0.15), t, kind)
    body(b, r, s)
    # Chest star emblem.
    c = r.at(r.chest, 0, -0.07, mq.TORSO_R + 0.012)
    pts = []
    for k in range(10):
        a = math.pi / 2 + k * math.pi / 5
        rad = 0.085 if k % 2 == 0 else 0.038
        pts.append(c + r.right * math.cos(a) * rad + r.up * math.sin(a) * rad)
    b.fan(c + r.fwd * 0.004, pts, GOLD, Build.G_TORSO)
    # Eye mask.
    b.cap(r.head_at(-0.13, 0.03, 0.215), r.head_at(0.13, 0.03, 0.215), 0.055, Mat.of('#b81828'), Build.G_HEAD)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.098, 0.03, 0.262), 0.036, WHITE, Build.G_HEAD)
    return s


def _ranger(b: Build, r: Rig, t: float, kind: str) -> Style:
    green = Mat.of('#2f9a4a', spec=0.14)
    s = Style(
        skin=SKIN, shirt=green, pants=Mat.of('#6b4a2b'), shoes=Mat.of('#4a2f1a'), boots=Mat.of('#5a3a20'),
        outline=hexrgb('#0f2a14'), belt=LEATHER, gloves=Mat.of('#5a3a20'),
    )
    cape(b, r, Mat.of('#237a3a', spec=0.1), t, kind, length=0.62)
    body(b, r, s)
    # Hood: shell behind and over the head, face left open, with a point.
    hood = Mat.of('#28883f', spec=0.12)
    b.ball(r.head_at(0, 0.035, -0.075), mq.HEAD_R * 1.11, hood, Build.G_HEAD)
    b.chain([r.head_at(0, 0.16, -0.20), r.head_at(0, 0.10, -0.36), r.head_at(0, 0.02, -0.44)], [0.09, 0.055], hood, Build.G_HEAD)
    # Quiver across the back.
    b.cap(r.at(r.chest, -0.14, -0.20, -0.24), r.at(r.chest, 0.12, 0.16, -0.25), 0.06, LEATHER, Build.G_BACK)
    for k in range(3):
        b.cap(r.at(r.chest, 0.09 + k * 0.03, 0.15, -0.25), r.at(r.chest, 0.12 + k * 0.03, 0.25, -0.26), 0.018, Mat.of('#f2e6c8'), Build.G_BACK)
    return s


def _guard(b: Build, r: Rig, t: float, kind: str) -> Style:
    dark = Mat.of('#4a3a24', spec=0.2)
    s = Style(
        skin=SKIN, shirt=GOLD, pants=dark, shoes=GOLD, boots=GOLD, outline=hexrgb('#4a2c00'),
        gloves=GOLD, belt=Mat.of('#b22a2a'), eyes=False, torso_r=1.05, arms=GOLD,
    )
    body(b, r, s)
    shoulder_pads(b, r, GOLD, 0.125)
    # Helmet with visor slit and a red crest.
    helm_c = r.head_at(0, 0.02, 0)
    b.ball(helm_c, 0.300, GOLD, Build.G_HEAD)
    slit = [r.head_at(x, 0.0, math.sqrt(max(0.0, 0.30 ** 2 - x * x)) - 0.008) for x in (-0.16, -0.08, 0.0, 0.08, 0.16)]
    b.chain(slit, [0.034], Mat.of('#1a1208', spec=0.5), Build.G_HEAD)
    crest = Mat.of('#d8262e', spec=0.15)
    b.chain([r.head_at(0, 0.27, 0.14), r.head_at(0, 0.36, 0.0), r.head_at(0, 0.34, -0.16), r.head_at(0, 0.22, -0.30)], [0.055, 0.06, 0.05], crest, Build.G_HEAD)
    # Chest plate rim.
    b.ring(r.at(r.chest, 0, -0.02, 0), r.right, r.fwd, mq.TORSO_R * 1.05 + 0.01, 0.018, Mat.of('#fff0a0', spec=0.8, metal=True), Build.G_TORSO, segs=14)
    return s


def _ninja(b: Build, r: Rig, t: float, kind: str) -> Style:
    suit = Mat.of('#2a2838', spec=0.22, gloss=20)
    purple = Mat.of('#8b3cf0', spec=0.25)
    s = Style(
        skin=SKIN, shirt=suit, pants=suit, shoes=Mat.of('#1c1b26'), boots=Mat.of('#1c1b26'),
        outline=hexrgb('#0c0b14'), gloves=Mat.of('#1c1b26'), belt=purple, head=suit, eyes=False,
    )
    body(b, r, s)
    # Eye band of skin with eyes, headband with trailing tails.
    b.cap(r.head_at(-0.15, 0.035, 0.205), r.head_at(0.15, 0.035, 0.205), 0.07, SKIN, Build.G_HEAD)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.09, 0.035, 0.262), 0.036, EYE, Build.G_HEAD)
    hb_c = r.head_at(0, 0.10, 0)
    b.ring(hb_c, r.right, r.fwd, 0.262, 0.04, purple, Build.G_HEAD, segs=16)
    sway = 0.06 * math.sin(2 * math.pi * t * 2) if kind == 'run' else 0.0
    knot = r.head_at(0, 0.10, -0.27)
    for side in (-1, 1):
        b.chain([knot, r.head_at(side * 0.08, 0.06 + sway, -0.42), r.head_at(side * 0.13, 0.0 - sway, -0.56)], [0.03, 0.026], purple, Build.G_HEAD)
    # Sword hilt over the shoulder.
    b.cap(r.at(r.chest, -0.16, -0.24, -0.23), r.at(r.chest, 0.14, 0.22, -0.23), 0.032, BLACK, Build.G_BACK)
    b.cap(r.at(r.chest, 0.14, 0.22, -0.23), r.at(r.chest, 0.21, 0.33, -0.23), 0.026, purple, Build.G_BACK)
    return s


def _robot(b: Build, r: Rig, t: float, kind: str) -> Style:
    body_m = Mat.of('#c9d3e2', spec=0.7, gloss=36, metal=True)
    joint = Mat.of('#59657a', spec=0.5, metal=True)
    glow = Mat.of('#3ef0ff', emissive=0.9, spec=0.3)
    s = Style(
        skin=joint, shirt=body_m, pants=joint, shoes=Mat.of('#59657a', spec=0.5, metal=True), boots=body_m,
        outline=hexrgb('#1a2433'), gloves=joint, belt=Mat.of('#f08a24', spec=0.4), head=body_m, eyes=False,
        arms=body_m, torso_r=1.06,
    )
    body(b, r, s)
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        b.ball(r.elbow[i], mq.ARM_R * 1.18, joint, g)
    for i, g in ((0, Build.G_LEG_L), (1, Build.G_LEG_R)):
        b.ball(r.knee[i], mq.LEG_R * 1.12, joint, g)
    # Boxy head with a glowing visor and an antenna.
    hc = r.head_at(0, 0.02, 0)
    b.box(hc, r.right * 0.235, r.up * 0.215, r.fwd * 0.22, body_m, Build.G_HEAD)
    b.box(r.head_at(0, 0.04, 0.215), r.right * 0.17, r.up * 0.065, r.fwd * 0.02, glow, Build.G_HEAD)
    b.cap(r.head_at(0, 0.215, 0), r.head_at(0, 0.36, -0.02), 0.022, joint, Build.G_HEAD)
    b.ball(r.head_at(0, 0.39, -0.02), 0.05, Mat.of('#ff3b4e', emissive=0.6), Build.G_HEAD)
    for side in (-1, 1):
        b.cap(r.head_at(side * 0.235, 0.0, 0), r.head_at(side * 0.27, 0.0, 0), 0.07, joint, Build.G_HEAD)
    # Chest light panel.
    c = r.at(r.chest, 0, -0.08, mq.TORSO_R * 1.06 + 0.006)
    b.quad(c - r.right * 0.08 - r.up * 0.05, c + r.right * 0.08 - r.up * 0.05, c + r.right * 0.08 + r.up * 0.05, c - r.right * 0.08 + r.up * 0.05, glow, Build.G_TORSO)
    return s


def _knight(b: Build, r: Rig, t: float, kind: str) -> Style:
    blue = Mat.of('#2453c9', spec=0.2)
    s = Style(
        skin=SKIN, shirt=blue, pants=STEEL, shoes=STEEL, boots=STEEL, outline=hexrgb('#101c3a'),
        gloves=STEEL, belt=LEATHER, eyes=False, arms=STEEL,
    )
    cape(b, r, Mat.of('#1f44b0', spec=0.12), t, kind, length=0.6)
    body(b, r, s)
    shoulder_pads(b, r, STEEL, 0.12)
    # Great helm, visor, plume.
    b.ball(r.head_at(0, 0.02, 0), 0.298, STEEL, Build.G_HEAD)
    slit = [r.head_at(x, 0.01, math.sqrt(max(0.0, 0.298 ** 2 - x * x)) - 0.008) for x in (-0.15, -0.075, 0.0, 0.075, 0.15)]
    b.chain(slit, [0.03], Mat.of('#121620', spec=0.5), Build.G_HEAD)
    b.cap(r.head_at(0, -0.12, 0.27), r.head_at(0, 0.2, 0.22), 0.022, Mat.of('#e0e8f4', spec=0.9, metal=True), Build.G_HEAD)
    plume = Mat.of('#3f8cff', spec=0.12)
    sway = 0.04 * math.sin(2 * math.pi * t * 2) if kind == 'run' else 0.0
    b.chain([r.head_at(0, 0.29, 0.02), r.head_at(0, 0.42, -0.06), r.head_at(0, 0.45 + sway, -0.20), r.head_at(0, 0.38 + sway, -0.34)], [0.07, 0.075, 0.06], plume, Build.G_HEAD)
    # Tabard cross.
    c = r.at(r.chest, 0, -0.08, mq.TORSO_R + 0.01)
    w = Mat.of('#f2f4fa', spec=0.15)
    b.quad(c - r.right * 0.025 - r.up * 0.1, c + r.right * 0.025 - r.up * 0.1, c + r.right * 0.025 + r.up * 0.1, c - r.right * 0.025 + r.up * 0.1, w, Build.G_TORSO)
    b.quad(c - r.right * 0.08 + r.up * 0.0, c + r.right * 0.08 + r.up * 0.0, c + r.right * 0.08 + r.up * 0.05, c - r.right * 0.08 + r.up * 0.05, w, Build.G_TORSO)
    return s


def _pirate(b: Build, r: Rig, t: float, kind: str) -> Style:
    coat = Mat.of('#c8323a', spec=0.18)
    s = Style(
        skin=SKIN, shirt=coat, pants=Mat.of('#f0e6d0'), shoes=BLACK, boots=BLACK,
        outline=hexrgb('#3a0c10'), belt=Mat.of('#2b1a10'), hair=Mat.of('#2b1a10'),
    )
    body(b, r, s)
    # Coat tails.
    for side in (-1, 1):
        b.quad(r.at(r.pelvis, side * 0.04, 0.06, -0.18), r.at(r.pelvis, side * 0.2, 0.06, -0.12),
               r.at(r.pelvis, side * 0.22, -0.30, -0.18), r.at(r.pelvis, side * 0.05, -0.30, -0.24), coat, Build.G_TORSO)
    # Gold buttons.
    for k in range(3):
        b.ball(r.at(r.chest, 0.06, -0.02 - k * 0.08, mq.TORSO_R - 0.01), 0.022, GOLD, Build.G_TORSO)
    # Eye patch and strap, beard.
    b.ball(r.head_at(0.098, 0.03, 0.245), 0.06, BLACK, Build.G_HEAD)
    b.ring(r.head_at(0, 0.06, 0), r.right, _n(r.fwd + r.up * 0.25), 0.272, 0.013, BLACK, Build.G_HEAD, segs=12)
    b.ball(r.head_at(0, -0.17, 0.12), 0.15, Mat.of('#3b2414', spec=0.1), Build.G_HEAD)
    # Tricorn: dark brim with three raised corners, round crown, gold trim.
    hat = Mat.of('#15131b', spec=0.35, gloss=26)
    c = r.head_at(0, 0.16, -0.01)
    ring = []
    for k in range(18):
        a = 2 * math.pi * k / 18 + math.pi / 2
        corner = max(0.0, math.cos(3 * (a - math.pi / 2))) ** 3
        rad = 0.31 + 0.14 * corner
        ring.append(c + (r.right * math.cos(a) + r.fwd * math.sin(a)) * rad + r.up * (0.10 * corner))
    b.fan(c, ring, hat, Build.G_HEAD)
    b.cap(r.head_at(0, 0.17, -0.01), r.head_at(0, 0.29, -0.02), 0.19, hat, Build.G_HEAD)
    b.chain(ring + [ring[0]], [0.016], GOLD, Build.G_HEAD)
    b.ball(r.head_at(0, 0.26, 0.20), 0.045, WHITE, Build.G_HEAD)
    return s


def _astronaut(b: Build, r: Rig, t: float, kind: str) -> Style:
    suit = Mat.of('#eef1f7', spec=0.28)
    orange = Mat.of('#f2762a', spec=0.25)
    s = Style(
        skin=SKIN, shirt=suit, pants=suit, shoes=Mat.of('#9aa6ba', spec=0.3), boots=Mat.of('#c9d0dc', spec=0.3),
        outline=hexrgb('#1c2436'), gloves=Mat.of('#c9d0dc', spec=0.3), belt=orange, eyes=False,
        torso_r=1.06, limb_r=1.1,
    )
    # Backpack.
    b.box(r.at(r.chest, 0, -0.08, -0.26), r.right * 0.17, r.up * 0.18, r.fwd * 0.08, Mat.of('#d9dee8', spec=0.3), Build.G_BACK)
    body(b, r, s)
    # Helmet: white shell with a glossy gold visor.
    b.ball(r.head_at(0, 0.02, -0.01), 0.325, suit, Build.G_HEAD)
    b.ball(r.head_at(0, 0.0, 0.12), 0.235, Mat.of('#26407e', spec=1.1, gloss=50, rim=0.25), Build.G_HEAD)
    b.ball(r.head_at(-0.08, 0.07, 0.30), 0.04, Mat.of('#ffffff', emissive=1.0), Build.G_HEAD)
    b.ring(r.at(r.chest, 0, 0.06, 0), r.right, r.fwd, 0.2, 0.05, Mat.of('#9aa6ba', spec=0.4), Build.G_TORSO, segs=14)
    # Chest badge.
    c = r.at(r.chest, -0.07, -0.06, mq.TORSO_R * 1.06 + 0.006)
    b.quad(c - r.right * 0.05 - r.up * 0.035, c + r.right * 0.05 - r.up * 0.035, c + r.right * 0.05 + r.up * 0.035, c - r.right * 0.05 + r.up * 0.035, Mat.of('#2f6df0', emissive=0.2), Build.G_TORSO)
    for i, g in ((0, Build.G_LEG_L), (1, Build.G_LEG_R)):
        b.ball(r.knee[i], mq.LEG_R * 1.12, orange, g)
    return s


def _samurai(b: Build, r: Rig, t: float, kind: str) -> Style:
    lacquer = Mat.of('#b3202c', spec=0.45, gloss=30)
    dark = Mat.of('#2a2430', spec=0.25)
    s = Style(
        skin=SKIN, shirt=lacquer, pants=dark, shoes=Mat.of('#3a2c22'), boots=dark,
        outline=hexrgb('#22060a'), gloves=dark, belt=GOLD, arms=dark,
    )
    body(b, r, s)
    # Layered shoulder guards (sode) as tilted plates.
    for i, side in ((0, -1), (1, 1)):
        g = Build.G_ARM_L if i == 0 else Build.G_ARM_R
        sh = r.shoulder[i]
        for k in range(2):
            y = 0.03 - k * 0.085
            p0 = r.at(sh, side * 0.02, y, 0.12)
            p1 = r.at(sh, side * 0.02, y, -0.12)
            p2 = r.at(sh, side * 0.14, y - 0.12, -0.12)
            p3 = r.at(sh, side * 0.14, y - 0.12, 0.12)
            b.quad(p0, p1, p2, p3, lacquer, g)
    # Skirt plates (kusazuri).
    for k in range(5):
        a = math.pi / 2 + (k - 2) * 0.55
        dir_ = r.right * math.cos(a) + r.fwd * math.sin(a)
        top = r.pelvis + r.up * 0.02 + dir_ * 0.19
        side = r.right * math.sin(a) - r.fwd * math.cos(a)
        b.quad(top - side * 0.07, top + side * 0.07, top + side * 0.07 + dir_ * 0.07 - r.up * 0.20, top - side * 0.07 + dir_ * 0.07 - r.up * 0.20, lacquer, Build.G_TORSO)
    # Kabuto: dark bowl, flared neck guard, golden crest.
    b.ball(r.head_at(0, 0.07, -0.01), 0.285, dark, Build.G_HEAD)
    ring = [r.head_at(0, 0.02, -0.01) + (r.right * math.cos(a) + r.fwd * math.sin(a)) * 0.36 - r.up * 0.10
            for a in np.linspace(math.pi * 1.05, math.pi * 1.95, 9)]
    b.fan(r.head_at(0, 0.10, -0.03), ring, dark, Build.G_HEAD)
    for side in (-1, 1):
        b.chain([r.head_at(side * 0.03, 0.22, 0.24), r.head_at(side * 0.15, 0.36, 0.25), r.head_at(side * 0.22, 0.50, 0.20)], [0.03, 0.022], GOLD, Build.G_HEAD)
    b.ball(r.head_at(0, 0.22, 0.27), 0.045, GOLD, Build.G_HEAD)
    # Katana at the hip.
    b.cap(r.at(r.pelvis, -0.23, 0.04, 0.12), r.at(r.pelvis, -0.25, -0.10, -0.30), 0.025, BLACK, Build.G_TORSO)
    b.cap(r.at(r.pelvis, -0.23, 0.04, 0.12), r.at(r.pelvis, -0.22, 0.07, 0.22), 0.03, Mat.of('#e8e0c8'), Build.G_TORSO)
    return s


def _viking(b: Build, r: Rig, t: float, kind: str) -> Style:
    fur = Mat.of('#8a5a32', spec=0.06)
    s = Style(
        skin=SKIN, shirt=Mat.of('#3a6fb0', spec=0.12), pants=Mat.of('#5a3f2a'), shoes=LEATHER, boots=Mat.of('#7a6450'),
        outline=hexrgb('#2a1608'), belt=Mat.of('#3a2414'), gloves=LEATHER, sleeves='short', torso_r=1.12, limb_r=1.08,
    )
    # Round shield on the back.
    c = r.at(r.chest, 0, -0.08, -0.29)
    pts = [c + (r.right * math.cos(a) + r.up * math.sin(a)) * 0.27 for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)]
    b.fan(c, pts, Mat.of('#c7342e', spec=0.1), Build.G_BACK)
    b.chain(pts + [pts[0]], [0.02], Mat.of('#9aa2ae', spec=0.6, metal=True), Build.G_BACK)
    body(b, r, s)
    # Fur collar.
    b.ring(r.at(r.chest, 0, 0.0, -0.01), r.right, r.fwd, 0.19, 0.075, fur, Build.G_TORSO, segs=12)
    # Beard and braids.
    beard = Mat.of('#e07a2a', spec=0.08)
    b.ball(r.head_at(0, -0.12, 0.13), 0.175, beard, Build.G_HEAD)
    b.chain([r.head_at(0, -0.2, 0.2), r.head_at(0, -0.34, 0.2)], [0.06], beard, Build.G_HEAD)
    # Helmet with horns.
    helm = Mat.of('#9aa2ae', spec=0.75, gloss=34, metal=True)
    b.ball(r.head_at(0, 0.09, -0.01), 0.272, helm, Build.G_HEAD)
    b.ring(r.head_at(0, 0.06, -0.01), r.right, r.fwd, 0.27, 0.028, Mat.of('#c9a04a', spec=0.6, metal=True), Build.G_HEAD, segs=14)
    horn = Mat.of('#f4ead2', spec=0.25)
    for side in (-1, 1):
        b.chain([r.head_at(side * 0.22, 0.16, 0.0), r.head_at(side * 0.36, 0.22, 0.02), r.head_at(side * 0.44, 0.34, 0.02), r.head_at(side * 0.44, 0.46, -0.02)], [0.07, 0.05, 0.03], horn, Build.G_HEAD)
    return s


def _skeleton(b: Build, r: Rig, t: float, kind: str) -> Style:
    bone = Mat.of('#f1ecdc', spec=0.2)
    dark = Mat.of('#2b2b38', spec=0.2)
    s = Style(
        skin=bone, shirt=dark, pants=bone, shoes=bone, outline=hexrgb('#1c1a26'), head=bone, eyes=False,
        limb_r=0.72, torso_r=0.92, arms=bone,
    )
    body(b, r, s)
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        b.ball(r.elbow[i], mq.ARM_R * 0.9, bone, g)
    for i, g in ((0, Build.G_LEG_L), (1, Build.G_LEG_R)):
        b.ball(r.knee[i], mq.LEG_R * 0.85, bone, g)
    # Ribs and spine.
    for k in range(4):
        y = 0.20 - k * 0.075
        b.ring(r.at(r.pelvis, 0, y + 0.08, 0), r.right, r.fwd, mq.TORSO_R * 0.92 + 0.005, 0.022, bone, Build.G_TORSO,
               segs=10, arc=math.pi * 0.9, start=math.pi * 0.05)
    b.cap(r.at(r.pelvis, 0, 0.02, mq.TORSO_R * 0.92), r.at(r.chest, 0, -0.02, mq.TORSO_R * 0.92), 0.025, bone, Build.G_TORSO)
    b.cap(r.hip[0], r.hip[1], 0.11, bone, Build.G_TORSO)
    # Skull: sockets, nose, jaw.
    sock = Mat.of('#18161f', spec=0.4)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.10, 0.03, 0.215), 0.075, sock, Build.G_HEAD)
        b.ball(r.head_at(side * 0.10, 0.03, 0.27), 0.022, Mat.of('#7af0ff', emissive=0.8), Build.G_HEAD)
    b.ball(r.head_at(0, -0.06, 0.262), 0.028, sock, Build.G_HEAD)
    b.cap(r.head_at(-0.10, -0.15, 0.17), r.head_at(0.10, -0.15, 0.17), 0.07, bone, Build.G_HEAD)
    for k in range(4):
        x = -0.06 + k * 0.04
        b.cap(r.head_at(x, -0.12, 0.225), r.head_at(x, -0.18, 0.225), 0.008, sock, Build.G_HEAD)
    return s


def _ice(b: Build, r: Rig, t: float, kind: str) -> Style:
    ice = Mat.of('#8fdcff', spec=0.7, gloss=50, emissive=0.18, rim=0.45)
    deep = Mat.of('#3f9be0', spec=0.6, gloss=40, emissive=0.1, rim=0.3)
    frost = Mat.of('#effaff', spec=0.5, emissive=0.3, rim=0.2)
    s = Style(
        skin=ice, shirt=ice, pants=deep, shoes=frost, boots=deep, outline=hexrgb('#0b3a66'), gloves=frost,
        head=ice, arms=ice,
    )
    body(b, r, s)
    # Crown of ice shards.
    for k, (x, h, z) in enumerate(((-0.17, 0.22, 0.0), (-0.08, 0.32, 0.06), (0.0, 0.38, 0.0), (0.09, 0.30, 0.05), (0.18, 0.21, -0.01), (0.0, 0.26, -0.17))):
        base = r.head_at(x, 0.2, z)
        axis = _n(r.up + r.right * x * 1.4 + r.fwd * z * 0.8)
        b.pyramid(base, axis, 0.07, h, frost if k % 2 else ice, Build.G_HEAD, sides=4, spin=k)
    # Shoulder shards.
    for i, side in ((0, -1), (1, 1)):
        g = Build.G_ARM_L if i == 0 else Build.G_ARM_R
        for k, (dx, h) in enumerate(((0.0, 0.2), (0.07, 0.14))):
            base = r.at(r.shoulder[i], side * dx, 0.05, -0.02 - k * 0.06)
            b.pyramid(base, _n(r.up + r.right * side * 0.8), 0.06, h, frost, g, sides=4, spin=k)
    # Frosted chest gem.
    b.pyramid(r.at(r.chest, 0, -0.08, mq.TORSO_R - 0.02), r.fwd, 0.07, 0.07, frost, Build.G_TORSO, sides=4)
    return s


def _fire(b: Build, r: Rig, t: float, kind: str) -> Style:
    flame = Mat.of('#ff6a1a', spec=0.3, emissive=0.55)
    core = Mat.of('#ffd23a', spec=0.2, emissive=0.85)
    ember = Mat.of('#c8281a', spec=0.25, emissive=0.35)
    s = Style(
        skin=flame, shirt=flame, pants=ember, shoes=Mat.of('#4a1810', spec=0.3), boots=ember,
        outline=hexrgb('#4a0a00'), gloves=core, head=flame, belt=Mat.of('#3a120a', spec=0.3), arms=flame,
    )
    body(b, r, s)
    # Flame hair: flickering tongues that lean back with motion.
    flick = [math.sin(2 * math.pi * (t * 2 + k * 0.23)) for k in range(7)]
    back = 0.5 if kind == 'run' else 0.15
    for k, (x, z, h) in enumerate(((-0.16, 0.06, 0.24), (-0.08, 0.12, 0.30), (0.0, 0.04, 0.40), (0.08, 0.12, 0.30), (0.16, 0.06, 0.24), (-0.08, -0.12, 0.34), (0.08, -0.12, 0.34))):
        base = r.head_at(x, 0.17, z)
        axis = _n(r.up - r.fwd * back + r.right * x * 1.2)
        hh = h * (1 + 0.12 * flick[k])
        b.pyramid(base, axis, 0.085, hh, core if k in (2, 5, 6) else flame, Build.G_HEAD, sides=3, spin=k * 0.7)
    # Wrist and ankle flames.
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        b.pyramid(r.hand[i], _n(r.up - r.fwd * back), 0.05, 0.15, core, g, sides=3)
    # Glowing eyes and chest core.
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.098, 0.02, 0.245), 0.05, Mat.of('#fff6c0', emissive=1.0), Build.G_HEAD)
    b.ball(r.at(r.chest, 0, -0.08, mq.TORSO_R - 0.04), 0.07, core, Build.G_TORSO)
    return s


def _crystal(b: Build, r: Rig, t: float, kind: str) -> Style:
    gem = Mat.of('#c35cff', spec=0.9, gloss=60, emissive=0.12, rim=0.5)
    deep = Mat.of('#7a2fe0', spec=0.8, gloss=50, emissive=0.08, rim=0.35)
    pale = Mat.of('#f2c8ff', spec=0.9, gloss=60, emissive=0.3, rim=0.3)
    s = Style(
        skin=gem, shirt=gem, pants=deep, shoes=pale, boots=deep, outline=hexrgb('#2c0a52'), gloves=pale,
        head=gem, arms=gem,
    )
    body(b, r, s)
    # Faceted crystal clusters: head, shoulders, back.
    for k, (x, y, z, h, tilt) in enumerate(((0.0, 0.22, 0.0, 0.34, 0.0), (-0.13, 0.18, -0.03, 0.24, -0.5), (0.13, 0.18, -0.03, 0.24, 0.5), (0.0, 0.14, -0.17, 0.22, 0.0))):
        base = r.head_at(x, y, z)
        axis = _n(r.up + r.right * tilt - r.fwd * (0.4 if z < -0.1 else 0.0))
        b.pyramid(base, axis, 0.085, h, pale if k == 0 else gem, Build.G_HEAD, sides=5, spin=k)
    for i, side in ((0, -1), (1, 1)):
        g = Build.G_ARM_L if i == 0 else Build.G_ARM_R
        b.pyramid(r.at(r.shoulder[i], side * 0.03, 0.05, 0), _n(r.up + r.right * side * 0.9), 0.08, 0.2, deep, g, sides=5, spin=i)
    for k, (x, y, h) in enumerate(((-0.08, 0.05, 0.26), (0.09, -0.02, 0.22), (0.0, 0.14, 0.3))):
        b.pyramid(r.at(r.chest, x, y, -0.17), _n(-r.fwd + r.up * 0.8), 0.07, h, gem if k % 2 else deep, Build.G_BACK, sides=5, spin=k)
    b.pyramid(r.at(r.chest, 0, -0.08, mq.TORSO_R - 0.02), r.fwd, 0.07, 0.09, pale, Build.G_TORSO, sides=5)
    return s


@dataclass(frozen=True)
class Character:
    id: str
    name: str
    design: Callable[[Build, Rig, float, str], Style]

    @property
    def prefix(self) -> str:
        return '' if self.id == 'classic' else f'{self.id}_'


CHARACTERS: list[Character] = [
    Character('classic', 'Classic', _classic),
    Character('hero', 'Hero', _hero),
    Character('ranger', 'Ranger', _ranger),
    Character('guard', 'Gold Guard', _guard),
    Character('ninja', 'Ninja', _ninja),
    Character('robot', 'Robot', _robot),
    Character('knight', 'Knight', _knight),
    Character('pirate', 'Pirate', _pirate),
    Character('astronaut', 'Astronaut', _astronaut),
    Character('samurai', 'Samurai', _samurai),
    Character('viking', 'Viking', _viking),
    Character('skeleton', 'Skeleton', _skeleton),
    Character('ice', 'Ice', _ice),
    Character('fire', 'Fire', _fire),
    Character('crystal', 'Crystal', _crystal),
]
BY_ID = {c.id: c for c in CHARACTERS}


# ----------------------------------------------------------------- raster


def _view(p: Vec, yaw: float) -> Vec:
    return mq._to_view(p, yaw)


def render(ch: Character, pose: mq.Pose, t: float, kind: str, yaw: float, cell: tuple[int, int] = (CELL_W, CELL_H), ppu: float = PPU, anchor=ANCHOR) -> Image.Image:
    b = Build()
    rig = Rig(pose)
    style = ch.design(b, rig, t, kind)

    W, H = cell[0] * SS, cell[1] * SS
    scale = ppu * SS
    cx, cy = anchor[0] * W, anchor[1] * H
    depth = np.full((H, W), np.inf, np.float32)
    nrm = np.zeros((H, W, 3), np.float32)
    height = np.zeros((H, W), np.float32)
    mat = np.zeros((H, W), np.int16)
    group = np.full((H, W), -1, np.int8)

    def commit(y0, y1, x0, x1, z, n, h, m, g):
        sub = depth[y0:y1, x0:x1]
        win = z < sub
        if not win.any():
            return
        sub[win] = z[win]
        nrm[y0:y1, x0:x1][win] = n[win]
        height[y0:y1, x0:x1][win] = h[win]
        mat[y0:y1, x0:x1][win] = m
        group[y0:y1, x0:x1][win] = g

    for prim in b.prims:
        if prim[0] == 'cap':
            _, a_c, b_c, r, m, g = prim
            a = _view(a_c, yaw)
            bb = _view(b_c, yaw)
            ax, ay = cx + a[0] * scale, cy - a[1] * scale
            bx, by = cx + bb[0] * scale, cy - bb[1] * scale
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
            A = np.array([ax, -ay, a[2] * scale])
            B = np.array([bx, -by, bb[2] * scale])
            ba = B - A
            baba = float(ba @ ba)
            ox, oy = xs - A[0], -ys - A[1]
            oz = -A[2] - 1e4
            tt = np.full(xs.shape, np.inf)
            hit = np.zeros(xs.shape, bool)
            if baba > 1e-9:
                bard = ba[2]
                baoa = ba[0] * ox + ba[1] * oy + ba[2] * oz
                oaoa = ox * ox + oy * oy + oz * oz
                qa = baba - bard * bard
                qb = baba * oz - baoa * bard
                qc = baba * oaoa - baoa * baoa - rp * rp * baba
                hh = qb * qb - qa * qc
                if abs(qa) > 1e-9:
                    tc = (-qb - np.sqrt(np.maximum(hh, 0))) / qa
                    yv = baoa + tc * bard
                    bod = (hh >= 0) & (yv > 0) & (yv < baba)
                    tt = np.where(bod, tc, tt)
                    hit |= bod
            for capi in (0, 1):
                cx_, cy_, cz_ = (ox, oy, oz) if capi == 0 else (ox - ba[0], oy - ba[1], oz - ba[2])
                c2 = cx_ * cx_ + cy_ * cy_ + cz_ * cz_ - rp * rp
                h2 = cz_ * cz_ - c2
                t2 = -cz_ - np.sqrt(np.maximum(h2, 0))
                ok = (h2 >= 0) & (t2 < tt)
                tt = np.where(ok, t2, tt)
                hit |= ok
            if not hit.any():
                continue
            pz = np.where(hit, oz + tt, 0.0)
            hp = np.clip((ox * ba[0] + oy * ba[1] + pz * ba[2]) / max(baba, 1e-9), 0, 1)
            n = np.stack([(ox - hp * ba[0]) / rp, (oy - hp * ba[1]) / rp, (pz - hp * ba[2]) / rp], -1)
            z = np.where(hit, pz + A[2], np.inf).astype(np.float32)
            h = (a_c[1] + hp * (b_c[1] - a_c[1])).astype(np.float32)
            commit(y0, y1, x0, x1, z, n.astype(np.float32), h, m, g)
        else:
            _, p0, p1, p2, m, g = prim
            v = [_view(p, yaw) for p in (p0, p1, p2)]
            P = [(cx + q[0] * scale, cy - q[1] * scale, q[2] * scale) for q in v]
            x0 = max(0, int(math.floor(min(p[0] for p in P))))
            x1 = min(W, int(math.ceil(max(p[0] for p in P))) + 1)
            y0 = max(0, int(math.floor(min(p[1] for p in P))))
            y1 = min(H, int(math.ceil(max(p[1] for p in P))) + 1)
            if x0 >= x1 or y0 >= y1:
                continue
            area = (P[1][0] - P[0][0]) * (P[2][1] - P[0][1]) - (P[2][0] - P[0][0]) * (P[1][1] - P[0][1])
            if abs(area) < 1e-6:
                continue
            ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float64)
            xs += 0.5
            ys += 0.5
            w0 = ((P[1][0] - xs) * (P[2][1] - ys) - (P[2][0] - xs) * (P[1][1] - ys)) / area
            w1 = ((P[2][0] - xs) * (P[0][1] - ys) - (P[0][0] - xs) * (P[2][1] - ys)) / area
            w2 = 1 - w0 - w1
            inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
            if not inside.any():
                continue
            z = np.where(inside, w0 * P[0][2] + w1 * P[1][2] + w2 * P[2][2], np.inf).astype(np.float32)
            nv = np.cross(v[1] - v[0], v[2] - v[0])
            nv = _n(nv)
            if nv[2] > 0:
                nv = -nv
            n = np.broadcast_to(nv.astype(np.float32), xs.shape + (3,))
            h = (w0 * p0[1] + w1 * p1[1] + w2 * p2[1]).astype(np.float32)
            commit(y0, y1, x0, x1, z, n, h, m, g)

    cover = np.isfinite(depth)
    n = nrm
    ndl = n @ mq.LIGHT
    wrap = np.clip((ndl + 0.38) / 1.38, 0, 1)
    shade = 0.42 + 0.72 * wrap
    facing = np.clip(-n[..., 2], 0, 1)
    shade *= 1.0 - 0.30 * (1.0 - facing) ** 2.2
    shade *= 0.82 + 0.18 * np.clip(height / 0.55, 0, 1)
    shade += 0.10 * np.clip(n[..., 1], 0, 1)
    nh = np.clip(n @ mq.HALF, 0, 1)

    mats = b.mats
    base = np.array([m.rgb for m in mats], np.float32)[mat] / 255.0
    spec_k = np.array([m.spec for m in mats], np.float32)[mat]
    gloss = np.array([m.gloss for m in mats], np.float32)[mat]
    emis = np.array([m.emissive for m in mats], np.float32)[mat]
    metal = np.array([m.metal for m in mats], bool)[mat]
    rim = np.array([m.rim for m in mats], np.float32)[mat]

    lit = np.where(metal, 0.26 + 0.78 * np.clip(shade, 0, 1.15) ** 1.6 + 0.12 * np.clip(n[..., 1], 0, 1), shade)
    lit = lit * (1 - emis) + 1.08 * emis
    col = base * lit[..., None]
    col += (spec_k * nh ** gloss)[..., None]
    col += np.clip(lit[..., None] - 1.0, 0, None) * (1 - base) * 0.35
    col += (rim * (1 - facing) ** 2.0)[..., None] * 0.9

    # Internal contours where one part sits well in front of another.
    ink = np.zeros((H, W), bool)
    dz = 0.10 * scale
    for sy, sx in ((0, 1), (1, 0), (1, 1), (1, -1)):
        gb = np.roll(np.roll(group, sy, 0), sx, 1)
        db = np.roll(np.roll(depth, sy, 0), sx, 1)
        with np.errstate(invalid='ignore'):
            diff = np.where(cover & np.isfinite(db), depth - db, 0)
        edge = cover & (gb >= 0) & (group != gb) & (np.abs(diff) > dz)
        ink |= edge & (depth > db)
        ink |= np.roll(np.roll(edge & (db > depth), -sy, 0), -sx, 1)
    ink = ndimage.binary_dilation(ink, iterations=1) & cover
    col = np.where(ink[..., None], col * 0.40 + base * 0.30 * 0.6, col)

    r_out = 1.1 * SS
    yy, xx = np.mgrid[-3:4, -3:4]
    disk = (xx * xx + yy * yy) <= r_out * r_out
    outline = ndimage.binary_dilation(cover, structure=disk) & ~cover
    line = np.array(style.outline, np.float32) / 255.0
    col = np.where(outline[..., None], line, col)
    alpha = np.where(outline, 0.94, cover.astype(np.float32))
    col = np.clip(col, 0, 1)

    pm = col * alpha[..., None]
    h_, w_ = H // SS, W // SS
    pm = pm.reshape(h_, SS, w_, SS, 3).mean(axis=(1, 3))
    a = alpha.reshape(h_, SS, w_, SS).mean(axis=(1, 3))
    rgb = np.where(a[..., None] > 1e-4, pm / np.maximum(a[..., None], 1e-4), 0)
    out = np.dstack([np.clip(rgb * 255 + 0.5, 0, 255), np.clip(a * 255 + 0.5, 0, 255)]).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    return Image.fromarray(out, 'RGBA')


def render_clip(ch: Character, kind: str, direction: int, **kw) -> list[Image.Image]:
    fn, count, _, loop = mq.CLIP_SPECS[kind]
    out = []
    for k in range(count):
        t = k / count if loop else k / max(1, count - 1)
        out.append(render(ch, fn(t), t, kind, mq.yaw_of(direction), **kw))
    return out


# ------------------------------------------------------------------ sheets

PREVIEW_CELL = (200, 232)
PREVIEW_PPU = PPU * 200 / 120
PORTRAIT_CELL = (128, 128)


def character_items(ch: Character) -> list[tuple]:
    """All gameplay clips of one character (same names as the classic sheet)."""
    items: list[tuple] = []
    p = ch.prefix
    for d in range(mq.DIRECTIONS):
        items.append((f'{p}run_d{d:02d}', render_clip(ch, 'run', d), mq.CLIP_SPECS['run'][2], True, ANCHOR))
    for d in range(0, mq.DIRECTIONS, 2):
        for kind in ('idle', 'attack'):
            items.append((f'{p}{kind}_d{d:02d}', render_clip(ch, kind, d), mq.CLIP_SPECS[kind][2], True, ANCHOR))
    items.append((f'{p}fall', render_clip(ch, 'fall', 2), mq.CLIP_SPECS['fall'][2], False, ANCHOR))
    items.append((f'{p}cheer', render_clip(ch, 'cheer', 0), mq.CLIP_SPECS['cheer'][2], True, ANCHOR))
    return items


def preview_items(ch: Character) -> list[tuple]:
    """Store / Home art: a 16-step turntable, a breathing front idle and a cheer."""
    p = ch.prefix
    pa = (0.5, (0.86 * PREVIEW_CELL[0] + (PREVIEW_CELL[1] - PREVIEW_CELL[0])) / PREVIEW_CELL[1])
    kw = dict(cell=PREVIEW_CELL, ppu=PREVIEW_PPU, anchor=pa)
    idle = mq.CLIP_SPECS['idle'][0]
    spin = [render(ch, idle(0.0), 0.0, 'idle', mq.yaw_of((8 + k) % mq.DIRECTIONS), **kw) for k in range(mq.DIRECTIONS)]
    front = render_clip(ch, 'idle', 8, **kw)
    cheer = render_clip(ch, 'cheer', 8, **kw)
    return [
        (f'{p}spin', spin, 8, True, pa),
        (f'{p}idle_front', front, 6, True, pa),
        (f'{p}cheer_front', cheer, 12, True, pa),
    ]


def portrait(ch: Character) -> Image.Image:
    idle = mq.CLIP_SPECS['idle'][0]
    # Slight three-quarter view, framed from the knees up.
    return render(ch, idle(0.0), 0.0, 'idle', mq.yaw_of(9), cell=PORTRAIT_CELL, ppu=96.0, anchor=(0.5, 1.30))
