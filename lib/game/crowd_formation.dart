import 'dart:math' as math;

import 'levels/level_definition.dart';

/// Shared crowd/squad formation geometry used by both the deterministic
/// simulation (contact timing, hazard hits) and the Flame renderer (sprite
/// placement), so what the player sees is exactly what the maths resolves.
///
/// Crowds are tight round blobs: unit `k` sits on a sunflower (golden-angle)
/// spiral, so the blob grows and shrinks smoothly from its rim as runners join
/// or fall. A blob wider than the road stretches into a longer column.
///
/// Lanes span -1..1 across the road; depths are level-progress units relative
/// to the camera crossing plane, matching [PerspectiveProjector].
class CrowdFormation {
  const CrowdFormation._();

  /// Depth of the crowd's rear edge, just ahead of the camera crossing plane.
  static const double rearDepth = .012;

  /// Spiral step (lanes) between neighbours for a small crowd at full size.
  static const double baseStep = .105;

  /// Depth units per lane unit: flattens the blob the way a ground circle
  /// reads under the camera's pitch.
  static const double depthPerLane = .034;

  /// Widest a blob may get (lane radius) before it stretches into a column.
  static const double maxLaneRadius = .86;

  /// Gap between the two front edges at the moment of contact.
  static const double contactGap = .005;

  /// Depth from the Guardian's anchor to the front of its body.
  static const double bossBodyDepth = .016;

  /// Golden angle in radians (sunflower spiral).
  static const double goldenAngle = 2.399963229728653;

  /// Upper bounds for rendered formation sizes. Contact geometry always uses
  /// these caps (never the graphics-quality caps) so timing is identical on
  /// every quality setting.
  static const int playerVisualMax = 300;
  static const int patrolVisualMax = 12;
  static const int squadVisualMax = 60;

  static int playerVisualCount(int crowdCount) =>
      crowdCount.clamp(0, playerVisualMax);

  /// Runners keep one constant size however big the crowd gets.
  static double sizeFactor(int count) => 1;

  /// Spiral step (lanes) for a blob of [count] units. Sprites never shrink;
  /// only very large crowds pack a little closer (to 75% spacing) so a
  /// 300-runner crowd stays a blob instead of a road-long column.
  static double step(int count, {double spacing = 1}) =>
      baseStep *
      spacing *
      sizeFactor(count) *
      math.pow(60 / math.max(60, count), .25).clamp(.75, 1.0);

  static double _rawRadius(int count, double spacing) =>
      step(count, spacing: spacing) * math.sqrt(math.max(1, count) - .5);

  /// Lane radius of a blob of [count] units (capped at [maxLaneRadius]).
  static double laneRadius(int count, {double spacing = 1}) =>
      count <= 1 ? 0 : math.min(maxLaneRadius, _rawRadius(count, spacing));

  /// Horizontal squeeze applied to wide blobs (1 = round).
  static double laneSqueeze(int count, {double spacing = 1}) {
    final r = _rawRadius(count, spacing);
    return r <= maxLaneRadius ? 1 : maxLaneRadius / r;
  }

  /// Depth radius of a blob of [count] units (area-preserving stretch).
  static double depthRadius(int count, {double spacing = 1}) {
    if (count <= 1) return 0;
    final r = _rawRadius(count, spacing);
    return r / laneSqueeze(count, spacing: spacing) * depthPerLane;
  }

  /// Position of unit [k] in a blob of [count] units centred on
  /// [centerLane]/[centerDepth]. Unit 0 is the centre; higher [k] spiral out,
  /// so removing the last units shrinks the blob from its rim.
  static (double, double) blobSlot(
    int k,
    int count,
    double centerLane,
    double centerDepth, {
    double spacing = 1,
  }) {
    if (count <= 1) return (centerLane, centerDepth);
    final s = step(count, spacing: spacing);
    final squeeze = laneSqueeze(count, spacing: spacing);
    final r = s * math.sqrt(k + .5);
    final a = k * goldenAngle;
    return (
      centerLane + r * math.cos(a) * squeeze,
      centerDepth + r * math.sin(a) / squeeze * depthPerLane,
    );
  }

  /// Keeps a blob's centre lane so its rim stays on the road.
  static double clampCenterLane(double lane, int count, {double spacing = 1}) {
    final r = laneRadius(count, spacing: spacing);
    final limit = math.max(0.0, .9 - r);
    return lane.clamp(-limit, limit);
  }

  /// Depth of the crowd's leading (furthest) edge.
  static double playerLeadDepth(int crowdCount, {double spacing = 1}) =>
      rearDepth +
      2 *
          depthRadius(
            math.max(1, playerVisualCount(crowdCount)),
            spacing: spacing,
          );

  static bool isCombat(LevelEventKind kind) =>
      kind == LevelEventKind.patrol ||
      kind == LevelEventKind.enemy ||
      kind == LevelEventKind.boss;

  static int enemyVisualCount(LevelEvent event) => switch (event.kind) {
    LevelEventKind.boss => 1,
    LevelEventKind.patrol => math.min(event.value, patrolVisualMax),
    _ => math.min(event.value, squadVisualMax),
  };

