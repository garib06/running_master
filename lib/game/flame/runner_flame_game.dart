import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flame/game.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../audio/runner_audio_service.dart';
import '../crowd_formation.dart';
import '../levels/guardians.dart';
import '../levels/level_definition.dart';
import '../perspective_projector.dart';
import '../runner_art.dart';
import '../running_master_game.dart';
import 'atlas_batcher.dart';
import 'baked_labels.dart';
import 'render_cache.dart';

/// 2.5D Flame game renderer driving Running Master gameplay with pooled sprites,
/// `drawAtlas` GPU batching, perspective road shader strips, and layered castles.
class RunnerFlameGame extends FlameGame {
  RunnerFlameGame({required this.logic});

  final RunningMasterGame logic;

  final NightBackdropCache _backdropCache = NightBackdropCache();
  final WorldBackdropPainter _worldBackdrop = WorldBackdropPainter();
  final HorizonMist _mist = HorizonMist();
  final BakedLabels _labelCache = BakedLabels();
  final AtlasBatchFlusher _flusher = AtlasBatchFlusher();
  final DrawQueuePool _drawQueue = DrawQueuePool();
  final Paint _roadPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _shadowPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _fxPaint = Paint()..filterQuality = FilterQuality.medium;

  // Preallocated typed perspective road mesh buffers (25 rows => 50 vertices).
  static const int _roadSlices = 40;
  // Road surface, its two side walls and the ground strips either side all
  // share one mesh helper with preallocated buffers (no per-frame garbage).
  final PerspectiveStrip _roadMesh = PerspectiveStrip(rows: _roadSlices);
  final PerspectiveStrip _wallMesh = PerspectiveStrip(
    rows: _roadSlices,
    strips: 2,
  );
  // Curb and rail on both sides: four narrow strips, one draw call. Being
  // their own geometry (not baked into the road tile) keeps them straight
  // and sharp at any distance.
  final PerspectiveStrip _edgeMesh = PerspectiveStrip(
    rows: _roadSlices,
    strips: 4,
  );
  final Paint _edgePaint = Paint()..filterQuality = FilterQuality.low;
  ui.Image? _cachedEdgeTile;
  final PerspectiveStrip _groundMesh = PerspectiveStrip(
    rows: _roadSlices,
    strips: 2,
  );
  ui.Image? _cachedRoadShaderTile;
  final Paint _groundPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _wallPaint = Paint()..filterQuality = FilterQuality.low;
  ui.Image? _cachedGroundTile;
  ui.Image? _cachedWallTile;

  /// World of the current level (falls back to the last loaded one).
  WorldArt? get _world => logic.art.worldOrFallback(logic.worldIndex);
  ui.ImageShader? _roadShader;
  final Float64List _shaderMatrix = Float64List(16);

  // Pre-sized crowd & VFX state pools (0 per-frame heap churn).
  static const int _maxVisualSlots = CrowdFormation.playerVisualMax + 8;
  final Float64List _slotLane = Float64List(_maxVisualSlots);
  final Float64List _slotDepth = Float64List(_maxVisualSlots);
  final Float64List _slotScale = Float64List(_maxVisualSlots);
  final Float64List _slotSpawnAt = Float64List(_maxVisualSlots);
  // Per-runner heading: previous lane/depth (for velocity), smoothed heading
  // (radians, 0 = away from the camera) and the 0..15 sprite direction.
  final Float64List _slotPrevLane = Float64List(_maxVisualSlots);
  final Float64List _slotPrevDepth = Float64List(_maxVisualSlots);
  final Float64List _slotHeading = Float64List(_maxVisualSlots);

  // Castle capture queue: where each runner stood when the crowd reached the
  // castle, and its place in the line through the door (0 = first in).
  final Int32List _capRank = Int32List(_maxVisualSlots);
  bool _capInit = false;
  double _capStagger = .05;

  /// World position of the castle doorway (progress units).
  static const double _castleWorldAt = 1.035;

  /// Depth just in front of the doorway where runners pass under the arch.
  static const double _doorThreshold = .006;
  final Uint8List _slotDir = Uint8List(_maxVisualSlots);
  // Last drawn clip / frame per runner (tests + telemetry only).
  final List<ArtClip?> _lastClip = List<ArtClip?>.filled(_maxVisualSlots, null);
  final Int32List _lastFrameIndex = Int32List(_maxVisualSlots);
  // 360-degree clips for the current skin, indexed by direction (0..15).
  // Idle/attack sheets exist at even directions only; odd slots point at
  // the nearest even sheet.
  final List<ArtClip?> _runDirClips = List<ArtClip?>.filled(
    CrowdFormation.directions,
    null,
  );
  final List<ArtClip?> _idleDirClips = List<ArtClip?>.filled(
    CrowdFormation.directions,
    null,
  );
  final List<ArtClip?> _attackDirClips = List<ArtClip?>.filled(
    CrowdFormation.directions,
    null,
  );
  String? _dirClipsPrefix;
  // Enemy 360-degree clips and their names (names kept for tests).
  static final List<String> _enemyRunNames = CrowdFormation.clipNames(
    'enemy_',
    'run',
  );
  static final List<String> _enemyIdleNames = CrowdFormation.clipNames(
    'enemy_',
    'idle',
  );
  bool _slotsInitialized = false;
  int _renderedCount = 0;

  static const int _maxExitingPool = 16;
  final List<_ExitingRunner> _exitingPool = List<_ExitingRunner>.generate(
    _maxVisualSlots < _maxExitingPool ? _maxVisualSlots : _maxExitingPool,
    (_) => _ExitingRunner(),
  );

  static const int _maxPopDroplets = 64;
  final List<_PopDroplet> _popDroplets = List<_PopDroplet>.generate(
    _maxPopDroplets,
    (_) => _PopDroplet(),
  );
  final List<_PopWave> _popWaves = List<_PopWave>.generate(
    12,
    (_) => _PopWave(),
  );
  final List<bool> _enemyPopTriggered = List<bool>.filled(64, false);

  // Paint splats left on the road where units fall (track-anchored decals).
  static const int _maxSplats = 96;
  final List<_Splat> _splats = List<_Splat>.generate(
    _maxSplats,
    (_) => _Splat(),
  );
  int _splatCursor = 0;

  // Enemy squad rings (ground decals) collected per frame.
  final List<_RingDecal> _rings = List<_RingDecal>.generate(
    8,
    (_) => _RingDecal(),
  );
  int _ringCursor = 0;
  final Paint _ringFill = Paint()..style = PaintingStyle.fill;
  final Paint _ringEdge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;

  static const int _maxPickupFx = 8;
  final List<_PickupFx> _pickupFx = List<_PickupFx>.generate(
    _maxPickupFx,
    (_) => _PickupFx(),
  );

  final List<_ScreenBadge> _deferredBadges = <_ScreenBadge>[];
  final List<_ShadowStamp> _shadowStamps = List<_ShadowStamp>.generate(
    128,
    (_) => _ShadowStamp(),
  );
  int _shadowCursor = 0;

  void _addShadowStamp(double x, double y, double width, double opacity) {
    if (_shadowCursor >= _shadowStamps.length) {
      _shadowStamps.add(_ShadowStamp());
    }
    _shadowStamps[_shadowCursor++]
      ..x = x
      ..y = y
      ..width = width
      ..opacity = opacity;
  }

  final List<_DustStamp> _dustStamps = List<_DustStamp>.generate(
    32,
    (_) => _DustStamp(),
  );
  int _dustCursor = 0;

  void _addDustStamp(
    Rect src,
    double x,
    double y,
    double scale,
    double opacity,
  ) {
    if (_dustCursor >= _dustStamps.length) {
      _dustStamps.add(_DustStamp());
    }
    _dustStamps[_dustCursor++]
      ..src = src
      ..x = x
      ..y = y
      ..scale = scale
      ..opacity = opacity;
  }

  int _runSerial = -1;
  int _lastLogicalCount = 0;
  int _seenCrowdChange = 0;
  int _lastCoins = 0;
  LevelEvent? _activeCombatEvent;
  double _steeringLean = 0;
  double _lastCrowdX = 0;
  double _effectStart = -10;
  double _joinStart = -10;
  int _joinCount = 0;
  double _damageStart = -10;
  double _fightBlend = 0;
  double _lastDt = 0;

  // Clash anchor shared by the crowd ring, enemy facing, and impact FX.
  double _combatLane = 0;
  double _combatDepth = 0;
  double _squadLane = 0;
  // Front line where the two blobs meet; both sides shrink into it.
  double _clashDepth = 0;
  int _formationCount = 1;
  int _enemyAliveVisual = 0;
  double _bossDownAt = -1;
  double _lastPopSound = -10;
  double _hazardHitAt = -10;

  // Screen juice: decaying micro camera shake + cue serial trackers.
  double _shake = 0;
  double _shakeX = 0;
  double _shakeY = 0;
  int _seenPickupSerial = 0;
  int _seenHazardSerial = 0;
  int _seenGateSerial = 0;
  bool _ready = false;
  int _lastBatchFlushCount = 0;

  int get renderedCount => _renderedCount;
  bool get isReady => _ready;
  int get lastBatchFlushCount => _lastBatchFlushCount;

  /// Depth of the furthest rendered player (the crowd's visual leading edge).
  double get leadingSlotDepth {
    var lead = double.negativeInfinity;
    for (var i = 0; i < _renderedCount; i++) {
      if (_slotDepth[i] > lead) lead = _slotDepth[i];
    }
    return lead;
  }

  /// Lane of rendered runner [i] (tests).
  double slotLane(int i) => _slotLane[i];

  /// Depth of rendered runner [i] (tests).
  double slotDepth(int i) => _slotDepth[i];

  /// Depth of the castle door this frame.
  double get castleDoorDepth => _castleWorldAt - _visualProgress();

  /// Depth of level event [index] from the crowd's front (for tests).
  double eventDepth(int index) =>
      logic.definition.events[index].at - _visualProgress();

  /// Half the castle doorway's width, in lane units.
  double get portalHalfLane => _portalHalfLane;

  /// True once the crowd has lined up for the castle.
  bool get isCastleQueueing => _capInit;

  /// Clash anchor (crowd ring centre) of the current fight.
  double get combatAnchorDepth => _combatDepth;

  /// Current sprite direction (0..15, 0 = away from the camera, 4 = screen
  /// right, 8 = toward the camera, 12 = screen left) of runner [i].
  int directionOf(int i) => _slotDir[i];

  /// Clip and frame runner [i] was last drawn with.
  ArtClip? drawnClipOf(int i) => _lastClip[i];
  int drawnFrameOf(int i) => _lastFrameIndex[i];

  /// Formation position of runner [i] (lane, depth).
  (double, double) slotOf(int i) => (_slotLane[i], _slotDepth[i]);

  /// Clip names the most recent frame drew for enemy units (tests only).
  final List<String> lastEnemyClips = [];

  /// Live pooled effects (pop rings, droplets, exits, pickup FX).
  int get activeEffectCount =>
      _popWaves.where((w) => w.active).length +
      _popDroplets.where((d) => d.active).length +
      _exitingPool.where((e) => e.active).length +
      _pickupFx.where((f) => f.active).length +
      _splats.where((f) => f.active).length;

  static ui.ImageShader _tileShader(
    ui.Image tile,
    Float64List matrix, {
    bool repeatU = false,
  }) {
    matrix.fillRange(0, 16, 0.0);
    matrix[0] = 1.0 / tile.width;
    matrix[5] = 1.0 / tile.height;
    matrix[10] = 1.0;
    matrix[15] = 1.0;
    return ui.ImageShader(
      tile,
      repeatU ? ui.TileMode.repeated : ui.TileMode.clamp,
      ui.TileMode.repeated,
      matrix,
    );
  }

  /// Profiling only: `--dart-define=RUNNER_SKIP=<bits>` skips layers to
  /// attribute raster cost (1 backdrop, 2 ground, 4 walls, 8 road, 16 mist,
  /// 32 scenery, 64 track and crowd, 128 badges). Always 0 in normal builds.
  static const int _skipLayers = int.fromEnvironment('RUNNER_SKIP');
  static bool _skip(int bit) => _skipLayers & bit != 0;

