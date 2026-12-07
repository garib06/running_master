import 'dart:math' as math;
import 'dart:ui';

/// Projects normalized corridor `(lane, depth)` onto screen coordinates.
/// `lane` spans `[-1, +1]` across the track width, and `depth` is expressed in
/// level progress relative to the camera crossing plane.
///
/// The camera is pitched slightly upward: the horizon sits lower on screen
/// (more moonlit sky and distant track in view) and the focal depth is longer,
/// so far gates, squads and the castle stay readable instead of the camera
/// staring steeply down at the road.
class PerspectiveProjector {
  const PerspectiveProjector(
    this.viewport,
    this.backdrop, {
    this.depthStrength = focalDepth,
    this.horizonFraction = defaultHorizonFraction,
    this.crossingFraction = defaultCrossingFraction,
  });

  final double depthStrength;
  final double horizonFraction;
  final double crossingFraction;

  final Size viewport;
  final Rect backdrop;

  /// Calibrated camera constants shared with the cached night backdrop.
  static const defaultHorizonFraction = .405;
  static const defaultCrossingFraction = .832;
  static const minHorizonFraction = .25;
  static const maxHorizonFraction = .44;

  /// Gameplay entities are culled beyond [far]; the road mesh itself extends
  /// to [roadFar] so it meets the horizon mist with no bare band.
  static const far = .32;
  static const roadFar = 1.6;
  static const near = -.03;
  static const focalDepth = .104;

  /// Runner sprite box: one small, constant size for every crowd size.
  static const playerBox = 72.0;
  static const enemyBox = 64.0;
  static const bossBox = 210.0;
  static const gateHeight = 128.0;

  /// Road half-width and lane half-span as fractions of the viewport width
  /// at the crossing plane (wide road so big crowds move freely).
  static const roadHalfWidthFraction = .64;
  static const laneHalfSpanFraction = .58;

  double get unit => (viewport.width / 390).clamp(.65, 1.45);
  double get horizon =>
      (backdrop.top + backdrop.height * horizonFraction).clamp(
        viewport.height * minHorizonFraction,
        viewport.height * maxHorizonFraction,
      );
  double get crossing => viewport.height * crossingFraction;

  /// Screen-space horizon for an arbitrary viewport using the default camera.
  static double horizonFor(Size viewport) =>
      PerspectiveProjector(viewport, Offset.zero & viewport).horizon;

  // Normalized perspective road half-width in screen pixels at a given depth.
  double roadHalfWidth(double depth) {
    final p = scale(depth);
    return viewport.width * roadHalfWidthFraction * p;
  }

  // Track Y coordinate matching projected depth cleanly down past screen bottom.
  double groundY(double depth) {
    final p = scale(depth);
    return horizon + (crossing - horizon) * p;
  }

  bool visible(double depth) => depth >= near && depth <= far;

  /// Entity scale, clamped at [near] so sprites never balloon past the camera.
  double scale(double depth) =>
      depthStrength / (depthStrength + math.max(near, depth));

  /// Unclamped perspective scale used by the road mesh, which must keep
  /// extending below the viewport edge.
  double rawScale(double depth) =>
      depthStrength / (depthStrength + math.max(-depthStrength * .9, depth));

  double rawGroundY(double depth) =>
      horizon + (crossing - horizon) * rawScale(depth);

  /// Depth whose road row lands [overscan] pixels below the viewport bottom,
  /// so the drawn road always covers the bottom edge on any aspect ratio.
  double depthBelowBottom({double overscan = 24}) {
    final targetY = viewport.height + overscan;
    final band = math.max(1.0, crossing - horizon);
    final p = math.max(1.0, (targetY - horizon) / band);
    return depthStrength / p - depthStrength;
  }

  Offset ground(double lane, double depth) {
    final p = scale(depth);
    return Offset(
      viewport.width / 2 + lane * viewport.width * laneHalfSpanFraction * p,
      horizon + (crossing - horizon) * p,
    );
  }
}
