import 'dart:math';

import 'package:running_master/game/game_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('easy progression', () {
    test('keeps early tower gaps wide and narrows gradually', () {
      expect(GameConfig.gapFor(0), 228);
      expect(GameConfig.gapFor(10), 226);
      expect(GameConfig.gapFor(150), 212);
      expect(GameConfig.gapFor(500), GameConfig.minimumGap);
    });

    test('limits tower speed to the configured arcade range', () {
      expect(GameConfig.speedFor(0), GameConfig.initialPipeSpeed);
      expect(GameConfig.speedFor(1000), GameConfig.maxPipeSpeed);
      for (var score = 1; score <= 150; score++) {
        expect(
          GameConfig.speedFor(score),
          greaterThanOrEqualTo(GameConfig.initialPipeSpeed),
        );
        expect(
          GameConfig.speedFor(score),
          lessThanOrEqualTo(GameConfig.maxPipeSpeed),
        );
      }
    });

    test('caps a long frame step so a hitch cannot cause a large jump', () {
      final physics = PlayerPhysics();
      physics.flap();
      physics.step(1);
      expect(physics.velocity, closeTo(-330, .001));
      physics.step(1);
      expect(physics.velocity, closeTo(-295, .001));
    });

    test('places each tower within the playable gap bounds', () {
      final obstacles = ObstacleManager(random: Random(3));
      final pipe = obstacles.create(
        x: 360,
        playableTop: 0,
        playableBottom: 735,
        gapSize: GameConfig.gapFor(0),
        previousCenter: 330,
        speed: GameConfig.speedFor(0),
      );
      expect(pipe.x, 360);
      expect(pipe.gapCenter - pipe.gapSize / 2, greaterThan(0));
      expect(pipe.gapCenter + pipe.gapSize / 2, lessThan(735));
    });
  });
}
