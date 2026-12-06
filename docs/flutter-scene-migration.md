# Running Master Flutter Scene migration

## Engine and asset audit

The installed toolchain is Flutter 3.50.1, Dart 3.14.0, and Flutter Scene
0.24.6. Android keeps the `com.running.master` application ID and namespace.
The manifest enables Impeller and Flutter GPU. The bundled package examples
create procedural meshes after `Scene.initializeStaticResources()` and render
them through `SceneView`. Procedural geometry needs no project asset hook.

| Source | Direct use | 3D gameplay use |
| --- | --- | --- |
| `assets/characters` | Menu artwork and skin thumbnails | Shape and palette references for articulated meshes |
| `assets/background` | Menu scenes and environment references | Backgrounds with painted roads need a road-free layer or a 3D replacement |
| `assets/castel` | Kingdom and results artwork | Architecture references for separate towers, door and flags |
| `assets/generated` | Existing packed menus, props, icons and scene art | The road-free waterfront can serve as distant scenery. The road and foreground runners require meshes |
| `assets/audio` | Ten WAV files, including button, pickup, hit and milestone sounds | Review the legacy bird sounds before using them in the runner |
| `assets/fonts`, `assets/images` | Existing font and app imagery | No geometry |

The asset tree contains PNG, JPEG, WAV, font and metadata files. No GLB or glTF
models were found. The original art is retained.

## Verification sequence

The independent entry point `lib/game/scene_gpu_check.dart` renders a lit
procedural sphere and ground slab with a perspective camera. It does not load or
save progress. Confirm its actual Android output before switching the gameplay
entry point. An APK build alone does not establish GPU compatibility.

```powershell
flutter run -d emulator-5554 --enable-flutter-gpu -t lib/game/scene_gpu_check.dart
```

The baseline audit hashes the existing Android files and application service files
without printing their contents. Compare those files after engine bring-up, with
the two manifest switches as the intended Android change.

## Playable 3D slice

- The normal **Play** button opens `RunnerSceneView`. Flutter Scene renders the
  world; Flutter paints the HUD and text anchored by the same 3D camera.
- `RunningMasterGame` advances gameplay at 60 simulation steps per second and
  limits catch-up after a stall. `RunnerWorld` owns the geometry. Travel goes
  down negative Z through a stationary track. The camera follows the crowd
  with lateral damping, a 48° vertical FOV, a height of 5 units and a distance
  of 8.6 units behind the crowd.
- The scene has blue and red articulated runners, an enlarged guardian,
  3D gates and rotating bars, pickups, a lavender runway, city banks, and a
  castle with moving doors and a rising flag. Idle, running, attack and
  celebration poses are procedural. The crowd uses shared meshes and instanced
  drawing with representative rendering above 18 allies; logical counts are exact.
- The waterfront illustration supplies distant scenery. The road, rails,
  characters and encounter props are geometry. The existing level generator
  supplies five theme palettes and the level sequence. Level 3 opens with
  +50 and ×3 and has a 32-unit enemy encounter.
- Existing progress and economy keys are reused. A new key remembers the
  selected runner color and graphics setting; a separate highest-unlocked key
  records victories. Auto graphics uses Flutter Scene's adaptive render scale.
  The home screen previews the same articulated 3D runners over the supplied
  scenery and road illustration. Its Kingdom panel displays campaign progress.

## Validation and limits

- A real lit sphere and slab rendered on the API 35 emulator through the
  OpenGLES Impeller backend. The image is
  `docs/screenshots/running-master-gpu-check.png`.
- The app builds and launches in debug. Flutter analysis and 16 automated
  tests passed, covering deterministic generation for the first 100 levels,
  exact gate choice and single activation, pause, combat, and save compatibility.
- The Android and application service file hashes match the original
  baseline apart from the intentional Android manifest switches and launcher
  artwork. TopOn, PlayReferral, signing and the application identifier were
  retained.
- Android captures show the home screen, ready state, approach to a gate,
  visibly expanding army and the enemy encounter. The 15-second gameplay
  recording is `docs/screenshots/running-master-3d-gameplay.mp4`.
- SurfaceFlinger reported 127 distinct presentation timestamps over
  5.21 seconds during debug capture (24.2 presented FPS; median 38.09 ms,
  95th percentile 67.92 ms). This includes emulator and screen recording
  overhead. It does not establish the physical-device frame rate.
- In a separate Android profile run without recording, the last 127
  presentation timestamps covered 2.15 seconds of gameplay (58.6 presented
  FPS; median 16.79 ms, 95th percentile 21.57 ms). Flutter Scene's sampled
  encoder logs reported roughly 26–30 draws per frame and 1.5–2.5 ms mean
  encoding time in that run. This was a short emulator sample before adding
  the automatic render resolution setting.
- The broader production brief still needs distinct environment geometry,
  a full boss roster and attack telegraphs, richer castle and combat effects,
  the complete settings and progression screens, physical-device profiling,
  and verification of boss, castle and victory visuals.

