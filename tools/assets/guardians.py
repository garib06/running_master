"""Original Guardian bosses built on the toy character renderer.

Each Guardian is a bulky version of the shared mannequin (wider limbs,
bigger torso and head) dressed with its own accessories, rendered facing the
camera. Per Guardian the sheet holds three clips, matching the classic
knight's clip layout so the game draws them the same way:

* ``boss_<id>``         front idle / stomp loop
* ``boss_<id>_attack``  front punch loop
* ``boss_<id>_swell``   balloon-pop frames (inflate before bursting)

Run through ``build_guardians_only.py``.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Callable

from PIL import Image

import characters as C
import mannequin as mq
from characters import Build, Mat, Rig, Style, body, cape, hexrgb, shoulder_pads, _n

CELL = 256
ANCHOR = (0.5, 0.90)
# Rendered big, then fitted into the 256 cell like the classic knight.
RENDER_CELL = (260, 300)
RENDER_PPU = 70.0
RENDER_ANCHOR = (0.5, 0.80)
FRONT = 8  # heading that faces the camera


def _held(b: Build, r: Rig, i: int, length: float, radius: float, m: Mat, head: Mat | None = None, head_r: float = 0.0) -> None:
    """A club, staff or blade carried along the forearm of arm [i]."""
    g = Build.G_ARM_L if i == 0 else Build.G_ARM_R
    axis = _n(r.hand[i] - r.elbow[i] + r.up * 0.25)
    a = r.hand[i] - axis * 0.06
    tip = r.hand[i] + axis * length
    b.cap(a, tip, radius, m, g)
    if head is not None:
        b.ball(tip, head_r, head, g)


# ---------------------------------------------------------------- designs


def _golem(b: Build, r: Rig, t: float, kind: str) -> Style:
    rock = Mat.of('#8e93a6', spec=0.12)
    dark = Mat.of('#646a80', spec=0.10)
    moss = Mat.of('#6cbf5a', spec=0.08)
    glow = Mat.of('#7df3ff', emissive=0.95)
    s = Style(
        skin=rock, shirt=rock, pants=dark, shoes=dark, outline=hexrgb('#2a2d3d'),
        head=rock, eyes=False, gloves=dark, torso_r=1.6, limb_r=1.7, head_r=1.05,
    )
    body(b, r, s)
    # Boulder shoulders, fists and a cracked chest.
    shoulder_pads(b, r, dark, 0.2)
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        b.ball(r.hand[i], 0.2, dark, g)
        b.ball(r.at(r.shoulder[i], (-1 if i == 0 else 1) * 0.06, 0.12, 0), 0.08, moss, g)
    b.ball(r.at(r.chest, 0, 0.0, 0.12), 0.24, rock, Build.G_TORSO)
    b.ball(r.at(r.chest, -0.12, 0.06, 0.2), 0.09, moss, Build.G_TORSO)
    # Glowing eyes and brow ridge.
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.1, 0.02, 0.27), 0.05, glow, Build.G_HEAD)
    b.cap(r.head_at(-0.17, 0.1, 0.22), r.head_at(0.17, 0.1, 0.22), 0.06, dark, Build.G_HEAD)
    b.ball(r.head_at(0.05, 0.24, -0.02), 0.11, moss, Build.G_HEAD)
    return s


def _ogre(b: Build, r: Rig, t: float, kind: str) -> Style:
    skin = Mat.of('#7cbf4e', spec=0.12)
    tunic = Mat.of('#9a5d2e', spec=0.10)
    wood = Mat.of('#8a5a32', spec=0.10)
    tusk = Mat.of('#fff4dc', spec=0.3)
    s = Style(
        skin=skin, shirt=tunic, pants=Mat.of('#5c3d26', spec=0.1), shoes=Mat.of('#4a3020', spec=0.1),
        outline=hexrgb('#2b3318'), sleeves='short', belt=Mat.of('#3b2a1c', spec=0.2),
        torso_r=1.55, limb_r=1.55, head_r=1.15,
    )
    body(b, r, s)
    # Round belly, ears, tusks and a spiked wooden club.
    b.ball(r.at(r.pelvis, 0, 0.12, 0.14), 0.3, tunic, Build.G_TORSO)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.33, 0.05, -0.02), 0.08, skin, Build.G_HEAD)
        b.pyramid(r.head_at(side * 0.1, -0.13, 0.27), _n(r.up + r.fwd * 0.3), 0.04, 0.12, tusk, Build.G_HEAD, sides=5)
    _held(b, r, 1, 0.75, 0.08, wood, Mat.of('#6e4424', spec=0.1), 0.16)
    tip = r.hand[1] + _n(r.hand[1] - r.elbow[1] + r.up * 0.25) * 0.75
    for k in range(5):
        a = 2 * math.pi * k / 5
        d = _n(r.right * math.cos(a) + r.fwd * math.sin(a) + r.up * 0.4)
        b.pyramid(tip + d * 0.14, d, 0.035, 0.08, tusk, Build.G_ARM_R, sides=4)
    return s


def _yeti(b: Build, r: Rig, t: float, kind: str) -> Style:
    fur = Mat.of('#f2f6ff', spec=0.08)
    shade = Mat.of('#cdd9f2', spec=0.08)
    ice = Mat.of('#7fc8ff', spec=0.6, gloss=40, rim=0.6)
    face = Mat.of('#8fb7e8', spec=0.15)
    s = Style(
        skin=fur, shirt=fur, pants=shade, shoes=ice, gloves=ice, outline=hexrgb('#2c3c66'),
        head=fur, eyes=False, torso_r=1.55, limb_r=1.6, head_r=1.15,
    )
    body(b, r, s)
    # Shaggy tufts, blue face with eyes, ice horns and crystal fists.
    for k in range(6):
        a = 2 * math.pi * k / 6
        b.ball(r.at(r.chest, 0.24 * math.cos(a), 0.12 + 0.05 * math.sin(a * 2), 0.18 * math.sin(a)), 0.1, shade, Build.G_TORSO)
    b.ball(r.head_at(0, -0.03, 0.16), 0.2, face, Build.G_HEAD)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.08, 0.02, 0.33), 0.04, C.EYE, Build.G_HEAD)
        b.pyramid(r.head_at(side * 0.22, 0.2, 0.0), _n(r.up + r.right * side * 0.7), 0.07, 0.26, ice, Build.G_HEAD, sides=5)
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        b.ball(r.hand[i], 0.17, ice, g)
    return s


def _magma(b: Build, r: Rig, t: float, kind: str) -> Style:
    rock = Mat.of('#3f3440', spec=0.15)
    lava = Mat.of('#ff7a1a', emissive=0.95)
    hot = Mat.of('#ffd23a', emissive=1.0)
    s = Style(
        skin=rock, shirt=rock, pants=rock, shoes=rock, outline=hexrgb('#1a1014'),
        head=rock, eyes=False, gloves=Mat.of('#5a2a24', spec=0.2), torso_r=1.55, limb_r=1.6, head_r=1.05,
    )
    body(b, r, s)
    # Glowing cracks over the chest and limbs.
    b.chain([r.at(r.chest, -0.16, 0.1, 0.24), r.at(r.chest, -0.04, -0.04, 0.27), r.at(r.chest, 0.1, 0.06, 0.25), r.at(r.pelvis, 0.06, 0.1, 0.24)], [0.03], lava, Build.G_TORSO)
    b.chain([r.at(r.chest, 0.14, 0.12, 0.22), r.at(r.chest, 0.05, -0.02, 0.27)], [0.025], lava, Build.G_TORSO)
    for i, g in ((0, Build.G_LEG_L), (1, Build.G_LEG_R)):
        b.ball(r.knee[i] + r.fwd * 0.1, 0.06, lava, g)
    # Flame crown and shoulders, fiery eyes and fists.
    flick = 0.04 * math.sin(2 * math.pi * t * 3)
    for k, x in enumerate((-0.14, 0.0, 0.14)):
        b.pyramid(r.head_at(x, 0.2, 0), r.up, 0.08, 0.22 + (0.08 if k == 1 else 0) + flick, lava, Build.G_HEAD, sides=5, spin=k)
    for i, g in ((0, Build.G_ARM_L), (1, Build.G_ARM_R)):
        side = -1 if i == 0 else 1
        b.pyramid(r.at(r.shoulder[i], side * 0.05, 0.08, 0), _n(r.up + r.right * side * 0.4), 0.09, 0.24 - flick, lava, g, sides=5)
        b.ball(r.hand[i], 0.16, Mat.of('#5a2a24', spec=0.2), g)
        b.ball(r.hand[i] + r.fwd * 0.1, 0.06, hot, g)
    for side in (-1, 1):
        b.ball(r.head_at(side * 0.1, 0.02, 0.27), 0.05, hot, Build.G_HEAD)
    return s


def _pharaoh(b: Build, r: Rig, t: float, kind: str) -> Style:
    gold = Mat.of('#f4c430', spec=0.75, gloss=34, metal=True)
    blue = Mat.of('#2f5fd0', spec=0.3)
    linen = Mat.of('#f6efd9', spec=0.1)
    s = Style(
        skin=C.SKIN_DARK, shirt=gold, pants=linen, shoes=gold, outline=hexrgb('#2a1f10'),
        sleeves='short', belt=blue, torso_r=1.45, limb_r=1.45, head_r=1.1,
    )
    body(b, r, s)
    # Striped headdress falling behind the shoulders.
    for k in range(5):
        m = gold if k % 2 == 0 else blue
        y = 0.18 - k * 0.09
        b.cap(r.head_at(-0.27, y, -0.04), r.head_at(0.27, y, -0.04), 0.075, m, Build.G_HEAD)
    for side in (-1, 1):
        b.chain([r.head_at(side * 0.27, 0.0, 0.0), r.head_at(side * 0.3, -0.3, 0.02)], [0.09], blue, Build.G_HEAD)
    b.pyramid(r.head_at(0, 0.27, 0.17), r.up, 0.05, 0.12, gold, Build.G_HEAD, sides=4)
    # Broad gold collar and a staff with a blue gem.
    b.ring(r.at(r.chest, 0, 0.1, 0), r.right, r.fwd, 0.2, 0.06, gold, Build.G_TORSO, segs=14)
    _held(b, r, 1, 0.9, 0.035, gold, Mat.of('#3ad0ff', emissive=0.7, spec=0.5), 0.1)
    return s


def _shadow(b: Build, r: Rig, t: float, kind: str) -> Style:
    armour = Mat.of('#34307a', spec=0.55, gloss=34, metal=True)
    dark = Mat.of('#1d1b44', spec=0.3)
    visor = Mat.of('#ff3355', emissive=0.95)
    steel = Mat.of('#cfd8ea', spec=0.9, gloss=44, metal=True)
    s = Style(
        skin=dark, shirt=armour, pants=dark, shoes=armour, boots=armour, gloves=armour,
        outline=hexrgb('#0c0a22'), head=armour, eyes=False, arms=armour, belt=Mat.of('#c8324a', spec=0.2),
        torso_r=1.45, limb_r=1.5, head_r=1.1,
    )
    cape(b, r, Mat.of('#c8324a', spec=0.12), t, kind, length=0.7, width=0.34)
    body(b, r, s)
    shoulder_pads(b, r, armour, 0.19)
    # Horned helmet with a glowing visor slit.
    slit = [r.head_at(x, 0.0, math.sqrt(max(0.0, 0.33 ** 2 - x * x)) - 0.01) for x in (-0.16, -0.08, 0.0, 0.08, 0.16)]
    b.chain(slit, [0.035], visor, Build.G_HEAD)
    for side in (-1, 1):
        b.pyramid(r.head_at(side * 0.2, 0.16, 0.05), _n(r.up * 1.2 + r.right * side), 0.06, 0.3, steel, Build.G_HEAD, sides=5)
    # Big curved blade in the right hand.
    _held(b, r, 1, 1.0, 0.05, steel)
    _held(b, r, 1, 0.12, 0.07, Mat.of('#c8324a', spec=0.2))
    return s


@dataclass(frozen=True)
class Guardian:
    id: str
    name: str
    design: Callable[[Build, Rig, float, str], Style]


GUARDIANS: list[Guardian] = [
    Guardian('golem', 'Stone Golem', _golem),
    Guardian('ogre', 'Swamp Ogre', _ogre),
    Guardian('yeti', 'Frost Yeti', _yeti),
    Guardian('magma', 'Magma Brute', _magma),
    Guardian('pharaoh', 'Sand Pharaoh', _pharaoh),
    Guardian('shadow', 'Shadow Samurai', _shadow),
]
BY_ID = {g.id: g for g in GUARDIANS}


def _render(g: Guardian, kind: str, count: int) -> list[Image.Image]:
    ch = C.Character(g.id, g.name, g.design)
    fn = mq.CLIP_SPECS[kind][0]
    return [
        C.render(ch, fn(k / count), k / count, kind, mq.yaw_of(FRONT), cell=RENDER_CELL, ppu=RENDER_PPU, anchor=RENDER_ANCHOR)
        for k in range(count)
    ]


def guardian_items(gid: str) -> list[tuple]:
    """The three clips of Guardian [gid], fitted into 256 cells."""
    import build_all

    g = BY_ID[gid]
    idle = _render(g, 'idle', 6)
    attack = _render(g, 'attack', 6)
    # One shared crop so idle and attack share a scale and ground line.
    boxes = [f.getbbox() for f in idle + attack if f.getbbox()]
    box = (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))
    idle_c = [f.crop(box) for f in idle]
    attack_c = [f.crop(box) for f in attack]
    fitted = build_all.fit_clip_sequence(idle_c + attack_c, CELL, pad=8, anchor=ANCHOR)
    idle_f, attack_f = fitted[:6], fitted[6:]
    swell = build_all.make_swell_frames(idle_c[0], CELL, count=6)
    p = f'boss_{gid}'
    return [
        (p, idle_f, 10, True, ANCHOR),
        (f'{p}_attack', attack_f, 12, True, ANCHOR),
        (f'{p}_swell', swell, 14, False, ANCHOR),
    ]
