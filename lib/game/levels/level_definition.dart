import 'dart:math' as math;

enum LevelEventKind { gate, hazard, patrol, coins, diamonds, enemy, boss }

class LevelEvent {
  const LevelEvent({
    required this.at,
    required this.kind,
    required this.value,
    this.label = '',
    this.altLabel,
    this.lane,
  });
  final double at;
  final LevelEventKind kind;
  final int value;
  final String label;
  final String? altLabel;
  final double? lane;

  int applyTo(int units) {
    if (label.isEmpty) return _safe(units + value).clamp(0, 1000000);
    final op = label.codeUnitAt(0);
    final mag = int.tryParse(label.substring(1)) ?? value;
    final raw = switch (op) {
      43 /* '+' */ => _safe(units + (value > 0 ? value : mag)),
      45 /* '-' */ => units - mag,
      215 /* '×' */ => _safe(units * mag),
      247 /* '÷' */ => mag <= 0 ? units : units ~/ mag,
      _ => _safe(units + value),
    };
    return raw.clamp(0, 1000000);
  }

  int applyChoice(int units, {required bool alternate}) {
    if (!alternate || altLabel == null) return applyTo(units);
    return LevelEvent(
      at: at,
      kind: kind,
      value: _valueFor(altLabel!),
      label: altLabel!,
    ).applyTo(units);
  }

  static int _valueFor(String operation) {
    final match = RegExp(r'\+(\d+)').firstMatch(operation);
    return match == null ? 0 : int.parse(match.group(1)!);
  }

  static int _safe(int value) => value > 1000000 ? 1000000 : value;
}

class LevelDefinition {
  const LevelDefinition({
    required this.id,
    required this.world,
    required this.duration,
    required this.events,
    required this.enemyCount,
    required this.bossLevel,
  });
  final int id;
  final String world;
  final double duration;
  final List<LevelEvent> events;
  final int enemyCount;
  final bool bossLevel;

  bool get isValid {
    if (id < 1 || duration < 15 || events.length < 5) return false;
    var previous = -1.0;
    for (final event in events) {
      if (event.at < 0 || event.at > 1 || event.at < previous) return false;
      if (event.kind == LevelEventKind.gate &&
          (event.label.isEmpty || event.altLabel == null)) {
        return false;
      }
      previous = event.at;
    }
    return events.where((event) => event.kind == LevelEventKind.gate).length >=
        2;
  }
}

class LevelGenerator {
  const LevelGenerator._();
  static const worlds = [
    'Meadow March',
    'Sunstone Dunes',
    'Frostpeak Pass',
    'Emerald Canopy',
    'Cloudspire Keep',
  ];

  static (String, String, int) _randomGatePair(
    math.Random rng,
    int difficulty,
    int levelId,
  ) {
    const additions = [
      5,
      8,
      10,
      12,
      15,
      18,
      20,
      25,
      30,
      35,
      45,
      50,
      60,
      75,
      100,
    ];
    const subtractions = [3, 5, 8, 10, 12, 15, 20, 25, 35];
    const multipliers = [2, 3, 4, 5];
    const divisors = [2, 3, 4];

    final maxAddIdx = (5 + difficulty).clamp(5, additions.length);
    final maxSubIdx = (2 + difficulty ~/ 2).clamp(3, subtractions.length);
    final maxMulIdx = difficulty >= 4 || levelId >= 15 ? 4 : 3;

    String pickAdd() => '+${additions[rng.nextInt(maxAddIdx)]}';
    String pickMul() => '×${multipliers[rng.nextInt(maxMulIdx)]}';
    String pickSub() => '-${subtractions[rng.nextInt(maxSubIdx)]}';
    String pickDiv() => '÷${divisors[rng.nextInt(difficulty >= 5 ? 3 : 2)]}';

    String left = rng.nextBool() ? pickAdd() : pickMul();
    String right;
    final roll = rng.nextInt(10);
    if (roll < 4) {
      // Boost vs boost: interesting mental-math trade-off.
      right = rng.nextBool() ? pickMul() : pickAdd();
    } else if (roll < 8) {
      // Boost vs subtraction/division hazard gate.
      right = rng.nextBool() ? pickSub() : pickDiv();
    } else {
      // High reward vs high penalty challenge.
      left = rng.nextBool()
          ? '×${multipliers[math.min(maxMulIdx - 1, 1 + rng.nextInt(2))]}'
          : '+${additions[math.min(additions.length - 1, 5 + rng.nextInt(5))]}';
      right = rng.nextBool() ? pickSub() : pickDiv();
    }
    if (right == left) {
      right = left.startsWith('×') ? pickAdd() : '×2';
    }
    if (rng.nextBool()) {
      final tmp = left;
      left = right;
      right = tmp;
    }
    return (left, right, LevelEvent._valueFor(left));
  }

