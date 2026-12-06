# Running Master — Baseline Performance Audit

**Date:** 2026-12-06  
**Target Branch / Workspace:** `c:\projects\redevs_games\running_master`  
**Engine Stack:** Flutter + Flutter Scene (`flutter_scene: ^0.24.6`), Impeller OpenGLES backend  
**Audit Device:** Android Emulator `emulator-5554` (Android 15, API 35, `x86_64`, `2,018,944 KB` total RAM, `Impeller OpenGLES`)  
> Note: Physical test handset `nnovq4eebikv7xcm` was disconnected at the time of baseline capture; all runtime metrics below were collected directly on `emulator-5554` using `--profile --enable-flutter-gpu --dart-define=FLUTTER_SCENE_PROFILE=true`.

---

## 1. Baseline Runtime Measurements (`emulator-5554`, Profile Build)

### 1.1 Home Portrait Screen (`RunnerWorld.portrait`)
- **Draw calls / Instances:** `draws_mean=11`, `instances_mean=142`, `instance_kib_mean=10`
- **Scene encoder & culling:**
  - Startup warmup spike: `encode_mean_us=4377`, `flush_max_us=339598`, `ScenePass_max_us=349682`, `BloomPass_max_us=86550`, `ResolvePass_max_us=47155`
  - Steady state: `sort_mean_us=43..76`, `encode_mean_us=1213..1739`, `instance_pack_mean_us=199..347` (`max 7791`), `cull_mean_us=46..80`
- **GPU / Render Pass CPU time (mean / max):**
  - `BloomPass`: `1868..3035 us` (max up to `21299 us`)
  - `ScenePass`: `1748..2413 us` (max up to `11770 us`)
  - `ResolvePass`: `198..373 us` (max up to `2828 us`)
- **Observation:** Even when static on Home or while Home modal dialogs (`SKINS`, `KINGDOM`, `REFERRAL`, `SETTINGS`) are open, `RunnerScenePortrait` continues ticking its 3D scene loop and `GameBigButton` shimmer tickers continuously run.

### 1.2 Gameplay Run — Level 14 (`RunnerWorld`)
- **Initial scene entry (pipeline/shader warmup & world construction):**
  - `RUNNER_PROFILE theme=3 quality=high phase=run frames=181 build_p95_ms=42.99 raster_p95_ms=47.38`
  - `FLUTTER_SCENE_PROFILE`: `ScenePass_max_us=168166`, `flush_max_us=154518`, `ShadowPass_max_us=9073`, `DepthPrepass_max_us=12595`, `SsaoPass_max_us=12668`, `draws_mean=27`, `instances_mean=525`
- **Early gameplay & crowd peak (`170+` logical crowd + gates + props):**
  - `draws_mean=30..47`, `instances_mean=946..1360`, `instance_kib_mean=45..80`
  - `encode_mean_us=2232..3913`, `instance_pack_mean_us=415..715` (`max 8441`), `cull_mean_us=71..336` (`max 19632`), `flush_mean_us=2434..4224`
  - `RUNNER_PROFILE`: `build_p95_ms=21.78..29.67`, `raster_p95_ms=18.93..29.04`
- **Combat & steady run (`draws_mean=30..36`, `instances_mean=946..1306`):**
  - `RUNNER_PROFILE (combat)`: `build_p95_ms=19.03`, `raster_p95_ms=20.23`
  - `RUNNER_PROFILE (steady run)`: `build_p95_ms=12.53..23.95`, `raster_p95_ms=12.90..21.41`
  - Render pass means: `ScenePass=2854..5286 us` (max `36809 us`), `BloomPass=1637..2515 us` (max `28034 us`), `ShadowPass=444..720 us`, `DepthPrepass=469..852 us`, `SsaoBlurPass=326..494 us`, `SsaoPass=202..317 us`, `ResolvePass=189..544 us`
- **Pacing impact:** Both UI `build_p95_ms` and `raster_p95_ms` regularly exceed the `16.67 ms` 60 FPS budget on mid/low hardware, and spikes (`flush_max_us=154.5 ms`, `cull_max_us=19.6 ms`, `instance_pack_max_us=8.4 ms`) cause visible stutter on level entry and dynamic particle/crowd transitions.

