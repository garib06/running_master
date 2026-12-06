import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../levels/level_definition.dart';
import 'runner_geometry.dart';
import '../running_master_game.dart';

/// The track is stationary in world space. Forward is negative Z.
class RunnerWorldAxes {
  const RunnerWorldAxes._();

  // The rear camera projects positive world X to screen left.
  static double sceneX(double logicalX) => -logicalX;
}

class RunnerWorld {
  RunnerWorld(this.game) {
    _configureLighting();
    scene.add(_level);
    scene.add(_players.node);
    scene.add(_playerLimbs.node);
    scene.add(_enemies.node);
    scene.add(_enemyLimbs.node);
    scene.add(_shadows.node);
    scene.add(_dust.node);
    scene.add(_sparkles.node);
    scene.add(_impacts.node);
    synchronize(0);
  }

  RunnerWorld.portrait(this.game) {
    _configureLighting(portrait: true);
    scene.add(_players.node);
    scene.add(_playerLimbs.node);
    scene.add(_shadows.node);
    camera
      ..position = vm.Vector3(0, 2.0, -7.8)
      ..target = vm.Vector3(0, 1.05, .32)
      ..fovRadiansY = 34 * math.pi / 180;
    animatePortrait(0);
  }

  void animatePortrait(double seconds) {
    _players.beginFrame();
    _playerLimbs.beginFrame();
    _shadows.beginFrame();
    _setPlayerColor();
    for (final side in [-1, 1]) {
      _runner(
        _players,
        side * 1.79,
        .3,
        .82,
        0,
        moving: false,
        attacking: false,
      );
      _runner(
        _players,
        side * 1.10,
        .73,
        .80,
        0,
        moving: false,
        attacking: false,
      );
    }
    _runner(_players, 0, -.29, .90, 0, moving: false, attacking: false);
    _players.endFrame();
    _playerLimbs.endFrame();
    _shadows.endFrame();
  }

  void _setPlayerColor() {
    if (_paintedSkin == game.selectedSkin) return;
    _paintedSkin = game.selectedSkin;
    final color = RunningMasterGame.skinColors[game.selectedSkin]!;
    _playerMaterial.baseColorFactor = vm.Vector4(
      _linear((color >> 16) & 255),
      _linear((color >> 8) & 255),
      _linear(color & 255),
      1,
    );
  }

  final RunningMasterGame game;
  final scene = Scene();
  final camera = PerspectiveCamera(fovFar: 175);
  final _level = Node(name: 'Level geometry');
  final _gateLabels = <WorldLabel>[];
  final _features = <_TrackFeature>[];
  final _cube = CuboidGeometry(vm.Vector3.all(1));
  final _sphere = SphereGeometry(radius: .5, segments: 24, rings: 16);
  final _cylinder = CylinderGeometry();
  late final _capsule = buildRunnerCapsule().build();
  late final _playerLimbs = _Batch(_capsule, _playerMaterial);
  late final _enemyLimbs = _Batch(_capsule, _paint(0xef4444, roughness: .22));
  late final _playerMaterial = _paint(0x168cf5, roughness: .20);
  late final _players = _Batch(_sphere, _playerMaterial);
  late final _enemies = _Batch(_sphere, _paint(0xef4444, roughness: .22));
  late final _shadows = _Batch(
    buildRunnerShadow().build(),
    _paint(0x41376b, roughness: 1)..alphaMode = AlphaMode.blend,
  );
  late Node _doorLeft;
  late Node _doorRight;
  late Node _flag;
  late final _dust = _Batch(_sphere, _paint(0xf9ecff, roughness: 1));
  late final _sparkles = _Batch(
    _sphere,
    _paint(0xffed83, roughness: .22)
      ..emissiveFactor = vm.Vector4(.75, .42, .06, 1),
  );
  late final _impacts = _Batch(
    _sphere,
    UnlitMaterial()
      ..baseColorFactor = vm.Vector4(1, .72, .10, 1)
      ..alphaMode = AlphaMode.blend,
  );
  double _effectStart = -10;
  double _damageStart = -10;
  int _lastCoins = 0;
  int _lastCombatHit = 0;
  int _lastLogicalCount = 0;
  int _seenCrowdChange = 0;
  int _joinCount = 0;
  final _fallen = <(double, double, double)>[];
  int _serial = -1;
  String? _paintedSkin;
  int _previousCount = 0;
  double _growthStart = 0;
  double _joinStart = -10;
  double _lastX = 0;
  double _steeringLean = 0;
  int renderedCount = 0;
  final labels = <WorldLabel>[];

  static PhysicallyBasedMaterial _paint(
    int rgb, {
    double roughness = .55,
    double alpha = 1,
  }) {
    return PhysicallyBasedMaterial()
      ..baseColorFactor = vm.Vector4(
        _linear((rgb >> 16) & 255),
        _linear((rgb >> 8) & 255),
        _linear(rgb & 255),
        alpha,
      )
      ..roughnessFactor = roughness
      ..metallicFactor = 0
      ..clearcoat = roughness < .4 ? .75 : .15
      ..clearcoatRoughness = .16;
  }

