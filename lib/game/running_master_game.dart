import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/runner_audio_service.dart';
import 'levels/level_definition.dart';
import 'runner_art.dart';

enum RunnerGraphics { automatic, low, medium, high }

enum RunnerState { home, ready, running, paused, victory, defeat }

class RunnerUiNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class RunningMasterGame {
  final art = RunnerArt();
  LevelEvent? _opponent;
  double _capture = 0;
  bool _advancing = false;
  double _combatVisualTime = 0;
  double visualScale = 1;
  double gateScale = 1;
  double spacingScale = 1;
  double cameraFov = 48;
  double cameraHeight = 5.0;
  double shadowOpacity = .20;
  double animationSpeed = 1;
  bool showCalibration = false;
  double frameRate = 0;
  double _hudTimer = 0;
  int _gateDelta = 0;
  double _gateEffect = 0;
  double _countPulse = 0;
  bool _pausedFromReady = false;
  final RunnerUiNotifier ui = RunnerUiNotifier();
  final ValueNotifier<RunnerState> stateListenable = ValueNotifier<RunnerState>(
    RunnerState.home,
  );
  final ValueNotifier<int> coinsListenable = ValueNotifier<int>(0);
  final ValueNotifier<double> progressListenable = ValueNotifier<double>(0);
  final ValueNotifier<int> levelListenable = ValueNotifier<int>(1);
  RunnerState state = RunnerState.home;
  int level = 1;
  int coins = 0;
  int diamonds = 0;
  int armyUpgrade = 0;
  static const skinColors = {
    'Blue': 0x168cf5,
    'Mint': 0x22c78f,
    'Gold': 0xf8ac23,
    'Violet': 0x9955eb,
  };
  RunnerGraphics graphics = RunnerGraphics.high;

  Future<void> setGraphics(RunnerGraphics quality) async {
    graphics = quality;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('running_master.graphics', quality.name);
    await prefs.setInt('running_master.graphics_version', 1);
  }

  String selectedSkin = 'Blue';

  Future<void> selectSkin(String name) async {
    if (!skinColors.containsKey(name)) return;
    selectedSkin = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('running_master.selected_skin', name);
  }

  int incomeUpgrade = 0;
  int crowdCount = 10;
  int lastReward = 0;
  bool hasSteered = false;
  double progress = 0;
  double _lane = 0;
  double _targetLane = 0;
  double _elapsed = 0;
  double _visualElapsed = 0;
  double _combatTimer = 0;
  int _encounterIndex = 0;
  bool _completionRecorded = false;
  bool _captureCuePlayed = false;
  LevelDefinition? _definition;
  int? _battleLoss;
  int crowdChangeSerial = 0;
  int crowdChangeDelta = 0;
  double crowdChangeTime = 0;

  void _recordCrowdChange(int previous) {
    if (previous == crowdCount) return;
    crowdChangeSerial++;
    crowdChangeDelta = crowdCount - previous;
    crowdChangeTime = _visualElapsed;
  }

  static const worldSpeed = 7.0;

  static const laneWidth = 3.25;
  static const obstacleAngularVelocity = 2.7;
  static const obstacleHalfWidth = 1.45;
  static const double _fixedStep = 1 / 60;
  static final double _laneLerpAlpha = 1 - math.exp(-_fixedStep * 7.8);
  LevelDefinition get definition =>
      _definition ??= LevelGenerator.create(level);
  double get distance {
    final fraction =
        state == RunnerState.running && _opponent == null && progress < 1
        ? _accumulator
        : 0.0;
    final interpolated = progress * trackLength + fraction * worldSpeed;
    return math.min(trackLength, interpolated);
  }

  double get trackLength => definition.duration * worldSpeed;
  double get crowdX => _lane * laneWidth;
  LevelEvent? get opponent => _opponent;
  int get encounterIndex => _encounterIndex;
  double get animationTime => _visualElapsed;
  double get combatTime => _combatVisualTime;
  double get combatDuration => _combatVisualTime + math.max(0, _combatTimer);
  double get combatProgress {
    final total = combatDuration;
    if (total <= 1e-4) return 0;
    return (_combatVisualTime / total).clamp(0.0, 1.0);
  }

  double get captureTime => _capture;
  static const int castleCaptureRequirement = 3;
  int get lastGateDelta => _gateDelta;
  double get gateEffect => _gateEffect;
  double get countPulse => _countPulse;
  int runSerial = 0;
  int themeIndex = 0;
  final _themeRandom = math.Random();

  bool _disposed = false;

  void _syncListenables() {
    if (_disposed) return;
    if (stateListenable.value != state) stateListenable.value = state;
    if (coinsListenable.value != coins) coinsListenable.value = coins;
    if (progressListenable.value != progress) {
      progressListenable.value = progress;
    }
    if (levelListenable.value != level) levelListenable.value = level;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ui.dispose();
    stateListenable.dispose();
    coinsListenable.dispose();
    progressListenable.dispose();
    levelListenable.dispose();
  }

