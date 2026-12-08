"""Renders the 8 themed world castles and patches animations.json.

Adds ``castle`` to every world entry (atlas, portal rect, facade clips) and
packs ``atlases/castle_<id>.png``, loaded with its world.

Run:  python build_castles_only.py
"""

from __future__ import annotations

import json
import time
from concurrent.futures import ProcessPoolExecutor

from PIL import Image

import build_all
import castles


def main() -> None:
    t0 = time.time()
    meta_path = build_all.OUT / 'metadata/animations.json'
    metadata = json.loads(meta_path.read_text(encoding='utf-8'))
    ids = [w['id'] for w in metadata['worlds']]
    with ProcessPoolExecutor() as pool:
        built = list(pool.map(castles.build_world_castle, ids))
    previews = []
    for w, (items, meta) in zip(metadata['worlds'], built):
        rel = f"atlases/castle_{w['id']}.png"
        metadata['clips'].update(build_all.pack_atlas(items, rel))
        w['castle'] = {'atlas': rel, **meta}
        previews.append(items[1][1][0])
    castle_atlases = [w['castle']['atlas'] for w in metadata['worlds']]
    metadata['lazy_atlases'] = [a for a in metadata.get('lazy_atlases', []) if a not in castle_atlases] + castle_atlases
    meta_path.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    board = Image.new('RGBA', (4 * 320, 2 * 320), (52, 44, 92, 255))
    for i, im in enumerate(previews):
        board.alpha_composite(im.resize((320, 320), Image.Resampling.LANCZOS), ((i % 4) * 320, (i // 4) * 320))
    board.convert('RGB').save(build_all.PREVIEWS / 'castles-review.jpg', quality=92)
    for w in ids:
        with Image.open(build_all.OUT / f'atlases/castle_{w}.png') as im:
            print(f'  castle_{w}: {im.size}')
    print(f'castles built in {time.time() - t0:.0f}s')


if __name__ == '__main__':
    main()
