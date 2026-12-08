import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'game_widgets.dart' show GameCoinIcon;
import 'pastel_widgets.dart';

/// Victory and defeat summaries with actions that fit on a portrait screen.
class GameResultPopup extends StatefulWidget {
  const GameResultPopup.win({
    super.key,
    required this.level,
    required this.worldName,
    required this.reward,
    required this.survivors,
    required this.stars,
    required VoidCallback onNext,
    VoidCallback? onDoubleCoins,
    this.nextShowsAd = false,
    this.adPending = false,
    required this.onHome,
  }) : won = true,
       onPrimary = onNext,
       onSecondary = onDoubleCoins,
       progress = 1,
       tip = '';

  const GameResultPopup.lose({
    super.key,
    required this.level,
    required this.worldName,
    required this.progress,
    required this.tip,
    required VoidCallback onRetry,
    required VoidCallback onUpgrade,
    required this.onHome,
  }) : won = false,
       nextShowsAd = false,
       adPending = false,
       onPrimary = onRetry,
       onSecondary = onUpgrade,
       reward = 0,
       survivors = 0,
       stars = 0;

  final bool won;
  final int level;
  final String worldName;
  final int reward;
  final int survivors;

  /// 1-3 on a win.
  final int stars;

  /// How far the run got (0-1) on a loss.
  final double progress;
  final String tip;

  /// Next level (win) or Try again (loss).
  final VoidCallback onPrimary;

  /// Double coins (normal win) or Upgrade (loss).
  final VoidCallback? onSecondary;
  final VoidCallback onHome;
  final bool nextShowsAd;
  final bool adPending;

  /// Stars for a capture: more runners left at the gate than the Guardian
  /// brought earns more stars.
  static int starsFor({required int survivors, required int guardian}) {
    if (survivors >= math.max(30, guardian)) return 3;
    if (survivors >= math.max(10, guardian ~/ 3)) return 2;
    return 1;
  }

  static const tips = [
    'Do the sum: ×3-10 beats +10 only once you have 11 or more runners.',
    'Upgrade Army in the Shop to start every level with more runners.',
    'A ÷ gate hurts most when your crowd is big. Steer clear!',
    'Save a big crowd for the Guardian at the end of the road.',
    'Patrols always fight you, so grow your crowd before them.',
  ];

  @override
  State<GameResultPopup> createState() => _GameResultPopupState();
}

