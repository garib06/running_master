"""Procedural castle-finale sound effects (original synthesis, numpy only).

Writes 22.05 kHz mono 16-bit WAVs to assets/audio/sfx:
  door_open.wav    heavy wooden creak + thud
  crowd_cheer.wav  layered "yay" voices over hand claps
  fanfare.wav      bright brass-like arpeggio with a held chord
  firework.wav     rising whistle, pop and crackle
  boss_roar.wav    the Guardian's growl as he comes into view
  boss_drums.wav   war-drum roll when the Guardian fight starts
  boss_hit.wav     heavy punch thump with an armour clang
  boss_defeat.wav  falling groan, crash and a bright victory chime

Run:  python sfx.py
"""

from __future__ import annotations

import wave
from pathlib import Path

import numpy as np

SR = 22050
OUT = Path(__file__).resolve().parents[2] / 'assets/audio/sfx'
rng = np.random.default_rng(7)


def _t(sec: float) -> np.ndarray:
    return np.arange(int(sec * SR)) / SR


def _env(n: int, a: float, d: float) -> np.ndarray:
    t = np.arange(n) / SR
    return np.clip(t / max(a, 1e-4), 0, 1) * np.exp(-np.maximum(0, t - a) / max(d, 1e-4))


def _lowpass(x: np.ndarray, k: float) -> np.ndarray:
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc += k * (v - acc)
        y[i] = acc
    return y


def _save(name: str, x: np.ndarray) -> None:
    x = x / max(1e-6, np.max(np.abs(x))) * 0.89
    fade = min(len(x), int(0.01 * SR))
    x[-fade:] *= np.linspace(1, 0, fade)
    data = (x * 32767).astype(np.int16)
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print('wrote', name, f'{len(x) / SR:.2f}s')


