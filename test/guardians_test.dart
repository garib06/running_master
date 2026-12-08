import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/audio/runner_audio_service.dart';
import 'package:running_master/game/flame/runner_flame_game.dart';
import 'package:running_master/game/levels/guardians.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/smart_play.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Guardian per level', () {
    test('level 1 is the knight and every level is stable', () {
      expect(Guardians.forLevel(1).id, 'knight');
      for (var l = 1; l <= 300; l++) {
        expect(Guardians.forLevel(l).id, Guardians.forLevel(l).id);
      }
    });

    test('never the same Guardian twice in a row', () {
      for (var l = 1; l < 1000; l++) {
        expect(
          Guardians.forLevel(l).id,
          isNot(Guardians.forLevel(l + 1).id),
          reason: 'levels $l and ${l + 1}',
        );
      }
    });

    test('all seven appear in every block of seven levels', () {
      for (var start = 1; start < 300; start += 7) {
        final seen = {
          for (var l = start; l < start + 7; l++) Guardians.forLevel(l).id,
        };
        expect(seen, hasLength(Guardians.all.length), reason: 'from $start');
      }
    });
  });

  test('every Guardian has its sheet, three clips and its own voices', () {
    final meta = jsonDecode(
      File('assets/generated/metadata/animations.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final clips = meta['clips'] as Map<String, dynamic>;
    final lazy = (meta['lazy_atlases'] as List).cast<String>();
    for (final g in Guardians.all) {
      expect(File('assets/generated/${g.atlas}').existsSync(), isTrue);
      for (final name in [
        g.prefix,
        '${g.prefix}_attack',
        '${g.prefix}_swell',
      ]) {
        expect(clips[name], isNotNull, reason: name);
        expect((clips[name] as Map)['atlas'], g.atlas, reason: name);
      }
      if (g.id != 'knight') expect(lazy, contains(g.atlas));
      for (final sfx in [Sfx.bossRoar, Sfx.bossDefeat]) {
        final asset = sfxAssetFor(sfx, guardian: g.id);
        expect(File(asset).existsSync(), isTrue, reason: asset);
        if (g.id != 'knight') expect(asset, contains('boss_${g.id}_'));
      }
    }
  });

  test('the crowd lines up and walks through the castle door, never over the walls', () async {
    SharedPreferences.setMockInitialValues({
      'running_master.level': 7,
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

    var queued = 0;
    for (var i = 0; i < 6000 && logic.state == RunnerState.running; i++) {
      steerToBetterGate(logic);
      flame.update(1 / 60);
      final rec = ui.PictureRecorder();
      flame.render(ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, 390, 844)));
      rec.endRecording().dispose();
      if (logic.opponent?.kind == LevelEventKind.boss) continue;
      final door = flame.castleDoorDepth;
      for (var r = 0; r < flame.renderedCount; r++) {
        final d = flame.slotDepth(r);
        // Close to the wall (and outside the door), runners stay within
        // the doorway's width.
        if (flame.isCastleQueueing && d > door - .012 && d < door) {
          queued++;
          expect(
            flame.slotLane(r).abs(),
            lessThanOrEqualTo(flame.portalHalfLane),
            reason: 'runner $r at depth $d (door $door)',
          );
        }
      }
    }
    expect(logic.state, RunnerState.victory);
    expect(flame.isCastleQueueing, isTrue);
    expect(queued, greaterThan(0));
  });
}
