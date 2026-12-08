import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'game_widgets.dart' show GameCoinIcon;

/// Soft pastel casual-game UI kit: white / lavender cards with a tab-shaped
/// title, glossy pill buttons with a darker bottom lip, a white coin pill and
/// square icon buttons.
class Pastel {
  const Pastel._();

  static const navy = Color(0xff3b3f8f);
  static const navySoft = Color(0xff6a6fb8);
  static const lavender = Color(0xffe9e8fb);
  static const lavenderDeep = Color(0xffd6d4f5);
  static const tab = Color(0xfff1f0fd);
  static const card = Color(0xffffffff);
  static const green = Color(0xff3fcf8e);
  static const greenLip = Color(0xff27a56c);

  static const TextStyle title = TextStyle(
    color: navy,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
  );

  static const TextStyle body = TextStyle(
    color: navy,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
}

enum PastelVariant { purple, teal, blue, pink, green }

class _Swatch {
  const _Swatch(this.top, this.bottom, this.lip, this.glow);
  final Color top;
  final Color bottom;
  final Color lip;
  final Color glow;
}

_Swatch _swatch(PastelVariant v) => switch (v) {
  PastelVariant.purple => const _Swatch(
    Color(0xffbb73fb),
    Color(0xffa95ff3),
    Color(0xff7d3fd6),
    Color(0x55a35cff),
  ),
  PastelVariant.teal => const _Swatch(
    Color(0xff45c8b8),
    Color(0xff38b9a9),
    Color(0xff1f8c80),
    Color(0x4430c4b2),
  ),
  PastelVariant.blue => const _Swatch(
    Color(0xff5a84f5),
    Color(0xff4a73ea),
    Color(0xff2f4fbf),
    Color(0x444a7dff),
  ),
  PastelVariant.pink => const _Swatch(
    Color(0xffff86ac),
    Color(0xfff86f9c),
    Color(0xffc8457a),
    Color(0x44ff6f9f),
  ),
  PastelVariant.green => const _Swatch(
    Color(0xff5fdb9d),
    Color(0xff4ccf8f),
    Color(0xff28965f),
    Color(0x4434c07e),
  ),
};

/// Glossy pill button: gradient face over a darker lip that sinks when
/// pressed.
class PastelPillButton extends StatefulWidget {
  const PastelPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = PastelVariant.purple,
    this.height = 56,
    this.fontSize = 20,
    this.trailing,
    this.radius,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PastelVariant variant;
  final double height;
  final double fontSize;
  final Widget? trailing;
  final double? radius;

