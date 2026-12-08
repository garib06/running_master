import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:material_ui/material_ui.dart';

import '../world_theme.dart';
import 'pastel_widgets.dart';

/// Shared color palette for Running Master's glossy blue/gold/purple UI.
class GamePalette {
  const GamePalette._();

  static const navyText = Color(0xff0b2c6e);
  static const navyStroke = Color(0xff082868);
  static const royalBlue = Color(0xff1484f5);
  static const deepBlue = Color(0xff0b52c9);
  static const royalPurple = Color(0xff7e33eb);
  static const deepPurple = Color(0xff5419b7);
  static const goldBright = Color(0xffffeb42);
  static const goldMid = Color(0xffffc80e);
  static const goldDeep = Color(0xffff9b00);
  static const goldLip = Color(0xffba7306);
  static const limeStart = Color(0xff9cf91e);
  static const limeEnd = Color(0xff4bd705);
}

BoxDecoration glossyBoxDecoration(
  Color color, {
  double radius = 22,
  Color borderColor = const Color(0xffeaf6ff),
  double borderWidth = 2,
  Color shadowColor = const Color(0x661b1760),
  double elevation = 5,
}) {
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(color, Colors.white, .66)!,
        Color.lerp(color, Colors.white, .16)!,
        color,
        Color.lerp(color, Colors.black, .20)!,
      ],
      stops: const [0, .14, .58, 1],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor, width: borderWidth),
    boxShadow: [
      BoxShadow(
        color: shadowColor,
        offset: Offset(0, elevation),
        blurRadius: 6,
      ),
      BoxShadow(
        color: Color.lerp(color, Colors.white, .45)!.withValues(alpha: .35),
        spreadRadius: .5,
        blurRadius: 6,
      ),
    ],
  );
}

/// Crisp 3D-styled golden star coin badge matching the target UI.
class GameCoinIcon extends StatelessWidget {
  const GameCoinIcon({super.key, this.size = 26});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _CoinPainter()),
    );
  }
}

class _CoinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;

    canvas.drawCircle(
      center + Offset(0, radius * .12),
      radius * .96,
      Paint()..color = const Color(0xffb56d02),
    );

    final rimRect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xfffffbbe), Color(0xffffd426), Color(0xffe08a00)],
        ).createShader(rimRect),
    );

    canvas.drawCircle(
      center,
      radius * .78,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffffb90f), Color(0xffffdf48)],
        ).createShader(rimRect),
    );

    canvas.drawCircle(
      center,
      radius * .78,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, radius * .1)
        ..color = const Color(0x99b86c00),
    );

    _drawStar(
      canvas,
      center + Offset(0, radius * .04),
      radius * .48,
      Paint()..color = const Color(0xffcc7700),
    );
    _drawStar(
      canvas,
      center,
      radius * .46,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfffffbcf), Color(0xffffdf52)],
        ).createShader(rimRect),
    );
  }

  void _drawStar(
    Canvas canvas,
    Offset center,
    double outerRadius,
    Paint paint,
  ) {
    final innerRadius = outerRadius * .46;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? outerRadius : innerRadius;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final p = Offset(
        center.dx + math.cos(angle) * r,
        center.dy + math.sin(angle) * r,
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Decoration for in-game HUD chips: a solid, darker copy of the chip offset
/// downwards instead of a blurred [BoxShadow]. A zero-blur shadow is drawn as
/// a plain rounded rect, so the HUD stays cheap to raster while the game runs.
/// Home and menu widgets keep their soft glossy shadows.
BoxDecoration _hudChipDecoration(
  Color shadowColor, {
  required Gradient gradient,
  required Color borderColor,
  BoxShape shape = BoxShape.rectangle,
  double radius = 24,
  double depth = 3,
}) {
  return BoxDecoration(
    shape: shape,
    gradient: gradient,
    borderRadius: shape == BoxShape.circle
        ? null
        : BorderRadius.circular(radius),
    border: Border.all(color: borderColor, width: 2),
    boxShadow: [BoxShadow(color: shadowColor, offset: Offset(0, depth))],
  );
}

/// Top-left glossy white `LEVEL X` pill badge.
class GameLevelPill extends StatelessWidget {
  const GameLevelPill({super.key, required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final world = WorldTheme.forLevel(level);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 16, 5),
      decoration: _hudChipDecoration(
        Color.lerp(world.accent, const Color(0xff122668), .45)!,
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffffffff), Color(0xffe6eeff)],
        ),
        borderColor: Colors.white,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(world.accent, Colors.white, .2)!,
                  Color.lerp(world.accent, Colors.black, .2)!,
                ],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              '${WorldTheme.indexForLevel(level) + 1}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                world.name.toUpperCase(),
                style: TextStyle(
                  color: Color.lerp(world.accent, GamePalette.navyText, .35),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .9,
                  height: 1.1,
                ),
              ),
              Text(
                'LEVEL $level',
                style: const TextStyle(
                  color: GamePalette.navyText,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .4,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Glossy golden coin counter pill used in the top bar and upgrade cards.
class GameCoinPill extends StatelessWidget {
  const GameCoinPill({
    super.key,
    required this.amount,
    this.showPlus = false,
    this.affordable = true,
    this.height,
    this.fontSize = 17,
    this.iconSize = 26,
    this.horizontalPadding = 10,
    this.onTap,
    this.hud = false,
  });

  final int amount;
  final bool showPlus;
  final bool affordable;
  final double? height;
  final double fontSize;
  final double iconSize;
  final double horizontalPadding;
  final VoidCallback? onTap;

  /// In-game HUD style: solid offset shadow instead of blurred glows, so the
  /// pill is cheap to raster over the running scene.
  final bool hud;

  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: affordable
          ? const [
              Color(0xfffffa9e),
              GamePalette.goldBright,
              GamePalette.goldMid,
              GamePalette.goldDeep,
            ]
          : const [Color(0xffe2d6aa), Color(0xffcbb77c), Color(0xffb49b5d)],
      stops: affordable ? const [0, .18, .55, 1] : const [0, .5, 1],
    );
    final borderColor = affordable
        ? const Color(0xfffff7be)
        : const Color(0xffdfd2a8);
    final pill = Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 6),
      decoration: hud
          ? _hudChipDecoration(
              affordable ? GamePalette.goldLip : const Color(0xff8a7a52),
              gradient: gradient,
              borderColor: borderColor,
            )
          : BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: borderColor, width: 2),
              boxShadow: [
                BoxShadow(
                  color: affordable
                      ? const Color(0x666a3c00)
                      : const Color(0x442a2240),
                  offset: const Offset(0, 3.5),
                  blurRadius: 5,
                ),
                if (affordable)
                  const BoxShadow(
                    color: Color(0x44ffd94a),
                    blurRadius: 10,
                    spreadRadius: .5,
                  ),
              ],
            ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GameCoinIcon(size: iconSize),
            const SizedBox(width: 7),
            Text(
              '$amount',
              style: TextStyle(
                color: affordable
                    ? GamePalette.navyText
                    : const Color(0xff3e4866),
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
                shadows: const [
                  Shadow(color: Color(0x88ffffff), offset: Offset(0, 1)),
                ],
              ),
            ),
            if (showPlus) ...[
              const SizedBox(width: 8),
              Container(
                width: 23,
                height: 23,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: affordable
                        ? const [GamePalette.limeStart, GamePalette.limeEnd]
                        : const [Color(0xff98a4b8), Color(0xff6b768d)],
                  ),
                  border: Border.all(color: Colors.white, width: 1.6),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x550a4c00),
                      offset: Offset(0, 1.5),
                      blurRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return pill;
    return GestureDetector(onTap: onTap, child: pill);
  }
}

