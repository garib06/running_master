"""Renders the Guardian bosses and patches animations.json.

Per Guardian: ``atlases/boss_<id>.png`` (idle, attack and swell clips), listed
under ``lazy_atlases`` so the game loads only the current level's Guardian.
The classic knight (``atlases/boss.png``) is built by build_all.py.

Run:  python build_guardians_only.py
"""

from __future__ import annotations

import json
import time
from concurrent.futures import ProcessPoolExecutor

from PIL import Image, ImageDraw

import build_all
import guardians as G


def _review(results: dict[str, list[tuple]], out) -> None:
    """Every Guardian: idle frames, attack frames and the swell."""
    cell = 128
    cols = 6 + 6 + 6
    board = Image.new('RGBA', (130 + cols * cell, len(results) * (cell + 8) + 8), (52, 44, 92, 255))
    d = ImageDraw.Draw(board)
    for row, (gid, items) in enumerate(results.items()):
        y = 8 + row * (cell + 8)
        d.text((8, y + cell // 2 - 6), G.BY_ID[gid].name, fill='white')
        x = 130
        for _, frames, *_ in items:
            for f in frames:
                board.alpha_composite(f.resize((cell, cell), Image.Resampling.LANCZOS), (x, y))
                x += cell
    board.convert('RGB').save(out, quality=90)


def main() -> None:
    t0 = time.time()
    ids = [g.id for g in G.GUARDIANS]
    with ProcessPoolExecutor() as pool:
        done = list(pool.map(G.guardian_items, ids))
    results = dict(zip(ids, done))
    print(f'rendered in {time.time() - t0:.0f}s')

    meta_path = build_all.OUT / 'metadata/animations.json'
    metadata = json.loads(meta_path.read_text(encoding='utf-8'))
    clips: dict = metadata['clips']
    rels = [f'atlases/boss_{gid}.png' for gid in ids]
    for name in [n for n, c in clips.items() if c['atlas'] in rels]:
        del clips[name]
    for gid, rel in zip(ids, rels):
        clips.update(build_all.pack_atlas(results[gid], rel))

    metadata['atlases'] = [a for a in metadata['atlases'] if a not in rels] + rels
    metadata['lazy_atlases'] = [a for a in metadata.get('lazy_atlases', []) if a not in rels] + rels
    metadata['guardians'] = [
        {'id': 'knight', 'name': 'Royal Knight', 'prefix': 'boss', 'atlas': 'atlases/boss.png'},
        *({'id': g.id, 'name': g.name, 'prefix': f'boss_{g.id}', 'atlas': rel} for g, rel in zip(G.GUARDIANS, rels)),
    ]
    meta_path.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')

    build_all.PREVIEWS.mkdir(parents=True, exist_ok=True)
    _review(results, build_all.PREVIEWS / 'guardians-review.jpg')
    for rel in rels:
        with Image.open(build_all.OUT / rel) as im:
            print(f'  {rel}: {im.size}')
    print(f'guardians built in {time.time() - t0:.0f}s')


if __name__ == '__main__':
    main()
