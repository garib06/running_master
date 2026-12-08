"""Tiny offline 3D renderer for side-view scenery sprites.

Analytic spheres / ellipsoids / capsules (foliage, rocks, trunks, poles) and
triangle meshes (boxes, cones, cylinders, roofs, flags) share one z-buffer,
are lit by a fixed sun, rim-darkened, outlined and supersampled into a
straight-alpha RGBA sprite on a fully transparent background.

World: x right, y up, z away from the camera. The orthographic camera looks
down the road at [pitch] degrees, like the game's chase camera.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Callable

import numpy as np
from PIL import Image
from scipy import ndimage

Vec = tuple[float, float, float]
Tex = Callable[[np.ndarray, np.ndarray], np.ndarray]  # (u, v) -> (..., 3) rgb 0..1


def rgb(hexstr: str) -> Vec:
    h = hexstr.lstrip('#')
    return tuple(int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4))  # type: ignore[return-value]


def mix(a: Vec, b: Vec, t: float) -> Vec:
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))  # type: ignore[return-value]


@dataclass
class Mat:
    color: Vec
    emissive: float = 0.0  # 0..1: how much of the colour glows unlit
    noise: float = 0.0  # albedo mottling amplitude (leaves, rock, bark)
    noise_scale: float = 6.0
    spec: float = 0.18
    tex: Tex | None = None  # mesh only: colour from interpolated (u, v)


@dataclass
class _Prim:
    kind: str
    data: tuple
    mat: Mat
    part: int


@dataclass
class Scene:
    prims: list[_Prim] = field(default_factory=list)
    _part: int = 0

    def _next(self, part: int | None) -> int:
        if part is not None:
            return part
        self._part += 1
        return self._part

    # ------------------------------------------------------------ analytic
    def sphere(self, c: Vec, r: float, mat: Mat, part: int | None = None) -> int:
        return self.ellipsoid(c, (r, r, r), mat, part)

    def ellipsoid(self, c: Vec, radii: Vec, mat: Mat, part: int | None = None) -> int:
        p = self._next(part)
        self.prims.append(_Prim('ell', (np.array(c, float), np.array(radii, float)), mat, p))
        return p

    def capsule(self, a: Vec, b: Vec, r: float, mat: Mat, part: int | None = None) -> int:
        p = self._next(part)
        self.prims.append(_Prim('cap', (np.array(a, float), np.array(b, float), float(r)), mat, p))
        return p

    # ---------------------------------------------------------------- mesh
    def mesh(
        self,
        verts: np.ndarray,
        tris: list[tuple[int, int, int]],
        mat: Mat,
        uvs: np.ndarray | None = None,
        normals: np.ndarray | None = None,
        two_sided: bool = False,
        part: int | None = None,
    ) -> int:
        p = self._next(part)
        self.prims.append(
            _Prim('mesh', (np.asarray(verts, float), np.asarray(tris, int), uvs, normals, two_sided), mat, p)
        )
        return p

    def quad(self, p0: Vec, p1: Vec, p2: Vec, p3: Vec, mat: Mat, two_sided: bool = True, part: int | None = None) -> int:
        """Quad p0..p3 (counter-clockwise seen from its front); uv (0,0) at
        p0, (1,0) at p1, (1,1) at p2, (0,1) at p3."""
        v = np.array([p0, p1, p2, p3], float)
        uv = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], float)
        return self.mesh(v, [(0, 1, 2), (0, 2, 3)], mat, uvs=uv, two_sided=two_sided, part=part)

    def box(
        self,
        center: Vec,
        size: Vec,
        mat: Mat,
        side_mat: Mat | None = None,
        top_mat: Mat | None = None,
        part: int | None = None,
    ) -> int:
        """Axis-aligned box. Front/back faces use [mat] (uv spans the face),
        left/right [side_mat], top/bottom [top_mat]."""
        cx, cy, cz = center
        hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
        part = self._next(part)
        side_mat = side_mat or mat
        top_mat = top_mat or mat
        x0, x1, y0, y1, z0, z1 = cx - hx, cx + hx, cy - hy, cy + hy, cz - hz, cz + hz
        c = np.array(center, float)

        def face(a, b, cc, dd, m):
            # Orient every face outward so back faces are culled correctly.
            pa, pb, pc = np.array(a), np.array(b), np.array(cc)
            n = np.cross(pb - pa, pc - pa)
            mid = (pa + pc) / 2
            if n @ (mid - c) < 0:
                a, b, cc, dd = b, a, dd, cc
            self.quad(a, b, cc, dd, m, False, part)

        face((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), mat)
        face((x1, y0, z1), (x0, y0, z1), (x0, y1, z1), (x1, y1, z1), mat)
        face((x1, y0, z0), (x1, y0, z1), (x1, y1, z1), (x1, y1, z0), side_mat)
        face((x0, y0, z1), (x0, y0, z0), (x0, y1, z0), (x0, y1, z1), side_mat)
        face((x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1), top_mat)
        face((x0, y0, z1), (x1, y0, z1), (x1, y0, z0), (x0, y0, z0), top_mat)
        return part

    def cylinder(self, base: Vec, height: float, r_bot: float, r_top: float, mat: Mat, segs: int = 24, cap: bool = True, part: int | None = None) -> int:
        """Vertical (possibly tapered) cylinder / cone frustum. r_top=0 -> cone."""
        bx, by, bz = base
        verts, norms, uvs, tris = [], [], [], []
        slope = (r_bot - r_top) / max(1e-6, height)
        for k in range(segs + 1):
            a = 2 * math.pi * k / segs
            ca, sa = math.cos(a), math.sin(a)
            n = np.array([ca, slope, sa])
            n /= np.linalg.norm(n)
            verts += [(bx + r_bot * ca, by, bz + r_bot * sa), (bx + r_top * ca, by + height, bz + r_top * sa)]
            norms += [n, n]
            uvs += [(k / segs, 0), (k / segs, 1)]
        for k in range(segs):
            i = 2 * k
            tris += [(i, i + 2, i + 3), (i, i + 3, i + 1)]
        part = self.mesh(np.array(verts), tris, mat, uvs=np.array(uvs, float), normals=np.array(norms), part=part)
        if cap and r_top > 1e-4:
            cverts = [(bx, by + height, bz)] + [
                (bx + r_top * math.cos(2 * math.pi * k / segs), by + height, bz + r_top * math.sin(2 * math.pi * k / segs))
                for k in range(segs)
            ]
            ctris = [(0, 1 + (k + 1) % segs, 1 + k) for k in range(segs)]
            self.mesh(np.array(cverts), ctris, mat, normals=np.tile([0.0, 1.0, 0.0], (segs + 1, 1)), part=part)
        return part

    def cone(self, base: Vec, height: float, r: float, mat: Mat, segs: int = 24, part: int | None = None) -> int:
        return self.cylinder(base, height, r, 0.0, mat, segs, cap=False, part=part)

    def gable_roof(self, center: Vec, width: float, depth: float, height: float, overhang: float, mat: Mat, part: int | None = None) -> int:
        """Pitched roof whose ridge runs along x, sitting on y = center.y."""
        cx, cy, cz = center
        hw, hd = width / 2 + overhang, depth / 2 + overhang
        part = self._next(part)
        # Two slopes (front slope faces the camera).
        self.quad((cx - hw, cy, cz - hd), (cx + hw, cy, cz - hd), (cx + hw, cy + height, cz), (cx - hw, cy + height, cz), mat, True, part)
        self.quad((cx + hw, cy, cz + hd), (cx - hw, cy, cz + hd), (cx - hw, cy + height, cz), (cx + hw, cy + height, cz), mat, True, part)
        # Gable triangles.
        g = Mat(mix(mat.color, (0, 0, 0), 0.15), noise=mat.noise)
        self.mesh(np.array([(cx - width / 2, cy, cz - depth / 2), (cx - width / 2, cy, cz + depth / 2), (cx - width / 2, cy + height * 0.92, cz)]), [(0, 1, 2)], g, two_sided=True, part=part)
        self.mesh(np.array([(cx + width / 2, cy, cz + depth / 2), (cx + width / 2, cy, cz - depth / 2), (cx + width / 2, cy + height * 0.92, cz)]), [(0, 1, 2)], g, two_sided=True, part=part)
        return part


# ------------------------------------------------------------------ render

_SUN = np.array([-0.50, 0.78, -0.40])
SUN = _SUN / np.linalg.norm(_SUN)


def _noise3(p: np.ndarray, scale: float, seed: int = 0) -> np.ndarray:
    """Cheap smooth pseudo-noise in [-1, 1] from world positions (..., 3)."""
    rng = np.random.default_rng(1234 + seed)
    acc = np.zeros(p.shape[:-1], np.float32)
    amp, tot = 1.0, 0.0
    for octave in range(4):
        dirs = rng.normal(size=(3, 3))
        dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
        f = scale * (2.0 ** octave)
        ph = rng.uniform(0, 6.283, 3)
        s = (np.sin(p @ dirs[0] * f + ph[0]) * np.sin(p @ dirs[1] * f * 1.3 + ph[1]) + np.sin(p @ dirs[2] * f * 0.7 + ph[2]) * 0.5)
        acc += amp * s.astype(np.float32)
        tot += amp * 1.5
        amp *= 0.55
    return acc / tot


@dataclass
class Camera:
    pitch_deg: float = 26.0
    yaw_deg: float = 0.0  # turn the view so buildings show a 3/4 side
    ppu: float = 40.0  # pixels per world unit at final size
    size: tuple[int, int] = (256, 256)  # final sprite (w, h)
    anchor: tuple[float, float] = (0.5, 0.92)  # world origin on the sprite
    ss: int = 3


def render(scene: Scene, cam: Camera, outline: float = 1.1, ink: bool = True, light: float = 1.0, toy: bool = False) -> Image.Image:
    """toy=True: clean plastic-toy look (no albedo mottling, flatter and
    brighter light, soft warm rim, lighter same-hue outline and inner ink)."""
    ss = cam.ss
    W, H = cam.size[0] * ss, cam.size[1] * ss
    scale = cam.ppu * ss
    phi = math.radians(cam.pitch_deg)
    psi = math.radians(cam.yaw_deg)
    hz = np.array([math.sin(psi), 0.0, math.cos(psi)])
    d = hz * math.cos(phi) + np.array([0.0, -math.sin(phi), 0.0])
    up = hz * math.sin(phi) + np.array([0.0, math.cos(phi), 0.0])
    right = np.array([math.cos(psi), 0.0, -math.sin(psi)])
    cx, cy = cam.anchor[0] * W, cam.anchor[1] * H

    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    sx = (xs + 0.5 - cx) / scale
    sy = (cy - (ys + 0.5)) / scale
    O = sx[..., None] * right + sy[..., None] * up - 80.0 * d  # (H, W, 3)

    depth = np.full((H, W), np.inf, np.float32)
    nrm = np.zeros((H, W, 3), np.float32)
    alb = np.zeros((H, W, 3), np.float32)
    emi = np.zeros((H, W), np.float32)
    spc = np.zeros((H, W), np.float32)
    part = np.zeros((H, W), np.int32)
    posy = np.zeros((H, W), np.float32)

    def project(v: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        return cx + (v @ right) * scale, cy - (v @ up) * scale, v @ d

    def bbox_of(xmin, xmax, ymin, ymax):
        x0 = max(0, int(math.floor(xmin)) - 1)
        x1 = min(W, int(math.ceil(xmax)) + 2)
        y0 = max(0, int(math.floor(ymin)) - 1)
        y1 = min(H, int(math.ceil(ymax)) + 2)
        return x0, x1, y0, y1

    def commit(sl, z, n, P, mat: Mat, pid: int, albedo=None):
        sub = depth[sl]
        win = z < sub
        if not win.any():
            return
        sub[win] = z[win]
        nrm[sl][win] = n[win]
        if albedo is None:
            a = np.broadcast_to(np.array(mat.color, np.float32), z.shape + (3,)).copy()
        else:
            a = albedo
        if mat.noise and not toy:
            nz = _noise3(P, mat.noise_scale, pid % 7)
            a = a * (1.0 + mat.noise * nz[..., None])
        alb[sl][win] = a[win]
        emi[sl][win] = mat.emissive
        spc[sl][win] = mat.spec
        part[sl][win] = pid
        posy[sl][win] = P[..., 1][win]

    for pr in scene.prims:
        mat = pr.mat
        if pr.kind == 'ell':
            c, radii = pr.data
            rmax = float(radii.max())
            pxc, pyc, _ = project(c)
            x0, x1, y0, y1 = bbox_of(pxc - rmax * scale, pxc + rmax * scale, pyc - rmax * scale, pyc + rmax * scale)
            if x0 >= x1 or y0 >= y1:
                continue
            sl = (slice(y0, y1), slice(x0, x1))
            o = (O[sl] - c) / radii
            dd = d / radii
            a = float(dd @ dd)
            b = o @ dd
            cc = np.einsum('...i,...i', o, o) - 1.0
            h = b * b - a * cc
            hit = h >= 0
            t = (-b - np.sqrt(np.maximum(h, 0))) / a
            P = O[sl] + t[..., None] * d
            n = (P - c) / (radii * radii)
            n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-9
            z = np.where(hit, (P @ d), np.inf).astype(np.float32)
            commit(sl, z, n.astype(np.float32), P, mat, pr.part)
        elif pr.kind == 'cap':
            A, B, r = pr.data
            pa = np.array(project(A)[:2])
            pb = np.array(project(B)[:2])
            rs = r * scale
            x0, x1, y0, y1 = bbox_of(min(pa[0], pb[0]) - rs, max(pa[0], pb[0]) + rs, min(pa[1], pb[1]) - rs, max(pa[1], pb[1]) + rs)
            if x0 >= x1 or y0 >= y1:
                continue
            sl = (slice(y0, y1), slice(x0, x1))
            ro = O[sl]
            ba = B - A
            oa = ro - A
            baba = float(ba @ ba)
            bard = float(ba @ d)
            baoa = oa @ ba
            rdoa = oa @ d
            oaoa = np.einsum('...i,...i', oa, oa)
            qa = baba - bard * bard
            qb = baba * rdoa - baoa * bard
            qc = baba * oaoa - baoa * baoa - r * r * baba
            h = qb * qb - qa * qc
            t = np.full(rdoa.shape, np.inf)
            if abs(qa) > 1e-9:
                tc = (-qb - np.sqrt(np.maximum(h, 0))) / qa
                yv = baoa + tc * bard
                body = (h >= 0) & (yv > 0) & (yv < baba)
                t = np.where(body, tc, t)
            for C in (A, B):
                oc = ro - C
                b2 = oc @ d
                c2 = np.einsum('...i,...i', oc, oc) - r * r
                h2 = b2 * b2 - c2
                t2 = -b2 - np.sqrt(np.maximum(h2, 0))
                t = np.where((h2 >= 0) & (t2 < t), t2, t)
            hit = np.isfinite(t)
            tt = np.where(hit, t, 0)
            P = ro + tt[..., None] * d
            k = np.clip(((P - A) @ ba) / max(baba, 1e-9), 0, 1)
            n = (P - (A + k[..., None] * ba)) / r
            z = np.where(hit, P @ d, np.inf).astype(np.float32)
            commit(sl, z, n.astype(np.float32), P, mat, pr.part)
        else:
            verts, tris, uvs, vnorms, two_sided = pr.data
            px, py, pz = project(verts)
            for (i0, i1, i2) in tris:
                e1 = verts[i1] - verts[i0]
                e2 = verts[i2] - verts[i0]
                fn = np.cross(e1, e2)
                ln = np.linalg.norm(fn)
                if ln < 1e-12:
                    continue
                fn = fn / ln
                if vnorms is not None and fn @ (vnorms[i0] + vnorms[i1] + vnorms[i2]) < 0:
                    fn = -fn
                if fn @ d > 0:
                    if not two_sided:
                        continue
                    fn = -fn
                    flip = True
                else:
                    flip = False
                X = np.array([px[i0], px[i1], px[i2]])
                Y = np.array([py[i0], py[i1], py[i2]])
                x0, x1, y0, y1 = bbox_of(X.min(), X.max(), Y.min(), Y.max())
                if x0 >= x1 or y0 >= y1:
                    continue
                gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
                den = (Y[1] - Y[2]) * (X[0] - X[2]) + (X[2] - X[1]) * (Y[0] - Y[2])
                if abs(den) < 1e-9:
                    continue
                w0 = ((Y[1] - Y[2]) * (gx - X[2]) + (X[2] - X[1]) * (gy - Y[2])) / den
                w1 = ((Y[2] - Y[0]) * (gx - X[2]) + (X[0] - X[2]) * (gy - Y[2])) / den
                w2 = 1 - w0 - w1
                eps = -1e-4
                inside = (w0 >= eps) & (w1 >= eps) & (w2 >= eps)
                if not inside.any():
                    continue
                zz = w0 * pz[i0] + w1 * pz[i1] + w2 * pz[i2]
                z = np.where(inside, zz, np.inf).astype(np.float32)
                if vnorms is not None:
                    n = w0[..., None] * vnorms[i0] + w1[..., None] * vnorms[i1] + w2[..., None] * vnorms[i2]
                    n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-9
                    if flip:
                        n = -n
                else:
                    n = np.broadcast_to(fn, z.shape + (3,))
                P = w0[..., None] * verts[i0] + w1[..., None] * verts[i1] + w2[..., None] * verts[i2]
                albedo = None
                if mat.tex is not None and uvs is not None:
                    u = w0 * uvs[i0][0] + w1 * uvs[i1][0] + w2 * uvs[i2][0]
                    v = w0 * uvs[i0][1] + w1 * uvs[i1][1] + w2 * uvs[i2][1]
                    albedo = mat.tex(u, v).astype(np.float32)
                commit((slice(y0, y1), slice(x0, x1)), z, np.asarray(n, np.float32), P, mat, pr.part, albedo)

    cover = np.isfinite(depth)
    ndl = nrm @ SUN
    wrap = np.clip((ndl + 0.35) / 1.35, 0, 1)
    sky = 0.5 + 0.5 * np.clip(nrm[..., 1], -1, 1)
    view = np.clip(-(nrm @ d), 0, 1)
    if toy:
        lit = (0.50 + 0.20 * sky + 0.50 * wrap) * light
        lit *= 1.0 - 0.16 * (1.0 - view) ** 2.5
    else:
        lit = (0.34 + 0.20 * sky + 0.66 * wrap) * light
        lit *= 1.0 - 0.30 * (1.0 - view) ** 2.5
    lit *= 0.80 + 0.20 * np.clip(posy / 0.6, 0, 1)  # ground occlusion
    half = SUN - d
    half /= np.linalg.norm(half)
    spec = spc * np.clip(nrm @ half, 0, 1) ** (16 if toy else 24)
    col = alb * lit[..., None] + spec[..., None] * (1.3 if toy else 1.0)
    if toy:
        rim = (1.0 - view) ** 3 * np.clip(nrm[..., 1] * 0.5 + 0.5, 0, 1) * 0.16
        col = col + rim[..., None] * np.array([1.0, 0.92, 0.82], np.float32)
    col = col * (1 - emi[..., None]) + alb * emi[..., None] * 1.15 + np.clip(alb - 0.6, 0, None) * emi[..., None] * 0.3

    if ink:
        inkm = np.zeros((H, W), bool)
        dz = 0.06 * 1.0
        for sy_, sx_ in ((0, 1), (1, 0)):
            pb = np.roll(np.roll(part, sy_, 0), sx_, 1)
            db = np.roll(np.roll(depth, sy_, 0), sx_, 1)
            with np.errstate(invalid='ignore'):
                diff = np.where(np.isfinite(depth) & np.isfinite(db), depth - db, 0)
            edge = cover & (pb != part) & np.isfinite(db) & (np.abs(diff) > dz)
            inkm |= edge & (diff > 0)
            inkm |= np.roll(np.roll(edge & (diff < 0), -sy_, 0), -sx_, 1)
        inkm &= cover
        col = np.where(inkm[..., None], col * (0.78 if toy else 0.55), col)

    alpha = cover.astype(np.float32)
    if outline > 0:
        r_out = outline * ss
        k = int(math.ceil(r_out))
        yy, xx = np.mgrid[-k : k + 1, -k : k + 1]
        disk = (xx * xx + yy * yy) <= r_out * r_out
        ring = ndimage.binary_dilation(cover, structure=disk) & ~cover
        dark = np.stack([ndimage.grey_dilation(col[..., i] * cover, footprint=disk) for i in range(3)], -1) * (0.5 if toy else 0.32)
        col = np.where(ring[..., None], dark, col)
        alpha = np.where(ring, 0.9, alpha)

    col = np.clip(col, 0, 1)
    pm = col * alpha[..., None]
    h_, w_ = H // ss, W // ss
    pm = pm.reshape(h_, ss, w_, ss, 3).mean(axis=(1, 3))
    a = alpha.reshape(h_, ss, w_, ss).mean(axis=(1, 3))
    rgb_out = np.where(a[..., None] > 1e-4, pm / np.maximum(a[..., None], 1e-4), 0)
    out = np.dstack([np.clip(rgb_out * 255 + 0.5, 0, 255), np.clip(a * 255 + 0.5, 0, 255)]).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    return Image.fromarray(out, 'RGBA')


def trim_to_cell(img: Image.Image, pad: int = 4) -> Image.Image:
    """Ensure a transparent border (crop nothing; assert-friendly)."""
    a = np.array(img)
    a[:pad, :, 3] = 0
    a[-pad:, :, 3] = 0
    a[:, :pad, 3] = 0
    a[:, -pad:, 3] = 0
    return Image.fromarray(a, 'RGBA')