  static LevelDefinition create(int requestedLevel) {
    final id = math.max(1, requestedLevel);
    final seed = id * 7919 + 37;
    final rng = math.Random(seed);
    final boss = id % 5 == 0;
    final difficulty = (1 + (id - 1) ~/ 10).clamp(1, 12);
    final events = <LevelEvent>[];
    final gateCount = 3 + math.min(3, difficulty ~/ 2);
    for (var i = 0; i < gateCount; i++) {
      final at = .11 + i * .125;
      final pair = _randomGatePair(rng, difficulty, id);
      events.add(
        LevelEvent(
          at: at,
          kind: LevelEventKind.gate,
          value: pair.$3,
          label: pair.$1,
          altLabel: pair.$2,
          lane: rng.nextBool() ? -.35 : .35,
        ),
      );
    }
    // Place red enemy patrol squads directly in lanes between the gate poles.
    final patrolCount = math.min(gateCount, 2 + difficulty ~/ 2);
    const patrolLanes = [-.65, 0.0, .65];
    for (var i = 0; i < patrolCount; i++) {
      final at = .1725 + i * .125;
      if (at >= .64) break;
      final squadCount = (2 + rng.nextInt(3) + difficulty ~/ 2).clamp(2, 10);
      events.add(
        LevelEvent(
          at: at,
          kind: LevelEventKind.patrol,
          value: squadCount,
          lane: patrolLanes[rng.nextInt(patrolLanes.length)],
        ),
      );
    }
    final coinCount = 3 + math.min(4, difficulty ~/ 2);
    for (var i = 0; i < coinCount; i++) {
      events.add(
        LevelEvent(
          at: .08 + i * .105,
          kind: LevelEventKind.coins,
          value: 5 + id ~/ 12,
          lane: [-.7, 0.0, .7][(i + id) % 3],
        ),
      );
    }
    if (id % 7 == 0) {
      events.add(
        const LevelEvent(
          at: .63,
          kind: LevelEventKind.diamonds,
          value: 1,
          lane: 0,
        ),
      );
    }
    final enemyAt = .72;
    if (boss) {
      events.add(
        LevelEvent(
          at: enemyAt,
          kind: LevelEventKind.boss,
          // A larger guardian retinue makes the final confrontation feel
          // like a true castle defense while the boss remains the focal point.
          value: 24 + difficulty * 9,
          lane: 0,
        ),
      );
    } else {
      events.add(
        LevelEvent(
          at: enemyAt,
          kind: LevelEventKind.enemy,
          // The final squad is deliberately larger than the earlier patrols.
          value: id == 3 ? 36 : 16 + difficulty * 6,
          lane: 0,
        ),
      );
    }
    // Finish bonus pickup and gentle final approach are shared across the data set.
    events.add(
      LevelEvent(
        at: .87,
        kind: LevelEventKind.coins,
        value: 10 + id ~/ 10,
        lane: 0,
      ),
    );
    events.sort((a, b) => a.at.compareTo(b.at));
    final definition = LevelDefinition(
      id: id,
      world: worlds[((id - 1) ~/ 10) % worlds.length],
      duration: math.max(22, 31 - difficulty * .55),
      events: List.unmodifiable(events),
      enemyCount: 10 + difficulty * 5,
      bossLevel: boss,
    );
    if (!definition.isValid) throw StateError('Generated invalid level $id');
    return definition;
  }
}
