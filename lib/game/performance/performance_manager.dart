import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';

import '../scene/runner_geometry.dart';

/// Device-aware frame pacing, memory-pressure cleanup, and runtime performance
/// diagnostics without altering visual quality settings.
class RunnerPerformanceManager {
  RunnerPerformanceManager._();

  static final RunnerPerformanceManager instance =
      RunnerPerformanceManager._();

  /// Target frame rate cap fed to [SceneView.maxFrameRate].
  ///
  /// Starts at 60 FPS and steps down cleanly to an integer divisor (30 FPS)
  /// only if the device sustains severe frame overruns across multiple
  /// measurement windows, preventing uneven frame pacing and thermal throttling
  /// without changing visual quality, shadows, shaders, or crowd counts.
  final ValueNotifier<double> targetFrameRate = ValueNotifier<double>(60.0);

  /// Whether the host application is actively resumed in the foreground.
  final ValueNotifier<bool> appForeground = ValueNotifier<bool>(true);

  bool _attached = false;
  bool _samplingActive = false;
  int _windowFrames = 0;
  int _slowFramesInWindow = 0;
  int _fastFramesInWindow = 0;
  int _consecutiveSlowWindows = 0;
  int _consecutiveFastWindows = 0;
  int _lifecycleTransitions = 0;
  int _memoryPressureCount = 0;

  static const int _windowSize = 120;
  static const int _slowFrameBudgetUs = 22500;
  static const int _fastFrameBudgetUs = 13500;

  int get lifecycleTransitions => _lifecycleTransitions;
  int get memoryPressureCount => _memoryPressureCount;
  bool get isReducedDivisor => targetFrameRate.value <= 30.0;

  void attach() {
    if (_attached) return;
    _attached = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    _samplingActive = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void setSamplingActive(bool active) {
    if (_samplingActive == active) return;
    _samplingActive = active;
    _windowFrames = 0;
    _slowFramesInWindow = 0;
    _fastFramesInWindow = 0;
  }

  void onAppLifecycleChanged(bool resumed) {
    _lifecycleTransitions++;
    if (appForeground.value != resumed) {
      appForeground.value = resumed;
    }
    if (!resumed) {
      _samplingActive = false;
      _windowFrames = 0;
    }
  }

  void handleMemoryPressure() {
    _memoryPressureCount++;
    RunnerResourceCache.trimTransientCaches();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void resetPacing() {
    _windowFrames = 0;
    _slowFramesInWindow = 0;
    _fastFramesInWindow = 0;
    _consecutiveSlowWindows = 0;
    _consecutiveFastWindows = 0;
    if (targetFrameRate.value != 60.0) {
      targetFrameRate.value = 60.0;
    }
  }

  @visibleForTesting
  void recordFrameTimingsForTest(List<FrameTiming> timings) =>
      _onTimings(timings);

  void _onTimings(List<FrameTiming> timings) {
    if (!_samplingActive) return;
    for (var i = 0; i < timings.length; i++) {
      final timing = timings[i];
      final buildUs = timing.buildDuration.inMicroseconds;
      final rasterUs = timing.rasterDuration.inMicroseconds;
      final frameUs = buildUs > rasterUs ? buildUs : rasterUs;
      _windowFrames++;
      if (frameUs > _slowFrameBudgetUs) {
        _slowFramesInWindow++;
      } else if (frameUs < _fastFrameBudgetUs) {
        _fastFramesInWindow++;
      }
      if (_windowFrames >= _windowSize) {
        final slowRatio = _slowFramesInWindow / _windowFrames;
        final fastRatio = _fastFramesInWindow / _windowFrames;
        if (slowRatio >= 0.65) {
          _consecutiveSlowWindows++;
          _consecutiveFastWindows = 0;
          if (_consecutiveSlowWindows >= 2 && targetFrameRate.value > 30.0) {
            targetFrameRate.value = 30.0;
          }
        } else if (fastRatio >= 0.85) {
          _consecutiveFastWindows++;
          _consecutiveSlowWindows = 0;
          if (_consecutiveFastWindows >= 4 && targetFrameRate.value < 60.0) {
            targetFrameRate.value = 60.0;
          }
        } else {
          _consecutiveSlowWindows = 0;
          _consecutiveFastWindows = 0;
        }
        _windowFrames = 0;
        _slowFramesInWindow = 0;
        _fastFramesInWindow = 0;
      }
    }
  }

  /// Queries runtime device / Flutter Scene GPU readiness safely across OEMs.
  static Future<RunnerDeviceCompatibility> probeCompatibility() async {
    final ready = Scene.isReadyToRender;
    final operatingSystem = Platform.operatingSystem;
    final processors = Platform.numberOfProcessors;
    return RunnerDeviceCompatibility(
      operatingSystem: operatingSystem,
      processorCount: processors,
      sceneReady: ready,
    );
  }
}

class RunnerDeviceCompatibility {
  const RunnerDeviceCompatibility({
    required this.operatingSystem,
    required this.processorCount,
    required this.sceneReady,
  });

  final String operatingSystem;
  final int processorCount;
  final bool sceneReady;
}
