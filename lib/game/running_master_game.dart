import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/runner_audio_service.dart';
import 'crowd_formation.dart';
import 'levels/level_definition.dart';
import 'runner_art.dart';
import 'world_theme.dart';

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

  /// Resolution of [progressListenable]: progress is published in
  /// 1/[progressSteps] increments so the HUD isn't notified every frame.
  static const int progressSteps = 240;

  /// Run progress for the HUD, rounded to 1/[progressSteps]. Use [progress]
  /// for exact gameplay values.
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
    ui.refresh();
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
  // 1-for-1 combat: each kill removes one runner and one enemy together.
  int _combatKills = 0;
  int _killsDone = 0;
  int _enemyStart = 0;
  int _crowdAtEngage = 0;
  double _killStart = 0;
  double _killSpan = 1;
  int crowdChangeSerial = 0;
  int crowdChangeDelta = 0;
  double crowdChangeTime = 0;

  /// Per-event resolution: `NaN` while pending, otherwise the progress at
  /// which the event was applied, collected, passed, or engaged.
  List<double> _resolvedAt = const [];
  List<bool> _engaged = const [];

  /// Pickup / impact cues consumed by the renderer for juice effects.
  int pickupSerial = 0;
  int lastPickupIndex = -1;
  int hazardHitSerial = 0;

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

  /// Depth of the crowd's leading row relative to the logical crowd position.
  double get crowdLeadDepth =>
      CrowdFormation.playerLeadDepth(crowdCount, spacing: spacingScale);

  bool isEventResolved(int index) =>
      index < _resolvedAt.length && !_resolvedAt[index].isNaN;

  double eventResolvedProgress(int index) =>
      index < _resolvedAt.length ? _resolvedAt[index] : double.nan;

  /// True when the crowd actually interacted with the event: crossed the gate,
  /// collected the pickup, hit the hazard, or fought the squad. Missed
  /// pickups and side-passed patrols stay `false` and remain on the road.
  bool wasEventEngaged(int index) => index < _engaged.length && _engaged[index];

  void _resetEventState() {
    final count = definition.events.length;
    _resolvedAt = List<double>.filled(count, double.nan);
    _engaged = List<bool>.filled(count, false);
  }

  void _resolve(int index, {bool engaged = false}) {
    _resolvedAt[index] = progress;
    _engaged[index] = engaged;
  }

  double get crowdX => _lane * laneWidth;
  LevelEvent? get opponent => _opponent;
  int get encounterIndex => _encounterIndex;
  double get animationTime => _visualElapsed;
  double get combatTime => _combatVisualTime;

  /// Enemies still standing in the current fight (live tick-down).
  int get opponentRemaining =>
      _opponent == null ? 0 : math.max(0, _enemyStart - _killsDone);

  /// Runner/enemy pairs traded so far in the current fight, and in total.
  int get combatKillsDone => _killsDone;
  int get combatKillsTotal => _combatKills;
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

  /// World (backdrop, road, scenery) of the current level: a new world each
  /// level, the same world when a level is retried.
  int get worldIndex => WorldTheme.indexForLevel(level);
  WorldTheme get world => WorldTheme.forLevel(level);

  /// Kept for telemetry logs.
  int get themeIndex => worldIndex;

  bool _disposed = false;

  void _syncListenables() {
    if (_disposed) return;
    if (stateListenable.value != state) stateListenable.value = state;
    if (coinsListenable.value != coins) coinsListenable.value = coins;
    // The HUD only needs ~1/240 resolution; publishing the raw value would
    // notify listeners (and repaint the progress bar) every frame.
    final published = (progress * progressSteps).round() / progressSteps;
    if (progressListenable.value != published) {
      progressListenable.value = published;
    }
    if (levelListenable.value != level) levelListenable.value = level;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    art.images.clearCache();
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
    // Load this level's world and warm up the next one.
    unawaited(art.loadWorld(worldIndex));
    unawaited(art.loadWorld(WorldTheme.indexForLevel(level + 1)));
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
    _resetEventState();
    _resetCombat();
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
    // Leaving mid-fight drops the encounter so nothing resumes half-resolved.
    _opponent = null;
    _combatTimer = 0;
    _combatVisualTime = 0;
    _resetCombat();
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
      _tradeKills(
        _combatTimer <= 0
            ? _combatKills
            : (_combatKills *
                      ((_combatVisualTime - _killStart) / _killSpan).clamp(
                        0.0,
                        1.0,
                      ))
                  .floor(),
      );
      if (crowdCount <= 0 && _combatTimer > .35) {
        // Last runner fell: hold a short beat on the clash, then end.
        _combatTimer = .35;
      }
      if (_combatTimer <= 0) {
        _recordCrowdChange(_crowdAtEngage);
        _opponent = null;
        _combatKills = 0;
        _killsDone = 0;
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
    if (_resolvedAt.length != events.length) _resetEventState();
    final spacing = spacingScale;
    // Every event is reached by the crowd's *leading* row, not its rear: gates,
    // pickups and hazards apply when the front runners touch them, and squads
    // engage the instant the two front edges meet.
    final lead = CrowdFormation.playerLeadDepth(crowdCount, spacing: spacing);
    final scanLimit =
        progress + lead + CrowdFormation.maxEnemyInset(spacing: spacing);
    for (var i = _encounterIndex; i < events.length; i++) {
      if (_opponent != null || state != RunnerState.running) break;
      if (!_resolvedAt[i].isNaN) continue;
      final event = events[i];
      if (event.at > scanLimit) break;

      if (CrowdFormation.isCombat(event.kind)) {
        final contactAt =
            event.at -
            CrowdFormation.contactLead(crowdCount, event, spacing: spacing);
        if (progress < contactAt) continue;
        if (event.kind == LevelEventKind.patrol &&
            !CrowdFormation.patrolOverlaps(
              _lane,
              crowdCount,
              event,
              spacing: spacing,
            )) {
          // Side-by-side pass: the patrol stays engageable (steering into it
          // still triggers a clash) until the crowd's rear clears its back row.
          if (progress >= event.at - CrowdFormation.rearDepth) _resolve(i);
          continue;
        }
        _resolve(i, engaged: true);
        _engage(event);
        break;
      }

      if (progress < event.at - lead) continue;
      final missed =
          event.kind != LevelEventKind.gate &&
          event.lane != null &&
          (event.lane! - _lane).abs() * laneWidth >
              (event.kind == LevelEventKind.hazard
                  ? obstacleHalfWidth *
                            math
                                .cos(_visualElapsed * obstacleAngularVelocity)
                                .abs() +
                        .42
                  : .90);
      _resolve(i, engaged: !missed);
      if (missed) continue;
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
          // Only the runners the obstacle actually sweeps through fall.
          final previous = crowdCount;
          final reach =
              (obstacleHalfWidth *
                      math.cos(_visualElapsed * obstacleAngularVelocity).abs() +
                  .25) /
              laneWidth;
          final loss = CrowdFormation.hazardLoss(
            crowdCount,
            _lane,
            event.lane ?? 0.0,
            reach,
            spacing: spacing,
          );
          crowdCount = math.max(0, crowdCount - math.max(1, loss));
          _recordCrowdChange(previous);
          hazardHitSerial++;
          if (crowdCount == 0) {
            _finish(false);
            return;
          }
          break;
        case LevelEventKind.coins:
          final amount = event.value * (1 + incomeUpgrade);
          coins += amount;
          pickupSerial++;
          lastPickupIndex = i;
          RunnerAudioService.instance.playCoin();
          break;
        case LevelEventKind.diamonds:
          diamonds += event.value;
          pickupSerial++;
          lastPickupIndex = i;
          RunnerAudioService.instance.playCoin();
          break;
        case LevelEventKind.patrol:
        case LevelEventKind.enemy:
        case LevelEventKind.boss:
          break;
      }
    }
    while (_encounterIndex < events.length &&
        !_resolvedAt[_encounterIndex].isNaN) {
      _encounterIndex++;
    }
  }

  void _resetCombat() {
    _combatKills = 0;
    _killsDone = 0;
    _enemyStart = 0;
    _crowdAtEngage = 0;
  }

  /// Advances the fight to [due] traded pairs: one runner and one enemy fall
  /// per pair, so both counters tick down together.
  void _tradeKills(int due) {
    final target = math.min(due, _combatKills);
    if (target <= _killsDone) return;
    final delta = target - _killsDone;
    _killsDone = target;
    crowdCount = math.max(0, crowdCount - delta);
  }

  /// 1-for-1 combat: the crowd and the squad cancel out unit for unit. If
  /// the squad is at least as large as the crowd, the crowd is wiped out.
  void _engage(LevelEvent event) {
    _opponent = event;
    _combatVisualTime = 0;
    _enemyStart = event.value;
    _crowdAtEngage = crowdCount;
    _combatKills = math.min(crowdCount, event.value);
    _killsDone = 0;
    // Closing beat before the first pair clashes, then a steady trade rate
    // (big fights trade faster per pair so they never drag).
    _killStart = .18;
    final perKill = switch (event.kind) {
      LevelEventKind.boss => .055,
      LevelEventKind.patrol => .07,
      _ => .04,
    };
    final maxSpan = event.kind == LevelEventKind.boss ? 3.0 : 2.4;
    _killSpan = (math.sqrt(_combatKills.toDouble()) * perKill * 4).clamp(
      .25,
      maxSpan,
    );
    _combatTimer = _killStart + _killSpan + .32;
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
