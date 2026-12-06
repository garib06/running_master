import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

import 'package:flutter/foundation.dart' show kDebugMode;

import 'game/running_master_game.dart';

import 'game/runner_art.dart';

import 'game/scene/runner_scene_view.dart';

import 'utils/play_referral_service.dart';

import 'utils/topon_ads_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  runApp(const RunningMasterApp());

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initializeAdsSafely());

    unawaited(_fetchInstallReferrerSafely());
  });
}

Future<void> _initializeAdsSafely() async {
  try {
    await TopOnAdsService.instance.initialize();
  } catch (_) {}
}

Future<void> _fetchInstallReferrerSafely() async {
  try {
    await PlayReferralService.fetchAndSaveInstallReferrer();
  } catch (_) {}
}

class RunningMasterApp extends StatelessWidget {
  const RunningMasterApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Running Master',

    debugShowCheckedModeBanner: false,

    theme: ThemeData(
      useMaterial3: true,

      fontFamily: 'Fredoka',

      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff1678e8)),
    ),

    home: const RunnerHome(),
  );
}

class RunnerHome extends StatefulWidget {
  const RunnerHome({super.key});

  @override
  State<RunnerHome> createState() => _RunnerHomeState();
}

class _RunnerHomeState extends State<RunnerHome> with WidgetsBindingObserver {
  final RunningMasterGame game = RunningMasterGame();

  void _gameListener() {
    if (mounted && !showGame) setState(() {});
  }

  bool showGame = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    game.ui.addListener(_gameListener);