class _GameResultPopupState extends State<GameResultPopup>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _enter.dispose();
    _loop.dispose();
    super.dispose();
  }

  double _span(double from, double to, [Curve curve = Curves.easeOutBack]) =>
      curve.transform(((_enter.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final won = widget.won;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5),
      child: ColoredBox(
        color: won ? const Color(0x991d1a4f) : const Color(0xaa2a1438),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedBuilder(
                  animation: _enter,
                  builder: (context, child) {
                    final pop = _span(0, .32);
                    return Opacity(
                      opacity: _span(0, .15, Curves.easeOut),
                      child: Transform.scale(
                        scale: .7 + .3 * pop,
                        child: child,
                      ),
                    );
                  },
                  child: SizedBox(width: 330, child: _content(won)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(bool won) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          // White card.
          Container(
            margin: EdgeInsets.only(top: won ? 78 : 64),
            padding: EdgeInsets.fromLTRB(16, won ? 82 : 72, 16, 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66141038),
                  blurRadius: 24,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: won ? _winBody() : _loseBody(),
          ),
          // Header badge: stars or a sad crowd, then the ribbon.
          Column(
            children: [
              SizedBox(height: 74, child: won ? _stars() : _sadBadge()),
              if (won) const SizedBox(height: 14),
              PastelRibbon(
                text: won ? 'LEVEL COMPLETE!' : 'LEVEL FAILED',
                fontSize: 19,
                colors: won
                    ? const [Color(0xffffd36b), Color(0xffffa92e)]
                    : const [Color(0xffff8fb5), Color(0xffef5b8e)],
                lip: won ? const Color(0xffd9822a) : const Color(0xffbf3a6a),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 18),
      AnimatedBuilder(
        animation: _enter,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, 30 * (1 - _span(.35, .6))),
          child: Opacity(opacity: _span(.35, .5, Curves.easeOut), child: child),
        ),
        child: _buttons(won),
      ),
    ],
  );

  Widget _stars() => AnimatedBuilder(
    animation: Listenable.merge([_enter, _loop]),
    builder: (context, _) => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == 1 ? 14 : 0),
            child: Transform.scale(
              scale: _span(.22 + i * .1, .4 + i * .1),
              child: Transform.rotate(
                angle: (i - 1) * .22,
                child: _Star(
                  key: ValueKey('result-star-$i'),
                  size: i == 1 ? 70 : 56,
                  filled: i < widget.stars,
                  shine: _loop.value,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _sadBadge() => Center(
    child: Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffffc2d6), Color(0xffff8fb5)],
        ),
        boxShadow: const [
          BoxShadow(color: Color(0xffbf3a6a), offset: Offset(0, 4)),
        ],
      ),
      child: const Icon(
        Icons.heart_broken_rounded,
        color: Colors.white,
        size: 40,
      ),
    ),
  );

  Widget _caption(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(
      color: Pastel.navySoft,
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: .5,
    ),
  );

  Widget _winBody() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _caption('${widget.worldName}  ·  Level ${widget.level}'),
      const SizedBox(height: 4),
      const Text(
        'Castle captured!',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Pastel.navy,
          fontSize: 24,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: _statTile(
              key: const ValueKey('victory-reward'),
              icon: const GameCoinIcon(size: 34),
              label: 'Coins',
              value: TweenAnimationBuilder<int>(
                tween: IntTween(begin: 0, end: widget.reward),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => Text('+$v', style: _statValue),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statTile(
              key: const ValueKey('victory-survivors'),
              icon: const Icon(
                Icons.groups_rounded,
                color: Color(0xff3f63e6),
                size: 34,
              ),
              label: 'Runners',
              value: Text('${widget.survivors}', style: _statValue),
            ),
          ),
        ],
      ),
    ],
  );

  static const _statValue = TextStyle(
    color: Pastel.navy,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.1,
  );

  Widget _statTile({
    required Key key,
    required Widget icon,
    required String label,
    required Widget value,
  }) => Container(
    key: key,
    padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
    decoration: BoxDecoration(
      color: Pastel.lavender,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        icon,
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  color: Pastel.navySoft,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              FittedBox(fit: BoxFit.scaleDown, child: value),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _loseBody() {
    final pct = (widget.progress.clamp(0.0, 1.0) * 100).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _caption('${widget.worldName}  ·  Level ${widget.level}'),
        const SizedBox(height: 4),
        const Text(
          'Your crowd was defeated',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Pastel.navy,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        // How far the run got, with the castle at the end.
        Container(
          key: const ValueKey('defeat-progress'),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: Pastel.lavender,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Text(
                '$pct%',
                style: const TextStyle(
                  color: Color(0xffef5b8e),
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 16,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: AnimatedBuilder(
                    animation: _enter,
                    builder: (context, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: math.max(
                        .04,
                        widget.progress.clamp(0.0, 1.0) *
                            _span(.3, .7, Curves.easeOutCubic),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xffff8fb5), Color(0xffef5b8e)],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.castle_rounded,
                color: Pastel.navySoft,
                size: 24,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
          decoration: BoxDecoration(
            color: Pastel.lavender,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lightbulb_rounded,
                color: Color(0xffffb72e),
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.tip,
                  key: const ValueKey('defeat-tip'),
                  style: const TextStyle(
                    color: Pastel.navy,
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buttons(bool won) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PastelPillButton(
        key: ValueKey(won ? 'victory-next' : 'defeat-retry'),
        label: won
            ? (widget.nextShowsAd ? 'Next Level · Ad' : 'Next Level')
            : 'Try Again',
        icon: widget.nextShowsAd
            ? Icons.ondemand_video_rounded
            : won
            ? Icons.play_arrow_rounded
            : Icons.refresh_rounded,
        variant: won ? PastelVariant.green : PastelVariant.purple,
        height: 64,
        fontSize: 25,
        onPressed: widget.adPending ? null : widget.onPrimary,
      ),
      if (widget.adPending)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Checking for an ad…',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white),
          ),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: PastelPillButton(
              key: ValueKey(won ? 'victory-home' : 'defeat-home'),
              label: 'Home',
              icon: Icons.home_rounded,
              variant: PastelVariant.teal,
              height: 50,
              fontSize: 18,
              onPressed: widget.adPending ? null : widget.onHome,
            ),
          ),
          if (widget.onSecondary != null) ...[
            const SizedBox(width: 12),
            Expanded(
              child: PastelPillButton(
                key: ValueKey(won ? 'victory-double-coins' : 'defeat-upgrade'),
                label: won ? '×2 Coins' : 'Upgrade',
                icon: won
                    ? Icons.ondemand_video_rounded
                    : Icons.trending_up_rounded,
                variant: won ? PastelVariant.blue : PastelVariant.pink,
                height: 50,
                fontSize: 18,
                onPressed: widget.adPending ? null : widget.onSecondary,
              ),
            ),
          ],
        ],
      ),
    ],
  );
}

/// Chunky toy star with a white rim, a darker lip and a moving shine.
class _Star extends StatelessWidget {
  const _Star({
    super.key,
    required this.size,
    required this.filled,
    required this.shine,
  });

  final double size;
  final bool filled;
  final double shine;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _StarPainter(filled, shine),
  );
}

class _StarPainter extends CustomPainter {
  _StarPainter(this.filled, this.shine);

  final bool filled;
  final double shine;

  Path _star(Offset c, double r) {
    final p = Path();
    for (var k = 0; k < 10; k++) {
      final a = -math.pi / 2 + k * math.pi / 5;
      final rr = k.isEven ? r : r * .5;
      final pt = Offset(c.dx + math.cos(a) * rr, c.dy + math.sin(a) * rr);
      k == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final join = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    // Lip and white rim.
    canvas.drawPath(
      _star(c.translate(0, r * .1), r * .92),
      join
        ..color = filled ? const Color(0xffd9822a) : const Color(0xffb9b4ee)
        ..strokeWidth = r * .2,
    );
    canvas.drawPath(
      _star(c, r * .92),
      join
        ..color = Colors.white
        ..strokeWidth = r * .2,
    );
    final body = _star(c, r * .92);
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: filled
              ? const [Color(0xffffe27a), Color(0xffffb02e)]
              : const [Color(0xffe9e8fb), Color(0xffd0cdf2)],
        ).createShader(Offset.zero & size),
    );
    if (filled) {
      // Sweep of light across the star.
      canvas.save();
      canvas.clipPath(body);
      final x = -r + shine * size.width * 2.2;
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x + r * .35, 0)
          ..lineTo(x - r * .25, size.height)
          ..lineTo(x - r * .6, size.height)
          ..close(),
        Paint()..color = const Color(0x88ffffff),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_StarPainter old) =>
      old.filled != filled || old.shine != shine;
}
