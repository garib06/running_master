import 'package:flame_audio/bgm.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flame/sprite.dart';

import 'dart:math';

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flame_audio/flame_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_config.dart';
import '../utils/level_coin_tracker.dart';

enum RunState {
  loading,
  menu,
  ready,
  playing,
  levelComplete,
  paused,
  dying,
  gameOver,
}

enum SkinPurchaseResult { purchased, alreadyOwned, insufficientCoins }

enum LevelCoinBonusStatus { ready, loading, unavailable, claimed }

class FlappyGame extends FlameGame {
  RunState state = RunState.loading;
  final List<SpriteAnimationTicker> _birdAnimations = [];
  final Map<String, List<SpriteAnimation>> _birdSkinAnimations = {};
  final Set<String> _ownedBirdSkins = {'sunny'};
  final ValueNotifier<int> coinBalance = ValueNotifier(0);
  final ValueNotifier<int> economyRevision = ValueNotifier(0);
  final ValueNotifier<int> levelCoinCount = ValueNotifier(0);
  final ValueNotifier<LevelCoinBonusStatus> levelCoinBonusStatus =
      ValueNotifier(LevelCoinBonusStatus.ready);
  final LevelCoinTracker _levelCoinTracker = LevelCoinTracker();
  int _levelCompletionToken = 0;
  final List<_CoinPickup> _coinPickups = [];
  final List<_CoinFlight> _coinFlights = [];
  late SpriteAnimation coinAnimation;
  SpriteAnimation? _defaultDeathAnimation;
  SharedPreferences? _preferences;
  Future<void> _economySaveQueue = Future<void>.value();
  String _equippedBirdSkinId = 'sunny';

  static const defaultBirdSkinId = 'sunny';
  static const birdSkinPrices = {'bluebird': 5, 'pinkbird': 10};
  static const birdSkinNames = {
    'sunny': 'Sunny',
    'bluebird': 'Bluebird',
    'pinkbird': 'Peach',
  };

  String get equippedBirdSkinId => _equippedBirdSkinId;
  Set<String> get ownedBirdSkins => Set.unmodifiable(_ownedBirdSkins);
  bool ownsBirdSkin(String id) => _ownedBirdSkins.contains(id);
  bool isEquippedBirdSkin(String id) => _equippedBirdSkinId == id;
  int? priceForBirdSkin(String id) => birdSkinPrices[id];

  SpriteAnimation previewAnimationForBirdSkin(String id) =>
      _birdSkinAnimations[id]?[1] ?? _birdSkinAnimations[defaultBirdSkinId]![1];

  SpriteAnimationTicker previewTickerForBirdSkin(String id) =>
      previewAnimationForBirdSkin(id).createTicker();

  SpriteAnimationTicker createCoinTicker() => coinAnimation.createTicker();

  SkinPurchaseResult purchaseBirdSkin(String id) {
    final price = birdSkinPrices[id];
    if (price == null) return SkinPurchaseResult.insufficientCoins;
    if (_ownedBirdSkins.contains(id)) return SkinPurchaseResult.alreadyOwned;
    if (coinBalance.value < price) {
      return SkinPurchaseResult.insufficientCoins;
    }
    coinBalance.value -= price;
    _ownedBirdSkins.add(id);
    _notifyEconomyChanged();
    _queueEconomySave();
    _playSound('button');
    return SkinPurchaseResult.purchased;
  }

  void equipBirdSkin(String id) {
    if (!_ownedBirdSkins.contains(id) || !_birdSkinAnimations.containsKey(id)) {
      return;
    }
    if (_equippedBirdSkinId == id) return;
    _equippedBirdSkinId = id;
    _birdAnimations
      ..clear()
      ..addAll(_createBirdTickers(id));
    _birdAction = 0;
    _notifyEconomyChanged();
    _queueEconomySave();
    _playSound('button');
  }

  void _awardCoin(Vector2 origin) {
    coinBalance.value++;
    _levelCoinTracker.recordPickup();
    levelCoinCount.value = _levelCoinTracker.collected;
    _notifyEconomyChanged();
    _queueEconomySave();
    _coinFlights.add(_CoinFlight(origin.clone(), coinAnimation.createTicker()));
    if (_effectAnimations.length > 1) {
      _effects.add(
        _ArcadeEffect(
          1,
          _effectAnimations[1].createTicker(),
          Vector2(GameConfig.playerX, playerY),
          40,
        ),
      );
    }
    _playSound('coin_pickup');
    HapticFeedback.selectionClick();
  }

  void _notifyEconomyChanged() => economyRevision.value++;

  void _queueEconomySave() {
    final snapshot = jsonEncode({
      'coins': coinBalance.value,
      'unlocked': _ownedBirdSkins.toList()..sort(),
      'equipped': _equippedBirdSkinId,
    });
    _economySaveQueue = _economySaveQueue.then((_) async {
      final preferences = _preferences ?? await SharedPreferences.getInstance();
      _preferences = preferences;
      await preferences.setString('game_economy', snapshot);
    });
    unawaited(_economySaveQueue.catchError((_) {}));
  }

  void _restoreEconomy(SharedPreferences preferences) {
    final saved = preferences.getString('game_economy');
    if (saved == null) return;
    try {
      final data = jsonDecode(saved);
      if (data is! Map) return;
      coinBalance.value = (data['coins'] as num?)?.toInt() ?? 0;
      final unlocked = data['unlocked'];
      if (unlocked is List) {
        _ownedBirdSkins.addAll(unlocked.whereType<String>());
      }
      _ownedBirdSkins.add(defaultBirdSkinId);
      final equipped = data['equipped'];
      if (equipped is String && _ownedBirdSkins.contains(equipped)) {
        _equippedBirdSkinId = equipped;
      }
    } on FormatException {
      // Start with a clean wallet if a saved economy record is malformed.
    }
  }

