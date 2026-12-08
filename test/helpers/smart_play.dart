import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';

/// Steers toward the better side of the next gate, like a player doing the
/// sums. Call once per frame before `update`.
void steerToBetterGate(RunningMasterGame game) {
  if (game.state != RunnerState.running && game.state != RunnerState.ready) {
    return;
  }
  for (final e in game.definition.events) {
    if (e.kind != LevelEventKind.gate || e.at < game.progress) continue;
    final left = e.applyChoice(game.crowdCount, alternate: false);
    final right = e.applyChoice(game.crowdCount, alternate: true);
    game.steer(right > left ? 400 : -400, 390);
    return;
  }
}
