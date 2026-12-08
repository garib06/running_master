"""Procedural castle-finale sound effects (original synthesis, numpy only).

Writes 22.05 kHz mono 16-bit WAVs to assets/audio/sfx:
  door_open.wav    heavy wooden creak + thud
  crowd_cheer.wav  layered "yay" voices over hand claps
  fanfare.wav      bright brass-like arpeggio with a held chord
  firework.wav     rising whistle, pop and crackle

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


if __name__ == '__main__':
    _save('door_open.wav', door_open())
    _save('crowd_cheer.wav', crowd_cheer())
    _save('fanfare.wav', fanfare())
    _save('firework.wav', firework())