  void _restoreLevelCheckpoint(SharedPreferences preferences) {
    int? savedLevel = preferences.getInt('saved_level_number');
    final legacyCheckpoint = preferences.getString('level_checkpoint');
    if (savedLevel == null && legacyCheckpoint != null) {
      try {
        final legacyData = jsonDecode(legacyCheckpoint);
        if (legacyData is Map && legacyData['level'] is num) {
          savedLevel = (legacyData['level'] as num).toInt();
        }
      } on FormatException {
        // Ignore the old checkpoint if it cannot be decoded.
      }
    }

    level = max(1, savedLevel ?? 1);
    levelProgress = 0;
    levelPoleTarget = _targetForLevel(level);
    if (savedLevel != null) {
      unawaited(preferences.setInt('saved_level_number', level));
    }
    if (legacyCheckpoint != null) {
      // Discard the old level, pole-count and target bundle. Only level is kept.
      unawaited(preferences.remove('level_checkpoint'));
    }
  }

  int _targetForLevel(int levelNumber) => levelNumber == 1
      ? minimumPolesPerLevel
      : minimumPolesPerLevel +
            _levelRandom.nextInt(
              maximumPolesPerLevel - minimumPolesPerLevel + 1,
            );

  Future<void> _saveLevelNumber() async {
    try {
      final preferences = _preferences ?? await SharedPreferences.getInstance();
      _preferences = preferences;
      await preferences.setInt('saved_level_number', level);
      await preferences.remove('level_checkpoint');
    } catch (_) {
      // Keep the current run playable if local progress cannot be saved.
    }
  }

  Future<void> _loadBirdSkin(String id, String path) async {
    final sheet = await images.load(path);
    const rates = [10.0, 16.0, 25.0, 12.0, 20.0, 12.5];
    _birdSkinAnimations[id] = List.generate(6, (row) {
      final frames = List.generate(
        8,
        (column) => Sprite(
          sheet,
          srcPosition: Vector2(column * 181.0, row * 181.0),
          srcSize: Vector2.all(181),
        ),
      );
      return SpriteAnimation.spriteList(
        frames,
        stepTime: 1 / rates[row],
        loop: row < 4,
      );
    });
  }

  List<SpriteAnimationTicker> _createBirdTickers(String id) {
    final animations =
        _birdSkinAnimations[id] ?? _birdSkinAnimations[defaultBirdSkinId]!;
    return [
      ...animations.map((animation) => animation.createTicker()),
      (id == defaultBirdSkinId ? _defaultDeathAnimation! : animations[5])
          .createTicker(),
    ];
  }

  int _birdAction = 0;
  final List<SpriteAnimation> _effectAnimations = [];
  final List<_ArcadeEffect> _effects = [];
  Sprite? _scoreBadge;
  final Map<String, AudioPool> _soundPools = {};
  final List<Offset> _trail = [];
  double _trailClock = 0;
  final Paint _ambientPaint = Paint();

  void _drawLiveAtmosphere(Canvas canvas) {
    if (state == RunState.loading) return;
    for (var i = 0; i < 14; i++) {
      final x = (i * 67.0 - _travel * .42) % 390 - 15;
      final y =
          110 +
          (i * 83.0) % max(120.0, groundTop - 140) +
          sin(_worldTime * 1.4 + i) * 8;
      _ambientPaint.color = const Color(0xfffff4bc)
          .withValues(alpha: .18 + .12 * (sin(_worldTime * 2 + i) + 1));
      canvas.drawCircle(Offset(x, y), i.isEven ? 1.5 : 2.3, _ambientPaint);
    }
    if (state == RunState.playing || state == RunState.paused) {
      for (var i = 0; i < _trail.length; i++) {
        final strength = (i + 1) / _trail.length;
        _ambientPaint.color = const Color(0xffffedab)
            .withValues(alpha: strength * .32);
        canvas.drawCircle(_trail[i], 1 + strength * 2, _ambientPaint);
      }
    }
  }

  double _runTime = 0;
  double _ambientPulse = 0;

  void _triggerFlapEffect() {
    // Every intentional tap restarts the strong wing stroke immediately.
    _birdAction = 2;
    _birdAnimations[2].reset();
    if (_effectAnimations.isEmpty) return;
    // Replace the previous puff instead of stacking opaque bursts on rapid taps.
    _effects.removeWhere((effect) => effect.row == 0);
    _effects.add(
      _ArcadeEffect(
        0,
        _effectAnimations[0].createTicker(),
        Vector2(GameConfig.playerX - 5, playerY + 18),
        46,
      ),
    );
  }

  void _triggerScoreEffect() {
    if (_effectAnimations.isEmpty) return;
    final row = score % 5 == 0 ? (score <= 25 ? score ~/ 5 + 1 : 7) : 1;
    _effects.removeWhere((effect) => effect.row != 0);
    _effects.add(
      _ArcadeEffect(
        row,
        _effectAnimations[row].createTicker(),
        Vector2(180, row == 1 ? 82 : 110),
        row == 1 ? 44 : 105,
      ),
    );
  }

