# Running Master — Performance Optimization & Android Compatibility Report

**Date:** 2026-12-06  
**Engine Stack:** Flutter + Flutter Scene (`flutter_scene: ^0.24.6`), Impeller OpenGLES  
**Verified Target:** `emulator-5554` (`sdk_gphone64_x86_64`, Android 15 API 35, `2,018,944 KB` RAM)  
> **Device Coverage Note:** Physical handset `nnovq4eebikv7xcm` remained disconnected during capture, so all on-device measurements come from `emulator-5554` (`--profile --enable-flutter-gpu --dart-define=FLUTTER_SCENE_PROFILE=true`), supplemented by unit/stress tests on host Dart VM.

---

## 1. Optimizations Implemented (Zero Visual or Gameplay Changes)

### 1.1 Shared GPU Geometries & Baked Procedural Textures (`lib/game/scene/runner_geometry.dart`)
- Added `RunnerResourceCache`, a process-wide lazy cache sharing immutable procedural geometries (`cube`, `sphere`, `cylinder`, `cone`, `torus`, `trunk`, `torso`, `capsule`, `runnerShadow`, `portraitRoadPlane`, `finishStripPlane`, keyed `trackRoadPlane`) and baked textures (`roadTexture`, `gateTexture`, `checkerTexture`) across `RunnerWorld`, `RunnerWorld.portrait`, and `RunnerWorld.castlePreview`.
- Packed custom procedural character meshes (`buildRunnerTorso()`, `buildRunnerCapsule()`, `buildRunnerShadow()`) into a shared `GeometryBufferArena` (`2 MiB` block) to eliminate per-mesh GPU buffer allocations across level restarts.
- Added `RunnerResourceCache.trimTransientCaches()` invoked under OS memory pressure (`didHaveMemoryPressure`).

### 1.2 Zero-Allocation Pooled Runner Math, Instanced Batching & Spatial Culling (`lib/game/scene/runner_world.dart`)
- **Zero-allocation `_runner()` and `synchronize()`:** Replaced ~77 per-runner `vm.Matrix4` heap allocations/frame (plus `Vector3`/`Quaternion` allocations on camera, doors, flags, and rotators) with reusable scratch transforms (`_rootMat`, `_jointMat`, `_subJointMat`, `_jointWorldMat`, `_subJointWorldMat`, `_localMat`, `_shadowMat`, `_rayMat`, `_tmpVec3`, `_tmpQuat`).
- **Preallocated `_Batch` Pooling & `InstancedMesh.drawSelector`:** Eliminated `mesh.clearInstances()` + re-add allocation churn on dynamic `_Batch` groups (`_playerHeads`, `_playerTorsos`, `_playerLimbs`, `_enemyHeads`, `_enemyTorsos`, `_enemyLimbs`, `_shadows`, `_dust`, `_sparkles`, `_impacts`, `_streaks`). Dynamic batches grow GPU capacity monotonically up to peak usage, hide automatically (`node.visible = false`) when empty, update live transforms in place (`updateInstanceTransforms(..., recomputeWinding: false)`), collapse inactive tail slots inside the active crowd AABB, and set active draw count via `MeshDrawSelection(instanceCount: _activeCount)`.
- **Material Deduplication & Static Castle/Portrait Batching:** Unified materials across track rails, trims, hazards, coins, castle pieces, and 6 cached gate glass + 3 rim materials (swapping panel material references only when target state flips). Consolidated static castle geometry (`_buildCastle`) into 12 static `InstancedMesh` batches and batched portrait lantern posts/orbs (`_buildPortraitStage`).
- **45m Z-Window Chunking (`_PropChunk`):** Partitioned roadside trees, crowns, bushes, and lanterns into 45m track Z-chunks (`cullInstances: true`) visibility-toggled along the active camera corridor (`[ownZ - 128, ownZ + 22]`), skipping off-camera props from culling, shadow casting, depth prepass, and vertex work. Disabled unnecessary shadow casting on flat road/bank/finish floor slabs.
- **Deterministic Cleanup (`RunnerWorld.dispose`):** Explicitly clears `_level`, `_features`, `_propChunks`, `_gateLabels`, `_towerFlags`, `_fallen`, and all `_Batch` pools/instances alongside `scene.dispose()`.

