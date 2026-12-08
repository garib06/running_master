import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'render_cache.dart';
import '../levels/level_definition.dart';

/// Count badges and gate labels baked once per text into GPU images, then
/// drawn each frame as a single scaled `drawImageRect`. Replaces per-frame
/// text layout, blurred text shadows and the `MaskFilter.blur` glow, which
/// were the most expensive raster work in the HUD-over-world layer.
class BakedLabels {
  BakedLabels({this.pixelRatio = 3.0});

  /// Bake resolution relative to logical pixels (badges stay crisp when the
  /// pulse scales them up).
  final double pixelRatio;

  static const double _badgeRefFont = 30.0;
  static const double _gateRefFont = 48.0;

  final BakedImageCache<_BadgeKey> _badges = BakedImageCache(capacity: 96);
  final BakedImageCache<String> _gates = BakedImageCache(capacity: 48);
  final Map<_BadgeKey, _BadgeGeometry> _badgeGeometry = {};
  final Map<String, Size> _gateSize = {};
  final Paint _paint = Paint()..filterQuality = FilterQuality.medium;
  final Paint _rayPaint = Paint()
    ..color = const Color(0xffffe266)
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;

  int get cachedBadgeCount => _badges.length;
  int get cachedGateCount => _gates.length;

  static TextPainter _text(
    String text,
    double fontSize,
    Color color, {
    double? stroke,
    Color? shadow,
  }) {
    final family = text.startsWith('÷') ? 'Roboto' : 'Fredoka';
    final style = stroke != null
        ? TextStyle(
            fontFamily: family,
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke
              ..strokeJoin = StrokeJoin.round
              ..color = color,
          )
        : TextStyle(
            fontFamily: family,
            fontSize: fontSize,
            color: color,
            fontWeight: FontWeight.w900,
            shadows: shadow == null
                ? null
                : [
                    Shadow(
                      offset: const Offset(0, 2.5),
                      blurRadius: 5,
                      color: shadow,
                    ),
                  ],
          );
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  /// Gate label ("+10", "×3", "-8") centred on [center] at [fontSize].
  void drawGateLabel(
    Canvas canvas, {
    required String text,
    required Offset center,
    required double fontSize,
  }) {
    final size = fontSize.clamp(11.0, 52.0);
    final image = _gates.obtain(text, () => _bakeGate(text));
    final ref = _gateSize[text]!;
    final k = size / _gateRefFont;
    final w = ref.width * k;
    final h = ref.height * k;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(center.dx - w / 2, center.dy - h / 2, w, h),
      _paint,
    );
  }

  ui.Image _bakeGate(String text) {
    final strokeColor = LevelEvent.isCompound(text)
        ? const Color(0xff4a2a9e)
        : text.startsWith('+')
        ? const Color(0xff0b732d)
        : text.startsWith('×')
        ? const Color(0xff0752ab)
        : const Color(0xff8e1032);
    final stroke = _text(
      text,
      _gateRefFont,
      strokeColor,
      stroke: math.max(3.0, _gateRefFont * .16),
    );
    final fill = _text(
      text,
      _gateRefFont,
      const Color(0xffffffff),
      shadow: const Color(0x88041645),
    );
    const pad = 12.0;
    final w = math.max(stroke.width, fill.width) + pad * 2;
    final h = math.max(stroke.height, fill.height) + pad * 2;
    _gateSize[text] = Size(w, h);
    final image = BakedImageCache.bakeImage(w, h, pixelRatio / 2, (c) {
      final pos = Offset((w - fill.width) / 2, (h - fill.height) / 2);
      stroke.paint(c, pos);
      fill.paint(c, pos);
    });
    stroke.dispose();
    fill.dispose();
    return image;
  }

  /// Glossy count bubble with a pointer tail centred on [rawPoint] (clamped
  /// inside the viewport). The bubble is baked per colour and width bucket;
  /// the digits come from a baked glyph strip, so changing counts never
  /// re-rasterize text.
  void drawBadge(
    Canvas canvas,
    Size viewport, {
    required String text,
    required Offset rawPoint,
    required double fontSize,
    bool enemy = false,
    double pulse = 0,
    bool celebrate = false,
  }) {
    final point = Offset(
      rawPoint.dx.clamp(46.0, viewport.width - 46.0),
      rawPoint.dy.clamp(92.0, viewport.height - 46.0),
    );
    final size = fontSize.clamp(13.0, 29.0) * (1 + pulse.clamp(0.0, 1.0) * .32);
    final k = size / _badgeRefFont;
    final glyphs = _glyphStrip();
    var textW = 0.0;
    for (var i = 0; i < text.length; i++) {
      final g = _glyphs[text[i]];
      if (g != null) textW += g.advance;
    }
    final kind = enemy
        ? 2
        : text.startsWith('+')
        ? 1
        : 0;
    // Width bucket of 6 reference px keeps the number of bubbles tiny.
    final bubbleW =
        (math.max(textW + 24, _badgeRefFont * 1.6) / 6).ceil() * 6.0;
    final key = _BadgeKey(kind, bubbleW.round());
    final image = _badges.obtain(key, () => _bakeBubble(key));
    final geo = _badgeGeometry[key]!;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(
        point.dx - geo.center.dx * k,
        point.dy - geo.center.dy * k,
        geo.size.width * k,
        geo.size.height * k,
      ),
      _paint,
    );

