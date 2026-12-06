import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class WorldBackdrop extends CustomPainter {
  const WorldBackdrop(this.theme);
  final int theme;
  @override
  void paint(Canvas canvas, Size size) {
    final sky = [
      const Color(0xffffa578),
      const Color(0xff87bfee),
      const Color(0xff50cde5),
      const Color(0xff182554),
    ][theme];
    final ground = [
      const Color(0xffbd91b5),
      const Color(0xffe6f4ff),
      const Color(0xff28b9b3),
      const Color(0xff374c72),
    ][theme];
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [sky, ground],
        ).createShader(rect),
    );
    final horizon = size.height * .40;
    canvas.drawCircle(
      Offset(size.width * .77, size.height * .16),
      size.width * .065,
      Paint()
        ..color = theme == 3
            ? const Color(0xfff0f2d6)
            : const Color(0xffffe6a4),
    );
    final random = math.Random(42 + theme);
    for (var i = 0; i < 22; i++) {
      final x = i * size.width / 21;
      final h = size.height * (.025 + random.nextDouble() * .13);
      final paint = Paint()
        ..color = [
          const Color(0xff8b83ac),
          const Color(0xffb5d6ec),
          const Color(0xff238b75),
          const Color(0xff3c4d81),
        ][theme];
      if (theme == 1) {
        canvas.drawPath(
          Path()
            ..moveTo(x - 55, horizon)
            ..lineTo(x, horizon - h)
            ..lineTo(x + 55, horizon)
            ..close(),
          paint,
        );
        canvas.drawPath(
          Path()
            ..moveTo(x - 13, horizon - h + 25)
            ..lineTo(x, horizon - h)
            ..lineTo(x + 13, horizon - h + 25)
            ..close(),
          Paint()..color = Colors.white,
        );
      } else if (theme == 0) {
        canvas.drawRect(
          Rect.fromLTWH(x, horizon - h, size.width * .045, h),
          paint,
        );
      } else {
        canvas.drawRect(
          Rect.fromLTWH(x, horizon - h * .6, 5, h * .6),
          Paint()..color = const Color(0xff66565b),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, horizon - h * .6),
            width: theme == 2 ? 65 : 35,
            height: 28,
          ),
          paint,
        );
      }
    }
    if (theme == 3) {
      for (var i = 0; i < 38; i++) {
        canvas.drawCircle(
          Offset(
            random.nextDouble() * size.width,
            random.nextDouble() * horizon * .8,
          ),
          1.2,
          Paint()..color = Colors.white70,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant WorldBackdrop oldDelegate) =>
      theme != oldDelegate.theme;
}
