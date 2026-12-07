import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game/audio/runner_audio_service.dart';
import 'game/flame/runner_flame_view.dart';
import 'game/performance/performance_manager.dart';
import 'game/runner_art.dart';
import 'game/running_master_game.dart';
import 'game/ui/game_widgets.dart';
import 'game/world_theme.dart';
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
  final RunnerPerformanceManager _perf = RunnerPerformanceManager.instance;
  final ValueNotifier<bool> _homeActive = ValueNotifier<bool>(true);
  int _openDialogs = 0;

  void _gameListener() {
    if (mounted && !showGame) setState(() {});
  }

  bool showGame = false;

  /// Home backdrop: the generated skyline of the next level's world.
  static String _homeBackdropAsset(WorldTheme world) =>
      '${RunnerArt.root}worlds/${world.id}/backdrop.jpg';

  void _syncHomeActive() {
    final next = !showGame && _openDialogs == 0 && _perf.appForeground.value;
    if (_homeActive.value != next) {
      _homeActive.value = next;
    }
  }

  Future<void> _openHomeDialog(Future<void> Function() show) async {
    _openDialogs++;
    _syncHomeActive();
    try {
      await show();
    } finally {
      _openDialogs = (_openDialogs - 1).clamp(0, 64);
      if (mounted) _syncHomeActive();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _perf.attach();
    _perf.appForeground.addListener(_syncHomeActive);
    game.ui.addListener(_gameListener);
    // Load progress, then decode and upload this level's world (and the
    // next) while the player is still on the home screen.
    unawaited(
      game.loadProgress().then((_) {
        unawaited(game.art.loadWorld(game.worldIndex));
        unawaited(game.art.loadWorld(game.worldIndex + 1));
      }),
    );
    unawaited(game.art.ready);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(RunnerAudioService.instance.init());
      unawaited(
        precacheImage(
          AssetImage(_homeBackdropAsset(WorldTheme.forLevel(game.level))),
          context,
        ),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _perf.onAppLifecycleChanged(resumed);
    RunnerAudioService.instance.setAppActive(resumed);
    if (!resumed) {
      game.pauseRun();
    }
    _syncHomeActive();
  }

  @override
  void didHaveMemoryPressure() {
    _perf.handleMemoryPressure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _perf.appForeground.removeListener(_syncHomeActive);
    _perf.detach();
    game.ui.removeListener(_gameListener);
    _homeActive.dispose();
    game.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldTheme.forLevel(game.level);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!showGame) ...[
            Image(
              image: AssetImage(_homeBackdropAsset(world)),
              fit: BoxFit.cover,
              alignment: const Alignment(0, .35),
              gaplessPlayback: true,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x180a1c52),
                    Color(0x00133775),
                    Color(0x5512235c),
                    Color(0xbb141d54),
                  ],
                  stops: [0, .34, .68, 1],
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _homeActive,
                    builder: (context, active, _) =>
                        RunnerSpritePortrait(game: game, active: active),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _homeActive,
              builder: (context, active, child) =>
                  TickerMode(enabled: active, child: child!),
              child: _homeView(),
            ),
          ] else
            _runView(),
        ],
      ),
    );
  }

  Widget _homeView() => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final armyCost = 50 + game.armyUpgrade * 40;
        final incomeCost = 50 + game.incomeUpgrade * 40;
        final media = MediaQuery.of(context);
        final clampedScale = media.textScaler.scale(1.0).clamp(1.0, 1.15);

        final h = constraints.maxHeight;
        final w = constraints.maxWidth;
        final compact = h < 690;
        final tiny = h < 590;
        final narrow = w < 360;

        final logoScale = ((h - 260) / 480).clamp(.60, 1.04);
        final hPad = narrow ? 12.0 : 18.0;
        final gapH = narrow ? 8.0 : 12.0;
        final topPad = tiny ? 4.0 : (compact ? 7.0 : 10.0);
        final bottomPad = tiny ? 8.0 : (compact ? 11.0 : 16.0);
        final playHeight = tiny ? 48.0 : (compact ? 54.0 : 64.0);
        final playFont = tiny ? 17.5 : (compact ? 19.0 : 21.0);
        final actionHeight = tiny ? 50.0 : (compact ? 58.0 : 72.0);
        final actionFont = tiny ? 10.0 : (compact ? 10.5 : 11.5);

        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(clampedScale)),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SizedBox(
                height: h,
                width: double.infinity,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, bottomPad),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          GameActionTile(
                            icon: Icons.settings_rounded,
                            label: '',
                            compact: true,
                            height: compact ? 42 : 46,
                            onTap: _showHelp,
                          ),
                          const Spacer(),
                          GameCoinPill(
                            amount: game.coins,
                            height: compact ? 38 : null,
                            fontSize: compact ? 15.5 : 17,
                            iconSize: compact ? 22 : 26,
                          ),
                        ],
                      ),
                      SizedBox(height: tiny ? 2 : 6),
                      GameBrandLogo(scale: logoScale),
                      SizedBox(height: tiny ? 4 : (compact ? 6 : 10)),
                      GameWorldLevelBadge(
                        world: WorldTheme.forLevel(game.level),
                        next: tiny ? null : WorldTheme.forLevel(game.level + 1),
                        level: game.level,
                        compact: compact,
                      ),
                      const Expanded(child: SizedBox.expand()),
                      SizedBox(
                        width: double.infinity,
                        child: GameBigButton(
                          label: 'PLAY LEVEL ${game.level}',
                          icon: Icons.play_arrow_rounded,
                          height: playHeight,
                          fontSize: playFont,
                          onPressed: () async {
                            await game.loadProgress();
                            if (!mounted) return;
                            setState(() => showGame = true);
                            _syncHomeActive();
                            game.startRun(autoStart: true);
                          },
                        ),
                      ),
                      SizedBox(height: tiny ? 8 : (compact ? 10 : 14)),
                      Row(
                        children: [
                          Expanded(
                            child: GameUpgradeCard(
                              army: true,
                              tier: game.armyUpgrade,
                              cost: armyCost,
                              affordable: game.coins >= armyCost,
                              compact: compact,
                              onTap: () => _upgrade(true),
                            ),
                          ),
                          SizedBox(width: gapH),
                          Expanded(
                            child: GameUpgradeCard(
                              army: false,
                              tier: game.incomeUpgrade,
                              cost: incomeCost,
                              affordable: game.coins >= incomeCost,
                              compact: compact,
                              onTap: () => _upgrade(false),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: tiny ? 7 : (compact ? 9 : 12)),
                      Row(
                        children: [
                          Expanded(
                            child: GameActionTile(
                              icon: Icons.workspace_premium_rounded,
                              label: 'SKINS',
                              height: actionHeight,
                              fontSize: actionFont,
                              onTap: _showCollection,
                            ),
                          ),
                          SizedBox(width: gapH),
                          Expanded(
                            child: GameActionTile(
                              icon: Icons.castle_rounded,
                              label: 'KINGDOM',
                              height: actionHeight,
                              fontSize: actionFont,
                              onTap: _showKingdom,
                            ),
                          ),
                          SizedBox(width: gapH),
                          Expanded(
                            child: GameActionTile(
                              icon: Icons.groups_rounded,
                              label: 'REFERRAL',
                              height: actionHeight,
                              fontSize: actionFont,
                              onTap: _showReferral,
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
        );
      },
    ),
  );

  void _showCollection() => _openHomeDialog(
    () => showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: GameModalCard(
          title: 'RUNNER SKINS',
          subtitle: 'Choose your squad color',
          icon: Icons.workspace_premium_rounded,
          accentColor: GamePalette.royalBlue,
          child: StatefulBuilder(
            builder: (context, update) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final skin in RunningMasterGame.skinColors.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          unawaited(game.selectSkin(skin.key));
                          update(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: skin.key == game.selectedSkin
                                ? const Color(0xffdcebff)
                                : const Color(0xfff5f8ff),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: skin.key == game.selectedSkin
                                  ? GamePalette.royalBlue
                                  : const Color(0xffd6e3ff),
                              width: 2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xff000000 | skin.value),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x33081a4a),
                                      blurRadius: 4,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                skin.key,
                                style: const TextStyle(
                                  color: GamePalette.navyText,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Spacer(),
                              if (skin.key == game.selectedSkin)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: GamePalette.royalBlue,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                GameBigButton(
                  label: 'DONE',
                  icon: Icons.check_rounded,
                  variant: GameButtonVariant.blue,
                  height: 52,
                  fontSize: 17,
                  shimmer: false,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  void _showKingdom() => _openHomeDialog(
    () => showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: GameModalCard(
          title: 'YOUR KINGDOM',
          subtitle: '${game.level - 1} castles captured',
          icon: Icons.castle_rounded,
          accentColor: GamePalette.royalPurple,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 165,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xff13245c), Color(0xff2c458c)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xffc9dcff), width: 2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: _castlePreview(),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Next conquest: Level ${game.level}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: GamePalette.navyText,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              GameBigButton(
                label: 'CONTINUE',
                icon: Icons.arrow_forward_rounded,
                height: 52,
                fontSize: 17,
                shimmer: false,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void _showReferral() => _openHomeDialog(
    () => showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: GameModalCard(
          title: 'INVITE FRIENDS',
          subtitle: 'Challenge a friend to beat your level in Running Master.',
          icon: Icons.groups_rounded,
          accentColor: GamePalette.royalBlue,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GameBigButton(
                label: 'COPY INVITATION',
                icon: Icons.copy_rounded,
                height: 54,
                fontSize: 17,
                shimmer: false,
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text:
                          'I reached level ${game.level} in Running Master. Can you beat it?',
                    ),
                  );
                  if (context.mounted) Navigator.pop(context);
                },
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'CLOSE',
                  style: TextStyle(
                    color: GamePalette.navyText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void _showHelp() => _openHomeDialog(
    () => showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: GameModalCard(
          title: 'SETTINGS',
          icon: Icons.settings_rounded,
          accentColor: GamePalette.royalBlue,
          child: StatefulBuilder(
            builder: (context, update) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xfff4f8ff),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xffcfe0ff),
                      width: 1.5,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<RunnerGraphics>(
                      isExpanded: true,
                      value: game.graphics,
                      items: [
                        for (final mode in RunnerGraphics.values)
                          DropdownMenuItem(
                            value: mode,
                            child: Text(
                              'Graphics: ${mode.name.toUpperCase()}',
                              style: const TextStyle(
                                color: GamePalette.navyText,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (mode) {
                        if (mode == null) return;
                        unawaited(game.setGraphics(mode));
                        update(() {});
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<bool>(
                  valueListenable:
                      RunnerAudioService.instance.soundEnabledListenable,
                  builder: (context, enabled, _) => Material(
                    color: const Color(0xfff4f8ff),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(
                        color: Color(0xffcfe0ff),
                        width: 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      title: const Text(
                        'Sound Effects (Pop & Coins)',
                        style: TextStyle(
                          color: GamePalette.navyText,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      value: enabled,
                      onChanged: (value) {
                        unawaited(
                          RunnerAudioService.instance.setSoundEnabled(value),
                        );
                        if (value) RunnerAudioService.instance.playButton();
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Drag left and right to steer. Choose math gates to grow your army, swarm & pop patrol squads, and conquer the castle.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xff4a6494),
                    fontSize: 14.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                GameBigButton(
                  label: 'LET’S RUN',
                  icon: Icons.play_arrow_rounded,
                  height: 54,
                  fontSize: 18,
                  shimmer: false,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _upgrade(bool army) async {
    final ok = await game.buyUpgrade(army: army);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: ok ? GamePalette.navyText : const Color(0xffb42346),
        content: Text(
          ok
              ? (army ? 'Starting army upgraded!' : 'Coin income upgraded!')
              : 'Not enough coins yet',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        duration: const Duration(milliseconds: 900),
      ),
    );
  }

  void _exitRun() {
    game.goHome();
    setState(() => showGame = false);
    _syncHomeActive();
  }

  Widget _runView() => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: ValueListenableBuilder<bool>(
          valueListenable: _perf.appForeground,
          builder: (context, foreground, _) =>
              ValueListenableBuilder<RunnerState>(
                valueListenable: game.stateListenable,
                builder: (context, state, _) {
                  final sceneActive =
                      foreground &&
                      state != RunnerState.paused &&
                      state != RunnerState.defeat &&
                      state != RunnerState.victory;
                  return RunnerFlameView(
                    game: game,
                    onExit: _exitRun,
                    active: sceneActive,
                  );
                },
              ),
        ),
      ),
      ValueListenableBuilder<RunnerState>(
        valueListenable: game.stateListenable,
        builder: (context, state, _) {
          final isModal =
              state == RunnerState.victory ||
              state == RunnerState.defeat ||
              state == RunnerState.paused;
          if (isModal) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.topCenter,
            child: ValueListenableBuilder<int>(
              valueListenable: game.levelListenable,
              // Progress is listened to inside the HUD by the track alone,
              // so per-frame ticks don't rebuild the level/coin/pause row.
              builder: (context, level, _) => ValueListenableBuilder<int>(
                valueListenable: game.coinsListenable,
                builder: (context, coins, _) => GameProgressHud(
                  level: level,
                  coins: coins,
                  progress: game.progressListenable,
                  onPause: game.pauseRun,
                  onLevelLongPress: kDebugMode ? _showCalibration : null,
                ),
              ),
            ),
          );
        },
      ),
      ValueListenableBuilder<RunnerState>(
        valueListenable: game.stateListenable,
        builder: (context, state, _) {
          if (state == RunnerState.ready) {
            return Positioned(
              left: 0,
              right: 0,
              bottom: 30,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    decoration: glossyBoxDecoration(
                      WorldTheme.forLevel(game.level).accent,
                      radius: 28,
                      elevation: 4,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.swipe_rounded, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'SWIPE TO STEER',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
          if (state == RunnerState.victory) {
            return ValueListenableBuilder<bool>(
              valueListenable: _perf.appForeground,
              builder: (context, foreground, child) =>
                  TickerMode(enabled: foreground, child: child!),
              child: GameVictoryPopup(
                level: game.level,
                reward: game.lastReward,
                onNextLevel: game.advanceLevel,
                onHome: _exitRun,
              ),
            );
          }
          if (state == RunnerState.paused) {
            return Container(
              color: const Color(0x880b153c),
              child: GameModalCard(
                title: 'PAUSED',
                subtitle: '${game.crowdCount} runners in squad',
                icon: Icons.pause_rounded,
                accentColor: GamePalette.royalBlue,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GameBigButton(
                      label: 'RESUME',
                      icon: Icons.play_arrow_rounded,
                      height: 56,
                      onPressed: game.resumeRun,
                    ),
                    const SizedBox(height: 12),
                    GameBigButton(
                      label: 'HOME',
                      icon: Icons.home_rounded,
                      variant: GameButtonVariant.blue,
                      height: 52,
                      fontSize: 17,
                      shimmer: false,
                      onPressed: _exitRun,
                    ),
                  ],
                ),
              ),
            );
          }
          if (state == RunnerState.defeat) {
            return Container(
              color: const Color(0x880b153c),
              child: GameModalCard(
                title: 'ARMY LOST',
                subtitle: 'Build a bigger squad and try again!',
                icon: Icons.shield_outlined,
                accentColor: const Color(0xffe63a5c),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GameBigButton(
                      label: 'RETRY LEVEL',
                      icon: Icons.refresh_rounded,
                      height: 56,
                      onPressed: () => game.startRun(),
                    ),
                    const SizedBox(height: 12),
                    GameBigButton(
                      label: 'HOME',
                      icon: Icons.home_rounded,
                      variant: GameButtonVariant.blue,
                      height: 52,
                      fontSize: 17,
                      shimmer: false,
                      onPressed: _exitRun,
                    ),
                  ],
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    ],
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

  Widget _castlePreview() => RunnerSpritePortrait(game: game, castle: true);
}
