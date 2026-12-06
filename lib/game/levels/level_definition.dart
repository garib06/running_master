import 'dart:math' as math;

enum LevelEventKind { gate, hazard, coins, diamonds, enemy, boss }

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

  int applyTo(int units) => switch (label) {
    '×2' => _safe(units * 2),
    '×3' => _safe(units * 3),
    '×4' => _safe(units * 4),
    '÷2' => units ~/ 2,
    '÷3' => units ~/ 3,
    '÷4' => units ~/ 4,
    '-5' => units - 5,
    '-10' => units - 10,
    '-20' => units - 20,
    '-50' => units - 50,
    _ => _safe(units + value),
  }.clamp(0, 1000000);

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

  static LevelDefinition create(int requestedLevel) {
    final id = math.max(1, requestedLevel);
    final seed = id * 7919 + 37;
    final rng = math.Random(seed);
    final boss = id % 5 == 0;
    final difficulty = (1 + (id - 1) ~/ 10).clamp(1, 12);
    final events = <LevelEvent>[];
    const gatePairs = [
      ('+10', '×2', 10),
      ('+25', '×2', 25),
      ('+50', '×3', 50),
      ('+10', '-5', 10),
      ('×3', '×2', 0),
      ('+25', '÷2', 25),
      ('+50', '-10', 50),
      ('×2', '÷2', 0),
    ];
    final gateCount = 3 + math.min(3, difficulty ~/ 2);
    for (var i = 0; i < gateCount; i++) {
      final at = .11 + i * .125;
      final pair = gatePairs[(i + id - 1) % gatePairs.length];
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
    final hazardCount = math.min(5, 1 + difficulty ~/ 2);
    for (var i = 0; i < hazardCount; i++) {
      events.add(
        LevelEvent(
          at: .16 + i * .145,
          kind: LevelEventKind.hazard,
          value: 1,
          lane: [-.7, 0.0, .7][(i + id) % 3],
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
    final enemyAt = .70;
    if (boss) {
      events.add(
        LevelEvent(
          at: enemyAt,
          kind: LevelEventKind.boss,
          value: 18 + difficulty * 8,
          lane: 0,
        ),
      );
    } else {
      events.add(
        LevelEvent(
          at: enemyAt,
          kind: LevelEventKind.enemy,
          value: id == 3 ? 32 : 8 + difficulty * 4,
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
