import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../perspective_projector.dart';
import '../runner_art.dart';

/// Pooled `Canvas.drawAtlas` batcher supporting contiguous atlas flush runs
/// so strict depth sorting never forfeits GPU instanced sprite batching.
class AtlasBatchFlusher {
  final List<ui.RSTransform> _transforms = <ui.RSTransform>[];
  final List<Rect> _rects = <Rect>[];
  final List<Color> _colors = <Color>[];
  final Paint _paint = Paint()..filterQuality = FilterQuality.medium;

  bool _hasColorTint = false;
  ui.Image? _activeAtlas;
  int batchFlushCount = 0;

  void resetFrameCounters() {
    batchFlushCount = 0;
  }

  void add({
    required Canvas canvas,
    required ui.Image atlas,
    required Rect src,
    required double x,
    required double y,
    required double scaleX,
    required double scaleY,
    required double rotation,
    required double anchorX,
    required double anchorY,
    Color color = const Color(0xffffffff),
  }) {
    if (_activeAtlas != null && !identical(_activeAtlas, atlas)) {
      flush(canvas);
    }
    _activeAtlas = atlas;
    if (color.toARGB32() != 0xffffffff) {
      _hasColorTint = true;
    }

    // When non-uniform scale (e.g. horizontal mirror or castle door leaf swing)
    // is needed, flush and issue drawImageRect cleanly.
    if ((scaleX - scaleY).abs() > 1e-3) {
      flush(canvas);
      canvas.save();
      canvas.translate(x, y);
      if (rotation.abs() > 1e-4) canvas.rotate(rotation);
      canvas.scale(scaleX, scaleY);
      _paint.color = color;
      canvas.drawImageRect(
        atlas,
        src,
        Rect.fromLTWH(-anchorX, -anchorY, src.width, src.height),
        _paint,
      );
      canvas.restore();
      _paint.color = const Color(0xffffffff);
      return;
    }

    _transforms.add(
      ui.RSTransform.fromComponents(
        rotation: rotation,
        scale: scaleX,
        anchorX: anchorX,
        anchorY: anchorY,
        translateX: x,
        translateY: y,
      ),
    );
    _rects.add(src);
    _colors.add(color);
  }

  void flush(Canvas canvas) {
    final atlas = _activeAtlas;
    if (atlas == null || _transforms.isEmpty) {
      _transforms.clear();
      _rects.clear();
      _colors.clear();
      _activeAtlas = null;
      _hasColorTint = false;
      return;
    }
    batchFlushCount++;
    canvas.drawAtlas(
      atlas,
      _transforms,
      _rects,
      _hasColorTint ? _colors : null,
      _hasColorTint ? BlendMode.modulate : BlendMode.srcOver,
      null,
      _paint,
    );
    _transforms.clear();
    _rects.clear();
    _colors.clear();
    _activeAtlas = null;
    _hasColorTint = false;
  }
}

/// Depth-sorted sprite draw entry pooled across frames to avoid GC churn.
class DrawEntry {
  double depth = 0;
  double sortBias = 0;
  ui.Image? atlas;
  Rect src = Rect.zero;
  double x = 0;
  double y = 0;
  double scaleX = 1;
  double scaleY = 1;
  double rotation = 0;
  double anchorX = 0;
  double anchorY = 0;
  Color color = const Color(0xffffffff);

  // Optional crisp gate label attached right onto gate glass entries.
  String? gateLabelText;
  double gateLabelScale = 0;
}

class DrawQueuePool {
  final List<DrawEntry> _pool = List<DrawEntry>.generate(
    256,
    (_) => DrawEntry(),
  );
  final List<DrawEntry> _active = <DrawEntry>[];
  int _cursor = 0;

  List<DrawEntry> get entries => _active;

  void beginFrame() {
    _cursor = 0;
    _active.clear();
  }

  DrawEntry acquire() {
    if (_cursor >= _pool.length) {
      _pool.add(DrawEntry());
    }
    final entry = _pool[_cursor++];
    _active.add(entry);
    return entry;
  }

  void sortBackToFront() {
    _active.sort((a, b) {
      final cmp = b.depth.compareTo(a.depth);
      if (cmp != 0) return cmp;
      return a.sortBias.compareTo(b.sortBias);
    });
  }
}

/// Pre-rendered moonlit sky backdrop cached into an offscreen `ui.Image`
/// per `(theme, size)` so per-frame star/gradient work drops to 1 GPU blit.
///
/// The cache is built around the calibrated [PerspectiveProjector] horizon
/// (never a separate magic fraction) with vertical overscan, so when the
/// camera's horizon eases during combat focus or castle arrival the image is
/// simply offset to keep the forest line locked to the road's vanishing edge.
class NightBackdropCache {
  /// Vertical overscan baked above and below the visible area.
  static const double overscan = 48;

