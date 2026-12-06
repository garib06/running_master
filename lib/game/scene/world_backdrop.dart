import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Rich moonlit night-sky backdrop shared across gameplay stages.
class WorldBackdrop extends CustomPainter {
  const WorldBackdrop(this.theme);

  final int theme;

  @override
  void paint(Canvas canvas, Size size) {
    final idx = theme.clamp(0, 3);
    final zenith = const [
      Color(0xff08143b),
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
      Color(0xff2c519f),
      Color(0xff423b96),
      Color(0xff285ca8),
      Color(0xff343f88),
    ][idx];
    final hazeGround = const [
      Color(0xff243764),
      Color(0xff2a295e),
      Color(0xff1d3d68),
      Color(0xff202c58),
    ][idx];

    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [zenith, midSky, horizonColor, hazeGround],
          stops: const [0, .26, .45, 1],
        ).createShader(rect),
    );

    final horizon = size.height * .43;
    final random = math.Random(107 + idx * 19);

    // Subtle twinkling stars and 4-point star glints in upper sky.
    for (var i = 0; i < 65; i++) {
      final sx = random.nextDouble() * size.width;
      final sy = random.nextDouble() * horizon * .82;
      final r = .7 + random.nextDouble() * 1.4;
      final alpha = (.35 + random.nextDouble() * .65).clamp(0.0, 1.0);
      final starColor = Colors.white.withValues(alpha: alpha);
      if (i % 13 == 0) {
        _drawFourPointStar(canvas, Offset(sx, sy), r * 2.5, starColor);
      } else {
        canvas.drawCircle(Offset(sx, sy), r, Paint()..color = starColor);
      }
    }

    // Glowing full moon with atmospheric halo and subtle surface craters.
    final moonCenter = Offset(size.width * .79, size.height * .165);
    final moonRadius = size.width * .062;
    final haloRect = Rect.fromCircle(center: moonCenter, radius: moonRadius * 2.7);
    canvas.drawCircle(
      moonCenter,
      moonRadius * 2.7,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x55fff7d6), Color(0x1effebbd), Color(0x00ffebbd)],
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
    final craterPaint = Paint()..color = const Color(0x28b8a878);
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
    canvas.drawCircle(
      moonCenter + Offset(moonRadius * .18, -moonRadius * .35),
      moonRadius * .12,
      craterPaint,
    );

    // Soft moonlit clouds framing the horizon edges.
    _drawCloudBank(canvas, size, horizon, leftSide: true);
    _drawCloudBank(canvas, size, horizon, leftSide: false);

    // Distant rounded forest silhouettes so 3D trees blend naturally.
    final treeSilColor = Color.lerp(horizonColor, const Color(0xff16295d), .58)!;
    final silPaint = Paint()..color = treeSilColor;
    for (var i = 0; i < 18; i++) {
      final tx = (i / 17) * size.width;
      final r = size.width * (.055 + random.nextDouble() * .045);
      canvas.drawCircle(
        Offset(tx, horizon - r * .10),
        r,
        silPaint,
      );
    }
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
      (0.0, -horizon * .24, size.width * .12),
      (dir * size.width * .09, -horizon * .20, size.width * .09),
      (dir * size.width * .17, -horizon * .15, size.width * .065),
      (-dir * size.width * .06, -horizon * .18, size.width * .095),
    ];
    for (final p in puffs) {
      final center = Offset(cx + p.$1, horizon + p.$2);
      canvas.drawCircle(center + const Offset(0, -2.5), p.$3, Paint()..color = rimColor);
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

  @override
  bool shouldRepaint(covariant WorldBackdrop oldDelegate) =>
      theme != oldDelegate.theme;
}
