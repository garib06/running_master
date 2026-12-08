import 'dart:ui' show FrameTiming;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/flame/runner_flame_view.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/performance/performance_manager.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:running_master/game/ui/game_widgets.dart';
import 'package:running_master/game/ui/pastel_widgets.dart';
import 'package:running_master/game/ui/store_screen.dart';
import 'package:running_master/main.dart';

import 'helpers/smart_play.dart';

import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'running_master.level': 3,
      'running_master.coins': 500,
      'running_master.army': 0,
      'running_master.income': 0,
    });
  });

  test('logical crowd sizes 10, 50, 100, 200, 500 preserve exact economy and simulation speed', () async {
    const targets = [10, 50, 100, 200, 500];
    final sw = Stopwatch();

    for (final target in targets) {
      final game = RunningMasterGame();
      addTearDown(game.dispose);
      await game.loadProgress();
      game.armyUpgrade = (target - 10) ~/ 2;
      game.startRun(autoStart: true);
      expect(game.crowdCount, target);

      final doubled = const LevelEvent(
        at: 0,
        kind: LevelEventKind.gate,
        value: 0,
        label: '×2',
      ).applyTo(game.crowdCount);
      expect(doubled, target * 2);

      sw
        ..reset()
        ..start();
      for (var i = 0; i < 1200 && game.state == RunnerState.running; i++) {
        game.update(1 / 60);
      }
      sw.stop();

      // Pure simulation work must remain O(1) per fixed step regardless of army scale.
      expect(sw.elapsedMilliseconds, lessThan(250));
      expect(game.progress, greaterThan(0));
    }
  });

  test('gameplay progress, gates, and victory outcomes stay identical at 30, 60, 90, 120 FPS', () async {
    Future<(RunnerState, int, int, int)> runAtFps(int fps) async {
      SharedPreferences.setMockInitialValues({
        'running_master.level': 3,
        'running_master.coins': 500,
        'running_master.army': 0,
        'running_master.income': 0,
      });
      final game = RunningMasterGame();
      await game.loadProgress();
      game.startRun(autoStart: true);
      final dt = 1.0 / fps;
      final totalTicks = fps * 50;
      for (
        var i = 0;
        i < totalTicks && game.state == RunnerState.running;
        i++
      ) {
        steerToBetterGate(game);
        game.update(dt);
      }
      final snapshot = (
        game.state,
        game.crowdCount,
        game.coins,
        game.lastReward,
      );
      game.dispose();
      return snapshot;
    }

    final base60 = await runAtFps(60);
    expect(base60.$1, RunnerState.victory);
    for (final fps in [30, 90, 120]) {
      final result = await runAtFps(fps);
      expect(result, base60, reason: 'Mismatch at $fps FPS');
    }
  });

  test('contact-edge engagements fire at identical progress at 30, 60, 90, 120 FPS', () async {
    Future<List<String>> engagementsAt(int fps, int level) async {
      SharedPreferences.setMockInitialValues({
        'running_master.level': level,
        'running_master.army': 4,
      });
      final game = RunningMasterGame();
      await game.loadProgress();
      game.startRun(autoStart: true);
      game.steer(40, 390);
      final log = <String>[];
      LevelEvent? last;
      final dt = 1.0 / fps;
      for (var i = 0; i < fps * 50 && game.state == RunnerState.running; i++) {
        game.update(dt);
        final opp = game.opponent;
        if (opp != null && !identical(opp, last)) {
          log.add(
            '${opp.kind.name}@${opp.at}:${game.progress.toStringAsFixed(9)}:${game.crowdCount}',
          );
        }
        last = opp;
      }
      log.add('${game.state.name}:${game.crowdCount}:${game.coins}');
      game.dispose();
      return log;
    }

    for (final level in [3, 5]) {
      final base = await engagementsAt(60, level);
      expect(base.length, greaterThan(1));
      for (final fps in [30, 90, 120]) {
        expect(
          await engagementsAt(fps, level),
          base,
          reason: 'Level $level mismatch at $fps FPS',
        );
      }
    }
  });

  testWidgets(
    'Home -> Skins -> Play -> Pause -> Resume -> Home -> Play again stays stable',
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

      await tester.tap(find.byKey(const ValueKey('home-store')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(StoreScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(StoreScreen), findsNothing);

      final RunningMasterGame game = tester
          .widget<RunnerFlameView>(find.byType(RunnerFlameView))
          .game;
      expect(game.selectedSkin, CharacterInfo.defaultId);

      for (var round = 0; round < 2; round++) {
        await tester.tap(find.byKey(const ValueKey('home-play')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(game.state, RunnerState.running);

        await tester.tap(find.byType(GamePauseButton));
        await tester.pump();
        expect(find.text('PAUSED'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('run-primary')));
        await tester.pump(const Duration(milliseconds: 80));
        expect(game.state, RunnerState.running);

        await tester.tap(find.byType(GamePauseButton));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('run-home')));
        await tester.pump(const Duration(milliseconds: 120));
        // Home puts the level's start line back on screen, waiting for a tap.
        expect(game.state, RunnerState.ready);
        expect(game.opponent, isNull);
        expect(find.byKey(const ValueKey('home-play')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  test('20 consecutive level restarts and pause/background interruptions remain clean and bounded', () async {
    final game = RunningMasterGame();
    addTearDown(game.dispose);
    await game.loadProgress();

    final seenStates = <RunnerState>[];
    game.stateListenable.addListener(() {
      seenStates.add(game.stateListenable.value);
    });

    for (var cycle = 0; cycle < 20; cycle++) {
      game.startRun(autoStart: true);
      expect(game.state, RunnerState.running);
      expect(game.opponent, isNull);
      expect(game.progress, 0);

      for (var t = 0; t < 45; t++) {
        game.update(1 / 60);
      }
      final beforePause = game.distance;

      // Simulate OS/ad interruption & pause lifecycle with huge idle dt spikes.
      game.pauseRun();
      expect(game.state, RunnerState.paused);
      game.update(5.0);
      game.update(-0.5);
      expect(game.distance, beforePause);

      game.resumeRun();
      expect(game.state, RunnerState.running);

      // Simulate single huge hitch frame after returning from an overlay.
      game.update(2.0);
      expect(game.distance - beforePause, lessThan(1.0));
    }

    expect(seenStates, containsAll([RunnerState.running, RunnerState.paused]));
  });

  test('RunnerPerformanceManager pacing steps down smoothly on slow frames and recovers cleanly', () {
    final mgr = RunnerPerformanceManager.instance;
    mgr.resetPacing();
    mgr.attach();
    mgr.setSamplingActive(true);
    addTearDown(() {
      mgr.setSamplingActive(false);
      mgr.resetPacing();
      mgr.detach();
    });

    FrameTiming fakeTiming(int durationUs) => FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: durationUs,
      rasterStart: 0,
      rasterFinish: durationUs,
      rasterFinishWallTime: durationUs,
    );

    expect(mgr.targetFrameRate.value, 60.0);

    // A one-off pair of slow windows no longer locks the game at 30 FPS...
    mgr.onAppLifecycleChanged(true);
    mgr.setSamplingActive(true);
    mgr.recordFrameTimingsForTest(
      List<FrameTiming>.filled(240, fakeTiming(28000)),
    );
    expect(mgr.targetFrameRate.value, 60.0);
    // ...3 consecutive slow windows of 120 frames at 28ms do.
    mgr.recordFrameTimingsForTest(
      List<FrameTiming>.filled(120, fakeTiming(28000)),
    );
    expect(mgr.targetFrameRate.value, 30.0);
    expect(mgr.isReducedDivisor, isTrue);

    // 2 consecutive fast windows of 120 frames at 8ms recover to 60 FPS.
    mgr.recordFrameTimingsForTest(
      List<FrameTiming>.filled(120, fakeTiming(8000)),
    );
    expect(mgr.targetFrameRate.value, 30.0);
    mgr.recordFrameTimingsForTest(
      List<FrameTiming>.filled(120, fakeTiming(8000)),
    );
    expect(mgr.targetFrameRate.value, 60.0);
    expect(mgr.isReducedDivisor, isFalse);

    mgr.onAppLifecycleChanged(false);
    expect(mgr.appForeground.value, isFalse);
    mgr.handleMemoryPressure();
    expect(mgr.memoryPressureCount, greaterThan(0));
    mgr.onAppLifecycleChanged(true);
    expect(mgr.appForeground.value, isTrue);
  });

  test('combatProgress advances smoothly through boss/enemy encounters and resets afterward', () async {
    final game = RunningMasterGame();
    addTearDown(game.dispose);
    await game.loadProgress();
    game.armyUpgrade = 10;
    game.startRun(autoStart: true);

    expect(game.combatProgress, 0.0);
    var sawCombat = false;
    var lastProgress = -1.0;

    for (var i = 0; i < 2400 && game.state == RunnerState.running; i++) {
      steerToBetterGate(game);
      game.update(1 / 60);
      if (game.opponent != null) {
        sawCombat = true;
        final p = game.combatProgress;
        expect(p, inInclusiveRange(0.0, 1.0));
        expect(p, greaterThanOrEqualTo(lastProgress));
        lastProgress = p;
      } else {
        lastProgress = -1.0;
      }
    }

    expect(sawCombat, isTrue);
    expect(game.state, RunnerState.victory);
  });

  testWidgets(
    'Home screen fits single non-scrolling viewport across device sizes without overflow',
    (tester) async {
      const viewports = [
        Size(320, 568),
        Size(360, 640),
        Size(390, 844),
        Size(412, 915),
        Size(768, 1024),
      ];

      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(1.15),
            ),
            child: const RunningMasterApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(tester.takeException(), isNull, reason: 'Overflow on $size');
        expect(
          find.byType(Scrollable),
          findsNothing,
          reason: 'Home scrolled on $size',
        );

        expect(find.byKey(const ValueKey('home-play')), findsOneWidget);
        for (final gone in ['ARMY', 'INCOME', 'KINGDOM', 'REFERRAL']) {
          expect(find.text(gone), findsNothing, reason: '$gone still on Home');
        }
        for (final label in [
          'home-settings',
          'home-store',
          'home-play',
          'home-level',
        ]) {
          final rect = tester.getRect(find.byKey(ValueKey(label)));
          expect(
            rect.top,
            greaterThanOrEqualTo(0),
            reason: '$label clipped top on $size',
          );
          expect(
            rect.bottom,
            lessThanOrEqualTo(size.height),
            reason: '$label clipped bottom on $size',
          );
          expect(
            rect.left,
            greaterThanOrEqualTo(0),
            reason: '$label clipped left on $size',
          );
          expect(
            rect.right,
            lessThanOrEqualTo(size.width),
            reason: '$label clipped right on $size',
          );
        }
        // The coin pill keeps the coin and "+" inside its own white pill.
        final pill = tester.getRect(find.byType(PastelCoinPill));
        for (final part in [
          find.descendant(
            of: find.byType(PastelCoinPill),
            matching: find.byType(GameCoinIcon),
          ),
          find.byKey(const ValueKey('coin-amount')),
        ]) {
          final r = tester.getRect(part);
          expect(
            r.left >= pill.left - .5 &&
                r.right <= pill.right + .5 &&
                r.top >= pill.top - .5 &&
                r.bottom <= pill.bottom + .5,
            isTrue,
            reason: 'Coin pill part overflows on $size',
          );
        }
        expect(pill.right, lessThanOrEqualTo(size.width));
        expect(find.byType(GameBrandLogo), findsOneWidget);
        final title = tester.getRect(find.byType(GameBrandLogo));
        expect(title.left, greaterThanOrEqualTo(0), reason: 'title on $size');
        expect(title.right, lessThanOrEqualTo(size.width));
        expect(title.height, greaterThan(70), reason: "title on $size");
      }
    },
  );

  testWidgets('Tapping the Home scene starts the waiting level', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const RunningMasterApp());
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final game = tester
        .widget<RunnerFlameView>(find.byType(RunnerFlameView))
        .game;
    expect(game.state, RunnerState.ready);
    // Tap the open scene (mid-screen, away from the buttons).
    await tester.tapAt(const Offset(195, 560));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(game.state, RunnerState.running);
    expect(find.byKey(const ValueKey('home-play')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings dialog exposes SFX toggle without overflow', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    for (final size in const [Size(320, 568), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(const RunningMasterApp());
      await tester.pump();
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('SETTINGS'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-sound')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-vibration')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-credits')),
        findsOneWidget,
        reason: '$size',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });
}
