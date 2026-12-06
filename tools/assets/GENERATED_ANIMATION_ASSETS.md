# Generated runner animation strips

These local source strips were generated with ChatGPT image generation from the supplied character sheets. The prompts kept the runner design, camera, scale, and bottom foot anchor consistent. No third-party asset generator was used.

| Runtime clip | Source poses | Generated strip inputs | Atlas result |
| --- | --- | --- | --- |
| `run` | Blue runner row 1 in `assets/characters/Blue Runner Animation Sprite Sheet-7.png` | `tools/assets/generated/run-inbetweens.png` | 6 source poses interleaved with 6 new poses |
| `attack` | Blue runner row 3 in the same source sheet | `tools/assets/generated/attack-inbetweens.png` | 6 source poses interleaved with 6 new poses |
| `enemy` | Red runner row in `assets/background/ChatGPT Image Dec 5, 2026, 08_34_32 PM-2.png` | `tools/assets/generated/enemy-run-inbetweens.png` | 6 source poses interleaved with 6 new poses |
| `enemy_attack` | Generated red melee cycle | `tools/assets/generated/enemy-fight-inbetweens.png`, `tools/assets/generated/enemy-fight-interstitials.png` | 6 generated poses interleaved with 6 transitions |

The prompts requested six transparent, evenly spaced full-body poses with a fixed bottom foot anchor. The build script removes disconnected alpha specks, preserves the subject's soft edge, trims transparent margins, normalizes each pose to a shared 168×160 px fit area, and packs frames into `assets/generated/atlases/gameplay.png`.

The road overlay is generated locally by `tools/assets/build_all.py` as a 12-frame perspective sprite sheet at `assets/generated/atlases/road-motion.png`. Each frame advances the same repeating road bands by one twelfth of a tile cycle; metadata records the frame rectangles and playback rate. At runtime `RunnerArt.drawRoad` renders one atlas frame over the level backdrop, replacing the former loop of per-frame road polygons. This road asset is procedural code art and does not use a third-party generator.

Regenerate the atlas and preview GIFs with:

```powershell
python tools/assets/build_all.py
```

The in-between strips are source material under `tools/assets/generated/`; only the packed atlas and metadata are loaded by the game. Original supplied assets remain unchanged.
