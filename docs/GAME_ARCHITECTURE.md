# Game Architecture

- `lib/main.dart`: Flutter shell, home/upgrade/HUD/result screens, lifecycle pause, preserved SDK startup.
- `lib/game/running_master_game.dart`: Flame input/update/render, perspective road, crowd display, event resolution, preference persistence.
- `lib/game/levels/level_definition.dart`: deterministic level generator, arithmetic, themes, structural validation.
- `lib/utils/*`: existing TopOn, install-referrer, and postback services.

Renderer maps track depth and width into the portrait viewport. Events use normalized progress and logical lane position. Crowd count is authoritative and independent of the render cap.