  void _updateEffects(double dt) {
    for (final flight in _coinFlights) {
      flight.elapsed = min(_CoinFlight.duration, flight.elapsed + dt);
      flight.ticker.update(dt);
    }
    _coinFlights.removeWhere(
      (flight) => flight.elapsed >= _CoinFlight.duration,
    );
    for (final effect in _effects) {
      effect.ticker.update(dt);
      if (effect.row == 0) {
        effect.position.x -= GameConfig.speedFor(score) * dt * .25;
        effect.position.y += 24 * dt;
      }
    }
    _effects.removeWhere((effect) => effect.ticker.done());
  }

  void _drawEffects(Canvas canvas) {
    for (final effect in _effects) {
      effect.ticker.getSprite().render(
        canvas,
        position: effect.position - Vector2.all(effect.size / 2),
        size: Vector2.all(effect.size),
      );
    }
    for (final flight in _coinFlights) {
      final progress = (flight.elapsed / _CoinFlight.duration).clamp(0.0, 1.0);
      final eased = 1 - pow(1 - progress, 3).toDouble();
      final start = flight.start;
      const targetX = 42.0;
      const targetY = 24.0;
      final arc = sin(progress * pi) * 54;
      final x = start.x + (targetX - start.x) * eased;
      final y = start.y + (targetY - start.y) * eased - arc;
      final size = 34 * (1 - .28 * eased);
      final alpha = progress > .82
          ? ((1 - progress) / .18).clamp(0.0, 1.0)
          : 1.0;
      final paint = Paint()..color = Colors.white.withValues(alpha: alpha);
      flight.ticker.getSprite().render(
        canvas,
        position: Vector2(x - size / 2, y - size / 2),
        size: Vector2.all(size),
        overridePaint: paint,
      );
    }
  }

  final List<Sprite> _scenery = [];
  final Paint _sceneryPaint = Paint()..filterQuality = FilterQuality.medium;
  double _flapTime = 0;

  void _animateBird(double dt) {
    if (_birdAnimations.isEmpty) return;
    _flapTime = max(0, _flapTime - dt);
    final action = state == RunState.dying
        ? 6
        : state == RunState.playing
        ? (_flapTime > 0
              ? 2
              : physics.velocity > 120
              ? 3
              : 1)
        : 0;
    if (action != _birdAction) {
      _birdAction = action;
      _birdAnimations[action].reset();
    }
    _birdAnimations[action].update(dt);
  }

  final PlayerPhysics physics = PlayerPhysics();
  final ObstacleManager obstacles = ObstacleManager();
  double playerY = 0;
  double _worldTime = 0;
  double _travel = 0;
  double _rotation = 0;
  double _spawnTimer = 0;
  double _deathTimer = 0;
  double _shake = 0;
  int score = 0;
  static const minimumPolesPerLevel = 10;
  static const maximumPolesPerLevel = 15;
  final Random _levelRandom = Random();
  int level = 1;
  int levelProgress = 0;
  int levelPoleTarget = minimumPolesPerLevel;
  int get levelCompletionToken => _levelCompletionToken;

  int bestScore = 0;
  bool newBest = false;
  bool soundEnabled = true;
  bool musicEnabled = true;
  final Bgm _music = Bgm(audioCache: FlameAudio.audioCache);
  bool _musicLoaded = false;
  Future<void> _syncMusic() async {
    try {
      if (!musicEnabled ||
          state == RunState.paused ||
          state == RunState.loading) {
        await _music.pause();
      } else if (!_musicLoaded) {
        await _music.play('music/meadow-loop.wav', volume: .22);
        _musicLoaded = true;
      } else if (!_music.isPlaying) {
        await _music.resume();
      }
    } catch (error) {
      debugPrint('Music unavailable: $error');
    }
  }

  void toggleMusic() {
    musicEnabled = !musicEnabled;
    unawaited(_syncMusic());
    SharedPreferences.getInstance().then(
      (p) => p.setBool('music_enabled', musicEnabled),
    );
  }

  bool _resultSaved = false;
  double _scale = 1;
  double _worldHeight = 800;

  double get groundTop => _worldHeight - GameConfig.groundHeight;

