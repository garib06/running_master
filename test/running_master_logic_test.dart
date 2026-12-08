import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';

void main() {
  group('gate arithmetic', () {
    test('applies integer operations and clamps losses at zero', () {
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 10,
          label: '+10',
        ).applyTo(10),
        20,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 0,
          label: '×3',
        ).applyTo(10),
        30,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 0,
          label: '÷3',
        ).applyTo(10),
        3,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 0,
          label: '-50',
        ).applyTo(10),
        0,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 1000000,
          label: '+100',
        ).applyTo(1000000),
        1000000,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 18,
          label: '+18',
        ).applyTo(10),
        28,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 0,
          label: '×5',
        ).applyTo(10),
        50,
      );
      expect(
        const LevelEvent(
          at: 0,
          kind: LevelEventKind.gate,
          value: 0,
          label: '-12',
        ).applyTo(20),
        8,
      );
    });
  });

  group('two-step math gates', () {
    LevelEvent gate(String label) =>
        LevelEvent(at: 0, kind: LevelEventKind.gate, value: 0, label: label);

    test('apply left to right and never drop below zero', () {
      expect(gate('×3-10').applyTo(10), 20);
      expect(gate('+10×2').applyTo(10), 40);
      expect(gate('-4×3').applyTo(10), 18);
      expect(gate('÷2+20').applyTo(9), 24);
      expect(gate('-15×4').applyTo(10), 0);
      expect(gate('×2-12').applyTo(5), 0);
      expect(LevelEvent.isCompound('×3-10'), isTrue);
      expect(LevelEvent.isCompound('×3'), isFalse);
      expect(LevelEvent.isCompound('-10'), isFalse);
    });

    test('single-step gates keep their arithmetic', () {
      expect(gate('×3').applyTo(10), 30);
      expect(gate('÷3').applyTo(10), 3);
      expect(gate('-12').applyTo(20), 8);
    });
  });

  group('level generation', () {
    test('every level ends with the Guardian, the biggest fight', () {
      for (var id = 1; id <= 60; id++) {
        final d = LevelGenerator.create(id);
        final combat = d.events
            .where(
              (e) =>
                  e.kind == LevelEventKind.patrol ||
                  e.kind == LevelEventKind.enemy ||
                  e.kind == LevelEventKind.boss,
            )
            .toList();
        expect(combat.last.kind, LevelEventKind.boss, reason: 'level $id');
        expect(
          combat.where((e) => e.kind == LevelEventKind.boss),
          hasLength(1),
          reason: 'level $id',
        );
        expect(combat.last.value, greaterThanOrEqualTo(25), reason: '$id');
        for (final p in combat.take(combat.length - 1)) {
          expect(p.value, lessThan(combat.last.value), reason: 'level $id');
        }
      }
    });

    test('every level is winnable with the right gates and no upgrades', () {
      for (var id = 1; id <= 100; id++) {
        var crowd = 10;
        for (final e in LevelGenerator.create(id).events) {
          if (e.kind == LevelEventKind.gate) {
            final a = e.applyChoice(crowd, alternate: false);
            final b = e.applyChoice(crowd, alternate: true);
            crowd = a > b ? a : b;
          } else if (e.kind == LevelEventKind.patrol ||
              e.kind == LevelEventKind.boss) {
            crowd -= e.value;
          }
        }
        expect(crowd, greaterThanOrEqualTo(10), reason: 'level $id');
      }
    });

    test('two-step math gates appear from level 3 and grow more common', () {
      int compounds(int from, int to) {
        var n = 0;
        for (var id = from; id <= to; id++) {
          for (final g in LevelGenerator.create(
            id,
          ).events.where((e) => e.kind == LevelEventKind.gate)) {
            if (LevelEvent.isCompound(g.label) ||
                LevelEvent.isCompound(g.altLabel!)) {
              n++;
            }
          }
        }
        return n;
      }

      expect(compounds(1, 2), 0);
      expect(compounds(3, 100), greaterThan(60));
      expect(compounds(61, 100), greaterThan(compounds(3, 22)));
    });

    test('creates 100 valid deterministic level definitions with patrol squads and varied random math', () {
      final seenOps = <String>{};
      for (var id = 1; id <= 100; id++) {
        final first = LevelGenerator.create(id);
        final second = LevelGenerator.create(id);
        expect(first.isValid, isTrue, reason: 'level $id');
        expect(first.world, second.world);
        expect(first.duration, second.duration);
        expect(
          first.events.map(
            (event) => (event.at, event.kind, event.label, event.value),
          ),
          second.events.map(
            (event) => (event.at, event.kind, event.label, event.value),
          ),
        );
        expect(first.bossLevel, id % 5 == 0);
        expect(
          first.events.where((e) => e.kind == LevelEventKind.hazard),
          isEmpty,
          reason: 'level $id should replace hazards with patrol squads',
        );
        expect(
          first.events.where((e) => e.kind == LevelEventKind.patrol),
          isNotEmpty,
          reason: 'level $id should include patrol enemies between poles',
        );
        for (final gate in first.events.where(
          (e) => e.kind == LevelEventKind.gate,
        )) {
          seenOps.add(gate.label);
          seenOps.add(gate.altLabel!);
          final hasPositive =
              gate.label.startsWith('+') ||
              gate.label.startsWith('×') ||
              gate.altLabel!.startsWith('+') ||
              gate.altLabel!.startsWith('×');
          expect(
            hasPositive,
            isTrue,
            reason: 'level $id gate ${gate.label}/${gate.altLabel}',
          );
        }
      }
      expect(seenOps.length, greaterThan(15));
      expect(
        seenOps.any((l) => l.startsWith('×5') || l.startsWith('×4')),
        isTrue,
      );
      expect(seenOps.any((l) => l.startsWith('÷')), isTrue);
      expect(seenOps.any((l) => l.startsWith('-')), isTrue);
    });
  });

  test('many gates are a big gamble: a harsh cut beside a big boost', () {
    final harsh = RegExp(r'^(÷([3-9]|10)|-([2-9]\d))');
    final big = RegExp(r'^(×[3-5]|\+([4-9]\d)|×2\+20|×3\+10)');
    var gates = 0;
    var gambles = 0;
    for (var l = 1; l <= 60; l++) {
      for (final e in LevelGenerator.create(
        l,
      ).events.where((e) => e.kind == LevelEventKind.gate)) {
        gates++;
        final sides = [e.label, e.altLabel!];
        if (sides.any(harsh.hasMatch) && sides.any(big.hasMatch)) gambles++;
      }
    }
    expect(gambles / gates, greaterThan(.25), reason: '$gambles of $gates');
  });

  test('the Guardian is a big fight from the first level', () {
    for (var l = 1; l <= 60; l++) {
      final boss = LevelGenerator.create(l).events
          .lastWhere((e) => e.kind == LevelEventKind.boss);
      expect(boss.value, greaterThanOrEqualTo(40), reason: 'level $l');
    }
  });

  test('coins and diamonds are collected across the whole crowd width', () {
    final single = RunningMasterGame.pickupReach(1);
    final crowd = RunningMasterGame.pickupReach(80);
    expect(single, closeTo(.90, 1e-9));
    // A big crowd spanning most of the road reaches a pickup on the far lane.
    expect(crowd, greaterThan(.65 * RunningMasterGame.laneWidth));
  });
}
