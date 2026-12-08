"""Imports the recorded (CC0 / CC-BY) sounds used by the Guardian fight and
the castle capture. See assets/audio/sfx/CREDITS.md for sources.

Download the four source files into one folder first (URLs in CREDITS.md),
then run:

    python import_sfx.py <download-folder>

7z archives are opened with Windows' tar.exe (libarchive); audio is decoded
and resampled with ffmpeg. Every cue is trimmed, faded and normalised by
sfx._save, like the synthesised ones.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

import sfx

SR = sfx.SR
TAR = r'C:\Windows\System32\tar.exe'
FFMPEG = shutil.which('ffmpeg') or next(
    (str(p) for p in Path('C:/').glob('ffmpeg*/bin/ffmpeg.exe')), 'ffmpeg'
)

PUNCHES = ('hit07', 'hit02', 'hit26', 'hit08')
KNOCKOUT = 'hit20'
DOOR = 'qubodup-DoorOpen05'
CHEER = 'Gregor Quendel - Crowd Cheering Sounds - 04 - Strong cheering - II - Short.mp3'


def _decode(path: Path) -> np.ndarray:
    raw = subprocess.run(
        [FFMPEG, '-loglevel', 'error', '-i', str(path), '-ac', '1', '-ar', str(SR), '-f', 's16le', '-'],
        check=True, capture_output=True,
    ).stdout
    return np.frombuffer(raw, np.int16).astype(np.float64) / 32768.0


def _find(root: Path, name: str) -> Path:
    hits = [p for p in root.rglob('*') if p.is_file() and p.name.startswith(name)]
    hits.sort(key=lambda p: (p.suffix != '.flac', str(p)))
    if not hits:
        raise FileNotFoundError(name)
    return hits[0]


def _trim(x: np.ndarray, start: float, end: float, fade_in: float = 0.005, fade_out: float = 0.05) -> np.ndarray:
    y = x[int(start * SR):int(end * SR)].copy()
    a, b = int(fade_in * SR), int(fade_out * SR)
    if a:
        y[:a] *= np.linspace(0, 1, a)
    if b:
        y[-b:] *= np.linspace(1, 0, b)
    return y


def _onset(x: np.ndarray, floor: float = 0.02) -> float:
    i = int(np.argmax(np.abs(x) > floor))
    return max(0.0, i / SR - 0.004)


def _tail(x: np.ndarray, floor: float = 0.01) -> float:
    idx = np.nonzero(np.abs(x) > floor)[0]
    return (idx[-1] / SR + 0.03) if len(idx) else len(x) / SR


def _resample(x: np.ndarray, factor: float) -> np.ndarray:
    """Plays [x] slower by [factor] (>1 = lower and longer)."""
    n = int(len(x) * factor)
    return np.interp(np.arange(n) / factor, np.arange(len(x)), x)


def _mix(*parts: tuple[np.ndarray, float, float]) -> np.ndarray:
    """Mixes (signal, start seconds, gain) parts."""
    n = max(int(s * SR) + len(x) for x, s, _ in parts)
    out = np.zeros(n)
    for x, s, g in parts:
        i = int(s * SR)
        out[i:i + len(x)] += x * g
    return out


def main(src: Path) -> None:
    work = Path(tempfile.mkdtemp())
    for archive in src.glob('*.7z'):
        subprocess.run([TAR, '-xf', str(archive), '-C', str(work)], check=True)
    for archive in src.glob('*.zip'):
        subprocess.run([TAR, '-xf', str(archive), '-C', str(work)], check=True)

    # Guardian blows: four smooth (unclipped, mid-weight) punch takes.
    for k, name in enumerate(PUNCHES, 1):
        x = _decode(_find(work, name))
        s = _onset(x)
        sfx._save(f'boss_punch_{k}.wav', _trim(x, s, min(s + 0.32, _tail(x)), fade_out=0.08))

    # Knockout: a whoosh into the heaviest punch over a low body thud.
    hit = _decode(_find(work, KNOCKOUT))
    s = _onset(hit)
    hit = _trim(hit, s, min(s + 0.6, _tail(hit)), fade_out=0.2)
    t = np.arange(int(0.7 * SR)) / SR
    thud = np.sin(2 * np.pi * np.cumsum(70 * (1 + 0.8 * np.exp(-t / 0.03))) / SR) * np.exp(-t / 0.22)
    w = np.arange(int(0.16 * SR)) / SR
    whoosh = sfx._lowpass(sfx.rng.normal(size=len(w)), 0.35) * np.sin(np.pi * w / 0.16) ** 2
    sfx._save('boss_knockout.wav', _mix((whoosh, 0.0, 0.35), (hit, 0.13, 1.0), (thud, 0.13, 0.9)))

    # Castle gates: the deepest door creak, slowed into a big gate, landing
    # on a low boom as the doors swing fully open.
    door = _decode(_find(work, DOOR))
    door = _resample(_trim(door, _onset(door, 0.01), _tail(door), fade_out=0.15), 1.25)
    t = np.arange(int(0.6 * SR)) / SR
    boom = (np.sin(2 * np.pi * 55 * t) + 0.5 * np.sin(2 * np.pi * 110 * t)) * np.exp(-t / 0.25)
    sfx._save('door_open.wav', _mix((door, 0.0, 1.0), (boom, len(door) / SR - 0.25, 0.55)))

    # Crowd cheer: the loudest 2.5 s of the strong cheering take.
    cheer = _decode(_find(work, CHEER))
    sfx._save('crowd_cheer.wav', _trim(cheer, 5.0, 7.5, fade_in=0.3, fade_out=0.6))

    # Fanfare: the opening phrase of the victory fanfare.
    fan = _decode(src / 'Heavy_ConceptB.wav')
    sfx._save('fanfare.wav', _trim(fan, 0.0, 2.9, fade_in=0.01, fade_out=0.4))

    # Victory moment: the fanfare's closing bars over the cheer.
    end = _trim(fan, 7.0, 9.6, fade_in=0.05, fade_out=0.8)
    sfx._save('castle_captured.wav', _mix((end, 0.0, 1.0), (_trim(cheer, 5.4, 7.9, 0.2, 0.7), 0.15, 0.55)))


if __name__ == '__main__':
    main(Path(sys.argv[1]))