  @override
  Color backgroundColor() => const Color(0xff28a9df);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await _music.initialize();
    _scoreBadge = Sprite(await images.load('ui/score-badge-frame.png'));
    final coinSheet = await images.load('animations/coin-spin-sheet-alpha.png');
    final coinCell = Vector2(coinSheet.width / 4, coinSheet.height / 2);
    coinAnimation = SpriteAnimation.spriteList(
      List.generate(
        8,
        (index) => Sprite(
          coinSheet,
          srcPosition: Vector2(
            (index % 4) * coinCell.x,
            (index ~/ 4) * coinCell.y,
          ),
          srcSize: coinCell,
        ),
      ),
      stepTime: .075,
    );
    final landscape = await images.load(
      'backgrounds/background-sheet-source.png',
    );
    const bands = [
      (0, 175),
      (175, 350),
      (350, 508),
      (508, 676),
      (676, 870),
      (940, 1024),
    ];
    for (final band in bands) {
      _scenery.add(
        Sprite(
          landscape,
          srcPosition: Vector2(0, band.$1.toDouble()),
          srcSize: Vector2(
            landscape.width.toDouble(),
            (band.$2 - band.$1).toDouble(),
          ),
        ),
      );
    }
    final effectSheet = await images.load('effects/jump-milestones-source.png');
    final cell = Vector2(effectSheet.width / 8, effectSheet.height / 8);
    for (var row = 0; row < 8; row++) {
      _effectAnimations.add(
        SpriteAnimation.spriteList(
          List.generate(
            8,
            (column) => Sprite(
              effectSheet,
              srcPosition: Vector2(column * cell.x, row * cell.y),
              srcSize: cell,
            ),
          ),
          stepTime: row == 0
              ? .05
              : row == 1
              ? .07
              : .11,
          loop: false,
        ),
      );
    }
    final impactSheet = await images.load('effects/jump-impact-source.png');
    // Measured source bands: generated atlas has extra vertical margins.
    SpriteAnimation effectBand(double top, double frameTime) =>
        SpriteAnimation.spriteList(
          List.generate(
            8,
            (column) => Sprite(
              impactSheet,
              srcPosition: Vector2(column * 271.5, top),
              srcSize: Vector2(271.5, 272),
            ),
          ),
          stepTime: frameTime,
          loop: false,
        );
    _effectAnimations[0] = effectBand(124, .04);
    _effectAnimations.add(effectBand(394, .055));
    await _loadBirdSkin('sunny', 'animations/bird-actions-source.png');
    await _loadBirdSkin('bluebird', 'characters/bluebird-actions.png');
    await _loadBirdSkin('pinkbird', 'characters/pinkbird-actions.png');
    final deathSheet = await images.load('animations/bird-death-source.png');
    final deathFrames = List.generate(
      16,
      (index) => Sprite(
        deathSheet,
        srcPosition: Vector2(
          (index % 4) * deathSheet.width / 4,
          (index ~/ 4) * deathSheet.height / 4,
        ),
        srcSize: Vector2(deathSheet.width / 4, deathSheet.height / 4),
      ),
    );
    _defaultDeathAnimation = SpriteAnimation.spriteList(
      deathFrames,
      stepTime: .07,
      loop: false,
    );
    try {
      await FlameAudio.audioCache.loadAll([
        'sfx/flap.wav',
        'sfx/score.wav',
        'sfx/hit.wav',
        'sfx/button.wav',
        'sfx/coin_pickup.wav',
        'sfx/bird_crash.wav',
      ]);
    } catch (_) {
      // The game remains playable if an audio backend is unavailable.
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      _preferences = preferences;
      bestScore = preferences.getInt('best_score') ?? 0;
      soundEnabled = preferences.getBool('sound_enabled') ?? true;
      musicEnabled = preferences.getBool('music_enabled') ?? true;
      _restoreEconomy(preferences);
      _restoreLevelCheckpoint(preferences);
    } catch (_) {
      bestScore = 0;
    }
    _birdAnimations
      ..clear()
      ..addAll(_createBirdTickers(_equippedBirdSkinId));
    for (final name in [
      'flap',
      'score',
      'hit',
      'button',
      'coin_pickup',
      'bird_crash',
      'milestone',
      'game_over',
      'new_best',
    ]) {
      try {
        _soundPools[name] = await FlameAudio.createPool(
          'sfx/$name.wav',
          minPlayers: 1,
          maxPlayers: 3,
        );
      } catch (_) {
        /* Playback falls back to the cached sound. */
      }
    }
    state = RunState.menu;
    overlays.add('menu');
    add(_InputLayer());
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    _scale = size.x / GameConfig.referenceWidth;
    _worldHeight = size.y / _scale;
    if (state == RunState.menu || state == RunState.ready) {
      playerY = _worldHeight * GameConfig.initialPlayerY;
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    final step = dt.clamp(0.0, .05);
    if (state == RunState.paused ||
        state == RunState.levelComplete ||
        state == RunState.gameOver) {
      return;
    }
    _animateBird(step);
    _updateEffects(step);
    if (state == RunState.playing) {
      _runTime += step;
      _trailClock += step;
      for (var i = 0; i < _trail.length; i++) {
        _trail[i] = _trail[i].translate(-GameConfig.speedFor(score) * step, 0);
      }
      if (_trailClock >= .045) {
        _trailClock = 0;
        _trail.add(Offset(GameConfig.playerX - 18, playerY + 3));
        if (_trail.length > 10) _trail.removeAt(0);
      }
      _ambientPulse += step;
      if (_ambientPulse >= 5.5) {
        _ambientPulse = 0;
        _effects.removeWhere((effect) => effect.row == 9);
        _effects.add(
          _ArcadeEffect(
            9,
            _effectAnimations[1].createTicker(),
            Vector2(180 + sin(_runTime * .7) * 95, _worldHeight * .2),
            34,
          ),
        );
      }
    }
    if (state != RunState.dying) {
      _worldTime += step;
      _travel +=
          (state == RunState.playing ? GameConfig.speedFor(score) : 35) * step;
    }
    final targetRotation = state == RunState.playing || state == RunState.dying
        ? (physics.velocity / 850).clamp(-.45, .7)
        : sin(_worldTime * 1.8) * .04;
    _rotation += (targetRotation - _rotation) * (1 - exp(-14 * step));
    if (state == RunState.menu || state == RunState.ready) {
      playerY =
          _worldHeight * GameConfig.initialPlayerY + sin(_worldTime * 2.7) * 7;
      return;
    }
    if (state == RunState.dying) {
      _deathTimer += step;
      playerY = min(
        groundTop - GameConfig.playerRadius,
        playerY + physics.velocity * step,
      );
      physics.step(step);
      _shake = max(0, _shake - step * 30);
      if (_deathTimer >= 1.16) {
        state = RunState.gameOver;
        _playSound(newBest ? 'new_best' : 'game_over');
        overlays.remove('ready');
        overlays.add('gameOver');
      }
      return;
    }
    if (state != RunState.playing) return;

    // Bounded substeps avoid tunnelling after a frame hitch.
    var remaining = step;
    while (remaining > 0 && state == RunState.playing) {
      final slice = min(remaining, 1 / 120);
      physics.step(slice);
      playerY += physics.velocity * slice;
      _movePipes(slice);
      _checkCollisions();
      remaining -= slice;
    }
    if (state == RunState.playing) {
      _spawnTimer += step;
      if (obstacles.pipes.isEmpty ||
          _spawnTimer >= GameConfig.pipeSpacing / GameConfig.speedFor(score)) {
        _spawnTimer = 0;
        final previous = obstacles.pipes.isEmpty
            ? _worldHeight * .48
            : obstacles.pipes.last.gapCenter;
        final pipe = obstacles.create(
          x: GameConfig.referenceWidth + GameConfig.pipeWidth,
          playableTop: 48,
          playableBottom: groundTop - 12,
          gapSize: GameConfig.gapFor(score),
          previousCenter: previous,
          speed: GameConfig.speedFor(score),
        );
        // Keep the collectible simple and centered in every safe opening.
        _coinPickups.add(
          _CoinPickup(
            Vector2(pipe.x + GameConfig.pipeWidth / 2, pipe.gapCenter),
            coinAnimation.createTicker(),
          ),
        );
      }
    }
  }

