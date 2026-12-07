import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:material_ui/material_ui.dart';

import '../world_theme.dart';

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

/// Circular white glossy pause button with bold navy pause bars.
class GamePauseButton extends StatelessWidget {
  const GamePauseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: 42,
          height: 42,
          decoration: _hudChipDecoration(
            const Color(0xff8b9cc8),
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xffffffff), Color(0xffdfeaff)],
            ),
            borderColor: Colors.white,
          ),
          child: const Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [_PauseBar(), SizedBox(width: 4), _PauseBar()],
            ),
          ),
        ),
      ),
    );
  }
}

class _PauseBar extends StatelessWidget {
  const _PauseBar();

  @override
  Widget build(BuildContext context) => Container(
    width: 4.5,
    height: 16,
    decoration: BoxDecoration(
      color: GamePalette.navyText,
      borderRadius: BorderRadius.circular(2.5),
    ),
  );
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

enum GameButtonVariant { gold, blue, purple }

/// Juicy glossy 3D button with press scale bounce and optional shimmer highlight.
class GameBigButton extends StatefulWidget {
  const GameBigButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.variant = GameButtonVariant.gold,
    this.height = 62,
    this.fontSize = 20,
    this.shimmer = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final GameButtonVariant variant;
  final double height;
  final double fontSize;
  final bool shimmer;

