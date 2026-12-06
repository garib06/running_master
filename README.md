# Running Master

A portrait crowd runner built with Flutter and Flame. Gameplay visuals are drawn in code with Flutter Canvas; no third-party sprite-sheet generator is used. The current implementation is an offline playable foundation with deterministic generated levels.

## Run and build

```sh
flutter pub get
flutter run
flutter test
flutter analyze
flutter build apk --debug
```

## Gameplay

Drag horizontally to steer the crowd through arithmetic gates, hazards, pickups, and enemy encounters. Running is automatic. Pause with the in-game control. Level, coins, diamonds, and upgrade tiers are saved with SharedPreferences.

## Structure

- `lib/main.dart`: app shell, lifecycle, home/upgrade/pause/results screens.
- `lib/game/running_master_game.dart`: Flame loop, input, event resolution, and renderer.
- `lib/game/levels/level_definition.dart`: deterministic level generator and validator.
- `lib/utils`: existing TopOn, PlayReferral, and postback integrations.
- `docs/IMPLEMENTATION_PROGRESS.md`: implemented scope, remaining work, and verification status.

Android application ID: `com.running.master`.

The code does not use a third-party sprite-sheet generator. Existing Flappy Bird assets remain unused pending dependency review. The game is not yet feature-complete against the production master prompt; see `docs/IMPLEMENTATION_PROGRESS.md`.
