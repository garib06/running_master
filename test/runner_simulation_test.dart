import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/audio/runner_audio_service.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('new runs change theme but updates and pause retain it', () {
    var previous = game.themeIndex;
    for (var i = 0; i < 20; i++) {
      game.startRun(autoStart: true);
      expect(game.themeIndex, isNot(previous));
      final selected = game.themeIndex;
      advance(10);
      game.pauseRun();
      advance(10);
      expect(game.themeIndex, selected);
      previous = selected;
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

    game.startRun();
    game.steer(-120, 390);
    advance(235);
    expect(game.crowdCount, expectedLeft);
    advance(15);
    expect(game.crowdCount, expectedLeft);

    game.startRun();
    game.steer(120, 390);
    advance(235);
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

  test('audio service toggles and persists preference safely in test environment', () async {
    await RunnerAudioService.instance.setSoundEnabled(false);
    expect(RunnerAudioService.instance.soundEnabled, isFalse);
    RunnerAudioService.instance.playBalloonPop();
    await RunnerAudioService.instance.setSoundEnabled(true);
    expect(RunnerAudioService.instance.soundEnabled, isTrue);
    RunnerAudioService.instance.playBalloonPop(boss: true);
  });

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
      await game.selectSkin('Mint');
      final nextSession = RunningMasterGame();
      addTearDown(nextSession.dispose);
      await nextSession.loadProgress();
      expect(nextSession.graphics, RunnerGraphics.low);
      expect(nextSession.selectedSkin, 'Mint');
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
      expect(prefs.getString('install_referrer'), 'existing-value');
    },
  );
}
