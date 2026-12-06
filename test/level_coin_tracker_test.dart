import 'package:running_master/utils/level_coin_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LevelCoinTracker', () {
    test('returns the collected level coins as one bonus only', () {
      final tracker = LevelCoinTracker();
      tracker.recordPickup();
      tracker.recordPickup();
      tracker.recordPickup();

      expect(tracker.collected, 3);
      expect(tracker.claimDoubleBonus(), 3);
      expect(tracker.claimDoubleBonus(), 0);
    });

    test('starts a fresh claim window when reset', () {
      final tracker = LevelCoinTracker();
      tracker.recordPickup();
      tracker.claimDoubleBonus();
      tracker.reset();

      expect(tracker.collected, 0);
      expect(tracker.bonusClaimed, isFalse);
      tracker.recordPickup();
      expect(tracker.claimDoubleBonus(), 1);
    });
  });
}
