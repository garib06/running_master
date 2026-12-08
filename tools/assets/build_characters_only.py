"""Renders the 15 store characters and patches animations.json.

Per character: ``atlases/players_<id>.png`` (gameplay: 16 run headings, 8 idle
and attack headings, fall, cheer) and ``atlases/preview_<id>.png`` (Store
turntable, Home front idle and cheer). One ``atlases/portraits.png`` holds a
card portrait of every character. These atlases are listed under
``lazy_atlases`` so the game loads them only for the selected character.

Run:  python build_characters_only.py
"""

from __future__ import annotations

import json
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw

import build_all
import characters as C

OLD_ATLASES = (
    'atlases/players_blue.png',
    'atlases/players_mint.png',
    'atlases/players_gold.png',
    'atlases/players_violet.png',
    'atlases/skins.png',
)


def _render(cid: str) -> tuple[str, list, list, Image.Image]:
    ch = C.BY_ID[cid]
    return cid, C.character_items(ch), C.preview_items(ch), C.portrait(ch)


def _review(results: dict, out: Path) -> None:
    """All characters: 16 headings mid-stride, plus their card portrait."""
    view_w, view_h = 72, 86
    rows = list(results)
    board = Image.new('RGBA', (110 + 16 * view_w + 130, len(rows) * (view_h + 6) + 10), (52, 44, 92, 255))
    d = ImageDraw.Draw(board)
    for ri, cid in enumerate(rows):
        items, _, portrait = results[cid]
        y = 6 + ri * (view_h + 6)
        d.text((6, y + view_h // 2 - 6), C.BY_ID[cid].name, fill='white')
        runs = {name: frames for name, frames, *_ in items}
        for k in range(16):
            fr = runs[f'{C.BY_ID[cid].prefix}run_d{k:02d}'][3]
            board.alpha_composite(fr.resize((view_w, view_h), Image.Resampling.LANCZOS), (110 + k * view_w, y))
        board.alpha_composite(portrait.resize((view_h, view_h), Image.Resampling.LANCZOS), (110 + 16 * view_w + 20, y))
    board.convert('RGB').save(out, quality=92)


def main() -> None:
    t0 = time.time()
    with ProcessPoolExecutor() as pool:
        done = list(pool.map(_render, [c.id for c in C.CHARACTERS]))
    results = {cid: (items, prev, por) for cid, items, prev, por in done}
    print(f'rendered in {time.time() - t0:.0f}s')

    meta_path = build_all.OUT / 'metadata/animations.json'
    metadata = json.loads(meta_path.read_text(encoding='utf-8'))
    clips: dict = metadata['clips']
    # Drop the old recolour skins and showcase sheet.
    for name in [n for n, c in clips.items() if c['atlas'] in OLD_ATLASES]:
        del clips[name]
    for rel in OLD_ATLASES:
        p = build_all.OUT / rel
        if p.exists():
            p.unlink()
    atlases = [a for a in metadata['atlases'] if a not in OLD_ATLASES and not a.startswith(('atlases/players_', 'atlases/preview_')) and a != 'atlases/portraits.png']

    lazy: list[str] = []
    roster: list[dict] = []
    for ch in C.CHARACTERS:
        items, prev, _ = results[ch.id]
        play_rel = f'atlases/players_{ch.id}.png'
        prev_rel = f'atlases/preview_{ch.id}.png'
        clips.update(build_all.pack_atlas(items, play_rel))
        clips.update(build_all.pack_atlas(prev, prev_rel))
        p = ch.prefix
        for alias, target in (
            ('run', 'run_d00'), ('run_back', 'run_d00'), ('run_left', 'run_d14'), ('run_right', 'run_d02'),
            ('run_front', 'run_d08'), ('idle', 'idle_d00'), ('attack', 'attack_d04'), ('attack_left', 'attack_d12'),
        ):
            clips[f'{p}{alias}'] = dict(clips[f'{p}{target}'])
        lazy += [play_rel, prev_rel]
        roster.append({'id': ch.id, 'name': ch.name, 'prefix': p, 'atlas': play_rel, 'preview': prev_rel})
    portraits = [(f'portrait_{ch.id}', [results[ch.id][2]], 1, True, (0.5, 1.0)) for ch in C.CHARACTERS]
    clips.update(build_all.pack_atlas(portraits, 'atlases/portraits.png'))
    atlases.append('atlases/portraits.png')

    metadata['atlases'] = atlases + lazy
    # Keep other lazily loaded sheets (Guardians) listed.
    keep = [a for a in metadata.get('lazy_atlases', []) if not a.startswith(('atlases/players_', 'atlases/preview_'))]
    metadata['lazy_atlases'] = keep + lazy
    metadata['characters'] = roster
    meta_path.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')

    build_all.PREVIEWS.mkdir(parents=True, exist_ok=True)
    _review(results, build_all.PREVIEWS / 'characters-review.jpg')
    for ch in C.CHARACTERS:
        with Image.open(build_all.OUT / f'atlases/players_{ch.id}.png') as im:
            print(f'  players_{ch.id}: {im.size}')
    print(f'characters built in {time.time() - t0:.0f}s')


if __name__ == '__main__':
    main()
