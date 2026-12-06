# Asset integration progress

- Regenerate with `python tools/assets/build_all.py` using `tools/assets/requirements.txt`. The pipeline packs 120 sprites into 35 clips in a 1920×2304 texture, plus eight portrait backgrounds. Original PNGs remain in place. The build writes region coordinates, frame timing, frame bounds and pivots. Development previews and ChatGPT generated source strips live outside the runtime asset bundle.
- The home portrait uses supplied idle sprites. During play, the artwork covers the viewport while the existing road surface is replaced by moving markings over the painted track. Crowd and opposing sprites use the shared atlas. The spike platform, gate pillars, pickups, bursts and confetti also use supplied art.
- The wooden gate opens after the track finishes, holds its final frame, and is followed by a raised blue flag and the existing results overlay. The other three castle clips and 15 skin poses are available in the debug asset viewer. The source skin sheet has one pose per skin and this runner has no active skin shop.
- Combat still uses the existing damage and encounter eligibility rules. Forward travel pauses for the existing combat timer. The capture clock delays the existing one-time reward commit. Boss health remains unmodeled by the base game. Boss defeat uses a visual tilt. The original enemy fall strip is used for the enemy defeat reaction. Broad per-unit hit states and new obstacle mechanics were outside the asset change.
- Processor previews permit frame review on light and dark backgrounds. The 1080×2400 Android emulator run confirmed the updated crowd and gate layout, a level 9 encounter, and a level clear.
- No edits to TopOn, PlayReferral, native Android configuration, signing, reward formulas or preference keys.

## Expanded runner animation pass

- Six ChatGPT generated in-between frames are interleaved with each supplied six-pose cycle for blue running, blue attacks, and red enemy running. The red enemy fight cycle uses six generated key poses with six generated transitions. All generated strips are cleaned, cropped, normalized to the same feet anchor, and packed by `tools/assets/build_all.py`.
- Player and enemy sizes are increased in the gameplay projection. Crowds above 12 draw up to 10 visible player runners and 8 visible standard enemies; the badges continue to show the true gameplay counts and sit above the front row. Runner shadows use an unblurred oval to reduce per-frame raster work.
- Road scrolling and character animation use a separate visual clock. This keeps road movement running while a fight pauses level progress.
- Source strip prompts and generated filenames are recorded in `tools/assets/GENERATED_ANIMATION_ASSETS.md`. The generated strip files are source inputs for the asset build; the game loads only the packed atlas.
- Atlas and emulator frame reviews show consistent runner scale and foot placement. A 24.4-second emulator recording contains 787 frames (about 32 frames per second in the recording). This is a smoke check; physical-device profiling and a broader device matrix remain unmeasured.
- `flutter analyze` completed with no issues and `flutter build apk --debug` succeeded. Emulator captures are in `docs/screenshots/runner-smooth-running.png`, `docs/screenshots/runner-smooth-fight.png`, and `docs/screenshots/gameplay-smooth-final.mp4`.