def door_open() -> np.ndarray:
    t = _t(1.1)
    # Creak: a stick-slip buzz whose pitch slides down.
    f = 190 - 90 * (t / t[-1]) + 12 * np.sin(2 * np.pi * 5.5 * t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    creak = np.sign(np.sin(ph)) * (0.5 + 0.5 * np.sin(ph * 2.01)) * (rng.random(len(t)) > 0.35)
    creak = _lowpass(creak.astype(float), 0.25) * np.clip(t / 0.08, 0, 1) * np.clip((0.85 - t) / 0.2, 0, 1)
    # Thud at the end of the swing.
    n = len(t)
    thud = np.zeros(n)
    s = int(0.78 * SR)
    tt = np.arange(n - s) / SR
    thud[s:] = np.sin(2 * np.pi * 70 * tt) * np.exp(-tt / 0.09) + _lowpass(rng.normal(size=n - s), 0.08) * np.exp(-tt / 0.05) * 0.8
    return creak * 0.55 + thud


def crowd_cheer() -> np.ndarray:
    t = _t(1.6)
    n = len(t)
    out = np.zeros(n)
    for v in range(14):
        start = rng.uniform(0, 0.25)
        dur = rng.uniform(0.6, 1.1)
        f0 = rng.uniform(220, 420)
        mask = (t >= start) & (t < start + dur)
        tt = t[mask] - start
        bend = f0 * (1 + 0.35 * np.sin(np.pi * np.clip(tt / dur, 0, 1)))
        ph = 2 * np.pi * np.cumsum(bend) / SR
        # Vowel-ish: fundamental + formant-weighted harmonics.
        voice = sum(np.sin(ph * k) * (1.0 / k) * (1.4 if 3 <= k <= 4 else 1.0) for k in range(1, 7))
        env = np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 0.6
        out[mask] += voice * env * rng.uniform(0.4, 1.0)
    breath = _lowpass(rng.normal(size=n), 0.35) * np.sin(np.pi * t / t[-1]) * 0.8
    claps = np.zeros(n)
    for k in range(26):
        s = int(rng.uniform(0.05, 1.45) * SR)
        m = min(n - s, int(0.04 * SR))
        claps[s:s + m] += rng.normal(size=m) * np.exp(-np.arange(m) / (0.006 * SR))
    return out * 0.18 + breath + claps * 0.6


def fanfare() -> np.ndarray:
    notes = [(523.25, 0.0, 0.14), (659.25, 0.14, 0.14), (783.99, 0.28, 0.14), (1046.5, 0.42, 0.75)]
    chord = [523.25, 659.25, 783.99]
    t = _t(1.35)
    out = np.zeros(len(t))

    def brass(f: float, start: float, dur: float, amp: float) -> None:
        mask = (t >= start) & (t < start + dur + 0.25)
        tt = t[mask] - start
        vib = 1 + 0.006 * np.sin(2 * np.pi * 5.8 * tt) * np.clip(tt / 0.2, 0, 1)
        ph = 2 * np.pi * f * np.cumsum(vib) / SR
        tone = sum(np.sin(ph * k) / k ** 0.9 for k in range(1, 9))
        env = np.clip(tt / 0.025, 0, 1) * np.where(tt < dur, 1.0, np.exp(-(tt - dur) / 0.08))
        out[mask] += tone * env * amp

    for f, s, d in notes:
        brass(f, s, d, 1.0)
    for f in chord:
        brass(f / 2, 0.42, 0.75, 0.45)
    return out


def firework() -> np.ndarray:
    t = _t(1.5)
    n = len(t)
    out = np.zeros(n)
    # Whistle rising for 0.45 s.
    m = t < 0.45
    f = 900 + 1500 * (t[m] / 0.45) ** 1.5
    out[m] += np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.25 * np.clip(t[m] / 0.05, 0, 1)
    # Bang.
    s = int(0.47 * SR)
    tt = np.arange(n - s) / SR
    out[s:] += _lowpass(rng.normal(size=n - s), 0.5) * np.exp(-tt / 0.12) * 1.2
    out[s:] += np.sin(2 * np.pi * 55 * tt) * np.exp(-tt / 0.15) * 0.8
    # Crackle tail.
    for k in range(60):
        c = s + int(rng.uniform(0.1, 0.95) * SR)
        w = min(n - c, int(0.008 * SR))
        if w > 0:
            out[c:c + w] += rng.normal(size=w) * np.exp(-np.arange(w) / (0.002 * SR)) * rng.uniform(0.2, 0.6)
    return out


def _noise(n: int, k: float) -> np.ndarray:
    return _lowpass(rng.normal(size=n), k)


def boss_roar() -> np.ndarray:
    """Low, gravelly growl: detuned buzzy voices, a throat formant and air."""
    t = _t(1.35)
    n = len(t)
    shape = np.clip(t / 0.18, 0, 1) * np.clip((1.3 - t) / 0.55, 0, 1)
    # Pitch rises into the roar then sags at the end.
    f0 = 98 + 34 * np.sin(np.pi * np.clip(t / 1.1, 0, 1)) - 18 * np.clip((t - 0.8) / 0.5, 0, 1)
    out = np.zeros(n)
    for det, amp in ((1.0, 1.0), (1.013, 0.8), (0.987, 0.8), (2.01, 0.35)):
        ph = 2 * np.pi * np.cumsum(f0 * det) / SR
        saw = 2 * ((ph / (2 * np.pi)) % 1.0) - 1
        out += saw * amp
    # Growl: fast amplitude flutter.
    flutter = 0.65 + 0.35 * np.sin(2 * np.pi * 31 * t + 2 * np.sin(2 * np.pi * 7 * t))
    throat = _lowpass(out * flutter, 0.12)
    rasp = _noise(n, 0.3) * (0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 23 * t)))
    sub = np.sin(2 * np.pi * np.cumsum(f0 / 2) / SR) * 0.6
    return (throat * 0.9 + rasp * 0.35 + sub) * shape


