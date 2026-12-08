import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/level_postback_service.dart';
import 'audio/runner_audio_service.dart';
import 'characters.dart';
import 'crowd_formation.dart';
import 'levels/guardians.dart';
import 'levels/level_definition.dart';
import 'runner_art.dart';
import 'world_theme.dart';

export 'characters.dart' show CharacterInfo;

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
  Future<void>? _victorySave;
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
  RunnerGraphics graphics = RunnerGraphics.high;

  Future<void> setGraphics(RunnerGraphics quality) async {
    graphics = quality;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('running_master.graphics', quality.name);
    await prefs.setInt('running_master.graphics_version', 1);
  }

  /// Selected Store character id (see [CharacterInfo]).
  String selectedSkin = CharacterInfo.defaultId;

  /// Character ids the player owns (the classic runner always).
  final Set<String> ownedCharacters = {CharacterInfo.defaultId};

  bool owns(String id) => ownedCharacters.contains(id);

  /// Loads character [id]'s sheets in the background; the crowd switches to
  /// it (and Home repaints) once they are ready.
  void _loadCharacterArt(String id) {
    unawaited(
      art
          .loadCharacter(id)
          .then((_) {
            if (!_disposed) ui.refresh();
          })
          .catchError((Object _) {}),
    );
  }

  Future<void> selectSkin(String id) async {
    if (!CharacterInfo.exists(id) || !owns(id)) return;
    selectedSkin = id;
    _loadCharacterArt(id);
    ui.refresh();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('running_master.selected_skin', id);
  }

  /// Unlocks character [id] for its coin price and selects it. Returns false
  /// when it is unknown, already owned or coins are short.
  Future<bool> buyCharacter(String id) async {
    if (!CharacterInfo.exists(id) || owns(id)) return false;
    final price = CharacterInfo.byId(id).price;
    if (coins < price) return false;
    coins -= price;
    ownedCharacters.add(id);
    _syncListenables();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('running_master.coins', coins);
    await prefs.setStringList(
      'running_master.owned_characters',
      ownedCharacters.toList(),
    );
    await selectSkin(id);
    return true;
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

  /// Guardian cues already played this run (roar on approach, fall).
  bool _bossRoared = false;
  bool _bossFallen = false;
  int _finaleCue = 0;
  double _nextFirework = 0;

  /// Castle finale timeline (capture seconds): doors creak open, the crowd
  /// cheers as it files in, the fanfare plays as the flag rises, then
  /// fireworks pop until the victory popup.
  static const List<(double, Sfx)> finaleTimeline = [
    (.14, Sfx.doorOpen),
    (.70, Sfx.crowdCheer),
    (1.15, Sfx.fanfare),
  ];

  void _finaleCues(double step) {
    while (_finaleCue < finaleTimeline.length &&
        _capture >= finaleTimeline[_finaleCue].$1) {
      RunnerAudioService.instance.play(finaleTimeline[_finaleCue].$2);
      _finaleCue++;
    }
    if (_capture >= 1.35 && _capture >= _nextFirework) {
      RunnerAudioService.instance.play(
        Sfx.firework,
        volumeScale: _nextFirework == 0 ? 1 : .7,
      );
      _nextFirework = _capture + .55;
    }
  }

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
  /// collected the pickup, hit the hazard, or fought the squad. Missed gates
  /// and pickups stay `false` and remain on the road.
  bool wasEventEngaged(int index) => index < _engaged.length && _engaged[index];

  void _resetEventState() {
    final count = definition.events.length;
    _resolvedAt = List<double>.filled(count, double.nan);
    _engaged = List<bool>.filled(count, false);
    _gateRight = List<bool?>.filled(count, null);
  }

  List<bool?> _gateRight = const [];

  /// The side the leader took through gate [index] (true = right panel), or
  /// null before the crowd reaches it. The rest of the crowd follows it.
  bool? gateWentRight(int index) =>
      index < _gateRight.length ? _gateRight[index] : null;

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
    level = math
        .max(
          prefs.getInt('running_master.level') ?? 1,
          prefs.getInt('running_master.highest_unlocked') ?? 1,
        )
        .clamp(1, 0x7fffffff);
    if ((prefs.getInt('running_master.graphics_version') ?? 0) < 1) {
      await prefs.setString('running_master.graphics', 'high');
      await prefs.setInt('running_master.graphics_version', 1);
    }
    final graphicsName = prefs.getString('running_master.graphics');
    graphics = RunnerGraphics.values.firstWhere(
      (value) => value.name == graphicsName,
      orElse: () => RunnerGraphics.high,
    );
    final skin = CharacterInfo.migrate(
      prefs.getString('running_master.selected_skin'),
    );
    ownedCharacters
      ..clear()
      ..add(CharacterInfo.defaultId)
      ..addAll(
        (prefs.getStringList('running_master.owned_characters') ?? const [])
            .where(CharacterInfo.exists),
      );
    if (!ownedCharacters.contains(skin)) {
      // Picks migrated from the old Mint / Gold / Violet skins stay owned.
      ownedCharacters.add(skin);
      await prefs.setStringList(
        'running_master.owned_characters',
        ownedCharacters.toList(),
      );
    }
    selectedSkin = skin;
    _loadCharacterArt(skin);
    coins = math.max(0, prefs.getInt('running_master.coins') ?? 0);
    diamonds = math.max(0, prefs.getInt('running_master.diamonds') ?? 0);
    armyUpgrade = math.max(0, prefs.getInt('running_master.army') ?? 0);
    incomeUpgrade = math.max(0, prefs.getInt('running_master.income') ?? 0);
    _definition = LevelGenerator.create(level);
    _syncListenables();
    ui.refresh();
  }

  /// Coins for the next Army (starting crowd) or Income tier.
  int upgradeCost({required bool army}) =>
      50 + (army ? armyUpgrade : incomeUpgrade) * 40;

  Future<bool> buyUpgrade({required bool army}) async {
    final cost = upgradeCost(army: army);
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

  /// The Guardian waiting at the end of the current level.
  GuardianInfo get guardian => Guardians.forLevel(level);

  void startRun({bool autoStart = false}) {
    runSerial++;
    // Load this level's world and Guardian, and warm up the next ones.
    unawaited(art.loadWorld(worldIndex));
    unawaited(art.loadWorld(WorldTheme.indexForLevel(level + 1)));
    unawaited(art.loadGuardian(guardian.atlas));
    unawaited(art.loadGuardian(Guardians.forLevel(level + 1).atlas));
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
    _finaleCue = 0;
    _bossRoared = false;
    _bossFallen = false;
    _nextFirework = 0;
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

  /// Starts the level from its waiting start line (Home "tap to start").
  void beginRun() {
    if (state != RunnerState.ready) return;
    state = RunnerState.running;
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
    if (state == RunnerState.victory) _selectNextLevel();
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

  void _selectNextLevel() {
    level++;
    _definition = LevelGenerator.create(level);
  }

  Future<void> advanceLevel({bool doubleReward = false}) async {
    if (state != RunnerState.victory || _advancing) return;
    _advancing = true;
    try {
      await _victorySave;
      if (state != RunnerState.victory) return;
      if (doubleReward) {
        final prefs = await SharedPreferences.getInstance();
        if (state != RunnerState.victory) return;
        await prefs.setInt('running_master.coins', coins + lastReward);
        coins += lastReward;
      }
      if (state != RunnerState.victory) return;
      _selectNextLevel();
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
      if (crowdCount >= castleCaptureRequirement) _finaleCues(step);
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
    _bossApproachCue();
    _autoSteerToPatrol(step);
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

  /// The Guardian roars once as he comes into view ahead of the crowd.
  void _bossApproachCue() {
    if (_bossRoared) return;
    for (final e in _definition!.events) {
      if (e.kind != LevelEventKind.boss) continue;
      if (progress >= e.at - .12) {
        _bossRoared = true;
        RunnerAudioService.instance.playBossRoar(guardian.id);
      }
      return;
    }
  }

  /// Progress window before a patrol in which the squad is pulled toward it.
  static const double patrolPullWindow = .07;

  /// Eases the squad's lane toward the next enemy patrol as it approaches,
  /// so the leader always runs straight into the fight.
  void _autoSteerToPatrol(double step) {
    final events = _definition!.events;
    if (_resolvedAt.length != events.length) return;
    for (var i = _encounterIndex; i < events.length; i++) {
      final e = events[i];
      if (e.at > progress + patrolPullWindow + .02) return;
      if (!_resolvedAt[i].isNaN || e.kind != LevelEventKind.patrol) continue;
      final ahead = e.at - progress;
      if (ahead < 0) continue;
      final pull = (1 - ahead / (patrolPullWindow + .02)).clamp(0.0, 1.0);
      final k = math.min(1.0, step * (2 + 8 * pull));
      _targetLane += ((e.lane ?? 0.0) - _targetLane) * k;
      return;
    }
  }

  /// How far (in world units, sideways) a coin or diamond can be from the
  /// crowd's centre and still be collected: any runner of the crowd touching
  /// it picks it up, so it grows with the crowd's width.
  static double pickupReach(int crowdCount, {double spacing = 1}) =>
      .90 +
      CrowdFormation.halfWidth(
            CrowdFormation.playerVisualCount(crowdCount),
            spacing: spacing,
          ) *
          laneWidth;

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
        // Every enemy squad is fought: there is no side-by-side pass.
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
                  : pickupReach(crowdCount, spacing: spacing));
      _resolve(i, engaged: !missed);
      if (missed) continue;
      switch (event.kind) {
        case LevelEventKind.gate:
          _gateRight[i] = _lane >= 0;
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
    if (_opponent?.kind == LevelEventKind.boss) {
      RunnerAudioService.instance.playBossHit();
      if (!_bossFallen && _killsDone >= _enemyStart) {
        _bossFallen = true;
        RunnerAudioService.instance.playBossKnockout();
        RunnerAudioService.instance.playBossDefeat(guardian.id);
      }
    }
  }

  /// 1-for-1 combat: the crowd and the squad cancel out unit for unit. If
  /// the squad is at least as large as the crowd, the crowd is wiped out.
  void _engage(LevelEvent event) {
    _opponent = event;
    if (event.kind == LevelEventKind.boss) {
      RunnerAudioService.instance.playBossDrums();
    }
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
      _victorySave = _saveVictory(level + 1, coins, diamonds);
      unawaited(LevelPostbackService.reportVictory(level));
      RunnerAudioService.instance.playCastleCaptured();
      _syncListenables();
      ui.refresh();
      await _victorySave;
    } else {
      state = RunnerState.defeat;
      RunnerAudioService.instance.playDefeat();
      _syncListenables();
      ui.refresh();
    }
  }

  Future<void> _saveVictory(int next, int savedCoins, int savedDiamonds) async {
    final prefs = await SharedPreferences.getInstance();
    final nextPlayable = math.max(
      next,
      prefs.getInt('running_master.highest_unlocked') ?? next,
    );
    await prefs.setInt('running_master.highest_unlocked', nextPlayable);
    await prefs.setInt('running_master.level', nextPlayable);
    await prefs.setInt('running_master.coins', savedCoins);
    await prefs.setInt('running_master.diamonds', savedDiamonds);
  }
}