/// In-game pause button: the blue square button from the Home top bar.
class GamePauseButton extends StatelessWidget {
  const GamePauseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      PastelSquareButton(icon: Icons.pause_rounded, size: 42, onTap: onPressed);
}

/// Gameplay top HUD: level pill, coins and pause on top, progress track below.
///
/// Only the progress track listens to [progress], and the top row and the
/// track each sit in their own [RepaintBoundary], so a progress tick neither
/// rebuilds nor re-rasters the chips.
class GameProgressHud extends StatelessWidget {
  const GameProgressHud({
    super.key,
    required this.level,
    required this.coins,
    required this.progress,
    required this.onPause,
    this.onLevelLongPress,
  });

  final int level;
  final int coins;
  final ValueListenable<double> progress;
  final VoidCallback onPause;
  final VoidCallback? onLevelLongPress;

  @override
  Widget build(BuildContext context) {
    final world = WorldTheme.forLevel(level);
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: GameHudTopRow(
                level: level,
                coins: coins,
                onPause: onPause,
                onLevelLongPress: onLevelLongPress,
              ),
            ),
            const SizedBox(height: 10),
            RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (context, value, _) =>
                    _ProgressTrack(progress: value, world: world),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Top row of the gameplay HUD. Depends only on level and coins.
class GameHudTopRow extends StatelessWidget {
  const GameHudTopRow({
    super.key,
    required this.level,
    required this.coins,
    required this.onPause,
    this.onLevelLongPress,
  });

  final int level;
  final int coins;
  final VoidCallback onPause;
  final VoidCallback? onLevelLongPress;

  /// Number of times [build] has run; lets tests assert that progress ticks
  /// don't rebuild the top row.
  @visibleForTesting
  static int debugBuildCount = 0;

  @override
  Widget build(BuildContext context) {
    assert(() {
      debugBuildCount++;
      return true;
    }());
    return Row(
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onLongPress: onLevelLongPress,
              child: GameLevelPill(level: level),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GameCoinPill(amount: coins, hud: true),
        const SizedBox(width: 8),
        GamePauseButton(onPressed: onPause),
      ],
    );
  }
}

/// Glossy level progress bar in the world's colours with a runner marker
/// riding the fill and a castle chip at the finish, painted in one pass.
class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack({required this.progress, required this.world});

  final double progress;
  final WorldTheme world;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _ProgressTrackPainter.height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ProgressTrackPainter(
          progress: progress.clamp(0.0, 1.0),
          world: world,
        ),
      ),
    );
  }
}

