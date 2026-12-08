import 'dart:math' as math;

import 'package:flame/game.dart';
import 'package:flutter/painting.dart';

import '../running_master_game.dart';
import 'atlas_batcher.dart';

/// Flame Home-screen hero showcase: a front-facing, breathing crowned runner
/// on a royal pedestal with a warm halo, rim glints, and ambient sparkles.
/// The hero pops in smoothly once the atlases resolve so the Home UI never
/// waits on texture decode.
class RunnerHeroShowcaseGame extends FlameGame {
  RunnerHeroShowcaseGame({required this.logic});

  final RunningMasterGame logic;
  final Paint _paint = Paint()..filterQuality = FilterQuality.medium;
  final Paint _glowPaint = Paint()..filterQuality = FilterQuality.medium;
  double _elapsed = 0;
  double _readyAt = -1;
  bool _ready = false;
  String _lastSkin = '';
  double _skinSwapAt = -10;

  /// Seconds since the hero became drawable (for tests / fade-in).
  double get revealProgress =>
      _readyAt < 0 ? 0 : ((_elapsed - _readyAt) / _revealDuration).clamp(0, 1);

  static const double _revealDuration = .42;

  /// Clip used for the hero in [skin], preferring the front-facing pose.
  static String heroClipFor(RunningMasterGame logic) {
    final prefix = logic.art.skinPrefix(logic.selectedSkin);
    final clips = logic.art.clips;
    if (clips.containsKey('${prefix}idle_front')) return '${prefix}idle_front';
    if (clips.containsKey('idle_front')) return 'idle_front';
    return clips.containsKey('${prefix}idle') ? '${prefix}idle' : 'idle';
  }