  void _movePipes(double dt) {
    final speed = GameConfig.speedFor(score);
    for (final pipe in obstacles.pipes) {
      pipe.x -= speed * dt;
    }
    for (final coin in _coinPickups) {
      coin.position.x -= speed * dt;
      coin.ticker.update(dt);
    }
    if (_effects.length < 5 &&
        obstacles.pipes.isNotEmpty &&
        _runTime > 1 &&
        _runTime % 1.4 < dt) {
      final pipe = obstacles.pipes.firstWhere(
        (p) => p.x > 40 && p.x < 350,
        orElse: () => obstacles.pipes.first,
      );
      if (pipe.x > 40 && pipe.x < 350) {
        final y = (pipe.gapCenter - pipe.gapSize * .28 - 18).clamp(
          20.0,
          groundTop - 30,
        );
        _effects.add(
          _ArcadeEffect(
            10,
            _effectAnimations[0].createTicker(),
            Vector2(pipe.x, y),
            24,
          ),
        );
      }
    }
    obstacles.pipes.removeWhere((pipe) => pipe.x + GameConfig.pipeWidth < -8);
    _coinPickups.removeWhere(
      (coin) => coin.collected || coin.position.x < -GameConfig.playerRadius,
    );
  }

  void _checkCollisions() {
    final radius = GameConfig.playerRadius;
    if (playerY - radius <= 0 || playerY + radius >= groundTop) {
      _die(Vector2(GameConfig.playerX, playerY < radius ? 0 : groundTop));
      return;
    }
    for (final pipe in obstacles.pipes) {
      final left = pipe.x - 3;
      final right = pipe.x + GameConfig.pipeWidth + 3;
      if (GameConfig.playerX + radius <= left ||
          GameConfig.playerX - radius >= right) {
        continue;
      }
      final gapTop = pipe.gapCenter - pipe.gapSize / 2 + 4;
      final gapBottom = pipe.gapCenter + pipe.gapSize / 2 - 4;
      if (playerY - radius < gapTop || playerY + radius > gapBottom) {
        final contactX = GameConfig.playerX.clamp(left, right).toDouble();
        final contactY = playerY - radius < gapTop
            ? playerY.clamp(0.0, gapTop).toDouble()
            : playerY.clamp(gapBottom, groundTop).toDouble();
        _die(Vector2(contactX, contactY));
        return;
      }
    }
    final collectRadius = radius + 12;
    for (final coin in _coinPickups) {
      final dx = GameConfig.playerX - coin.position.x;
      final dy = playerY - coin.position.y;
      if (dx * dx + dy * dy <= collectRadius * collectRadius) {
        coin.collected = true;
        _awardCoin(coin.position);
      }
    }
    _coinPickups.removeWhere((coin) => coin.collected);
    for (final pipe in obstacles.pipes) {
      if (!pipe.scored && pipe.x + GameConfig.pipeWidth < GameConfig.playerX) {
        pipe.scored = true;
        score++;
        levelProgress++;
        _triggerScoreEffect();
        final levelCompleted = levelProgress >= levelPoleTarget;
        _playSound(levelCompleted || score % 5 == 0 ? 'milestone' : 'score');
        HapticFeedback.selectionClick();
        if (levelCompleted) {
          _completeLevel();
          return;
        }
      }
    }
  }

  void _completeLevel() {
    if (state != RunState.playing) return;
    state = RunState.levelComplete;
    _levelCompletionToken++;
    levelCoinBonusStatus.value = LevelCoinBonusStatus.ready;
    overlays.remove('hud');
    overlays.remove('ready');
    overlays.add('levelComplete');
  }

  int? beginLevelCoinBonusClaim() {
    if (state != RunState.levelComplete ||
        levelCoinCount.value == 0 ||
        levelCoinBonusStatus.value == LevelCoinBonusStatus.loading ||
        levelCoinBonusStatus.value == LevelCoinBonusStatus.claimed) {
      return null;
    }
    levelCoinBonusStatus.value = LevelCoinBonusStatus.loading;
    return _levelCompletionToken;
  }

  bool grantLevelCoinBonus(int completionToken) {
    if (state != RunState.levelComplete ||
        completionToken != _levelCompletionToken ||
        levelCoinBonusStatus.value != LevelCoinBonusStatus.loading) {
      return false;
    }
    final bonus = _levelCoinTracker.claimDoubleBonus();
    if (bonus <= 0) return false;
    coinBalance.value += bonus;
    levelCoinBonusStatus.value = LevelCoinBonusStatus.claimed;
    _notifyEconomyChanged();
    _queueEconomySave();
    _playSound('coin_pickup');
    HapticFeedback.mediumImpact();
    return true;
  }