  @override
  State<PastelPillButton> createState() => _PastelPillButtonState();
}

class _PastelPillButtonState extends State<PastelPillButton> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final s = _swatch(widget.variant);
    final lip = math.max(4.0, widget.height * .11);
    final sink = _down ? lip * .7 : 0.0;
    final r = widget.radius ?? widget.height * .3;
    final enabled = widget.onPressed != null;
    final textStyle = TextStyle(
      color: Colors.white,
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: .3,
      shadows: [
        Shadow(
          color: s.lip.withValues(alpha: .55),
          offset: const Offset(0, 1.5),
          blurRadius: 2,
        ),
      ],
    );
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: widget.onPressed,
        child: Opacity(
          opacity: enabled ? 1 : .55,
          child: SizedBox(
            height: widget.height,
            child: Stack(
              children: [
                // Lip + soft glow underneath.
                Positioned.fill(
                  top: lip,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: s.lip,
                      borderRadius: BorderRadius.circular(r),
                      boxShadow: [
                        BoxShadow(
                          color: s.glow,
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                  ),
                ),
                // Face.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 70),
                  left: 0,
                  right: 0,
                  top: sink,
                  bottom: lip - sink,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [s.top, s.bottom],
                      ),
                      borderRadius: BorderRadius.circular(r),
                    ),
                    child: Stack(
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (widget.icon != null) ...[
                                    Icon(
                                      widget.icon,
                                      color: Colors.white,
                                      size: widget.fontSize * 1.35,
                                      shadows: textStyle.shadows,
                                    ),
                                    SizedBox(width: widget.fontSize * .4),
                                  ],
                                  Text(widget.label, style: textStyle),
                                  if (widget.trailing != null) ...[
                                    SizedBox(width: widget.fontSize * .5),
                                    widget.trailing!,
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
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

/// Rounded square icon button (settings gear, store, close).
class PastelSquareButton extends StatelessWidget {
  const PastelSquareButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.variant = PastelVariant.blue,
    this.badge,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final PastelVariant variant;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final s = _swatch(variant);
    final lip = math.max(4.0, size * .11);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              top: lip,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: s.lip,
                  borderRadius: BorderRadius.circular(size * .2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40262a6e),
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              bottom: lip,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [s.top, s.bottom],
                  ),
                  borderRadius: BorderRadius.circular(size * .2),
                ),
                child: Icon(
                  icon,
                  color: Colors.white,
                  size: size * .56,
                  shadows: [Shadow(color: s.lip, offset: const Offset(0, 1.5))],
                ),
              ),
            ),
            if (badge != null)
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xffff5a7a),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// White coin pill: coin icon overlapping the left end, navy amount and a
/// small green "+" square on the right.
class PastelCoinPill extends StatelessWidget {
  const PastelCoinPill({
    super.key,
    required this.amount,
    this.onPlus,
    this.height = 34,
  });

  final int amount;
  final VoidCallback? onPlus;
  final double height;

  @override
  Widget build(BuildContext context) {
    // Everything sits inside one white pill: coin on the left, the amount,
    // and the green "+" square on the right — nothing hangs over the edge.
    final inset = height * .1;
    final coin = height - inset * 2;
    return GestureDetector(
      onTap: onPlus,
      child: Container(
        height: height,
        constraints: BoxConstraints(minWidth: height * 3),
        padding: EdgeInsets.all(inset),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(height * .28),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33262a6e),
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GameCoinIcon(size: coin),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: height * .22),
              child: Text(
                '$amount',
                key: const ValueKey('coin-amount'),
                maxLines: 1,
                style: TextStyle(
                  color: Pastel.navy,
                  fontSize: height * .46,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
              ),
            ),
            if (onPlus != null)
              Container(
                width: coin,
                height: coin,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xff7ae8b0), Pastel.green],
                  ),
                  borderRadius: BorderRadius.circular(coin * .26),
                  boxShadow: const [
                    BoxShadow(color: Pastel.greenLip, offset: Offset(0, 1.5)),
                  ],
                ),
                child: Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: coin * .72,
                ),
              )
            else
              SizedBox(width: height * .1),
          ],
        ),
      ),
    );
  }
}

/// White card with a tab-shaped title header overlapping its top edge and
/// an optional close square at the top-right corner.
class PastelPanel extends StatelessWidget {
  const PastelPanel({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.onClose,
    this.padding = const EdgeInsets.fromLTRB(16, 30, 16, 18),
    this.maxWidth = 360,
  });

  final String? title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onClose;
  final EdgeInsets padding;
  final double maxWidth;

  static const double tabHeight = 40;

  @override
  Widget build(BuildContext context) {
    final hasTab = title != null;
    final tabH = subtitle == null ? tabHeight : tabHeight + 16;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            margin: EdgeInsets.only(top: hasTab ? tabH * .55 : 0),
            padding: hasTab ? padding : padding.copyWith(top: padding.bottom),
            decoration: BoxDecoration(
              color: Pastel.card,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x55262a6e),
                  blurRadius: 24,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.only(top: hasTab ? tabH * .45 : 0),
              child: child,
            ),
          ),
          if (hasTab)
            Positioned(
              top: 0,
              left: 26,
              right: 26,
              child: Container(
                height: tabH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Pastel.tab,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33262a6e),
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title!.toUpperCase(), style: Pastel.title),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: const TextStyle(
                              color: Pastel.navySoft,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (onClose != null)
            Positioned(
              top: hasTab ? 0 : -14,
              right: -8,
              child: PastelSquareButton(
                key: const ValueKey('pastel-close'),
                icon: Icons.close_rounded,
                size: 34,
                onTap: onClose,
              ),
            ),
        ],
      ),
    );
  }
}

/// Lavender rounded inset used for groups of rows inside a [PastelPanel].
class PastelInset extends StatelessWidget {
  const PastelInset({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Pastel.lavender,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

/// One settings-style row: icon, label and a trailing control.
class PastelRow extends StatelessWidget {
  const PastelRow({
    super.key,
    required this.icon,
    required this.label,
    required this.trailing,
  });

  final IconData icon;
  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Icon(icon, color: Pastel.navy, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(label, style: Pastel.body)),
        trailing,
      ],
    ),
  );
}