def boss_drums() -> np.ndarray:
    """Taiko-style roll: three big hits, a quick flam and a final boom."""
    t = _t(1.7)
    n = len(t)
    out = np.zeros(n)

    def drum(at: float, pitch: float, amp: float, decay: float = 0.22) -> None:
        s = int(at * SR)
        tt = np.arange(n - s) / SR
        bend = pitch * (1 + 0.8 * np.exp(-tt / 0.025))
        ph = 2 * np.pi * np.cumsum(bend) / SR
        # Overtones keep the drum audible on small phone speakers.
        body = (np.sin(ph) + 0.55 * np.sin(ph * 1.59) + 0.3 * np.sin(ph * 2.14)) * np.exp(-tt / decay)
        skin = _noise(n - s, 0.45) * np.exp(-tt / 0.018)
        out[s:] += (body + skin * 0.5) * amp

    for at, p, a in ((0.0, 120, 1.0), (0.32, 120, 0.85), (0.64, 135, 0.9),
                     (0.86, 150, 0.55), (0.96, 150, 0.6), (1.08, 100, 1.2)):
        drum(at, p, a, 0.35 if at > 1 else 0.22)
    return out


def boss_hit() -> np.ndarray:
    """Short heavy punch on armour: a low thump plus a metallic ring."""
    t = _t(0.42)
    n = len(t)
    tph = 2 * np.pi * np.cumsum(150 * (1 + 1.5 * np.exp(-t / 0.02))) / SR
    thump = (np.sin(tph) + 0.5 * np.sin(tph * 1.7)) * np.exp(-t / 0.07)
    smack = _noise(n, 0.6) * np.exp(-t / 0.012)
    ring = sum(np.sin(2 * np.pi * f * t) * a for f, a in ((523, 1.0), (1371, 0.6), (2217, 0.35)))
    ring = ring * np.exp(-t / 0.11) * 0.22
    return thump * 1.1 + smack * 0.7 + ring


def boss_defeat() -> np.ndarray:
    """Falling groan, ground-shaking crash, then a bright rising chime."""
    t = _t(1.9)
    n = len(t)
    out = np.zeros(n)
    # Groan sliding down over 0.6 s.
    m = t < 0.65
    f = 140 * (1 - 0.55 * (t[m] / 0.65))
    ph = 2 * np.pi * np.cumsum(f) / SR
    groan = sum(np.sin(ph * k) / k for k in range(1, 6))
    out[m] += _lowpass(groan, 0.2) * np.clip(t[m] / 0.05, 0, 1) * np.clip((0.65 - t[m]) / 0.2, 0, 1) * 0.8
    # Crash as he hits the ground.
    s = int(0.62 * SR)
    tt = np.arange(n - s) / SR
    out[s:] += (np.sin(2 * np.pi * 90 * tt) + 0.6 * np.sin(2 * np.pi * 171 * tt)) * np.exp(-tt / 0.25) * 1.1
    out[s:] += _noise(n - s, 0.35) * np.exp(-tt / 0.09)
    # Victory chime: C-E-G-C sparkle.
    for k, f in enumerate((1046.5, 1318.5, 1568.0, 2093.0)):
        c = int((0.95 + k * 0.09) * SR)
        ct = np.arange(n - c) / SR
        out[c:] += (np.sin(2 * np.pi * f * ct) + 0.3 * np.sin(2 * np.pi * f * 2.0 * ct)) * np.exp(-ct / 0.35) * 0.32
    return out


# ------------------------------------------------- per-Guardian voices


def _tone(t: np.ndarray, f: np.ndarray | float, harmonics=((1, 1.0),)) -> np.ndarray:
    ph = 2 * np.pi * np.cumsum(np.broadcast_to(f, t.shape)) / SR
    return sum(np.sin(ph * k) * a for k, a in harmonics)


def _saw(t: np.ndarray, f: np.ndarray | float) -> np.ndarray:
    ph = np.cumsum(np.broadcast_to(f, t.shape)) / SR
    return 2 * (ph % 1.0) - 1