  int _cachedTheme = -1;
  Size _cachedSize = Size.zero;
  ui.Image? _cachedImage;
  double _cachedHorizon = 0;
  final Paint _paint = Paint();

  /// Horizon (viewport space) the cached image was built for.
  double get builtHorizon => _cachedHorizon;

  /// Paints the backdrop with its horizon at [horizonY] (defaults to the
  /// projector's calibrated horizon for [size]).
  void paint(Canvas canvas, Size size, int theme, {double? horizonY}) {
    final idx = theme.clamp(0, 3);
    if (_cachedImage == null ||
        _cachedTheme != idx ||
        (_cachedSize.width - size.width).abs() > 1.0 ||
        (_cachedSize.height - size.height).abs() > 1.0) {
      _rebuild(size, idx);
    }
    final img = _cachedImage;
    if (img != null) {
      final shift = ((horizonY ?? _cachedHorizon) - _cachedHorizon).clamp(
        -overscan,
        overscan,
      );
      canvas.drawImage(img, Offset(0, shift - overscan), _paint);
    }
  }

  void _rebuild(Size viewport, int idx) {
    if (viewport.isEmpty) return;
    _cachedImage?.dispose();
    _cachedImage = null;
    _cachedTheme = idx;
    _cachedSize = viewport;
    _cachedHorizon = PerspectiveProjector.horizonFor(viewport);

    final size = Size(viewport.width, viewport.height + overscan * 2);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size);

    final zenith = const [
      Color(0xff071238),
      Color(0xff10113d),
      Color(0xff071a42),
      Color(0xff0b1238),
    ][idx];
    final midSky = const [
      Color(0xff142c6b),
      Color(0xff232069),
      Color(0xff133878),
      Color(0xff1a2260),
    ][idx];
    final horizonColor = const [
      Color(0xff2a51a1),
      Color(0xff423b96),
      Color(0xff285ca8),
      Color(0xff343f88),
    ][idx];
    final hazeGround = const [
      Color(0xff132852),
      Color(0xff1c1b4a),
      Color(0xff102c4d),
      Color(0xff142048),
    ][idx];

    // Horizon in cache space (viewport horizon + top overscan).
    final horizon = _cachedHorizon + overscan;
    final rect = Offset.zero & size;
    final hStop = (horizon / size.height).clamp(.2, .8);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [zenith, midSky, horizonColor, hazeGround],
          stops: [0, hStop * .6, hStop, 1],
        ).createShader(rect),
    );

    final random = math.Random(107 + idx * 19);

    for (var i = 0; i < 68; i++) {
      final sx = random.nextDouble() * size.width;
      final sy =
          overscan * .3 + random.nextDouble() * (horizon - overscan) * .82;
      final r = .7 + random.nextDouble() * 1.4;
      final alpha = (.35 + random.nextDouble() * .65).clamp(0.0, 1.0);
      final starColor = Color.fromRGBO(255, 255, 255, alpha);
      if (i % 13 == 0) {
        _drawFourPointStar(canvas, Offset(sx, sy), r * 2.5, starColor);
      } else {
        canvas.drawCircle(Offset(sx, sy), r, Paint()..color = starColor);
      }
    }

    final moonCenter = Offset(
      size.width * .79,
      overscan + viewport.height * .168,
    );
    final moonRadius = size.width * .066;
    final haloRect = Rect.fromCircle(
      center: moonCenter,
      radius: moonRadius * 2.8,
    );
    canvas.drawCircle(
      moonCenter,
      moonRadius * 2.8,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x58fff7d6), Color(0x20ffebbd), Color(0x00ffebbd)],
          stops: [0, .45, 1],
        ).createShader(haloRect),
    );
    canvas.drawCircle(
      moonCenter,
      moonRadius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.25, -.25),
          colors: [Color(0xfffffce8), Color(0xfffaf1ca), Color(0xffe6d9a8)],
        ).createShader(Rect.fromCircle(center: moonCenter, radius: moonRadius)),
    );
    final craterPaint = Paint()..color = const Color(0x26b8a878);
    canvas.drawCircle(
      moonCenter + Offset(-moonRadius * .30, -moonRadius * .12),
      moonRadius * .22,
      craterPaint,
    );
    canvas.drawCircle(
      moonCenter + Offset(moonRadius * .22, moonRadius * .24),
      moonRadius * .16,
      craterPaint,
    );

    _drawCloudBank(canvas, size, horizon, leftSide: true);
    _drawCloudBank(canvas, size, horizon, leftSide: false);

    // Soft side grass verges below horizon so road edges blend organically.
    canvas.drawRect(
      Rect.fromLTWH(0, horizon, size.width, size.height - horizon),
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xff14394d).withValues(alpha: .88),
                const Color(0xff0b2236),
              ],
            ).createShader(
              Rect.fromLTWH(0, horizon, size.width, size.height - horizon),
            ),
    );

    final silPaint = Paint()
      ..color = Color.lerp(horizonColor, const Color(0xff112250), .62)!;
    for (var i = 0; i < 18; i++) {
      final tx = (i / 17) * size.width;
      final r = size.width * (.055 + random.nextDouble() * .042);
      canvas.drawCircle(Offset(tx, horizon - r * .08), r, silPaint);
    }

    final picture = recorder.endRecording();
    _cachedImage = picture.toImageSync(
      size.width.ceil().clamp(1, 4096),
      size.height.ceil().clamp(1, 4096),
    );
    picture.dispose();
  }

  void _drawCloudBank(
    Canvas canvas,
    Size size,
    double horizon, {
    required bool leftSide,
  }) {
    final baseColor = const Color(0xff23458f).withValues(alpha: .78);
    final rimColor = const Color(0xff5a84de).withValues(alpha: .46);
    final cx = leftSide ? size.width * .10 : size.width * .90;
    final dir = leftSide ? 1.0 : -1.0;
    final puffs = [
      (0.0, -horizon * .22, size.width * .12),
      (dir * size.width * .09, -horizon * .18, size.width * .09),
      (dir * size.width * .17, -horizon * .14, size.width * .065),
      (-dir * size.width * .06, -horizon * .16, size.width * .095),
    ];
    for (final p in puffs) {
      final center = Offset(cx + p.$1, horizon + p.$2);
      canvas.drawCircle(
        center + const Offset(0, -2.5),
        p.$3,
        Paint()..color = rimColor,
      );
      canvas.drawCircle(center, p.$3, Paint()..color = baseColor);
    }
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double r, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void dispose() {
    _cachedImage?.dispose();
    _cachedImage = null;
  }
}