  void _configureLighting({bool portrait = false}) {
    _shadows.node.shadowCastingMode = ShadowCastingMode.off;
    scene.environmentIntensity = .72;
    scene.directionalLight = DirectionalLight(
      direction: vm.Vector3(-.65, -1, portrait ? .8 : -.8),
      color: vm.Vector3(1, .97, .91),
      intensity: 2.3,
      castsShadow: !portrait && game.graphics == RunnerGraphics.high,
      shadowCascadeCount: 1,
      shadowMaxDistance: 26,
      shadowMapResolution: 1024,
      shadowSoftness: .12,
      shadowFilter: DirectionalShadowFilter.bilinearPcf,
      contactShadows: !portrait && game.graphics == RunnerGraphics.high,
    );
    final fill = Node()
      ..addComponent(
        DirectionalLightComponent.aimed(
          DirectionalLight(color: vm.Vector3(.40, .78, 1), intensity: .75),
          vm.Vector3(.8, -.3, portrait ? -.6 : .6),
        ),
      );
    scene.add(fill);
  }

  static double _linear(int value) {
    final s = value / 255;
    return s <= .04045
        ? s / 12.92
        : math.pow((s + .055) / 1.055, 2.4).toDouble();
  }

  Node _piece(
    Node parent,
    Geometry geometry,
    Material material,
    double x,
    double y,
    double z,
    double w,
    double h,
    double d,
  ) {
    final node = Node(mesh: Mesh(geometry, material))
      ..position = vm.Vector3(x, y, z)
      ..scale = vm.Vector3(w, h, d);
    parent.add(node);
    return node;
  }

