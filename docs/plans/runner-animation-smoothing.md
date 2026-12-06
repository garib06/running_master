# Smooth Runner Animations and Larger Characters

Make running, fighting, and road motion feel smooth, while making both the player crowd and enemy runners larger and easy to read. Reinspect the supplied source sheets, rebuild the runtime sprite atlas, and tune how animation, projection, and drawing work together.

## In scope

- Recheck the supplied character sheets, frame crops, pivots, and animation timing. Use supplied art as the visual source and only code or ChatGPT for asset work.
- Use ChatGPT to generate in-between poses for the player and enemy run and fight cycles, then pack the reviewed frames into the runtime atlas with code.
- Improve motion across running, attacks, enemy reactions, and the scrolling track, including investigating frame pacing and rendering load.
- Increase the visible size of player and enemy characters while keeping their feet aligned to the road in perspective.
- At high crowd counts, prioritize larger, clearer runners and draw fewer visible individuals while keeping the true count badge.
- Verify animations, character readability, and performance on the Android emulator; record the evidence.

## Current behavior

The runtime atlas contains six frames each for player running and enemy running, six player attack frames, and four enemy fall frames. Flame advances each clip by discrete frame selection. Gameplay, animation, and road scrolling use the same elapsed-time path; update deltas are capped at 40 ms. The crowd currently draws up to 48 individuals, and each drawn runner gets a blurred ground shadow. These are investigation points; profiling is needed to tell which ones cause the visible lag.

## Approach

Review the source sheets and current crop manifest. Generate additional poses with ChatGPT that match the existing character design, pose direction, scale, and foot anchor. Review the completed cycles on light and dark backgrounds, then rebuild the packed atlas and timing metadata with the existing asset code. Profile on the emulator; tune animation and road clocks and reduce avoidable per-runner rendering work. Increase the player and enemy sizes with perspective-aware spacing and the chosen crowd visibility rule.

## Decisions

- At high crowd counts, favor larger, clearer runners; draw fewer visible individuals and preserve the authoritative count in the badge.
- Use ChatGPT-generated in-between poses for the run and fight cycles, matching the supplied source art.
- Keep asset generation to code and ChatGPT; preserve the supplied source artwork.

## Implementation sequence

1. Inspect the source sheets, crop regions, pivots, and runtime atlas. Create and review the extra run and fight poses, checking consistent scale and foot placement.
2. Rebuild the atlas and metadata from the approved frames, then connect the expanded cycles to the player, enemies, and combat reactions.
3. Profile emulator playback and tune update timing, road scrolling, animation clocks, and costly drawing such as repeated shadows. Increase both team sizes and adjust formation spacing and render cap.
4. Play through crowd growth, gate crossings, fights, enemy defeat, and road movement on the emulator. Capture screenshots or video and check analysis and Android build output.

## Success checks

- Player and enemy silhouettes are visibly larger and remain aligned to the track through perspective.
- Run, fight, defeat, and road motion look smooth on the Android emulator without visible stutter during normal play and crowd growth.
- Crowds remain legible at high true counts, with the badge matching gameplay state.
- Analysis and Android build checks pass, and emulator screenshots or video document the result.

## Implementation result

- Rebuilt the runtime atlas to 120 frames across 35 clips. The blue run/attack and red run/fight clips each have 12 frames, using ChatGPT generated poses interleaved with the supplied art.
- Increased the player sprite frame from 79 px to 100 px and standard enemy frame from 67 px to 86 px. Crowds above 12 draw at most 10 visible players and 8 standard enemies while preserving true count badges.
- Separated the visual clock from level progress, kept the track moving during fights, and replaced blurred per-runner shadows with simpler ovals.
- `flutter analyze` passed and the debug APK built. The Android emulator recorded a level 9 run and clear; the 24.4-second clip contains 787 frames. This is a playback smoke check, not physical-device profiling.
- Screenshots and video: `../screenshots/runner-smooth-running.png`, `../screenshots/runner-smooth-fight.png`, and `../screenshots/gameplay-smooth-final.mp4`. Generated source strips and prompts: `../../tools/assets/GENERATED_ANIMATION_ASSETS.md`.