### 1.3 Memory Profile (`adb shell dumpsys meminfo com.running.master`)
| Metric | Home (`baseline-mem-home.txt`) | Post-Victory (`baseline-mem-end.txt`) | Delta |
|---|---:|---:|---:|
| Total PSS | `198,322 KB` | `222,859 KB` | `+24,537 KB` (`+24.0 MB`) |
| Total RSS | `270,508 KB` | `296,300 KB` | `+25,792 KB` |
| Native Heap (Private Dirty) | `54,640 KB` | `66,860 KB` | `+12,220 KB` |
| Native Heap Alloc / Size | `65,965 / 80,420 KB` | `80,987 / 94,668 KB` | `+15,022 / +14,248 KB` |
| Dalvik Heap PSS | `2,168 KB` | `7,366 KB` | `+5,198 KB` |
| Unknown PSS | `57,153 KB` | `62,945 KB` | `+5,792 KB` |

Notice also `dumpsys gfxinfo` reports `Total frames rendered: 0` on Skia because Flutter Scene renders to a Flutter GPU / Impeller `SurfaceView` (`1080x2400`).

---

## 2. Asset & Bundle Inventory (`assets/`)
| Extension | File Count | Total Size |
|---|---:|---:|
| `.png` | 70 | `54.94 MB` |
| `.wav` | 10 | `0.67 MB` |
| `.jpg` | 9 | `0.54 MB` |
| `.ttf` | 1 | `0.15 MB` |
| `.json` | 5 | `0.02 MB` |

Largest asset files include `assets/generated/atlases/gameplay.png` (`3,539.8 KB`), raw character/castle/background PNG sheets (`2.0–2.8 MB` each), and `assets/generated/atlases/scenery-layers.png` (`2,033.7 KB`), while 3D gameplay uses procedural Flutter Scene geometries + baked procedural textures (`RunnerTextures`) and the Home screen displays `city-layer.jpg` / backdrops.

---

## 3. Root-Cause Bottlenecks Identified

1. **Per-Frame `Matrix4` & List Allocation Storm in `RunnerWorld` (`lib/game/scene/runner_world.dart`):**
   - `_runner()` and `_matrix()` allocate fresh `vm.Matrix4` objects for every limb, joint, and shadow of every visible runner per frame (~25–30+ allocations per runner, ~1,000+ objects/frame with full crowd), directly elevating `build_p95_ms` (`12.5–29.7 ms`) and driving GC pause spikes (`cull_max_us=19.6 ms`, `instance_pack_max_us=8.4 ms`).
   - Dynamic `_Batch` groups (`_dust`, `_sparkles`, `_impacts`, `_streaks`, and changing crowd counts) call `mesh.clearInstances()` followed by `for (t in _transforms) mesh.addInstance(t)`, reallocating `Matrix4.clone()`, `Vector4.clone()`, `Float32List` capacity, and rebuilding bounding/attribute stores inside `flutter_scene` whenever instance count changes. Instead, `InstancedMesh` supports `drawSelector` (`MeshDrawSelection(instanceCount: active)`) and in-place `updateInstanceTransforms` without clearing/re-adding instances.
2. **Duplicated GPU Geometries, Materials, and Procedural Textures Across Levels & Nodes (`lib/game/scene/runner_geometry.dart`, `lib/game/scene/runner_world.dart`):**
   - Every `RunnerWorld` instantiation (every Home return, Restart, or Next Level) regenerates procedural meshes (`CuboidGeometry`, `SphereGeometry`, `CylinderGeometry`, `ConeGeometry`, `TorusGeometry`, `_torso`, `_capsule`, `_shadow`), procedural stripes/checkers/window textures (`RunnerTextures`), and new `PhysicallyBasedMaterial` instances instead of sharing immutable geometries/textures cleanly across levels (or packing level geometries into `GeometryBufferArena`), driving `+12.2 MB` Native Heap growth between Home and Level 14 end and slow level-entry stalls (`ScenePass_max_us=168 ms`, `build_p95_ms=42.99 ms`).
   - `_buildCastle()` and `_buildLevel()` construct dozens of separate single-primitive `Node(mesh: ...)` objects with duplicate inline `_paint(...)` calls (`~30–47` draw calls/frame) instead of sharing materials and batching identical static parts via `InstancedMesh`.
   - Roadside trees, lanterns, bushes, and grass tufts along the entire track (~200m) sit inside non-culled `InstancedMesh` batches (`cullInstances: false`), submitting unnecessary instances far behind or beyond the camera instead of enabling `cullInstances: true` or camera-Z window filtering.
