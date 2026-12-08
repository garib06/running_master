import 'dart:io';
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/flame/runner_flame_game.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/smart_play.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the whole crowd files through the leader\'s gate panel', () async {
    SharedPreferences.setMockInitialValues({
      'running_master.level': 5,
      'running_master.coins': 500,
      'running_master.army': 14,
      'running_master.income': 1,
    });
    final logic = RunningMasterGame();
    await logic.loadProgress();
    final flame = RunnerFlameGame(logic: logic);
    addTearDown(() {
      flame.onRemove();
      logic.dispose();
    });
    await flame.onLoad();
    flame.onGameResize(Vector2(390, 844));
    await logic.art.loadWorld(logic.worldIndex);
    logic.startRun(autoStart: true);
    await logic.art.loadGuardian(logic.guardian.atlas);

    final events = logic.definition.events;
    final snapDir = Platform.environment['GATE_SNAPS'];
    var checked = 0;
    var snaps = 0;
    for (var f = 0; f < 6000 && logic.state == RunnerState.running; f++) {
      steerToBetterGate(logic);
      flame.update(1 / 60);
      final rec = ui.PictureRecorder();
      flame.render(ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, 390, 844)));
      final picture = rec.endRecording();
      var crossing = false;
      for (var k = 0; k < events.length; k++) {
        if (events[k].kind != LevelEventKind.gate) continue;
        final right = logic.gateWentRight(k);
        if (right == null) continue;
        final gate = flame.eventDepth(k);
        for (var r = 0; r < flame.renderedCount; r++) {
          final x = gate - flame.slotDepth(r);
          // Right at the gate line: inside the leader's panel, clear of
          // the centre pole and the outer post.
          if (x.abs() > .006) continue;
          crossing = true;
          checked++;
          final lane = flame.slotLane(r) * (right ? 1 : -1);
          expect(
            lane,
            inInclusiveRange(.06, .94),
            reason:
                "runner $r at gate $k (right: $right) frame $f n=${flame.renderedCount} depth=${flame.slotDepth(r)} gate=$gate leader=${flame.slotLane(0)}",
          );
        }
      }
      if (snapDir != null && crossing && snaps < 12 && f % 4 == 0) {
        final img = await picture.toImage(390, 844);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$snapDir/gate_${snaps++}.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
        img.dispose();
      }
      picture.dispose();
    }
    expect(checked, greaterThan(50));
  });
}