  void markLevelCoinBonusUnavailable(int completionToken) {
    if (state != RunState.levelComplete ||
        completionToken != _levelCompletionToken ||
        levelCoinBonusStatus.value != LevelCoinBonusStatus.loading) {
      return;
    }
    levelCoinBonusStatus.value = LevelCoinBonusStatus.unavailable;
  }

  void showNextLevel() {
    if (state != RunState.levelComplete) return;
    _effects.clear();
    _coinPickups.clear();
    _trail.clear();
    _trailClock = 0;
    _runTime = 0;
    _worldTime = 0;
    _travel = 0;
    _ambientPulse = 0;
    level++;
    levelProgress = 0;
    _levelCoinTracker.reset();
    levelCoinCount.value = 0;
    levelCoinBonusStatus.value = LevelCoinBonusStatus.ready;
    levelPoleTarget = _targetForLevel(level);
    unawaited(_saveLevelNumber());
    obstacles.reset();
    _spawnTimer = 0;
    _deathTimer = 0;
    _shake = 0;
    physics.reset();
    playerY = _worldHeight * GameConfig.initialPlayerY;
    _rotation = 0;
    _flapTime = 0;
    _birdAction = 0;
    for (final animation in _birdAnimations) {
      animation.reset();
    }
    state = RunState.ready;
    overlays.remove('levelComplete');
    overlays.add('ready');
    overlays.remove('hud');
    _playSound('button');
  }

  void _die(Vector2 contact) {
    if (state != RunState.playing) return;
    state = RunState.dying;
    _effects.clear();
    _runTime = 0;
    _ambientPulse = 0;
    if (_effectAnimations.length > 8) {
      _effects.add(
        _ArcadeEffect(8, _effectAnimations[8].createTicker(), contact, 62),
      );
    }
    _birdAction = 6;
    _birdAnimations[6].reset();
    // Remove upward momentum on impact so the reaction settles naturally.
    physics.velocity = max(0, physics.velocity * .25);
    overlays.remove('hud');
    _deathTimer = 0;
    _shake = 4;
    newBest = score > bestScore;
    if (newBest) bestScore = score;
    if (!_resultSaved) {
      _resultSaved = true;
      _saveResults();
    }
    HapticFeedback.mediumImpact();
    _playSound('bird_crash');
  }

