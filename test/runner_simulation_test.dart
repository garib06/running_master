import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/world_theme.dart';
import 'package:running_master/game/audio/runner_audio_service.dart';
import 'package:running_master/game/crowd_formation.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/smart_play.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RunningMasterGame game;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'running_master.level': 3,
      'running_master.coins': 129,
      'running_master.army': 0,
      'running_master.income': 0,
      'install_referrer': 'existing-value',
    });
    game = RunningMasterGame();
    await game.loadProgress();
  });

  tearDown(() => game.dispose());

  void advance(int ticks) {
    for (var i = 0; i < ticks; i++) {
      game.update(1 / 60);
    }
  }

  test(
    'high graphics migration runs once and respects later choices',
    () async {
      expect(game.graphics, RunnerGraphics.high);
      await game.setGraphics(RunnerGraphics.medium);
      await game.loadProgress();
      expect(game.graphics, RunnerGraphics.medium);
    },
  );

  test('world follows the level; retries, updates and pause retain it', () {
    final expected = WorldTheme.indexForLevel(game.level);
    for (var i = 0; i < 20; i++) {
      game.startRun(autoStart: true);
      expect(game.themeIndex, expected);
      advance(10);
      game.pauseRun();
      advance(10);
      expect(game.themeIndex, expected);
    }
  });

  test('crowd changes expose a stable timestamped event', () {
    final firstGate = game.definition.events.firstWhere(
      (e) => e.kind == LevelEventKind.gate,
    );
    final leftIsPositive =
        firstGate.label.startsWith('+') || firstGate.label.startsWith('×');
    game.startRun(autoStart: true);
    game.steer(leftIsPositive ? -120 : 120, 390);
    advance(235);
    expect(game.crowdChangeSerial, greaterThan(0));
    expect(game.crowdChangeDelta, greaterThan(0));
    final serial = game.crowdChangeSerial;
    final timestamp = game.crowdChangeTime;
    game.pauseRun();
    advance(60);
    expect(game.crowdChangeSerial, serial);
    expect(game.crowdChangeTime, timestamp);
  });

  test('left and right gates each apply once at the crossing', () {
    final firstGate = game.definition.events.firstWhere(
      (e) => e.kind == LevelEventKind.gate,
    );
    final expectedLeft = firstGate.applyChoice(10, alternate: false);
    final expectedRight = firstGate.applyChoice(10, alternate: true);

    // The gate applies when the crowd's leading row reaches it.
    int ticksToGate() {
      final lead = game.crowdLeadDepth;
      final perTick = 1 / 60 / game.definition.duration;
      return ((firstGate.at - lead) / perTick).ceil() + 2;
    }

    game.startRun();
    game.steer(-120, 390);
    advance(ticksToGate());
    expect(game.crowdCount, expectedLeft);
    advance(30);
    expect(game.crowdCount, expectedLeft);

    game.startRun();
    game.steer(120, 390);
    advance(ticksToGate());
    expect(game.crowdCount, expectedRight);
  });

  test('mid-track patrol enemy lane triggers skirmish combat when hit', () {
    final patrol = game.definition.events.firstWhere(
      (e) => e.kind == LevelEventKind.patrol,
    );
    game.startRun(autoStart: true);
    var sawPatrolCombat = false;
    final patrolLane = patrol.lane ?? 0.0;
    game.steer(patrolLane * 390 * .33, 390);
    for (var i = 0; i < 600 && game.state == RunnerState.running; i++) {
      advance(1);
      if (game.opponent?.kind == LevelEventKind.patrol) {
        sawPatrolCombat = true;
        break;
      }
    }
    expect(sawPatrolCombat, isTrue);
  });

  group('contact-edge combat trigger', () {
    /// Runs until [kind] engages, steering toward each upcoming squad's lane,
    /// and returns the engaged event. Fails if any squad is ever engaged while
    /// the crowd's leading edge is still short of the squad's front edge.
    Future<LevelEvent> runUntilEngaged(
      RunningMasterGame g,
      LevelEventKind kind,
    ) async {
      final perTick = 1 / 60 / g.definition.duration;
      g.startRun(autoStart: true);
      for (var i = 0; i < 4000 && g.state == RunnerState.running; i++) {
        final next = g.definition.events
            .where((e) => e.kind == kind && e.at > g.progress)
            .firstOrNull;
        if (next != null && g.opponent == null) {
          final want = next.lane ?? 0.0;
          final current = g.crowdX / RunningMasterGame.laneWidth;
          g.steer((want - current) * 390 * .33, 390);
        }
        final before = g.progress;
        final crowdBefore = g.crowdCount;
        g.update(1 / 60);
        final opp = g.opponent;
        // A gate on this very tick can grow the blob straight into a squad:
        // then the clash starts at once, which is checked separately.
        if (opp != null && g.combatTime == 0 && g.crowdCount == crowdBefore) {
          final lead = CrowdFormation.contactLead(g.crowdCount, opp);
          final gap = opp.at - g.progress;
          // Fronts touch on this tick, not earlier and not after overlapping.
          expect(gap, lessThanOrEqualTo(lead + 1e-9));
          expect(gap, greaterThan(lead - perTick * 1.5));
          expect(opp.at - before, greaterThan(lead - perTick * 1.5));
          if (opp.kind == kind) return opp;
        }
      }
      fail('never engaged a ${kind.name}');
    }

    test(
      'patrol engages exactly when the leading row meets its front row',
      () async {
        final opp = await runUntilEngaged(game, LevelEventKind.patrol);
        expect(opp.kind, LevelEventKind.patrol);
        // Track forward scrolling freezes while the clash resolves.
        final frozen = game.progress;
        final frozenDistance = game.distance;
        advance(20);
        expect(game.opponent, same(opp));
        expect(game.progress, frozen);
        expect(game.distance, frozenDistance);
      },
    );

    test('Guardian boss engages at its body front', () async {
      SharedPreferences.setMockInitialValues({'running_master.level': 5});
      final g = RunningMasterGame();
      addTearDown(g.dispose);
      await g.loadProgress();
      g.armyUpgrade = 10;
      final opp = await runUntilEngaged(g, LevelEventKind.boss);
      expect(
        opp.at - g.progress,
        closeTo(
          CrowdFormation.playerLeadDepth(g.crowdCount) +
              CrowdFormation.bossBodyDepth +
              CrowdFormation.contactGap,
          .002,
        ),
      );
    });

    test('patrols are always fought: steering away still engages', () async {
      final events = game.definition.events;
      final idx = events.indexWhere(
        (e) => e.kind == LevelEventKind.patrol && (e.lane ?? 0).abs() > .5,
      );
      expect(idx, isNonNegative);
      final patrol = events[idx];
      game.startRun(autoStart: true);
      final away = -(patrol.lane!).sign;
      for (var i = 0; i < 4000 && game.progress <= patrol.at + .01; i++) {
        game.steer(away * 60, 390);
        game.update(1 / 60);
        if (identical(game.opponent, patrol)) break;
        if (game.state != RunnerState.running) break;
      }
      expect(game.isEventResolved(idx), isTrue);
      expect(game.wasEventEngaged(idx), isTrue);
    });
  });

  group('one-for-one combat', () {
    /// Steps until the next fight starts; returns the opponent.
    LevelEvent? runToFight(RunningMasterGame g) {
      for (var i = 0; i < 4000 && g.state == RunnerState.running; i++) {
        g.update(1 / 60);
        if (g.opponent != null) return g.opponent;
      }
      return null;
    }

    test('crowd and squad cancel unit for unit, ticking down together', () {
      game.startRun(autoStart: true);
      game.steer(-120, 390);
      final opp = runToFight(game)!;
      final before = game.crowdCount;
      final kills = before < opp.value ? before : opp.value;
      var sawMidFight = false;
      while (identical(game.opponent, opp)) {
        game.update(1 / 60);
        if (!identical(game.opponent, opp)) break;
        // Both counters always drop by the same number of units.
        expect(before - game.crowdCount, game.combatKillsDone);
        expect(opp.value - game.opponentRemaining, game.combatKillsDone);
        if (game.combatKillsDone > 0 && game.combatKillsDone < kills) {
          sawMidFight = true;
        }
      }
      if (kills > 1) expect(sawMidFight, isTrue);
      expect(game.crowdCount, before - kills);
    });

    test('an 89-runner crowd leaves exactly 89 minus the squad size', () {
      game.startRun(autoStart: true);
      game.steer(-120, 390);
      final opp = runToFight(game)!;
      // Re-arm the current clash with the reference numbers.
      game.goHome();
      game.startRun(autoStart: true);
      game.steer(-120, 390);
      for (var i = 0; i < 4000 && game.opponent == null; i++) {
        if (game.progress > opp.at - .2) game.crowdCount = 89;
        game.update(1 / 60);
      }
      final fight = game.opponent!;
      expect(identical(fight, opp), isTrue);
      final start = game.crowdCount;
      while (game.opponent != null) {
        game.update(1 / 60);
      }
      expect(game.crowdCount, start - fight.value);
    });

    test('a squad at least as large as the crowd wipes it out', () {
      game.startRun(autoStart: true);
      game.steer(-120, 390);
      for (var i = 0; i < 4000 && game.opponent == null; i++) {
        game.crowdCount = 1;
        steerToBetterGate(game);
        game.update(1 / 60);
      }
      expect(game.opponent, isNotNull);
      expect(game.opponent!.value, greaterThanOrEqualTo(1));
      for (var i = 0; i < 600 && game.state == RunnerState.running; i++) {
        game.update(1 / 60);
      }
      expect(game.crowdCount, 0);
      expect(game.state, RunnerState.defeat);
    });

    test('hazards only take the runners they sweep through', () {
      // Square-on hit through the middle of a 100-runner blob.
      final centre = CrowdFormation.hazardLoss(100, 0, 0, .1);
      expect(centre, inInclusiveRange(10, 40));
      // Clipping the very edge takes just a few.
      final edge = CrowdFormation.hazardLoss(
        100,
        0,
        CrowdFormation.laneRadius(100) + .05,
        .1,
      );
      expect(edge, inInclusiveRange(1, 6));
      // Clear miss takes nobody; a strip wider than the blob takes everyone.
      expect(CrowdFormation.hazardLoss(100, -.6, .7, .1), 0);
      expect(CrowdFormation.hazardLoss(40, 0, 0, 2), 40);
    });
  });

  test(
    'audio service toggles and persists preference safely in test environment',
    () async {
      await RunnerAudioService.instance.setSoundEnabled(false);
      expect(RunnerAudioService.instance.soundEnabled, isFalse);
      RunnerAudioService.instance.playBalloonPop();
      await RunnerAudioService.instance.setSoundEnabled(true);
      expect(RunnerAudioService.instance.soundEnabled, isTrue);
      RunnerAudioService.instance.playBalloonPop(boss: true);
    },
  );

  test('pause freezes world distance and returns to the correct state', () {
    game.startRun();
    game.pauseRun();
    advance(60);
    game.resumeRun();
    expect(game.state, RunnerState.ready);

    game.steer(-80, 390);
    advance(60);
    game.pauseRun();
    final distance = game.distance;
    advance(120);
    expect(game.distance, distance);
    game.resumeRun();
    advance(60);
    expect(game.distance, greaterThan(distance));
  });

  test(
    'graphics quality and runner color survive loading a saved game',
    () async {
      await game.setGraphics(RunnerGraphics.low);
      game.ownedCharacters.add('ranger');
      await game.selectSkin('ranger');
      final nextSession = RunningMasterGame();
      addTearDown(nextSession.dispose);
      await nextSession.loadProgress();
      expect(nextSession.graphics, RunnerGraphics.low);
      expect(nextSession.selectedSkin, 'ranger');
      expect(nextSession.owns('ranger'), isTrue);
      expect(nextSession.level, 3);
    },
  );

  test(
    'stronger crowd beats the encounter and records one victory reward',
    () async {
      expect(game.level, 3);
      expect(game.coins, 129);
      game.startRun();
      game.steer(-120, 390);
      for (var i = 0; i < 3000 && game.state == RunnerState.running; i++) {
        steerToBetterGate(game);
        advance(1);
      }
      expect(game.state, RunnerState.victory);
      expect(game.lastReward, greaterThan(0));
      final coins = game.coins;
      advance(180);
      expect(game.coins, coins);
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('running_master.coins'), coins);
      expect(prefs.getInt('running_master.highest_unlocked'), 4);
      expect(prefs.getInt('running_master.level'), 4);
      expect(prefs.getString('install_referrer'), 'existing-value');
      expect(game.level, 3);
      game.goHome();
      expect(game.level, 4);
      game.startRun();
      expect(game.definition.id, 4);

      final reopened = RunningMasterGame();
      addTearDown(reopened.dispose);
      await reopened.loadProgress();
      expect(reopened.level, 4);
    },
  );
}
