import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../audio/runner_audio_service.dart';
import '../levels/level_definition.dart';
import '../running_master_game.dart';
import 'runner_geometry.dart';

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
    _addCharacterBatches();
    scene.add(_shadows.node);
    scene.add(_dust.node);
    scene.add(_sparkles.node);
    scene.add(_impacts.node);
    scene.add(_popDebris.node);
    scene.add(_streaks.node);
    synchronize(0);
  }

  RunnerWorld.portrait(this.game) {
    _configureLighting(portrait: true);
    _buildPortraitStage();
    scene.add(_level);
    scene.add(_playerHeads.node);
    scene.add(_playerTorsos.node);
    scene.add(_playerLimbs.node);
    scene.add(_portraitCrowns.node);
    scene.add(_shadows.node);
    camera
      ..position.setValues(0, 2.55, 4.2)
      ..target.setValues(0, 1.48, -9.2)
      ..fovRadiansY = 40 * math.pi / 180;
    animatePortrait(0);
  }

  RunnerWorld.castlePreview(this.game) {
    _configureLighting(portrait: true);
    scene.add(_buildCastle(-12, preview: true));
    camera
      ..position.setValues(0, 4.4, 15.2)
      ..target.setValues(0, 3.4, 2.8)
      ..fovRadiansY = 39 * math.pi / 180;
  }

  void _addCharacterBatches() {
    scene.add(_playerHeads.node);
    scene.add(_playerTorsos.node);
    scene.add(_playerLimbs.node);
    scene.add(_enemyHeads.node);
    scene.add(_enemyTorsos.node);
    scene.add(_enemyLimbs.node);
  }

  void _buildPortraitStage() {
    _level.removeAll();
    _propChunks.clear();

    final roadPlane = Node(mesh: Mesh(_res.portraitRoadPlane, _portraitRoadMat))
      ..position = vm.Vector3(0, 0, -14.0)
      ..shadowCastingMode = ShadowCastingMode.off;
    _level.add(roadPlane);

    final underSlab = _piece(
      _level,
      _res.cube,
      _underSlabMat,
      0,
      -.22,
      -14.0,
      9.6,
      .40,
      46,
    )..shadowCastingMode = ShadowCastingMode.off;
    assert(underSlab.parent != null);

    for (final side in [-1, 1]) {
      _piece(
        _level,
        _res.cube,
        _purpleMat,
        side * 4.78,
        .12,
        -14.0,
        .44,
        .34,
        46,
      );
      final rail = _piece(
        _level,
        _res.cylinder,
        _trimMat,
        side * 4.50,
        .25,
        -14.0,
        .24,
        46,
        .24,
      );
      rail.rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), math.pi / 2);
    }

    // Two-tier royal marble & gold pedestal cradling the single idle hero.
    _piece(
      _level,
      _res.cylinder,
      _portraitPedestalMat,
      0,
      .14,
      -9.2,
      3.30,
      .28,
      3.30,
    ).shadowCastingMode = ShadowCastingMode.off;
    _piece(
      _level,
      _res.cylinder,
      _trimMat,
      0,
      .29,
      -9.2,
      3.00,
      .08,
      3.00,
    ).shadowCastingMode = ShadowCastingMode.off;
    _piece(
      _level,
      _res.cylinder,
      _purpleBannerMat,
      0,
      .34,
      -9.2,
      2.55,
      .04,
      2.55,
    ).shadowCastingMode = ShadowCastingMode.off;
    _piece(
      _level,
      _res.torus,
      _portraitPedestalRimMat,
      0,
      .33,
      -9.2,
      2.88,
      .28,
      2.88,
    ).shadowCastingMode = ShadowCastingMode.off;

    final lanternPosts = _Batch(_res.cylinder, _purpleMat, dynamicBatch: false);
    final lanternOrbs = _Batch(
      _res.sphere,
      _lanternGlowMat,
      dynamicBatch: false,
    );
    for (var i = 0; i < 6; i++) {
      final z = -8.5 - i * 4.8;
      for (final side in [-1, 1]) {
        lanternPosts.addStaticRaw(side * 4.85, .44, z, .30, .52, .30);
        lanternOrbs.addStaticRaw(side * 4.85, .78, z, .34, .34, .34);
      }
    }
    _level
      ..add(lanternPosts.node)
      ..add(lanternOrbs.node);
  }

  void animatePortrait(double seconds) {
    if (_disposed) return;
    _playerHeads.beginFrame();
    _playerTorsos.beginFrame();
    _playerLimbs.beginFrame();
    _portraitCrowns.beginFrame();
    _shadows.beginFrame();
    _setPlayerColor();

    _runner(
      isPlayer: true,
      x: 0.0,
      baseY: 0.36,
      z: -9.2,
      size: 1.50,
      t: seconds,
      moving: false,
      attacking: false,
      facingBack: false,
      hasCrown: true,
    );

    _playerHeads.endFrame();
    _playerTorsos.endFrame();
    _playerLimbs.endFrame();
    _portraitCrowns.endFrame();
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
  final RunnerResourceCache _res = RunnerResourceCache.instance;
  final scene = Scene();
  final camera = PerspectiveCamera(fovFar: 185);
  final _level = Node(name: 'Level geometry');
  final _gateLabels = <WorldLabel>[];
  final _features = <_TrackFeature>[];
  final _propChunks = <_PropChunk>[];

  late final PhysicallyBasedMaterial _trimMat = _paint(
    0xffca24,
    roughness: .22,
    metallic: .24,
    clearcoat: .92,
  );
  late final PhysicallyBasedMaterial _purpleMat = _paint(
    0x6d36d9,
    roughness: .26,
    clearcoat: .85,
  );
  late final PhysicallyBasedMaterial _underSlabMat = _paint(
    0x4a298e,
    roughness: .6,
  );
  late final PhysicallyBasedMaterial _bankGrassMat = _paint(
    0x113646,
    roughness: .92,
    clearcoat: .02,
  );
  late final PhysicallyBasedMaterial _treeCrownDarkMat = _paint(
    0x1e6b74,
    roughness: .28,
    clearcoat: .35,
  );
  late final PhysicallyBasedMaterial _treeCrownLightMat = _paint(
    0x2b8b8e,
    roughness: .25,
    clearcoat: .40,
  );
  late final PhysicallyBasedMaterial _trunkMat = _paint(
    0x7e522d,
    roughness: .62,
    clearcoat: .12,
  );
  late final PhysicallyBasedMaterial _trackBushMat = _paint(
    0x2c834c,
    roughness: .42,
    clearcoat: .22,
  );
  late final PhysicallyBasedMaterial _lanternGlowMat = _paint(
    0xffd75e,
    roughness: .18,
  )..emissiveFactor = vm.Vector4(1.35, .90, .25, 1);
  late final PhysicallyBasedMaterial _portraitRoadMat = _paint(
    0xffffff,
    roughness: .24,
    clearcoat: .90,
    texture: _res.roadTexture,
    texScale: vm.Vector2(1, 13),
  );
  late final PhysicallyBasedMaterial _checkerMat = _paint(
    0xffffff,
    roughness: .35,
    clearcoat: .45,
    texture: _res.checkerTexture,
  )..depthLayer = 1;

  // Shared materials across gates, hazards, and pickups so batching and draw
  // caching apply cleanly across the whole track.
  late final PhysicallyBasedMaterial _hazardWhiteMat = _paint(
    0xfff7f4,
    roughness: .22,
    clearcoat: .85,
  );
  late final PhysicallyBasedMaterial _hazardCoralMat = _paint(
    0xff3e54,
    roughness: .22,
    clearcoat: .85,
  );
  late final PhysicallyBasedMaterial _diamondMat = _paint(
    0x4be6ff,
    roughness: .15,
    clearcoat: .95,
  )..emissiveFactor = vm.Vector4(.18, .55, .75, 1);
  late final PhysicallyBasedMaterial _coinMat = _paint(
    0xffcf26,
    roughness: .18,
    metallic: .35,
    clearcoat: .95,
  )..emissiveFactor = vm.Vector4(.25, .18, .02, 1);
  late final PhysicallyBasedMaterial _coinReliefMat = _paint(
    0xfff08a,
    roughness: .18,
  );

  // Gate materials keyed by kind index: 0 = '+', 1 = '×', 2 = negative.
  late final List<PhysicallyBasedMaterial> _gateNormalMats = [
    _gateGlassMat(0x0cd650, vm.Vector4(.05, .48, .16, 1), .88),
    _gateGlassMat(0x0a95ff, vm.Vector4(.05, .36, .68, 1), .88),
    _gateGlassMat(0xf02054, vm.Vector4(.64, .06, .18, 1), .88),
  ];
  late final List<PhysicallyBasedMaterial> _gateTargetedMats = [
    _gateGlassMat(0x0cd650, vm.Vector4(.05, .48, .16, 1), .98),
    _gateGlassMat(0x0a95ff, vm.Vector4(.05, .36, .68, 1), .98),
    _gateGlassMat(0xf02054, vm.Vector4(.64, .06, .18, 1), .98),
  ];
  late final List<PhysicallyBasedMaterial> _gateRimMats = [
    _gateRimMat(0x9effc0, vm.Vector4(.05, .48, .16, 1)),
    _gateRimMat(0x9be8ff, vm.Vector4(.05, .36, .68, 1)),
    _gateRimMat(0xffa6be, vm.Vector4(.64, .06, .18, 1)),
  ];

  // Castle, Home pedestal, and enhanced obstacle materials shared cleanly across batches.
  late final PhysicallyBasedMaterial _stoneMat = _paint(
    0xfaf8ff,
    roughness: .44,
    clearcoat: .16,
    texture: _res.stoneMasonryTexture,
    texScale: vm.Vector2(3.5, 3.0),
  );
  late final PhysicallyBasedMaterial _stoneShadeMat = _paint(
    0xe0d9fb,
    roughness: .50,
    texture: _res.stoneMasonryTexture,
    texScale: vm.Vector2(3.5, 2.5),
  );
  late final PhysicallyBasedMaterial _purpleRoofMat = _paint(
    0xffffff,
    roughness: .24,
    clearcoat: .90,
    texture: _res.roofShingleTexture,
    texScale: vm.Vector2(3.0, 2.0),
  );
  late final PhysicallyBasedMaterial _carpetMat = _paint(
    0xffffff,
    roughness: .42,
    clearcoat: .16,
    texture: _res.carpetTexture,
    texScale: vm.Vector2(1, 2.5),
  )..depthLayer = 1;
  late final PhysicallyBasedMaterial _finishBannerMat = _paint(
    0xffffff,
    roughness: .30,
    clearcoat: .38,
    texture: _res.finishBannerTexture,
  );
  late final PhysicallyBasedMaterial _castleVoidMat = _paint(
    0x130b2e,
    roughness: .95,
    clearcoat: 0,
  );
  late final UnlitMaterial _torchFlameMat = UnlitMaterial()
    ..baseColorFactor = vm.Vector4(2.1, 1.38, .42, 1);
  late final PhysicallyBasedMaterial _sawMetalMat = _paint(
    0xdce6f5,
    roughness: .22,
    metallic: .72,
    clearcoat: .85,
  );
  late final PhysicallyBasedMaterial _portraitPedestalMat = _paint(
    0x5d2ed2,
    roughness: .24,
    clearcoat: .90,
  );
  late final PhysicallyBasedMaterial _portraitPedestalRimMat = _paint(
    0xffca24,
    roughness: .18,
    metallic: .35,
    clearcoat: .95,
  )..emissiveFactor = vm.Vector4(.18, .12, .01, 1);
  late final PhysicallyBasedMaterial _crownMat = _paint(
    0xffc816,
    roughness: .16,
    metallic: .46,
    clearcoat: .96,
  )..emissiveFactor = vm.Vector4(.24, .14, .01, 1);
  late final PhysicallyBasedMaterial _purpleBannerMat = _paint(
    0x7b2ee6,
    roughness: .38,
    clearcoat: .25,
  );
  late final PhysicallyBasedMaterial _doorPurpleMat = _paint(
    0x521db8,
    roughness: .30,
    clearcoat: .75,
  );
  late final PhysicallyBasedMaterial _bushGreenMat = _paint(
    0x3ba835,
    roughness: .38,
    clearcoat: .25,
  );
  late final PhysicallyBasedMaterial _windowGlowMat = _paint(
    0xffdf7a,
    roughness: .15,
  )..emissiveFactor = vm.Vector4(1.35, .92, .32, 1);
  late final PhysicallyBasedMaterial _castleLanternGlowMat = _paint(
    0xffcf54,
    roughness: .18,
  )..emissiveFactor = vm.Vector4(1.4, .88, .22, 1);

  PhysicallyBasedMaterial _gateGlassMat(
    int rgb,
    vm.Vector4 emissive,
    double alpha,
  ) =>
      _paint(
          rgb,
          roughness: .58,
          clearcoat: 0,
          alpha: alpha,
          texture: _res.gateTexture,
        )
        ..alphaMode = AlphaMode.blend
        ..emissiveFactor = emissive;

  PhysicallyBasedMaterial _gateRimMat(int rgb, vm.Vector4 emissive) =>
      _paint(rgb, roughness: .18)
        ..emissiveFactor = vm.Vector4(
          emissive.x * 2.5,
          emissive.y * 2.5,
          emissive.z * 2.5,
          1,
        );

  late final _playerMaterial = _paint(0x168cf5, roughness: .22, clearcoat: .90);
  late final _enemyMaterial = _paint(0xf0313f, roughness: .22, clearcoat: .90);

  late final _playerHeads = _Batch(_res.sphere, _playerMaterial);
  late final _playerTorsos = _Batch(_res.torso, _playerMaterial);
  late final _playerLimbs = _Batch(_res.capsule, _playerMaterial);
  late final _portraitCrowns = _Batch(_res.crown, _crownMat);

  late final _enemyHeads = _Batch(_res.sphere, _enemyMaterial);
  late final _enemyTorsos = _Batch(_res.torso, _enemyMaterial);
  late final _enemyLimbs = _Batch(_res.capsule, _enemyMaterial);

  late final _shadows = _Batch(
    _res.runnerShadow,
    _paint(0x281b59, roughness: 1, clearcoat: 0)..alphaMode = AlphaMode.blend,
  );
  late final _dust = _Batch(
    _res.sphere,
    _paint(0xf0e8ff, roughness: 1.0, alpha: .46, clearcoat: 0)
      ..alphaMode = AlphaMode.blend,
    initialPoolCapacity: 40,
  );
  late final _sparkles = _Batch(
    _res.sphere,
    UnlitMaterial()..baseColorFactor = vm.Vector4(1.85, 1.45, .60, 1),
    initialPoolCapacity: 32,
  );
  late final _impacts = _Batch(
    _res.sphere,
    UnlitMaterial()
      ..baseColorFactor = vm.Vector4(1.45, 1.12, .42, .26)
      ..alphaMode = AlphaMode.blend,
    initialPoolCapacity: 24,
  );
  late final _streaks = _Batch(
    _res.cube,
    UnlitMaterial()
      ..baseColorFactor = vm.Vector4(.92, .94, 1.15, .36)
      ..alphaMode = AlphaMode.blend,
    initialPoolCapacity: 12,
  );
  late final _popDebris = _Batch(
    _res.sphere,
    _enemyMaterial,
    initialPoolCapacity: 64,
  );

  // Reusable scratch math buffers to keep synchronize() and _runner() allocation-free.
  final vm.Vector3 _tmpVec3 = vm.Vector3.zero();
  final vm.Vector3 _axisY = vm.Vector3(0, 1, 0);
  final vm.Quaternion _tmpQuat = vm.Quaternion.identity();
  final vm.Matrix4 _rootMat = vm.Matrix4.identity();
  final vm.Matrix4 _jointMat = vm.Matrix4.identity();
  final vm.Matrix4 _subJointMat = vm.Matrix4.identity();
  final vm.Matrix4 _jointWorldMat = vm.Matrix4.identity();
  final vm.Matrix4 _subJointWorldMat = vm.Matrix4.identity();
  final vm.Matrix4 _localMat = vm.Matrix4.identity();
  final vm.Matrix4 _shadowMat = vm.Matrix4.identity();
  final vm.Matrix4 _rayMat = vm.Matrix4.identity();

  late Node _doorHingeLeft;
  late Node _doorHingeRight;
  late Node _flag;
  final List<Node> _towerFlags = [];
  final List<Node> _castleFlames = [];

  static const int _maxVisualSlots = 64;
  static const int _maxExitingPool = 24;
  static const int _maxPopFragments = 64;
  static const double _gameplayUnitScale = 0.62;

  final Float64List _slotX = Float64List(_maxVisualSlots);
  final Float64List _slotZ = Float64List(_maxVisualSlots);
  final Float64List _slotScale = Float64List(_maxVisualSlots);
  final Float64List _slotSpawn = Float64List(_maxVisualSlots);
  bool _slotsInitialized = false;
  final List<_ExitingRunner> _exitingPool = List<_ExitingRunner>.generate(
    _maxExitingPool,
    (_) => _ExitingRunner(),
  );
  final List<_PopFragment> _popFragments = List<_PopFragment>.generate(
    _maxPopFragments,
    (_) => _PopFragment(),
  );
  LevelEvent? _activeCombatEvent;
  final List<bool> _enemyPopTriggered = List<bool>.filled(64, false);

  double _effectStart = -10;
  double _damageStart = -10;
  int _lastCoins = 0;
  int _lastLogicalCount = 0;
  int _seenCrowdChange = 0;
  int _joinCount = 0;
  int _serial = -1;
  String? _paintedSkin;
  double _joinStart = -10;
  double _lastX = 0;
  double _steeringLean = 0;
  double _lastGateOpen = -1;
  int renderedCount = 0;
  final labels = <WorldLabel>[];
  bool _disposed = false;

  static PhysicallyBasedMaterial _paint(
    int rgb, {
    double roughness = .48,
    double metallic = 0,
    double clearcoat = .2,
    double alpha = 1,
    TextureSource? texture,
    vm.Vector2? texScale,
  }) {
    final mat = PhysicallyBasedMaterial()
      ..baseColorFactor = vm.Vector4(
        _linear((rgb >> 16) & 255),
        _linear((rgb >> 8) & 255),
        _linear(rgb & 255),
        alpha,
      )
      ..roughnessFactor = roughness
      ..metallicFactor = metallic
      ..clearcoat = clearcoat
      ..clearcoatRoughness = .12
      ..specular = clearcoat > .5 ? .88 : .5;
    if (texture != null) {
      mat.baseColorTexture = texture;
      if (texScale != null) {
        mat.baseColorTextureTransform = TextureTransform(scale: texScale);
      }
    }
    return mat;
  }

  void _configureLighting({bool portrait = false}) {
    _shadows.node.shadowCastingMode = ShadowCastingMode.off;
    _dust.node.shadowCastingMode = ShadowCastingMode.off;
    _sparkles.node.shadowCastingMode = ShadowCastingMode.off;
    _impacts.node.shadowCastingMode = ShadowCastingMode.off;
    _streaks.node.shadowCastingMode = ShadowCastingMode.off;

    final high = game.graphics == RunnerGraphics.high;
    final medium =
        game.graphics == RunnerGraphics.medium ||
        game.graphics == RunnerGraphics.automatic;

    scene.antiAliasingMode = AntiAliasingMode.auto;
    scene.environmentIntensity = portrait ? .90 : .82;
    scene.environmentSettings = EnvironmentSettings(
      toneMapping: ToneMappingMode.aces,
      exposure: portrait ? 1.06 : 1.02,
      environmentIntensity: portrait ? .90 : .82,
      colorGradingEnabled: true,
      saturation: 1.18,
      contrast: 1.07,
      brightness: 1.03,
      bloomEnabled: high || medium,
      bloomThreshold: .92,
      bloomIntensity: portrait ? .20 : .25,
      bloomScatter: .76,
      ambientOcclusionEnabled: !portrait && high,
      ambientOcclusionHalfResolution: true,
      ambientOcclusionIntensity: .68,
      ambientOcclusionRadius: .34,
      fogEnabled: !portrait,
      fogMode: FogMode.linear,
      fogColor: vm.Vector3(.11, .18, .42),
      fogStart: 42.0,
      fogEnd: 112.0,
      fogMaxOpacity: .78,
      vignetteEnabled: !portrait,
      vignetteIntensity: .18,
      vignetteRadius: .80,
    );

    scene.directionalLight = DirectionalLight(
      direction: portrait
          ? vm.Vector3(-.45, -1.0, .65)
          : vm.Vector3(-.48, -1.0, -.52),
      color: portrait ? vm.Vector3(1.0, .97, .92) : vm.Vector3(.94, .95, 1.0),
      intensity: portrait ? 2.45 : 2.35,
      castsShadow: !portrait && high,
      shadowCascadeCount: 1,
      shadowMaxDistance: 28,
      shadowMapResolution: 1024,
      shadowSoftness: .14,
      shadowFilter: DirectionalShadowFilter.bilinearPcf,
      contactShadows: !portrait && high,
    );

    final rim = Node()
      ..addComponent(
        DirectionalLightComponent.aimed(
          DirectionalLight(
            color: vm.Vector3(.48, .78, 1.0),
            intensity: portrait ? .92 : 1.02,
          ),
          vm.Vector3(.75, -.32, portrait ? -.65 : .75),
        ),
      );
    scene.add(rim);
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
    _towerFlags.clear();
    _castleFlames.clear();
    _propChunks.clear();
    _lastGateOpen = -1;

    final length = game.trackLength;
    final roadCenter = -length / 2 - 2;
    final roadLen = length + 48;
    final roadMat = _paint(
      0xffffff,
      roughness: .22,
      clearcoat: .92,
      texture: _res.roadTexture,
      texScale: vm.Vector2(1, roadLen / 3.8),
    );

    // Textured glossy runway plane at y = 0 + deeper under-slab for clean edge silhouette.
    final roadPlane = Node(mesh: Mesh(_res.trackRoadPlane(roadLen), roadMat))
      ..position = vm.Vector3(0, 0, roadCenter)
      ..shadowCastingMode = ShadowCastingMode.off;
    _level.add(roadPlane);
    _piece(
      _level,
      _res.cube,
      _underSlabMat,
      0,
      -.24,
      roadCenter,
      9.5,
      .44,
      roadLen,
    ).shadowCastingMode = ShadowCastingMode.off;

    // Purple curbs and rounded golden inner rails.
    for (final side in [-1, 1]) {
      _piece(
        _level,
        _res.cube,
        _purpleMat,
        side * 4.92,
        .12,
        roadCenter,
        .44,
        .36,
        roadLen,
      );
      final rail = _piece(
        _level,
        _res.cylinder,
        _trimMat,
        side * 4.62,
        .25,
        roadCenter,
        .24,
        roadLen,
        .24,
      );
      rail.rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), math.pi / 2);
    }

    // Lush deep night-emerald banks left and right (spaced cleanly outside curbs).
    for (final side in [-1, 1]) {
      _piece(
        _level,
        _res.cube,
        _bankGrassMat,
        side * 29.0,
        -.36,
        roadCenter,
        46,
        .52,
        roadLen + 20,
      ).shadowCastingMode = ShadowCastingMode.off;
    }

    // Finish line checkerboard strip using depthLayer=1 to guarantee zero z-fighting.
    final finishStrip = Node(mesh: Mesh(_res.finishStripPlane, _checkerMat))
      ..position = vm.Vector3(0, 0, -length - .6)
      ..shadowCastingMode = ShadowCastingMode.off;
    _level.add(finishStrip);

    // Partition static roadside foliage & lanterns into 45m Z-chunks with
    // per-instance culling so off-camera props skip culling, shadows, and vertex passes.
    const chunkSpan = 45.0;
    final minTrackZ = -length - 18.0;
    const maxTrackZ = 6.5;
    final chunkCount = ((maxTrackZ - minTrackZ) / chunkSpan).ceil().clamp(
      1,
      16,
    );
    final chunks = <_PropChunk>[
      for (var c = 0; c < chunkCount; c++)
        _PropChunk(
          maxTrackZ - (c + 1) * chunkSpan,
          maxTrackZ - c * chunkSpan,
          trunks: _Batch(
            _res.trunk,
            _trunkMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
          crowns: _Batch(
            _res.sphere,
            _treeCrownDarkMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
          crownCaps: _Batch(
            _res.sphere,
            _treeCrownLightMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
          bushes: _Batch(
            _res.sphere,
            _trackBushMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
          lanternPosts: _Batch(
            _res.cylinder,
            _purpleMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
          lanternOrbs: _Batch(
            _res.sphere,
            _lanternGlowMat,
            dynamicBatch: false,
            cullInstances: true,
          ),
        ),
    ];

    _PropChunk chunkForZ(double z) {
      final idx = ((maxTrackZ - z) / chunkSpan).floor().clamp(
        0,
        chunks.length - 1,
      );
      return chunks[idx];
    }

    final treeCount = ((length + 18) / 8.5).ceil();
    for (var i = 0; i < treeCount; i++) {
      final z = 4.0 - i * 8.5;
      for (final side in [-1.0, 1.0]) {
        final tx = side * (7.6 + (i % 2) * 1.4);
        final tz = z - (side > 0 ? 1.8 : 0.0);
        final scale = 1.0 + ((i + (side > 0 ? 1 : 0)) % 3) * .16;
        final chunk = chunkForZ(tz);
        chunk.trunks.addStaticRaw(
          tx,
          1.05 * scale,
          tz,
          scale,
          2.3 * scale,
          scale,
        );
        chunk.lanternOrbs.addStaticRaw(tx, .16, tz + .32, .52, .26, .52);
        chunk.crowns.addStaticRaw(
          tx,
          2.55 * scale,
          tz,
          2.65 * scale,
          2.25 * scale,
          2.55 * scale,
        );
        chunk.crownCaps.addStaticRaw(
          tx,
          2.92 * scale,
          tz - .08,
          2.10 * scale,
          1.72 * scale,
          2.05 * scale,
        );
        chunk.crownCaps.addStaticRaw(
          tx - side * .45 * scale,
          2.35 * scale,
          tz + .26,
          1.75 * scale,
          1.50 * scale,
          1.75 * scale,
        );
        chunkForZ(z + 2.2).bushes
            .addStaticRaw(side * 6.05, .36, z + 2.2, 1.22, .86, 1.22);
      }
    }

    final lanternCount = ((length + 12) / 10.5).ceil();
    for (var i = 0; i < lanternCount; i++) {
      final z = 2.0 - i * 10.5;
      final chunk = chunkForZ(z);
      for (final side in [-1.0, 1.0]) {
        chunk.lanternPosts.addStaticRaw(side * 5.25, .44, z, .34, .88, .34);
        chunk.lanternOrbs.addStaticRaw(side * 5.25, .96, z, .44, .44, .44);
      }
    }

    for (final chunk in chunks) {
      chunk.attachTo(_level);
      if (!chunk.isEmpty) {
        _propChunks.add(chunk);
      }
    }

    // Track events: gates, rotating hazard bars, coins, diamonds.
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
      final gatePanelKinds = <int>[];
      final gatePanelMeshes = <Mesh>[];
      final gateLabels = <WorldLabel>[];

      switch (event.kind) {
        case LevelEventKind.gate:
          group.position = vm.Vector3(0, 0, depth);
          final gateHeight = 2.22 * game.gateScale;
          for (final side in [-1, 1]) {
            final label = side < 0 ? event.label : event.altLabel!;
            final kindIdx = label.startsWith('+')
                ? 0
                : label.startsWith('×')
                ? 1
                : 2;

            final panelX = RunnerWorldAxes.sceneX(side * 2.21);
            final panel = Node()..position = vm.Vector3(panelX, 0, 0);
            group.add(panel);
            gatePanels.add(panel);
            gatePanelKinds.add(kindIdx);

            final glassMesh = Mesh(_res.cube, _gateNormalMats[kindIdx]);
            gatePanelMeshes.add(glassMesh);
            final glassNode = Node(mesh: glassMesh)
              ..position = vm.Vector3(0, gateHeight / 2 + .16, 0)
              ..scale = vm.Vector3(4.38, gateHeight, .12);
            panel.add(glassNode);

            final rimMat = _gateRimMats[kindIdx];
            _piece(
              panel,
              _res.cube,
              rimMat,
              0,
              gateHeight + .17,
              .05,
              4.38,
              .09,
              .10,
            );
            _piece(panel, _res.cube, rimMat, 0, .17, .05, 4.38, .09, .10);
            for (final edgeX in [-2.12, 2.12]) {
              _piece(
                panel,
                _res.cube,
                rimMat,
                edgeX,
                gateHeight / 2 + .16,
                .05,
                .08,
                gateHeight,
                .10,
              );
            }

            final gateLabel = WorldLabel(
              label,
              vm.Vector3(panelX, gateHeight / 2 + .18, depth + .20),
              index: i,
              badge: false,
            );
            _gateLabels.add(gateLabel);
            gateLabels.add(gateLabel);
          }

          for (final postX in [-4.42, 0.0, 4.42]) {
            _piece(
              group,
              _res.cylinder,
              _purpleMat,
              postX,
              1.24,
              0,
              .52,
              2.48,
              .52,
            );
            _piece(
              group,
              _res.cylinder,
              _trimMat,
              postX,
              .13,
              0,
              .74,
              .26,
              .74,
            );
            _piece(
              group,
              _res.cylinder,
              _trimMat,
              postX,
              1.32,
              0,
              .58,
              .12,
              .58,
            );
            _piece(
              group,
              _res.cylinder,
              _trimMat,
              postX,
              2.44,
              0,
              .68,
              .18,
              .68,
            );
            _piece(group, _res.sphere, _trimMat, postX, 2.75, 0, .76, .76, .76);
          }

        case LevelEventKind.hazard:
          _piece(group, _res.cylinder, _purpleMat, 0, .52, 0, .50, 1.04, .50);
          _piece(group, _res.cylinder, _trimMat, 0, .14, 0, .66, .24, .66);
          _piece(group, _res.sphere, _trimMat, 0, 1.12, 0, .60, .48, .60);
          rotatingBar = Node()..position = vm.Vector3(0, .72, 0);
          group.add(rotatingBar);
          if (i.isOdd) {
            // Toothed spinning metal sawblade (diameter 2.88m matches collision halfWidth).
            _piece(
              rotatingBar,
              _res.sawDisc,
              _sawMetalMat,
              0,
              0,
              0,
              2.88,
              .16,
              2.88,
            );
            _piece(
              rotatingBar,
              _res.cylinder,
              _hazardCoralMat,
              0,
              0,
              0,
              1.12,
              .20,
              1.12,
            );
            _piece(
              rotatingBar,
              _res.cylinder,
              _trimMat,
              0,
              0,
              0,
              .54,
              .26,
              .54,
            );
          } else {
            final bar = _piece(
              rotatingBar,
              _res.cylinder,
              _hazardWhiteMat,
              0,
              0,
              0,
              .26,
              2.92,
              .26,
            );
            bar.rotation = vm.Quaternion.axisAngle(
              vm.Vector3(0, 0, 1),
              math.pi / 2,
            );
            for (var tipIndex = -3; tipIndex <= 3; tipIndex++) {
              final stripe = _piece(
                rotatingBar,
                _res.cylinder,
                _hazardCoralMat,
                tipIndex * .40,
                0,
                0,
                .29,
                .18,
                .29,
              );
              stripe.rotation = vm.Quaternion.axisAngle(
                vm.Vector3(0, 0, 1),
                math.pi / 2,
              );
              if (tipIndex != 0 && tipIndex.isOdd) {
                for (final dir in [-1.0, 1.0]) {
                  final spike = _piece(
                    rotatingBar,
                    _res.cone,
                    _hazardCoralMat,
                    tipIndex * .40,
                    0,
                    dir * .22,
                    .16,
                    .28,
                    .16,
                  );
                  spike.rotation = vm.Quaternion.axisAngle(
                    vm.Vector3(1, 0, 0),
                    dir > 0 ? math.pi / 2 : -math.pi / 2,
                  );
                }
              }
            }
          }

        case LevelEventKind.coins:
        case LevelEventKind.diamonds:
          rotatingBar = Node()..position = vm.Vector3(0, .74, 0);
          group.add(rotatingBar);
          final gem = event.kind == LevelEventKind.diamonds;
          if (gem) {
            _piece(
              rotatingBar,
              _res.diamond,
              _diamondMat,
              0,
              .06,
              0,
              .62,
              .82,
              .62,
            );
          } else {
            final pickup = _piece(
              rotatingBar,
              _res.cylinder,
              _coinMat,
              0,
              0,
              0,
              .64,
              .15,
              .64,
            );
            for (final face in [-1, 1]) {
              for (var point = 0; point < 5; point++) {
                final a = point * math.pi * 2 / 5;
                final emboss = _piece(
                  rotatingBar,
                  _res.sphere,
                  _coinReliefMat,
                  math.sin(a) * .09,
                  math.cos(a) * .09,
                  face * .088,
                  .11,
                  .21,
                  .035,
                );
                emboss.rotation = vm.Quaternion.axisAngle(
                  vm.Vector3(0, 0, 1),
                  -a,
                );
              }
            }
            pickup.rotation = vm.Quaternion.axisAngle(
              vm.Vector3(1, 0, 0),
              math.pi / 2,
            );
          }

        case LevelEventKind.patrol:
        case LevelEventKind.enemy:
        case LevelEventKind.boss:
          break;
      }

      _features.add(
        _TrackFeature(
          group,
          rotatingBar,
          event,
          baseZ: depth,
          gatePanels: gatePanels,
          gatePanelKinds: gatePanelKinds,
          gatePanelMeshes: gatePanelMeshes,
          gateLabels: gateLabels,
        ),
      );
    }

    _level.add(_buildFinishArch(length));
    _level.add(_buildCastle(length));
  }

  Node _buildFinishArch(double length) {
    final arch = Node(name: 'FinishArch')
      ..position = vm.Vector3(0, 0, -length - .6);
    final purpleCyls = _Batch(_res.cylinder, _purpleMat, dynamicBatch: false);
    final goldCyls = _Batch(_res.cylinder, _trimMat, dynamicBatch: false);
    final goldCubes = _Batch(_res.cube, _trimMat, dynamicBatch: false);
    final goldSpheres = _Batch(_res.sphere, _trimMat, dynamicBatch: false);
    final glowOrbs = _Batch(_res.sphere, _lanternGlowMat, dynamicBatch: false);
    final banners = _Batch(_res.cube, _finishBannerMat, dynamicBatch: false);
    final crests = _Batch(_res.shield, _trimMat, dynamicBatch: false);
    final crestCenters = _Batch(
      _res.shield,
      _purpleBannerMat,
      dynamicBatch: false,
    );

    for (final side in [-1, 1]) {
      final px = side * 4.58;
      goldCyls.addStaticRaw(px, .28, 0, .74, .56, .74);
      purpleCyls.addStaticRaw(px, 3.18, 0, .42, 5.55, .42);
      for (final ringY in [1.65, 3.05, 4.45, 5.88]) {
        goldCyls.addStaticRaw(px, ringY, 0, .54, .18, .54);
      }
      glowOrbs.addStaticRaw(px, 6.24, 0, .56, .56, .56);
      goldSpheres.addStaticRaw(px, 5.94, 0, .46, .22, .46);
    }

    // Elevated finish banner bridge keeping the castle facade framed cleanly underneath.
    goldCubes.addStaticRaw(0, 5.65, 0, 9.52, .94, .32);
    goldCubes.addStaticRaw(0, 6.16, 0, 9.68, .12, .38);
    goldCubes.addStaticRaw(0, 5.14, 0, 9.68, .12, .38);
    banners.addStaticRaw(0, 5.65, .17, 8.65, .72, .04);
    banners.addStaticRaw(0, 5.65, -.17, 8.65, .72, .04);
    crests.addStaticRaw(0, 6.35, .20, 1.05, 1.12, .22);
    crestCenters.addStaticRaw(0, 6.35, .25, .78, .84, .18);

    for (final batch in [
      purpleCyls,
      goldCyls,
      goldCubes,
      goldSpheres,
      glowOrbs,
      banners,
      crests,
      crestCenters,
    ]) {
      if (batch.mesh.instanceCount > 0) {
        arch.add(batch.node);
      }
    }
    return arch;
  }

  Node _buildCastle(double length, {bool preview = false}) {
    final castle = Node(name: 'Castle')
      ..position = vm.Vector3(0, 0, -length - 9.2);

    final stoneCubes = _Batch(_res.cube, _stoneMat, dynamicBatch: false);
    final stoneShadeCubes = _Batch(
      _res.cube,
      _stoneShadeMat,
      dynamicBatch: false,
    );
    final trimCubes = _Batch(_res.cube, _trimMat, dynamicBatch: false);
    final bannerCubes = _Batch(
      _res.cube,
      _purpleBannerMat,
      dynamicBatch: false,
    );
    final windowCubes = _Batch(_res.cube, _windowGlowMat, dynamicBatch: false);
    final stoneCyls = _Batch(_res.cylinder, _stoneMat, dynamicBatch: false);
    final trimCyls = _Batch(_res.cylinder, _trimMat, dynamicBatch: false);
    final purpleRoofCones = _Batch(
      _res.cone,
      _purpleRoofMat,
      dynamicBatch: false,
    );
    final trimSpheres = _Batch(_res.sphere, _trimMat, dynamicBatch: false);
    final bushSpheres = _Batch(_res.sphere, _bushGreenMat, dynamicBatch: false);
    final lanternSpheres = _Batch(
      _res.sphere,
      _castleLanternGlowMat,
      dynamicBatch: false,
    );
    final trimToruses = _Batch(_res.torus, _trimMat, dynamicBatch: false);
    final carpets = _Batch(_res.cube, _carpetMat, dynamicBatch: false);
    final vestibuleVoid = _Batch(
      _res.cube,
      _castleVoidMat,
      dynamicBatch: false,
    );
    final trimShields = _Batch(_res.shield, _trimMat, dynamicBatch: false);
    final bannerShields = _Batch(
      _res.shield,
      _purpleBannerMat,
      dynamicBatch: false,
    );
    final trimCrowns = _Batch(_res.crown, _trimMat, dynamicBatch: false);

    // Stepped stone entrance stairs, royal carpet runner, and flanking planters.
    if (!preview) {
      for (var step = 0; step < 3; step++) {
        (step.isEven ? stoneCubes : stoneShadeCubes).addStaticRaw(
          0,
          .09 + step * .18,
          3.95 - step * .52,
          9.0,
          .18,
          .58,
        );
        carpets.addStaticRaw(
          0,
          .192 + step * .18,
          3.95 - step * .52,
          2.35,
          .026,
          .60,
        );
      }
      carpets.addStaticRaw(0, .572, 1.80, 2.35, .028, 2.35);

      for (final side in [-1, 1]) {
        stoneShadeCubes.addStaticRaw(side * 5.25, .42, 3.0, 1.6, .84, 2.2);
        trimCubes.addStaticRaw(side * 5.25, .86, 3.0, 1.68, .12, 2.28);
        bushSpheres.addStaticRaw(side * 5.25, 1.32, 2.8, 1.38, 1.15, 1.38);
        bushSpheres.addStaticRaw(side * 5.55, 1.18, 3.15, .96, .84, .96);
        bushSpheres.addStaticRaw(side * 4.92, 1.20, 2.55, .92, .86, .92);
      }
    }

    // Raised courtyard deck.
    stoneShadeCubes.addStaticRaw(0, .28, .2, 12.6, .56, 5.4);

    // Side wing walls, battlement merlons, hanging royal banners, and torch braziers.
    for (final side in [-1, 1]) {
      stoneCubes.addStaticRaw(side * 3.15, 2.2, 0, 3.6, 3.4, 2.2);
      stoneShadeCubes.addStaticRaw(side * 6.0, 1.85, -.3, 2.5, 2.7, 1.7);
      for (var m = 0; m < 3; m++) {
        stoneCubes.addStaticRaw(
          side * (1.8 + m * .95),
          4.05,
          .85,
          .58,
          .55,
          .48,
        );
        stoneCubes.addStaticRaw(
          side * (5.2 + m * .75),
          3.38,
          .35,
          .48,
          .44,
          .42,
        );
      }
      // Hanging royal purple banner with golden trim.
      trimCubes.addStaticRaw(side * 2.55, 2.35, 1.15, 1.05, 1.95, .08);
      bannerCubes.addStaticRaw(side * 2.55, 2.38, 1.20, .86, 1.78, .08);
      trimToruses.addStaticRaw(
        side * 2.55,
        2.45,
        1.26,
        .46,
        .16,
        .46,
        pitch: math.pi / 2,
      );

      // Wall torch brazier beside the gate & outer wing wall.
      for (final tx in [side * 1.88, side * 3.45]) {
        trimCubes.addStaticRaw(tx, 1.96, 1.20, .20, .34, .18);
        trimCyls.addStaticRaw(tx, 2.15, 1.28, .32, .18, .32);
        lanternSpheres.addStaticRaw(tx, 2.24, 1.28, .22, .16, .22);
        final flame = _piece(
          castle,
          _res.flame,
          _torchFlameMat,
          tx,
          2.22,
          1.28,
          .30,
          .44,
          .30,
        )..shadowCastingMode = ShadowCastingMode.off;
        _castleFlames.add(flame);
      }
    }

    // Main flanking round corner towers with shingled spires & arched windows.
    for (final side in [-1, 1]) {
      final tx = side * 4.55;
      stoneCyls.addStaticRaw(tx, 2.75, .25, 2.35, 4.9, 2.35);
      trimCyls.addStaticRaw(tx, 4.75, .25, 2.62, .22, 2.62);
      stoneCyls.addStaticRaw(tx, 5.15, .25, 2.55, .62, 2.55);
      trimCyls.addStaticRaw(tx, 5.48, .25, 2.70, .18, 2.70);
      purpleRoofCones.addStaticRaw(tx, 6.48, .25, 2.76, 2.02, 2.76);
      trimSpheres.addStaticRaw(tx, 7.56, .25, .38, .38, .38);

      // Glowing arched tower windows.
      for (var row = 0; row < 2; row++) {
        trimCubes.addStaticRaw(tx, 2.25 + row * 1.45, 1.42, .56, .80, .10);
        windowCubes.addStaticRaw(tx, 2.25 + row * 1.45, 1.46, .40, .64, .10);
      }

      // Waving tower flag.
      trimCyls.addStaticRaw(tx, 7.98, .25, .08, .92, .08);
      final sideFlag = _piece(
        castle,
        _res.cube,
        _purpleBannerMat,
        tx + .45,
        8.21,
        .25,
        .86,
        .48,
        .05,
      );
      _towerFlags.add(sideFlag);

      // Smaller upper inner turrets.
      final ix = side * 2.25;
      stoneCyls.addStaticRaw(ix, 4.7, -.35, 1.28, 2.2, 1.28);
      trimCyls.addStaticRaw(ix, 5.82, -.35, 1.44, .14, 1.44);
      purpleRoofCones.addStaticRaw(ix, 6.55, -.35, 1.50, 1.40, 1.50);
      trimSpheres.addStaticRaw(ix, 7.32, -.35, .24, .24, .24);
    }

    // Central high keep spire.
    stoneCyls.addStaticRaw(0, 4.85, -.35, 2.45, 2.7, 2.45);
    trimCyls.addStaticRaw(0, 6.22, -.35, 2.70, .20, 2.70);
    purpleRoofCones.addStaticRaw(0, 7.32, -.35, 2.78, 2.20, 2.78);
    trimSpheres.addStaticRaw(0, 8.50, -.35, .40, .40, .40);
    trimCubes.addStaticRaw(0, 5.45, .88, .54, .82, .10);
    windowCubes.addStaticRaw(0, 5.45, .92, .38, .66, .10);

    // Ornate central gatehouse, recessed interior vestibule, curved archway & royal crest.
    stoneCubes.addStaticRaw(0, 3.65, -.08, 3.8, .95, 2.0);
    for (final side in [-1, 1]) {
      stoneCubes.addStaticRaw(side * 1.62, 1.95, -.08, .72, 3.3, 2.0);
      stoneCyls.addStaticRaw(side * 1.48, 2.05, 1.12, .56, 3.4, .56);
      trimCyls.addStaticRaw(side * 1.48, .68, 1.12, .68, .24, .68);
      trimCyls.addStaticRaw(side * 1.48, 3.65, 1.12, .68, .22, .68);
    }
    vestibuleVoid.addStaticRaw(0, 1.82, .35, 2.75, 2.95, .75);

    // Curved golden archway voussoirs framing the top of the portal.
    for (var s = -3; s <= 3; s++) {
      final angle = s * .25;
      final ax = math.sin(angle) * 1.46;
      final ay = 2.48 + math.cos(angle) * 1.04;
      final archSeg = vm.Matrix4.identity()
        ..setTranslationRaw(ax, ay, 1.12)
        ..rotateZ(-angle)
        ..scaleByDouble(.54, .34, .32, 1);
      trimCubes.mesh.addInstance(archSeg);
    }
    trimCubes.addStaticRaw(0, 3.72, 1.12, 3.4, .28, .32);

    // Faceted 3D heraldic shield + golden crown emblem over the archway.
    trimShields.addStaticRaw(0, 4.30, 1.24, 1.18, 1.26, .18);
    bannerShields.addStaticRaw(0, 4.30, 1.31, .90, .96, .16);
    trimCrowns.addStaticRaw(0, 4.18, 1.42, .48, .48, .24);

    // Hinged outward-swinging fortress double doors with proud golden stiles & knockers.
    _doorHingeLeft = Node(name: 'DoorHingeLeft')
      ..position = vm.Vector3(-1.34, 1.78, 1.04);
    _doorHingeRight = Node(name: 'DoorHingeRight')
      ..position = vm.Vector3(1.34, 1.78, 1.04);
    castle
      ..add(_doorHingeLeft)
      ..add(_doorHingeRight);

    _piece(
      _doorHingeLeft,
      _res.cube,
      _doorPurpleMat,
      .66,
      0,
      0,
      1.32,
      2.75,
      .20,
    );
    _piece(_doorHingeLeft, _res.cube, _trimMat, 1.22, 0, .09, .14, 2.72, .06);
    final knockerL = _piece(
      _doorHingeLeft,
      _res.torus,
      _trimMat,
      .96,
      -.12,
      .15,
      .30,
      .30,
      .30,
    );
    knockerL.rotation = vm.Quaternion.axisAngle(
      vm.Vector3(1, 0, 0),
      math.pi / 2,
    );

    _piece(
      _doorHingeRight,
      _res.cube,
      _doorPurpleMat,
      -.66,
      0,
      0,
      1.32,
      2.75,
      .20,
    );
    _piece(_doorHingeRight, _res.cube, _trimMat, -1.22, 0, .09, .14, 2.72, .06);
    final knockerR = _piece(
      _doorHingeRight,
      _res.torus,
      _trimMat,
      -.96,
      -.12,
      .15,
      .30,
      .30,
      .30,
    );
    knockerR.rotation = vm.Quaternion.axisAngle(
      vm.Vector3(1, 0, 0),
      math.pi / 2,
    );

    // Central flagpole & hero waving flag.
    trimCyls.addStaticRaw(0, 9.02, -.35, .11, 1.35, .11);
    _flag = _piece(
      castle,
      _res.cube,
      _purpleBannerMat,
      .62,
      9.32,
      -.35,
      1.26,
      .68,
      .06,
    );

    for (final batch in [
      stoneCubes,
      stoneShadeCubes,
      trimCubes,
      bannerCubes,
      windowCubes,
      stoneCyls,
      trimCyls,
      purpleRoofCones,
      trimSpheres,
      bushSpheres,
      lanternSpheres,
      trimToruses,
      carpets,
      vestibuleVoid,
      trimShields,
      bannerShields,
      trimCrowns,
    ]) {
      if (batch.mesh.instanceCount > 0) {
        castle.add(batch.node);
      }
    }

    return castle;
  }

  void synchronize(double dt) {
    if (_disposed) return;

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
        ..minRenderScale = graphics == RunnerGraphics.automatic ? .60 : .65;
      scene.renderScale = switch (graphics) {
        RunnerGraphics.low => .72,
        RunnerGraphics.medium => .85,
        RunnerGraphics.automatic => .80,
        RunnerGraphics.high => 1.0,
      };
      _configureLighting();
      _setPlayerColor();
      _buildLevel();
      renderedCount = math.min(game.crowdCount, _playerVisualCap());
      _slotsInitialized = false;
      _activeCombatEvent = null;
      _enemyPopTriggered.fillRange(0, _enemyPopTriggered.length, false);
      for (var k = 0; k < _exitingPool.length; k++) {
        _exitingPool[k].active = false;
      }
      for (var k = 0; k < _popFragments.length; k++) {
        _popFragments[k].active = false;
      }
      _lastLogicalCount = game.crowdCount;
      _seenCrowdChange = game.crowdChangeSerial;
      _lastCoins = game.coins;
    }

    if (!identical(_activeCombatEvent, game.opponent)) {
      _activeCombatEvent = game.opponent;
      _enemyPopTriggered.fillRange(0, _enemyPopTriggered.length, false);
    }

    final ownX = RunnerWorldAxes.sceneX(game.crowdX);
    final ownZ = -game.distance;
    final targetLean = dt > 0
        ? ((ownX - _lastX) / dt * -.028).clamp(-.16, .16)
        : 0.0;
    _steeringLean += (targetLean - _steeringLean) * (1 - math.exp(-10 * dt));
    _lastX = ownX;
    final clock = game.animationTime;

    final finish = game.captureTime;
    final opening = ((finish - .55) / 1.75).clamp(0.0, 1.0);
    final camEase = _easeOutCubic(opening);

    final activeOpponent = game.opponent;
    final fighting = activeOpponent != null;
    final fightRaise = fighting ? .95 : 0.0;
    camera.fovRadiansY = (game.cameraFov + 9 + camEase * .5) * math.pi / 180;
    camera.position.setValues(
      ownX * .22 * (1 - camEase),
      game.cameraHeight + .45 - camEase * .65 + fightRaise,
      ownZ + 12.6 + camEase * 1.8,
    );
    camera.target.setValues(
      ownX * .12 * (1 - camEase),
      .55 + camEase * 1.75 - (fighting ? .15 : 0.0),
      ownZ - 9.0 - camEase * 2.0,
    );

    // Update visible track prop chunks along the camera corridor.
    for (var i = 0; i < _propChunks.length; i++) {
      final chunk = _propChunks[i];
      chunk.setVisible(chunk.minZ <= ownZ + 22.0 && chunk.maxZ >= ownZ - 128.0);
    }

    final moving =
        (game.state == RunnerState.ready ||
            (game.state == RunnerState.running && game.progress < 1)) &&
        !fighting;

    final gateOpen = ((finish - .12) / .95).clamp(0.0, 1.0);
    if ((gateOpen - _lastGateOpen).abs() > 1e-4) {
      _lastGateOpen = gateOpen;
      _doorHingeLeft.rotation = _tmpQuat
        ..setAxisAngle(_axisY, -gateOpen * 1.42);
      _doorHingeRight.rotation = _tmpQuat
        ..setAxisAngle(_axisY, gateOpen * 1.42);
      _flag.position = _tmpVec3..setValues(.62, 9.32 + gateOpen * .65, -.35);
    }
    _flag.rotation = _tmpQuat
      ..setAxisAngle(_axisY, math.sin(clock * 3.6) * .28);
    for (var f = 0; f < _towerFlags.length; f++) {
      _towerFlags[f].rotation = _tmpQuat
        ..setAxisAngle(_axisY, math.sin(clock * 3.6 + f * 1.1) * .26);
    }
    for (var f = 0; f < _castleFlames.length; f++) {
      final flicker = .88 + .18 * math.sin(clock * 11.5 + f * 2.1);
      _castleFlames[f].scale = _tmpVec3
        ..setValues(
          .28 * flicker,
          .44 * (1.0 + .22 * math.cos(clock * 15.0 + f)),
          .28 * flicker,
        );
    }

    _playerHeads.beginFrame();
    _playerTorsos.beginFrame();
    _playerLimbs.beginFrame();
    _enemyHeads.beginFrame();
    _enemyTorsos.beginFrame();
    _enemyLimbs.beginFrame();
    _shadows.beginFrame();
    _dust.beginFrame();
    _sparkles.beginFrame();
    _impacts.beginFrame();
    _popDebris.beginFrame();
    _streaks.beginFrame();

    if (game.coins > _lastCoins || game.gateEffect > .30) {
      _effectStart = clock;
    }
    if (_seenCrowdChange != game.crowdChangeSerial) {
      _seenCrowdChange = game.crowdChangeSerial;
      if (game.crowdChangeDelta > 0) {
        _joinStart = game.crowdChangeTime;
        _joinCount = math.min(6, game.crowdChangeDelta);
      }
    }

    labels.clear();
    final center = ownX * (1 - opening);
    final crowdFrontZ = fighting ? ownZ - .55 : ownZ - 1.25 - opening * 6.5;

    final liveCount = math.min(game.crowdCount, _playerVisualCap());
    final oldCount = renderedCount;
    final unitScale = _gameplayUnitScale * game.visualScale;

    if (!_slotsInitialized) {
      _slotsInitialized = true;
      renderedCount = liveCount;
      for (var i = 0; i < liveCount; i++) {
        final (tx, tz) = _formation(i, liveCount, center, crowdFrontZ);
        _slotX[i] = tx;
        _slotZ[i] = tz;
        _slotScale[i] = unitScale;
        _slotSpawn[i] = -10.0;
      }
    } else if (liveCount != oldCount) {
      if (liveCount > oldCount) {
        for (var i = oldCount; i < liveCount; i++) {
          final (tx, tz) = _formation(i, liveCount, center, crowdFrontZ);
          _slotX[i] = tx + (tx >= center ? .42 : -.42);
          _slotZ[i] = tz + .82;
          _slotScale[i] = .01;
          _slotSpawn[i] = clock + math.min(.40, (i - oldCount) * .014);
        }
      } else {
        final departures = math.min(_maxExitingPool, oldCount - liveCount);
        for (var k = 0; k < departures; k++) {
          final idx = liveCount + k;
          _spawnExitRunner(_slotX[idx], _slotZ[idx], _slotScale[idx], idx);
        }
      }
      renderedCount = liveCount;
    }

    final logicalLoss = _lastLogicalCount - game.crowdCount;
    if (logicalLoss > 0) {
      _damageStart = clock;
      final alreadySpawned = oldCount > liveCount ? (oldCount - liveCount) : 0;
      final extraExits = math.min(4, logicalLoss) - alreadySpawned;
      for (var i = 0; i < extraExits; i++) {
        final side = i.isEven ? -1.0 : 1.0;
        _spawnExitRunner(
          center + side * (.75 + i * .35),
          crowdFrontZ + 1.1 + i * .22,
          unitScale,
          i + _lastLogicalCount,
        );
      }
    }
    _lastCoins = game.coins;
    _lastLogicalCount = game.crowdCount;

    final stepDt = dt > 0 ? dt : 0.0;
    for (var k = 0; k < _exitingPool.length; k++) {
      final ex = _exitingPool[k];
      if (!ex.active) continue;
      ex.age += stepDt;
      if (ex.age >= ex.duration) {
        ex.active = false;
        continue;
      }
      final p = (ex.age / ex.duration).clamp(0.0, 1.0);
      final exX = ex.x + ex.vx * ex.age;
      final exZ = ex.z + ex.vz * ex.age;
      final hopY = math.sin(p * math.pi) * .36 * ex.baseScale;
      final shrinkScale =
          ex.baseScale *
          (p < .20
                  ? (1.0 + .16 * math.sin(p / .20 * math.pi))
                  : (1.0 - _easeInCubic((p - .20) / .80)))
              .clamp(.04, 1.2);
      _runner(
        isPlayer: true,
        x: exX,
        baseY: hopY,
        z: exZ,
        size: shrinkScale,
        t: clock,
        moving: false,
        attacking: false,
        yawOffset: ex.age * 10.5,
        pitchOverride: .24 * p,
        limbSpread: p,
        shadowOpacityScale: 1.0 - p,
      );
      if (p > .28 && p < .82) {
        final dr = .18 * math.sin((p - .28) / .54 * math.pi);
        if (dr > .03) {
          _dust.addRaw(exX, .10 + p * .14, exZ, dr, dr * .75, dr);
        }
      }
    }

    final effectAge = clock - _effectStart;
    if (effectAge < .75 && !fighting) {
      final age = effectAge / .75;
      for (var i = 0; i < 10; i++) {
        final angle = i * math.pi * 2 / 10 + age * 1.4;
        final radius = .08 + .18 * math.sin(age * math.pi);
        _sparkles.addRaw(
          ownX + math.cos(angle) * age * 2.4,
          .28 + math.sin(age * math.pi) * 1.65,
          ownZ - 1.5 + math.sin(angle) * age * 1.6,
          radius,
          radius * 2.0,
          radius,
        );
      }
    }

    // Castle magical rising sparkles during final capture approach.
    if (finish > 0) {
      final castleZ = -game.trackLength - 9.0;
      for (var i = 0; i < 10; i++) {
        final phase = (clock * .85 + i * .19) % 1;
        final sx = -4.2 + (i * .93);
        final sy = 3.5 + phase * 6.2;
        final sr = .16 * math.sin(phase * math.pi);
        if (sr > .02) {
          _sparkles.addRaw(sx, sy, castleZ + .6, sr, sr * 1.8, sr);
        }
      }
    }

    final joinAge = clock - _joinStart;
    if (joinAge >= 0 && joinAge < .68) {
      final t = joinAge / .68;
      for (var j = 0; j < _joinCount; j++) {
        final side = j.isEven ? -1.0 : 1.0;
        _runner(
          isPlayer: true,
          x: ownX + side * (2.6 - 2.1 * t),
          z: ownZ + 1.9 - j * .28,
          size: math.sin(t * math.pi) * unitScale * .95,
          t: clock + j * .12,
          moving: true,
          attacking: false,
        );
      }
    }

    final isPatrolCombat = activeOpponent?.kind == LevelEventKind.patrol;
    final isBossCombat = activeOpponent?.kind == LevelEventKind.boss;
    final combatTargetX = fighting
        ? (isPatrolCombat && activeOpponent.lane != null
              ? RunnerWorldAxes.sceneX(
                  activeOpponent.lane! * RunningMasterGame.laneWidth,
                )
              : center)
        : center;
    final combatBaseZ = fighting
        ? -activeOpponent.at * game.trackLength -
              (isPatrolCombat
                  ? 1.50
                  : isBossCombat
                  ? 3.70
                  : 2.85)
        : crowdFrontZ;

    final lerpAlpha = stepDt <= 0
        ? 1.0
        : (1.0 - math.exp(-(fighting ? 15.5 : 13.0) * stepDt)).clamp(0.0, 1.0);
    for (var i = 0; i < renderedCount; i++) {
      late final double tx;
      late final double tz;
      double? faceYaw;
      var lungeX = 0.0;
      var lungeZ = 0.0;

      final runnerT =
          (fighting ? game.combatTime : clock * game.animationSpeed) + i * .11;
      if (fighting) {
        final (sx, sz, fy) = _surroundFormation(
          i,
          renderedCount,
          combatTargetX,
          combatBaseZ,
          game.combatTime,
          boss: isBossCombat,
          patrol: isPatrolCombat,
        );
        tx = sx;
        tz = sz;
        faceYaw = fy;
        final lungePulse =
            math.max(0.0, math.sin(runnerT * math.pi * 2 * 2.7)) * .26;
        final dx = combatTargetX - _slotX[i];
        final dz = combatBaseZ - _slotZ[i];
        final dist = math.sqrt(dx * dx + dz * dz);
        if (dist > 1e-3) {
          lungeX = (dx / dist) * lungePulse;
          lungeZ = (dz / dist) * lungePulse;
        }
      } else {
        final (fx, fz) = _formation(i, renderedCount, center, crowdFrontZ);
        tx = fx;
        tz = fz;
      }

      _slotX[i] += (tx - _slotX[i]) * lerpAlpha;
      _slotZ[i] += (tz - _slotZ[i]) * lerpAlpha;

      final spawnAt = _slotSpawn[i];
      double growFactor = 1.0;
      if (spawnAt > -1.0) {
        final spawnAge = clock - spawnAt;
        if (spawnAge < 0) continue;
        if (spawnAge < .26) {
          final p = (spawnAge / .26).clamp(0.0, 1.0);
          growFactor = _easeOutBack(p);
          if (spawnAge < .16 && i % 2 == 0) {
            final sr = .12 * math.sin(spawnAge / .16 * math.pi);
            _sparkles.addRaw(
              _slotX[i],
              .65 * unitScale,
              _slotZ[i],
              sr,
              sr * 1.4,
              sr,
            );
          }
        } else {
          _slotSpawn[i] = -10.0;
        }
      }

      final microSize = .96 + (i % 5) * .02;
      final finalSize = unitScale * microSize * growFactor;
      _slotScale[i] = finalSize;

      _runner(
        isPlayer: true,
        x: _slotX[i] + lungeX,
        z: _slotZ[i] + lungeZ,
        size: finalSize,
        t: runnerT,
        moving: moving || (finish > .55 && finish < 2.4),
        attacking: fighting,
        cheer: finish > 2.4,
        yawOverride: faceYaw,
      );

      // Soft 3-lobed running dust clouds behind runners' heels.
      if ((moving || fighting) && i < 16 && i % 2 == 0) {
        final age = (clock * 4.2 + i * .27) % 1;
        final r1 = .21 * math.sin(math.pi * age);
        final r2 = .16 * math.sin(math.pi * ((age + .20) % 1));
        final r3 = .13 * math.sin(math.pi * ((age + .38) % 1));
        if (r1 > .03) {
          final dx = _slotX[i] + .15 * math.sin(i * 1.7);
          final dz = _slotZ[i] + .34 + age * .72;
          _dust.addRaw(dx, .09 + .12 * age, dz, r1, r1 * .72, r1);
          _dust.addRaw(dx - .12, .07 + .10 * age, dz + .09, r2, r2 * .74, r2);
          _dust.addRaw(dx + .10, .06 + .08 * age, dz + .11, r3, r3 * .74, r3);
        }
      }
    }

    // Update active radial balloon-pop droplets.
    for (var f = 0; f < _popFragments.length; f++) {
      final frag = _popFragments[f];
      if (!frag.active) continue;
      frag.age += stepDt;
      if (frag.age >= frag.duration) {
        frag.active = false;
        continue;
      }
      final p = (frag.age / frag.duration).clamp(0.0, 1.0);
      final fx = frag.x + frag.vx * frag.age;
      final fy = math.max(
        .06,
        frag.y + frag.vy * frag.age - .5 * 14.5 * frag.age * frag.age,
      );
      final fz = frag.z + frag.vz * frag.age;
      final r = frag.size * (1.0 - _easeInCubic(p)).clamp(.02, 1.0);
      _popDebris.addRaw(fx, fy, fz, r, r, r);
      if (frag.spark && p < .65) {
        _sparkles.addRaw(fx, fy, fz, r * .95, r * 1.4, r * .95);
      }
    }

    // Subtle motion speed streaks along the track during run/battle.
    if (moving || fighting) {
      final streakCount = fighting ? 10 : 6;
      for (var s = 0; s < streakCount; s++) {
        final phase = (clock * (fighting ? 3.8 : 2.6) + s * .23) % 1;
        final sx = -3.8 + ((s * 1.73) % 7.6);
        final sz = ownZ + 2.5 - phase * 10.5;
        final alphaScale = math.sin(phase * math.pi);
        if (alphaScale > .1) {
          _streaks.addRaw(sx, .035, sz, .045, .012, 1.35 * alphaScale);
        }
      }
    }

    for (var i = 0; i < _features.length; i++) {
      final feature = _features[i];
      final event = feature.event;
      final eventZ = feature.baseZ;
      final active = identical(game.opponent, event);
      final behind = i < game.encounterIndex;
      final passed =
          behind ||
          (event.kind != LevelEventKind.enemy &&
              event.kind != LevelEventKind.boss &&
              event.kind != LevelEventKind.patrol &&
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
        final panelX = RunnerWorldAxes.sceneX(logicalSide * 2.21);
        final collapse = keepGateVisible
            ? (gateAge / .42).clamp(0.0, 1.0)
            : 0.0;
        final targeted =
            !behind &&
            event.kind == LevelEventKind.gate &&
            ((logicalSide < 0 && game.crowdX < 0) ||
                (logicalSide > 0 && game.crowdX >= 0));
        final targetScaleY =
            (1 - collapse) *
            (targeted ? 1.0 + .035 * math.sin(clock * 7.0) : 1.0);

        if (feature.panelScaleY[panelIndex] != targetScaleY) {
          feature.panelScaleY[panelIndex] = targetScaleY;
          feature.gatePanels[panelIndex].scale = _tmpVec3
            ..setValues(1, targetScaleY, 1);
        }

        if (feature.panelTargeted[panelIndex] != targeted) {
          feature.panelTargeted[panelIndex] = targeted;
          final kindIdx = feature.gatePanelKinds[panelIndex];
          feature.gatePanelMeshes[panelIndex].primitives[0].material = targeted
              ? _gateTargetedMats[kindIdx]
              : _gateNormalMats[kindIdx];
        }

        if (collapse > 0 || feature.hadCollapse) {
          feature.gateLabels[panelIndex].position.setValues(
            panelX,
            (1.14 * game.gateScale + .16) * (1 - collapse),
            eventZ + .22,
          );
        }
      }
      if (keepGateVisible) feature.hadCollapse = true;

      final isHidden = passed && !keepGateVisible;
      if (feature.isHidden != isHidden) {
        feature.isHidden = isHidden;
        feature.node.visible = !isHidden;
      }
      if (!passed && feature.rotator != null) {
        feature.rotator!.rotation = _tmpQuat
          ..setAxisAngle(
            _axisY,
            clock * RunningMasterGame.obstacleAngularVelocity,
          );
      }
      if (event.kind != LevelEventKind.enemy &&
          event.kind != LevelEventKind.boss &&
          event.kind != LevelEventKind.patrol) {
        continue;
      }

      final defeated = active && !fighting;
      if ((behind && !active) || defeated || ownZ - eventZ > 72) continue;

      final boss = event.kind == LevelEventKind.boss;
      final patrol = event.kind == LevelEventKind.patrol;
      final enemyCap = patrol
          ? 10
          : (game.graphics == RunnerGraphics.low ? 18 : 34);
      final count = boss ? 1 : math.min(event.value, enemyCap);
      final scale = (boss ? 1.62 : (patrol ? .60 : .64)) * game.visualScale;
      final laneX = patrol && event.lane != null
          ? RunnerWorldAxes.sceneX(event.lane! * RunningMasterGame.laneWidth)
          : 0.0;
      final squadCenterX = active
          ? (patrol ? laneX : center)
          : (laneX + (patrol ? math.sin(clock * 2.1 + i) * .28 : 0.0));
      final opponentZ = active
          ? eventZ - (patrol ? 1.50 : (boss ? 2.75 : 2.85))
          : eventZ - (patrol ? .55 : 0.0);
      final popDur = boss ? .52 : (patrol ? .34 : .42);

      for (var j = 0; j < count; j++) {
        final (x, z) = _formation(
          j,
          count,
          squadCenterX,
          opponentZ,
          reverseRows: true,
        );
        final enemyZ = z - (boss ? .95 : 0.0);
        final hit = active ? ((game.combatTime * 2.5 + j * .27) % 1) : 0.0;
        final threshold = boss
            ? .62
            : patrol
            ? (.08 + .42 * j / math.max(1, count))
            : (.14 + .58 * j / math.max(1, count));
        final defeatedTime = active
            ? game.combatTime - (game.combatDuration * threshold)
            : -1.0;

        if (!active || defeatedTime <= 0) {
          final bossBeat = (boss && active)
              ? (game.combatTime * 2.3) % 1.0
              : 0.0;
          final bossFlinch = (boss && active && bossBeat < .24)
              ? math.sin(bossBeat / .24 * math.pi) * .28
              : 0.0;
          _runner(
            isPlayer: false,
            x: x,
            z: enemyZ - bossFlinch * .30,
            size: scale,
            t: (active ? game.combatTime : clock) + j * .12,
            moving: !active,
            attacking: active,
            facingBack: true,
            pitchOverride: bossFlinch > 0 ? -bossFlinch : null,
          );
          if (active && hit > .62 && hit < .82 && j < 12) {
            for (var p = 0; p < 3; p++) {
              final angle = p * math.pi * 2 / 3 + hit * 17;
              _impacts.addRaw(
                x + math.cos(angle) * .32,
                .52 * scale,
                enemyZ + math.sin(angle) * .32,
                .09,
                .09,
                .09,
              );
            }
          }
          continue;
        }

        // Balloon swell -> crisp POP at `popSplit = 0.62`.
        final d = (defeatedTime / popDur).clamp(0.0, 1.0);
        const popSplit = .62;
        if (d >= popSplit) {
          if (j < _enemyPopTriggered.length && !_enemyPopTriggered[j]) {
            _enemyPopTriggered[j] = true;
            _spawnPopBurst(x, .75 * scale, enemyZ, scale, boss: boss);
            RunnerAudioService.instance.playBalloonPop(boss: boss);
          }
          continue;
        }

        final swellP = (d / popSplit).clamp(0.0, 1.0);
        final elasticSwell = _easeOutBack(swellP).clamp(0.0, 1.2);
        final tremble = math.sin(d * 98) * .14 * swellP;
        final liftY = .32 * swellP * scale;

        _runner(
          isPlayer: false,
          x: x,
          baseY: liftY,
          z: enemyZ,
          size: scale,
          t: clock,
          moving: false,
          attacking: false,
          facingBack: true,
          rollOverride: tremble,
          balloonSwell: elasticSwell,
          shadowOpacityScale: (1.0 - swellP * .4).clamp(.2, 1.0),
        );

        final aura = (.45 + elasticSwell * 1.15) * scale;
        _impacts.addRaw(x, liftY + .85 * scale, enemyZ, aura, aura, aura);
      }

      if (defeated) continue;
      labels.add(
        WorldLabel(
          boss ? 'GUARDIAN  ${event.value}' : '${event.value}',
          vm.Vector3(
            squadCenterX,
            scale * (patrol ? 1.90 : 2.85),
            opponentZ - (boss ? 1.0 : (patrol ? .55 : 1.15)),
          ),
          badge: true,
          enemy: true,
        ),
      );
    }

    for (var i = 0; i < _gateLabels.length; i++) {
      final label = _gateLabels[i];
      if (!_features[label.index].isHidden) {
        labels.add(label);
      }
    }

    if (renderedCount > 0) {
      labels.add(
        WorldLabel(
          '${game.crowdCount}',
          vm.Vector3(
            fighting
                ? combatTargetX.clamp(-3.1, 3.1)
                : center.clamp(-2.85, 2.85),
            fighting ? 1.42 : 1.78,
            fighting
                ? combatBaseZ + (isBossCombat ? 2.65 : 2.35)
                : crowdFrontZ + 1.05 - opening * 1.2,
          ),
          badge: true,
          pulse: game.countPulse,
          celebrate: finish > 0,
        ),
      );
      if (finish > .12 &&
          game.crowdCount < RunningMasterGame.castleCaptureRequirement) {
        labels.add(
          WorldLabel(
            'NEED ${RunningMasterGame.castleCaptureRequirement} RUNNERS',
            vm.Vector3(center, 2.52, crowdFrontZ + 2.2),
            badge: true,
            enemy: true,
          ),
        );
      }
      if (game.gateEffect > 0) {
        final delta = game.lastGateDelta;
        labels.add(
          WorldLabel(
            '${delta >= 0 ? '+' : ''}$delta',
            vm.Vector3(
              center,
              1.95 + 2.8 * (.35 - game.gateEffect),
              ownZ - 4.3,
            ),
            badge: true,
            enemy: delta < 0,
          ),
        );
      }
    }

    // Battle clash radiant golden starburst rays, soft aura & flying sparks centered inside the swarm.
    if (fighting) {
      final combatPhase = game.combatTime;
      final hitPulse = (combatPhase * 2.8) % 1;
      final flash = math.sin(hitPulse * math.pi).clamp(0.0, 1.0);
      final aura = 1.15 + flash * .85;
      _impacts.addRaw(
        combatTargetX,
        .90,
        combatBaseZ,
        aura * 1.45,
        aura * .95,
        aura * .75,
      );
      _sparkles.addRaw(
        combatTargetX,
        .95,
        combatBaseZ,
        .36 + flash * .24,
        .36 + flash * .24,
        .36 + flash * .24,
      );

      for (var r = 0; r < 6; r++) {
        final angle = r * math.pi / 6 + combatPhase * 2.2;
        final rayLen = 1.6 + flash * 1.45;
        _rayMat
          ..setIdentity()
          ..setTranslationRaw(combatTargetX, .95, combatBaseZ)
          ..rotateZ(angle)
          ..scaleByDouble(.09, rayLen, .09, 1);
        _sparkles.addMatrix(_rayMat);
      }

      for (var p = 0; p < 12; p++) {
        final angle = p * math.pi * 2 / 12 + combatPhase * 5.6;
        final dist = .95 + flash * 1.35;
        final sr = .12 + flash * .12;
        _sparkles.addRaw(
          combatTargetX + math.cos(angle) * dist,
          .58 + math.sin(angle * 2).abs() * .95,
          combatBaseZ + math.sin(angle) * .45,
          sr,
          sr * 1.4,
          sr,
        );
      }
    }

    _playerHeads.endFrame();
    _playerTorsos.endFrame();
    _playerLimbs.endFrame();
    _enemyHeads.endFrame();
    _enemyTorsos.endFrame();
    _enemyLimbs.endFrame();
    _shadows.endFrame();
    _dust.endFrame();
    _sparkles.endFrame();
    _impacts.endFrame();
    _streaks.endFrame();
    _popDebris.endFrame();
  }

  void _spawnPopBurst(
    double x,
    double y,
    double z,
    double scale, {
    bool boss = false,
  }) {
    final count = boss ? 18 : 10;
    for (var i = 0; i < count; i++) {
      _PopFragment? frag;
      for (var k = 0; k < _popFragments.length; k++) {
        if (!_popFragments[k].active) {
          frag = _popFragments[k];
          break;
        }
      }
      frag ??= _popFragments[i % _popFragments.length];
      final angle = (i / count) * math.pi * 2 + (x * 1.7 + i * .31);
      final elev = .35 + (i % 3) * .35;
      final speed = (boss ? 4.2 : 2.9) + (i % 4) * .55;
      frag
        ..active = true
        ..x = x
        ..y = y
        ..z = z
        ..vx = math.cos(angle) * speed
        ..vy = speed * .85 * elev
        ..vz = math.sin(angle) * speed
        ..age = 0
        ..duration = boss ? .56 : .44
        ..size = (boss ? .34 : .20) * (1.0 + (i % 2) * .25)
        ..spark = i.isEven;
    }
    final burstScale = (boss ? 3.2 : 1.75) * scale;
    _impacts.addRaw(x, y, z, burstScale, burstScale, burstScale);
    _dust.addRaw(
      x,
      y * .55,
      z,
      burstScale * .52,
      burstScale * .35,
      burstScale * .52,
    );
  }

  /// Concentric circling swarm formation covering the active enemies or boss.
  (double, double, double) _surroundFormation(
    int i,
    int count,
    double targetX,
    double targetZ,
    double clock, {
    required bool boss,
    required bool patrol,
  }) {
    final baseR = boss ? 1.50 : (patrol ? .92 : 1.18);
    const ringStep = .54;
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
        clock * (ring.isEven ? .95 : -.75);
    final radius =
        (baseR + ring * ringStep) * (.92 + .10 * math.sin(clock * 6.5 + i));
    final rx = (targetX + math.cos(angle) * radius).clamp(-4.15, 4.15);
    final rz = targetZ + math.sin(angle) * radius;
    final faceYaw = math.atan2(-(targetX - rx), -(targetZ - rz));
    return (rx, rz, faceYaw);
  }

  void _spawnExitRunner(double x, double z, double baseScale, int seed) {
    _ExitingRunner? target;
    for (var k = 0; k < _exitingPool.length; k++) {
      if (!_exitingPool[k].active) {
        target = _exitingPool[k];
        break;
      }
    }
    target ??= _exitingPool[seed % _exitingPool.length];
    target
      ..active = true
      ..x = x
      ..z = z
      ..vx = (seed.isEven ? -1.0 : 1.0) * (.9 + (seed % 3) * .42)
      ..vz = .75 + (seed % 4) * .32
      ..age = 0
      ..duration = .40
      ..baseScale = baseScale;
  }

  int _playerVisualCap() => switch (game.graphics) {
    RunnerGraphics.low => 22,
    RunnerGraphics.medium => 36,
    RunnerGraphics.automatic || RunnerGraphics.high => 56,
  };

  /// Staggered teardrop / chevron formation packed cleanly for high crowd density.
  (double, double) _formation(
    int i,
    int count,
    double center,
    double z, {
    bool reverseRows = false,
  }) {
    if (count == 1) return (center, z);
    final dir = reverseRows ? -1.0 : 1.0;
    const smallPattern = [2, 3, 3, 4, 3];
    const largePattern = [3, 4, 5, 6, 7, 7, 6, 6, 5, 4, 3];
    final pattern = count <= 12 ? smallPattern : largePattern;
    var remaining = i;
    var row = 0;
    var rowWidth = pattern[0];
    while (true) {
      rowWidth = row < pattern.length ? pattern[row] : 5;
      if (remaining < rowWidth) break;
      remaining -= rowWidth;
      row++;
    }
    final actualWidth = math.min(rowWidth, count - (i - remaining));
    final step = (.54 * game.spacingScale).clamp(.42, .68);
    final rowCenter = center.clamp(
      -4.02 + step * (actualWidth - 1) / 2,
      4.02 - step * (actualWidth - 1) / 2,
    );
    final rowStride = .54 * game.spacingScale;
    final jitterX = .045 * math.sin(i * 3.1);
    final jitterZ = .055 * math.cos(i * 2.3);
    return (
      rowCenter + (remaining - (actualWidth - 1) / 2) * step + jitterX,
      z + dir * row * rowStride + jitterZ,
    );
  }

  void _runner({
    required bool isPlayer,
    required double x,
    double baseY = 0,
    required double z,
    required double size,
    required double t,
    required bool moving,
    required bool attacking,
    bool facingBack = false,
    bool cheer = false,
    bool hasCrown = false,
    double? pitchOverride,
    double rollOverride = 0,
    double? yawOverride,
    double yawOffset = 0,
    double limbSpread = 0,
    double balloonSwell = 0,
    double shadowOpacityScale = 1,
  }) {
    final heads = isPlayer ? _playerHeads : _enemyHeads;
    final torsos = isPlayer ? _playerTorsos : _enemyTorsos;
    final limbs = isPlayer ? _playerLimbs : _enemyLimbs;

    final isIdlePose =
        !moving &&
        !attacking &&
        !cheer &&
        pitchOverride == null &&
        limbSpread == 0 &&
        balloonSwell == 0;
    final phase = t * math.pi * 2 * (attacking ? 2.7 : 2.35);
    final gait = moving ? math.sin(phase) : 0.0;
    final bounce = moving
        ? .070 * (1 - math.cos(phase * 2))
        : isIdlePose
        ? .018 * (1 + math.sin(t * 2.2))
        : .012 * math.sin(t * 3);
    final forwardLean = moving
        ? .12
        : (attacking ? (isPlayer ? .26 : .14) : 0.0);
    final pitch = pitchOverride ?? -forwardLean;
    final face = facingBack ? -1.0 : 1.0;
    final idleYaw = hasCrown ? .08 * math.sin(t * 1.25) : 0.0;
    final yaw =
        yawOverride ??
        ((facingBack ? math.pi : 0) + gait * .06 + yawOffset + idleYaw);

    _rootMat
      ..setIdentity()
      ..setTranslationRaw(x, baseY + bounce * size, z)
      ..rotateX(pitch)
      ..rotateY(yaw)
      ..rotateZ(
        (isPlayer ? _steeringLean : 0.0) +
            rollOverride +
            ((t - _damageStart).abs() < .3
                ? .08 * math.sin((t - _damageStart) * 32)
                : 0),
      )
      ..scaleByDouble(size, size, size, 1);

    final headScale = .74 * (1.0 + balloonSwell * .65);
    final xzSwell = 1.0 + balloonSwell * .95;
    final ySwell = 1.0 + balloonSwell * .58;

    // Smooth plump head, seamless collar, and continuous rounded/balloon torso.
    _setRawMatrix(
      _localMat,
      0,
      1.42 + balloonSwell * .18,
      -.02,
      headScale,
      headScale,
      headScale,
    );
    heads.addProduct(_rootMat, _localMat);
    if (hasCrown) {
      _setRawMatrix(_localMat, 0, 1.71, -.02, .54, .54, .54);
      _portraitCrowns.addProduct(_rootMat, _localMat);
    }
    _setRawMatrix(_localMat, 0, 1.12, 0, .32 * xzSwell, .24, .30 * xzSwell);
    heads.addProduct(_rootMat, _localMat);
    _setRawMatrix(
      _localMat,
      0,
      .82,
      0,
      .58 * xzSwell,
      .66 * ySwell,
      .52 * xzSwell,
    );
    torsos.addProduct(_rootMat, _localMat);

    for (var sIdx = 0; sIdx < 2; sIdx++) {
      final side = sIdx == 0 ? -1 : 1;
      final stride = gait * side;
      final punch = attacking
          ? math
                .pow(math.max(0, math.sin(phase + (side < 0 ? math.pi : 0))), 2)
                .toDouble()
          : 0.0;
      final armSplayZ = balloonSwell > 0
          ? side * (.55 + balloonSwell * .85)
          : limbSpread > 0
          ? side * (1.15 * limbSpread)
          : side *
                (cheer
                    ? 2.35 + .14 * math.sin(phase)
                    : isIdlePose
                    ? .16 + .04 * math.sin(t * 2.2)
                    : .08);
      final armRotX = limbSpread > 0
          ? -.35 * limbSpread
          : cheer
          ? 0.0
          : isIdlePose
          ? -.08 + .05 * math.sin(t * 2.2 + side * .5)
          : (attacking && !isPlayer
                ? .55 + punch * .85
                : -.82 * stride + punch * 1.45);

      // Seamless shoulder joint -> upper arm -> elbow -> forearm -> mitten fist.
      _jointMat
        ..setIdentity()
        ..setTranslationRaw(side * (.24 + balloonSwell * .22), 1.00, 0)
        ..rotateZ(armSplayZ)
        ..rotateX(armRotX);
      _jointWorldMat.setFrom(_rootMat);
      _jointWorldMat.multiply(_jointMat);

      _setRawMatrix(_localMat, 0, 0, 0, .27, .27, .27);
      heads.addProduct(_jointWorldMat, _localMat);
      _setRawMatrix(_localMat, 0, -.10, 0, .235, .30, .235);
      limbs.addProduct(_jointWorldMat, _localMat);

      _subJointMat
        ..setFrom(_jointMat)
        ..translateByDouble(0, -.195, 0, 1)
        ..rotateX(
          cheer
              ? -.22
              : isIdlePose
              ? -.18
              : limbSpread > 0
              ? -.25
              : -.48 - .32 * math.max(0, -stride) - punch * .5,
        );
      _subJointWorldMat.setFrom(_rootMat);
      _subJointWorldMat.multiply(_subJointMat);

      _setRawMatrix(_localMat, 0, 0, 0, .225, .225, .225);
      heads.addProduct(_subJointWorldMat, _localMat);
      _setRawMatrix(_localMat, 0, -.105, 0, .215, .29, .215);
      limbs.addProduct(_subJointWorldMat, _localMat);
      _setRawMatrix(_localMat, 0, -.21, -.02, .23, .23, .23);
      heads.addProduct(_subJointWorldMat, _localMat);

      final legSplayZ = limbSpread > 0
          ? side * (.34 * limbSpread)
          : (attacking && !isPlayer ? side * .12 : 0.0);
      final hipPitch = limbSpread > 0
          ? -.42 * limbSpread
          : (attacking && !isPlayer ? -.22 : .88 * stride);

      // Seamless hip joint -> thigh -> knee -> shin -> smooth capsule boot.
      _jointMat
        ..setIdentity()
        ..setTranslationRaw(side * .15, .60, .01)
        ..rotateZ(legSplayZ)
        ..rotateX(hipPitch);
      _jointWorldMat.setFrom(_rootMat);
      _jointWorldMat.multiply(_jointMat);

      _setRawMatrix(_localMat, 0, 0, 0, .26, .26, .26);
      heads.addProduct(_jointWorldMat, _localMat);
      _setRawMatrix(_localMat, 0, -.11, 0, .245, .35, .245);
      limbs.addProduct(_jointWorldMat, _localMat);

      _subJointMat
        ..setFrom(_jointMat)
        ..translateByDouble(0, -.22, 0, 1)
        ..rotateX(
          isIdlePose
              ? -.05
              : limbSpread > 0
              ? -.20 * limbSpread
              : -.14 - .98 * math.max(0, -stride),
        );
      _subJointWorldMat.setFrom(_rootMat);
      _subJointWorldMat.multiply(_subJointMat);

      _setRawMatrix(_localMat, 0, 0, 0, .23, .23, .23);
      heads.addProduct(_subJointWorldMat, _localMat);
      _setRawMatrix(_localMat, 0, -.11, 0, .22, .34, .22);
      limbs.addProduct(_subJointWorldMat, _localMat);
      _setRawMatrix(
        _localMat,
        0,
        -.24,
        -.06,
        .25,
        .38,
        .21,
        pitch: math.pi / 2,
      );
      limbs.addProduct(_subJointWorldMat, _localMat);
    }

    if (game.shadowOpacity > 0 && shadowOpacityScale > .05) {
      final shadowY = hasCrown ? baseY + .015 : .018;
      _setRawMatrix(
        _shadowMat,
        x - .08 * face,
        shadowY,
        z + .05,
        1.32 * size * shadowOpacityScale,
        1,
        .98 * size * shadowOpacityScale,
      );
      _shadows.addMatrix(_shadowMat);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _level.removeAll();
    _features.clear();
    for (final chunk in _propChunks) {
      chunk.clearStorage();
    }
    _propChunks.clear();
    _gateLabels.clear();
    _towerFlags.clear();
    _castleFlames.clear();
    labels.clear();
    for (var k = 0; k < _exitingPool.length; k++) {
      _exitingPool[k].active = false;
    }
    for (var k = 0; k < _popFragments.length; k++) {
      _popFragments[k].active = false;
    }
    _activeCombatEvent = null;
    _enemyPopTriggered.fillRange(0, _enemyPopTriggered.length, false);
    _playerHeads.clearStorage();
    _playerTorsos.clearStorage();
    _playerLimbs.clearStorage();
    _portraitCrowns.clearStorage();
    _enemyHeads.clearStorage();
    _enemyTorsos.clearStorage();
    _enemyLimbs.clearStorage();
    _shadows.clearStorage();
    _dust.clearStorage();
    _sparkles.clearStorage();
    _impacts.clearStorage();
    _popDebris.clearStorage();
    _streaks.clearStorage();
    scene.dispose();
  }
}

class _PopFragment {
  bool active = false;
  double x = 0;
  double y = 0;
  double z = 0;
  double vx = 0;
  double vy = 0;
  double vz = 0;
  double age = 0;
  double duration = .45;
  double size = .20;
  bool spark = false;
}

class _ExitingRunner {
  bool active = false;
  double x = 0;
  double z = 0;
  double vx = 0;
  double vz = 0;
  double age = 0;
  double duration = .40;
  double baseScale = .62;
}

double _easeOutCubic(double t) {
  final inv = 1.0 - t.clamp(0.0, 1.0);
  return 1.0 - inv * inv * inv;
}

double _easeInCubic(double t) {
  final c = t.clamp(0.0, 1.0);
  return c * c * c;
}

double _easeOutBack(double t) {
  final x = t.clamp(0.0, 1.0) - 1.0;
  const c1 = 1.70158;
  const c3 = c1 + 1.0;
  return 1.0 + c3 * x * x * x + c1 * x * x;
}

class WorldLabel {
  WorldLabel(
    this.text,
    this.position, {
    this.index = -1,
    this.badge = false,
    this.enemy = false,
    this.pulse = 0,
    this.celebrate = false,
  });

  final String text;
  vm.Vector3 position;
  final int index;
  final bool badge;
  final bool enemy;
  final double pulse;
  final bool celebrate;
}

class _TrackFeature {
  _TrackFeature(
    this.node,
    this.rotator,
    this.event, {
    required this.baseZ,
    this.gatePanels = const [],
    this.gatePanelKinds = const [],
    this.gatePanelMeshes = const [],
    this.gateLabels = const [],
  }) : panelTargeted = List<bool>.filled(gatePanels.length, false),
       panelScaleY = List<double>.filled(gatePanels.length, 1.0);

  final Node node;
  final Node? rotator;
  final LevelEvent event;
  final double baseZ;
  final List<Node> gatePanels;
  final List<int> gatePanelKinds;
  final List<Mesh> gatePanelMeshes;
  final List<WorldLabel> gateLabels;
  final List<bool> panelTargeted;
  final List<double> panelScaleY;
  bool isHidden = false;
  bool hadCollapse = false;
  double? consumedAt;
}

class _PropChunk {
  _PropChunk(
    this.minZ,
    this.maxZ, {
    required this.trunks,
    required this.crowns,
    required this.crownCaps,
    required this.bushes,
    required this.lanternPosts,
    required this.lanternOrbs,
  });

  final double minZ;
  final double maxZ;
  final Node node = Node(name: 'PropChunk');
  final _Batch trunks;
  final _Batch crowns;
  final _Batch crownCaps;
  final _Batch bushes;
  final _Batch lanternPosts;
  final _Batch lanternOrbs;
  bool _isEmpty = true;

  bool get isEmpty => _isEmpty;

  void attachTo(Node parent) {
    final nonEmpty = [
      trunks,
      crowns,
      crownCaps,
      bushes,
      lanternPosts,
      lanternOrbs,
    ].where((b) => b.mesh.instanceCount > 0);
    _isEmpty = nonEmpty.isEmpty;
    if (_isEmpty) return;
    for (final b in nonEmpty) {
      node.add(b.node);
    }
    parent.add(node);
  }

  void setVisible(bool visible) {
    if (node.visible != visible) {
      node.visible = visible;
    }
  }

  void clearStorage() {
    trunks.clearStorage();
    crowns.clearStorage();
    crownCaps.clearStorage();
    bushes.clearStorage();
    lanternPosts.clearStorage();
    lanternOrbs.clearStorage();
    node.removeAll();
  }
}

void _setRawMatrix(
  vm.Matrix4 m,
  double x,
  double y,
  double z,
  double w,
  double h,
  double d, {
  double pitch = 0,
}) {
  if (pitch == 0) {
    m.setZero();
    final s = m.storage;
    s[0] = w;
    s[5] = h;
    s[10] = d;
    s[12] = x;
    s[13] = y;
    s[14] = z;
    s[15] = 1.0;
    return;
  }
  m
    ..setIdentity()
    ..setTranslationRaw(x, y, z)
    ..rotateX(pitch)
    ..scaleByDouble(w, h, d, 1);
}

void _collapseSlot(vm.Matrix4 target, double x, double y, double z) {
  target.setZero();
  final s = target.storage;
  s[12] = x;
  s[13] = y;
  s[14] = z;
  s[15] = 1.0;
}

class _Batch {
  _Batch(
    Geometry geometry,
    Material material, {
    bool dynamicBatch = true,
    bool cullInstances = false,
    int initialPoolCapacity = 0,
  }) : _dynamic = dynamicBatch,
       mesh = InstancedMesh(
         geometry: geometry,
         material: material,
         cullInstances: cullInstances,
       ) {
    node.addComponent(InstancedMeshComponent(mesh));
    if (initialPoolCapacity > 0) {
      for (var i = 0; i < initialPoolCapacity; i++) {
        _pool.add(vm.Matrix4.identity());
      }
    }
  }

  final bool _dynamic;
  final InstancedMesh mesh;
  final node = Node();
  final _pool = <vm.Matrix4>[];
  final vm.Matrix4 _scratch = vm.Matrix4.identity();
  int _count = 0;
  int _activeCount = 0;
  int _committedCap = 0;
  MeshDrawSelection _selection = const MeshDrawSelection(instanceCount: 0);

  MeshDrawSelection _selectActive(MeshDrawContext _) => _selection;

  void addStaticRaw(
    double x,
    double y,
    double z,
    double w,
    double h,
    double d, {
    double pitch = 0,
  }) {
    _setRawMatrix(_scratch, x, y, z, w, h, d, pitch: pitch);
    mesh.addInstance(_scratch);
  }

  void beginFrame() {
    _count = 0;
  }

  vm.Matrix4 _acquire() {
    if (_count < _pool.length) {
      return _pool[_count++];
    }
    final m = vm.Matrix4.identity();
    _pool.add(m);
    _count++;
    return m;
  }

  void addRaw(
    double x,
    double y,
    double z,
    double w,
    double h,
    double d, {
    double pitch = 0,
  }) {
    _setRawMatrix(_acquire(), x, y, z, w, h, d, pitch: pitch);
  }

  void addMatrix(vm.Matrix4 transform) {
    _acquire().setFrom(transform);
  }

  void addProduct(vm.Matrix4 a, vm.Matrix4 b) {
    _acquire()
      ..setFrom(a)
      ..multiply(b);
  }

  void endFrame() {
    if (!_dynamic) return;
    if (_count == 0) {
      if (node.visible) node.visible = false;
      _activeCount = 0;
      if (_selection.instanceCount != 0) {
        _selection = const MeshDrawSelection(instanceCount: 0);
      }
      return;
    }

    if (!node.visible) node.visible = true;
    mesh.drawSelector ??= _selectActive;

    final existingUpdateCount = math.min(_count, _committedCap);
    final clearStart = _count;
    final clearEnd = math.min(_activeCount, _committedCap);

    if (existingUpdateCount > 0 || clearEnd > clearStart) {
      final anchor = _pool[0].storage;
      final ax = anchor[12];
      final ay = anchor[13];
      final az = anchor[14];
      mesh.updateInstanceTransforms((instances) {
        for (var i = 0; i < existingUpdateCount; i++) {
          instances[i].setFrom(_pool[i]);
        }
        // Collapse tail slots inside the active crowd so aggregateBounds never
        // keeps stale far-away coordinates from earlier passes.
        for (var i = clearStart; i < clearEnd; i++) {
          _collapseSlot(instances[i], ax, ay, az);
        }
      }, recomputeWinding: false);
    }

    while (_committedCap < _count) {
      mesh.addInstance(_pool[_committedCap]);
      _committedCap++;
    }

    _activeCount = _count;
    if (_selection.instanceCount != _activeCount) {
      _selection = MeshDrawSelection(instanceCount: _activeCount);
    }
  }

  void clearStorage() {
    _count = 0;
    _activeCount = 0;
    _committedCap = 0;
    _pool.clear();
    mesh.drawSelector = null;
    mesh.clearInstances();
  }
}

class Curves {
  static double easeOutCubic(double t) {
    final inv = 1 - t.clamp(0.0, 1.0);
    return 1 - inv * inv * inv;
  }
}
