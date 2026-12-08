import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/crowd_formation.dart';
import 'package:running_master/game/flame/atlas_batcher.dart';
import 'package:running_master/game/flame/runner_flame_game.dart';
import 'package:running_master/game/flame/runner_showcase_flame_game.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/perspective_projector.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:running_master/game/ui/game_widgets.dart';
import 'package:running_master/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'running_master.level': 5,
      'running_master.coins': 500,
      'running_master.army': 6,
      'running_master.income': 1,
    });
  });

  test('RunnerFlameGame renders steady run, gate crossing, boss combat, and castle entry cleanly', () async {
    final logic = RunningMasterGame();
    await logic.loadProgress();
    final flame = RunnerFlameGame(logic: logic);
    addTearDown(() {
      flame.onRemove();
      logic.dispose();
    });

    await flame.onLoad();
    flame.onGameResize(Vector2(390, 844));
    expect(flame.isReady, isTrue);

    void renderFrame(double dt) {
      flame.update(dt);
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 390, 844));
      flame.render(canvas);
      final pic = rec.endRecording();
      pic.dispose();
    }

    logic.startRun(autoStart: true);
    renderFrame(1 / 60);
    expect(flame.renderedCount, lessThanOrEqualTo(48));
    expect(flame.lastBatchFlushCount, lessThanOrEqualTo(24));

    // Advance cleanly through gates, pickups, and Level 5 boss combat until victory.
    var sawCombat = false;
    var sawCastleApproach = false;
    for (var i = 0; i < 3600 && logic.state == RunnerState.running; i++) {
      logic.steer(i % 120 < 60 ? 2 : -2, 390);
      renderFrame(1 / 60);
      if (logic.opponent?.kind == LevelEventKind.boss) {
        sawCombat = true;
        expect(flame.lastBatchFlushCount, lessThanOrEqualTo(20));
      }
      if (logic.progress >= 1.0 && logic.captureTime > 0.6) {
        sawCastleApproach = true;
      }
    }

    expect(sawCombat, isTrue);
    expect(sawCastleApproach, isTrue);
    expect(logic.state, RunnerState.victory);
  });

  test('Castle capture fails cleanly if squad falls below castleCaptureRequirement', () async {
    final logic = RunningMasterGame();
    await logic.loadProgress();
    final flame = RunnerFlameGame(logic: logic);
    addTearDown(() {
      flame.onRemove();
      logic.dispose();
    });
    await flame.onLoad();
    flame.onGameResize(Vector2(390, 844));

    logic.startRun(autoStart: true);
    logic.progress = 1.0;
    logic.crowdCount = 2; // Below castleCaptureRequirement (3)

    for (var i = 0; i < 120 && logic.state == RunnerState.running; i++) {
      flame.update(1 / 60);
      final rec = ui.PictureRecorder();
      flame.render(Canvas(rec, const Rect.fromLTWH(0, 0, 390, 844)));
      rec.endRecording().dispose();
    }
    expect(logic.state, RunnerState.defeat);
  });

  test(
    'Home Hero and Kingdom Castle Flame showcases render across every skin',
    () async {
      final logic = RunningMasterGame();
      await logic.loadProgress();
      final hero = RunnerHeroShowcaseGame(logic: logic);
      final castle = RunnerCastleShowcaseGame(logic: logic);
      addTearDown(() {
        hero.onRemove();
        castle.onRemove();
        logic.dispose();
      });

      await hero.onLoad();
      await castle.onLoad();
      hero.onGameResize(Vector2(390, 844));
      castle.onGameResize(Vector2(320, 165));

      for (final c in CharacterInfo.all.take(3)) {
        logic.ownedCharacters.add(c.id);
        await logic.selectSkin(c.id);
        await logic.art.loadCharacter(c.id);
        hero.update(1 / 60);
        final rec = ui.PictureRecorder();
        hero.render(Canvas(rec, const Rect.fromLTWH(0, 0, 390, 844)));
        rec.endRecording().dispose();
      }

      castle.update(1 / 60);
      final cRec = ui.PictureRecorder();
      castle.render(Canvas(cRec, const Rect.fromLTWH(0, 0, 320, 165)));
      cRec.endRecording().dispose();
    },
  );

  group('upward camera calibration', () {
    const sizes = [
      Size(320, 568), // small 16:9
      Size(360, 640), // 16:9
      Size(390, 844), // 19.5:9
      Size(360, 800), // 20:9
      Size(412, 915), // 20:9
      Size(768, 1024), // tablet
    ];

    test('backdrop horizon matches the projector horizon on every aspect', () {
      for (final size in sizes) {
        final cache = NightBackdropCache();
        final rec = ui.PictureRecorder();
        cache.paint(Canvas(rec), size, 0);
        rec.endRecording().dispose();
        final projector = PerspectiveProjector(size, Offset.zero & size);
        expect(cache.builtHorizon, closeTo(projector.horizon, .001));
        // Pitched up: horizon sits lower than the old steep .375 framing.
        expect(projector.horizon / size.height, greaterThan(.39));
        cache.dispose();
      }
    });

    test(
      'road always extends past the viewport bottom, including fight framing',
      () {
        for (final size in sizes) {
          for (final (h, c, f) in const [
            (
              PerspectiveProjector.defaultHorizonFraction,
              PerspectiveProjector.defaultCrossingFraction,
              1.0,
            ),
            (.415, .81, 1.10), // combat focus
            (.389, .852, 1.0), // castle arrival
          ]) {
            final projector = PerspectiveProjector(
              size,
              Offset.zero & size,
              horizonFraction: h,
              crossingFraction: c,
              depthStrength: PerspectiveProjector.focalDepth * f,
            );
            final nearDepth = math.min(
              -.055,
              projector.depthBelowBottom(overscan: 28),
            );
            expect(
              projector.rawGroundY(nearDepth),
              greaterThan(size.height + 20),
            );
            final farY = projector.rawGroundY(PerspectiveProjector.roadFar);
            expect(farY, greaterThan(projector.horizon));
            // Road vanishes inside the horizon mist band.
            expect(farY - projector.horizon, lessThan(size.height * .085));
            expect(
              projector.groundY(PerspectiveProjector.far),
              lessThan(projector.crossing),
            );
          }
        }
      },
    );
  });

  for (final quality in [RunnerGraphics.low, RunnerGraphics.high]) {
    test(
      'crowd holds the engagement edge at fight start and pools reset on restart (${quality.name})',
      () async {
        final logic = RunningMasterGame();
        await logic.loadProgress();
        logic.graphics = quality;
        final flame = RunnerFlameGame(logic: logic);
        addTearDown(() {
          flame.onRemove();
          logic.dispose();
        });
        await flame.onLoad();
        flame.onGameResize(Vector2(390, 844));

        void frame() {
          flame.update(1 / 60);
          final rec = ui.PictureRecorder();
          flame.render(Canvas(rec, const Rect.fromLTWH(0, 0, 390, 844)));
          rec.endRecording().dispose();
        }

        logic.startRun(autoStart: true);
        frame();
        // Every quality tier keeps the full formation depth: rear row near the
        // camera, leading row at the simulation's contact edge.
        // (The leader runs [RunnerFlameGame.leaderGap] ahead of that row.)
        expect(
          flame.leadingSlotDepth,
          closeTo(logic.crowdLeadDepth + RunnerFlameGame.leaderGap, .006),
        );
        var checkedEntry = false;
        var sawPops = false;
        for (var i = 0; i < 3600 && logic.state == RunnerState.running; i++) {
          frame();
          final opp = logic.opponent;
          if (opp != null && !checkedEntry) {
            checkedEntry = true;
            final enemyFront =
                opp.at -
                logic.progress -
                CrowdFormation.enemyFrontInset(
                  opp,
                  spacing: logic.spacingScale,
                );
            // Leading runners are at (not inside / past) the enemy front edge.
            expect(
              flame.leadingSlotDepth,
              lessThanOrEqualTo(enemyFront + .012),
            );
            expect(
              flame.leadingSlotDepth,
              greaterThan(enemyFront - CrowdFormation.contactGap - .02),
            );
          }
          if (opp != null && flame.activeEffectCount > 0) {
            sawPops = true;
            // Restart mid-fight: every enemy/pop pool must clear.
            logic.startRun(autoStart: true);
            frame();
            expect(logic.opponent, isNull);
            expect(flame.activeEffectCount, 0);
            break;
          }
        }
        expect(checkedEntry, isTrue);
        expect(sawPops, isTrue);
      },
    );
  }

  group('directional runners', () {
    late RunningMasterGame logic;
    late RunnerFlameGame flame;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'running_master.level': 5,
        'running_master.army': 20,
      });
      logic = RunningMasterGame();
      await logic.loadProgress();
      flame = RunnerFlameGame(logic: logic);
      await flame.onLoad();
      flame.onGameResize(Vector2(390, 844));
    });
    tearDown(() {
      flame.onRemove();
      logic.dispose();
    });

    void frame() {
      flame.update(1 / 60);
      final rec = ui.PictureRecorder();
      flame.render(Canvas(rec, const Rect.fromLTWH(0, 0, 390, 844)));
      rec.endRecording().dispose();
    }

    int countDir(bool Function(int d) where) {
      var n = 0;
      for (var i = 0; i < flame.renderedCount; i++) {
        if (where(flame.directionOf(i))) n++;
      }
      return n;
    }

    bool back(int d) => d == 0;
    bool left(int d) => d >= 9;
    bool right(int d) => d >= 1 && d <= 7;

    test('steering turns runners through the 360-degree sheets, then back', () {
      final art = logic.art;
      final runNames = CrowdFormation.clipNames('', 'run');
      logic.startRun(autoStart: true);
      for (var i = 0; i < 30; i++) {
        frame();
      }
      expect(logic.crowdCount, greaterThanOrEqualTo(12));
      final n = flame.renderedCount;
      expect(countDir(back), n);
      expect(identical(flame.drawnClipOf(0), art.clips['run_d00']), isTrue);

      for (var i = 0; i < 10; i++) {
        logic.steer(-6, 390);
        frame();
      }
      // Followers trail the leader, so most (not all) have turned already.
      expect(countDir(left), greaterThan(n * .65));
      var matched = 0;
      for (var i = 0; i < n; i++) {
        final d = flame.directionOf(i);
        if (identical(flame.drawnClipOf(i), art.clips[runNames[d]])) {
          matched++;
        }
      }
      // Every runner draws the sheet of its own heading.
      expect(matched, n);

      // Settle before the crowd starts drifting toward the first patrol
      // (from ~8% progress), which would turn it again.
      for (var i = 0; i < 80; i++) {
        frame();
      }
      expect(
        logic.progress,
        lessThan(
          LevelGenerator.create(logic.level).events
                  .firstWhere((e) => e.kind == LevelEventKind.patrol)
                  .at -
              RunningMasterGame.patrolPullWindow -
              .02,
        ),
      );
      // (A hazard may have removed a runner meanwhile: use the live count.
      // The first gate falls in this window too, and the last few runners
      // may still be sidestepping into the leader's panel.)
      expect(countDir(back), greaterThanOrEqualTo(flame.renderedCount * .85));

      // Fresh run so no encounter is underway, then steer right.
      logic.startRun(autoStart: true);
      for (var i = 0; i < 30; i++) {
        frame();
      }
      for (var i = 0; i < 10; i++) {
        logic.steer(6, 390);
        frame();
      }
      expect(countDir(right), greaterThan(flame.renderedCount * .65));
    });

    test('heading maths maps velocity onto the 16 sheets with hysteresis', () {
      expect(CrowdFormation.directionOf(0), 0);
      expect(CrowdFormation.directionOf(math.pi / 2), 4);
      expect(CrowdFormation.directionOf(math.pi), 8);
      expect(CrowdFormation.directionOf(-math.pi / 2), 12);
      expect(CrowdFormation.directionOf(CrowdFormation.heading(-1, -1)), 10);
      // Just past the halfway boundary does not flip the sheet yet.
      const step = CrowdFormation.directionStep;
      expect(CrowdFormation.chooseDirection(0, step * .55), 0);
      expect(CrowdFormation.chooseDirection(0, step * .7), 1);
      expect(CrowdFormation.chooseDirection(15, step * .2), 0);
    });

    test('runners animate out of lockstep and pack into a round blob', () {
      logic.startRun(autoStart: true);
      for (var i = 0; i < 40; i++) {
        frame();
      }
      final n = flame.renderedCount;
      expect(n, greaterThanOrEqualTo(12));

      var sameAsNext = 0;
      final distinct = <int>{};
      for (var i = 0; i < n; i++) {
        distinct.add(flame.drawnFrameOf(i));
        if (i + 1 < n && flame.drawnFrameOf(i) == flame.drawnFrameOf(i + 1)) {
          sameAsNext++;
        }
      }
      expect(sameAsNext, lessThan(n * .2));
      expect(distinct.length, greaterThanOrEqualTo(8));

      // The leader (slot 0) runs in front; the rest pack into one round blob
      // behind it: every follower sits inside the blob's outline and no two
      // runners stack on the same spot.
      final count = CrowdFormation.playerVisualCount(logic.crowdCount) - 1;
      final step = CrowdFormation.step(count);
      final laneR = CrowdFormation.laneRadius(count);
      final depthR = CrowdFormation.depthRadius(count);
      var cl = 0.0;
      var cd = 0.0;
      for (var i = 1; i < n; i++) {
        final (l, d) = flame.slotOf(i);
        cl += l / (n - 1);
        cd += d / (n - 1);
      }
      final (leadL, leadD) = flame.slotOf(0);
      expect(leadL, closeTo(cl, .12), reason: 'leader centred');
      for (var i = 1; i < n; i++) {
        expect(flame.slotOf(i).$2, lessThan(leadD), reason: 'leader in front');
      }
      expect(cd + depthR, closeTo(logic.crowdLeadDepth, .01));
      var minGap = double.infinity;
      for (var i = 1; i < n; i++) {
        final (li, di) = flame.slotOf(i);
        final nl = (li - cl) / laneR;
        final nd = (di - cd) / depthR;
        expect(nl * nl + nd * nd, lessThan(1.35), reason: 'slot $i inside');
        for (var j = i + 1; j < n; j++) {
          final (lj, dj) = flame.slotOf(j);
          final gap = math.sqrt(
            math.pow(li - lj, 2) +
                math.pow((di - dj) / CrowdFormation.depthPerLane, 2),
          );
          if (gap < minGap) minGap = gap;
        }
      }
      expect(minGap, greaterThan(step * .45));
    });

    test('enemies face the oncoming crowd before contact', () {
      logic.startRun(autoStart: true);
      final seen = <String>{};
      for (var i = 0; i < 2400 && logic.state == RunnerState.running; i++) {
        frame();
        if (logic.opponent == null) seen.addAll(flame.lastEnemyClips);
      }
      expect(seen, isNotEmpty);
      // Every enemy sheet drawn faces the camera side (90..270 degrees).
      for (final name in seen.where((n) => n.startsWith('enemy_'))) {
        final d = int.parse(name.substring(name.length - 2));
        expect(d, inInclusiveRange(4, 12), reason: name);
      }
      expect(seen.any((n) => n.endsWith('_d08')), isTrue);
    });
  });

  test('Home hero uses the front-facing crowned idle in every skin', () async {
    final logic = RunningMasterGame();
    await logic.loadProgress();
    final hero = RunnerHeroShowcaseGame(logic: logic);
    addTearDown(() {
      hero.onRemove();
      logic.dispose();
    });
    await hero.onLoad();
    hero.onGameResize(Vector2(390, 844));
    for (final c in CharacterInfo.all.take(3)) {
      logic.ownedCharacters.add(c.id);
      await logic.selectSkin(c.id);
      await logic.art.loadCharacter(c.id);
      final clip = RunnerHeroShowcaseGame.heroClipFor(logic);
      expect(clip, endsWith('idle_front'));
      expect(logic.art.clips[clip]!.frames.length, greaterThanOrEqualTo(4));
    }
    for (var i = 0; i < 40; i++) {
      hero.update(1 / 60);
    }
    expect(hero.revealProgress, 1.0);
  });

  testWidgets(
    'Navigating Home -> Gameplay -> Pause -> Home works cleanly with Flame GameWidget',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const RunningMasterApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await tester.tap(find.byKey(const ValueKey('home-play')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('PAUSED'), findsNothing);

      await tester.tap(find.byType(GamePauseButton));
      await tester.pump();
      expect(find.text('PAUSED'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('run-home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const ValueKey('home-play')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