  void _buildLevel() {
    _level.removeAll();
    _gateLabels.clear();
    _features.clear();
    final length = game.trackLength;
    final trim = _paint(0xffc928, roughness: .31);
    final purple = _paint(0x7949d5, roughness: .32);
    final stone = _paint(
      [0xffe1c1, 0xe6f4ff, 0xf5dfac, 0xcac5ef][game.themeIndex],
    );
    final dark = _paint(0x433887);

    final road = _paint(
      [0xd7a6d8, 0xaecde5, 0x9ad5c3, 0x7971ba][game.themeIndex],
    );
    final roadCenter = -length / 2;
    _piece(_level, _cube, road, 0, -.18, roadCenter, 9.6, .36, length + 40);
    for (final side in [-1, 1]) {
      _piece(
        _level,
        _cube,
        purple,
        side * 4.9,
        .08,
        roadCenter,
        .34,
        .34,
        length + 40,
      );
      _piece(
        _level,
        _cube,
        trim,
        side * 4.7,
        .15,
        roadCenter,
        .10,
        .12,
        length + 40,
      );
    }
    final stripes = _Batch(_cube, _paint(0xe1c9f2));
    for (var i = -6; i < (length + 20) / 3; i++) {
      stripes.add(_matrix(0, .008, -i * 3.0, 9.35, .012, .65));
    }
    _level.add(stripes.node);
    final terrain = _paint(
      [0xba9b91, 0xdcecf3, 0x64b5a0, 0x394d63][game.themeIndex],
      roughness: .85,
    );
    _piece(_level, _cube, terrain, 0, -.55, roadCenter, 100, .4, length + 60);
    final landscape = _Batch(
      game.themeIndex == 0
          ? _cube
          : game.themeIndex == 1
          ? CylinderGeometry(topRadius: 0, bottomRadius: .5)
          : _sphere,
      _paint([0x8b8cbd, 0x9db9d7, 0x37ac7b, 0x4a7183][game.themeIndex]),
    );
    final trunks = _Batch(_cylinder, _paint(0x80624c));
    final details = _Batch(
      _cube,
      _paint(game.themeIndex == 3 ? 0xffdc90 : 0xcbefff),
    );
    for (var i = 0; i < 40; i++) {
      final side = i.isEven ? -1.0 : 1.0;
      final x = side * (8.0 + i % 3);
      final z = -i * 6.0;
      if (game.themeIndex == 0) {
        final h = 3.0 + i % 4;
        landscape.add(_matrix(x, h / 2 - .3, z, 2.2, h, 2));
        for (var row = 0; row < 3; row++) {
          details.add(_matrix(x, .5 + row * .8, z + 1.02, 1.6, .18, .04));
        }
      } else if (game.themeIndex == 1) {
        landscape.add(_matrix(x, 2.2, z, 5, 5, 5));
      } else {
        trunks.add(_matrix(x, .85, z, .3, 2.3, .3));
        landscape.add(
          _matrix(x, 2.2, z, 3.2, game.themeIndex == 2 ? 1.1 : 2.4, 2.4),
        );
        if (game.themeIndex == 3) {
          details.add(_matrix(x, 1.2, z + .4, .3, .4, .3));
        }
      }
    }
    _level.add(landscape.node);
    _level.add(trunks.node);
    _level.add(details.node);

    for (var i = 0; i < game.definition.events.length; i++) {
      final event = game.definition.events[i];
      final depth = -event.at * length;
      final x = RunnerWorldAxes.sceneX(
        (event.lane ?? 0) * RunningMasterGame.laneWidth,
      );
      final group = Node(name: event.kind.name)
        ..position = vm.Vector3(x, 0, depth);
      _level.add(group);
      Node? rotatingBar;
      final gatePanels = <Node>[];
      final gateLabels = <WorldLabel>[];
      switch (event.kind) {
        case LevelEventKind.gate:
          group.position = vm.Vector3(0, 0, depth);
          final gateHeight = 2.25 * game.gateScale;
          for (final side in [-1, 1]) {
            final label = side < 0 ? event.label : event.altLabel!;
            final color = label.startsWith('+')
                ? 0x32ce68
                : label.startsWith('×')
                ? 0x22a5fa
                : 0xe63f67;
            final panelX = RunnerWorldAxes.sceneX(side * 2.25);
            final panel = Node()..position = vm.Vector3(panelX, 0, 0);
            group.add(panel);
            gatePanels.add(panel);
            _piece(
              panel,
              _cube,
              _paint(color, roughness: .19, alpha: .92),
              0,
              gateHeight / 2 + .15,
              0,
              4.33,
              gateHeight,
              .18,
            );
            _piece(
              panel,
              _cube,
              _paint(0xb7faff),
              0,
              gateHeight + .17,
              .08,
              4.33,
              .075,
              .075,
            );
            final frame = _paint(color, roughness: .18)
              ..emissiveFactor = vm.Vector4(.08, .12, .10, 1);
            _piece(panel, _cube, frame, 0, .17, .20, 4.33, .09, .09);
            for (final edgeX in [-2.10, 2.10]) {
              _piece(
                panel,
                _cube,
                frame,
                edgeX,
                gateHeight / 2 + .15,
                .13,
                .065,
                gateHeight,
                .09,
              );
            }
            final gateLabel = WorldLabel(
              label,
              vm.Vector3(panelX, gateHeight / 2 + .15, depth + .24),
              index: i,
              badge: true,
            );
            _gateLabels.add(gateLabel);
            gateLabels.add(gateLabel);
          }
          for (final postX in [-4.52, 0.0, 4.52]) {
            _piece(group, _cylinder, purple, postX, 1.20, .34, .44, 2.52, .44);
            _piece(group, _cylinder, trim, postX, .14, .34, .64, .28, .64);
            _piece(group, _cylinder, trim, postX, 2.46, .34, .56, .16, .56);
            _piece(group, _sphere, trim, postX, 2.72, .34, .66, .66, .66);
          }
        case LevelEventKind.hazard:
          _piece(group, _cylinder, purple, 0, .51, 0, .45, 1.02, .45);
          _piece(group, _sphere, trim, 0, 1.06, 0, .52, .40, .52);
          rotatingBar = Node()..position = vm.Vector3(0, .68, 0);
          group.add(rotatingBar);
          final bar = _piece(
            rotatingBar,
            _cylinder,
            _paint(0xfff5ef, roughness: .25),
            0,
            0,
            0,
            .25,
            2.9,
            .25,
          );
          bar.rotation = vm.Quaternion.axisAngle(
            vm.Vector3(0, 0, 1),
            math.pi / 2,
          );
          final tip = _cylinder;
          final coral = _paint(0xff4c5a);
          for (var tipIndex = -3; tipIndex <= 3; tipIndex++) {
            final stripe = _piece(
              rotatingBar,
              tip,
              coral,
              tipIndex * .40,
              0,
              0,
              .265,
              .20,
              .265,
            );
            stripe.rotation = vm.Quaternion.axisAngle(
              vm.Vector3(0, 0, 1),
              math.pi / 2,
            );
          }
        case LevelEventKind.coins:
        case LevelEventKind.diamonds:
          rotatingBar = Node()..position = vm.Vector3(0, .66, 0);
          group.add(rotatingBar);
          final gem = event.kind == LevelEventKind.diamonds;
          final pickup = _piece(
            rotatingBar,
            gem ? _sphere : _cylinder,
            gem ? _paint(0x50e4ff) : trim,
            0,
            0,
            0,
            .56,
            .14,
            .56,
          );
          if (!gem) {
            final relief = _paint(0xffe77b, roughness: .20);
            for (final face in [-1, 1]) {
              for (var point = 0; point < 5; point++) {
                final a = point * math.pi * 2 / 5;
                final emboss = _piece(
                  rotatingBar,
                  _sphere,
                  relief,
                  math.sin(a) * .082,
                  math.cos(a) * .082,
                  face * .084,
                  .095,
                  .19,
                  .032,
                );
                emboss.rotation = vm.Quaternion.axisAngle(
                  vm.Vector3(0, 0, 1),
                  -a,
                );
              }
            }
          }
          pickup.rotation = vm.Quaternion.axisAngle(
            vm.Vector3(1, 0, 0),
            math.pi / 2,
          );
        case LevelEventKind.enemy:
        case LevelEventKind.boss:
          break;
      }
      _features.add(
        _TrackFeature(
          group,
          rotatingBar,
          event,
          gatePanels: gatePanels,
          gateLabels: gateLabels,
        ),
      );
    }

    _level.add(_buildCastle(length));
    for (var row = 0; row < 2; row++) {
      for (var col = 0; col < 10; col++) {
        _piece(
          _level,
          _cube,
          (row + col).isEven ? dark : stone,
          (col - 4.5) * .9,
          .02,
          -length + row * .65,
          .9,
          .022,
          .65,
        );
      }
    }
  }