  @override
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    await logic.art.ready;
    _ready = true;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt.clamp(0.0, .05);
    if (_ready && _readyAt < 0) _readyAt = _elapsed;
    if (_lastSkin != logic.selectedSkin) {
      if (_lastSkin.isNotEmpty) _skinSwapAt = _elapsed;
      _lastSkin = logic.selectedSkin;
    }
  }

  static double _easeOutBack(double t) {
    final x = t.clamp(0.0, 1.0) - 1.0;
    const c1 = 1.70158;
    const c3 = c1 + 1.0;
    return 1.0 + c3 * x * x * x + c1 * x * x;
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (!_ready || size.x <= 0 || size.y <= 0) return;

    final art = logic.art;
    final unit = (size.y / 844).clamp(.68, 1.35);
    final pedCenter = Offset(size.x / 2, size.y * .61);
    final reveal = revealProgress.toDouble();
    final fade = reveal * reveal * (3 - 2 * reveal);
    // Pop on reveal and a quick bounce when the skin changes.
    final swapT = ((_elapsed - _skinSwapAt) / .32).clamp(0.0, 1.0);
    final swapPop = swapT < 1 ? math.sin(swapT * math.pi) * .07 : 0.0;
    final pop = (.86 + .14 * _easeOutBack(reveal)) * (1 + swapPop);
    _paint.color = Color.fromRGBO(255, 255, 255, fade);

    final pedClip = art.clips['home_pedestal']!;
    final pedSrc = pedClip.frames.first;
    // Lower bounds never exceed the box (small boxes must not throw).
    final pedW = (210.0 * unit)
        .clamp(math.min(135.0, size.x * .62), size.x * .62)
        .toDouble();
    final pedH = pedW * (pedSrc.height / pedSrc.width);
    final heroH =
        (214.0 * unit)
            .clamp(math.min(132.0, size.y * .34), size.y * .34)
            .toDouble() *
        pop;
    final footCenter = Offset(pedCenter.dx, pedCenter.dy - pedH * .10);

    // Warm royal halo behind the hero and a golden pool of light on the deck.
    final glowClip = art.clips['lantern_glow'];
    if (glowClip != null) {
      final gSrc = glowClip.frames.first;
      final gAtlas = art.atlasFor('lantern_glow');
      final breathe = .92 + .08 * math.sin(_elapsed * 1.9);
      final haloR = heroH * .62 * breathe;
      _glowPaint.color = Color.fromRGBO(255, 255, 255, .55 * fade);
      canvas.drawImageRect(
        gAtlas,
        gSrc,
        Rect.fromCenter(
          center: Offset(footCenter.dx, footCenter.dy - heroH * .48),
          width: haloR * 2,
          height: haloR * 2,
        ),
        _glowPaint,
      );
      _glowPaint.color = Color.fromRGBO(255, 255, 255, .75 * fade);
      canvas.drawImageRect(
        gAtlas,
        gSrc,
        Rect.fromCenter(
          center: Offset(pedCenter.dx, pedCenter.dy - pedH * .08),
          width: pedW * 1.15,
          height: pedH * .82,
        ),
        _glowPaint,
      );
    }

    canvas.drawImageRect(
      art.atlasFor('home_pedestal'),
      pedSrc,
      Rect.fromCenter(center: pedCenter, width: pedW, height: pedH),
      _paint,
    );

    // Tight contact shadow on the pedestal deck, breathing with the hero.
    final heroClipName = heroClipFor(logic);
    final heroClip = art.clips[heroClipName]!;
    final heroSrc = heroClip.frames[heroClip.indexAt(_elapsed)];
    final shadowClip = art.clips['runner_shadow']!;
    final shadowSrc = shadowClip.frames.first;
    final shadowW = heroH * .46 * (1 - .03 * math.sin(_elapsed * 2.6));
    final shadowH = shadowW * (shadowSrc.height / shadowSrc.width) * .8;
    canvas.drawImageRect(
      art.atlasFor('runner_shadow'),
      shadowSrc,
      Rect.fromCenter(center: footCenter, width: shadowW, height: shadowH),
      _paint,
    );

    // Front-facing hero in the selected skin (crown baked onto the head).
    final heroW = heroH * (heroSrc.width / heroSrc.height);
    final heroRect = Rect.fromLTWH(
      footCenter.dx - heroW * heroClip.anchor.dx,
      footCenter.dy - heroH * heroClip.anchor.dy,
      heroW,
      heroH,
    );
    canvas.drawImageRect(art.atlasFor(heroClipName), heroSrc, heroRect, _paint);

    // Legacy fallback: only float a separate crown on rear-view idle art.
    if (!heroClipName.endsWith('idle_front')) {
      final crownClip = art.clips['crown']!;
      final crownSrc = crownClip.frames.first;
      final crownW = heroH * .28;
      final crownH = crownW * (crownSrc.height / crownSrc.width);
      canvas.drawImageRect(
        art.atlasFor('crown'),
        crownSrc,
        Rect.fromLTWH(
          footCenter.dx - crownW * crownClip.anchor.dx,
          heroRect.top + heroH * .16 - crownH * crownClip.anchor.dy,
          crownW,
          crownH,
        ),
        _paint,
      );
    }

    // Rim glints orbiting the pedestal edge + ambient rising sparkles.
    final sparkClip = art.clips['sparkle']!;
    final sparkAtlas = art.atlasFor('sparkle');
    for (var i = 0; i < 3; i++) {
      final a = _elapsed * .9 + i * 2.094;
      final gx = pedCenter.dx + math.cos(a) * pedW * .40;
      final gy = pedCenter.dy - pedH * .16 + math.sin(a) * pedH * .14;
      final gs = 12.0 * unit * (.6 + .4 * math.sin(_elapsed * 4 + i)) * fade;
      if (math.sin(a) < -.2 || gs <= 1) continue; // hidden behind the hero
      canvas.drawImageRect(
        sparkAtlas,
        sparkClip.frames[sparkClip.indexAt(_elapsed + i * .3)],
        Rect.fromCenter(center: Offset(gx, gy), width: gs, height: gs),
        _paint,
      );
    }
    for (var i = 0; i < 4; i++) {
      final phase = (_elapsed * .45 + i * .25) % 1;
      final side = i.isEven ? -1.0 : 1.0;
      final sx =
          pedCenter.dx + side * (pedW * .42 + math.sin(phase * math.pi) * 14);
      final sy = footCenter.dy - phase * heroH * 1.05;
      final spSize = 18.0 * unit * math.sin(phase * math.pi);
      if (spSize <= 1) continue;
      final src = sparkClip.frames[sparkClip.indexAt(_elapsed + i * .2)];
      canvas.drawImageRect(
        sparkAtlas,
        src,
        Rect.fromCenter(center: Offset(sx, sy), width: spSize, height: spSize),
        _paint,
      );
    }
    _paint.color = const Color(0xffffffff);
  }
}