  @override
  // Transparent until the world is ready, so the painted backdrop behind the
  // view shows instead of a flat navy frame; the scene paints its own sky.
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    await logic.art.ready;
    await logic.art.loadWorld(logic.worldIndex);
    _ready = true;
  }

  @override
  void onRemove() {
    _backdropCache.dispose();
    _labelCache.dispose();
    super.onRemove();
  }

  @override
  void update(double dt) {
    super.update(dt);
    _lastDt = dt.clamp(0.0, .05);
    logic.update(dt);
    if (_ready) {
      _stepPresentation(_lastDt);
    }
  }

  /// Depth of the crowd's last row (gates stay up until it has passed).
  double _crowdRearDepth = 0;

  /// Inner edges of a gate panel, in lane units: the panel spans about
  /// 0.02..0.98 on its side, so the crowd keeps clear of both poles.
  static const double _panelInner = .14;
  static const double _panelOuter = .86;

  /// Steers a runner whose target lane is [lane] (at [depth]) into the same
  /// gate panel as the leader while it passes a gate: the crowd narrows to
  /// fit the panel, keeps its shape around the leader, and spreads out again
  /// once through. Before the leader reaches a gate the panel follows the
  /// leader's side; afterwards it is locked to the side the leader took.
  (double, double) _gateFunnel(
    double lane,
    double depth,
    double visualProgress,
    double leaderLane,
    double crowdHalf,
  ) {
    final events = logic.definition.events;
    var out = lane;
    var weight = 0.0;
    for (var k = 0; k < events.length; k++) {
      final e = events[k];
      if (e.kind != LevelEventKind.gate) continue;
      // > 0: the gate is still ahead of this runner.
      final x = (e.at - visualProgress) - depth;
      if (x > .07 || x < -.04) continue;
      final w = x > .025
          ? 1 - (x - .025) / .045
          : x < -.01
          ? 1 - (-.01 - x) / .03
          : 1.0;
      final taken = logic.gateWentRight(k);
      // Ahead of the gate the crowd leans in only as far as the leader has
      // committed to a side; once the leader is through, the side is locked.
      final commit = taken != null
          ? 1.0
          : (leaderLane.abs() / .25).clamp(0.0, 1.0);
      final right = taken ?? (leaderLane >= 0);
      final s = right ? 1.0 : -1.0;
      final center = (leaderLane * s).clamp(_panelInner, _panelOuter);
      final room = (_panelOuter - _panelInner) * .42;
      final squeeze = crowdHalf <= room ? 1.0 : room / crowdHalf;
      final inPanel =
          s *
          (center + (lane - leaderLane) * s * squeeze).clamp(
            _panelInner,
            _panelOuter,
          );
      final pull = w.clamp(0.0, 1.0) * commit;
      out += (inPanel - out) * pull;
      weight = math.max(weight, pull);
    }
    return (out, weight);
  }

  /// Lines the crowd up as the castle comes close: nearest the door first,
  /// in pairs down the middle of the road, so they file through the arch
  /// instead of spreading across (and over) the castle walls.
  void _startCaptureQueue() {
    _capInit = true;
    final n = _renderedCount;
    final order = List<int>.generate(n, (i) => i)
      ..sort((a, b) {
        final byDepth = _slotDepth[b].compareTo(_slotDepth[a]);
        if (byDepth != 0) return byDepth;
        return _slotLane[a].abs().compareTo(_slotLane[b].abs());
      });
    for (var r = 0; r < n; r += 2) {
      // Each pair keeps its left/right order so nobody crosses over.
      final a = order[r];
      final b = r + 1 < n ? order[r + 1] : -1;
      final swap = b >= 0 && _slotLane[b] < _slotLane[a];
      _capRank[a] = swap ? r + 1 : r;
      if (b >= 0) _capRank[b] = swap ? r : r + 1;
    }
    // Everyone is inside by ~2.5 s however big the crowd is.
    _capStagger = math.min(.15, 1.6 / math.max(1, (n + 1) ~/ 2));
  }

  /// Depth gap between pairs in the waiting line.
  static const double _queueGap = .0042;

  /// Space kept between the head of the line and the castle wall.
  static const double _queueMargin = .004;

  /// Target (lane, depth) for runner [i] in the castle line. [t] is the
  /// capture clock (seconds since the crowd reached the castle, 0 while it is
  /// still approaching). Pairs step through the door one after another; the
  /// rest wait in a two-wide line behind them.
  (double, double) _captureTarget(int i, double t, double doorDepth) {
    const begin = .15;
    final rank = _capRank[i];
    final pair = rank ~/ 2;
    final side = rank.isEven ? -1.0 : 1.0;
    final half = _portalHalfLane;
    final entered = t <= begin ? 0.0 : (t - begin) / _capStagger;
    final door = doorDepth - _doorThreshold * .5;
    if (entered > pair) {
      // Through the arch and on into the hall, closing to single file.
      final inside = (entered - pair) * _capStagger;
      final lane = side * half * .34 * math.max(0.0, 1 - inside * 4);
      return (lane, door + inside * .12);
    }
    final ahead = pair - entered;
    final depth = door - _queueMargin - ahead * _queueGap;
    // Close to the door the pair fits inside the arch; further back the line
    // can be a touch wider.
    final width = half * (.34 + math.min(.3, ahead * .02));
    return (side * width, depth);
  }

  /// Half the doorway's width in lane units, measured each frame the castle
  /// is drawn (used to keep the entering line inside the arch).
  double _portalHalfLane = .09;

  /// Capture clock: seconds since the crowd reached the castle.
  double _capClock = 0;

  /// The Guardian drawn this frame: the level's own once its sheet is in
  /// memory, the knight (always loaded) until then.
  GuardianInfo _bossGuardian() {
    final g = logic.guardian;
    return logic.art.isGuardianLoaded(g.atlas) &&
            logic.art.clips.containsKey('${g.prefix}_swell')
        ? g
        : Guardians.knight;
  }

  void _resetForNewRun() {
    _runSerial = logic.runSerial;
    _slotsInitialized = false;
    _capInit = false;
    _slotDir.fillRange(0, _slotDir.length, 0);
    _slotHeading.fillRange(0, _slotHeading.length, 0.0);
    _renderedCount = math.min(logic.crowdCount, _playerVisualCap());
    _activeCombatEvent = null;
    _enemyPopTriggered.fillRange(0, _enemyPopTriggered.length, false);
    for (final ex in _exitingPool) {
      ex.active = false;
    }
    for (final drop in _popDroplets) {
      drop.active = false;
    }
    for (final w in _popWaves) {
      w.active = false;
    }
    for (final fx in _pickupFx) {
      fx.active = false;
    }
    for (final sp in _splats) {
      sp.active = false;
    }
    _enemyAliveVisual = 0;
    _bossDownAt = -1;
    _seenPickupSerial = logic.pickupSerial;
    _seenHazardSerial = logic.hazardHitSerial;
    _seenGateSerial = logic.crowdChangeSerial;
    _shake = 0;
    _shakeX = 0;
    _shakeY = 0;
    _combatLane = 0;
    _combatDepth = 0;
    _squadLane = 0;
    _lastLogicalCount = logic.crowdCount;
    _seenCrowdChange = logic.crowdChangeSerial;
    _lastCoins = logic.coins;
    _lastCrowdX = logic.crowdX;
    _steeringLean = 0;
    _fightBlend = 0;
    _effectStart = -10;
    _joinStart = -10;
    _damageStart = -10;
  }

  int _playerVisualCap() => switch (logic.graphics) {
    RunnerGraphics.low => 80,
    RunnerGraphics.medium => 150,
    RunnerGraphics.automatic || RunnerGraphics.high => 300,
  };

  /// Seconds of the closing beat at fight start: runners keep their run cycle
  /// while sliding from the contact edge into the surrounding combat rings.
  static const double _engageBeat = .18;

  void _stepPresentation(double dt) {
    if (_runSerial != logic.runSerial || logic.state == RunnerState.home) {
      _resetForNewRun();
    }
    final opponent = logic.opponent;
    if (!identical(_activeCombatEvent, opponent)) {
      _activeCombatEvent = opponent;
      _enemyPopTriggered.fillRange(0, _enemyPopTriggered.length, false);
      if (opponent != null) {
        _squadLane = opponent.lane ?? 0.0;
        // Both blobs meet on the line where the simulation made contact.
        _clashDepth = logic.crowdLeadDepth;
        _enemyAliveVisual = CrowdFormation.enemyVisualCount(opponent);
        _bossDownAt = -1;
      }
    }

    final clock = logic.animationTime;
    final fighting = opponent != null;
    final targetFight = fighting ? 1.0 : 0.0;
    _fightBlend += (targetFight - _fightBlend) * (1 - math.exp(-5.5 * dt));

    final currentX = logic.crowdX;
    final targetLean = dt > 0
        ? ((currentX - _lastCrowdX) / dt * .026).clamp(-.18, .18)
        : 0.0;
    _steeringLean += (targetLean - _steeringLean) * (1 - math.exp(-11 * dt));
    _lastCrowdX = currentX;

    if (logic.coins > _lastCoins || logic.gateEffect > .30) {
      _effectStart = clock;
    }
    if (_seenCrowdChange != logic.crowdChangeSerial) {
      _seenCrowdChange = logic.crowdChangeSerial;
      if (logic.crowdChangeDelta > 0) {
        _joinStart = logic.crowdChangeTime;
        _joinCount = math.min(6, logic.crowdChangeDelta);
      }
    }

    final visualProgress = _visualProgress();
    _consumeJuiceCues(visualProgress);

    final finish = logic.captureTime;
    final opening = ((finish - .55) / 1.75).clamp(0.0, 1.0);
    final baseLane =
        (logic.crowdX / RunningMasterGame.laneWidth) * (1 - opening);

    // The crowd is laid out backward from its leading row, which is exactly
    // the edge the simulation uses for contact timing.
    final isBossFight = opponent?.kind == LevelEventKind.boss;
    // In a squad fight the crowd's front holds the clash line while the blob
    // shrinks back from it; it re-forms behind the line once the fight ends.
    final leadDepth = opponent != null && !isBossFight
        ? _clashDepth
        : logic.crowdLeadDepth + opening * .078;

    final isPatrolCombat = opponent?.kind == LevelEventKind.patrol;
    // Runners carried forward by the run (drives their 360-degree heading).
    final moving =
        opponent == null &&
        ((logic.state == RunnerState.running && logic.progress < 1) ||
            (finish > .2 && finish < 2.9));
    final isBossCombat = opponent?.kind == LevelEventKind.boss;
    if (opponent != null) {
      final back = opponent.at - visualProgress;
      if (!isPatrolCombat) {
        // Main squads / Guardian shuffle toward the crowd's lane once engaged.
        final target = baseLane.clamp(-.32, .32);
        _squadLane += (target - _squadLane) * (1 - math.exp(-3.5 * dt));
      }
      _combatLane = isPatrolCombat ? (opponent.lane ?? 0.0) : _squadLane;
      _combatDepth = isBossCombat
          ? back
          : _clashDepth + CrowdFormation.contactGap;
      _stepCombatCasualties(opponent, clock);
    }

    final liveCount = math.min(logic.crowdCount, _playerVisualCap());
    final oldCount = _renderedCount;
    // Lower quality tiers draw fewer runners spread over the full-size
    // formation, so crowd shape and depth (and contact) match every tier.
    final formationCount = math.max(
      liveCount,
      CrowdFormation.playerVisualCount(logic.crowdCount),
    );
    _formationCount = math.max(1, formationCount);
    int slotOf(int i, int rendered) => rendered >= formationCount
        ? i
        : (i * formationCount / math.max(1, rendered)).floor();

    // Slot 0 is the leader: it runs at the front centre on the steered lane
    // and the rest of the crowd packs in behind it, trailing its lane.
    final followers = math.max(1, formationCount - 1);
    (double, double) slotTarget(int i, int rendered, double leaderLane) {
      if (rendered <= 1 || (fighting && isBossFight)) {
        return _formation(
          slotOf(i, rendered),
          formationCount,
          baseLane,
          leadDepth,
          reverseRows: true,
        );
      }
      if (i == 0) {
        return (
          CrowdFormation.clampCenterLane(
            baseLane,
            1,
            spacing: logic.spacingScale,
          ),
          // In a clash the leader holds the line with the front row.
          leadDepth + (fighting ? 0 : leaderGap),
        );
      }
      final others = rendered - 1;
      final slot = others >= followers
          ? i - 1
          : ((i - 1) * followers / others).floor();
      return _formation(
        slot,
        followers,
        leaderLane,
        leadDepth,
        reverseRows: true,
      );
    }

    if (!_slotsInitialized) {
      _slotsInitialized = true;
      _renderedCount = liveCount;
      for (var i = 0; i < liveCount; i++) {
        final (fl, fd) = slotTarget(
          i,
          liveCount,
          i == 0 ? baseLane : _slotLane[0],
        );
        _slotLane[i] = fl;
        _slotPrevLane[i] = fl;
        _slotDepth[i] = fd;
        _slotPrevDepth[i] = fd;
        _slotScale[i] = 1.0;
        _slotSpawnAt[i] = -10.0;
        _slotDir[i] = 0;
        _slotHeading[i] = 0;
      }
    } else if (liveCount != oldCount) {
      if (liveCount > oldCount) {
        for (var i = oldCount; i < liveCount; i++) {
          final (fl, fd) = slotTarget(
            i,
            liveCount,
            i == 0 ? baseLane : _slotLane[0],
          );
          _slotLane[i] = fl + (fl >= baseLane ? .14 : -.14);
          // Joiners won at a gate come out of the leader's panel.
          final (gl, gw) = _gateFunnel(
            _slotLane[i],
            fd - .015,
            visualProgress,
            baseLane,
            CrowdFormation.laneRadius(liveCount, spacing: logic.spacingScale),
          );
          _slotLane[i] = gl;
          if (gw > 0) _slotSpawnAt[i] = clock;
          _slotPrevLane[i] = _slotLane[i];
          // New joiners sprint in from the flank, angled toward the crowd.
          _slotHeading[i] = fl >= baseLane ? -1.0 : 1.0;
          _slotDir[i] = CrowdFormation.directionOf(_slotHeading[i]);
          _slotDepth[i] = fd - .015;
          _slotPrevDepth[i] = _slotDepth[i];
          _slotScale[i] = .05;
          _slotSpawnAt[i] = clock + math.min(.38, (i - oldCount) * .014);
        }
      } else if (fighting && !isBossFight) {
        // Squad clash: fallen runners burst into paint on the clash line.
        final splat = _playerSplatColor();
        final losses = math.min(24, oldCount - liveCount);
        for (var k = 0; k < losses; k++) {
          final idx = liveCount + k;
          final lane = (_combatLane + (_slotLane[idx] - _combatLane) * .6)
              .clamp(-.9, .9);
          _spawnSplat(lane, _clashDepth - .004, splat, idx);
          if (k < 3) _spawnPopBurst(lane, _clashDepth - .004, false);
        }
        _popSound(clock);
      } else {
        final departures = math.min(_maxExitingPool, oldCount - liveCount);
        // Runners swept by an obstacle leave paint; gate losses just vanish.
        final hazardHit = clock - _hazardHitAt < .1;
        for (var k = 0; k < departures; k++) {
          final idx = liveCount + k;
          if (hazardHit) {
            _spawnSplat(
              _slotLane[idx],
              _slotDepth[idx],
              _playerSplatColor(),
              idx,
            );
          }
          _spawnExitRunner(_slotLane[idx], _slotDepth[idx], idx);
        }
      }
      _renderedCount = liveCount;
    }

    final logicalLoss = _lastLogicalCount - logic.crowdCount;
    if (logicalLoss > 0 && !fighting) {
      _damageStart = clock;
      final rearDepth =
          leadDepth -
          2 *
              CrowdFormation.depthRadius(
                formationCount,
                spacing: logic.spacingScale,
              );
      final alreadySpawned = oldCount > liveCount ? (oldCount - liveCount) : 0;
      final extraExits = math.min(4, logicalLoss) - alreadySpawned;
      for (var i = 0; i < extraExits; i++) {
        final side = i.isEven ? -1.0 : 1.0;
        _spawnExitRunner(
          baseLane + side * (.22 + i * .10),
          rearDepth - .008,
          i + _lastLogicalCount,
        );
      }
    }
    _lastCoins = logic.coins;
    _lastLogicalCount = logic.crowdCount;

    final hasLeader = _hasLeader(fighting && isBossFight);
    final doorDepth = _castleWorldAt - visualProgress;
    var crowdFront = -1.0;
    for (var i = 0; i < _renderedCount; i++) {
      crowdFront = math.max(crowdFront, _slotDepth[i]);
    }
    // The line forms before the crowd reaches the castle, so nobody ever
    // stands deeper than the wall (where they would be drawn over it).
    final capturing =
        opponent == null &&
        logic.crowdCount >= RunningMasterGame.castleCaptureRequirement &&
        (finish > 0 || _capInit || doorDepth < crowdFront + .09);
    if (capturing && !_capInit) {
      _startCaptureQueue();
      _capClock = 0;
    }
    if (capturing && finish > 0) _capClock += dt;
    final crowdHalf = CrowdFormation.laneRadius(
      _formationCount,
      spacing: logic.spacingScale,
    );
    var rear = double.infinity;
    for (var i = 0; i < _renderedCount; i++) {
      rear = math.min(rear, _slotDepth[i]);
    }
    _crowdRearDepth = rear.isFinite ? rear : 0;
    for (var i = 0; i < _renderedCount; i++) {
      late final double tl;
      late final double td;
      var funnel = 0.0;
      if (capturing) {
        final (ql, qd) = _captureTarget(i, _capClock, doorDepth);
        tl = ql;
        td = qd;
      } else if (fighting && isBossFight) {
        final (sl, sd) = _surroundFormation(
          i,
          _renderedCount,
          _combatLane,
          _combatDepth,
          logic.combatTime,
          boss: isBossCombat,
          patrol: isPatrolCombat,
        );
        tl = sl;
        td = sd;
      } else {
        final (fl, fd) = slotTarget(i, _renderedCount, _slotLane[0]);
        // Squad clashes right behind a gate still keep to the panel.
        final (gl, gw) = _gateFunnel(
          fl,
          _slotDepth[i],
          visualProgress,
          baseLane,
          crowdHalf,
        );
        tl = gl;
        funnel = gw;
        td = fd;
      }
      // Free movement: every runner wanders around its spot on its own
      // rhythm and follows the crowd at its own pace, so the blob flows
      // instead of sliding as one rigid block.
      final h1 = (i * .6180339887 + .11) % 1.0;
      final h2 = (i * .7548776662 + .43) % 1.0;
      final h3 = (i * .5698402910 + .77) % 1.0;
      final wanderScale = (hasLeader && i == 0) || capturing
          ? 0.0
          : (fighting ? .4 : 1.0) * (1 - funnel);
      final wl =
          .024 * wanderScale * math.sin(clock * (1.0 + .9 * h1) + 6.2832 * h2);
      final wd =
          .0035 * wanderScale * math.sin(clock * (.8 + .7 * h3) + 6.2832 * h1);
      final rate = capturing
          ? 10.0
          : hasLeader && i == 0
          ? 16.0
          : (fighting ? 15.5 : 5.5 + 7.0 * h3 + 9.0 * funnel);
      final follow = dt <= 0
          ? 1.0
          : (1.0 - math.exp(-(rate * dt))).clamp(0.0, 1.0);
      _slotLane[i] += ((tl + wl).clamp(-.95, .95) - _slotLane[i]) * follow;
      _slotDepth[i] += (td + wd - _slotDepth[i]) * follow;
      if (dt > 0) {
        // Each runner faces the way it actually moves: the run itself carries
        // it into the screen, and its own sideways/depth motion (steering,
        // reshuffles, joiners, circling the Guardian) turns it through any of
        // the 16 headings. Standing runners keep their last heading.
        final vLane = (_slotLane[i] - _slotPrevLane[i]) / dt;
        final vDepth =
            (_slotDepth[i] - _slotPrevDepth[i]) /
            dt /
            CrowdFormation.depthPerLane;
        final forward = (moving || (fighting && !isBossFight))
            ? CrowdFormation.runForward
            : 0.0;
        final vz = forward + vDepth.clamp(-3.0, 3.0);
        final vx = vLane.clamp(-3.0, 3.0);
        double? target;
        if (fighting && isBossFight) {
          // Circle in and face the Guardian.
          target = CrowdFormation.heading(
            _combatLane - _slotLane[i],
            (_combatDepth - _slotDepth[i]) / .045,
          );
        } else if (vx * vx + vz * vz > .04) {
          target = CrowdFormation.heading(vx, vz);
        } else if (!moving) {
          target = 0;
        }
        if (target != null) {
          final turn = 1.0 - math.exp(-(fighting ? 14.0 : 10.0) * dt);
          _slotHeading[i] +=
              CrowdFormation.angleDelta(_slotHeading[i], target) * turn;
        }
        _slotDir[i] = CrowdFormation.chooseDirection(
          _slotDir[i],
          _slotHeading[i],
        );
      }
      _slotPrevLane[i] = _slotLane[i];
      _slotPrevDepth[i] = _slotDepth[i];

      final spawnAt = _slotSpawnAt[i];
      if (spawnAt > -1.0) {
        final spawnAge = clock - spawnAt;
        if (spawnAge < 0) {
          _slotScale[i] = 0;
        } else if (spawnAge < .26) {
          _slotScale[i] = _easeOutBack(spawnAge / .26);
        } else {
          _slotScale[i] = 1.0;
          _slotSpawnAt[i] = -10.0;
        }
      } else {
        _slotScale[i] = 1.0;
      }
    }

    for (var k = 0; k < _exitingPool.length; k++) {
      final ex = _exitingPool[k];
      if (!ex.active) continue;
      ex.age += dt;
      if (ex.age >= ex.duration) {
        ex.active = false;
      }
    }
    for (var f = 0; f < _popDroplets.length; f++) {
      final drop = _popDroplets[f];
      if (!drop.active) continue;
      drop.age += dt;
      if (drop.age >= drop.duration) {
        drop.active = false;
      }
    }
    for (var w = 0; w < _popWaves.length; w++) {
      final wave = _popWaves[w];
      if (!wave.active) continue;
      wave.age += dt;
      if (wave.age >= wave.duration) {
        wave.active = false;
      }
    }
    for (final fx in _pickupFx) {
      if (!fx.active) continue;
      fx.age += dt;
      if (fx.age >= fx.duration) fx.active = false;
    }

    // Decaying micro camera shake (deterministic per clock, no randomness).
    _shake *= math.exp(-10 * dt);
    if (_shake < .05) _shake = 0;
    _shakeX = _shake * math.sin(clock * 83.0);
    _shakeY = _shake * math.cos(clock * 71.0) * .6;
  }

  void _consumeJuiceCues(double visualProgress) {
    if (_seenPickupSerial != logic.pickupSerial) {
      _seenPickupSerial = logic.pickupSerial;
      final idx = logic.lastPickupIndex;
      final events = logic.definition.events;
      if (idx >= 0 && idx < events.length) {
        final event = events[idx];
        _spawnPickupFx(
          event.lane ?? 0.0,
          event.at,
          event.kind == LevelEventKind.diamonds,
        );
      }
    }
    if (_seenHazardSerial != logic.hazardHitSerial) {
      _seenHazardSerial = logic.hazardHitSerial;
      _hazardHitAt = logic.animationTime;
      _kick(5.0);
      _haptic(HapticFeedback.lightImpact);
    }
    if (_seenGateSerial != logic.crowdChangeSerial) {
      _seenGateSerial = logic.crowdChangeSerial;
      if (logic.gateEffect > 0 && logic.lastGateDelta > 0) {
        _kick(2.2);
        _haptic(HapticFeedback.selectionClick);
      } else if (logic.gateEffect > 0 && logic.lastGateDelta < 0) {
        _kick(3.4);
      }
    }
  }

  void _kick(double amplitude) {
    _shake = math.max(_shake, amplitude);
  }

  static void _haptic(Future<void> Function() feedback) {
    if (!RunnerAudioService.instance.vibrationEnabled) return;
    try {
      unawaited(feedback().catchError((Object _) {}));
    } catch (_) {}
  }

  void _spawnPickupFx(double lane, double at, bool diamond) {
    _PickupFx? slot;
    for (final fx in _pickupFx) {
      if (!fx.active) {
        slot = fx;
        break;
      }
    }
    slot ??= _pickupFx.reduce((a, b) => a.age >= b.age ? a : b);
    slot
      ..active = true
      ..lane = lane
      ..at = at
      ..age = 0
      ..duration = .62
      ..diamond = diamond;
  }

  double _visualProgress() {
    final len = logic.trackLength;
    if (len <= 1e-4) return logic.progress;
    return (logic.distance / len).clamp(0.0, 1.0);
  }

  void _spawnExitRunner(double lane, double depth, int seed) {
    _ExitingRunner? slot;
    for (final candidate in _exitingPool) {
      if (!candidate.active) {
        slot = candidate;
        break;
      }
    }
    slot ??= _exitingPool[seed % _exitingPool.length];
    slot
      ..active = true
      ..lane = lane
      ..depth = depth
      ..vLane = (seed.isEven ? -1.0 : 1.0) * (.45 + (seed % 3) * .20)
      ..vDepth = -.025 - (seed % 4) * .01
      ..age = 0
      ..duration = .42
      ..seed = seed;
  }

  Color _playerSplatColor() =>
      Color(0xff000000 | CharacterInfo.byId(logic.selectedSkin).color);

  static const Color _enemySplatColor = Color(0xffeb2843);

  void _addRing(
    double lane,
    double centerDepth,
    double laneRadius,
    double depthRadius,
    double alpha, {
    bool gold = false,
  }) {
    if (_ringCursor >= _rings.length) return;
    _rings[_ringCursor++]
      ..gold = gold
      ..lane = lane
      ..centerDepth = centerDepth
      ..laneRadius = laneRadius
      ..depthRadius = depthRadius
      ..alpha = alpha;
  }

  /// Leaves a paint splat on the road at [lane]/[depth]; it stays anchored to
  /// the track (scrolls past with the road) until its slot is reused.
  void _spawnSplat(double lane, double depth, Color color, int seed) {
    final sp = _splats[_splatCursor];
    _splatCursor = (_splatCursor + 1) % _splats.length;
    final jitter = ((seed * .618034) % 1.0) - .5;
    sp
      ..active = true
      ..lane = (lane + jitter * .05).clamp(-.95, .95)
      ..trackAt = _visualProgress() + depth + jitter * .014
      ..color = color
      ..size = .78 + ((seed * .3819) % 1.0) * .5
      ..rotation = seed * 1.7
      ..variant = seed % 3
      ..age = 0;
  }

  void _popSound(double clock) {
    if (clock - _lastPopSound < .07) return;
    _lastPopSound = clock;
    RunnerAudioService.instance.playBalloonPop();
  }

  /// Squad fights: enemies fall in step with the logic's live tick-down, each
  /// one bursting into paint on the clash line.
  void _stepCombatCasualties(LevelEvent opponent, double clock) {
    if (opponent.kind == LevelEventKind.boss) {
      if (logic.opponentRemaining == 0 && _bossDownAt < 0) {
        _bossDownAt = logic.combatTime;
      }
      return;
    }
    final vis = CrowdFormation.enemyVisualCount(opponent);
    final alive = (logic.opponentRemaining * vis / math.max(1, opponent.value))
        .ceil();
    if (alive >= _enemyAliveVisual) return;
    final lost = _enemyAliveVisual - alive;
    _enemyAliveVisual = alive;
    final halfW = CrowdFormation.laneRadius(vis, spacing: logic.spacingScale);
    for (var k = 0; k < lost; k++) {
      final seed = alive + k + 31;
      final lane =
          (_combatLane + (((seed * .7548) % 1.0) - .5) * 2 * halfW * .8).clamp(
            -.9,
            .9,
          );
      _spawnSplat(lane, _clashDepth + .006, _enemySplatColor, seed);
      if (k < 3) _spawnPopBurst(lane, _clashDepth + .004, false);
    }
    _kick(.8);
    _popSound(clock);
  }

  void _spawnPopBurst(double lane, double depth, bool boss) {
    // Expand shockwave ring
    for (final wave in _popWaves) {
      if (!wave.active) {
        wave
          ..active = true
          ..lane = lane
          ..depth = depth
          ..age = 0
          ..duration = boss ? .44 : .32
          ..boss = boss;
        break;
      }
    }
    final count = boss ? 16 : 8;
    var spawned = 0;
    for (var i = 0; i < _popDroplets.length && spawned < count; i++) {
      final drop = _popDroplets[i];
      if (drop.active) continue;
      final angle = (spawned / count) * math.pi * 2 + lane * 2.1;
      final speed = (boss ? 1.8 : 1.2) + (spawned % 4) * .25;
      drop
        ..active = true
        ..lane = lane
        ..depth = depth
        ..vLane = math.cos(angle) * speed
        ..vy = 1.45 + (spawned % 3) * .55
        ..vDepth = math.sin(angle) * speed * .025
        ..age = 0
        ..duration = boss ? .58 : .42
        ..boss = boss
        ..confetti = spawned.isOdd;
      spawned++;
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (!_ready || size.x <= 0 || size.y <= 0) return;
    lastEnemyClips.clear();

    final viewport = Size(size.x, size.y);
    final visualProgress = _visualProgress();
    final finish = logic.captureTime;
    final opening = ((finish - .55) / 1.75).clamp(0.0, 1.0);
    final camEase = _easeOutCubic(opening);

    // Smoothstepped blends keep the upward-pitched camera gliding between
    // steady run, combat focus, and castle arrival without visible pops.
    final fight = _smoothstep(_fightBlend);
    final horizonFrac =
        PerspectiveProjector.defaultHorizonFraction -
        camEase * .016 +
        fight * .010;
    final crossingFrac =
        PerspectiveProjector.defaultCrossingFraction +
        camEase * .020 -
        fight * .022;
    final focal = PerspectiveProjector.focalDepth * (1.0 + fight * .10);
    final projector = PerspectiveProjector(
      viewport,
      Offset.zero & viewport,
      depthStrength: focal,
      horizonFraction: horizonFrac,
      crossingFraction: crossingFrac,
    );

    // 1. Cached sky, stars, moon, horizon clouds & treeline, locked to the
    // projector's horizon so the road vanishes exactly into the forest line.
    final world = _world;
    if (_skip(1)) {
      // profiling: backdrop skipped
    } else if (world != null) {
      // The ground mesh covers everything from its far row down.
      final groundTop =
          projector.horizon +
          (projector.crossing - projector.horizon) *
              projector.rawScale(PerspectiveProjector.roadFar);
      _worldBackdrop.paint(
        canvas,
        viewport,
        world,
        projector.horizon,
        bottom: _skip(2) ? null : groundTop + 8,
      );
    } else {
      _backdropCache.paint(
        canvas,
        viewport,
        logic.themeIndex,
        horizonY: projector.horizon,
      );
    }

    final shaking = _shake > 0;
    if (shaking) {
      canvas.save();
      canvas.translate(_shakeX, _shakeY);
    }

    // 2. Seamless GPU-tiled perspective purple-gold runway (`drawVertices`).
    final castleDepth = _castleWorldAt - visualProgress;
    _drawPerspectiveRoad(canvas, projector, visualProgress, castleDepth);
    if (!_skip(16)) {
      _mist.paint(canvas, viewport, projector.horizon, tint: world?.info.mist);
    }

    // 3. Collect roadside props first so all trees/lanterns/bushes submit as one GPU batch.
    _flusher.resetFrameCounters();
    _drawQueue.beginFrame();
    _deferredBadges.clear();
    _shadowCursor = 0;

    if (!_skip(32)) _collectRoadsideScenery(projector, visualProgress);
    _drawQueue.sortBackToFront();
    _flushQueue(canvas);

    // 4. Collect track entities, enemies, and player crowd cleanly back-to-front.
    _drawQueue.beginFrame();
    _dustCursor = 0;
    _ringCursor = 0;
    if (!_skip(64)) {
      _collectTrackEvents(projector, visualProgress);
      _collectCrowd(projector, finish, opening);
    }

    // 5. Flat ground shadows & heel dust drawn cleanly in single batches above road.
    _drawGroundDecals(canvas, projector, visualProgress);
    _drawGroundShadows(canvas);
    _drawGroundDust(canvas);

    // 6. Castle doorway architecture + surviving runners entering inside archway.
    if (castleDepth <= _castleRevealDepth) {
      _drawCastleWithPortal(canvas, projector, castleDepth, finish, opening);
    }

    // 7. Back-to-front depth-sorted drawAtlas queue + inline gate labels.
    _drawQueue.sortBackToFront();
    _flushQueue(canvas);
    _lastBatchFlushCount = _flusher.batchFlushCount;

    // 7. World-space glossy player/enemy count badges cleanly above sprites.
    // While fighting they sit side by side ("72  vs  GUARDIAN 33") so the
    // crowd badge never covers the enemy; otherwise overlaps are split.
    _layoutBadges(viewport);
    for (var i = 0; i < (_skip(128) ? 0 : _deferredBadges.length); i++) {
      final b = _deferredBadges[i];
      _labelCache.drawBadge(
        canvas,
        viewport,
        text: b.text,
        rawPoint: b.point,
        fontSize: b.fontSize,
        enemy: b.enemy,
        pulse: b.pulse,
        celebrate: b.celebrate,
      );
    }
    if (shaking) canvas.restore();
  }

  static double _badgeWidth(_ScreenBadge b) =>
      b.text.length * b.fontSize * .62 + 28;

  void _layoutBadges(Size viewport) {
    if (_deferredBadges.length < 2) return;
    final enemyIdx = _deferredBadges.indexWhere(
      (b) => b.enemy && !b.text.startsWith('-'),
    );
    final playerIdx = _deferredBadges.indexWhere(
      (b) => !b.enemy && !b.text.startsWith('+') && !b.text.startsWith('-'),
    );
    if (enemyIdx < 0 || playerIdx < 0) return;
    final eb = _deferredBadges[enemyIdx];
    final pb = _deferredBadges[playerIdx];
    final dx = pb.point.dx - eb.point.dx;
    final dy = pb.point.dy - eb.point.dy;

    if (logic.opponent != null) {
      final ew = _badgeWidth(eb);
      final pw = _badgeWidth(pb);
      final mid = (pb.point.dx + eb.point.dx) / 2;
      final y = math.min(pb.point.dy, eb.point.dy);
      final half = (ew + pw) / 2 + 12;
      // Player badge left of centre, enemy badge right, sharing one row.
      var px = mid - half / 2 - (ew - pw) / 4;
      var ex = px + half;
      final shift =
          math.max(0.0, ex + ew / 2 - (viewport.width - 8)) -
          math.max(0.0, 8 - (px - pw / 2));
      px -= shift;
      ex -= shift;
      _deferredBadges[enemyIdx] = eb.copyWith(point: Offset(ex, y));
      _deferredBadges[playerIdx] = pb.copyWith(point: Offset(px, y));
      return;
    }

    if (dx.abs() < 72 && dy.abs() < 46) {
      // Split the overlap: enemy (further away) rises, player sinks.
      final push = (46 - dy) / 2;
      _deferredBadges[enemyIdx] = eb.copyWith(
        point: eb.point.translate(0, -push),
      );
      _deferredBadges[playerIdx] = pb.copyWith(
        point: pb.point.translate(0, push),
      );
    }
  }

  /// Road edge layout as fractions of the half-width: curb from the outer
  /// edge in to [_curbInner], rail from there to [_railInner].
  static const double _curbInner = .90;
  static const double _railInner = .80;

  /// Edge texture u: curb is 0..0.5, rail 0.5..1 (half-texel insets keep
  /// bilinear sampling from bleeding across the split).
  static const double _uOut = .5 / 128;
  static const double _uMidL = .5 - .5 / 128;
  static const double _uMidR = .5 + .5 / 128;
  static const double _uIn = 1 - .5 / 128;

  /// Castle facade becomes visible (fading in) from this depth onward.
  static const double _castleRevealDepth = .78;
  static const double _sceneryFar = .56;

  /// How far roadside scenery reaches, by graphics quality (fewer, closer
  /// props on weak GPUs; the fade keeps the far edge soft either way).
  double get _sceneryReach => switch (logic.graphics) {
    RunnerGraphics.low => .40,
    RunnerGraphics.medium => .48,
    RunnerGraphics.automatic || RunnerGraphics.high => _sceneryFar,
  };

  void _drawPerspectiveRoad(
    Canvas canvas,
    PerspectiveProjector projector,
    double visualProgress,
    double castleDepth,
  ) {
    final art = logic.art;
    final world = _world;
    final tile = world?.road ?? art.roadTile;
    if (!identical(_cachedRoadShaderTile, tile)) {
      _cachedRoadShaderTile = tile;
      _roadShader = _tileShader(tile, _shaderMatrix);
      _roadPaint.shader = _roadShader;
    }

    final viewportW = projector.viewport.width;
    final cx = viewportW / 2;
    // Far edge runs on into the horizon mist (or stops at the castle steps).
    final farClamp = math.min(
      PerspectiveProjector.roadFar,
      math.max(.04, castleDepth + .015),
    );
    // Near edge always lands below the viewport bottom on every aspect ratio
    // and camera blend, so no bottom border can ever be exposed.
    final nearClamp = math.min(-.055, projector.depthBelowBottom(overscan: 28));
    final pNear = projector.rawScale(nearClamp);
    final pFar = projector.rawScale(farClamp);
    final pHorizon = projector.rawScale(PerspectiveProjector.roadFar);
    final trackScrollTiles = logic.distance * .22;
    final halfFraction = PerspectiveProjector.roadHalfWidthFraction;
    // Road side walls: the road is a raised track whose side face shows.
    final wallOut = viewportW * .022;
    final wallDrop = viewportW * .085;
    final vScale = logic.trackLength * .22;

    for (var row = 0; row <= _roadSlices; row++) {
      // Rows uniform in screen space (perspective scale) keep each affine
      // slice's texture warp tiny near the camera, where it is visible.
      final p = pNear + (pFar - pNear) * (row / _roadSlices);
      final depth = projector.depthStrength / p - projector.depthStrength;
      final y =
          projector.horizon + (projector.crossing - projector.horizon) * p;
      final hw = viewportW * halfFraction * p;
      final v = trackScrollTiles + depth * vScale;
      if (world != null) {
        // Surface between the rails; curb and rail strips outside it.
        final rail = hw * _railInner;
        final curb = hw * _curbInner;
        _roadMesh.setRow(0, row, cx - rail, y, cx + rail, y, 0, 1, v);
        _edgeMesh.setRow(0, row, cx - hw, y, cx - curb, y, _uOut, _uMidL, v);
        _edgeMesh.setRow(1, row, cx - curb, y, cx - rail, y, _uMidR, _uIn, v);
        _edgeMesh.setRow(2, row, cx + rail, y, cx + curb, y, _uIn, _uMidR, v);
        _edgeMesh.setRow(3, row, cx + curb, y, cx + hw, y, _uMidL, _uOut, v);
      } else {
        _roadMesh.setRow(0, row, cx - hw, y, cx + hw, y, 0, 1, v);
      }
      final out = wallOut * p;
      final drop = y + wallDrop * p;
      _wallMesh.setRow(0, row, cx - hw, y, cx - hw - out, drop, 0, 1, v);
      _wallMesh.setRow(1, row, cx + hw, y, cx + hw + out, drop, 0, 1, v);
    }

    if (world != null && !_skip(2)) {
      // Ground beside the road only (two strips, screen edge to the wall's
      // outer edge): nothing is drawn under the road. Past the road's far
      // end (castle steps) the strips meet in the middle. One tile spans
      // half the road width, so the land scrolls with the road surface.
      if (!identical(_cachedGroundTile, world.ground)) {
        _cachedGroundTile = world.ground;
        _groundPaint.shader = _tileShader(
          world.ground,
          Float64List(16),
          repeatU: true,
        );
      }
      // Rows 0..split run up to the road's far end, the rest from there to
      // the horizon, so the inner edge snaps shut exactly on a row (a row
      // straddling the road end would leave an uncovered black wedge).
      const n = _roadSlices;
      final split = pFar <= pHorizon
          ? n
          : (n * (pFar - pNear) / (pHorizon - pNear)).round().clamp(1, n - 2);
      for (var row = 0; row <= n; row++) {
        final beyond = row > split;
        final p = beyond
            ? pFar + (pHorizon - pFar) * ((row - split - 1) / (n - split - 1))
            : pNear + (pFar - pNear) * (row / split);
        final depth = projector.depthStrength / p - projector.depthStrength;
        final y =
            projector.horizon + (projector.crossing - projector.horizon) * p;
        final hw = viewportW * halfFraction * p;
        final v = (trackScrollTiles + depth * vScale) * 2.0;
        // Inner edge hugs the wall (with a little overlap under it).
        final inner = beyond ? 0.0 : hw + wallOut * p * .5;
        final uEdge = cx / hw;
        final uInner = inner / hw;
        _groundMesh.setRow(0, row, 0, y, cx - inner, y, -uEdge, -uInner, v);
        _groundMesh.setRow(
          1,
          row,
          cx + inner,
          y,
          viewportW,
          y,
          uInner,
          uEdge,
          v,
        );
      }
      _groundMesh.draw(canvas, _groundPaint);
    }
    if (world != null && !_skip(4)) {
      if (!identical(_cachedWallTile, world.roadWall)) {
        _cachedWallTile = world.roadWall;
        _wallPaint.shader = _tileShader(world.roadWall, Float64List(16));
      }
      _wallMesh.draw(canvas, _wallPaint);
    }
    if (!_skip(8)) {
      _roadMesh.draw(canvas, _roadPaint);
      if (world != null) {
        if (!identical(_cachedEdgeTile, world.edge)) {
          _cachedEdgeTile = world.edge;
          _edgePaint.shader = _tileShader(world.edge, Float64List(16));
        }
        _edgeMesh.draw(canvas, _edgePaint);
      }
    }

    // Checkered finish mat right in front of castle staircase threshold.
    final finishDepth = .955 - visualProgress;
    if (finishDepth >= nearClamp && finishDepth <= farClamp) {
      final clip = art.clips['finish_strip']!;
      final src = clip.frames.first;
      final pos = projector.ground(0, finishDepth);
      final p = projector.scale(finishDepth);
      final stripW = viewportW * .84 * p;
      final stripH = math.max(8.0, 26.0 * projector.unit * p);
      canvas.drawImageRect(
        art.atlasFor('finish_strip'),
        src,
        Rect.fromCenter(center: pos, width: stripW, height: stripH),
        _shadowPaint,
      );
    }
  }

  /// Screen pixels per scenery world unit at perspective scale 1.
  static const double _sceneryUnitPx = 38.0;

  void _collectRoadsideScenery(
    PerspectiveProjector projector,
    double visualProgress,
  ) {
    final world = _world;
    if (world == null) return;
    final info = world.info;
    final atlas = world.atlas;
    final trees = [
      info.prop('tree_a'),
      info.prop('tree_b'),
      info.prop('tree_c'),
    ];
    final buildings = [info.prop('building_a'), info.prop('building_b')];
    final smalls = [info.prop('small_a'), info.prop('small_b')];
    final lamp = info.prop('lamp');
    final banner = info.prop('banner');
    final glow = info.glow;
    final clock = logic.animationTime;
    final perUnit = 1.0 / info.propPpu;

    const step = .028;
    final startIdx = math.max(0, ((visualProgress - .02) / step).floor());
    final reach = _sceneryReach;
    final lowQuality = logic.graphics == RunnerGraphics.low;
    final viewportW = projector.viewport.width;
    final endIdx = math.min(34, ((visualProgress + reach) / step).ceil());

    void put(
      ArtClip clip,
      double lane,
      double depth,
      double sortBias,
      Color tint,
    ) {
      final pos = projector.ground(lane, depth);
      final p = projector.scale(depth);
      final src = clip.frames.first;
      final scale = _sceneryUnitPx * projector.unit * p * perUnit;
      // Skip props entirely outside the viewport (wide buildings, far banks).
      final w = src.width * scale;
      final left = pos.dx - clip.anchor.dx * w;
      if (left > viewportW || left + w < 0) return;
      _enqueue(
        depth: depth,
        sortBias: sortBias,
        atlas: atlas,
        src: src,
        x: pos.dx,
        y: pos.dy,
        scale: scale,
        anchor: clip.anchor,
        color: tint,
      );
    }

    for (var i = startIdx; i <= endIdx; i++) {
      final at = .02 + i * step;
      if (at > .945) break;
      final depth = at - visualProgress;
      if (depth < PerspectiveProjector.near || depth > reach) continue;
      // Fade distant scenery in through the horizon mist instead of popping.
      final fade = ((reach - depth) / .08).clamp(0.0, 1.0);
      if (fade < .04) continue;
      final tint = fade >= 1
          ? const Color(0xffffffff)
          : Color.fromRGBO(255, 255, 255, fade);
      final p = projector.scale(depth);

      for (final side in const [-1.0, 1.0]) {
        // Stable per-slot hashes pick variants and jitter positions.
        final h1 = ((i * 7 + (side > 0 ? 3 : 0)) * .6180339887) % 1.0;
        final h2 = ((i * 13 + (side > 0 ? 5 : 1)) * .7548776662) % 1.0;

        // Trees line the bank just outside the road walls.
        put(
          trees[(h1 * trees.length).floor() % trees.length],
          side * (1.42 + .22 * h2),
          depth,
          .2,
          tint,
        );

        // Buildings stand further out, every third slot.
        if ((i + (side > 0 ? 1 : 0)) % 3 == 0) {
          put(
            buildings[(h2 * buildings.length).floor() % buildings.length],
            side * (2.15 + .55 * h1),
            depth + .004,
            .1,
            tint,
          );
        }

        // Poles hug the road edge: lamps and world banners alternate, small
        // props (bushes, rocks, planters) fill the gaps.
        if (i.isEven) {
          final isLamp = i % 4 == 0;
          final pole = isLamp ? lamp : banner;
          put(pole, side * 1.12, depth, .4, tint);
          if (isLamp) {
            final pos = projector.ground(side * 1.12, depth);
            final unitPx = _sceneryUnitPx * projector.unit * p;
            final flicker =
                .86 +
                .10 * math.sin(clock * 9.0 + i * 1.7 + side) +
                .04 * math.sin(clock * 23.0 + i * 3.1);
            final gSrc = glow.frames.first;
            final night = info.night;
            _enqueue(
              depth: depth,
              sortBias: .45,
              atlas: atlas,
              src: gSrc,
              x: pos.dx + info.lampHead.dx * unitPx,
              y: pos.dy - info.lampHead.dy * unitPx,
              scale: (unitPx * (night ? 2.6 : 1.7) * flicker) / gSrc.height,
              anchor: glow.anchor,
              color: Color.fromRGBO(
                255,
                255,
                255,
                ((night ? .95 : .55) * flicker * fade).clamp(0.0, 1.0),
              ),
            );
          }
        } else if (!lowQuality) {
          put(
            smalls[(h1 * smalls.length).floor() % smalls.length],
            side * (1.22 + .08 * h2),
            depth,
            .4,
            tint,
          );
        }
      }
    }
  }

  void _collectTrackEvents(
    PerspectiveProjector projector,
    double visualProgress,
  ) {
    final art = logic.art;
    final clock = logic.animationTime;
    final events = logic.definition.events;
    final opponent = logic.opponent;

    for (var i = 0; i < events.length; i++) {
      final event = events[i];
      final resolved = logic.isEventResolved(i);
      final engaged = logic.wasEventEngaged(i);
      final active = identical(opponent, event);
      final depth = event.at - visualProgress;

      if (event.kind == LevelEventKind.gate) {
        if (depth < PerspectiveProjector.near ||
            depth > PerspectiveProjector.far) {
          continue;
        }
        // The gate stays up until the whole crowd has filed through the
        // leader's panel, then folds away.
        final collapse = resolved
            ? ((_crowdRearDepth - depth - .006) / .02).clamp(0.0, 1.0)
            : 0.0;
        if (collapse >= 1.0) continue;
        _enqueueGatePair(projector, event, depth, collapse, clock);
        continue;
      }

      if (event.kind == LevelEventKind.coins ||
          event.kind == LevelEventKind.diamonds) {
        // Collected pickups hand off to the pickup FX; missed ones stay put.
        if (engaged || !projector.visible(depth)) continue;
        final name = event.kind == LevelEventKind.diamonds ? 'diamond' : 'coin';
        final clip = art.clips[name]!;
        final src = clip.frames[clip.indexAt(clock + i * .15)];
        final p = projector.scale(depth);
        final hover = math.sin(clock * 4.5 + i) * 7.0 * p;
        final pos = projector.ground(event.lane ?? 0.0, depth);
        final drawScale = (62.0 * projector.unit * p) / src.height;
        _addShadowStamp(pos.dx, pos.dy, 48.0 * projector.unit * p, .42);
        _enqueue(
          depth: depth,
          sortBias: .5,
          atlas: art.atlasFor(name),
          src: src,
          x: pos.dx,
          y: pos.dy - 14.0 * p - hover,
          scale: drawScale,
          anchor: clip.anchor,
        );
        continue;
      }

      if (event.kind == LevelEventKind.hazard) {
        if (!projector.visible(depth)) continue;
        final clip = art.clips['spikes']!;
        final src = clip.frames.first;
        final p = projector.scale(depth);
        final laneShift =
            (event.lane ?? 0.0) +
            math.sin(clock * RunningMasterGame.obstacleAngularVelocity) * .18;
        final pos = projector.ground(laneShift, depth);
        final drawScale = (82.0 * projector.unit * p) / src.height;
        _enqueue(
          depth: depth,
          sortBias: .5,
          atlas: art.atlasFor('spikes'),
          src: src,
          x: pos.dx,
          y: pos.dy,
          scale: drawScale,
          anchor: clip.anchor,
        );
        continue;
      }

      // Enemy Patrol, Final Squad, and Guardian Boss. Fought squads vanish
      // once their pops finish; side-passed patrols stay until offscreen.
      if (engaged && !active) continue;
      final frontDepth =
          depth -
          CrowdFormation.enemyFrontInset(event, spacing: logic.spacingScale);
      if (depth < PerspectiveProjector.near ||
          frontDepth > PerspectiveProjector.far) {
        continue;
      }
      _collectEnemyEncounter(projector, event, depth, i, active);
    }
    _collectPickupFx(projector, visualProgress);
  }

  /// Collected coin / gem pops up off the road, spins, and sparkles out.
  void _collectPickupFx(PerspectiveProjector projector, double visualProgress) {
    final art = logic.art;
    final sparkClip = art.clips['sparkle']!;
    final sparkAtlas = art.atlasFor('sparkle');
    for (final fx in _pickupFx) {
      if (!fx.active) continue;
      final depth = fx.at - visualProgress;
      if (!projector.visible(depth)) continue;
      final t = (fx.age / fx.duration).clamp(0.0, 1.0);
      final p = projector.scale(depth);
      final pos = projector.ground(fx.lane, depth);
      final name = fx.diamond ? 'diamond' : 'coin';
      final clip = art.clips[name]!;
      final src = clip.frames[clip.indexAt(fx.age * 2.4)];
      final rise = _easeOutCubic(t) * 96.0 * p;
      final size =
          62.0 * projector.unit * p * (1.0 + .35 * math.sin(t * math.pi));
      _enqueue(
        depth: -.024,
        sortBias: .97,
        atlas: art.atlasFor(name),
        src: src,
        x: pos.dx,
        y: pos.dy - 14.0 * p - rise,
        scale: size * (1.0 - t * .55) / src.height,
        anchor: clip.anchor,
        color: Color.fromRGBO(255, 255, 255, (1.0 - t * t).clamp(0.0, 1.0)),
      );
      for (var k = 0; k < 3; k++) {
        final a = k * 2.094 + t * 3.2;
        final r = 34.0 * projector.unit * p * t;
        final sSrc = sparkClip.frames[sparkClip.indexAt(fx.age + k * .1)];
        final sSize = 26.0 * projector.unit * p * math.sin(t * math.pi);
        if (sSize < 2) continue;
        _enqueue(
          depth: -.025,
          sortBias: .98,
          atlas: sparkAtlas,
          src: sSrc,
          x: pos.dx + math.cos(a) * r,
          y: pos.dy - 30.0 * p - rise * .8 + math.sin(a) * r * .6,
          scale: sSize / sSrc.height,
          anchor: sparkClip.anchor,
        );
      }
    }
  }

  void _enqueueGatePair(
    PerspectiveProjector projector,
    LevelEvent event,
    double depth,
    double collapse,
    double clock,
  ) {
    final art = logic.art;
    final p = projector.scale(depth);
    final gateAtlas = art.atlasFor('gate_post');
    final shrinkY = 1.0 - _easeInCubic(collapse);

    final baseH =
        PerspectiveProjector.gateHeight * logic.gateScale * projector.unit * p;
    final panelHalfSpan = projector.roadHalfWidth(depth) * .45;

    for (final side in const [-1.0, 1.0]) {
      final text = side < 0 ? event.label : event.altLabel!;
      final targeted =
          collapse == 0.0 &&
          ((side < 0 && logic.crowdX < 0) || (side >= 0 && logic.crowdX >= 0));
      final compound = LevelEvent.isCompound(text);
      // Two-step gates use the blue "multiply" panel: the colour gives no
      // hint whether the sum helps; the player has to work it out.
      final baseName = compound
          ? 'gate_mul'
          : text.startsWith('+')
          ? 'gate_add'
          : text.startsWith('×')
          ? 'gate_mul'
          : 'gate_bad';
      final clipName = targeted ? '${baseName}_target' : baseName;
      final clip = art.clips[clipName]!;
      final src = clip.frames.first;

      final panelPos = projector.ground(side * .50, depth);
      final targetBounce = targeted
          ? (1.0 + .035 * math.sin(clock * 7.0))
          : 1.0;
      final scaleX = (panelHalfSpan * 1.92) / src.width;
      final scaleY = (baseH * shrinkY * targetBounce) / src.height;

      _enqueue(
        depth: depth,
        sortBias: .1,
        atlas: gateAtlas,
        src: src,
        x: panelPos.dx,
        y: panelPos.dy,
        scaleX: scaleX,
        scaleY: scaleY,
        anchor: clip.anchor,
      );

      // Gate math label anchored right inside the glass center (drawn after pillars).
      if (shrinkY > .25) {
        final e = _drawQueue.acquire();
        e
          ..depth = depth
          ..sortBias = .4
          ..atlas = null
          ..gateLabelText = text
          ..gateLabelScale =
              (baseH * .44).clamp(11.0, 52.0) * shrinkY * (compound ? .72 : 1)
          ..x = panelPos.dx
          ..y = panelPos.dy - baseH * .46 * shrinkY;
      }
    }

    // 3 Purple+Gold Sphere Pillars framing Left, Center, Right boundaries.
    final postClip = art.clips['gate_post']!;
    final pSrc = postClip.frames.first;
    final pScaleY = (baseH * 1.18 * (.35 + .65 * shrinkY)) / pSrc.height;
    for (final lane in const [-.98, 0.0, .98]) {
      final pos = projector.ground(lane, depth);
      _addShadowStamp(pos.dx, pos.dy, 28.0 * projector.unit * p, .35);
      _enqueue(
        depth: depth,
        sortBias: .25,
        atlas: gateAtlas,
        src: pSrc,
        x: pos.dx,
        y: pos.dy,
        scaleX: pScaleY,
        scaleY: pScaleY,
        anchor: postClip.anchor,
      );
    }
  }

  /// Phase (0..1) within the shared punch cycle for a unit with [offset].
  double _attackPhase(double t, double offset) {
    final clip = logic.art.clips['attack']!;
    final cycle = clip.frames.length / clip.fps;
    final x = ((t + offset) / cycle) % 1.0;
    return x < 0 ? x + 1 : x;
  }

  /// 0..1 impact envelope peaking on the punch-extended frames of `attack`.
  double _impact(double phase) {
    final c = math.cos(2 * math.pi * (phase - _impactPhase));
    return c <= 0 ? 0.0 : c * c * c;
  }

  /// Phase of the `attack` loop where the fist is fully extended.
  static const double _impactPhase = .62;

  void _collectEnemyEncounter(
    PerspectiveProjector projector,
    LevelEvent event,
    double depth,
    int seed,
    bool active,
  ) {
    final art = logic.art;
    final clock = logic.animationTime;
    final boss = event.kind == LevelEventKind.boss;
    final bossPrefix = boss ? _bossGuardian().prefix : 'boss';
    final patrol = event.kind == LevelEventKind.patrol;
    final vis = boss ? 1 : CrowdFormation.enemyVisualCount(event);
    // Units still standing: the whole squad until contact, then in step with
    // the logic's 1-for-1 tick-down.
    final count = boss ? 1 : (active ? math.min(vis, _enemyAliveVisual) : vis);
    final sizeF = boss ? 1.0 : CrowdFormation.sizeFactor(vis);
    final baseLane = patrol && event.lane != null ? event.lane! : 0.0;
    final combatT = active ? logic.combatTime : 0.0;
    final entry = active ? _easeOutCubic(combatT / _engageBeat) : 0.0;
    // Patrols weave across their lane while jogging at the player; their
    // facing follows the weave (front at the turns, angled mid-sweep).
    final weavePhase = clock * 2.1 + seed;
    final laneShift = active
        ? (patrol ? baseLane : _squadLane)
        : (baseLane + (patrol ? math.sin(weavePhase) * .08 : 0.0));
    final weaveVelocity = patrol && !active ? math.cos(weavePhase) : 0.0;
    final crowdLane = _lastCrowdX / RunningMasterGame.laneWidth;
    final spacing = logic.spacingScale;
    final restInset = CrowdFormation.enemyFrontInset(event, spacing: spacing);
    // At rest the squad's front edge is fixed by the shared geometry (contact
    // starts exactly where the simulation says); in the fight the survivors
    // charge forward and hold the clash line as their blob shrinks.
    final frontDepth = active && !boss
        ? _clashDepth + CrowdFormation.contactGap
        : depth - restInset;
    final popDur = boss ? .52 : .34;

    if (!boss && depth - restInset < PerspectiveProjector.far) {
      // Marked zone the squad defends (a ground ring, like a drawn arena).
      final dr = CrowdFormation.depthRadius(vis, spacing: spacing);
      _addRing(
        CrowdFormation.clampCenterLane(baseLane, vis, spacing: spacing),
        depth - dr,
        CrowdFormation.laneRadius(vis, spacing: spacing) + .11,
        dr + .010,
        active ? .55 + .25 * math.sin(combatT * 9).abs() : .55,
      );
    }

    var sumX = 0.0;
    var minY = double.infinity;
    var drawn = 0;

    for (var j = 0; j < count; j++) {
      final (el, ed) = boss
          ? (laneShift, depth)
          : _formation(j, count, laneShift, frontDepth);
      final clampedDepth = ed.clamp(
        PerspectiveProjector.near,
        PerspectiveProjector.far,
      );
      if (ed > PerspectiveProjector.far) continue;
      final p = projector.scale(clampedDepth);
      final pos = projector.ground(el, clampedDepth);
      final unitH =
          (boss
              ? PerspectiveProjector.bossBox
              : PerspectiveProjector.enemyBox) *
          sizeF *
          logic.visualScale *
          projector.unit *
          p;

      if (boss && active && _bossDownAt >= 0) {
        // Guardian falls once its whole retinue strength is traded away.
        final d = ((combatT - _bossDownAt) / popDur).clamp(0.0, 1.0);
        const popSplit = .62;
        if (d >= popSplit) {
          if (!_enemyPopTriggered[0]) {
            _enemyPopTriggered[0] = true;
            _spawnPopBurst(el, clampedDepth, true);
            _spawnSplat(el, clampedDepth, _enemySplatColor, 7);
            RunnerAudioService.instance.playBalloonPop(boss: true);
            _kick(7.0);
            _haptic(HapticFeedback.mediumImpact);
          }
          continue;
        }
        final swellP = (d / popSplit).clamp(0.0, 1.0);
        final swellClip = art.clips['${bossPrefix}_swell']!;
        final fIdx = (swellP * (swellClip.frames.length - 1)).floor().clamp(
          0,
          swellClip.frames.length - 1,
        );
        final src = swellClip.frames[fIdx];
        final scale = (unitH * (1.0 + .32 * _easeOutBack(swellP))) / src.height;
        _addShadowStamp(pos.dx, pos.dy, unitH * .68, .48 * (1 - swellP * .45));
        _enqueue(
          depth: clampedDepth,
          sortBias: .6,
          atlas: art.atlasFor('${bossPrefix}_swell'),
          src: src,
          x: pos.dx,
          y: pos.dy - 18.0 * p * swellP,
          scale: scale,
          rotation: math.sin(d * 88) * .12 * swellP,
          anchor: swellClip.anchor,
        );
        sumX += pos.dx;
        minY = math.min(minY, pos.dy - unitH * 1.15);
        drawn++;
        continue;
      }

      final bossAttacking = boss && active && combatT >= _engageBeat * .6;
      late final String clipName;
      if (boss) {
        clipName = bossAttacking ? '${bossPrefix}_attack' : bossPrefix;
      } else {
        // Every unit faces where it is going: survivors charge at the clash
        // line, patrols weave toward the player, and waiting squads turn to
        // watch the oncoming crowd. 180 degrees = straight at the camera.
        final towardCrowd = (crowdLane - el).clamp(-1.5, 1.5);
        final double headingRad;
        if (active) {
          headingRad = CrowdFormation.heading(towardCrowd * 1.4, -1.0);
        } else if (patrol) {
          headingRad = CrowdFormation.heading(weaveVelocity * .75, -1.0);
        } else {
          final gap = math.max(.3, (ed - logic.crowdLeadDepth) / .045);
          headingRad = CrowdFormation.heading(towardCrowd, -gap);
        }
        final d = CrowdFormation.directionOf(headingRad);
        clipName = active || patrol
            ? _enemyRunNames[d]
            : _enemyIdleNames[CrowdFormation.evenDirection(d)];
      }
      final clip = art.clips[clipName] ?? art.clips['enemy_idle']!;
      final period = clip.frames.length / clip.fps;
      final frameT = bossAttacking
          ? combatT
          : clock * CrowdFormation.strideRate(j + seed) * (active ? 1.25 : 1) +
                CrowdFormation.phaseOffset(j + seed, period);
      lastEnemyClips.add(clipName);
      final src = clip.frames[clip.indexAt(frameT)];
      final scale = unitH / src.height;
      final bounce = active || patrol
          ? 0.0
          : math.sin(clock * 6 + j).abs() * 3.5 * p;

      var dy = -bounce;
      var rotation = 0.0;
      var tint = const Color(0xffffffff);
      if (bossAttacking) {
        // Guardian flinches back off the crowd's impacts.
        final recoil = _impact(_attackPhase(combatT, .25));
        dy = -recoil * 7.0 * p;
        rotation = -.05 * recoil;
        final flash = (255 - recoil * 70).round();
        tint = Color.fromARGB(255, 255, flash, flash);
      }

      _addShadowStamp(pos.dx, pos.dy, unitH * .66, .62);
      _enqueue(
        depth: clampedDepth,
        sortBias: .5,
        atlas: art.atlasFor(clipName),
        src: src,
        x: pos.dx,
        y: pos.dy + dy,
        scale: scale,
        rotation: rotation,
        anchor: clip.anchor,
        color: tint,
      );
      sumX += pos.dx;
      minY = math.min(minY, pos.dy - unitH * .95);
      drawn++;
    }

    if (drawn > 0) {
      final p = projector.scale(depth.clamp(0.0, PerspectiveProjector.far));
      final shown = active ? logic.opponentRemaining : event.value;
      _deferredBadges.add(
        _ScreenBadge(
          text: boss ? '${_bossGuardian().badge}  $shown' : '$shown',
          point: Offset(sumX / drawn, minY - 12.0 * projector.unit),
          fontSize: (23.0 * projector.unit * p).clamp(14.0, 26.0),
          enemy: true,
        ),
      );
    }

    if (!active) return;

    // Clash core: golden starburst that blooms in over the closing beat,
    // impact sparks on punch frames, and dust kicked up around the ring.
    final cPos = projector.ground(_combatLane, _combatDepth);
    final cp = projector.scale(_combatDepth);
    final burstClip = art.clips['burst']!;
    final bSrc = burstClip.frames[burstClip.indexAt(combatT)];
    final pulse = .85 + .30 * math.sin(combatT * 14);
    final bScale =
        ((boss ? 165.0 : 120.0) * projector.unit * cp * pulse * entry) /
        bSrc.height;
    if (bScale > .01) {
      _enqueue(
        depth: -.025,
        sortBias: .9,
        atlas: art.atlasFor('burst'),
        src: bSrc,
        x: cPos.dx,
        y: cPos.dy - 46.0 * projector.unit * cp,
        scale: bScale,
        anchor: burstClip.anchor,
      );
    }

    final sparkClip = art.clips['sparkle']!;
    final sparkAtlas = art.atlasFor('sparkle');
    final ring = (boss ? .40 : (patrol ? .24 : .30));
    for (var k = 0; k < 5; k++) {
      final hit = _impact(_attackPhase(combatT, k * .11));
      if (hit < .15 || combatT < _engageBeat) continue;
      final angle = k * 1.257 + combatT * .35;
      final lane = _combatLane + math.cos(angle) * ring * .8;
      final sd = _combatDepth + math.sin(angle) * ring * .03;
      final sp = projector.scale(sd);
      final sPos = projector.ground(lane, sd);
      final sSrc = sparkClip.frames[sparkClip.indexAt(combatT + k * .07)];
      _enqueue(
        depth: -.026,
        sortBias: .97,
        atlas: sparkAtlas,
        src: sSrc,
        x: sPos.dx,
        y: sPos.dy - 52.0 * projector.unit * sp,
        scale: (34.0 * projector.unit * sp * hit) / sSrc.height,
        anchor: sparkClip.anchor,
      );
    }

    final dustClip = art.clips['dust_puff']!;
    for (var k = 0; k < 6; k++) {
      final age = (combatT * 2.6 + k / 6) % 1.0;
      final angle = k * 1.047 + .4;
      final lane = _combatLane + math.cos(angle) * ring;
      final dd = _combatDepth + math.sin(angle) * ring * .035;
      final dp = projector.scale(dd);
      final dPos = projector.ground(lane, dd);
      final dSrc = dustClip.frames[dustClip.indexAt(age)];
      final dScale =
          (46.0 * projector.unit * dp * math.sin(age * math.pi) * entry) /
          dSrc.height;
      if (dScale > .03) {
        _addDustStamp(
          dSrc,
          dPos.dx,
          dPos.dy + age * 6 * dp,
          dScale,
          (.7 * (1 - age)).clamp(0.0, 1.0),
        );
      }
    }
  }

  void _refreshDirClips(String prefix) {
    if (_dirClipsPrefix == prefix) return;
    _dirClipsPrefix = prefix;
    final clips = logic.art.clips;
    final run = CrowdFormation.clipNames(prefix, 'run');
    final idle = CrowdFormation.clipNames(prefix, 'idle');
    final attack = CrowdFormation.clipNames(prefix, 'attack');
    for (var d = 0; d < CrowdFormation.directions; d++) {
      final e = CrowdFormation.evenDirection(d);
      _runDirClips[d] = clips[run[d]] ?? clips['${prefix}run'] ?? clips['run'];
      _idleDirClips[d] =
          clips[idle[e]] ?? clips['${prefix}idle'] ?? clips['idle'];
      _attackDirClips[d] =
          clips[attack[e]] ?? clips['${prefix}attack'] ?? clips['attack'];
    }
  }

  void _collectCrowd(
    PerspectiveProjector projector,
    double finish,
    double opening,
  ) {
    final art = logic.art;
    final clock = logic.animationTime;
    final fighting = logic.opponent != null;
    final moving =
        (logic.state == RunnerState.ready ||
            (logic.state == RunnerState.running && logic.progress < 1)) &&
        !fighting;
    final skinPrefix = art.skinPrefix(logic.selectedSkin);

    final combatT = logic.combatTime;

    final shadowUnit =
        PerspectiveProjector.playerBox * logic.visualScale * projector.unit;
    final clipBase = fighting
        ? '${skinPrefix}run'
        : finish > 2.1
        ? '${skinPrefix}cheer'
        : (moving || (finish > .55 && finish < 2.2))
        ? '${skinPrefix}run'
        : '${skinPrefix}idle';
    final runClip = art.clips[clipBase] ?? art.clips['run']!;
    final runAtlas = art.atlasFor(clipBase);
    // Running and idling use the 360-degree sheets; cheering is one pose.
    final running = clipBase.endsWith('run');
    final idling = clipBase.endsWith('idle');
    _refreshDirClips(skinPrefix);

    var sumX = 0.0;
    var minY = double.infinity;
    var avgScale = 1.0;
    var drawn = 0;

    final dustClip = art.clips['dust_puff']!;
    final crowdSize = CrowdFormation.sizeFactor(_formationCount);
    // Runners only throw punches at the Guardian; against squads the blob
    // keeps charging into the clash line, trading one-for-one.
    final bossFight = logic.opponent?.kind == LevelEventKind.boss;

    for (var i = 0; i < _renderedCount; i++) {
      final scaleMult = _slotScale[i];
      if (scaleMult <= .02) continue;

      final depth = _slotDepth[i];
      if (!projector.visible(depth)) continue;

      final p = projector.scale(depth);
      final pos = projector.ground(_slotLane[i], depth);
      final isLeader = i == 0 && _hasLeader(bossFight && fighting);
      final unitH =
          PerspectiveProjector.playerBox *
          logic.visualScale *
          projector.unit *
          p *
          scaleMult *
          crowdSize *
          (isLeader ? leaderScale : 1.0);
      // Closing beat: keep running into the rings, then lock into punches
      // that face inward toward the clash (staggered so they don't strobe).
      final engageAt = _engageBeat + (i % 6) * .012;
      final attacking = bossFight && combatT >= engageAt;
      final dir = _slotDir[i];
      final baseClip = running
          ? (_runDirClips[dir] ?? runClip)
          : idling
          ? (_idleDirClips[dir] ?? runClip)
          : runClip;
      final activeClip = attacking
          ? (_attackDirClips[dir] ?? baseClip)
          : baseClip;
      // Each runner has its own stride phase and rate, so neighbours never
      // animate in lockstep (the old shared i*.11 offset repeated every ~4).
      final period = activeClip.frames.length / activeClip.fps;
      final frameTime = attacking
          ? (combatT - engageAt) + i * .11
          : clock * logic.animationSpeed * CrowdFormation.strideRate(i) +
                CrowdFormation.phaseOffset(i, period);
      final src = activeClip.frames[activeClip.indexAt(frameTime)];
      _lastFrameIndex[i] = activeClip.indexAt(frameTime);
      _lastClip[i] = activeClip;
      final drawScale = unitH / src.width;

      final damageTilt = (clock - _damageStart).abs() < .30
          ? .09 * math.sin((clock - _damageStart) * 32)
          : 0.0;
      final lean = fighting ? damageTilt : (_steeringLean + damageTilt);

      // Runners enter castle interior doorway behind facade once progress hits 1.0.
      final enteringCastle =
          finish > 0 &&
          logic.crowdCount >= RunningMasterGame.castleCaptureRequirement &&
          depth > (_castleWorldAt - _visualProgress()) - _doorThreshold;
      if (enteringCastle) continue;

      _addShadowStamp(pos.dx, pos.dy, unitH * .62, .68 * scaleMult);
      _enqueue(
        depth: depth,
        sortBias: .5,
        atlas: runAtlas,
        src: src,
        x: pos.dx,
        y: pos.dy,
        scale: drawScale,
        rotation: lean,
        anchor: activeClip.anchor,
      );
      if (isLeader) _addLeaderMarks(projector, pos, depth, unitH, clock);

      if ((moving || fighting) && i < 16 && i.isEven) {
        final age = (clock * 4.2 + i * .27) % 1;
        final dSrc = dustClip.frames[dustClip.indexAt(age)];
        final dScale = (unitH * .38 * math.sin(age * math.pi)) / dSrc.height;
        if (dScale > .03) {
          _addDustStamp(
            dSrc,
            pos.dx + math.sin(i * 1.7) * 6 * p,
            pos.dy + age * 8 * p,
            dScale,
            (.85 * (1 - age)).clamp(0.0, 1.0),
          );
        }
      }

      sumX += pos.dx;
      // The count badge floats above the leader's crown.
      minY = math.min(minY, pos.dy - unitH * (isLeader ? 1.12 : .88));
      avgScale = p;
      drawn++;
    }

    // Joining burst runners sprinting smoothly inward from road flanks.
    final joinAge = clock - _joinStart;
    if (joinAge >= 0 && joinAge < .62 && !fighting) {
      final jt = joinAge / .62;
      final baseL = _lastCrowdX / RunningMasterGame.laneWidth;
      for (var j = 0; j < _joinCount; j++) {
        final side = j.isEven ? -1.0 : 1.0;
        final jDepth = .016 + j * .005;
        final jp = projector.scale(jDepth);
        final jPos = projector.ground(baseL + side * (.78 - .62 * jt), jDepth);
        // Flank joiners run angled toward the crowd's centre.
        final jClip = _runDirClips[side < 0 ? 3 : 13] ?? runClip;
        final jSrc = jClip.frames[jClip.indexAt(clock + j * .12)];
        final js =
            (PerspectiveProjector.playerBox *
                logic.visualScale *
                projector.unit *
                jp *
                math.sin(jt * math.pi)) /
            jSrc.width;
        if (js > .03) {
          _enqueue(
            depth: jDepth,
            sortBias: .45,
            atlas: runAtlas,
            src: jSrc,
            x: jPos.dx,
            y: jPos.dy,
            scale: js,
            anchor: jClip.anchor,
          );
        }
      }
    }

    // Collect exiting defeated runners (tumbling backward fall clip).
    final fallName = '${skinPrefix}fall';
    final fallClip = art.clips[fallName] ?? art.clips['fall']!;
    final fallAtlas = art.atlasFor(fallName);
    for (final ex in _exitingPool) {
      if (!ex.active) continue;
      final pNorm = (ex.age / ex.duration).clamp(0.0, 1.0);
      final curDepth = ex.depth + ex.vDepth * ex.age;
      if (!projector.visible(curDepth)) continue;
      final curLane = ex.lane + ex.vLane * ex.age;
      final p = projector.scale(curDepth);
      final pos = projector.ground(curLane, curDepth);
      final hopY = math.sin(pNorm * math.pi) * 24.0 * p;
      final src =
          fallClip.frames[(pNorm * (fallClip.frames.length - 1)).floor()];
      final s = ((shadowUnit * .85 * p) * (1.0 - pNorm * .45)) / src.width;
      _enqueue(
        depth: curDepth - .001,
        sortBias: .7,
        atlas: fallAtlas,
        src: src,
        x: pos.dx,
        y: pos.dy - hopY,
        scale: s,
        rotation: ex.vLane >= 0 ? pNorm * .65 : -pNorm * .65,
        anchor: fallClip.anchor,
        color: Color.fromRGBO(
          255,
          255,
          255,
          (1.0 - pNorm * .6).clamp(0.0, 1.0),
        ),
      );
    }

    // Active balloon-pop droplets, confetti shards, and shockwave rings.
    final ringClip = art.clips['pop_ring']!;
    final ringAtlas = art.atlasFor('pop_ring');
    for (final w in _popWaves) {
      if (!w.active || !projector.visible(w.depth)) continue;
      final wt = (w.age / w.duration).clamp(0.0, 1.0);
      final src = ringClip.frames[(wt * (ringClip.frames.length - 1)).floor()];
      final p = projector.scale(w.depth);
      final pos = projector.ground(w.lane, w.depth);
      final s = ((w.boss ? 210.0 : 120.0) * projector.unit * p) / src.height;
      _enqueue(
        depth: -.025,
        sortBias: .95,
        atlas: ringAtlas,
        src: src,
        x: pos.dx,
        y: pos.dy - 40.0 * p,
        scale: s,
        anchor: ringClip.anchor,
      );
    }

    final confClip = art.clips['confetti']!;
    final sparkClip = art.clips['sparkle']!;
    final confAtlas = art.atlasFor('confetti');
    final sparkAtlas = art.atlasFor('sparkle');
    for (final drop in _popDroplets) {
      if (!drop.active) continue;
      final dtP = (drop.age / drop.duration).clamp(0.0, 1.0);
      final dDepth = drop.depth + drop.vDepth * drop.age;
      if (!projector.visible(dDepth)) continue;
      final p = projector.scale(dDepth);
      final pos = projector.ground(drop.lane + drop.vLane * drop.age, dDepth);
      final yOffset =
          (drop.vy * drop.age - 3.2 * drop.age * drop.age) * 78.0 * p;
      final clip = drop.confetti ? confClip : sparkClip;
      final atlas = drop.confetti ? confAtlas : sparkAtlas;
      final src = clip.frames[clip.indexAt(drop.age)];
      final s =
          ((drop.boss ? 56.0 : 38.0) * projector.unit * p * (1.0 - dtP * .5)) /
          src.height;
      _enqueue(
        depth: -.026,
        sortBias: .96,
        atlas: atlas,
        src: src,
        x: pos.dx,
        y: pos.dy - 36.0 * p - yOffset,
        scale: s,
        anchor: clip.anchor,
      );
    }

    // Sparkle celebration at the crowd's leading row on gate gains/pickups.
    final fxAge = clock - _effectStart;
    if (fxAge >= 0 && fxAge < .72 && !fighting) {
      final age = fxAge / .72;
      final centerLane = _lastCrowdX / RunningMasterGame.laneWidth;
      final fxDepth = math.min(logic.crowdLeadDepth, .06);
      for (var s = 0; s < 8; s++) {
        final angle = s * math.pi * 2 / 8 + age * 1.4;
        final spPos = projector.ground(
          centerLane + math.cos(angle) * age * .55,
          fxDepth,
        );
        final p = projector.scale(fxDepth);
        final src = sparkClip.frames[sparkClip.indexAt(clock + s * .1)];
        final scale =
            (38.0 * math.sin(age * math.pi) * projector.unit * p) / src.height;
        if (scale > .05) {
          _enqueue(
            depth: -.026,
            sortBias: .98,
            atlas: sparkAtlas,
            src: src,
            x: spPos.dx,
            y: spPos.dy - math.sin(age * math.pi) * 65.0 * p,
            scale: scale,
            anchor: sparkClip.anchor,
          );
        }
      }
    }

    // Crowd count badge, gate delta popup badge, and invalid-capture warning badge.
    if (drawn > 0) {
      final centerX = sumX / drawn;
      final badgeY = minY - 12.0 * projector.unit;
      // Once the crowd starts marching in, the count steps aside so the
      // doorway stays clear.
      final marchingIn =
          finish > .45 &&
          logic.crowdCount >= RunningMasterGame.castleCaptureRequirement;
      if (!marchingIn) {
        _deferredBadges.add(
          _ScreenBadge(
            text: '${logic.crowdCount}',
            point: Offset(centerX, badgeY),
            fontSize: (23.0 * projector.unit * avgScale).clamp(15.0, 28.0),
            pulse: logic.countPulse,
            celebrate:
                finish > 0 &&
                logic.crowdCount >= RunningMasterGame.castleCaptureRequirement,
          ),
        );
      }
      if (finish > .12 &&
          logic.crowdCount < RunningMasterGame.castleCaptureRequirement) {
        _deferredBadges.add(
          _ScreenBadge(
            text: 'NEED ${RunningMasterGame.castleCaptureRequirement} RUNNERS',
            point: Offset(centerX, badgeY - 40.0 * projector.unit),
            fontSize: 16.0 * projector.unit,
            enemy: true,
          ),
        );
      }
      if (logic.gateEffect > 0) {
        final delta = logic.lastGateDelta;
        _deferredBadges.add(
          _ScreenBadge(
            text: '${delta >= 0 ? '+' : ''}$delta',
            point: Offset(
              centerX,
              badgeY - 34.0 - 95.0 * (.35 - logic.gateEffect),
            ),
            fontSize: 18.0 * projector.unit,
            enemy: delta < 0,
          ),
        );
      }
    }
  }

  void _flushQueue(Canvas canvas) {
    final entries = _drawQueue.entries;
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (e.gateLabelText != null) {
        _flusher.flush(canvas);
        _labelCache.drawGateLabel(
          canvas,
          text: e.gateLabelText!,
          center: Offset(e.x, e.y),
          fontSize: e.gateLabelScale,
        );
        continue;
      }
      _flusher.add(
        canvas: canvas,
        atlas: e.atlas!,
        src: e.src,
        x: e.x,
        y: e.y,
        scaleX: e.scaleX,
        scaleY: e.scaleY,
        rotation: e.rotation,
        anchorX: e.anchorX,
        anchorY: e.anchorY,
        color: e.color,
      );
    }
    _flusher.flush(canvas);
  }

  void _drawGroundDust(Canvas canvas) {
    if (_dustCursor == 0) return;
    final clip = logic.art.clips['dust_puff']!;
    final atlas = logic.art.atlasFor('dust_puff');
    final anchorDx = clip.anchor.dx;
    final anchorDy = clip.anchor.dy;
    for (var i = 0; i < _dustCursor; i++) {
      final d = _dustStamps[i];
      _flusher.add(
        canvas: canvas,
        atlas: atlas,
        src: d.src,
        x: d.x,
        y: d.y,
        scaleX: d.scale,
        scaleY: d.scale,
        rotation: 0,
        anchorX: d.src.width * anchorDx,
        anchorY: d.src.height * anchorDy,
        color: Color.fromRGBO(255, 255, 255, d.opacity),
      );
    }
    _flusher.flush(canvas);
  }

  /// Squad rings and paint splats lie flat on the road under every sprite.
  void _drawGroundDecals(
    Canvas canvas,
    PerspectiveProjector projector,
    double visualProgress,
  ) {
    for (var i = 0; i < _ringCursor; i++) {
      final r = _rings[i];
      final near = math.max(
        PerspectiveProjector.near,
        r.centerDepth - r.depthRadius,
      );
      final farD = math.min(
        PerspectiveProjector.far,
        r.centerDepth + r.depthRadius,
      );
      if (farD <= near) continue;
      final mid = (near + farD) / 2;
      final left = projector.ground(r.lane - r.laneRadius, mid).dx;
      final right = projector.ground(r.lane + r.laneRadius, mid).dx;
      final rect = Rect.fromLTRB(
        left,
        projector.groundY(farD),
        right,
        projector.groundY(near),
      );
      _ringFill.color = r.gold
          ? Color.fromRGBO(255, 214, 60, .22 * r.alpha)
          : Color.fromRGBO(235, 40, 67, .20 * r.alpha);
      _ringEdge
        ..color = r.gold
            ? Color.fromRGBO(255, 236, 120, .90 * r.alpha)
            : Color.fromRGBO(255, 92, 110, .75 * r.alpha)
        ..strokeWidth = (3.2 * projector.unit * projector.scale(mid)).clamp(
          1.2,
          4.0,
        );
      canvas.drawOval(rect, _ringFill);
      canvas.drawOval(rect, _ringEdge);
    }

    final clip = logic.art.clips['paint_splat'];
    if (clip == null) return;
    final atlas = logic.art.atlasFor('paint_splat');
    for (final sp in _splats) {
      if (!sp.active) continue;
      final depth = sp.trackAt - visualProgress;
      if (depth < PerspectiveProjector.near - .03) {
        sp.active = false;
        continue;
      }
      if (depth > PerspectiveProjector.far) continue;
      final p = projector.scale(depth);
      final pos = projector.ground(sp.lane, depth);
      final src = clip.frames[sp.variant % clip.frames.length];
      final w = 66.0 * projector.unit * p * sp.size;
      _flusher.add(
        canvas: canvas,
        atlas: atlas,
        src: src,
        x: pos.dx,
        y: pos.dy,
        scaleX: w / src.width,
        scaleY: w / src.width,
        rotation: 0,
        anchorX: src.width * clip.anchor.dx,
        anchorY: src.height * clip.anchor.dy,
        color: sp.color,
      );
    }
    _flusher.flush(canvas);
  }

  void _drawGroundShadows(Canvas canvas) {
    if (_shadowCursor == 0) return;
    final clip = logic.art.clips['runner_shadow']!;
    final atlas = logic.art.atlasFor('runner_shadow');
    final src = clip.frames.first;
    final anchorX = src.width * clip.anchor.dx;
    final anchorY = src.height * clip.anchor.dy;

    for (var i = 0; i < _shadowCursor; i++) {
      final st = _shadowStamps[i];
      if (st.opacity <= .04) continue;
      final s = st.width / src.width;
      _flusher.add(
        canvas: canvas,
        atlas: atlas,
        src: src,
        x: st.x,
        y: st.y + 1.5,
        scaleX: s,
        scaleY: s,
        rotation: 0,
        anchorX: anchorX,
        anchorY: anchorY,
        color: Color.fromRGBO(255, 255, 255, st.opacity.clamp(0.0, 1.0)),
      );
    }
    _flusher.flush(canvas);
    _lastBatchFlushCount = _flusher.batchFlushCount;
  }

  /// Banner colours cycled per level (the flag raised over the castle).
  static const List<Color> _bannerColors = [
    Color(0xffe8323e),
    Color(0xff2f7bff),
    Color(0xff2fc46a),
    Color(0xffffc21a),
    Color(0xff9a4cff),
    Color(0xff18c8d8),
  ];
  final Paint _flagPaint = Paint()..filterQuality = FilterQuality.medium;
  final Paint _glowPaint = Paint();
  final Paint _sparkPaint = Paint();

  void _drawCastleWithPortal(
    Canvas canvas,
    PerspectiveProjector projector,
    double castleDepth,
    double finish,
    double opening,
  ) {
    final art = logic.art;
    final p = projector.scale(math.max(.01, castleDepth));
    final base = projector.ground(0, castleDepth);
    // Emerge from the horizon mist instead of popping in.
    final reveal = ((_castleRevealDepth - castleDepth) / .14).clamp(0.0, 1.0);
    _fxPaint.color = Color.fromRGBO(255, 255, 255, reveal);

    // The world's themed castle (2-4 towers by level), else the classic one.
    final castle = _world?.info.castle;
    final themed =
        castle != null &&
        art.atlases.containsKey(castle.atlas) &&
        art.clips.containsKey(castle.facades.first);
    final facadeName = themed
        ? castle.facades[logic.level % castle.facades.length]
        : 'castle_facade';
    final facadeClip = art.clips[facadeName]!;
    final facadeSrc = facadeClip.frames.first;
    final castleAtlas = art.atlasFor(facadeName);

    final castleScale = (460.0 * projector.unit * p) / facadeSrc.width;
    final destW = facadeSrc.width * castleScale;
    final destH = facadeSrc.height * castleScale;
    final topLeftX = base.dx - destW * facadeClip.anchor.dx;
    final topLeftY = base.dy - destH * facadeClip.anchor.dy;
    final castleDest = Rect.fromLTWH(topLeftX, topLeftY, destW, destH);
    final portal = themed
        ? Rect.fromLTRB(
            topLeftX + destW * castle.portal.left,
            topLeftY + destH * castle.portal.top,
            topLeftX + destW * castle.portal.right,
            topLeftY + destH * castle.portal.bottom,
          )
        : Rect.fromLTRB(
            base.dx - destW * .092,
            topLeftY + destH * .58,
            base.dx + destW * .092,
            topLeftY + destH * .93,
          );

    final laneSpan =
        projector.viewport.width *
        PerspectiveProjector.laneHalfSpanFraction *
        p;
    if (laneSpan > 0) _portalHalfLane = portal.width * .5 / laneSpan;

    final captured =
        logic.crowdCount >= RunningMasterGame.castleCaptureRequirement;
    final win = captured ? ((finish - .35) / .6).clamp(0.0, 1.0) : 0.0;
    final gateOpen = ((finish - .12) / .95).clamp(0.0, 1.0);
    final clock = logic.animationTime;

    // Layer 0: golden light rays fanning out behind the castle on capture
    // (two passes: long faint rays and short brighter cores).
    if (win > 0) {
      final center = Offset(base.dx, topLeftY + destH * .42);
      for (final (reach, alpha) in const [(1.0, .16), (.55, .22)]) {
        final radius = destW * (.55 + .25 * win) * reach;
        final rays = Path();
        const count = 12;
        for (var k = 0; k < count; k++) {
          final a = clock * .35 + k * 2 * math.pi / count;
          rays
            ..moveTo(center.dx, center.dy)
            ..lineTo(
              center.dx + math.cos(a - .09) * radius,
              center.dy + math.sin(a - .09) * radius,
            )
            ..lineTo(
              center.dx + math.cos(a + .09) * radius,
              center.dy + math.sin(a + .09) * radius,
            )
            ..close();
        }
        _glowPaint.color = Color.fromRGBO(255, 232, 150, alpha * win * reveal);
        canvas.drawPath(rays, _glowPaint);
      }
    }

    // Layer 1: interior glow behind the doorway (brightens as runners enter).
    final interiorName = themed ? castle.interior : 'castle_interior';
    final intSrc = art.clips[interiorName]!.frames.first;
    canvas.drawImageRect(
      castleAtlas,
      intSrc,
      themed ? portal : castleDest,
      _fxPaint,
    );

    // Layer 2: double doors swinging open on their outer hinges.
    final doorScaleX = math.cos(gateOpen * 1.44).clamp(.06, 1.0);
    for (final left in const [true, false]) {
      final name = themed
          ? (left ? castle.doorLeft : castle.doorRight)
          : (left ? 'castle_door_left' : 'castle_door_right');
      final hinge = left ? portal.left : portal.right;
      canvas.save();
      canvas.translate(hinge, 0);
      canvas.scale(doorScaleX, 1.0);
      canvas.translate(-hinge, 0);
      canvas.drawImageRect(
        castleAtlas,
        art.clips[name]!.frames.first,
        themed ? portal : castleDest,
        _fxPaint,
      );
      canvas.restore();
    }

    // Layer 3: surviving runners file into the doorway, shrinking and fading
    // into the interior light.
    if (finish > 0 && captured) {
      final skinPrefix = art.skinPrefix(logic.selectedSkin);
      final runName = '${skinPrefix}run_d00';
      final runClip = art.clips[runName] ?? art.clips['run']!;
      final runAtlas = art.atlasFor(runName);
      final near = castleDepth - _doorThreshold;
      final far = castleDepth + .06;
      canvas.save();
      canvas.clipRect(portal.inflate(4));
      for (var i = 0; i < _renderedCount; i++) {
        final d = _slotDepth[i];
        if (d <= near || d > far) continue;
        final inside = ((d - near) / (far - near)).clamp(0.0, 1.0);
        final rp = projector.scale(math.max(.01, d));
        final rPos = projector.ground(_slotLane[i] * (1 - inside), d);
        final src = runClip.frames[runClip.indexAt(clock * 1.15 + i * .11)];
        final wPx =
            PerspectiveProjector.playerBox *
            logic.visualScale *
            projector.unit *
            rp *
            (1 - .35 * inside);
        final hPx = wPx * (src.height / src.width);
        _fxPaint.color = Color.fromRGBO(
          255,
          255,
          255,
          reveal * (1 - inside * .85),
        );
        canvas.drawImageRect(
          runAtlas,
          src,
          Rect.fromLTWH(
            rPos.dx - wPx * runClip.anchor.dx,
            rPos.dy - hPx * runClip.anchor.dy,
            wPx,
            hPx,
          ),
          _fxPaint,
        );
      }
      _fxPaint.color = Color.fromRGBO(255, 255, 255, reveal);
      canvas.restore();
      // Warm light spilling out of the open doorway onto the road.
      _glowPaint.shader = ui.Gradient.radial(
        Offset(portal.center.dx, portal.bottom),
        portal.width * 1.4,
        [
          Color.fromRGBO(255, 214, 120, .45 * gateOpen * reveal),
          const Color(0x00ffd678),
        ],
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(portal.center.dx, portal.bottom),
          width: portal.width * 2.8,
          height: portal.width * .7,
        ),
        _glowPaint,
      );
      _glowPaint.shader = null;
    }

    // Layer 4: facade over the runners.
    canvas.drawImageRect(castleAtlas, facadeSrc, castleDest, _fxPaint);

    // Dust puffs at the door feet while the heavy doors swing.
    if (gateOpen > 0 && gateOpen < .8) {
      final dust = art.clips['dust_puff']!;
      final dSrc = dust.frames[dust.indexAt(finish * 2)];
      final dSize = portal.width * (.6 + .5 * gateOpen);
      _fxPaint.color = Color.fromRGBO(255, 255, 255, reveal * (1 - gateOpen));
      for (final x in [portal.left, portal.right]) {
        canvas.drawImageRect(
          art.atlasFor('dust_puff'),
          dSrc,
          Rect.fromCenter(
            center: Offset(x, portal.bottom - dSize * .2),
            width: dSize,
            height: dSize,
          ),
          _fxPaint,
        );
      }
      _fxPaint.color = Color.fromRGBO(255, 255, 255, reveal);
    }

    // Torches flanking the gate.
    final torchClip = art.clips['castle_torch']!;
    final tSrc = torchClip.frames.first;
    final torchH = destH * (themed ? .10 : .14);
    final torchW = torchH * (tSrc.width / tSrc.height);
    for (final side in const [-1.0, 1.0]) {
      final tx = themed
          ? portal.center.dx + side * portal.width * 1.05
          : base.dx + side * destW * .22;
      final ty = themed
          ? portal.top + portal.height * .25
          : topLeftY + destH * .82;
      final flicker = .92 + .12 * math.sin(clock * 11.0 + side);
      canvas.drawImageRect(
        art.atlasFor('castle_torch'),
        tSrc,
        Rect.fromLTWH(
          tx - torchW * flicker / 2,
          ty - torchH * flicker,
          torchW * flicker,
          torchH * flicker,
        ),
        _fxPaint,
      );
    }

    if (!captured) {
      _fxPaint.color = const Color(0xffffffff);
      return;
    }

    // The level's banner rises up a pole above the gatehouse.
    if (themed && finish > .9) {
      final rise = _easeOutCubic(((finish - .9) / .9).clamp(0.0, 1.0));
      final flagClip = art.clips[castle.flag]!;
      final fSrc = flagClip.frames[flagClip.indexAt(clock)];
      final fh = portal.height * 1.05;
      final fw = fh * fSrc.width / fSrc.height;
      final bottom = portal.top + (topLeftY + destH * .24 - portal.top) * rise;
      _flagPaint.colorFilter = ColorFilter.mode(
        _bannerColors[(logic.level ~/ 2) % _bannerColors.length],
        BlendMode.modulate,
      );
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(topLeftX, topLeftY, topLeftX + destW, portal.top + 2),
      );
      canvas.drawImageRect(
        castleAtlas,
        fSrc,
        Rect.fromLTWH(base.dx - fw * flagClip.anchor.dx, bottom - fh, fw, fh),
        _flagPaint,
      );
      canvas.restore();
    }

    // Fireworks bursting over the towers.
    if (finish > 1.35) {
      _drawFireworks(canvas, castleDest, finish - 1.35, reveal);
    }

    // Sparkles and confetti.
    if (finish > .35) {
      final sparkClip = art.clips['sparkle']!;
      final confClip = art.clips['confetti']!;
      final sparkAtlas = art.atlasFor('sparkle');
      final confAtlas = art.atlasFor('confetti');
      for (var k = 0; k < 6; k++) {
        final phase = (clock * .9 + k * .17) % 1;
        final sx = topLeftX + destW * (.18 + (k / 5) * .64);
        final sy = topLeftY + destH * (.52 - phase * .45);
        final sSrc = sparkClip.frames[sparkClip.indexAt(clock + k * .2)];
        final sSize = destW * .11 * math.sin(phase * math.pi);
        if (sSize > 2) {
          canvas.drawImageRect(
            sparkAtlas,
            sSrc,
            Rect.fromCenter(
              center: Offset(sx, sy),
              width: sSize,
              height: sSize,
            ),
            _fxPaint,
          );
        }
        if (finish > 1.2 && k < 4) {
          final cSrc = confClip.frames[confClip.indexAt(clock + k * .15)];
          final cSize = destW * .18;
          canvas.drawImageRect(
            confAtlas,
            cSrc,
            Rect.fromCenter(
              center: Offset(
                topLeftX + destW * (.20 + k * .20),
                topLeftY + destH * (.20 + phase * .28),
              ),
              width: cSize,
              height: cSize,
            ),
            _fxPaint,
          );
        }
      }
    }
    _fxPaint.color = const Color(0xffffffff);
  }

  static const List<Color> _fireworkColors = [
    Color(0xffffd23a),
    Color(0xffff4f7a),
    Color(0xff4fd8ff),
    Color(0xff8cff5a),
    Color(0xffc87aff),
  ];

  /// Deterministic firework bursts (one every .55 s, matching the firework
  /// sound cue) above [area]; [t] is seconds since the first launch.
  void _drawFireworks(Canvas canvas, Rect area, double t, double alpha) {
    const period = .55;
    const life = 1.1;
    final first = math.max(0, ((t - life) / period).ceil());
    final last = (t / period).floor();
    for (var b = first; b <= last; b++) {
      final age = t - b * period;
      if (age < 0 || age > life) continue;
      final seed = b * 7919 + 13;
      final cx = area.left + area.width * (.18 + ((seed * 37) % 64) / 100);
      final cy = area.top + area.height * (.06 + ((seed * 53) % 18) / 100);
      final color = _fireworkColors[b % _fireworkColors.length];
      final k = age / life;
      final r = area.width * .16 * _easeOutCubic(math.min(1, age / .45));
      final fade = (1 - k) * alpha;
      _sparkPaint.color = color.withValues(alpha: fade);
      const n = 14;
      for (var i = 0; i < n; i++) {
        final a = i * 2 * math.pi / n + b;
        final x = cx + math.cos(a) * r;
        final y = cy + math.sin(a) * r + area.height * .05 * k * k;
        canvas.drawCircle(
          Offset(x, y),
          area.width * .009 * (1.4 - k),
          _sparkPaint,
        );
        canvas.drawCircle(
          Offset(cx + math.cos(a) * r * .62, y - math.sin(a) * r * .38),
          area.width * .006 * (1.2 - k),
          _sparkPaint,
        );
      }
      if (age < .18) {
        _sparkPaint.color = Color.fromRGBO(
          255,
          255,
          240,
          (1 - age / .18) * alpha,
        );
        canvas.drawCircle(Offset(cx, cy), area.width * .03, _sparkPaint);
      }
    }
  }

  void _enqueue({
    required double depth,
    required double sortBias,
    required ui.Image atlas,
    required Rect src,
    required double x,
    required double y,
    double? scale,
    double? scaleX,
    double? scaleY,
    double rotation = 0,
    required Offset anchor,
    Color color = const Color(0xffffffff),
  }) {
    final entry = _drawQueue.acquire();
    final sx = scaleX ?? scale ?? 1.0;
    final sy = scaleY ?? scale ?? 1.0;
    entry
      ..depth = depth
      ..sortBias = sortBias
      ..atlas = atlas
      ..src = src
      ..x = x
      ..y = y
      ..scaleX = sx
      ..scaleY = sy
      ..rotation = rotation
      ..anchorX = src.width * anchor.dx
      ..anchorY = src.height * anchor.dy
      ..color = color
      ..gateLabelText = null;
  }

  (double, double) _surroundFormation(
    int i,
    int count,
    double targetLane,
    double targetDepth,
    double clock, {
    required bool boss,
    required bool patrol,
  }) {
    final baseR = boss ? .44 : (patrol ? .26 : .34);
    const ringStep = .15;
    var remaining = i;
    var ring = 0;
    var ringCap = boss ? 10 : 9;
    while (remaining >= ringCap) {
      remaining -= ringCap;
      ring++;
      ringCap += 5;
    }
    final actualInRing = math
        .min(ringCap, count - (i - remaining))
        .clamp(1, 64);
    final angle =
        (remaining / actualInRing) * math.pi * 2 +
        ring * .42 +
        clock * (ring.isEven ? .30 : -.24);
    final radius =
        (baseR + ring * ringStep) * (.95 + .05 * math.sin(clock * 5.5 + i));
    // Lunge inward on this runner's own punch-extended frames.
    final engageAt = _engageBeat + (i % 6) * .012;
    final lunge = clock < engageAt
        ? 0.0
        : _impact(_attackPhase(clock - engageAt, i * .11)) * .06;
    final rl = (targetLane + math.cos(angle) * math.max(.06, radius - lunge))
        .clamp(-.92, .92);
    final rd = targetDepth + math.sin(angle) * (radius - lunge) * .045;
    return (rl, rd);
  }

  /// Round-blob slot [i] of a [count]-unit formation. With [reverseRows] the
  /// blob extends back toward the camera from [frontDepth] (player crowd);
  /// otherwise it extends away from [frontDepth] (enemy squads).
  /// Gold ring under the leader's feet and a crown bobbing over its head.
  void _addLeaderMarks(
    PerspectiveProjector projector,
    Offset pos,
    double depth,
    double unitH,
    double clock,
  ) {
    final pulse = .5 + .5 * math.sin(clock * 6);
    _addRing(
      _slotLane[0],
      depth,
      .085 + .012 * pulse,
      .0045 + .0008 * pulse,
      .75 + .25 * pulse,
      gold: true,
    );
    final crown = logic.art.clips['crown'];
    if (crown == null) return;
    final src = crown.frames.first;
    final w = unitH * .30;
    final bob = math.sin(clock * 9) * unitH * .015;
    _enqueue(
      depth: depth - .0001,
      sortBias: .55,
      atlas: logic.art.atlasFor('crown'),
      src: src,
      x: pos.dx,
      y: pos.dy - unitH * .74 + bob,
      scale: w / src.width,
      anchor: crown.anchor,
    );
  }

  /// How far the leader runs ahead of the crowd's front row (depth).
  static const double leaderGap = .010;

  /// Leader draw scale relative to a crowd runner.
  static const double leaderScale = 1.35;

  bool _hasLeader(bool bossSurround) => _renderedCount > 1 && !bossSurround;

  /// The leader's ground position (lane, depth), or null without a leader.
  (double, double)? get leaderSlot =>
      _renderedCount > 0 ? (_slotLane[0], _slotDepth[0]) : null;

  (double, double) _formation(
    int i,
    int count,
    double centerLane,
    double frontDepth, {
    bool reverseRows = false,
  }) {
    final spacing = logic.spacingScale;
    if (count <= 1) return (centerLane, frontDepth);
    final dr = CrowdFormation.depthRadius(count, spacing: spacing);
    final center = reverseRows ? frontDepth - dr : frontDepth + dr;
    final lane = CrowdFormation.clampCenterLane(
      centerLane,
      count,
      spacing: spacing,
    );
    final (l, d) = CrowdFormation.blobSlot(
      i,
      count,
      lane,
      center,
      spacing: spacing,
    );
    // Tiny per-unit jostle so the packing never looks machine-perfect.
    final jitterL = .006 * math.sin(i * 3.1);
    final jitterD = .0007 * math.cos(i * 2.3);
    return ((l + jitterL).clamp(-.92, .92), d + jitterD);
  }

  static double _smoothstep(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  static double _easeOutCubic(double t) {
    final inv = 1.0 - t.clamp(0.0, 1.0);
    return 1.0 - inv * inv * inv;
  }

  static double _easeInCubic(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * c;
  }

  static double _easeOutBack(double t) {
    final x = t.clamp(0.0, 1.0) - 1.0;
    const c1 = 1.70158;
    const c3 = c1 + 1.0;
    return 1.0 + c3 * x * x * x + c1 * x * x;
  }
}