    unawaited(game.loadProgress());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) game.pauseRun();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    game.ui.removeListener(_gameListener);

    game.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,

      children: [
        if (!showGame) ...[
          Image.asset(
            '${RunnerArt.root}backgrounds/city.jpg',
            fit: BoxFit.cover,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x000c1741),
                  Color(0x22133775),
                  Color(0xaa17265a),
                ],
                stops: [0, .52, 1],
              ),
            ),
          ),

          _homeView(),
        ] else
          _runView(),
      ],
    ),
  );

  Widget _homeView() => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) => Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),

            child: SizedBox(
              width: 440,

              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),

                child: Column(
                  children: [
                    Row(
                      children: [
                        _menuTile(Icons.settings_rounded, '', _showHelp),

                        const Spacer(),

                        _pill('🪙 ${game.coins}', const Color(0xffffda32)),
                      ],
                    ),

                    const SizedBox(height: 5),
                    Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 25),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _brandWord('RUNNING', Colors.white, 45),
                              _brandWord('MASTER', const Color(0xffffd32c), 51),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.workspace_premium_rounded,
                          color: Color(0xffffd32c),
                          size: 48,
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,

                        vertical: 9,
                      ),

                      decoration: _gloss(const Color(0xff275cc2)),

                      child: Text(
                        '🌿 WORLD ${((game.level - 1) ~/ 10) + 1} • LEVEL ${game.level}',

                        style: const TextStyle(
                          color: Colors.white,

                          fontWeight: FontWeight.w900,

                          fontSize: 16,
                        ),
                      ),
                    ),

                    const SizedBox(height: 15),

                    SizedBox(
                      height: (constraints.maxHeight - 540).clamp(160.0, 360.0),
                      child: Center(
                        child: SizedBox(
                          width: 330,
                          height: 185,
                          child: RepaintBoundary(child: _previewCrowd()),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,

                      height: 64,

                      child: _BigButton(
                        label: 'PLAY LEVEL ${game.level}',

                        icon: Icons.play_arrow_rounded,

                        onPressed: () async {
                          await game.loadProgress();

                          if (!mounted) return;

                          setState(() => showGame = true);

                          game.startRun(autoStart: true);
                        },
                      ),
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(child: _upgradeCard(true)),

                        const SizedBox(width: 14),

                        Expanded(child: _upgradeCard(false)),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: _menuTile(
                            Icons.workspace_premium_rounded,
                            'SKINS',
                            _showCollection,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _menuTile(
                            Icons.castle_rounded,
                            'KINGDOM',
                            _showKingdom,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _menuTile(
                            Icons.groups_rounded,
                            'REFERRAL',
                            _showReferral,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _brandWord(String text, Color color, double size) => Stack(
    children: [
      Text(
        text,

        style: TextStyle(
          fontSize: size,

          height: .96,

          fontWeight: FontWeight.w900,

          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..color = const Color(0xff06347c),
        ),
      ),

      Text(
        text,

        style: TextStyle(
          fontSize: size,

          height: .96,

          fontWeight: FontWeight.w900,

          color: color,

          shadows: const [
            Shadow(color: Color(0xff142b70), offset: Offset(0, 4)),
          ],
        ),
      ),
    ],
  );

  Widget _upgradeCard(bool army) {
    final tier = army ? game.armyUpgrade : game.incomeUpgrade;

    return Material(
      color: Colors.transparent,

      child: InkWell(
        borderRadius: BorderRadius.circular(23),

        onTap: () => _upgrade(army),

        child: Container(
          padding: const EdgeInsets.all(12),

          decoration: _gloss(
            army ? const Color(0xff0879ee) : const Color(0xff7131e8),
          ),

          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,

                children: [
                  Icon(
                    army ? Icons.groups_rounded : Icons.savings_rounded,

                    color: Colors.white,

                    size: 34,
                  ),

                  const SizedBox(width: 8),

                  Flexible(
                    child: Text(
                      '${army ? 'ARMY' : 'INCOME'}\nLv. $tier',

                      textAlign: TextAlign.center,

                      style: const TextStyle(
                        color: Colors.white,

                        fontSize: 18,

                        height: 1.1,

                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              _pill('🪙 ${50 + tier * 40}  +', const Color(0xffffd32b)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuTile(IconData icon, String label, VoidCallback action) =>
      Material(
        color: Colors.transparent,

        child: InkWell(
          onTap: action,

          borderRadius: BorderRadius.circular(17),

          child: Container(
            padding: const EdgeInsets.all(10),

            decoration: _gloss(const Color(0xff1686f5)),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Icon(icon, color: Colors.white, size: label.isEmpty ? 30 : 38),

                if (label.isNotEmpty)
                  Text(
                    label,

                    style: const TextStyle(
                      color: Colors.white,

                      fontSize: 12,

                      fontWeight: FontWeight.w900,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  void _showCollection() => showDialog<void>(
    context: context,

    builder: (context) => AlertDialog(
      title: const Text('RUNNER COLLECTION'),

      content: StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            for (final skin in RunningMasterGame.skinColors.entries)
              ListTile(
                leading: Icon(
                  Icons.person_rounded,

                  color: Color(0xff000000 | skin.value),
                ),

                title: Text(skin.key),

                trailing: skin.key == game.selectedSkin
                    ? const Icon(Icons.check_circle_rounded)
                    : null,

                onTap: () {
                  unawaited(game.selectSkin(skin.key));

                  update(() {});
                },
              ),
          ],
        ),
      ),

      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),

          child: const Text('CLOSE'),
        ),
      ],
    ),
  );

  void _showKingdom() => showDialog<void>(
    context: context,

    builder: (context) => AlertDialog(
      title: const Text('YOUR KINGDOM'),

      content: Column(
        mainAxisSize: MainAxisSize.min,

        children: [
          SizedBox(width: 180, height: 150, child: _castlePreview()),

          Text('${game.level - 1} castles captured'),

          const SizedBox(height: 8),

          Text('Next conquest: Level ${game.level}'),
        ],
      ),

      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),

          child: const Text('CONTINUE'),
        ),
      ],
    ),
  );

  void _showReferral() => showDialog<void>(
    context: context,

    builder: (context) => AlertDialog(
      title: const Text('INVITE FRIENDS'),

      content: const Text(
        'Challenge a friend to beat your level in Running Master.',
      ),

      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(
                text:
                    'I reached level ${game.level} in Running Master. Can you beat it?',
              ),
            );

            if (context.mounted) Navigator.pop(context);
          },

          child: const Text('COPY INVITATION'),
        ),
      ],
    ),
  );

  void _showHelp() => showDialog<void>(
    context: context,

    builder: (context) => AlertDialog(
      backgroundColor: const Color(0xffecf7ff),

      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),

      title: const Text('SETTINGS'),

      content: StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,

          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            DropdownButton<RunnerGraphics>(
              isExpanded: true,

              value: game.graphics,

              items: [
                for (final mode in RunnerGraphics.values)
                  DropdownMenuItem(
                    value: mode,

                    child: Text('Graphics: ${mode.name}'),
                  ),
              ],

              onChanged: (mode) {
                if (mode == null) return;

                unawaited(game.setGraphics(mode));

                update(() {});
              },
            ),

            const SizedBox(height: 12),

            const Text(
              'Drag left and right to steer. Choose gates to grow your army, avoid the spikes, and defeat the guards.',
            ),
          ],
        ),
      ),

      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),

          child: const Text('LET’S RUN'),
        ),
      ],
    ),
  );

  Future<void> _upgrade(bool army) async {
    final ok = await game.buyUpgrade(army: army);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (army ? 'Starting army upgraded!' : 'Coin income upgraded!')
              : 'Not enough coins yet',
        ),

        duration: const Duration(milliseconds: 900),
      ),
    );
  }

  void _exitRun() {
    game.goHome();

    setState(() => showGame = false);
  }

  Widget _runView() => AnimatedBuilder(
    animation: game.ui,

    builder: (context, _) {
      if (game.state == RunnerState.victory ||
          game.state == RunnerState.defeat ||
          game.state == RunnerState.paused) {
        return Stack(
          fit: StackFit.expand,

          children: [
            RepaintBoundary(
              child: RunnerSceneView(game: game, onExit: _exitRun),
            ),

            Container(color: const Color(0x990e2035)),

            SafeArea(
              child: Center(child: SingleChildScrollView(child: _resultCard())),
            ),
          ],
        );
      }

      return Stack(
        fit: StackFit.expand,

        children: [
          RepaintBoundary(
            child: RunnerSceneView(game: game, onExit: _exitRun),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),

              child: Column(
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onLongPress: kDebugMode ? _showCalibration : null,

                        child: _pill('LEVEL ${game.level}', Colors.white),
                      ),

                      const Spacer(),

                      _pill('🪙 ${game.coins}', const Color(0xffffd459)),

                      const SizedBox(width: 8),

                      IconButton.filledTonal(
                        onPressed: game.pauseRun,

                        icon: const Icon(Icons.pause_rounded),

                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(2),

                          decoration: BoxDecoration(
                            color: Colors.white,

                            borderRadius: BorderRadius.circular(10),
                          ),

                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),

                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                begin: 0,

                                end: game.progress,
                              ),

                              duration: const Duration(milliseconds: 100),

                              builder: (context, value, _) =>
                                  LinearProgressIndicator(
                                    value: value,

                                    minHeight: 9,

                                    backgroundColor: const Color(0xff173d86),

                                    color: const Color(0xff81ed0b),
                                  ),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 6),

                      const Icon(
                        Icons.sports_score,

                        color: Colors.white,

                        size: 25,

                        shadows: [
                          Shadow(color: Color(0xff163467), blurRadius: 4),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          if (game.state == RunnerState.ready)
            Positioned(
              left: 0,

              right: 0,

              bottom: 26,

              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,

                      vertical: 11,
                    ),

                    decoration: BoxDecoration(
                      color: const Color(0xcc163958),

                      borderRadius: BorderRadius.circular(30),
                    ),

                    child: const Row(
                      mainAxisSize: MainAxisSize.min,

                      children: [
                        Icon(Icons.swipe_rounded, color: Colors.white),

                        SizedBox(width: 8),

                        Text(
                          'SWIPE TO START',

                          style: TextStyle(
                            color: Colors.white,

                            fontWeight: FontWeight.w800,

                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  void _showCalibration() {
    final wasActive =
        game.state == RunnerState.running || game.state == RunnerState.ready;

    game.pauseRun();

    showModalBottomSheet<void>(
      context: context,

      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          Widget control(
            String label,

            double value,

            double min,

            double max,

            ValueChanged<double> change,
          ) => Row(
            children: [
              SizedBox(width: 120, child: Text(label)),

              Expanded(
                child: Slider(
                  value: value,

                  min: min,

                  max: max,

                  onChanged: (value) => update(() => change(value)),
                ),
              ),
            ],
          );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),

              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Show 3D calibration readout'),

                    value: game.showCalibration,

                    onChanged: (value) =>
                        update(() => game.showCalibration = value),
                  ),

                  control(
                    'Runner size',

                    game.visualScale,

                    .65,

                    1.4,

                    (v) => game.visualScale = v,
                  ),

                  control(
                    'Gate size',

                    game.gateScale,

                    .6,

                    1.3,

                    (v) => game.gateScale = v,
                  ),

                  control(
                    'Crowd spacing',

                    game.spacingScale,

                    .75,

                    1.25,

                    (v) => game.spacingScale = v,
                  ),

                  control(
                    'Camera FOV',

                    game.cameraFov,

                    38,

                    65,

                    (v) => game.cameraFov = v,
                  ),

                  control(
                    'Camera height',

                    game.cameraHeight,

                    3.5,

                    7,

                    (v) => game.cameraHeight = v,
                  ),

                  control(
                    'Shadow',

                    game.shadowOpacity,

                    0,

                    .45,

                    (v) => game.shadowOpacity = v,
                  ),

                  control(
                    'Animation speed',

                    game.animationSpeed,

                    .5,

                    1.5,

                    (v) => game.animationSpeed = v,
                  ),

                  FilledButton(
                    onPressed: () => Navigator.pop(context),

                    child: const Text('Return to game'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (mounted && wasActive) game.resumeRun();
    });
  }

  Widget _castlePreview() => RunnerScenePortrait(game: game, castle: true);

  Widget _resultCard() => Container(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width - 32,
    ),
    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),

    padding: const EdgeInsets.all(24),

    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xffffffff), Color(0xffe2f1ff)],

        begin: Alignment.topCenter,

        end: Alignment.bottomCenter,
      ),

      border: Border.all(color: Colors.white, width: 2),

      borderRadius: BorderRadius.circular(28),

      boxShadow: const [
        BoxShadow(
          color: Color(0x550b2d4c),

          blurRadius: 24,

          offset: Offset(0, 12),
        ),
      ],
    ),

    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,

      children: [
        if (game.state == RunnerState.victory)
          SizedBox(width: 160, height: 125, child: _castlePreview())
        else
          Container(
            width: 68,

            height: 68,

            decoration: _gloss(
              game.state == RunnerState.victory
                  ? const Color(0xffffbf1b)
                  : const Color(0xff1778ed),
            ),

            child: Icon(
              game.state == RunnerState.victory
                  ? Icons.emoji_events_rounded
                  : game.state == RunnerState.paused
                  ? Icons.pause_rounded
                  : Icons.shield_outlined,

              size: 38,

              color: Colors.white,
            ),
          ),

        const SizedBox(height: 16),

        Text(
          textAlign: TextAlign.center,
          game.state == RunnerState.victory
              ? 'CASTLE CAPTURED!'
              : game.state == RunnerState.paused
              ? 'PAUSED'
              : 'ARMY LOST',

          style: const TextStyle(
            color: Color(0xff193958),

            fontSize: 24,

            fontWeight: FontWeight.w900,
          ),
        ),

        const SizedBox(height: 10),

        Text(
          textAlign: TextAlign.center,
          game.state == RunnerState.victory
              ? 'Level ${game.level} complete'
              : '${game.crowdCount} runners remaining',

          style: const TextStyle(color: Color(0xff58728b), fontSize: 16),
        ),

        if (game.state == RunnerState.victory) ...[
          const SizedBox(height: 12),

          _pill('🪙 +${game.lastReward}', const Color(0xffffce2a)),
        ],

        const SizedBox(height: 18),

        if (game.state == RunnerState.paused) ...[
          _BigButton(
            label: 'RESUME',

            icon: Icons.play_arrow_rounded,

            onPressed: () {
              game.resumeRun();
            },
          ),

          const SizedBox(height: 10),

          _BigButton(
            label: 'QUIT RUN',

            icon: Icons.home_rounded,

            onPressed: () {
              game.goHome();

              setState(() => showGame = false);
            },
          ),
        ] else if (game.state == RunnerState.victory) ...[
          _BigButton(
            label: 'NEXT LEVEL',

            icon: Icons.arrow_forward_rounded,

            onPressed: () {
              game.advanceLevel();
            },
          ),
        ] else ...[
          _BigButton(
            label: 'RETRY',

            icon: Icons.refresh_rounded,

            onPressed: () {
              game.startRun();
            },
          ),

          const SizedBox(height: 10),

          _BigButton(
            label: 'HOME',

            icon: Icons.home_rounded,

            onPressed: () {
              game.goHome();

              setState(() => showGame = false);
            },
          ),
        ],
      ],
    ),
  );

  Widget _previewCrowd() => RunnerScenePortrait(game: game);
}

