import 'dart:math' as math;
import 'dart:ui';

/// Depth is expressed in level progress relative to the crossing plane.
class PerspectiveProjector {
  const PerspectiveProjector(
    this.viewport,
    this.backdrop, {
    this.depthStrength = focalDepth,
    this.horizonFraction = .365,
  });

  final double depthStrength;
  final double horizonFraction;

  final Size viewport;
  final Rect backdrop;
  static const far = .28;
  static const near = -.027;
  static const focalDepth = .092;
  static const playerBox = 100.0;
  static const bossBox = 188.0;
  static const gateHeight = 117.0;

  double get unit => (viewport.width / 390).clamp(.65, 1.45);
  double get horizon => (backdrop.top + backdrop.height * horizonFraction)
      .clamp(viewport.height * .23, viewport.height * .37);
  double get crossing => viewport.height * .82;

  // The source backgrounds share the same portrait road composition.
  double get roadEntrance => backdrop.top + backdrop.height * .394;

  double paintedRoadHalfWidth(double y) {
    final fade = ((y - roadEntrance) / (backdrop.height * .272)).clamp(
      0.0,
      1.6,
    );
    return backdrop.width * (.066 + .425 * fade);
  }

  bool visible(double depth) => depth >= near && depth <= far;

  double scale(double depth) =>
      depthStrength / (depthStrength + math.max(near, depth));

  Offset ground(double lane, double depth) {
    final p = scale(depth);
    return Offset(
      viewport.width / 2 + lane * viewport.width * .43 * p,
      horizon + (crossing - horizon) * p,
    );
  }
}