def _ring(t: np.ndarray, freqs, decay: float) -> np.ndarray:
    return sum(np.sin(2 * np.pi * f * t) * a for f, a in freqs) * np.exp(-t / decay)


def _clicks(n: int, count: int, start: float, spread: float, width: float = 0.004) -> np.ndarray:
    out = np.zeros(n)
    for _ in range(count):
        c = int((start + rng.uniform(0, spread)) * SR)
        w = min(n - c, int(0.03 * SR))
        if w > 0:
            out[c:c + w] += rng.normal(size=w) * np.exp(-np.arange(w) / (width * SR)) * rng.uniform(0.4, 1.0)
    return out


def _envelope(t: np.ndarray, attack: float, end: float, release: float) -> np.ndarray:
    return np.clip(t / attack, 0, 1) * np.clip((end - t) / release, 0, 1)


def _defeat(groan_f: float, crash: np.ndarray, chime=(1046.5, 1318.5, 1568.0, 2093.0)) -> np.ndarray:
    """Falling groan in the Guardian's voice, its own crash, the victory chime."""
    t = _t(1.9)
    n = len(t)
    out = np.zeros(n)
    m = t < 0.65
    f = groan_f * (1 - 0.55 * (t[m] / 0.65))
    ph = 2 * np.pi * np.cumsum(f) / SR
    groan = sum(np.sin(ph * k) / k for k in range(1, 6))
    out[m] += _lowpass(groan, 0.2) * np.clip(t[m] / 0.05, 0, 1) * np.clip((0.65 - t[m]) / 0.2, 0, 1) * 0.8
    s = int(0.62 * SR)
    w = min(len(crash), n - s)
    out[s:s + w] += crash[:w]
    for k, f in enumerate(chime):
        c = int((0.95 + k * 0.09) * SR)
        ct = np.arange(n - c) / SR
        out[c:] += (np.sin(2 * np.pi * f * ct) + 0.3 * np.sin(2 * np.pi * f * 2.0 * ct)) * np.exp(-ct / 0.35) * 0.32
    return out


# Stone Golem: grinding rumble and rock crunch.
def golem_roar() -> np.ndarray:
    t = _t(1.4)
    n = len(t)
    f0 = 70 + 18 * np.sin(np.pi * np.clip(t / 1.2, 0, 1))
    body = _lowpass(_saw(t, f0) + 0.6 * _saw(t, f0 * 2.02), 0.1)
    grind = _noise(n, 0.15) * (0.6 + 0.4 * np.sin(2 * np.pi * 11 * t))
    return (body * 0.9 + grind * 0.6 + _clicks(n, 26, 0.1, 1.1) * 0.35) * _envelope(t, 0.2, 1.35, 0.5)


def golem_hit() -> np.ndarray:
    t = _t(0.4)
    n = len(t)
    thump = _tone(t, 120 * (1 + 1.2 * np.exp(-t / 0.02)), ((1, 1.0), (2.3, 0.4))) * np.exp(-t / 0.08)
    return thump + _noise(n, 0.25) * np.exp(-t / 0.05) * 0.8 + _clicks(n, 8, 0.0, 0.08) * 0.5


def golem_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    crash = (_noise(n, 0.2) * np.exp(-t / 0.3) + _clicks(n, 30, 0.0, 0.5) * 0.6 + _tone(t, 70, ((1, 1), (2.1, 0.5))) * np.exp(-t / 0.3)) * 1.1
    return _defeat(110, crash)


# Swamp Ogre: belly grunts and a wooden club.
def ogre_roar() -> np.ndarray:
    t = _t(1.3)
    out = np.zeros(len(t))
    for at, dur, f in ((0.0, 0.32, 120), (0.42, 0.8, 100)):
        m = (t >= at) & (t < at + dur)
        tt = t[m] - at
        f0 = f * (1.15 - 0.35 * tt / dur)
        voice = _lowpass(_saw(tt, f0) + 0.5 * _saw(tt, f0 * 1.5), 0.14)
        flutter = 0.7 + 0.3 * np.sin(2 * np.pi * 19 * tt)
        out[m] += voice * flutter * np.clip(tt / 0.04, 0, 1) * np.clip((dur - tt) / 0.12, 0, 1)
    return out


