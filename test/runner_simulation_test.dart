import 'package:flutter_test/flutter_test.dart';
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
    game.startRun(autoStart: true);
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
    game.startRun();
    game.steer(-120, 390);
    advance(235);
    expect(game.crowdCount, 60);
    advance(15);
    expect(game.crowdCount, 60);

    game.startRun();
    game.steer(120, 390);
    advance(235);
    expect(game.crowdCount, 30);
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
