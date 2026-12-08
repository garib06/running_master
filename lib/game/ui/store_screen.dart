import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../running_master_game.dart';
import '../runner_art.dart';
import 'game_widgets.dart';
import 'pastel_widgets.dart';

/// Character Store: a rotating 360-degree preview of the focused runner, a
/// grid of all characters and a buy / select button (coins only).
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, required this.game, this.initialTab = 0});

  final RunningMasterGame game;

  /// 0 = Characters, 1 = Upgrades.
  final int initialTab;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen>
    with TickerProviderStateMixin {
  late String _focus = widget.game.selectedSkin;
  late int _tab = widget.initialTab;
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

  // Fires only when the turntable shows a new frame (~12 a second), so the
  // spinner repaints on its own and nothing else in the Store does.
  late final _SpinFrame _frame = _SpinFrame(_spin, () {
    final c = game.art.isLoaded ? game.art.character(_focus) : null;
    return c == null ? null : game.art.clips['${c.prefix}spin'];
  });

  void _load(String id) {
    if (!game.art.isLoaded) {
      unawaited(
        game.art.ready.then((_) {
          if (mounted) _load(_focus);
        }),
      );
      return;
    }
    // The Store only needs the small turntable sheet; the full gameplay
    // sheet loads when a character is selected.
    if (!game.art.isPreviewLoaded(id)) {
      unawaited(
        game.art.loadPreview(id).then((_) {
          if (mounted && _focus == id) setState(() {});
        }),
      );
    }
    // Warm the neighbours so the next tap shows instantly.
    final all = CharacterInfo.all;
    final i = all.indexWhere((c) => c.id == id);
    if (i < 0) return;
    for (final j in [i + 1, i - 1]) {
      final n = all[(j + all.length) % all.length].id;
      if (!game.art.isPreviewLoaded(n)) unawaited(game.art.loadPreview(n));
    }
    unawaited(game.art.loadPreview(id));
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
    _frame.dispose();
    _spin.dispose();
    _shake.dispose();
    // Keep only the selected runner's sheets warm after browsing.
    unawaited(game.art.loadCharacter(game.selectedSkin));
    super.dispose();
  }

  Future<void> _upgrade(bool army) async {
    final ok = await game.buyUpgrade(army: army);
    if (!mounted) return;
    if (!ok) {
      unawaited(_shake.forward(from: 0));
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 640;
        return Material(
          type: MaterialType.transparency,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xff7d84ee),
                  Color(0xff5864d6),
                  Color(0xff4a4fb8),
                ],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        PastelSquareButton(
                          key: const ValueKey('store-close'),
                          icon: Icons.arrow_back_rounded,
                          size: 40,
                          onTap: () => Navigator.pop(context),
                        ),
                        const Spacer(),
                        ValueListenableBuilder<int>(
                          valueListenable: game.coinsListenable,
                          builder: (context, coins, _) =>
                              PastelCoinPill(amount: coins, height: 32),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 6 : 10),
                    Expanded(
                      child: PastelPanel(
                        title: 'Shop',
                        maxWidth: 560,
                        padding: const EdgeInsets.fromLTRB(12, 28, 12, 12),
                        child: Column(
                          children: [
                            _Tabs(
                              tab: _tab,
                              onChanged: (t) => setState(() => _tab = t),
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: _tab == 0
                                  ? _characters(box, compact)
                                  : _upgrades(compact),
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
      },
    );
  }

  Widget _shaking(Widget child) => AnimatedBuilder(
    animation: _shake,
    builder: (context, child) => Transform.translate(
      offset: Offset(
        math.sin(_shake.value * math.pi * 6) * 10 * (1 - _shake.value),
        0,
      ),
      child: child,
    ),
    child: child,
  );

  Widget _characters(BoxConstraints box, bool compact) {
    final info = CharacterInfo.byId(_focus);
    final owned = game.owns(info.id);
    final selected = game.selectedSkin == info.id;
    final accent = Color(0xff000000 | info.color);
    final cols = box.maxWidth >= 600 ? 5 : 3;
    return Column(
      children: [
        Expanded(
          flex: compact ? 9 : 10,
          child: PastelInset(
            padding: EdgeInsets.zero,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, .2),
                        colors: [
                          accent.withValues(alpha: .45),
                          accent.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SpinPainter(game.art, info.id, _frame),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 6,
                  child: Text(
                    info.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Pastel.navy,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          flex: 13,
          child: RepaintBoundary(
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
        ),
        const SizedBox(height: 10),
        _shaking(
          PastelPillButton(
            key: const ValueKey('store-action'),
            label: selected
                ? 'Selected'
                : owned
                ? 'Select'
                : 'Buy  ${info.price}',
            icon: selected
                ? Icons.check_rounded
                : owned
                ? Icons.person_rounded
                : Icons.lock_open_rounded,
            variant: owned ? PastelVariant.teal : PastelVariant.purple,
            height: compact ? 48 : 54,
            fontSize: 19,
            onPressed: () {
              if (!selected) unawaited(_act());
            },
          ),
        ),
      ],
    );
  }

  Widget _upgrades(bool compact) {
    Widget row(bool army) {
      final tier = army ? game.armyUpgrade : game.incomeUpgrade;
      final cost = game.upgradeCost(army: army);
      final afford = game.coins >= cost;
      return Container(
        key: ValueKey(army ? 'store-upgrade-army' : 'store-upgrade-income'),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(
          color: Pastel.lavender,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: army
                      ? const [Color(0xff7fb0ff), Color(0xff4a6fe6)]
                      : const [Color(0xffffd36b), Color(0xfff2a52a)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(
                army ? Icons.groups_rounded : Icons.savings_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      army ? 'Starting crowd' : 'Coin income',
                      style: Pastel.body.copyWith(fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      army
                          ? 'Lv. $tier  ·  +${10 + tier * 2} runners'
                          : 'Lv. $tier  ·  ${tier + 1}x coins',
                      style: const TextStyle(
                        color: Pastel.navySoft,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 92,
              child: PastelPillButton(
                key: ValueKey(army ? 'buy-army' : 'buy-income'),
                label: '$cost',
                trailing: const GameCoinIcon(size: 20),
                variant: afford ? PastelVariant.teal : PastelVariant.blue,
                height: 44,
                fontSize: 17,
                radius: 14,
                onPressed: () => unawaited(_upgrade(army)),
              ),
            ),
          ],
        ),
      );
    }

    return _shaking(
      SingleChildScrollView(
        child: Column(
          children: [
            row(true),
            const SizedBox(height: 10),
            row(false),
            const SizedBox(height: 14),
            const Text(
              'Upgrades last forever and apply to every level.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Pastel.navySoft,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.onChanged});

  final int tab;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Pastel.lavender,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        for (final (i, label) in const [(0, 'Characters'), (1, 'Upgrades')])
          Expanded(
            child: GestureDetector(
              key: ValueKey('store-tab-$i'),
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tab == i ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: tab == i
                      ? const [
                          BoxShadow(
                            color: Color(0x22262a6e),
                            offset: Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: tab == i ? Pastel.navy : Pastel.navySoft,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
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
              Color.lerp(accent, Colors.white, .82)!,
              Color.lerp(accent, Colors.white, .55)!,
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: focused ? const Color(0xff8a4dff) : Colors.white,
            width: focused ? 3 : 2,
          ),
          boxShadow: const [
            BoxShadow(color: Pastel.lavenderDeep, offset: Offset(0, 3)),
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
                color: Colors.white,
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
                          color: Pastel.greenLip,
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
                            color: Pastel.navySoft,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            info.name,
                            style: const TextStyle(
                              color: Pastel.navy,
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
                              color: Pastel.navy,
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
    Paint()..filterQuality = FilterQuality.low,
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

/// Frame index of the Store turntable; notifies only when it changes.
class _SpinFrame extends ChangeNotifier {
  _SpinFrame(this._spin, this._clip) {
    _spin.addListener(_tick);
  }

  final AnimationController _spin;
  final ArtClip? Function() _clip;
  int value = 0;

  void _tick() {
    final n = _clip()?.frames.length ?? 1;
    final next = (_spin.value * n).floor() % n;
    if (next != value) {
      value = next;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _spin.removeListener(_tick);
    super.dispose();
  }
}

class _SpinPainter extends CustomPainter {
  _SpinPainter(this.art, this.id, this.frame) : super(repaint: frame);

  final RunnerArt art;
  final String id;
  final _SpinFrame frame;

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
    if (c != null && art.isPreviewLoaded(id)) {
      final spin = art.clips['${c.prefix}spin'];
      if (spin != null) {
        _drawFitted(canvas, art, '${c.prefix}spin', frame.value, rect);
        return;
      }
    }
    // Still loading: the card portrait.
    _drawFitted(canvas, art, 'portrait_$id', 0, rect.deflate(size.height * .1));
  }

  @override
  bool shouldRepaint(_SpinPainter old) => old.id != id || old.art != art;
}