    // Digits, centred in the bubble.
    var x = point.dx - textW * k / 2;
    final gy = point.dy - _glyphHeight * k / 2;
    final scale = 1 / _glyphRatio;
    for (var i = 0; i < text.length; i++) {
      final g = _glyphs[text[i]];
      if (g == null) continue;
      canvas.drawImageRect(
        glyphs,
        g.src,
        Rect.fromLTWH(
          x - g.inkLeft * k,
          gy - _glyphPad * k,
          g.src.width * scale * k,
          g.src.height * scale * k,
        ),
        _paint,
      );
      x += g.advance * k;
    }

    if (celebrate) {
      final halfW = bubbleW * k / 2;
      for (final side in const [-1.0, 1.0]) {
        final bx = point.dx + side * (halfW + 10);
        final by = point.dy;
        canvas.drawLine(
          Offset(bx, by - 6),
          Offset(bx + side * 12, by - 12),
          _rayPaint,
        );
        canvas.drawLine(Offset(bx, by), Offset(bx + side * 15, by), _rayPaint);
        canvas.drawLine(
          Offset(bx, by + 6),
          Offset(bx + side * 12, by + 12),
          _rayPaint,
        );
      }
    }
  }

  static const String _glyphChars = '0123456789+-×÷ ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const double _glyphPad = 6.0;
  double get _glyphRatio => pixelRatio / 2;
  ui.Image? _glyphImage;
  final Map<String, _Glyph> _glyphs = {};
  double _glyphHeight = 0;

  /// Bakes every badge character once into one strip image.
  ui.Image _glyphStrip() {
    final cached = _glyphImage;
    if (cached != null) return cached;
    final painters = <String, TextPainter>{};
    var totalW = 0.0;
    var maxH = 0.0;
    for (final ch in _glyphChars.split('').toSet()) {
      final tp = _text(
        ch,
        _badgeRefFont,
        const Color(0xffffffff),
        shadow: const Color(0x8808143b),
      );
      painters[ch] = tp;
      totalW += tp.width + _glyphPad * 2;
      maxH = math.max(maxH, tp.height);
    }
    _glyphHeight = maxH;
    final h = maxH + _glyphPad * 2;
    final ratio = _glyphRatio;
    var x = 0.0;
    final image = BakedImageCache.bakeImage(totalW, h, ratio, (c) {
      for (final entry in painters.entries) {
        final tp = entry.value;
        tp.paint(c, Offset(x + _glyphPad, _glyphPad));
        _glyphs[entry.key] = _Glyph(
          Rect.fromLTWH(
            x * ratio,
            0,
            (tp.width + _glyphPad * 2) * ratio,
            h * ratio,
          ),
          tp.width,
          _glyphPad,
        );
        x += tp.width + _glyphPad * 2;
      }
    });
    for (final tp in painters.values) {
      tp.dispose();
    }
    return _glyphImage = image;
  }

  ui.Image _bakeBubble(_BadgeKey key) {
    final (topColor, botColor, glowColor) = switch (key.kind) {
      2 => (
        const Color(0xffff545e),
        const Color(0xffcc182c),
        const Color(0x66ff3c4f),
      ),
      1 => (
        const Color(0xff34e06e),
        const Color(0xff109b3e),
        const Color(0x6627dc64),
      ),
      _ => (
        const Color(0xff23a6ff),
        const Color(0xff0868e0),
        const Color(0x77169cff),
      ),
    };
    final bubbleW = key.width.toDouble();
    final bubbleH = _glyphHeight + 10;
    const pad = 10.0; // room for the glow
    const tail = 11.0;
    final w = bubbleW + pad * 2;
    final h = bubbleH + pad * 2 + tail;
    final center = Offset(w / 2, pad + bubbleH / 2);
    _badgeGeometry[key] = _BadgeGeometry(Size(w, h), center);

    return BakedImageCache.bakeImage(w, h, pixelRatio / 2, (c) {
      final rect = Rect.fromCenter(
        center: center,
        width: bubbleW,
        height: bubbleH,
      );
      final bubble = RRect.fromRectAndRadius(
        rect,
        Radius.circular(rect.height * .5),
      );
      final white = Paint()..color = const Color(0xffffffff);
      c.drawRRect(
        bubble.inflate(3.5),
        Paint()
          ..color = glowColor
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      c.drawRRect(bubble.inflate(2.2), white);
      c.drawPath(
        Path()
          ..moveTo(center.dx - 8, rect.bottom)
          ..lineTo(center.dx, rect.bottom + 10.5)
          ..lineTo(center.dx + 8, rect.bottom)
          ..close(),
        white,
      );
      c.drawRRect(
        bubble,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [topColor, botColor],
          ).createShader(rect),
      );
      c.drawPath(
        Path()
          ..moveTo(center.dx - 6, rect.bottom - 1)
          ..lineTo(center.dx, rect.bottom + 8)
          ..lineTo(center.dx + 6, rect.bottom - 1)
          ..close(),
        Paint()..color = botColor,
      );
    });
  }

  void dispose() {
    _glyphImage?.dispose();
    _glyphImage = null;
    _glyphs.clear();
    _badges.clear();
    _gates.clear();
    _badgeGeometry.clear();
    _gateSize.clear();
  }
}

class _BadgeKey {
  const _BadgeKey(this.kind, this.width);
  final int kind;
  final int width;

  @override
  bool operator ==(Object other) =>
      other is _BadgeKey && other.kind == kind && other.width == width;

  @override
  int get hashCode => Object.hash(kind, width);
}

class _BadgeGeometry {
  const _BadgeGeometry(this.size, this.center);
  final Size size;
  final Offset center;
}

class _Glyph {
  const _Glyph(this.src, this.advance, this.inkLeft);

  /// Source rect in the strip (bake pixels), including padding.
  final Rect src;
  final double advance;

  /// Padding before the glyph's advance box, in reference px.
  final double inkLeft;
}
