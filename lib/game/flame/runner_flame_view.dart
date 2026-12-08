import 'package:flame/game.dart';
import 'package:flutter/foundation.dart' show kProfileMode, debugPrint;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../performance/performance_manager.dart';
import '../running_master_game.dart';
import 'runner_flame_game.dart';
import 'runner_showcase_flame_game.dart';

/// Gameplay view hosting the 2.5D Flame `GameWidget` and steering gesture bridge.
class RunnerFlameView extends StatefulWidget {
  const RunnerFlameView({
    super.key,
    required this.game,
    required this.onExit,
    this.active = true,
  });

  final RunningMasterGame game;
  final VoidCallback onExit;
  final bool active;

  @override
  State<RunnerFlameView> createState() => _RunnerFlameViewState();
}

class _RunnerFlameViewState extends State<RunnerFlameView> {
  late final RunnerFlameGame _flameGame = RunnerFlameGame(logic: widget.game);
  final List<FrameTiming> _profileFrames = <FrameTiming>[];

  @override
  void initState() {
    super.initState();
    _flameGame.paused = !widget.active;
    RunnerPerformanceManager.instance.attach();
    RunnerPerformanceManager.instance.setSamplingActive(widget.active);
    if (kProfileMode) {
      SchedulerBinding.instance.addTimingsCallback(_recordTiming);
    }
  }

  @override
  void didUpdateWidget(covariant RunnerFlameView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _flameGame.paused = !widget.active;
      RunnerPerformanceManager.instance.setSamplingActive(widget.active);
    }
  }

  void _recordTiming(List<FrameTiming> timings) {
    _profileFrames.addAll(timings);
    if (_profileFrames.length < 180) return;
    final raster =
        _profileFrames
            .map((f) => f.rasterDuration.inMicroseconds / 1000)
            .toList()
          ..sort();
    final build =
        _profileFrames
            .map((f) => f.buildDuration.inMicroseconds / 1000)
            .toList()
          ..sort();
    final p95 = (raster.length * .95).floor().clamp(0, raster.length - 1);
    final pacing = RunnerPerformanceManager.instance.targetFrameRate.value
        .round();
    debugPrint(
      'RUNNER_PROFILE theme=${widget.game.themeIndex} quality=${widget.game.graphics.name} phase=${widget.game.opponent == null ? "run" : "combat"} frames=${raster.length} batches=${_flameGame.lastBatchFlushCount} build_p95_ms=${build[p95].toStringAsFixed(2)} raster_p95_ms=${raster[p95].toStringAsFixed(2)} fps_cap=$pacing',
    );
    _profileFrames.clear();
  }

  @override
  void dispose() {
    RunnerPerformanceManager.instance.setSamplingActive(false);
    if (kProfileMode) {
      SchedulerBinding.instance.removeTimingsCallback(_recordTiming);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) =>
            widget.game.steer(details.delta.dx, constraints.maxWidth),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GameWidget<RunnerFlameGame>(
              game: _flameGame,
              // Transparent while loading: the painted world backdrop behind
              // the scene shows until the first frame is ready.
              loadingBuilder: (_) => const SizedBox.shrink(),
              errorBuilder: (_, _) => Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Unable to start the 2.5D Flame renderer'),
                        TextButton(
                          onPressed: widget.onExit,
                          child: const Text('Back to home'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.game.showCalibration)
              Positioned(
                left: 12,
                top: 112,
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: widget.game.progressListenable,
                    builder: (_, _) => ColoredBox(
                      color: const Color(0x88000000),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          '${widget.game.frameRate.round()} FPS · ${_flameGame.renderedCount}/${widget.game.crowdCount} runners\n'
                          'X ${widget.game.crowdX.toStringAsFixed(1)} · Z -${widget.game.distance.toStringAsFixed(1)} · ${widget.game.state.name}',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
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

/// Real-time Flame sprite showcase used by the Home pedestal and Kingdom modal.
class RunnerSpritePortrait extends StatefulWidget {
  const RunnerSpritePortrait({
    super.key,
    required this.game,
    this.castle = false,
    this.active = true,
  });

  final bool castle;
  final bool active;
  final RunningMasterGame game;

  @override
  State<RunnerSpritePortrait> createState() => _RunnerSpritePortraitState();
}

class _RunnerSpritePortraitState extends State<RunnerSpritePortrait> {
  late final FlameGame _showcaseGame = widget.castle
      ? RunnerCastleShowcaseGame(logic: widget.game)
      : RunnerHeroShowcaseGame(logic: widget.game);

  @override
  void initState() {
    super.initState();
    _showcaseGame.paused = !widget.active;
  }

  @override
  void didUpdateWidget(covariant RunnerSpritePortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _showcaseGame.paused = !widget.active;
    }
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: GameWidget<FlameGame>(
      game: _showcaseGame,
      backgroundBuilder: (_) => const SizedBox.expand(),
      loadingBuilder: (_) => const SizedBox.expand(),
      errorBuilder: (_, _) => const SizedBox.expand(),
    ),
  );
}