3. **Full-Tree Widget Rebuilds During Gameplay (`lib/main.dart`):**
   - `_runView()` wraps the entire `RunnerSceneView` + HUD + popups inside `AnimatedBuilder(animation: game.ui)`, forcing full Flutter tree rebuilds on HUD timer ticks (~15 Hz) and coin/progress updates.
   - `RunnerScenePortrait` keeps `autoTick: true` even when modal dialogs (`SKINS`, `KINGDOM`, `REFERRAL`, `SETTINGS`) are open or the app is in `paused`/`inactive` lifecycle states, and `GameBigButton` shimmer tickers remain active underneath overlays.
4. **Per-Frame Allocations in 3D World Label Overlay (`lib/game/scene/runner_scene_view.dart`):**
   - `_WorldLabels.paint` allocates fresh `TextPainter`, `TextSpan`, `Paint`, `Path`, and `MaskFilter.blur` instances every painted frame for gate values and crowd bubbles.
5. **Lifecycle, Shader Warm-Up, & Device Pacing Gaps (`lib/game/scene/runner_scene_view.dart`, `lib/main.dart`, `lib/game/running_master_game.dart`):**
   - Pause/defeat/victory states keep the `SceneView` tick active continuously (`autoTick: true`) rather than halting scene ticks when paused/covered.
   - No adaptive refresh-rate divisor (`60 FPS` vs `30 FPS` fallback when frame budget cannot be held sustainably) exists to prevent thermal throttling and uneven pacing on lower-tier Android GPUs without altering visual quality.
   - Encounter scanning in `RunningMasterGame._applyEvents()` works per encounter, and repeated stress testing for large logical armies (100–500 logical units) and 20-cycle restart memory stability is not yet automated.

---

## 4. Non-Visual Optimization Plan (Preserving 100% Appearance & Gameplay)

1. **Shared Immutable GPU Resource Cache & Arena (`RunnerResourceCache`):** Share immutable procedural `Geometry` objects, `Texture2D` assets, and `GeometryBufferArena` blocks safely across `RunnerWorld` lifetimes (verified `Scene.dispose()` preserves shared `Geometry`/`Texture2D` objects), eliminating per-level GPU buffer churn and native heap bloat. Verify clean `RunnerWorld.dispose()` cleanup of per-scene `Scene` and controllers.
2. **Zero-Allocation Pooled `RunnerWorld` Transform Pipeline & `InstancedMesh.drawSelector`:** Replace per-frame `Matrix4` allocations with preallocated scratch matrices and pre-grown `InstancedMesh` capacity + `drawSelector` / in-place `updateInstanceTransforms` so dynamic crowd/particle counts never trigger `clearInstances()` allocations.
3. **Static Scene Batching & Spatial Culling:** Deduplicate static materials, batch repeated castle/track geometry via `InstancedMesh`, enable `cullInstances: true` / camera-Z range windowing on roadside batches so zero off-track props waste transform/vertex work, and test `shadowStatic` where beneficial.
4. **Isolated Widget Rebuilds & Cached `_WorldLabels`:** Expose granular `ValueListenable`s on `RunningMasterGame` (`stateListenable`, `coinsListenable`, `progressListenable`) while preserving `ui`, wrap only tiny HUD pills in `ValueListenableBuilder`, pause `autoTick` and background animations when paused/dialogs/backgrounded, and cache `_WorldLabels` `TextPainter`/`Paint`/`Path` objects.
5. **Device-Aware Frame Pacing & Lifecycle Safety (`RunnerPerformanceManager`):** Add a non-visual performance manager that tracks real frame timings (`FrameTiming` / `Scene.renderStats`), switches `maxFrameRate` cleanly between `60` and `30` when sustained frame times exceed budget (never altering visual quality, shadows, bloom, shaders, or crowd cap automatically), handles `didHaveMemoryPressure`, pauses simulation cleanly across ad/background transitions, and recovers cleanly on GPU errors.
6. **Simulation Scalability & Stress Verification:** Verify deterministic fixed-timestep (`1/60s`) behavior across 10, 50, 100, 200, and 500 logical units and 20 consecutive level restarts, compare baseline vs post-optimization profile metrics and screenshots side by side, and record final results in `docs/PERFORMANCE_OPTIMIZATION_REPORT.md`.
