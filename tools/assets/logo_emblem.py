"""Logo emblem for the Home screen: a winged toy sneaker above RUNNING MASTER.

Writes assets/images/ui/logo_emblem.png (rendered with the toy shading used
for castles and roadside props).
"""
import math
import os

import render3d as R
from render3d import Scene
from toy_props import M

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'images', 'ui', 'logo_emblem.png')


def sneaker():
    s = Scene()
    purple = M('#8a5cff', 0.5)
    # Sole: thick white midsole + pink outsole, toe curling up.
    s.capsule((-1.25, 0.32, 0), (1.15, 0.32, 0), 0.3, M('#ffffff', 0.4))
    s.capsule((-1.25, 0.14, 0), (1.15, 0.14, 0), 0.2, M('#ff6f9a', 0.4))
    s.sphere((1.32, 0.42, 0), 0.3, M('#ffffff', 0.4))
    # Upper: heel block, mid foot and low toe box.
    s.ellipsoid((-0.8, 1.0, 0), (0.52, 0.62, 0.5), purple)
    s.ellipsoid((0.0, 0.82, 0), (0.75, 0.46, 0.52), purple)
    s.ellipsoid((0.85, 0.62, 0), (0.55, 0.3, 0.48), M('#a77bff', 0.5))
    # Collar opening and tongue.
    s.ellipsoid((-0.55, 1.55, 0), (0.3, 0.14, 0.34), M('#ffd36b', 0.5))
    # Swoosh stripe and laces.
    for k in range(6):
        t = k / 5
        s.sphere((-0.9 + 1.6 * t, 0.62 + 0.38 * math.sin(t * math.pi * 0.9), -0.5), 0.1, M('#ffd36b', 0.5))
    for k in range(3):
        x = -0.15 + k * 0.32
        s.capsule((x, 1.2 - k * 0.12, -0.42), (x + 0.2, 1.2 - k * 0.12, -0.36), 0.065, M('#ffffff', 0.4))
    # Wing at the heel: three fanned feathers.
    for k, (ang, ln) in enumerate(((150, 1.25), (165, 1.05), (180, 0.85))):
        a = math.radians(ang)
        base = (-1.15, 1.25 - k * 0.18, 0.05)
        tip = (base[0] + math.cos(a) * ln, base[1] + math.sin(a) * ln * 0.55 + 0.25, 0.05)
        mid = ((base[0] + tip[0]) / 2, (base[1] + tip[1]) / 2, 0.05)
        s.ellipsoid(mid, (ln * 0.55, 0.17 - 0.02 * k, 0.12), M('#ffffff', 0.5))
    return s



def main():
    cam = R.Camera(pitch_deg=14, yaw_deg=-8, ppu=190, size=(980, 980), anchor=(0.5, 0.86), ss=2)
    img = R.render(sneaker(), cam, outline=2.4, toy=True)
    img = img.crop(img.getbbox())
    img.save(OUT, optimize=True)
    print('logo_emblem', img.size)


if __name__ == '__main__':
    main()