  Node _buildCastle(double length) {
    final stone = _paint(
      [0xffe1c1, 0xe6f4ff, 0xf5dfac, 0xcac5ef][game.themeIndex],
    );
    final trim = _paint(0xffc928, roughness: .25);
    final purple = _paint(0x7949d5, roughness: .3);
    final dark = _paint(0x433887);
    final castleBlue = _paint(0x2587ed, roughness: .24);
    final window = _paint(0x81dfff, roughness: .18);
    final castle = Node(name: 'Castle')
      ..position = vm.Vector3(0, 0, -length - 8);

    _piece(castle, _cube, stone, 0, .15, 0, 10, .3, 4);
    for (final side in [-1, 1]) {
      _piece(castle, _cube, trim, side * 1.55, 1.6, .82, .22, 3.2, .26);
      _piece(castle, _cube, trim, side * 3.65, 3.8, .12, 2.15, .18, 2.15);
      for (var row = 0; row < 3; row++) {
        _piece(
          castle,
          _cube,
          window,
          side * 3.65,
          .9 + row * .85,
          1.14,
          .42,
          .55,
          .08,
        );
      }
    }
    for (final side in [-1, 1]) {
      _piece(castle, _cube, stone, side * 3.06, 1.5, 0, 3.6, 3, 1.8);
      _piece(castle, _cube, window, side * 3.06, 2.02, .925, .75, 1.22, .07);
      _piece(castle, _cube, castleBlue, side * 3.06, 1.15, .99, .09, 2.28, .08);
      _piece(castle, _cube, castleBlue, side * 3.06, 2.02, 1, .90, .09, .08);
      _piece(castle, _cylinder, stone, side * 3.65, 2, .12, 2.0, 4, 2.0);
      _piece(
        castle,
        CylinderGeometry(topRadius: 0, bottomRadius: .5),
        purple,
        side * 3.65,
        4.65,
        .12,
        2.35,
        1.6,
        2.35,
      );
      for (var i = 0; i < 3; i++) {
        _piece(
          castle,
          _cube,
          stone,
          side * (1.55 + i * .85),
          3.13,
          .6,
          .52,
          .52,
          .65,
        );
      }
    }
    _piece(castle, _cube, stone, 0, 3.57, -.1, 3.6, 1.2, 1.8);
    _piece(castle, _cube, castleBlue, 0, 3.58, .84, 2.1, .14, .1);
    _doorLeft = _piece(castle, _cube, dark, -.66, 1.35, .64, 1.30, 2.7, .22);
    _doorRight = _piece(castle, _cube, dark, .66, 1.35, .64, 1.30, 2.7, .22);
    _piece(castle, _cylinder, castleBlue, 0, 4.62, 0, .12, 2.5, .12);
    _piece(castle, _cylinder, trim, 0, 3.37, .7, .2, .15, .2);
    _flag = _piece(
      castle,
      _cube,
      _paint(0xf2425d),
      .58,
      4.13,
      0,
      1.20,
      .70,
      .05,
    );
    return castle;
  }

  RunnerWorld.castlePreview(this.game) {
    _configureLighting(portrait: true);
    scene.add(_buildCastle(-8));
    camera
      ..position = vm.Vector3(8, 7, 17)
      ..target = vm.Vector3(0, 2.3, 0)
      ..fovRadiansY = 35 * math.pi / 180;
  }

