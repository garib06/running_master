import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kProfileMode, debugPrint;
import 'package:flutter/scheduler.dart';

import 'package:flutter_scene/scene.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../running_master_game.dart';
import 'runner_world.dart';
import 'world_backdrop.dart';

class RunnerSceneView extends StatefulWidget {
  const RunnerSceneView({super.key, required this.game, required this.onExit});
  final RunningMasterGame game;
  final VoidCallback onExit;

  @override
  State<RunnerSceneView> createState() => _RunnerSceneViewState();
}

class _RunnerSceneViewState extends State<RunnerSceneView> {
  late final Future<void> _ready = _load();
  final _frames = ValueNotifier(0);
  RunnerWorld? _world;

  final _profileFrames = <FrameTiming>[];
  @override
  void initState() {
    super.initState();
    if (kProfileMode) {
      SchedulerBinding.instance.addTimingsCallback(_recordTiming);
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
    debugPrint(
      'RUNNER_PROFILE theme=${widget.game.themeIndex} quality=${widget.game.graphics.name} phase=${widget.game.opponent == null ? "run" : "combat"} frames=${raster.length} build_p95_ms=${build[p95].toStringAsFixed(2)} raster_p95_ms=${raster[p95].toStringAsFixed(2)}',
    );
    _profileFrames.clear();
  }

  Future<void> _load() async {
    await Scene.initializeStaticResources();
    if (mounted) _world = RunnerWorld(widget.game);
  }

  @override
  void dispose() {
    if (kProfileMode) {
      SchedulerBinding.instance.removeTimingsCallback(_recordTiming);
    }
    _world?.dispose();
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) =>
          widget.game.steer(details.delta.dx, constraints.maxWidth),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: WorldBackdrop(widget.game.themeIndex)),
          ),
          FutureBuilder<void>(
            future: _ready,
            builder: (context, snapshot) {
              final world = _world;
              if (snapshot.hasError) return _error();
              if (world == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return ClipRect(
                child: RepaintBoundary(
                  child: SceneView(
                    world.scene,
                    camera: world.camera,
                    pixelRatio: math.min(
                      widget.game.graphics == RunnerGraphics.high ? 1.5 : 1.0,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                    maxFrameRate: 60,
                    onTick: (_, dt) {
                      widget.game.update(dt);
                      world.synchronize(dt.clamp(0, .05));
                      _frames.value++;
                    },
                    errorBuilder: (context, error, retry) => _error(),
                  ),
                ),
              );
            },
          ),
          IgnorePointer(
            child: CustomPaint(painter: _WorldLabels(() => _world, _frames)),
          ),
        ],
      ),
    ),
  );

  Widget _error() => Center(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Unable to start the 3D renderer'),
            TextButton(
              onPressed: widget.onExit,
              child: const Text('Back to home'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _WorldLabels extends CustomPainter {
  _WorldLabels(this.currentWorld, this.frames) : super(repaint: frames);
  final RunnerWorld? Function() currentWorld;
  final Listenable frames;

  @override
  void paint(Canvas canvas, Size size) {
    final world = currentWorld();
    if (world == null || size.isEmpty) return;
    for (final label in world.labels) {
      final point = world.camera.worldToScreen(label.position, size);
      if (point == null || !(Offset.zero & size).contains(point)) continue;
      final top = world.camera.worldToScreen(
        label.position + vm.Vector3(0, .90, 0),
        size,
      );
      if (top == null) continue;
      final scale = (point.dy - top.dy).abs();
      if (scale < 5) continue;
      final fontSize = label.badge
          ? (scale * .62).clamp(12.0, 28.0) * (1 + label.pulse * .36)
          : (scale * 1.4).clamp(9.0, 47.0);
      final text = TextPainter(
        text: TextSpan(
          text: label.text,
          style: TextStyle(
            fontFamily: label.text.startsWith('÷') ? 'Roboto' : 'Fredoka',
            fontSize: fontSize,
            color: Colors.white,
            fontWeight: FontWeight.w900,
            shadows: const [
              Shadow(
                offset: Offset(0, 2),
                blurRadius: 4,
                color: Colors.black54,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (label.badge) {
        final fill = label.enemy
            ? const Color(0xffed414a)
            : label.text.startsWith('+')
            ? const Color(0xff20b957)
            : label.text.startsWith('×')
            ? const Color(0xff078bdf)
            : const Color(0xff137fed);
        final rect = Rect.fromCenter(
          center: point,
          width: text.width + 19,
          height: text.height + 7,
        );
        final bubble = RRect.fromRectAndRadius(
          rect,
          Radius.circular(rect.height * .5),
        );
        final pointer = Path()
          ..moveTo(point.dx - 5, rect.bottom - 1)
          ..lineTo(point.dx, rect.bottom + 7)
          ..lineTo(point.dx + 5, rect.bottom - 1)
          ..close();
        canvas.drawRRect(bubble.inflate(1.5), Paint()..color = Colors.white);
        canvas.drawRRect(bubble, Paint()..color = fill);
        canvas.drawPath(pointer, Paint()..color = fill);
      }
      text.paint(canvas, point - Offset(text.width / 2, text.height / 2));
      text.dispose();
    }
    if (world.game.showCalibration) {
      final game = world.game;
      final readout = TextPainter(
        text: TextSpan(
          text:
              '${game.frameRate.round()} FPS · ${world.renderedCount}/${game.crowdCount} runners\n'
              'X ${game.crowdX.toStringAsFixed(1)} · Z -${game.distance.toStringAsFixed(1)} · ${game.state.name}',
          style: const TextStyle(
            color: Colors.white,
            backgroundColor: Colors.black54,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      readout.paint(canvas, const Offset(12, 112));
      readout.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _WorldLabels oldDelegate) =>
      frames != oldDelegate.frames;
}

/// A real-time preview of the same character geometry used for gameplay.
class RunnerScenePortrait extends StatefulWidget {
  const RunnerScenePortrait({
    super.key,
    required this.game,
    this.castle = false,
  });
  final bool castle;
  final RunningMasterGame game;

  @override
  State<RunnerScenePortrait> createState() => _RunnerScenePortraitState();
}

class _RunnerScenePortraitState extends State<RunnerScenePortrait> {
  late final Future<void> _ready = _load();
  RunnerWorld? _world;

  Future<void> _load() async {
    await Scene.initializeStaticResources();
    if (mounted) {
      _world = widget.castle
          ? RunnerWorld.castlePreview(widget.game)
          : RunnerWorld.portrait(widget.game);
    }
  }

  @override
  void dispose() {
    _world?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 285,
    height: 170,
    child: FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        final world = _world;
        if (world == null) return const SizedBox.expand();
        return SceneView(
          world.scene,
          camera: world.camera,
          maxFrameRate: 30,
          pixelRatio: 1.0,
          onTick: (elapsed, _) {
            if (!widget.castle) world.animatePortrait(0);
          },
          errorBuilder: (context, error, retry) => const SizedBox.expand(),
        );
      },
    ),
  );
}