def ogre_hit() -> np.ndarray:
    t = _t(0.38)
    n = len(t)
    thud = _tone(t, 95 * (1 + 1.4 * np.exp(-t / 0.018)), ((1, 1.0), (1.6, 0.5))) * np.exp(-t / 0.09)
    knock = _ring(t, ((410, 1.0), (690, 0.6)), 0.05) * 0.5
    return thud * 1.1 + knock + _noise(n, 0.5) * np.exp(-t / 0.01) * 0.5


def ogre_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    crash = _tone(t, 80, ((1, 1), (1.7, 0.6))) * np.exp(-t / 0.28) * 1.2 + _noise(n, 0.3) * np.exp(-t / 0.08)
    return _defeat(130, crash)


# Frost Yeti: rising howl and icy cracks.
def yeti_roar() -> np.ndarray:
    t = _t(1.5)
    n = len(t)
    f0 = 260 + 220 * np.sin(np.pi * np.clip(t / 0.9, 0, 1)) * (t < 0.9) + 330 * (t >= 0.9) * np.exp(-(t - 0.9) / 1.5)
    f0 = np.maximum(f0, 220) * (1 + 0.025 * np.sin(2 * np.pi * 6 * t))
    voice = _tone(t, f0, ((1, 1.0), (2, 0.45), (3, 0.2)))
    breath = _noise(n, 0.5) * 0.25
    return (voice * 0.8 + breath) * _envelope(t, 0.15, 1.45, 0.5)


def yeti_hit() -> np.ndarray:
    t = _t(0.42)
    n = len(t)
    crack = (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.2)) * np.exp(-t / 0.03)
    ice = _ring(t, ((2600, 1.0), (3900, 0.6), (5200, 0.3)), 0.12) * 0.35
    thump = _tone(t, 140 * (1 + np.exp(-t / 0.02))) * np.exp(-t / 0.06)
    return crack * 0.7 + ice + thump * 0.8


def yeti_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    shatter = (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.2)) * np.exp(-t / 0.18) * 0.6
    crash = shatter + _ring(t, ((1800, 1), (2900, 0.7), (4300, 0.4)), 0.35) * 0.4 + _tone(t, 90) * np.exp(-t / 0.2)
    return _defeat(320, crash)


# Magma Brute: hissing steam and lava bursts.
def magma_roar() -> np.ndarray:
    t = _t(1.4)
    n = len(t)
    hiss = (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.25)) * np.clip(t / 0.6, 0, 1) * 0.5
    bubbles = np.zeros(n)
    for _ in range(14):
        c = int(rng.uniform(0.05, 1.1) * SR)
        w = min(n - c, int(0.08 * SR))
        tt = np.arange(w) / SR
        bubbles[c:c + w] += np.sin(2 * np.pi * rng.uniform(180, 420) * tt * (1 + 3 * tt)) * np.exp(-tt / 0.025)
    growl = _lowpass(_saw(t, 85 + 20 * np.sin(np.pi * t / 1.4)), 0.12)
    return (hiss + bubbles * 0.5 + growl * 0.8) * _envelope(t, 0.1, 1.35, 0.45)


def magma_hit() -> np.ndarray:
    t = _t(0.45)
    n = len(t)
    boom = _tone(t, 110 * (1 + 1.3 * np.exp(-t / 0.02)), ((1, 1.0), (2.2, 0.4))) * np.exp(-t / 0.08)
    sizzle = (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.3)) * np.exp(-t / 0.15) * 0.35
    return boom * 1.1 + sizzle


def magma_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    crash = _tone(t, 75, ((1, 1), (2.4, 0.5))) * np.exp(-t / 0.3) * 1.1 + (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.25)) * np.exp(-t / 0.4) * 0.45
    return _defeat(120, crash)