  void synchronize(double dt) {
    if (_serial != game.runSerial) {
      _serial = game.runSerial;
      final graphics = game.graphics;
      scene.renderQuality
        ..tier = switch (graphics) {
          RunnerGraphics.low => RenderQualityTier.low,
          RunnerGraphics.automatic ||
          RunnerGraphics.medium => RenderQualityTier.medium,
          RunnerGraphics.high => RenderQualityTier.high,
        }
        ..adaptive = graphics == RunnerGraphics.automatic
        ..minRenderScale = graphics == RunnerGraphics.automatic ? .55 : .62;
      scene.renderScale = switch (graphics) {
        RunnerGraphics.low => .70,
        RunnerGraphics.medium => .85,
        RunnerGraphics.automatic => .78,
        RunnerGraphics.high => 1,
      };
      _setPlayerColor();
      _buildLevel();
      _previousCount = game.crowdCount;
      renderedCount = math.min(game.crowdCount, 8);
      _lastLogicalCount = game.crowdCount;
      _seenCrowdChange = game.crowdChangeSerial;
      _lastCoins = game.coins;
      _fallen.clear();
    }
    final ownX = RunnerWorldAxes.sceneX(game.crowdX);
    final ownZ = -game.distance;
    final targetLean = dt > 0
        ? ((ownX - _lastX) / dt * -.025).clamp(-.14, .14)
        : 0.0;
    _steeringLean += (targetLean - _steeringLean) * (1 - math.exp(-10 * dt));
    _lastX = ownX;
    final clock = game.animationTime;
    camera
      ..fovRadiansY = (game.cameraFov + 10) * math.pi / 180
      ..position = vm.Vector3(0, game.cameraHeight + .45, ownZ + 12.0)
      ..target = vm.Vector3(0, .35, ownZ - 9.0);
    final liveCount = math.min(game.crowdCount, 8);
    if (liveCount != renderedCount) {
      _previousCount = renderedCount;
      _growthStart = clock;
      renderedCount = liveCount;
    }
    final fighting = game.opponent != null;
    final moving =
        (game.state == RunnerState.ready ||
            (game.state == RunnerState.running && game.progress < 1)) &&
        !fighting;
    final finish = game.captureTime;
    final opening = ((finish - .65) / 1.65).clamp(0.0, 1.0);
    final capture = game.captureTime;
    final gateOpen = ((capture - .08) / .95).clamp(0.0, 1.0);
    _doorLeft.position = vm.Vector3(-.66 - gateOpen * 1.08, 1.35, .64);
    _doorRight.position = vm.Vector3(.66 + gateOpen * 1.08, 1.35, .64);
    _flag.position = vm.Vector3(.58, 4.13 + gateOpen * 1.29, 0);
    _flag.rotation = vm.Quaternion.axisAngle(
      vm.Vector3(0, 1, 0),
      math.sin(clock * 3) * .24,
    );

    _players.beginFrame();
    _playerLimbs.beginFrame();
    _enemies.beginFrame();
    _enemyLimbs.beginFrame();
    _shadows.beginFrame();
    _dust.beginFrame();
    _sparkles.beginFrame();
    _impacts.beginFrame();
    if (game.coins > _lastCoins || game.gateEffect > .30) {
      _effectStart = clock;
    }
    if (_seenCrowdChange != game.crowdChangeSerial) {
      _seenCrowdChange = game.crowdChangeSerial;
      if (game.crowdChangeDelta > 0) {
        _joinStart = game.crowdChangeTime;
        _joinCount = math.min(4, game.crowdChangeDelta);
      }
    }
    if (game.crowdCount < _lastLogicalCount) {
      _damageStart = clock;
      for (
        var i = 0;
        i < math.min(3, _lastLogicalCount - game.crowdCount);
        i++
      ) {
        _fallen.add((ownX + (i - 1) * .65, ownZ, clock));
      }
    }
    _lastCoins = game.coins;
    _lastLogicalCount = game.crowdCount;
    _fallen.removeWhere((f) => clock - f.$3 > .65);
    for (final f in _fallen) {
      final age = (clock - f.$3) / .65;
      _runner(
        _players,
        f.$1,
        f.$2 + age,
        1 - age * .65,
        clock,
        moving: false,
        attacking: false,
        collapse: age,
      );
    }
    final effectAge = clock - _effectStart;
    if (effectAge < .7 && !fighting) {
      final age = effectAge / .7;
      for (var i = 0; i < 8; i++) {
        final angle = i * 2.4;
        final radius = .10 + .20 * math.sin(age * math.pi);
        _sparkles.add(
          _matrix(
            ownX + math.cos(angle) * age * 2.3,
            .2 + math.sin(age * math.pi) * 1.8,
            ownZ - 1.5 + math.sin(angle) * age * 1.8,
            radius,
            radius * 2.2,
            radius,
          ),
        );
      }
    }
    final joinAge = clock - _joinStart;
    if (joinAge >= 0 && joinAge < .8) {
      final t = joinAge / .8;
      for (var j = 0; j < _joinCount; j++) {
        final side = j.isEven ? -1.0 : 1.0;
        _runner(
          _players,
          ownX + side * (3.0 - 2.4 * t),
          ownZ + 2.5 - j * .35,
          math.sin(t * math.pi) * .85,
          clock + j * .12,
          moving: true,
          attacking: false,
        );
      }
    }
    labels.clear();
    final center = ownX * (1 - opening);
    for (var i = 0; i < renderedCount; i++) {
      final (x, z) = _formation(
        i,
        renderedCount,
        center,
        ownZ + 2.0 - opening * 10.0,
      );
      final scale =
          game.visualScale *
          (i < _previousCount
              ? 1.0
              : ((clock - _growthStart - (i - _previousCount) * .025) / .24)
                    .clamp(.01, 1.0));
      _runner(
        _players,
        x,
        z,
        scale,
        (fighting
                ? math.max(0, game.combatTime - .3)
                : clock * game.animationSpeed) +
            i * .105,
        moving: moving || (finish > .65 && finish < 2.4),
        attacking: fighting && game.combatTime > .3,
        cheer: finish > 2.4,
      );
      if (moving && i < 9 && i % 2 == 0) {
        final age = (clock * 4.7 + i * .31) % 1;
        final radius = .40 * math.sin(math.pi * age);
        _dust.add(
          _matrix(
            x + .22 * math.sin(i.toDouble()),
            .03 + .20 * age,
            z + .48 + age * 1.1,
            radius,
            radius * .72,
            radius,
          ),
        );
      }
    }

    for (var i = 0; i < _features.length; i++) {
      final feature = _features[i];
      final event = feature.event;
      final eventZ = -event.at * game.trackLength;
      final active = identical(game.opponent, event);
      // Move consumed objects underground. Their GPU resources stay pooled.
      final behind = i < game.encounterIndex;
      final featurePosition = feature.node.position;
      final passed =
          behind ||
          (event.kind != LevelEventKind.enemy &&
              event.kind != LevelEventKind.boss &&
              game.progress > event.at + .035);
      if (behind && feature.consumedAt == null) feature.consumedAt = clock;
      final gateAge = feature.consumedAt == null
          ? 0.0
          : clock - feature.consumedAt!;
      final keepGateVisible =
          event.kind == LevelEventKind.gate && behind && gateAge < .42;
      for (
        var panelIndex = 0;
        panelIndex < feature.gatePanels.length;
        panelIndex++
      ) {
        final logicalSide = panelIndex == 0 ? -1.0 : 1.0;
        final panelX = RunnerWorldAxes.sceneX(logicalSide * 2.25);
        final collapse = keepGateVisible
            ? (gateAge / .42).clamp(0.0, 1.0)
            : 0.0;
        feature.gatePanels[panelIndex]
          ..position = vm.Vector3(panelX, 0, 0)
          ..scale = vm.Vector3(1, 1 - collapse, 1);
        final label = feature.gateLabels[panelIndex];
        label.position = vm.Vector3(
          panelX,
          (1.125 * game.gateScale + .15) * (1 - collapse),
          eventZ + .24,
        );
      }
      final isHidden = passed && !keepGateVisible;
      if (feature.isHidden != isHidden || featurePosition.z != eventZ) {
        feature.node.position = vm.Vector3(
          featurePosition.x,
          isHidden ? -25 : 0,
          eventZ,
        );
        feature.isHidden = isHidden;
      }
      if (!passed && feature.rotator != null) {
        feature.rotator?.rotation = vm.Quaternion.axisAngle(
          vm.Vector3(0, 1, 0),
          clock * RunningMasterGame.obstacleAngularVelocity,
        );
      }
      if (event.kind != LevelEventKind.enemy &&
          event.kind != LevelEventKind.boss) {
        continue;
      }
      final defeated = active && !fighting;
      if ((behind && !active) || defeated || ownZ - eventZ > 68) continue;
      final boss = event.kind == LevelEventKind.boss;
      final count = boss ? 1 : math.min(event.value, 8);
      final scale = boss ? 2.0 : .94;
      final opponentZ = active ? eventZ - .65 : eventZ;
      for (var j = 0; j < count; j++) {
        final (x, z) = _formation(j, count, active ? center : 0, opponentZ);
        final hit = active ? ((game.combatTime * 2.4 + j * .27) % 1) : 0.0;
        final defeatedTime =
            game.combatTime - (game.combatDuration * (.45 + .4 * j / count));
        if (active && defeatedTime > .55) continue;
        final fall = active ? (defeatedTime / .55).clamp(0.0, 1.0) : 0.0;
        final fade = active && defeatedTime > 0
            ? (defeatedTime * 2).clamp(0.0, 1.0)
            : 0.0;
        final enemySize = scale * (1 - .72 * math.max(fall, fade));
        if (enemySize < .12) continue;
        _runner(
          _enemies,
          x + (active ? math.sin(hit * math.pi * 5) * fall * .28 : 0),
          z - (boss ? 1 : 0) + fall * .52,
          enemySize,
          (active ? math.max(0, game.combatTime - .3) : clock) + j * .12,
          moving: !active,
          attacking: active && game.combatTime > .3 && fall == 0,
          facingBack: true,
          collapse: math.max(fall, fade),
        );
        if (active && hit > .68 && hit < .80) {
          for (var p = 0; p < 4; p++) {
            final angle = p * math.pi / 2 + hit * 17;
            _impacts.add(
              _matrix(
                x + math.cos(angle) * fall * .7,
                .6 + .8 * fall,
                z + math.sin(angle) * fall * .7,
                .09,
                .09,
                .09,
              ),
            );
          }
        }
      }
      if (defeated) continue;
      labels.add(
        WorldLabel(
          boss ? 'GUARDIAN  ${event.value}' : '${event.value}',
          vm.Vector3(
            active ? center : 0,
            scale * 2.12,
            opponentZ - (boss ? 1 : 0),
          ),
          badge: true,
          enemy: true,
        ),
      );
    }
    labels.addAll(
      _gateLabels.where((label) {
        return !_features[label.index].isHidden;
      }),
    );
    if (renderedCount > 0) {
      labels.add(
        WorldLabel(
          '${game.crowdCount}',
          vm.Vector3(center, 2.07, ownZ - 1.75 - opening * 5.5),
          badge: true,
          pulse: game.countPulse,
        ),
      );
      if (game.gateEffect > 0) {
        final delta = game.lastGateDelta;
        labels.add(
          WorldLabel(
            '${delta >= 0 ? '+' : ''}$delta',
            vm.Vector3(center, 2.18 + 3 * (.35 - game.gateEffect), ownZ - 4.5),
            badge: true,
            enemy: delta < 0,
          ),
        );
      }
    }
    if (fighting) {
      final combatPhase = math.max(0, game.combatTime - .3);
      final hitIndex = (combatPhase * 2.7).floor();
      final hitPulse = (combatPhase * 2.7) % 1;
      if (hitIndex != _lastCombatHit) _lastCombatHit = hitIndex;
      final z = -game.progress * game.trackLength - .4;
      final flash = math.sin(hitPulse * math.pi).clamp(0.0, 1.0);
      final radius = .20 + flash * .72;
      _impacts.add(_matrix(center, .95, z, radius, radius, radius));
      if (hitPulse > .28 && hitPulse < .82) {
        final debrisRadius = .12 + flash * .18;
        for (var p = 0; p < 5; p++) {
          final angle = p * math.pi * 2 / 5 + combatPhase * 6;
          _impacts.add(
            _matrix(
              center + math.cos(angle) * (.55 + flash * .42),
              .78 + math.sin(angle * 2) * .20 + flash * .28,
              z + math.sin(angle) * .25,
              debrisRadius,
              debrisRadius,
              debrisRadius,
            ),
          );
        }
      }
    } else {
      _lastCombatHit = 0;
    }
    _players.endFrame();
    _playerLimbs.endFrame();
    _enemies.endFrame();
    _enemyLimbs.endFrame();
    _shadows.endFrame();
    _dust.endFrame();
    _sparkles.endFrame();
    _impacts.endFrame();
  }

