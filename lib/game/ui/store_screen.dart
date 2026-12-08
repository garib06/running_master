import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../running_master_game.dart';
import '../runner_art.dart';
import 'game_widgets.dart';

/// Character Store: a rotating 360-degree preview of the focused runner, a
/// grid of all characters and a buy / select button (coins only).
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, required this.game});

  final RunningMasterGame game;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen>
    with TickerProviderStateMixin {
  late String _focus = widget.game.selectedSkin;
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  RunningMasterGame get game => widget.game;

  @override
  void initState() {
    super.initState();
    _load(_focus);
  }

  void _load(String id) {
    if (!game.art.isLoaded) {
      unawaited(
        game.art.ready.then((_) {
          if (mounted) _load(_focus);
        }),
      );
      return;
    }
    if (game.art.isCharacterLoaded(id)) return;
    unawaited(
      game.art.loadCharacter(id).then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  void _pick(String id) {
    setState(() => _focus = id);
    _load(id);
  }

  Future<void> _act() async {
    final info = CharacterInfo.byId(_focus);
    if (game.owns(info.id)) {
      if (game.selectedSkin != info.id) await game.selectSkin(info.id);
    } else if (!await game.buyCharacter(info.id)) {
      unawaited(_shake.forward(from: 0));
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _spin.dispose();
    _shake.dispose();
    // Keep only the selected runner's sheets warm after browsing.
    unawaited(game.art.loadCharacter(game.selectedSkin));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = CharacterInfo.byId(_focus);
    final owned = game.owns(info.id);
    final selected = game.selectedSkin == info.id;
    final accent = Color(0xff000000 | info.color);
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 640;
        final cols = box.maxWidth >= 600 ? 5 : 3;
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff3b2f9e), Color(0xff1b1660)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const ValueKey('store-close'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'STORE',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: game.coinsListenable,
                        builder: (context, coins, _) => GameCoinPill(
                          amount: coins,
                          height: 34,
                          fontSize: 15,
                          iconSize: 22,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: box.maxHeight * (compact ? .26 : .30),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: [
                                  accent.withValues(alpha: .55),
                                  accent.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _spin,
                            builder: (context, _) => CustomPaint(
                              painter: _SpinPainter(
                                game.art,
                                info.id,
                                _spin.value,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    info.name.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GridView.builder(
                      padding: EdgeInsets.zero,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: .82,
                      ),
                      itemCount: CharacterInfo.all.length,
                      itemBuilder: (context, i) {
                        final c = CharacterInfo.all[i];
                        return _CharacterCard(
                          key: ValueKey('store-card-${c.id}'),
                          art: game.art,
                          info: c,
                          owned: game.owns(c.id),
                          selected: game.selectedSkin == c.id,
                          focused: _focus == c.id,
                          onTap: () => _pick(c.id),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  AnimatedBuilder(
                    animation: _shake,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(
                        math.sin(_shake.value * math.pi * 6) *
                            10 *
                            (1 - _shake.value),
                        0,
                      ),
                      child: child,
                    ),
                    child: GameBigButton(
                      key: const ValueKey('store-action'),
                      label: selected
                          ? 'SELECTED'
                          : owned
                          ? 'SELECT'
                          : 'BUY  ${info.price}',
                      icon: selected
                          ? Icons.check_rounded
                          : owned
                          ? Icons.person_rounded
                          : Icons.lock_open_rounded,
                      variant: owned
                          ? GameButtonVariant.blue
                          : GameButtonVariant.gold,
                      height: compact ? 50 : 56,
                      fontSize: 18,
                      shimmer: !owned && game.coins >= info.price,
                      onPressed: () {
                        if (!selected) unawaited(_act());
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard({
    super.key,
    required this.art,
    required this.info,
    required this.owned,
    required this.selected,
    required this.focused,
    required this.onTap,
  });

  final RunnerArt art;
  final CharacterInfo info;
  final bool owned;
  final bool selected;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Color(0xff000000 | info.color);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(accent, Colors.white, .55)!,
              Color.lerp(accent, const Color(0xff1b1660), .25)!,
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: focused ? GamePalette.goldBright : Colors.white,
            width: focused ? 3.5 : 2,
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x55000000), offset: Offset(0, 3)),
          ],
        ),
        child: Column(
          children: [
            Expanded(
              child: Opacity(
                opacity: owned ? 1 : .8,
                child: CustomPaint(
                  painter: _PortraitPainter(art, info.id),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Container(
              height: 24,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xcc0b1446),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(14),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: selected
                    ? const Text(
                        'SELECTED',
                        style: TextStyle(
                          color: GamePalette.limeStart,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      )
                    : owned
                    ? Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            info.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          const GameCoinIcon(size: 15),
                          const SizedBox(width: 3),
                          Text(
                            '${info.price}',
                            style: const TextStyle(
                              color: GamePalette.goldBright,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws [clip] frame [index] fitted into [rect] (bottom-centred).
void _drawFitted(
  Canvas canvas,
  RunnerArt art,
  String clipName,
  int index,
  Rect rect,
) {
  if (!art.isLoaded) return;
  final clip = art.clips[clipName];
  if (clip == null) return;
  final atlas = art.atlases[clip.atlas];
  if (atlas == null) return;
  final src = clip.frames[index % clip.frames.length];
  final s = math.min(rect.width / src.width, rect.height / src.height);
  final w = src.width * s;
  final h = src.height * s;
  canvas.drawImageRect(
    atlas,
    src,
    Rect.fromLTWH(rect.center.dx - w / 2, rect.bottom - h, w, h),
    Paint()..filterQuality = FilterQuality.medium,
  );
}

class _PortraitPainter extends CustomPainter {
  _PortraitPainter(this.art, this.id);

  final RunnerArt art;
  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    _drawFitted(
      canvas,
      art,
      'portrait_$id',
      0,
      Rect.fromLTWH(4, 4, size.width - 8, size.height - 4),
    );
  }

  @override
  bool shouldRepaint(_PortraitPainter old) => old.id != id;
}

class _SpinPainter extends CustomPainter {
  _SpinPainter(this.art, this.id, this.t);

  final RunnerArt art;
  final String id;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (!art.isLoaded) return;
    final c = art.character(id);
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.height * .86,
      height: size.height,
    );
    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(rect.center.dx, rect.bottom - size.height * .07),
        width: size.height * .42,
        height: size.height * .09,
      ),
      Paint()..color = const Color(0x55000000),
    );
    if (c != null && art.isCharacterLoaded(id)) {
      final spin = art.clips['${c.prefix}spin'];
      if (spin != null) {
        _drawFitted(
          canvas,
          art,
          '${c.prefix}spin',
          (t * spin.frames.length).floor(),
          rect,
        );
        return;
      }
    }
    // Still loading: the card portrait.
    _drawFitted(canvas, art, 'portrait_$id', 0, rect.deflate(size.height * .1));
  }

  @override
  bool shouldRepaint(_SpinPainter old) =>
      old.t != t || old.id != id || old.art != art;
}
