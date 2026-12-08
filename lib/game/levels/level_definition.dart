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
    // Two-step "think" gates such as ×3-10 or +10×2 run left to right.
    final steps = _steps.allMatches(label).toList();
    if (steps.length > 1) {
      var result = units;
      for (final step in steps) {
        final mag = int.parse(step.group(2)!);
        result = switch (step.group(1)!.codeUnitAt(0)) {
          43 /* '+' */ => _safe(result + mag),
          45 /* '-' */ => result - mag,
          215 /* '×' */ => _safe(result * mag),
          _ /* '÷' */ => mag <= 0 ? result : result ~/ mag,
        }.clamp(0, 1000000);
      }
      return result;
    }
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

  static final RegExp _steps = RegExp(r'([+\-×÷])(\d+)');

  /// True for a two-step gate label such as `×3-10` or `+10×2`.
  static bool isCompound(String label) => _steps.allMatches(label).length > 1;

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
    final gamble = roll >= 6;
    if (roll < 3) {
      // Boost vs boost: interesting mental-math trade-off.
      right = rng.nextBool() ? pickMul() : pickAdd();
    } else if (roll < 6) {
      // Boost vs subtraction/division hazard gate.
      right = rng.nextBool() ? pickSub() : pickDiv();
    } else {
      // Big gamble: one side crushes the crowd, the other grows it a lot.
      (left, right) = _gamblePair(rng, difficulty);
    }
    // From level 3, some gates hide a two-step sum the player has to work
    // out on the run (more often as the levels get harder).
    if (!gamble &&
        levelId >= 3 &&
        rng.nextInt(10) < math.min(6, 1 + difficulty)) {
      final compound = _compoundGate(rng, difficulty);
      if (rng.nextBool()) {
        left = compound;
      } else {
        right = compound;
      }
      bool boosts(String l) => l.startsWith('+') || l.startsWith('×');
      if (!boosts(left) && !boosts(right)) {
        if (LevelEvent.isCompound(left)) {
          right = pickAdd();
        } else {
          left = pickAdd();
        }
      }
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

  /// A high-stakes gate pair: a harsh cut (÷4, ÷5, ÷10, -40 ... or a
  /// two-step cut like ÷4-5) next to a big boost (×3, ×4, +40 ... or ×2+20).
  static (String, String) _gamblePair(math.Random rng, int difficulty) {
    T pick<T>(List<T> options) => options[rng.nextInt(options.length)];
    final cuts = <String>[
      '÷3',
      '÷4',
      '-20',
      '-30',
      if (difficulty >= 2) ...['÷5', '-40', '÷2-10'],
      if (difficulty >= 3) ...['÷6', '-50', '÷4-5'],
      if (difficulty >= 4) ...['÷10', '-60', '÷5-10'],
    ];
    final boosts = <String>[
      '×3',
      '+40',
      '+50',
      if (difficulty >= 2) ...['×4', '+60', '×2+20'],
      if (difficulty >= 3) ...['+80', '×3+10'],
      if (difficulty >= 5) '×5',
    ];
    return (pick(boosts), pick(cuts));
  }

  static String _compoundGate(math.Random rng, int difficulty) {
    T pick<T>(List<T> options) => options[rng.nextInt(options.length)];
    final forms = <String Function()>[
      () => '×2-${pick(const [4, 6, 8, 10, 12])}',
      () => '+${pick(const [10, 15, 20])}×2',
      () => '-${pick(const [4, 6, 8])}×3',
      () => '÷2+${pick(const [15, 20, 25, 30])}',
      if (difficulty >= 2) () => '×3-${pick(const [10, 15, 20, 25])}',
      if (difficulty >= 2) () => '+${pick(const [5, 8, 10])}×3',
      if (difficulty >= 3) () => '-${pick(const [10, 15])}×4',
    ];
    return forms[rng.nextInt(forms.length)]();
  }

  /// Runners a fresh crowd (no upgrades) has left at the end when it takes
  /// the better side of every gate.
  static int _bestFinish(List<LevelEvent> events) {
    var crowd = 10;
    for (final e in events) {
      switch (e.kind) {
        case LevelEventKind.gate:
          crowd = math.max(
            e.applyChoice(crowd, alternate: false),
            e.applyChoice(crowd, alternate: true),
          );
        case LevelEventKind.patrol ||
            LevelEventKind.enemy ||
            LevelEventKind.boss:
          crowd -= e.value;
          if (crowd <= 0) return 0;
        default:
      }
    }
    return crowd;
  }

  /// Harder levels must still be fair: with the right gates a crowd with no
  /// upgrades reaches the castle with runners to spare (a wider margin on
  /// the first levels). Trims patrols first, then the Guardian's retinue
  /// (never below 25), and as a last resort turns a gate into a bigger boost.
  static void _keepWinnable(List<LevelEvent> events, int id) {
    final need = id <= 3 ? 24 : 10;
    bool trim(bool Function(LevelEvent) can, int by) {
      final i = events.lastIndexWhere(can);
      if (i < 0) return false;
      final e = events[i];
      events[i] = LevelEvent(
        at: e.at,
        kind: e.kind,
        value: e.value - by,
        lane: e.lane,
      );
      return true;
    }

    var boosted = 0;
    for (var guard = 0; guard < 300 && _bestFinish(events) < need; guard++) {
      if (trim((e) => e.kind == LevelEventKind.patrol && e.value > 2, 1)) {
        continue;
      }
      if (trim((e) => e.kind == LevelEventKind.boss && e.value >= 28, 3)) {
        continue;
      }
      final gates = [
        for (var i = 0; i < events.length; i++)
          if (events[i].kind == LevelEventKind.gate) i,
      ];
      if (boosted >= gates.length) break;
      final g = events[gates[boosted++]];
      events[gates[boosted - 1]] = LevelEvent(
        at: g.at,
        kind: g.kind,
        value: 0,
        label: '×3',
        altLabel: g.altLabel == '×3' ? '+20' : g.altLabel,
        lane: g.lane,
      );
    }
  }

  static LevelDefinition create(int requestedLevel) {
    final id = math.max(1, requestedLevel);
    final seed = id * 7919 + 37;
    final rng = math.Random(seed);
    final boss = id % 5 == 0;
    // Ramps every 6 levels (was 10) so the challenge builds sooner.
    final difficulty = (1 + (id - 1) ~/ 6).clamp(1, 14);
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
    final patrolCount = math.min(gateCount + 1, 3 + difficulty ~/ 2);
    const patrolLanes = [-.65, 0.0, .65];
    for (var i = 0; i < patrolCount; i++) {
      final at = .1725 + i * .125;
      if (at >= .70) break;
      final squadCount = (3 + rng.nextInt(4) + difficulty * 2 ~/ 3).clamp(
        3,
        16,
      );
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
    // Every level ends with the big Guardian and its retinue in front of the
    // castle; every 5th level brings a stronger one.
    events.add(
      LevelEvent(
        at: .76,
        kind: LevelEventKind.boss,
        value: boss ? 50 + difficulty * 16 : 32 + difficulty * 12,
        lane: 0,
      ),
    );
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
    _keepWinnable(events, id);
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