class _ExitingRunner {
  bool active = false;
  double lane = 0;
  double depth = 0;
  double vLane = 0;
  double vDepth = 0;
  double age = 0;
  double duration = .42;
  int seed = 0;
}

class _PopDroplet {
  bool active = false;
  double lane = 0;
  double depth = 0;
  double vLane = 0;
  double vy = 0;
  double vDepth = 0;
  double age = 0;
  double duration = .42;
  bool boss = false;
  bool confetti = false;
}

class _PickupFx {
  bool active = false;
  double lane = 0;
  double at = 0;
  double age = 0;
  double duration = .62;
  bool diamond = false;
}

class _PopWave {
  bool active = false;
  double lane = 0;
  double depth = 0;
  double age = 0;
  double duration = .32;
  bool boss = false;
}

class _ShadowStamp {
  double x = 0;
  double y = 0;
  double width = 0;
  double opacity = 0;
}

class _DustStamp {
  Rect src = Rect.zero;
  double x = 0;
  double y = 0;
  double scale = 1;
  double opacity = 1;
}

class _ScreenBadge {
  const _ScreenBadge({
    required this.text,
    required this.point,
    required this.fontSize,
    this.enemy = false,
    this.pulse = 0,
    this.celebrate = false,
  });

  final String text;
  final Offset point;
  final double fontSize;
  final bool enemy;
  final double pulse;
  final bool celebrate;

  _ScreenBadge copyWith({Offset? point}) => _ScreenBadge(
    text: text,
    point: point ?? this.point,
    fontSize: fontSize,
    enemy: enemy,
    pulse: pulse,
    celebrate: celebrate,
  );
}

class _Splat {
  bool active = false;
  double lane = 0;
  double trackAt = 0;
  Color color = const Color(0xffffffff);
  double size = 1;
  double rotation = 0;
  int variant = 0;
  double age = 0;
}

class _RingDecal {
  bool gold = false;
  double lane = 0;
  double centerDepth = 0;
  double laneRadius = 0;
  double depthRadius = 0;
  double alpha = 0;
}