  @override
  State<GameBigButton> createState() => _GameBigButtonState();
}

class _GameBigButtonState extends State<GameBigButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.shimmer) _sheen.repeat();
  }

  @override
  void didUpdateWidget(covariant GameBigButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shimmer && !_sheen.isAnimating) {
      _sheen.repeat();
    } else if (!widget.shimmer && _sheen.isAnimating) {
      _sheen.stop();
    }
  }

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (
      colors,
      border,
      lip,
      textColor,
      iconColor,
    ) = switch (widget.variant) {
      GameButtonVariant.gold => (
        const [
          Color(0xfffffcba),
          GamePalette.goldBright,
          GamePalette.goldMid,
          GamePalette.goldDeep,
        ],
        const Color(0xfffff8c4),
        GamePalette.goldLip,
        GamePalette.navyText,
        Colors.white,
      ),
      GameButtonVariant.blue => (
        const [
          Color(0xff9ad8ff),
          Color(0xff2da3ff),
          GamePalette.royalBlue,
          GamePalette.deepBlue,
        ],
        const Color(0xffdcf3ff),
        const Color(0xff083892),
        Colors.white,
        Colors.white,
      ),
      GameButtonVariant.purple => (
        const [
          Color(0xffd0aeff),
          Color(0xff9e5bff),
          GamePalette.royalPurple,
          GamePalette.deepPurple,
        ],
        const Color(0xfff0e4ff),
        const Color(0xff380d82),
        Colors.white,
        Colors.white,
      ),
    };

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _pressed ? .965 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
              stops: const [0, .16, .56, 1],
            ),
            borderRadius: BorderRadius.circular(widget.height * .46),
            border: Border.all(color: border, width: 2.2),
            boxShadow: [
              BoxShadow(
                color: lip,
                offset: Offset(0, _pressed ? 2 : 5),
                blurRadius: 0,
              ),
              BoxShadow(
                color: colors[2].withValues(alpha: .42),
                offset: const Offset(0, 8),
                blurRadius: 14,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.height * .44),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 3,
                  left: 16,
                  right: 16,
                  height: widget.height * .28,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x66ffffff), Color(0x00ffffff)],
                      ),
                    ),
                  ),
                ),
                if (widget.shimmer)
                  AnimatedBuilder(
                    animation: _sheen,
                    builder: (context, _) {
                      final t = _sheen.value;
                      if (t > .42) return const SizedBox.shrink();
                      final x = -0.6 + (t / .42) * 2.2;
                      return FractionallySizedBox(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Transform.translate(
                          offset: Offset(x * 220, 0),
                          child: Transform.rotate(
                            angle: .32,
                            child: Container(
                              width: 52,
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0x00ffffff),
                                    Color(0x55ffffff),
                                    Color(0x00ffffff),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.icon,
                            color: iconColor,
                            size: widget.fontSize + 9,
                            shadows: const [
                              Shadow(
                                color: Color(0x55754600),
                                offset: Offset(0, 2),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Text(
                            widget.label,
                            style: TextStyle(
                              color: textColor,
                              fontSize: widget.fontSize,
                              fontWeight: FontWeight.w900,
                              letterSpacing: .6,
                              shadows: const [
                                Shadow(
                                  color: Color(0x55ffffff),
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Consistent glossy blue icon tile for Settings and bottom action buttons.
class GameActionTile extends StatelessWidget {
  const GameActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.compact = false,
    this.height,
    this.fontSize = 11.5,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool compact;
  final double? height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final resolvedHeight = height ?? (compact ? 46.0 : 74.0);
    final iconSize = compact
        ? 24.0
        : (resolvedHeight < 56 ? 21.0 : (resolvedHeight < 64 ? 24.0 : 30.0));
    final vPad = compact
        ? 0.0
        : (resolvedHeight < 56 ? 3.0 : (resolvedHeight < 64 ? 4.5 : 8.0));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 16 : 20),
        child: Container(
          height: resolvedHeight,
          width: compact ? resolvedHeight : null,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 0 : 8,
            vertical: vPad,
          ),
          decoration: glossyBoxDecoration(
            GamePalette.royalBlue,
            radius: compact ? 15 : 20,
            shadowColor: const Color(0x700c1e66),
            elevation: 4,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  color: Colors.white,
                  size: iconSize,
                  shadows: const [
                    Shadow(color: Color(0x55062568), offset: Offset(0, 2)),
                  ],
                ),
                if (label.isNotEmpty) ...[
                  SizedBox(height: resolvedHeight < 56 ? 1 : 2.5),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                      letterSpacing: .4,
                      shadows: const [
                        Shadow(
                          color: Color(0x55062568),
                          offset: Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Blue Army / Purple Income upgrade card with level tag and coin cost pill.
class GameUpgradeCard extends StatelessWidget {
  const GameUpgradeCard({
    super.key,
    required this.army,
    required this.tier,
    required this.cost,
    required this.affordable,
    required this.onTap,
    this.compact = false,
  });

  final bool army;
  final int tier;
  final int cost;
  final bool affordable;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final baseColor = army ? GamePalette.royalBlue : GamePalette.royalPurple;
    final subtitle = army ? '+${10 + tier * 2} Start' : '+${tier + 1}x Coins';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(compact ? 20 : 24),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.fromLTRB(
            compact ? 10 : 12,
            compact ? 8 : 11,
            compact ? 10 : 12,
            compact ? 8 : 11,
          ),
          decoration: glossyBoxDecoration(
            baseColor,
            radius: compact ? 20 : 24,
            shadowColor: army
                ? const Color(0x77092b88)
                : const Color(0x77360d82),
            elevation: 5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: compact ? 32 : 38,
                    height: compact ? 32 : 38,
                    decoration: BoxDecoration(
                      color: const Color(0x33ffffff),
                      borderRadius: BorderRadius.circular(compact ? 11 : 13),
                      border: Border.all(
                        color: const Color(0x55ffffff),
                        width: 1.3,
                      ),
                    ),
                    child: Icon(
                      army ? Icons.groups_rounded : Icons.savings_rounded,
                      color: Colors.white,
                      size: compact ? 20 : 24,
                    ),
                  ),
                  SizedBox(width: compact ? 7 : 9),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          army ? 'ARMY' : 'INCOME',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 14.5 : 16,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            letterSpacing: .4,
                            shadows: const [
                              Shadow(
                                color: Color(0x5508194a),
                                offset: Offset(0, 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Lv. $tier • $subtitle',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xffe1f0ff),
                            fontSize: compact ? 10.5 : 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: compact ? 6 : 9),
              SizedBox(
                width: double.infinity,
                child: GameCoinPill(
                  amount: cost,
                  showPlus: true,
                  affordable: affordable,
                  fontSize: compact ? 14.5 : 16,
                  iconSize: compact ? 19 : 22,
                  horizontalPadding: compact ? 8 : 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Heroic RUNNING MASTER logo with golden crown emblem and 3D outlined title.
class GameBrandLogo extends StatelessWidget {
  const GameBrandLogo({super.key, this.scale = 1.0});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 72 * scale,
          height: 44 * scale,
          child: CustomPaint(painter: _CrownCrestPainter()),
        ),
        SizedBox(height: 2 * scale),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: _outlinedWord('RUNNING', 43 * scale, 9 * scale, const [
            Color(0xffffffff),
            Color(0xffe4efff),
          ]),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: _outlinedWord('MASTER', 49 * scale, 9 * scale, const [
            Color(0xfffff266),
            Color(0xffffcb14),
            Color(0xffff9d00),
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
              ..color = GamePalette.navyStroke,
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
                  color: Color(0xaa081e59),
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

class _CrownCrestPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final glowRect = Rect.fromCenter(
      center: Offset(cx, h * .55),
      width: w * 1.15,
      height: h * 1.15,
    );
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x88ffe869), Color(0x00ffe869)],
        ).createShader(glowRect),
    );

    final crown = Path()
      ..moveTo(cx - w * .306, h * .82)
      ..lineTo(cx - w * .361, h * .32)
      ..lineTo(cx - w * .153, h * .52)
      ..lineTo(cx, h * .12)
      ..lineTo(cx + w * .153, h * .52)
      ..lineTo(cx + w * .361, h * .32)
      ..lineTo(cx + w * .306, h * .82)
      ..close();

    canvas.drawPath(
      crown.shift(Offset(0, h * .068)),
      Paint()..color = const Color(0xff8a4f00),
    );
    canvas.drawPath(
      crown,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfffffc9e), Color(0xffffd11e), Color(0xffea8a00)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.drawPath(
      crown,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (2 * w / 72).clamp(1.2, 2.5)
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xfffff7cb),
    );

    canvas.drawCircle(
      Offset(cx, h * .56),
      4.5 * w / 72,
      Paint()..color = const Color(0xff7e33eb),
    );
    canvas.drawCircle(
      Offset(cx, h * .56),
      2.3 * w / 72,
      Paint()..color = const Color(0xffa9e8ff),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// World and level pill badge for the home screen.
class GameWorldLevelBadge extends StatelessWidget {
  const GameWorldLevelBadge({
    super.key,
    required this.world,
    required this.level,
    this.next,
    this.compact = false,
  });

  /// World of [level]; tints the badge.
  final WorldTheme world;
  final int level;

  /// Optional world of the following level, shown as a small "NEXT" chip.
  final WorldTheme? next;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final accent = world.accent;
    final deep = Color.lerp(accent, const Color(0xff0b1440), .45)!;
    final badge = Container(
      padding: EdgeInsets.fromLTRB(
        compact ? 6 : 7,
        compact ? 5 : 6,
        compact ? 14 : 18,
        compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(accent, Colors.white, .12)!, deep],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xeeffffff), width: 2),
        boxShadow: [
          const BoxShadow(
            color: Color(0x660b1d5a),
            offset: Offset(0, 4),
            blurRadius: 8,
          ),
          BoxShadow(
            color: accent.withValues(alpha: .45),
            blurRadius: 14,
            spreadRadius: .5,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 30 : 36,
            height: compact ? 30 : 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(world.accent2, Colors.white, .35)!,
                  world.accent2,
                ],
              ),
              border: Border.all(color: Colors.white, width: 1.6),
            ),
            child: Icon(
              Icons.public_rounded,
              size: compact ? 18 : 21,
              color: GamePalette.navyText,
            ),
          ),
          SizedBox(width: compact ? 8 : 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WORLD ${WorldTheme.indexForLevel(level) + 1} · ${world.name.toUpperCase()}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .88),
                  fontWeight: FontWeight.w800,
                  fontSize: compact ? 10 : 11.5,
                  letterSpacing: .8,
                ),
              ),
              Text(
                'LEVEL $level',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: compact ? 17 : 20,
                  height: 1.05,
                  letterSpacing: .6,
                  shadows: const [
                    Shadow(color: Color(0x6608194a), offset: Offset(0, 2)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final nextWorld = next;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          if (nextWorld != null) ...[
            SizedBox(height: compact ? 5 : 7),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 3 : 4,
              ),
              decoration: BoxDecoration(
                color: const Color(0x99101a46),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: nextWorld.accent2.withValues(alpha: .8),
                  width: 1.4,
                ),
              ),
              child: Text(
                'NEXT  ▸  ${nextWorld.name.toUpperCase()}',
                style: TextStyle(
                  color: nextWorld.accent2,
                  fontWeight: FontWeight.w800,
                  fontSize: compact ? 9.5 : 10.5,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Celebratory Victory popup matching the target victory modal design.
class GameVictoryPopup extends StatefulWidget {
  const GameVictoryPopup({
    super.key,
    required this.level,
    required this.reward,
    required this.onNextLevel,
    required this.onHome,
  });

  final int level;
  final int reward;
  final VoidCallback onNextLevel;
  final VoidCallback onHome;

  @override
  State<GameVictoryPopup> createState() => _GameVictoryPopupState();
}

class _GameVictoryPopupState extends State<GameVictoryPopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxWidth = math.min(360.0, MediaQuery.sizeOf(context).width - 36);
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5),
      child: Container(
        color: const Color(0x880b153c),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: SizedBox(
                width: maxWidth,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 52),
                      padding: const EdgeInsets.fromLTRB(22, 62, 22, 24),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xffffffff),
                            Color(0xfff1f4ff),
                            Color(0xffdde6ff),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x80070e33),
                            offset: Offset(0, 16),
                            blurRadius: 28,
                          ),
                          BoxShadow(
                            color: Color(0x337c6aff),
                            blurRadius: 20,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 146,
                            child: AnimatedBuilder(
                              animation: _anim,
                              builder: (context, _) => CustomPaint(
                                painter: _VictoryCastleAndConfettiPainter(
                                  phase: _anim.value,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          _VictoryHeadline('CASTLE CAPTURED!'),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  height: 2,
                                  color: const Color(0xffa7b8ef),
                                ),
                              ),
                              Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xff4289ff),
                                      Color(0xff1e5ed8),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.5,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x33163b99),
                                      offset: Offset(0, 3),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  'Level ${widget.level} Complete',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Container(
                                  height: 2,
                                  color: const Color(0xffa7b8ef),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          GameCoinPill(
                            amount: widget.reward,
                            height: 50,
                            fontSize: 22,
                            iconSize: 30,
                          ),
                          const SizedBox(height: 14),
                          GameBigButton(
                            label: 'NEXT LEVEL',
                            icon: Icons.arrow_forward_rounded,
                            height: 60,
                            fontSize: 20,
                            onPressed: widget.onNextLevel,
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 0,
                      child: SizedBox(
                        width: 260,
                        height: 112,
                        child: CustomPaint(painter: _VictoryRibbonPainter()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VictoryHeadline extends StatelessWidget {
  const _VictoryHeadline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Stack(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w900,
              letterSpacing: .3,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 6.5
                ..strokeJoin = StrokeJoin.round
                ..color = GamePalette.navyStroke,
              shadows: const [
                Shadow(
                  color: Color(0x88ffbf1a),
                  offset: Offset(0, 3),
                  blurRadius: 4,
                ),
              ],
            ),
          ),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w900,
              letterSpacing: .3,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _VictoryRibbonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;

    // Warm golden sunburst behind the crown.
    final burstRect = Rect.fromCenter(
      center: Offset(cx, 38),
      width: 190,
      height: 92,
    );
    canvas.drawOval(
      burstRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xddffeb73), Color(0x00ffeb73)],
        ).createShader(burstRect),
    );

    // Curved golden laurel wreaths hugging left & right of the crown.
    for (final side in [-1.0, 1.0]) {
      final stem = Path()
        ..moveTo(cx + side * 34, 54)
        ..quadraticBezierTo(cx + side * 56, 38, cx + side * 48, 12);
      canvas.drawPath(
        stem,
        Paint()
          ..color = const Color(0xffcc7c00)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );

      const leafOffsets = [
        (40.0, 48.0, .65),
        (47.0, 39.0, .42),
        (51.0, 29.0, .20),
        (49.0, 18.0, -.05),
      ];
      for (final pt in leafOffsets) {
        for (final pair in [-.40, .45]) {
          canvas.save();
          canvas.translate(cx + side * pt.$1, pt.$2);
          canvas.rotate(side * (pt.$3 + pair));
          final leaf = Path()
            ..moveTo(0, -8.5)
            ..quadraticBezierTo(6.2, 0, 0, 8.5)
            ..quadraticBezierTo(-6.2, 0, 0, -8.5)
            ..close();
          canvas.drawPath(
            leaf,
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xfffff58a), Color(0xffe18900)],
              ).createShader(const Rect.fromLTWH(-7, -9, 14, 18)),
          );
          canvas.restore();
        }
      }
    }

    // Top golden crown with star.
    final crown = Path()
      ..moveTo(cx - 26, 52)
      ..lineTo(cx - 32, 20)
      ..lineTo(cx - 14, 34)
      ..lineTo(cx, 8)
      ..lineTo(cx + 14, 34)
      ..lineTo(cx + 32, 20)
      ..lineTo(cx + 26, 52)
      ..close();
    canvas.drawPath(
      crown.shift(const Offset(0, 3)),
      Paint()..color = const Color(0xff9b5900),
    );
    canvas.drawPath(
      crown,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfffffc9e), Color(0xffffcf1d), Color(0xffe38900)],
        ).createShader(Rect.fromLTWH(cx - 35, 8, 70, 46)),
    );
    _drawMiniStar(canvas, Offset(cx, 35), 7.5, const Color(0xffc86f00));

    // Folded ribbon tails.
    for (final side in [-1.0, 1.0]) {
      final tail = Path()
        ..moveTo(cx + side * 72, 58)
        ..lineTo(cx + side * 116, 62)
        ..lineTo(cx + side * 105, 76)
        ..lineTo(cx + side * 114, 92)
        ..lineTo(cx + side * 66, 86)
        ..close();
      canvas.drawPath(
        tail.shift(const Offset(0, 3)),
        Paint()..color = const Color(0x5512093a),
      );
      canvas.drawPath(tail, Paint()..color = const Color(0xff5215b4));
      canvas.drawPath(
        tail,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xffffcd33),
      );
    }

    // Curved purple VICTORY! ribbon banner.
    final banner = Path()
      ..moveTo(cx - 88, 52)
      ..quadraticBezierTo(cx, 38, cx + 88, 52)
      ..lineTo(cx + 80, 86)
      ..quadraticBezierTo(cx, 72, cx - 80, 86)
      ..close();
    canvas.drawPath(
      banner.shift(const Offset(0, 4)),
      Paint()..color = const Color(0x661a0c4a),
    );
    canvas.drawPath(
      banner,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff9b4cff), Color(0xff7728e6), Color(0xff5415ba)],
        ).createShader(Rect.fromLTWH(cx - 90, 40, 180, 50)),
    );
    canvas.drawPath(
      banner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = const Color(0xffffd846),
    );

    final tp = TextPainter(
      text: const TextSpan(
        text: 'VICTORY!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
          shadows: [Shadow(color: Color(0xaa2b0766), offset: Offset(0, 2))],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, 50));
    tp.dispose();
  }

  void _drawMiniStar(Canvas canvas, Offset center, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final len = i.isEven ? r : r * .46;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(
        center.dx + math.cos(a) * len,
        center.dy + math.sin(a) * len,
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VictoryCastleAndConfettiPainter extends CustomPainter {
  _VictoryCastleAndConfettiPainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final baseY = size.height * .88;

    // Warm radiant glow behind castle.
    final glowRect = Rect.fromCenter(
      center: Offset(cx, baseY - 56),
      width: 230,
      height: 132,
    );
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xbbffe585), Color(0x00ffe585)],
        ).createShader(glowRect),
    );

    // Subtle curved confetti ribbons and squares framing the castle.
    const confettiSpecs = [
      (-114.0, 30.0, -.45, Color(0xffffc426), true),
      (-124.0, 74.0, .32, Color(0xff8c3dff), true),
      (-106.0, 114.0, -.30, Color(0xff2a8aff), false),
      (114.0, 26.0, .42, Color(0xffffc426), true),
      (124.0, 76.0, -.35, Color(0xff8c3dff), true),
      (106.0, 112.0, .35, Color(0xff2a8aff), false),
    ];
    for (var i = 0; i < confettiSpecs.length; i++) {
      final spec = confettiSpecs[i];
      final bob = math.sin(phase * math.pi * 2 + i * 1.1) * 4.5;
      canvas.save();
      canvas.translate(cx + spec.$1, spec.$2 + bob);
      canvas.rotate(spec.$3 + math.sin(phase * math.pi * 2 + i) * .14);
      if (spec.$5) {
        final ribbon = Path()
          ..moveTo(-11, -2)
          ..quadraticBezierTo(-3, -7, 4, -2)
          ..quadraticBezierTo(9, 2, 12, -1)
          ..lineTo(10, 5)
          ..quadraticBezierTo(5, 7, -1, 3)
          ..quadraticBezierTo(-7, 0, -11, 4)
          ..close();
        canvas.drawPath(ribbon, Paint()..color = spec.$4);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-5, -4, 10, 8),
            const Radius.circular(2),
          ),
          Paint()..color = spec.$4,
        );
      }
      canvas.restore();
    }

    const sparkleSpecs = [
      (-88.0, 44.0, 9.0),
      (-82.0, 88.0, 7.0),
      (88.0, 38.0, 8.5),
      (94.0, 84.0, 10.5),
    ];
    for (var i = 0; i < sparkleSpecs.length; i++) {
      final s = sparkleSpecs[i];
      final pulse = .72 + .28 * math.sin(phase * math.pi * 2 + i * 1.6);
      _drawFourPointStar(
        canvas,
        Offset(cx + s.$1, s.$2),
        s.$3 * pulse,
        const Color(0xffffdf58),
      );
    }

    // Castle base pedestal.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, baseY), width: 158, height: 14),
        const Radius.circular(7),
      ),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xffdcd7f5), Color(0xffa9a2d6)],
        ).createShader(Rect.fromLTWH(cx - 80, baseY - 7, 160, 14)),
    );

    // Flagpole & waving flag above center keep.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 2, baseY - 122, 4, 42),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xff3d55ad),
    );
    final wave = math.sin(phase * math.pi * 2) * 2.5;
    final flagPath = Path()
      ..moveTo(cx + 2, baseY - 120)
      ..quadraticBezierTo(cx + 18, baseY - 124 + wave, cx + 32, baseY - 117)
      ..lineTo(cx + 28, baseY - 108)
      ..quadraticBezierTo(cx + 15, baseY - 104 - wave, cx + 2, baseY - 104)
      ..close();
    canvas.drawPath(flagPath, Paint()..color = const Color(0xfff03455));

    // Central gatehouse wall with crisp lavender-stone contrast.
    final wallPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xffded9fa), Color(0xffb5aedf)],
      ).createShader(Rect.fromLTWH(cx - 50, baseY - 84, 100, 84));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 48, baseY - 78, 96, 78),
        const Radius.circular(6),
      ),
      wallPaint,
    );
    // Battlements on center gatehouse.
    for (var i = -2; i <= 2; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + i * 16 - 5, baseY - 86, 10, 10),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xffc9c2ee),
      );
    }
    // Red crown platform accent.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx - 4, baseY - 90),
          width: 22,
          height: 7,
        ),
        const Radius.circular(3.5),
      ),
      Paint()..color = const Color(0xffec3f5a),
    );

    // Purple double gate doors with golden frame.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, baseY - 26), width: 48, height: 50),
        const Radius.circular(6),
      ),
      Paint()..color = const Color(0xffffc828),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, baseY - 24), width: 40, height: 46),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xff5b1ec2),
    );
    canvas.drawLine(
      Offset(cx, baseY - 47),
      Offset(cx, baseY - 2),
      Paint()
        ..color = const Color(0xff390f84)
        ..strokeWidth = 2,
    );

    // Side towers with glowing windows and purple conical roofs.
    for (final side in [-1.0, 1.0]) {
      final tx = cx + side * 52;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(tx - 20, baseY - 78, 40, 78),
          const Radius.circular(8),
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0xffe3dffb), Color(0xffbfb8e6), Color(0xff9f96d2)],
          ).createShader(Rect.fromLTWH(tx - 20, baseY - 78, 40, 78)),
      );
      // Golden roof collar.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(tx, baseY - 79), width: 46, height: 7),
          const Radius.circular(3.5),
        ),
        Paint()..color = const Color(0xffffca2a),
      );
      // Purple conical roof.
      final roof = Path()
        ..moveTo(tx - 23, baseY - 82)
        ..lineTo(tx, baseY - 114)
        ..lineTo(tx + 23, baseY - 82)
        ..close();
      canvas.drawPath(
        roof,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff9a52ff), Color(0xff6b21d6)],
          ).createShader(Rect.fromLTWH(tx - 23, baseY - 114, 46, 32)),
      );
      // Glowing blue-cyan windows & cross slit.
      for (var row = 0; row < 2; row++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(tx + side * 5, baseY - 56 + row * 16),
              width: 10,
              height: 11,
            ),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0xff6ee2ff),
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(tx - side * 5, baseY - 40),
            width: 4,
            height: 28,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xff2c86ee),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(tx - side * 5, baseY - 46),
            width: 13,
            height: 4,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xff2c86ee),
      );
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
  bool shouldRepaint(covariant _VictoryCastleAndConfettiPainter oldDelegate) =>
      phase != oldDelegate.phase;
}

/// Shared modal shell for Paused, Defeat, Skins, Kingdom, Referral, and Settings.
class GameModalCard extends StatelessWidget {
  const GameModalCard({
    super.key,
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.child,
    this.subtitle,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final maxWidth = math.min(360.0, MediaQuery.sizeOf(context).width - 36);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Container(
          width: maxWidth,
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xffffffff), Color(0xffe6efff)],
            ),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x70071238),
                offset: Offset(0, 14),
                blurRadius: 26,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: glossyBoxDecoration(
                    accentColor,
                    radius: 22,
                    elevation: 4,
                  ),
                  child: Icon(icon, color: Colors.white, size: 36),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: GamePalette.navyText,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xff4a6494),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
