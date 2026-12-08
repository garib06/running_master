import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game/audio/runner_audio_service.dart';
import 'game/flame/runner_flame_view.dart';
import 'game/levels/level_definition.dart';
import 'game/performance/performance_manager.dart';
import 'game/runner_art.dart';
import 'game/running_master_game.dart';
import 'game/ui/game_widgets.dart';
import 'game/ui/pastel_widgets.dart';
import 'game/ui/result_popups.dart';
import 'game/ui/store_screen.dart';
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
    title: 'Run & Raid',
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
  String? _pid;
  bool _victoryAdPending = false;

  void _gameListener() {
    if (mounted && !showGame) setState(() {});
  }

  bool showGame = false;

  /// True once progress is loaded and the live level scene can be shown.
  bool _sceneReady = false;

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
    unawaited(_loadPid());
    // Load progress, then decode and upload this level's world (and the
    // next) while the player is still on the home screen.
    unawaited(
      game.loadProgress().then((_) {
        unawaited(game.art.loadWorld(game.worldIndex));
        unawaited(game.art.loadWorld(game.worldIndex + 1));
        if (mounted) _prepareHomeScene();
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
          // Painted backdrop until the live scene is up.
          Image(
            image: AssetImage(_homeBackdropAsset(world)),
            fit: BoxFit.cover,
            alignment: const Alignment(0, .35),
            gaplessPlayback: true,
          ),
          // One live scene for Home and gameplay: Home shows this level's
          // start (road, props, crowd waiting) and tapping it begins the run.
          if (_sceneReady) _scene(),
          if (!showGame)
            ValueListenableBuilder<bool>(
              valueListenable: _homeActive,
              builder: (context, active, child) =>
                  TickerMode(enabled: active, child: child!),
              child: _homeView(),
            )
          else
            _runOverlays(),
        ],
      ),
    );
  }

  /// Puts this level's start on screen behind Home: crowd waiting at the line.
  void _prepareHomeScene() {
    if (showGame) return;
    if (game.state != RunnerState.ready) game.startRun();
    if (!_sceneReady && mounted) setState(() => _sceneReady = true);
  }

  void _startFromHome() {
    if (showGame) return;
    setState(() {
      showGame = true;
      _sceneReady = true;
    });
    _syncHomeActive();
    if (game.state == RunnerState.ready) {
      game.beginRun();
    } else {
      game.startRun(autoStart: true);
    }
  }

  Widget _homeView() => Stack(
    fit: StackFit.expand,
    children: [
      // Tap or swipe anywhere on the scene to start the level.
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _startFromHome,
        onHorizontalDragStart: (_) => _startFromHome(),
        child: const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x611d1a4f),
                  Color(0x001d1a4f),
                  Color(0x001d1a4f),
                  Color(0x4d1d1a4f),
                ],
                stops: [0, .3, .7, 1],
              ),
            ),
          ),
        ),
      ),
      SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final media = MediaQuery.of(context);
            final clampedScale = media.textScaler.scale(1.0).clamp(1.0, 1.15);
            final h = constraints.maxHeight;
            final w = constraints.maxWidth;
            final compact = h < 690;
            final tiny = h < 590;
            final narrow = w < 360;
            final world = WorldTheme.forLevel(game.level);
            final hPad = narrow ? 12.0 : 18.0;
            final square = compact ? 40.0 : 46.0;

            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(clampedScale)),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      tiny ? 6 : 10,
                      hPad,
                      tiny ? 12 : 24,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            PastelSquareButton(
                              key: const ValueKey('home-settings'),
                              icon: Icons.settings_rounded,
                              size: square,
                              onTap: _showHelp,
                            ),
                            const SizedBox(width: 10),
                            PastelSquareButton(
                              key: const ValueKey('home-store'),
                              icon: Icons.storefront_rounded,
                              variant: PastelVariant.pink,
                              size: square,
                              onTap: _showCollection,
                            ),
                            const Spacer(),
                            PastelCoinPill(
                              amount: game.coins,
                              height: compact ? 34 : 38,
                              onPlus: _showCollection,
                            ),
                          ],
                        ),
                        if (_pid case final pid?)
                          Text(
                            'Connected to $pid',
                            key: const ValueKey('home-connected-pid'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              shadows: [
                                Shadow(color: Colors.black87, blurRadius: 4),
                              ],
                            ),
                          ),
                        SizedBox(height: tiny ? 2 : 6),
                        IgnorePointer(
                          child: GameBrandLogo(
                            scale: ((h - 300) / 620).clamp(.5, .8),
                          ),
                        ),
                        SizedBox(height: tiny ? 2 : 4),
                        IgnorePointer(
                          child: FractionallySizedBox(
                            widthFactor: narrow ? .96 : .86,
                            child: PastelRibbon(
                              key: const ValueKey('home-level'),
                              text:
                                  '${world.name.toUpperCase()}  ·  LEVEL ${game.level}',
                              fontSize: compact ? 13 : 15,
                            ),
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          key: const ValueKey('home-play'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _startFromHome,
                          child: PastelTapHint(
                            label: 'TAP TO START',
                            size: tiny ? 50 : (compact ? 56 : 64),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );

  void _showCollection({int tab = 0}) => _openHomeDialog(
    () => Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, _, _) =>
            StoreScreen(game: game, initialTab: tab),
        transitionsBuilder: (context, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    ),
  );

  /// Sound and Vibration switches (Settings and the Pause screen).
  Widget _audioToggles(String prefix) => PastelInset(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    child: Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: RunnerAudioService.instance.soundEnabledListenable,
          builder: (context, enabled, _) => PastelRow(
            icon: Icons.graphic_eq_rounded,
            label: 'Sound',
            trailing: PastelToggle(
              key: ValueKey('$prefix-sound'),
              value: enabled,
              onChanged: (value) {
                unawaited(RunnerAudioService.instance.setSoundEnabled(value));
                if (value) {
                  RunnerAudioService.instance.playButton();
                }
              },
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable:
              RunnerAudioService.instance.vibrationEnabledListenable,
          builder: (context, enabled, _) => PastelRow(
            icon: Icons.vibration_rounded,
            label: 'Vibration',
            trailing: PastelToggle(
              key: ValueKey('$prefix-vibration'),
              value: enabled,
              onChanged: (value) {
                unawaited(
                  RunnerAudioService.instance.setVibrationEnabled(value),
                );
                if (value) unawaited(HapticFeedback.lightImpact());
              },
            ),
          ),
        ),
      ],
    ),
  );

  void _showHelp() => _openHomeDialog(
    () => showPastelDialog<void>(
      context,
      (context) => StatefulBuilder(
        builder: (context, update) => PastelPanel(
          title: 'Settings',
          onClose: () => Navigator.pop(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _audioToggles('settings'),
              const SizedBox(height: 12),
              PastelInset(
                child: Column(
                  children: [
                    const Text(
                      'Graphics',
                      style: TextStyle(
                        color: Pastel.navySoft,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PastelChoice<RunnerGraphics>(
                      values: RunnerGraphics.values,
                      value: game.graphics,
                      label: (m) => switch (m) {
                        RunnerGraphics.automatic => 'Auto',
                        RunnerGraphics.low => 'Low',
                        RunnerGraphics.medium => 'Mid',
                        RunnerGraphics.high => 'High',
                      },
                      onChanged: (mode) {
                        unawaited(game.setGraphics(mode));
                        update(() {});
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Swipe to steer the leader. Pick the best gates to grow your '
                'crowd, beat every squad and capture the castle!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Pastel.navySoft,
                  fontSize: 13.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              // Required by the CC-BY 4.0 licence of the castle cheer.
              const FittedBox(
                key: ValueKey('settings-credits'),
                fit: BoxFit.scaleDown,
                child: Text(
                  'Crowd cheer: Gregor Quendel (CC-BY 4.0)',
                  maxLines: 1,
                  style: TextStyle(
                    color: Pastel.navySoft,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void _exitRun() {
    game.goHome();
    setState(() => showGame = false);
    _syncHomeActive();
    _prepareHomeScene();
  }

  Future<void> _loadPid() async {
    final stored = await PlayReferralService.getRealPIDFromStoredReferrer();
    if (mounted && _pid != stored) setState(() => _pid = stored);
    await _fetchInstallReferrerSafely();
    final refreshed = await PlayReferralService.getRealPIDFromStoredReferrer();
    if (mounted && _pid != refreshed) setState(() => _pid = refreshed);
  }

  Future<void> _playVictoryAd({required bool doubleCoins}) async {
    if (_victoryAdPending || game.state != RunnerState.victory) return;
    final run = game.runSerial;
    bool isCurrentVictory() =>
        mounted && game.runSerial == run && game.state == RunnerState.victory;
    setState(() => _victoryAdPending = true);
    final elapsed = Stopwatch()..start();
    try {
      final ads = TopOnAdsService.instance;
      final result = doubleCoins
          ? await ads.showRewarded()
          : await ads.showInterstitial();
      if (!isCurrentVictory() || result == VictoryAdResult.dismissed) return;
      if (result == VictoryAdResult.unavailable) {
        final remaining = TopOnAdsService.availabilityTimeout - elapsed.elapsed;
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
        if (!mounted || !isCurrentVictory()) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No ads available')));
      }
      await game.advanceLevel(
        doubleReward: doubleCoins && result == VictoryAdResult.completed,
      );
    } finally {
      if (mounted) setState(() => _victoryAdPending = false);
    }
  }

  /// The live Flame scene. On Home it only animates (input goes to the Home
  /// overlay); in a run it takes steering and pauses behind modals.
  Widget _scene() => RepaintBoundary(
    child: ValueListenableBuilder<bool>(
      valueListenable: _homeActive,
      builder: (context, homeActive, _) => ValueListenableBuilder<bool>(
        valueListenable: _perf.appForeground,
        builder: (context, foreground, _) =>
            ValueListenableBuilder<RunnerState>(
              valueListenable: game.stateListenable,
              builder: (context, state, _) {
                final sceneActive = showGame
                    ? foreground &&
                          state != RunnerState.paused &&
                          state != RunnerState.defeat &&
                          state != RunnerState.victory
                    : homeActive;
                return IgnorePointer(
                  ignoring: !showGame,
                  child: RunnerFlameView(
                    game: game,
                    onExit: _exitRun,
                    active: sceneActive,
                  ),
                );
              },
            ),
      ),
    ),
  );

  Widget _runOverlays() => Stack(
    fit: StackFit.expand,
    children: [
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
              child: GameResultPopup.win(
                key: const ValueKey('victory-popup'),
                level: game.level,
                worldName: WorldTheme.forLevel(game.level).name,
                reward: game.lastReward,
                survivors: game.crowdCount,
                stars: GameResultPopup.starsFor(
                  survivors: game.crowdCount,
                  guardian: game.definition.events
                      .where((e) => e.kind == LevelEventKind.boss)
                      .fold(0, (v, e) => e.value),
                ),
                nextShowsAd: _pid != null,
                adPending: _victoryAdPending,
                onNext: _pid == null
                    ? game.advanceLevel
                    : () => _playVictoryAd(doubleCoins: false),
                onDoubleCoins: _pid == null
                    ? () => _playVictoryAd(doubleCoins: true)
                    : null,
                onHome: _exitRun,
              ),
            );
          }
          if (state == RunnerState.paused) {
            return _runModal(
              title: 'Paused',
              subtitle: '${game.crowdCount} runners in your crowd',
              primary: ('Resume', Icons.play_arrow_rounded, game.resumeRun),
              onHome: _exitRun,
            );
          }
          if (state == RunnerState.defeat) {
            return GameResultPopup.lose(
              key: const ValueKey('defeat-popup'),
              level: game.level,
              worldName: WorldTheme.forLevel(game.level).name,
              progress: game.progress,
              tip: GameResultPopup
                  .tips[game.level % GameResultPopup.tips.length],
              onRetry: game.startRun,
              onUpgrade: () => _showCollection(tab: 1),
              onHome: _exitRun,
            );
          }
          return const SizedBox.shrink();
        },
      ),
    ],
  );

  /// Pause screen in the Settings card style: sound switches, then Resume
  /// and Home.
  Widget _runModal({
    required String title,
    required String subtitle,
    required (String, IconData, VoidCallback) primary,
    required VoidCallback onHome,
  }) => ColoredBox(
    color: const Color(0x991d1a4f),
    child: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PastelPanel(
                    title: title,
                    subtitle: subtitle,
                    maxWidth: 320,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _audioToggles('pause'),
                        const SizedBox(height: 16),
                        PastelPillButton(
                          key: const ValueKey('run-primary'),
                          label: primary.$1,
                          icon: primary.$2,
                          height: 58,
                          fontSize: 22,
                          onPressed: primary.$3,
                        ),
                        const SizedBox(height: 12),
                        PastelPillButton(
                          key: const ValueKey('run-home'),
                          label: 'Home',
                          icon: Icons.home_rounded,
                          variant: PastelVariant.teal,
                          height: 50,
                          fontSize: 18,
                          onPressed: onHome,
                        ),
                      ],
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
}