/// Purple pill switch with a white knob.
class PastelToggle extends StatelessWidget {
  const PastelToggle({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    child: GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? const Color(0xff7b6cf6) : const Color(0xffb9b8d8),
          borderRadius: BorderRadius.circular(9),
          boxShadow: const [
            BoxShadow(color: Color(0x33262a6e), offset: Offset(0, 2)),
          ],
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 18,
            height: 20,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Segmented chips (e.g. graphics quality): the selected chip is a teal pill.
class PastelChoice<T> extends StatelessWidget {
  const PastelChoice({
    super.key,
    required this.values,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final v in values)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: v == value
                ? PastelPillButton(
                    label: label(v),
                    variant: PastelVariant.teal,
                    height: 38,
                    fontSize: 14,
                    radius: 12,
                    onPressed: () {},
                  )
                : GestureDetector(
                    onTap: () => onChanged(v),
                    child: Container(
                      height: 35,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Pastel.lavenderDeep),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label(v), style: Pastel.body),
                      ),
                    ),
                  ),
          ),
        ),
    ],
  );
}

/// Shows [child] as a centred pastel dialog over a dimmed backdrop.
Future<T?> showPastelDialog<T>(BuildContext context, WidgetBuilder builder) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'close',
      barrierColor: const Color(0x991d1a4f),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, _, _) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            child: Material(
              type: MaterialType.transparency,
              child: builder(context),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(
            begin: .92,
            end: 1.0,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
          child: child,
        ),
      ),
    );

/// Purple banner with folded tails, e.g. "CANDY HILLS · LEVEL 4".
class PastelRibbon extends StatelessWidget {
  const PastelRibbon({
    super.key,
    required this.text,
    this.fontSize = 15,
    this.colors = const [Color(0xffc177ff), Color(0xff8f4bf2)],
    this.lip = const Color(0xff6a2fc4),
  });

  final String text;
  final double fontSize;

  /// Top-to-bottom fill of the banner.
  final List<Color> colors;

  /// Shadow lip and folded tails.
  final Color lip;

  @override
  Widget build(BuildContext context) {
    final h = fontSize * 2.8;
    final tail = Size(fontSize * 2.3, h * .72);
    return SizedBox(
      height: h,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: h * .2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var k = 0; k < 2; k++)
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(k == 0 ? 1 : -1, 1, 1),
                    child: CustomPaint(
                      size: tail,
                      painter: _RibbonTailPainter(lip),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: EdgeInsets.symmetric(horizontal: tail.width * .65),
            padding: EdgeInsets.symmetric(
              horizontal: fontSize * 1.3,
              vertical: fontSize * .5,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: colors,
              ),
              borderRadius: BorderRadius.circular(6),
              boxShadow: [BoxShadow(color: lip, offset: const Offset(0, 4))],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: fontSize,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RibbonTailPainter extends CustomPainter {
  _RibbonTailPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(size.width, 0)
      ..lineTo(0, 0)
      ..lineTo(size.width * .3, size.height * .5)
      ..lineTo(0, size.height)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RibbonTailPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Pulsing tap ring with a hand icon and a caption ("TAP TO START").
class PastelTapHint extends StatefulWidget {
  const PastelTapHint({super.key, required this.label, this.size = 64});

  final String label;
  final double size;

  @override
  State<PastelTapHint> createState() => _PastelTapHintState();
}

class _PastelTapHintState extends State<PastelTapHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: s * 1.45,
          height: s * 1.45,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final t = _pulse.value;
              final press = 1 - .08 * math.sin(t * math.pi);
              return Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: (1 - t) * .8,
                    child: Container(
                      width: s * (1 + .45 * t),
                      height: s * (1 + .45 * t),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                    ),
                  ),
                  Transform.scale(scale: press, child: child),
                ],
              );
            },
            child: Container(
              width: s,
              height: s,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: .3),
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: Icon(
                Icons.touch_app_rounded,
                size: s * .62,
                color: Colors.white,
                shadows: const [
                  Shadow(color: Color(0x993b2f8f), offset: Offset(0, 2)),
                ],
              ),
            ),
          ),
        ),
        Text(
          widget.label,
          style: TextStyle(
            color: Colors.white,
            fontSize: s * .31,
            letterSpacing: 2,
            fontWeight: FontWeight.w700,
            shadows: const [
              Shadow(
                color: Color(0xcc3b2f8f),
                offset: Offset(0, 2),
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