# Sand Pharaoh: echoing horn call and a sand whoosh.
def pharaoh_roar() -> np.ndarray:
    t = _t(1.6)
    n = len(t)
    horn = np.zeros(n)
    for at, f in ((0.0, 196.0), (0.45, 261.6)):
        m = t >= at
        tt = t[m] - at
        voice = _lowpass(_saw(tt, f) + 0.7 * _saw(tt, f * 1.5), 0.22)
        horn[m] += voice * np.clip(tt / 0.08, 0, 1) * np.exp(-np.maximum(0, tt - 0.5) / 0.3)
    echo = np.zeros(n)
    for d, a in ((0.18, 0.4), (0.36, 0.2)):
        k = int(d * SR)
        echo[k:] += horn[:-k] * a
    return (horn + echo) * _envelope(t, 0.05, 1.55, 0.4)


def pharaoh_hit() -> np.ndarray:
    t = _t(0.5)
    n = len(t)
    gong = _ring(t, ((310, 1.0), (523, 0.7), (787, 0.45)), 0.18) * 0.6
    whoosh = _noise(n, 0.4) * np.sin(np.pi * np.clip(t / 0.25, 0, 1)) * 0.4
    thump = _tone(t, 130 * (1 + np.exp(-t / 0.02))) * np.exp(-t / 0.06)
    return gong + whoosh + thump


def pharaoh_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    crash = _ring(t, ((220, 1.0), (370, 0.7), (555, 0.5)), 0.5) * 0.6 + _noise(n, 0.35) * np.exp(-t / 0.35) * 0.5
    return _defeat(160, crash)


# Shadow Samurai: blade shing and metal clashes.
def shadow_roar() -> np.ndarray:
    t = _t(1.3)
    n = len(t)
    sweep = (rng.normal(size=n) - _lowpass(rng.normal(size=n), 0.35)) * np.clip(t / 0.35, 0, 1) * np.exp(-np.maximum(0, t - 0.35) / 0.12)
    shing = _ring(np.maximum(0, t - 0.35), ((2200, 1.0), (3300, 0.6), (4700, 0.35)), 0.4) * (t > 0.35) * 0.4
    growl = _lowpass(_saw(t, 105 + 25 * np.sin(np.pi * t / 1.3)), 0.12) * _envelope(t, 0.4, 1.25, 0.4)
    return sweep * 0.5 + shing + growl * 0.7


def shadow_hit() -> np.ndarray:
    t = _t(0.36)
    n = len(t)
    clash = _ring(t, ((1800, 1.0), (2700, 0.7), (4100, 0.45), (5300, 0.25)), 0.09) * 0.55
    return clash + _noise(n, 0.7) * np.exp(-t / 0.008) * 0.6 + _tone(t, 160) * np.exp(-t / 0.05) * 0.6


def shadow_defeat() -> np.ndarray:
    n = int(1.3 * SR)
    t = np.arange(n) / SR
    crash = _ring(t, ((900, 1.0), (1500, 0.7), (2300, 0.4)), 0.45) * 0.45 + _tone(t, 85) * np.exp(-t / 0.25) + _noise(n, 0.4) * np.exp(-t / 0.06) * 0.5
    return _defeat(140, crash)


GUARDIAN_IDS = ('golem', 'ogre', 'yeti', 'magma', 'pharaoh', 'shadow')

BOSS_SOUNDS = (
    ('boss_roar.wav', boss_roar),
    ('boss_drums.wav', boss_drums),
    ('boss_defeat.wav', boss_defeat),
    *((f'boss_{g}_{cue}.wav', globals()[f'{g}_{cue}']) for g in GUARDIAN_IDS for cue in ('roar', 'defeat')),
)


if __name__ == '__main__':
    _save('door_open.wav', door_open())
    _save('crowd_cheer.wav', crowd_cheer())
    _save('fanfare.wav', fanfare())
    _save('firework.wav', firework())
    for name, make in BOSS_SOUNDS:
        _save(name, make())