  (double, double) _formation(int i, int count, double center, double z) {
    // Alternating 3 / 4 rows keep silhouettes readable without rigid columns.
    final block = i ~/ 7;
    final slot = i % 7;
    final row = block * 2 + (slot >= 3 ? 1 : 0);
    final capacity = slot >= 3 ? 4 : 3;
    final first = block * 7 + (slot >= 3 ? 3 : 0);
    final width = math.min(capacity, count - first);
    final column = slot >= 3 ? slot - 3 : slot;
    final step =
        (2.65 / (width - 1).clamp(1, 3)).clamp(.75, .92) * game.spacingScale;
    final rowCenter = center.clamp(
      -4.05 + step * (width - 1) / 2,
      4.05 - step * (width - 1) / 2,
    );
    final rowStride = 1.02 * game.spacingScale;
    return (
      rowCenter + (column - (width - 1) / 2) * step,
      z + .18 - row * rowStride - .07 * math.sin(i * 2.4),
    );
  }

  void _runner(
    _Batch batch,
    double x,
    double z,
    double size,
    double t, {
    required bool moving,
    required bool attacking,
    bool facingBack = false,
    bool cheer = false,
    double collapse = 0,
  }) {
    final phase = t * math.pi * 2 * (attacking ? 2.7 : 2.45);
    final gait = moving ? math.sin(phase) : 0.0;
    final bounce = moving
        ? .075 * (1 - math.cos(phase * 2))
        : .012 * math.sin(t * 3);
    final face = facingBack ? -1.0 : 1.0;
    final root = vm.Matrix4.identity()
      ..setTranslationRaw(x, (bounce + collapse * .23) * size, z)
      ..rotateX(collapse * 1.5)
      ..rotateY((facingBack ? math.pi : 0) + gait * .055)
      ..rotateZ(
        _steeringLean +
            ((t - _damageStart).abs() < .3
                ? .08 * math.sin((t - _damageStart) * 32)
                : 0),
      )
      ..scaleByDouble(size, size, size, 1);
    void ellipsoid(
      vm.Matrix4 joint,
      double x,
      double y,
      double z,
      double w,
      double h,
      double d,
    ) {
      final target = h > w * 1.15
          ? (identical(batch, _players) ? _playerLimbs : _enemyLimbs)
          : batch;
      target.add(root * joint * _matrix(x, y, z, w, h, d));
    }

    final identity = vm.Matrix4.identity();
    // Overlapping rounded volumes form a continuous neck, chest and pelvis.
    ellipsoid(identity, 0, 1.46, -.025, .75, .75, .75);
    ellipsoid(identity, 0, 1.105, 0, .29, .25, .28);
    ellipsoid(identity, 0, .87, 0, .55, .76, .42);
    for (final side in [-1, 1]) {
      final stride = gait * side;
      final punch = attacking
          ? math
                .pow(math.max(0, math.sin(phase + (side < 0 ? math.pi : 0))), 2)
                .toDouble()
          : 0.0;
      // Rounded articulated limbs make the run and punch cycles easy to read.
      final shoulder = vm.Matrix4.identity()
        ..setTranslationRaw(side * .285, 1.045, 0)
        ..rotateZ(side * (cheer ? 2.40 + .12 * math.sin(phase) : .12))
        ..rotateX(cheer ? 0 : -.82 * stride + punch * 1.5);
      ellipsoid(shoulder, 0, -.10, 0, .245, .34, .245);
      final elbow = shoulder.clone()
        ..translateByDouble(0, -.235, 0, 1)
        ..rotateX(cheer ? -.25 : -.45 - .3 * math.max(0, -stride) - punch * .5);
      ellipsoid(elbow, 0, -.12, 0, .225, .34, .225);
      ellipsoid(elbow, 0, -.24, -.012, .225, .21, .23);
      final hip = vm.Matrix4.identity()
        ..setTranslationRaw(side * .145, .66, .01)
        ..rotateX(.90 * stride);
      ellipsoid(hip, 0, -.12, 0, .265, .38, .28);
      final knee = hip.clone()
        ..translateByDouble(0, -.265, 0, 1)
        ..rotateX(-.16 - 1.05 * math.max(0, -stride));
      ellipsoid(knee, 0, -.12, 0, .235, .37, .25);
      ellipsoid(knee, 0, -.25, -.065, .28, .205, .40);
    }
    if (game.shadowOpacity > 0) {
      _shadows.add(
        _matrix(x - .09 * face, .025, z + .06, 1.35 * size, 1, .95 * size),
      );
    }
  }

