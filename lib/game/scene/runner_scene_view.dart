import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kProfileMode, debugPrint;
import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../performance/performance_manager.dart';
import '../running_master_game.dart';
import 'runner_world.dart';
import 'world_backdrop.dart';

class RunnerSceneView extends StatefulWidget {
  const RunnerSceneView({
    super.key,
    required this.game,
    required this.onExit,
    this.active = true,
  });

  final RunningMasterGame game;
  final VoidCallback onExit;
  final bool active;

  @override
  State<RunnerSceneView> createState() => _RunnerSceneViewState();
}

class _RunnerSceneViewState extends State<RunnerSceneView> {
  late final Future<void> _ready = _load();
  final _frames = ValueNotifier<int>(0);
  final _profileFrames = <FrameTiming>[];
  late final _labelsPainter = _WorldLabels(() => _world, _frames);
  RunnerWorld? _world;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    RunnerPerformanceManager.instance.attach();
    RunnerPerformanceManager.instance.setSamplingActive(widget.active);
    if (kProfileMode) {
      SchedulerBinding.instance.addTimingsCallback(_recordTiming);
    }
  }

  @override
  void didUpdateWidget(covariant RunnerSceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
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
      'RUNNER_PROFILE theme=${widget.game.themeIndex} quality=${widget.game.graphics.name} phase=${widget.game.opponent == null ? "run" : "combat"} frames=${raster.length} build_p95_ms=${build[p95].toStringAsFixed(2)} raster_p95_ms=${raster[p95].toStringAsFixed(2)} fps_cap=$pacing',
    );
    _profileFrames.clear();
  }

  Future<void> _load() async {
    await Scene.initializeStaticResources();
    await Scene.preload(physicalMaterials: true);
    if (!mounted || _disposed) return;
    _world = RunnerWorld(widget.game);
  }

  @override
  void dispose() {
    _disposed = true;
    RunnerPerformanceManager.instance.setSamplingActive(false);
    if (kProfileMode) {
      SchedulerBinding.instance.removeTimingsCallback(_recordTiming);
    }
    _world?.dispose();
    _world = null;
    _labelsPainter.disposeCache();
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deviceDpr = MediaQuery.devicePixelRatioOf(context);
    final targetPixelRatio = math.min(
      widget.game.graphics == RunnerGraphics.high ? 1.5 : 1.0,
      deviceDpr,
    );

    return LayoutBuilder(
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
                    child: ValueListenableBuilder<double>(
                      valueListenable:
                          RunnerPerformanceManager.instance.targetFrameRate,
                      builder: (context, maxFps, _) => SceneView(
                        world.scene,
                        camera: world.camera,
                        autoTick: widget.active,
                        warmUp: true,
                        pixelRatio: targetPixelRatio,
                        maxFrameRate: maxFps,
                        onTick: (_, dt) {
                          widget.game.update(dt);
                          world.synchronize(dt.clamp(0, .05));
                          _frames.value++;
                        },
                        errorBuilder: (context, error, retry) => _error(),
                      ),
                    ),
                  ),
                );
              },
            ),
            IgnorePointer(
              child: CustomPaint(painter: _labelsPainter),
            ),
          ],
        ),
      ),
    );
  }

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

  final LinkedHashMap<_LabelKey, TextPainter> _textCache =
      LinkedHashMap<_LabelKey, TextPainter>();
  static const int _maxCachedLabels = 96;

  final Paint _glowPaint = Paint()
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
  final Paint _whitePaint = Paint()..color = Colors.white;
  final Paint _bubbleFillPaint = Paint();
  final Paint _pointerFillPaint = Paint();
  final Paint _rayPaint = Paint()
    ..color = const Color(0xffffe266)
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;
  final Path _pointerPath = Path();
  final Path _borderPointerPath = Path();

  void disposeCache() {
    for (final painter in _textCache.values) {
      painter.dispose();
    }
    _textCache.clear();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final world = currentWorld();
    if (world == null || size.isEmpty) return;

    for (var i = 0; i < world.labels.length; i++) {
      final label = world.labels[i];
      final rawPoint = world.camera.worldToScreen(label.position, size);
      if (rawPoint == null) continue;
      if (!label.badge && !(Offset.zero & size).contains(rawPoint)) continue;
      final point = label.badge
          ? Offset(
              rawPoint.dx.clamp(42.0, size.width - 42.0),
              rawPoint.dy.clamp(92.0, size.height - 42.0),
            )
          : rawPoint;
      final top = world.camera.worldToScreen(
        vm.Vector3(label.position.x, label.position.y + .90, label.position.z),
        size,
      );
      if (top == null) continue;
      final scale = (point.dy - top.dy).abs();
      if (scale < 5) continue;

      if (label.badge) {
        final fontSize =
            (scale * .68).clamp(13.0, 29.0) * (1 + label.pulse * .34);
        final text = _cachedText(
          label.text,
          fontSize: fontSize,
          color: Colors.white,
          shadowColor: const Color(0x8808143b),
        );
        final (topColor, botColor, glowColor) = label.enemy
            ? (
                const Color(0xffff545e),
                const Color(0xffcc182c),
                const Color(0x66ff3c4f),
              )
            : label.text.startsWith('+')
            ? (
                const Color(0xff34e06e),
                const Color(0xff109b3e),
                const Color(0x6627dc64),
              )
            : (
                const Color(0xff23a6ff),
                const Color(0xff0868e0),
                const Color(0x77169cff),
              );

        final rect = Rect.fromCenter(
          center: point,
          width: math.max(text.width + 24, fontSize * 1.6),
          height: text.height + 10,
        );
        final bubble = RRect.fromRectAndRadius(
          rect,
          Radius.circular(rect.height * .5),
        );

        _borderPointerPath
          ..reset()
          ..moveTo(point.dx - 8, rect.bottom)
          ..lineTo(point.dx, rect.bottom + 10.5)
          ..lineTo(point.dx + 8, rect.bottom)
          ..close();

        _pointerPath
          ..reset()
          ..moveTo(point.dx - 6, rect.bottom - 1)
          ..lineTo(point.dx, rect.bottom + 8)
          ..lineTo(point.dx + 6, rect.bottom - 1)
          ..close();

        _glowPaint.color = glowColor;
        canvas.drawRRect(bubble.inflate(3.5), _glowPaint);
        canvas.drawRRect(bubble.inflate(2.2), _whitePaint);
        canvas.drawPath(_borderPointerPath, _whitePaint);

        _bubbleFillPaint.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, botColor],
        ).createShader(rect);
        canvas.drawRRect(bubble, _bubbleFillPaint);
        _pointerFillPaint.color = botColor;
        canvas.drawPath(_pointerPath, _pointerFillPaint);

        if (label.celebrate) {
          _drawExcitementRays(canvas, rect);
        }

        text.paint(canvas, point - Offset(text.width / 2, text.height / 2));
      } else {
        // Gate math labels: crisp bold white typography directly over translucent glass.
        final fontSize = (scale * 1.48).clamp(12.0, 50.0);
        final strokeColor = label.text.startsWith('+')
            ? const Color(0xff0b732d)
            : label.text.startsWith('×')
            ? const Color(0xff0752ab)
            : const Color(0xff8e1032);
        final stroke = _cachedText(
          label.text,
          fontSize: fontSize,
          strokeWidth: math.max(3.0, fontSize * .16),
          color: strokeColor,
        );
        final fill = _cachedText(
          label.text,
          fontSize: fontSize,
          color: Colors.white,
          shadowColor: const Color(0x88041645),
        );
        final pos = point - Offset(fill.width / 2, fill.height / 2);
        stroke.paint(canvas, pos);
        fill.paint(canvas, pos);
      }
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

  TextPainter _cachedText(
    String text, {
    required double fontSize,
    required Color color,
    double? strokeWidth,
    Color? shadowColor,
  }) {
    final quantizedTenths = (fontSize * 4).round();
    final qFontSize = quantizedTenths / 4.0;
    final strokeTenths = strokeWidth == null ? -1 : (strokeWidth * 4).round();
    final key = _LabelKey(
      text,
      quantizedTenths,
      color.toARGB32(),
      strokeTenths,
      shadowColor?.toARGB32() ?? 0,
    );
    final cached = _textCache.remove(key);
    if (cached != null) {
      _textCache[key] = cached;
      return cached;
    }

    final qStrokeWidth = strokeWidth == null ? null : strokeTenths / 4.0;
    final style = qStrokeWidth != null
        ? TextStyle(
            fontFamily: text.startsWith('÷') ? 'Roboto' : 'Fredoka',
            fontSize: qFontSize,
            fontWeight: FontWeight.w900,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = qStrokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = color,
          )
        : TextStyle(
            fontFamily: text.startsWith('÷') ? 'Roboto' : 'Fredoka',
            fontSize: qFontSize,
            color: color,
            fontWeight: FontWeight.w900,
            shadows: shadowColor == null
                ? null
                : [
                    Shadow(
                      offset: const Offset(0, 2.5),
                      blurRadius: 5,
                      color: shadowColor,
                    ),
                  ],
          );
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();

    if (_textCache.length >= _maxCachedLabels) {
      final oldestKey = _textCache.keys.first;
      _textCache.remove(oldestKey)?.dispose();
    }
    _textCache[key] = painter;
    return painter;
  }

  void _drawExcitementRays(Canvas canvas, Rect rect) {
    for (final side in [-1.0, 1.0]) {
      final bx = side < 0 ? rect.left - 10 : rect.right + 10;
      final by = rect.center.dy;
      canvas.drawLine(
        Offset(bx, by - 6),
        Offset(bx + side * 12, by - 12),
        _rayPaint,
      );
      canvas.drawLine(
        Offset(bx, by),
        Offset(bx + side * 15, by),
        _rayPaint,
      );
      canvas.drawLine(
        Offset(bx, by + 6),
        Offset(bx + side * 12, by + 12),
        _rayPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WorldLabels oldDelegate) =>
      frames != oldDelegate.frames;
}

class _LabelKey {
  const _LabelKey(
    this.text,
    this.fontQuarterPx,
    this.colorArgb,
    this.strokeQuarterPx,
    this.shadowArgb,
  );

  final String text;
  final int fontQuarterPx;
  final int colorArgb;
  final int strokeQuarterPx;
  final int shadowArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LabelKey &&
          fontQuarterPx == other.fontQuarterPx &&
          colorArgb == other.colorArgb &&
          strokeQuarterPx == other.strokeQuarterPx &&
          shadowArgb == other.shadowArgb &&
          text == other.text;

  @override
  int get hashCode =>
      Object.hash(text, fontQuarterPx, colorArgb, strokeQuarterPx, shadowArgb);
}

/// A real-time preview of the same character geometry used for gameplay.
class RunnerScenePortrait extends StatefulWidget {
  const RunnerScenePortrait({
    super.key,
    required this.game,
    this.castle = false,
    this.active = true,
  });

  final bool castle;
  final bool active;
  final RunningMasterGame game;

  @override
  State<RunnerScenePortrait> createState() => _RunnerScenePortraitState();
}

class _RunnerScenePortraitState extends State<RunnerScenePortrait> {
  late final Future<void> _ready = _load();
  RunnerWorld? _world;
  bool _disposed = false;
  double _lastElapsedSec = 0;

  Future<void> _load() async {
    await Scene.initializeStaticResources();
    await Scene.preload(physicalMaterials: true);
    if (!mounted || _disposed) return;
    _world = widget.castle
        ? RunnerWorld.castlePreview(widget.game)
        : RunnerWorld.portrait(widget.game);
  }

  @override
  void didUpdateWidget(covariant RunnerScenePortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !widget.castle) {
      _world?.animatePortrait(_lastElapsedSec);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _world?.dispose();
    _world = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _ready,
    builder: (context, snapshot) {
      final world = _world;
      if (world == null) return const SizedBox.expand();
      return SceneView(
        world.scene,
        camera: world.camera,
        autoTick: widget.active && !widget.castle,
        warmUp: true,
        maxFrameRate: 30,
        pixelRatio: 1.0,
        onTick: (elapsed, _) {
          if (!widget.castle) {
            _lastElapsedSec = elapsed.inMicroseconds / 1000000.0;
            world.animatePortrait(_lastElapsedSec);
          }
        },
        errorBuilder: (context, error, retry) => const SizedBox.expand(),
      );
    },
  );
}