BoxDecoration _gloss(Color color) => BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,

    end: Alignment.bottomCenter,

    colors: [
      Color.lerp(color, Colors.white, .70)!,

      Color.lerp(color, Colors.white, .18)!,

      color,

      Color.lerp(color, Colors.black, .20)!,
    ],
  ),

  borderRadius: BorderRadius.circular(23),

  border: Border.all(color: const Color(0xffe5f6ff), width: 2),

  boxShadow: const [
    BoxShadow(color: Color(0x80302079), offset: Offset(0, 5), blurRadius: 3),

    BoxShadow(color: Color(0x5586eaff), spreadRadius: 1, blurRadius: 4),
  ],
);

Widget _pill(String text, Color color) {
  final isCoin = text.startsWith('🪙');
  final hasPlus = text.endsWith('+');
  final label = isCoin
      ? text.replaceAll('🪙', '').replaceAll('+', '').trim()
      : text;
  return Container(
    padding: EdgeInsets.symmetric(horizontal: isCoin ? 7 : 13, vertical: 7),
    decoration: _gloss(color),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isCoin) ...[
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xffffff9a),
                  Color(0xffffce16),
                  Color(0xffed9100),
                ],
              ),
              border: Border.all(color: const Color(0xfffff6b5), width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xffc18a04),
                  offset: Offset(0, 2),
                  blurRadius: 1,
                ),
              ],
            ),
            child: const Icon(
              Icons.star_rounded,
              size: 16,
              color: Color(0xfffff2a0),
            ),
          ),
          const SizedBox(width: 7),
        ],
        Text(
          label,
          style: const TextStyle(
            color: Color(0xff082d71),
            fontWeight: FontWeight.w900,
            fontSize: 16,
            shadows: [Shadow(color: Color(0x88ffffff), offset: Offset(0, 1))],
          ),
        ),
        if (hasPlus) ...[
          const SizedBox(width: 8),
          Container(
            width: 23,
            height: 23,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xff96fa16), Color(0xff10ac10)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 20),
          ),
        ],
      ],
    ),
  );
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.label,

    required this.icon,

    required this.onPressed,
  });

  final String label;

  final IconData icon;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [
          Color(0xffffffab),
          Color(0xffffed37),
          Color(0xffffd000),
          Color(0xffffab00),
        ],
        stops: [0, .14, .52, 1],

        begin: Alignment.topCenter,

        end: Alignment.bottomCenter,
      ),

      borderRadius: BorderRadius.circular(24),

      border: Border.all(color: const Color(0xfffff4b0), width: 2),

      boxShadow: const [
        BoxShadow(
          color: Color(0xffb87912),

          blurRadius: 0,

          offset: Offset(0, 5),
        ),
      ],
    ),

    child: ElevatedButton.icon(
      onPressed: onPressed,

      icon: Icon(icon, color: Colors.white, size: 28),

      label: Text(
        label,

        style: const TextStyle(
          color: Color(0xff15346b),

          fontWeight: FontWeight.w900,

          fontSize: 20,

          letterSpacing: .5,
        ),
      ),

      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.transparent,

        shadowColor: Colors.transparent,

        minimumSize: const Size(210, 58),

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(21)),
      ),
    ),
  );
}