### 1.3 Fixed-Timestep Simulation Stability & Focused `ValueListenable`s (`lib/game/running_master_game.dart`)
- Preserved fixed `1/60s` deterministic physics (`_fixedStep`) with `dt` clamping (`<= 0.05s`), accumulator spiral-of-death guard (`<= 4` substeps/tick), and precomputed `_laneLerpAlpha` so gameplay remains identical across 30, 60, 90, and 120 FPS.
- Added targeted `stateListenable`, `coinsListenable`, `progressListenable`, and `levelListenable` `ValueNotifier`s (disposed in `RunningMasterGame.dispose()`), restricting 15 Hz HUD ticks to `coinsListenable` and `progressListenable` without firing full-tree `ui.refresh()` notifications.

### 1.4 Isolated Widget Rebuilds, Cached World Labels & Shader Warm-Up (`lib/main.dart`, `lib/game/scene/runner_scene_view.dart`)
- Replaced the root `AnimatedBuilder(animation: game.ui)` around `_runView` with granular `ValueListenableBuilder`s so `RunnerSceneView` does not rebuild during gameplay HUD updates.
- Paused `RunnerScenePortrait` (`autoTick: false`) and Home UI `TickerMode` animations whenever Home modal dialogs (`SKINS`, `KINGDOM`, `REFERRAL`, `SETTINGS`), gameplay, or background/ad transitions occur, and disabled ongoing ticks on static `castle: true` previews (`autoTick: false`).
- Paused `RunnerSceneView` `autoTick` on `paused`, `defeat`, settled `victory`, and background states, and enabled sliced pipeline `warmUp: true` on `SceneView` to eliminate first-frame shader compilation hitches.
- Cached `_WorldLabels` `TextPainter`s (LRU capacity 96, quantized quarter-pixel font steps, disposed via `disposeCache()`) and reused `Paint`/`Path` objects instead of allocating per frame.
- Precached `assets/generated/backgrounds/city-layer.jpg` cleanly post-frame in `RunnerHome`.

### 1.5 Non-Visual Device Frame Pacing, Lifecycle & Memory Management (`lib/game/performance/performance_manager.dart`)
- Added `RunnerPerformanceManager` monitoring `FrameTiming` windows while 3D gameplay is active: starts at `60 FPS`, steps cleanly to `30 FPS` divisor only across sustained heavy overruns (`2+` consecutive 120-frame windows with >=65% frames >22.5 ms) and recovers back to `60 FPS` across fast windows (<13.5 ms), without automatically downgrading shadows, bloom, shaders, resolution, or crowd caps.
- Wired `didChangeAppLifecycleState` and `didHaveMemoryPressure` in `RunnerHome` to pause simulation/tickers during backgrounding/ad overlays and trim transient caches cleanly.

---

## 2. Baseline vs. Post-Optimization Benchmark Comparison (`emulator-5554`)

| Metric (Profile Mode, `quality=high`) | Baseline (`task-364`) | Post-Optimization (`task-615`) | Change |
|---|---:|---:|---:|
| **Initial Gameplay Entry (`build_p95_ms`)** | `42.99 ms` | `11.26..17.53 ms` | **-59% to -74%** |
| **Initial Gameplay Entry (`raster_p95_ms`)** | `47.38 ms` | `17.13..18.37 ms` | **-61% to -64%** |
| **Initial `flush_max_us` Shader/Draw Spike** | `154,518 us` | `5,473 us` (theme 3) | **-96.5%** |
| **Steady Run `build_p95_ms` (`theme=3`)** | `12.53..29.67 ms` | `11.26..15.20 ms` | Smooth `<16.67ms` |
| **Steady Run `raster_p95_ms` (`theme=3`)** | `12.90..29.04 ms` | `14.80..16.55 ms` | Consistent 60 FPS window |
| **Combat `build_p95_ms` / `raster_p95_ms`** | `19.03 / 20.23 ms` | `14.16 / 16.94 ms` | **-25.6% / -16.3%** |
| **Scene `instances_mean` (Run / Combat)** | `946..1,360` | `561..881` | **-35% to -54%** |
| **Scene `draws_mean`** | `30..47` | `28..40` | Reduced & steady |
| **Scene `cull_max_us` Spike (Steady)** | `19,632 us` | `423..1,457 us` (theme 3) | **-92.6% max spike** |
| **Scene `ScenePass_mean_us` (Combat)** | `4,047..4,867 us` | `2,798..3,656 us` | **-25% to -42%** |
| **Home Idle `encode_mean_us` / `ScenePass_mean_us`** | `1,213..1,739 / 1,748..2,413 us` | `916..1,513 / 1,430..2,117 us` | **-18% to -40%** |
| **Home `app_time_stats` Frame Time** | `9.1..16.7 ms` (avg) | `8.00..9.98 ms` (60 FPS) | Consistent 60 FPS |
| **Victory Popup Idle 3D Ticks (`SceneView`)** | Continuous 60 Hz 3D render | `0` 3D renders (`autoTick: false`) | **100% 3D GPU idle** |
| **Victory Popup UI `build_p95_ms`** | Continuous full-scene build | `2.08..5.90 ms` | UI-only overlay |
| **Memory: Home Total PSS** | `198,322 KB` | `180,214 KB` | **-18,108 KB (-17.7 MB)** |
| **Memory: Post-Victory Total PSS** | `222,859 KB` | `212,686 KB` | **-10,173 KB (-9.9 MB)** |

