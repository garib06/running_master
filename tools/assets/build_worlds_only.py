"""Rebuilds only the 8 world asset sets and patches animations.json['worlds'].

Faster than build_all.py when iterating on scenery, tiles or backdrops.
"""
from __future__ import annotations

import json
import time

import build_all
import worlds


def main() -> None:
    t = time.time()
    meta_path = build_all.OUT / 'metadata/animations.json'
    metadata = json.loads(meta_path.read_text(encoding='utf-8'))
    old = {w['id']: w for w in metadata.get('worlds', [])}
    metadata['worlds'] = worlds.build_all(build_all.OUT, build_all.PREVIEWS, build_all.pack_atlas)
    for w in metadata['worlds']:
        if 'castle' in old.get(w['id'], {}):
            w['castle'] = old[w['id']]['castle']
    meta_path.write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    for w in metadata['worlds']:
        print(w['id'], {k: v for k, v in w.items() if k == 'atlas'})
    print(f'worlds rebuilt in {time.time() - t:.0f}s')


if __name__ == '__main__':
    main()