/// Flame preview of the Kingdom's royal purple & gold fortress.
class RunnerCastleShowcaseGame extends FlameGame {
  RunnerCastleShowcaseGame({required this.logic});

  final RunningMasterGame logic;
  final NightBackdropCache _backdropCache = NightBackdropCache();
  final WorldBackdropPainter _worldBackdrop = WorldBackdropPainter();
  final Paint _paint = Paint()..filterQuality = FilterQuality.medium;
  double _elapsed = 0;
  bool _ready = false;

  @override
  Color backgroundColor() => const Color(0xff13245c);

  @override
  Future<void> onLoad() async {
    await logic.art.ready;
    try {
      await logic.art.loadWorld(logic.worldIndex);
    } catch (_) {
      // Falls back to the procedural night sky.
    }
    _ready = true;
  }

  @override
  void onRemove() {
    _backdropCache.dispose();
    super.onRemove();
  }

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt.clamp(0.0, .05);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (!_ready || size.x <= 0 || size.y <= 0) return;

    final viewport = Size(size.x, size.y);
    final world = logic.art.worldOrFallback(logic.worldIndex);
    if (world != null) {
      // Kingdom card: the current world's skyline behind the castle.
      _worldBackdrop.paint(canvas, viewport, world, size.y * .86);
    } else {
      _backdropCache.paint(canvas, viewport, logic.themeIndex);
    }

    final art = logic.art;
    final facadeClip = art.clips['castle_facade']!;
    final interiorClip = art.clips['castle_interior']!;
    final doorLClip = art.clips['castle_door_left']!;
    final doorRClip = art.clips['castle_door_right']!;
    final castleAtlas = art.atlasFor('castle_facade');
    final fSrc = facadeClip.frames.first;

    final targetH = size.y * .90;
    final targetW = targetH * (fSrc.width / fSrc.height);
    final dest = Rect.fromCenter(
      center: Offset(size.x / 2, size.y * .54),
      width: targetW,
      height: targetH,
    );

    canvas.drawImageRect(castleAtlas, interiorClip.frames.first, dest, _paint);
    canvas.drawImageRect(castleAtlas, doorLClip.frames.first, dest, _paint);
    canvas.drawImageRect(castleAtlas, doorRClip.frames.first, dest, _paint);
    canvas.drawImageRect(castleAtlas, fSrc, dest, _paint);

    // Subtle celebration sparkles around conquered castle spires.
    final sparkClip = art.clips['sparkle']!;
    final sparkAtlas = art.atlasFor('sparkle');
    for (var i = 0; i < 4; i++) {
      final phase = (_elapsed * .6 + i * .25) % 1;
      final sx = dest.left + dest.width * (.22 + i * .18);
      final sy = dest.top + dest.height * (.35 - phase * .22);
      final sSize = dest.width * .10 * math.sin(phase * math.pi);
      if (sSize <= 1) continue;
      canvas.drawImageRect(
        sparkAtlas,
        sparkClip.frames[sparkClip.indexAt(_elapsed + i * .2)],
        Rect.fromCenter(center: Offset(sx, sy), width: sSize, height: sSize),
        _paint,
      );
    }
  }
}