---

## 3. Visual Parity Check (`baseline-*.png` vs. `after-*.png`)

Side-by-side inspection of captured emulator frames confirms **zero unintended changes** to colors, lighting, shaders, fonts, layouts, proportions, road material, gate glow, castle architecture, or UI popups:
- Home: `artifacts/validation/baseline-home.png` vs `artifacts/validation/after-home.png`
- Gate Run: `artifacts/validation/baseline-gate.png` vs `artifacts/validation/after-gate.png`
- Battle Clash: `artifacts/validation/baseline-battle.png` vs `artifacts/validation/after-battle.png`
- Castle Approach: `artifacts/validation/baseline-castle.png` vs `artifacts/validation/after-castle.png`
- Victory Popup: `artifacts/validation/baseline-victory.png` vs `artifacts/validation/after-victory.png`

---

## 4. Verification Summary

- **`flutter analyze`**: `No issues found!`
- **`flutter test`** (`23` tests passing):
  - Existing logic, progression, config, coin tracker, referral, and atlas tests (`19` tests)
  - New stress suite (`test/performance_stress_test.dart`, `4` tests):
    1. Logical army scalability (`10, 50, 100, 200, 500` units): exact gate multipliers & O(1) per-step cost (`<250ms` for 1200 ticks).
    2. Deterministic parity across `30, 60, 90, 120 FPS`: identical outcome `(RunnerState.victory, 157, 668, 163)`.
    3. 20 consecutive level restarts & pause/background `dt` hitch stability (`5.0s`, `-0.5s`, `2.0s` hitches cleanly bounded).
    4. `RunnerPerformanceManager` sustained-slow step-down (`60 -> 30 FPS`), fast-window recovery (`30 -> 60 FPS`), lifecycle & memory pressure handling.
- **Android Builds:** `flutter build apk --debug` and `flutter build apk --profile` succeeded with exit code 0 (`build/app/outputs/flutter-apk/app-profile.apk`, 105.4 MB).
- **Android Lifecycle Test (`emulator-5554`):** Tested `KEYCODE_HOME` backgrounding followed by `am start -n com.running.master/.MainActivity` resume; process (`PID 9118`) remained intact with clean visual/simulation recovery.

---

## 5. Protected Configuration & Optional Trade-Offs Notice

- **Untouched Protected Settings:** TopOn ads (`lib/utils/topon_ads_service.dart`), PlayReferral (`lib/utils/play_referral_service.dart`, `lib/utils/level_postback_service.dart`), Android package name (`com.running.master`), SDK keys/placement IDs, Gradle dependencies (`pubspec.yaml`, `android/`), signing configs, level definitions, and economy formulas were left completely intact.
- **Optional User-Controlled Quality Settings:** Lower-tier devices can continue choosing `LOW`, `MEDIUM`, `AUTOMATIC`, or `HIGH` manually under Settings; automatic optimization never silently degrades visual quality, shadows, shaders, or crowd counts. (Note: unused source image sheets inside `assets/characters/`, `assets/castel/`, `assets/background/` contributing to APK asset disk footprint were documented in `docs/PERFORMANCE_AUDIT.md` and left untouched to preserve original assets.)