class _ProgressTrackPainter extends CustomPainter {
  _ProgressTrackPainter({required this.progress, required this.world});

  static const height = 30.0;
  static const _flag = 30.0;
  static const _shadow = Color(0x66081a4a);

  final double progress;
  final WorldTheme world;

  static final TextPainter _runnerIcon = _iconPainter(
    Icons.directions_run_rounded,
    13,
    Colors.white,
  );
  static final TextPainter _castleIcon = _iconPainter(
    Icons.castle_rounded,
    17,
    GamePalette.navyText,
  );

  static TextPainter _iconPainter(IconData icon, double size, Color color) {
    return TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: color,
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          height: 1,
        ),
      ),
    )..layout();
  }

  static void _paintIcon(Canvas canvas, TextPainter icon, Offset center) {
    icon.paint(canvas, center - Offset(icon.width / 2, icon.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final trackW = math.max(0.0, size.width - _flag - 4);
    const midY = height / 2;

    // Track: dark rounded bar with a white border and a solid drop shadow.
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 6, trackW, 18),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      track.shift(const Offset(0, 3)),
      Paint()..color = const Color(0x5508194a),
    );
    canvas.drawRRect(track, Paint()..color = const Color(0xcc0d1a45));
    canvas.drawRRect(
      track.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );

    // Fill inside border (2) + padding (2).
    final innerW = math.max(0.0, trackW - 8);
    final fillW = math
        .max(progress > 0 ? 14.0 : 0.0, innerW * progress)
        .clamp(0.0, innerW)
        .toDouble();
    if (fillW > 0) {
      final fillRect = Rect.fromLTWH(4, 10, fillW, 10);
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, const Radius.circular(5)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(world.accent2, Colors.white, .45)!,
              world.accent2,
              Color.lerp(world.accent2, world.accent, .55)!,
            ],
            stops: const [0, .45, 1],
          ).createShader(fillRect),
      );
    }

    // Squad marker riding the head of the fill.
    final markerX = (4 + fillW)
        .clamp(9.0, math.max(9.0, trackW - 9))
        .toDouble();
    final marker = Offset(markerX, midY);
    canvas.drawCircle(
      marker + const Offset(0, 2),
      11,
      Paint()..color = _shadow,
    );
    canvas.drawCircle(marker, 11, Paint()..color = world.accent);
    canvas.drawCircle(
      marker,
      9.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white,
    );
    _paintIcon(canvas, _runnerIcon, marker);

    // Castle chip at the finish.
    final castle = Offset(size.width - _flag / 2, midY);
    const castleR = _flag / 2;
    canvas.drawCircle(
      castle + const Offset(0, 3),
      castleR,
      Paint()..color = _shadow,
    );
    canvas.drawCircle(
      castle,
      castleR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffffe46b), Color(0xffffa412)],
        ).createShader(Rect.fromCircle(center: castle, radius: castleR)),
    );
    canvas.drawCircle(
      castle,
      castleR - 1.1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = Colors.white,
    );
    _paintIcon(canvas, _castleIcon, castle);
  }

  // Progress is the only per-frame input; the world only changes between
  // levels (when progress may stay at 0), so it is compared too.
  @override
  bool shouldRepaint(_ProgressTrackPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.world != world;
}

/// Heroic RUNNING MASTER logo with golden crown emblem and 3D outlined title.
class GameBrandLogo extends StatelessWidget {
  const GameBrandLogo({super.key, this.scale = 1.0, this.emblem = true});

  final double scale;

  /// Shows the winged toy sneaker above the wordmark.
  final bool emblem;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (emblem)
          Padding(
            padding: EdgeInsets.only(bottom: 2 * scale),
            child: Image.asset(
              'assets/images/ui/logo_emblem.png',
              key: const ValueKey('logo-emblem'),
              width: 112 * scale,
              height: 112 * scale / 2.13,
              filterQuality: FilterQuality.medium,
            ),
          ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: _outlinedWord('RUNNING', 43 * scale, 9 * scale, const [
            Color(0xffffffff),
            Color(0xffe6dcff),
          ]),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: _outlinedWord('MASTER', 49 * scale, 9 * scale, const [
            Color(0xffffe27a),
            Color(0xffffc23c),
            Color(0xffffa92e),
          ]),
        ),
      ],
    );
  }

  Widget _outlinedWord(
    String text,
    double size,
    double strokeWidth,
    List<Color> gradient,
  ) {
    return Stack(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: size,
            height: .94,
            fontWeight: FontWeight.w900,
            letterSpacing: .6,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xff3b2f8f),
          ),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradient,
          ).createShader(bounds),
          child: Text(
            text,
            style: TextStyle(
              fontSize: size,
              height: .94,
              fontWeight: FontWeight.w900,
              letterSpacing: .6,
              color: Colors.white,
              shadows: const [
                Shadow(
                  color: Color(0x663b2f8f),
                  offset: Offset(0, 4),
                  blurRadius: 4,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Celebratory Victory popup matching the target victory modal design.