  void dispose() => scene.dispose();
}

class WorldLabel {
  WorldLabel(
    this.text,
    this.position, {
    this.index = -1,
    this.badge = false,
    this.enemy = false,
    this.pulse = 0,
  });

  final String text;
  vm.Vector3 position;
  final int index;
  final bool badge;
  final bool enemy;
  final double pulse;
}

class _TrackFeature {
  _TrackFeature(
    this.node,
    this.rotator,
    this.event, {
    this.gatePanels = const [],
    this.gateLabels = const [],
  });
  final Node node;
  final Node? rotator;
  final LevelEvent event;
  final List<Node> gatePanels;
  final List<WorldLabel> gateLabels;
  bool isHidden = false;
  double? consumedAt;
}

vm.Matrix4 _matrix(
  double x,
  double y,
  double z,
  double w,
  double h,
  double d, {
  double pitch = 0,
  double yaw = 0,
}) {
  return vm.Matrix4.identity()
    ..setTranslationRaw(x, y, z)
    ..rotateX(pitch)
    ..rotateY(yaw)
    ..scaleByDouble(w, h, d, 1);
}

class _Batch {
  _Batch(Geometry geometry, Material material)
    : mesh = InstancedMesh(geometry: geometry, material: material) {
    node.addComponent(InstancedMeshComponent(mesh));
  }
  final InstancedMesh mesh;
  final node = Node();
  final _transforms = <vm.Matrix4>[];
  bool _updating = false;

  void beginFrame() {
    _transforms.clear();
    _updating = true;
  }

  void add(vm.Matrix4 transform) {
    if (_updating) {
      _transforms.add(transform);
    } else {
      mesh.addInstance(transform);
    }
  }

  void endFrame() {
    if (mesh.instanceCount != _transforms.length) {
      mesh.clearInstances();
      for (final transform in _transforms) {
        mesh.addInstance(transform);
      }
    } else {
      mesh.updateInstanceTransforms((instances) {
        for (var i = 0; i < instances.length; i++) {
          instances[i].setFrom(_transforms[i]);
        }
      }, recomputeWinding: false);
    }
    _updating = false;
  }
}