  Future<void> loadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    level = math.max(1, prefs.getInt('running_master.level') ?? 1);
    if ((prefs.getInt('running_master.graphics_version') ?? 0) < 1) {
      await prefs.setString('running_master.graphics', 'high');
      await prefs.setInt('running_master.graphics_version', 1);
    }
    final graphicsName = prefs.getString('running_master.graphics');
    graphics = RunnerGraphics.values.firstWhere(
      (value) => value.name == graphicsName,
      orElse: () => RunnerGraphics.high,
    );
    final skin = prefs.getString('running_master.selected_skin');
    selectedSkin = skinColors.containsKey(skin) ? skin! : 'Blue';
    coins = math.max(0, prefs.getInt('running_master.coins') ?? 0);
    diamonds = math.max(0, prefs.getInt('running_master.diamonds') ?? 0);
    armyUpgrade = math.max(0, prefs.getInt('running_master.army') ?? 0);
    incomeUpgrade = math.max(0, prefs.getInt('running_master.income') ?? 0);
    _definition = LevelGenerator.create(level);
    _syncListenables();
    ui.refresh();
  }

  Future<bool> buyUpgrade({required bool army}) async {
    final tier = army ? armyUpgrade : incomeUpgrade;
    final cost = 50 + tier * 40;
    if (coins < cost) return false;
    coins -= cost;
    if (army) {
      armyUpgrade++;
    } else {
      incomeUpgrade++;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('running_master.coins', coins);
    await prefs.setInt('running_master.army', armyUpgrade);
    await prefs.setInt('running_master.income', incomeUpgrade);
    _syncListenables();
    ui.refresh();
    return true;
  }

  void startRun({bool autoStart = false}) {
    runSerial++;
    themeIndex = (themeIndex + 1 + _themeRandom.nextInt(3)) % 4;
    _accumulator = 0;
    _definition ??= LevelGenerator.create(level);
    crowdCount = 10 + armyUpgrade * 2;
    _lane = 0;
    _targetLane = 0;
    _elapsed = 0;
    _visualElapsed = 0;
    _combatVisualTime = 0;
    _capture = 0;
    _captureCuePlayed = false;
    _opponent = null;
    _gateEffect = 0;
    _countPulse = 0;
    _combatTimer = 0;
    _encounterIndex = 0;
    _completionRecorded = false;
    progress = 0;
    lastReward = 0;
    hasSteered = false;
    state = autoStart ? RunnerState.running : RunnerState.ready;
    _syncListenables();
    ui.refresh();
  }

  void pauseRun() {
    if (state == RunnerState.running || state == RunnerState.ready) {
      _pausedFromReady = state == RunnerState.ready;
      _accumulator = 0;
      state = RunnerState.paused;
      _syncListenables();
      ui.refresh();
    }
  }

  void resumeRun() {
    if (state == RunnerState.paused) {
      _accumulator = 0;
      state = _pausedFromReady ? RunnerState.ready : RunnerState.running;
      _syncListenables();
      ui.refresh();
    }
  }

  void goHome() {
    _accumulator = 0;
    state = RunnerState.home;
    _syncListenables();
    ui.refresh();
  }

  void advanceLevel() async {
    if (state != RunnerState.victory || _advancing) return;
    _advancing = true;
    try {
      final next = level + 1;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('running_master.level', next);
      level = next;
      _definition = LevelGenerator.create(level);
      startRun();
    } finally {
      _advancing = false;
    }
  }

  void steer(double dx, double viewportWidth) {
    if (viewportWidth <= 0) return;
    if (state == RunnerState.ready && dx.abs() > .1) {
      state = RunnerState.running;
      _syncListenables();
      ui.refresh();
    }
    if (state != RunnerState.running) return;
    _targetLane = (_targetLane + dx / (viewportWidth * .33)).clamp(-1.0, 1.0);
    hasSteered = true;
  }

  double _accumulator = 0;
  void update(double dt) {
    if (dt <= 0) return;
    final clampedDt = dt > .05 ? .05 : dt;
    if (kDebugMode) frameRate += .10 * (1 / clampedDt - frameRate);
    if (state == RunnerState.ready ||
        state == RunnerState.victory ||
        state == RunnerState.defeat) {
      _visualElapsed += clampedDt;
    } else if (state == RunnerState.running) {
      _accumulator += clampedDt;
      if (_accumulator > _fixedStep * 4) _accumulator = _fixedStep * 4;
      var substeps = 0;
      while (_accumulator >= _fixedStep &&
          state == RunnerState.running &&
          substeps < 4) {
        _accumulator -= _fixedStep;
        substeps++;
        _step(_fixedStep);
      }
    }
  }

  void _step(double step) {
    _visualElapsed += step;
    _gateEffect = math.max(0, _gateEffect - step);
    _countPulse = math.max(0, _countPulse - step);
    if (progress >= 1) {
      _capture += step;
      if (!_captureCuePlayed) {
        _captureCuePlayed = true;
        RunnerAudioService.instance.playCastleCaptureStart();
      }
      if (crowdCount < castleCaptureRequirement) {
        // Give the arrival moment time to read, then fail clearly if too few
        // runners made it to the castle entrance.
        if (_capture >= 1.15) _finish(false);
      } else if (_capture >= 3.0) {
        _finish(true);
      }
      return;
    }
    if (_combatTimer <= 0) _elapsed += step;
    _lane += (_targetLane - _lane) * _laneLerpAlpha;
    progress = (_elapsed / _definition!.duration).clamp(0.0, 1.0);
    if (_combatTimer > 0) {
      _combatTimer -= step;
      _combatVisualTime += step;
      if (_combatTimer <= 0) {
        final previous = crowdCount;
        crowdCount = math.max(0, crowdCount - (_battleLoss ?? 0));
        _recordCrowdChange(previous);
        _battleLoss = null;
        _opponent = null;
        if (crowdCount <= 0) {
          _finish(false);
          return;
        }
      }
    }
    if (_opponent == null) _applyEvents();
    _hudTimer += step;
    if (_hudTimer >= .066) {
      _hudTimer = 0;
      _syncListenables();
    }
  }

  void _applyEvents() {
    final events = _definition!.events;
    while (_encounterIndex < events.length &&
        events[_encounterIndex].at <= progress) {
      final event = events[_encounterIndex++];
      if (event.kind != LevelEventKind.gate &&
          event.kind != LevelEventKind.enemy &&
          event.kind != LevelEventKind.boss &&
          event.lane != null &&
          (event.lane! - _lane).abs() * laneWidth >
              (event.kind == LevelEventKind.hazard
                  ? obstacleHalfWidth *
                            math
                                .cos(_visualElapsed * obstacleAngularVelocity)
                                .abs() +
                        .42
                  : event.kind == LevelEventKind.patrol
                  ? 1.38
                  : .90)) {
        continue;
      }
      switch (event.kind) {
        case LevelEventKind.gate:
          final previous = crowdCount;
          crowdCount = event.applyChoice(crowdCount, alternate: _lane >= 0);
          _recordCrowdChange(previous);
          _gateDelta = crowdCount - previous;
          _gateEffect = .35;
          if (_gateDelta > 0) _countPulse = .48;
          RunnerAudioService.instance.playGate(positive: _gateDelta >= 0);
          if (crowdCount == 0) {
            _finish(false);
            return;
          }
          break;
        case LevelEventKind.hazard:
          final previous = crowdCount;
          crowdCount = math.max(1, crowdCount - math.max(1, crowdCount ~/ 8));
          _recordCrowdChange(previous);
          break;
        case LevelEventKind.patrol:
          _opponent = event;
          _combatVisualTime = 0;
          _battleLoss = math.min(
            math.max(0, crowdCount - 1),
            math.max(1, event.value ~/ 2),
          );
          _combatTimer = .72 + math.min(.48, event.value * .05);
          break;
        case LevelEventKind.coins:
          final amount = event.value * (1 + incomeUpgrade);
          coins += amount;
          RunnerAudioService.instance.playCoin();
          break;
        case LevelEventKind.diamonds:
          diamonds += event.value;
          RunnerAudioService.instance.playCoin();
          break;
        case LevelEventKind.enemy:
          _opponent = event;
          _combatVisualTime = 0;
          _battleLoss = math.min(
            math.max(0, crowdCount - castleCaptureRequirement),
            event.value,
          );
          _combatTimer = 1.5 + math.min(3.0, event.value / 20);
          break;
        case LevelEventKind.boss:
          _opponent = event;
          _combatVisualTime = 0;
          _battleLoss = math.min(
            math.max(0, crowdCount - castleCaptureRequirement),
            (event.value * 1.15).ceil(),
          );
          _combatTimer = 2.4 + math.min(3.0, event.value / 30);
          break;
      }
    }
  }

  void _finish(bool won) async {
    if (_completionRecorded) return;
    _completionRecorded = true;
    if (won) {
      state = RunnerState.victory;
      lastReward = math.max(15, crowdCount * (1 + incomeUpgrade) + level * 2);
      coins += lastReward;
      RunnerAudioService.instance.playCastleCaptured();
      _syncListenables();
      ui.refresh();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('running_master.coins', coins);
      await prefs.setInt('running_master.diamonds', diamonds);
      final unlocked = prefs.getInt('running_master.highest_unlocked') ?? level;
      await prefs.setInt(
        'running_master.highest_unlocked',
        math.max(unlocked, level + 1),
      );
    } else {
      state = RunnerState.defeat;
      RunnerAudioService.instance.playDefeat();
      _syncListenables();
      ui.refresh();
    }
  }
}