  Future<void> _saveResults() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt('best_score', bestScore);
      await preferences.setInt(
        'games_played',
        (preferences.getInt('games_played') ?? 0) + 1,
      );
      await preferences.setInt(
        'total_score',
        (preferences.getInt('total_score') ?? 0) + score,
      );
    } catch (_) {}
  }

  void start() {
    _trail.clear();
    _coinPickups.clear();
    _trailClock = 0;
    _runTime = 0;
    _ambientPulse = 0;
    _effects.clear();
    _playSound('button');
    overlays.remove('menu');
    overlays.remove('gameOver');
    overlays.remove('levelComplete');
    overlays.remove('pause');
    overlays.remove('ready');
    score = 0;
    levelProgress = 0;
    _levelCoinTracker.reset();
    levelCoinCount.value = 0;
    levelCoinBonusStatus.value = LevelCoinBonusStatus.ready;
    levelPoleTarget = _targetForLevel(level);
    overlays.add('ready');
    state = RunState.ready;
    unawaited(_syncMusic());
    physics.reset();
    _flapTime = 0;
    _birdAction = 0;
    for (final animation in _birdAnimations) {
      animation.reset();
    }
    obstacles.reset();
    _spawnTimer = 0;
    _deathTimer = 0;
    _resultSaved = false;
    _shake = 0;
    playerY = _worldHeight * GameConfig.initialPlayerY;
  }

  void goHome() {
    _effects.clear();
    _coinPickups.clear();
    overlays.remove('hud');
    _playSound('button');
    overlays.remove('ready');
    overlays.remove('pause');
    overlays.remove('gameOver');
    overlays.remove('levelComplete');
    overlays.remove('store');
    overlays.remove('settings');
    overlays.add('menu');
    state = RunState.menu;
    obstacles.reset();
  }

  void openStore() {
    if (state != RunState.menu) return;
    overlays.remove('menu');
    overlays.remove('settings');
    overlays.add('store');
    _playSound('button');
  }

  void openSettings() {
    if (state != RunState.menu) return;
    overlays.remove('menu');
    overlays.remove('store');
    overlays.add('settings');
    _playSound('button');
  }

  void closeMenuSheet() {
    overlays.remove('store');
    overlays.remove('settings');
    if (state == RunState.menu) overlays.add('menu');
    _playSound('button');
  }

  void pause() {
    if (state != RunState.playing && state != RunState.ready) return;
    state = RunState.paused;
    unawaited(_syncMusic());
    overlays.remove('hud');
    _playSound('button');
    overlays.remove('ready');
    overlays.add('pause');
  }

  void resume() {
    if (state != RunState.paused) return;
    state = RunState.playing;
    unawaited(_syncMusic());
    overlays.add('hud');
    _playSound('button');
    overlays.remove('pause');
  }

  void toggleSound() {
    soundEnabled = !soundEnabled;
    if (soundEnabled) _playSound('button');
    SharedPreferences.getInstance().then(
      (p) => p.setBool('sound_enabled', soundEnabled),
    );
  }

  void handleTap(Vector2 point) {
    if (state == RunState.menu || state == RunState.levelComplete) return;
    if (state == RunState.playing &&
        point.x > GameConfig.referenceWidth - 64 &&
        point.y < 70) {
      pause();
      return;
    }
    if (state == RunState.ready) {
      overlays.remove('ready');
      state = RunState.playing;
      unawaited(_syncMusic());
      overlays.add('hud');
      physics.flap();
      _flapTime = .32;
      _triggerFlapEffect();
      _playSound('flap');
      return;
    }
    if (state == RunState.playing) {
      physics.flap();
      _flapTime = .32;
      _triggerFlapEffect();
      _playSound('flap');
    }
  }

  void _playSound(String name) {
    if (!soundEnabled) return;
    unawaited(_playCachedSound(name));
  }

  Future<void> _playCachedSound(String name) async {
    try {
      final pool = _soundPools[name];
      if (pool != null) {
        await pool.start(volume: name == 'hit' ? .65 : .6);
      } else {
        await FlameAudio.play('sfx/$name.wav', volume: .6);
      }
    } catch (error) {
      debugPrint('Sound playback unavailable: $error');
    }
  }

  @override
  void onRemove() {
    unawaited(_music.dispose());
    for (final pool in _soundPools.values) {
      unawaited(pool.dispose());
    }
    _soundPools.clear();
    coinBalance.dispose();
    economyRevision.dispose();
    levelCoinCount.dispose();
    levelCoinBonusStatus.dispose();
    super.onRemove();
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final size = this.size;
    if (size.x <= 0 || size.y <= 0) return;
    canvas.save();
    canvas.scale(_scale);
    _worldHeight = size.y / _scale;
    if (_shake > 0 && state == RunState.dying) {
      canvas.translate(sin(_deathTimer * 80) * _shake, 0);
    }
    _drawSky(canvas);
    _drawClouds(canvas);
    _drawMountains(canvas);
    _drawHills(canvas);
    _drawTrees(canvas);
    for (final pipe in obstacles.pipes) {
      _drawPipePair(canvas, pipe);
    }
    _drawCoinPickups(canvas);
    _drawLiveAtmosphere(canvas);
    _drawPlayer(canvas);
    _drawGround(canvas);
    _drawHud(canvas);
    _drawEffects(canvas);
    canvas.restore();
  }

  // Each illustrated band is a separate parallax layer. Alternating mirrored
  // tiles meet on identical edge pixels without a hard wrap discontinuity.
  void _drawLayer(
    Canvas canvas,
    int index,
    double top,
    double height,
    double speed, {
    bool feather = true,
  }) {
    if (_scenery.isEmpty) return;
    final sprite = _scenery[index];
    final width = height * sprite.srcSize.x / sprite.srcSize.y;
    final offset = (_travel * speed) % (width * 2);
    final bounds = Rect.fromLTWH(0, top, 360, height);
    canvas.save();
    canvas.clipRect(bounds);
    if (feather) canvas.saveLayer(bounds, Paint());
    for (var tile = -1; tile <= 3; tile++) {
      final left = tile * width - offset;
      if (left + width < 0 || left > 360) continue;
      canvas.save();
      canvas.translate(left + (tile.isOdd ? width : 0), top);
      if (tile.isOdd) canvas.scale(-1, 1);
      sprite.render(
        canvas,
        size: Vector2(width, height),
        overridePaint: _sceneryPaint,
      );
      canvas.restore();
    }
    if (feather) {
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.white, Colors.white],
            stops: [0, .22, 1],
          ).createShader(bounds),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _drawSky(Canvas canvas) {
    if (_scenery.isNotEmpty) {
      _scenery[0].render(
        canvas,
        size: Vector2(360, _worldHeight),
        overridePaint: _sceneryPaint,
      );
    }
  }

  void _drawClouds(Canvas canvas) =>
      _drawLayer(canvas, 1, _worldHeight * .12, _worldHeight * .24, .08);

  void _drawMountains(Canvas canvas) =>
      _drawLayer(canvas, 2, _worldHeight * .38, _worldHeight * .32, .15);

  void _drawHills(Canvas canvas) =>
      _drawLayer(canvas, 3, _worldHeight * .59, _worldHeight * .24, .3);

  void _drawTrees(Canvas canvas) =>
      _drawLayer(canvas, 4, groundTop - 140, 145, .55);

  void _drawPipePair(Canvas canvas, PipePairData pipe) {
    final left = pipe.x;
    final w = GameConfig.pipeWidth;
    final gapTop = pipe.gapCenter - pipe.gapSize / 2;
    final gapBottom = pipe.gapCenter + pipe.gapSize / 2;
    _drawSinglePipe(
      canvas,
      Rect.fromLTRB(left + 5, 0, left + w - 5, gapTop + 1),
      false,
    );
    _drawSinglePipe(
      canvas,
      Rect.fromLTRB(left + 5, gapBottom - 1, left + w - 5, groundTop),
      true,
    );
  }

  void _drawCoinPickups(Canvas canvas) {
    for (final coin in _coinPickups) {
      final sprite = coin.ticker.getSprite();
      final pulse = 1 + .06 * sin(_worldTime * 5 + coin.position.x * .04);
      sprite.render(
        canvas,
        position: coin.position - Vector2.all(13 * pulse),
        size: Vector2.all(26 * pulse),
      );
    }
  }

  void _drawSinglePipe(Canvas canvas, Rect body, bool lower) {
    if (body.height <= 0) return;
    final capH = 17.0;
    final bodyRect = lower
        ? Rect.fromLTRB(body.left, body.top + capH - 2, body.right, body.bottom)
        : Rect.fromLTRB(
            body.left,
            body.top,
            body.right,
            body.bottom - capH + 2,
          );
    final pipeRect = RRect.fromRectAndRadius(
      bodyRect,
      const Radius.circular(5),
    );
    final shader = const LinearGradient(
      colors: [
        Color(0xff3f861f),
        Color(0xff83c735),
        Color(0xff5ca426),
        Color(0xff39781c),
      ],
      stops: [0, .25, .68, 1],
    ).createShader(bodyRect);
    canvas.drawRRect(pipeRect, Paint()..shader = shader);
    canvas.drawRRect(
      pipeRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xff336c24),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          body.left + 9,
          bodyRect.top + 2,
          7,
          max(0, bodyRect.height - 4),
        ),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0x66d7f57d),
    );
    final cap = lower
        ? Rect.fromLTWH(body.left - 4, body.top, body.width + 8, capH)
        : Rect.fromLTWH(
            body.left - 4,
            body.bottom - capH,
            body.width + 8,
            capH,
          );
    final capR = RRect.fromRectAndRadius(cap, const Radius.circular(5));
    canvas.drawRRect(
      capR,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff4c9026), Color(0xffa1d64a), Color(0xff4f8e24)],
          stops: [.05, .38, 1],
        ).createShader(cap),
    );
    canvas.drawRRect(
      capR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xff336c24),
    );
    canvas.drawLine(
      Offset(cap.left + 7, cap.top + (lower ? 3 : cap.height - 3)),
      Offset(cap.right - 7, cap.top + (lower ? 3 : cap.height - 3)),
      Paint()
        ..color = const Color(0x99e1f696)
        ..strokeWidth = 2,
    );
  }

  void _drawPlayer(Canvas canvas) {
    if (state == RunState.menu ||
        state == RunState.loading ||
        state == RunState.ready) {
      return;
    }
    final x = GameConfig.playerX;
    final y = playerY == 0 ? _worldHeight * GameConfig.initialPlayerY : playerY;
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(_rotation);
    if (_birdAnimations.isNotEmpty) {
      _birdAnimations[_birdAction].getSprite().render(
        canvas,
        position: Vector2(-30, -30),
        size: Vector2.all(60),
      );
    }
    canvas.restore();
  }

  void _drawGround(Canvas canvas) => _drawLayer(
    canvas,
    5,
    groundTop,
    GameConfig.groundHeight,
    1,
    feather: false,
  );

  void _drawHud(Canvas canvas) {
    if (state == RunState.menu ||
        state == RunState.loading ||
        state == RunState.gameOver) {
      return;
    }
    _scoreBadge?.render(
      canvas,
      position: Vector2(128, 30),
      size: Vector2(104, 48),
    );
    _drawText(
      canvas,
      'LEVEL $level  ·  $levelProgress/$levelPoleTarget',
      const Offset(180, 14),
      13,
      const Color(0xffe87922),
      bold: true,
      stroke: true,
    );
    _drawText(
      canvas,
      score.toString().padLeft(2, '0'),
      const Offset(180, 54),
      26,
      const Color(0xffff8a22),
      bold: true,
      stroke: true,
    );
    if (state == RunState.ready) {
      _drawText(
        canvas,
        'Get Ready!',
        Offset(180, _worldHeight * .22),
        32,
        const Color(0xffffa12d),
        bold: true,
        stroke: true,
      );
      _drawText(
        canvas,
        'Tap to fly',
        Offset(180, _worldHeight * .29),
        19,
        Colors.white,
        bold: true,
        stroke: true,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset center,
    double size,
    Color color, {
    bool bold = false,
    bool stroke = false,
  }) {
    final strokePainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Fredoka',
          height: 1.1,
          fontSize: size,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = color == Colors.white
                ? const Color(0xff35647a)
                : const Color(0xfffff4ce),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (stroke) {
      strokePainter.paint(
        canvas,
        Offset(
          center.dx - strokePainter.width / 2,
          center.dy - strokePainter.height / 2,
        ),
      );
    }
    final builder = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Fredoka',
          height: 1.1,
          fontSize: size,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
          color: color,
          shadows: const [
            Shadow(
              color: Color(0x553c4a37),
              offset: Offset(0, 2),
              blurRadius: 2,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    builder.paint(
      canvas,
      Offset(center.dx - builder.width / 2, center.dy - builder.height / 2),
    );
  }
}

class _InputLayer extends PositionComponent
    with TapCallbacks, HasGameReference<FlappyGame> {
  @override
  Future<void> onLoad() async {
    size = game.size;
    position = Vector2.zero();
    priority = 100;
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    this.size = size;
  }

  @override
  void onTapDown(TapDownEvent event) {
    final scale = game.size.x / GameConfig.referenceWidth;
    game.handleTap(event.localPosition / scale);
  }
}

class _ArcadeEffect {
  _ArcadeEffect(this.row, this.ticker, this.position, this.size);
  final int row;
  final SpriteAnimationTicker ticker;
  final Vector2 position;
  final double size;
}

class _CoinFlight {
  _CoinFlight(this.start, this.ticker);

  static const duration = .9;
  final Vector2 start;
  final SpriteAnimationTicker ticker;
  double elapsed = 0;
}

class _CoinPickup {
  _CoinPickup(this.position, this.ticker);
  final Vector2 position;
  final SpriteAnimationTicker ticker;
  bool collected = false;
}