  /// Depth between a squad's front edge (nearest the player) and its anchor
  /// `event.at`, which is the squad's back edge.
  static double enemyFrontInset(LevelEvent event, {double spacing = 1}) {
    if (event.kind == LevelEventKind.boss) return bossBodyDepth;
    return 2 * depthRadius(enemyVisualCount(event), spacing: spacing);
  }

  /// Progress lead at which the crowd's leading edge first touches the
  /// squad's front edge: contact happens when `progress >= at - contactLead`.
  static double contactLead(
    int crowdCount,
    LevelEvent event, {
    double spacing = 1,
  }) =>
      playerLeadDepth(crowdCount, spacing: spacing) +
      enemyFrontInset(event, spacing: spacing) +
      contactGap;

  /// Largest possible [contactLead] beyond the player lead (scan window).
  static double maxEnemyInset({double spacing = 1.25}) =>
      math.max(
        bossBodyDepth,
        2 * depthRadius(squadVisualMax, spacing: spacing),
      ) +
      contactGap;

  /// Half the lane width occupied by a formation of [count] units.
  static double halfWidth(int count, {double spacing = 1}) =>
      laneRadius(count, spacing: spacing);

  /// Whether a crowd centred on [crowdLane] physically overlaps a patrol's
  /// lane (side-by-side passes do not engage).
  static bool patrolOverlaps(
    double crowdLane,
    int crowdCount,
    LevelEvent event, {
    double spacing = 1,
  }) {
    final enemyLane = event.lane ?? 0.0;
    final reach =
        halfWidth(playerVisualCount(crowdCount), spacing: spacing) +
        halfWidth(enemyVisualCount(event), spacing: spacing) +
        .07;
    return (enemyLane - crowdLane).abs() <= reach.clamp(.30, .95);
  }

  /// Area of the unit disk left of x = [a] (a in -1..1), as a fraction.
  static double _diskFractionLeftOf(double a) {
    final c = a.clamp(-1.0, 1.0);
    return (c * math.sqrt(1 - c * c) + math.asin(c) + math.pi / 2) / math.pi;
  }

  /// Runners lost to a hazard whose deadly strip spans
  /// `hazardLane ± hazardHalfLane`: only the part of the blob the strip
  /// actually touches falls (at least one if it touches at all).
  static int hazardLoss(
    int crowdCount,
    double crowdLane,
    double hazardLane,
    double hazardHalfLane, {
    double spacing = 1,
  }) {
    if (crowdCount <= 0) return 0;
    final r = math.max(
      .06,
      laneRadius(playerVisualCount(crowdCount), spacing: spacing),
    );
    final lo = (hazardLane - hazardHalfLane - crowdLane) / r;
    final hi = (hazardLane + hazardHalfLane - crowdLane) / r;
    if (hi <= -1 || lo >= 1) return 0;
    final frac = _diskFractionLeftOf(hi) - _diskFractionLeftOf(lo);
    return math.max(1, (crowdCount * frac).round()).clamp(0, crowdCount);
  }

  /// Headings in the 360-degree sprite sheets: direction `d` faces
  /// `d * 360 / directions` degrees clockwise seen from above, where 0 runs
  /// straight away from the camera, 4 to screen right, 8 at the camera and
  /// 12 to screen left.
  static const int directions = 16;
  static const double directionStep = 2 * math.pi / directions;

  /// Forward running speed (lane units per second) used to turn a runner's
  /// sideways speed into a heading angle.
  static const double runForward = 1.15;

  /// Heading (radians, clockwise from "away from the camera") of a unit moving
  /// [lateral] lanes/s sideways and [forward] lane-units/s into the screen.
  static double heading(double lateral, double forward) =>
      math.atan2(lateral, forward);

  /// Nearest sprite direction for [heading].
  static int directionOf(double heading) {
    final d = (heading / directionStep).round() % directions;
    return d < 0 ? d + directions : d;
  }

  /// Signed smallest angle from [from] to [to] (radians, -pi..pi).
  static double angleDelta(double from, double to) {
    var d = (to - from) % (2 * math.pi);
    if (d > math.pi) d -= 2 * math.pi;
    if (d < -math.pi) d += 2 * math.pi;
    return d;
  }

  /// Sprite direction for a unit currently drawn at [current] whose smoothed
  /// heading is [heading]: it only switches once the heading is clearly past
  /// the boundary (hysteresis), so a runner never flickers between sheets.
  static int chooseDirection(int current, double heading) {
    final off = angleDelta(current * directionStep, heading).abs();
    return off <= directionStep * .62 ? current : directionOf(heading);
  }

  /// Clip names `<prefix><kind>_dNN` for every direction.
  static List<String> clipNames(String prefix, String kind) => [
    for (var d = 0; d < directions; d++)
      '$prefix${kind}_d${d.toString().padLeft(2, '0')}',
  ];

  /// Idle and attack sheets are drawn at every other heading (8 of 16).
  static int evenDirection(int d) => ((d + 1) ~/ 2 * 2) % directions;

  /// Per-unit animation phase in seconds: a golden-ratio spread over the clip
  /// period so neighbouring runners never land on the same frame.
  static double phaseOffset(int i, double period) =>
      ((i * .6180339887 + .137) % 1.0) * period;

  /// Per-unit stride-rate multiplier in [0.94, 1.06].
  static double strideRate(int i) =>
      .94 + .12 * ((i * .7548776662 + .31) % 1.0);
}