/// Soft night-mist band straddling the horizon: hides the far road's texture
/// compression and fuses the road's vanishing edge into the forest line.
/// The gradient shader is built once per viewport size and positioned with a
/// translate, so animating the horizon costs zero allocations.
class HorizonMist {
  final Paint _paint = Paint();
  double _width = -1;
  double _height = -1;
  double _above = 0;
  Color? _tint;

  /// Paints the mist band; [tint] (a world's mist colour) replaces the
  /// default night-blue haze.
  void paint(Canvas canvas, Size viewport, double horizon, {Color? tint}) {
    final above = viewport.height * .05;
    final below = viewport.height * .085;
    final total = above + below;
    if ((_width - viewport.width).abs() > .5 ||
        (_height - total).abs() > .5 ||
        _tint != tint) {
      _width = viewport.width;
      _height = total;
      _above = above;
      _tint = tint;
      final split = above / total;
      final colors = tint == null
          ? const [
              Color(0x003c5a9e),
              Color(0x6a4a68ad),
              Color(0x5a2c4a86),
              Color(0x001a3258),
            ]
          : [
              tint.withValues(alpha: 0),
              tint.withValues(alpha: .62),
              tint.withValues(alpha: .42),
              tint.withValues(alpha: 0),
            ];
      _paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
        stops: [0, split, split + (1 - split) * .45, 1],
      ).createShader(Rect.fromLTWH(0, 0, viewport.width, total));
    }
    canvas.save();
    canvas.translate(0, horizon - _above);
    canvas.drawRect(Rect.fromLTWH(0, 0, _width, _height), _paint);
    canvas.restore();
  }
}

/// Draws a generated world backdrop (sky + skyline) scaled to the viewport
/// width and shifted so its baked horizon row lands exactly on the
/// projector's horizon, wherever the camera eases it.
class WorldBackdropPainter {
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  /// Paints the backdrop with its baked horizon on [horizon]. When [bottom]
  /// is given (the ground layer covers everything below it), only the rows
  /// above it are drawn, so hidden pixels are never shaded.
  void paint(
    Canvas canvas,
    Size viewport,
    WorldArt world,
    double horizon, {
    double? bottom,
  }) {
    final info = world.info;
    final img = world.backdrop;
    final s = math.max(
      viewport.width / info.backdropWidth,
      (horizon + 6) / info.horizonY,
    );
    final w = info.backdropWidth * s;
    final h = info.backdropHeight * s;
    final top = horizon - info.horizonY * s;
    final dstBottom = math.min(top + h, bottom ?? double.infinity);
    if (dstBottom <= top) return;
    // Image pixels per screen pixel (the image may be larger than drawn).
    final k = img.height / h;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), (dstBottom - top) * k),
      Rect.fromLTRB(
        (viewport.width - w) / 2,
        top,
        (viewport.width + w) / 2,
        dstBottom,
      ),
      _paint,
    );
  }
}
