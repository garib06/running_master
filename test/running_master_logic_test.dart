import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/levels/level_definition.dart';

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

  group('level generation', () {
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
}
