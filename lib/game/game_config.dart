import 'dart:math';

class GameConfig {
  const GameConfig._();

  static const referenceWidth = 360.0;
  static const gravity = 700.0;
  static const flapVelocity = -365.0;
  static const maxFallSpeed = 650.0;
  // A brisk opening pace keeps the run lively while the wide gaps preserve
  // the easy, forgiving feel. Speed still rises gradually with score.
  static const initialPipeSpeed = 132.0;
  static const maxPipeSpeed = 154.0;
  static const initialGap = 228.0;
  static const minimumGap = 212.0;
  static const pipeWidth = 52.0;
  static const pipeSpacing = 350.0;
  static const groundHeight = 65.0;
  static const playerX = referenceWidth * .28;
  static const playerRadius = 15.0;
  static const initialPlayerY = .43;

  static double speedFor(int score) {
    return _interpolate(score, const [
      (0, 132.0),
      (10, 135.0),
      (25, 140.0),
      (50, 146.0),
      (100, 151.0),
      (150, 154.0),
    ]).clamp(initialPipeSpeed, maxPipeSpeed);
  }

  static double gapFor(int score) {
    return _interpolate(score, const [
      (0, 228.0),
      (10, 226.0),
      (25, 222.0),
      (50, 218.0),
      (100, 214.0),
      (150, 212.0),
    ]).clamp(minimumGap, initialGap);
  }

  static double _interpolate(int score, List<(int, double)> stops) {
    final value = max(0, score);
    for (var index = 1; index < stops.length; index++) {
      final (endScore, endValue) = stops[index];
      final (startScore, startValue) = stops[index - 1];
      if (value <= endScore) {
        final progress = (value - startScore) / (endScore - startScore);
        return startValue + (endValue - startValue) * progress;
      }
    }
    return stops.last.$2;
  }
}

class PlayerPhysics {
  PlayerPhysics({
    this.gravity = GameConfig.gravity,
    this.flapVelocity = GameConfig.flapVelocity,
    this.maxFallSpeed = GameConfig.maxFallSpeed,
  });

  final double gravity;
  final double flapVelocity;
  final double maxFallSpeed;
  double velocity = 0;

  void flap() => velocity = flapVelocity;

  void step(double dt) {
    final boundedDt = dt.clamp(0.0, .05);
    velocity = min(maxFallSpeed, velocity + gravity * boundedDt);
  }

  void reset() => velocity = 0;
}

class PipePairData {
  PipePairData({
    required this.x,
    required this.gapCenter,
    required this.gapSize,
    this.scored = false,
  });

  double x;
  final double gapCenter;
  final double gapSize;
  bool scored;
}

class ObstacleManager {
  ObstacleManager({Random? random}) : _random = random ?? Random();

  final Random _random;
  final List<PipePairData> pipes = [];
  double get lastGapCenter => pipes.isEmpty ? 0 : pipes.last.gapCenter;

  PipePairData create({
    required double x,
    required double playableTop,
    required double playableBottom,
    required double gapSize,
    required double previousCenter,
    required double speed,
  }) {
    final margin = gapSize / 2 + GameConfig.playerRadius + 20;
    final low = playableTop + margin;
    final high = playableBottom - margin;
    final reactionDistance = GameConfig.pipeSpacing;
    final maxDelta = max(
      36.0,
      speed * reactionDistance / max(200.0, speed) * .25,
    );
    final boundedLow = max(low, previousCenter - maxDelta);
    final boundedHigh = min(high, previousCenter + maxDelta);
    final minOffset = min(24.0, (boundedHigh - boundedLow) / 3);
    final upHigh = min(boundedHigh, previousCenter - minOffset);
    final downLow = max(boundedLow, previousCenter + minOffset);
    final canMoveUp = upHigh >= boundedLow;
    final canMoveDown = downLow <= boundedHigh;

    double center;
    if (canMoveUp && canMoveDown) {
      center = _random.nextBool()
          ? boundedLow + _random.nextDouble() * (upHigh - boundedLow)
          : downLow + _random.nextDouble() * (boundedHigh - downLow);
    } else if (canMoveUp) {
      center = boundedLow + _random.nextDouble() * (upHigh - boundedLow);
    } else if (canMoveDown) {
      center = downLow + _random.nextDouble() * (boundedHigh - downLow);
    } else {
      center = boundedHigh <= boundedLow
          ? (low + high) / 2
          : boundedLow + _random.nextDouble() * (boundedHigh - boundedLow);
    }
    final pair = PipePairData(x: x, gapCenter: center, gapSize: gapSize);
    pipes.add(pair);
    return pair;
  }

  void reset() => pipes.clear();
}
