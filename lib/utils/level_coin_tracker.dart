/// Tracks coin pickups made during the current level completion attempt.
///
/// Pickups are already added to the persistent wallet as they happen. This
/// tracker only calculates the optional extra payout after the interstitial.
class LevelCoinTracker {
  int _collected = 0;
  bool _bonusClaimed = false;

  int get collected => _collected;
  bool get bonusClaimed => _bonusClaimed;

  void recordPickup() {
    _collected++;
  }

  /// Returns the same-level coin amount once, or zero for later claims.
  int claimDoubleBonus() {
    if (_bonusClaimed) return 0;
    _bonusClaimed = true;
    return _collected;
  }

  void reset() {
    _collected = 0;
    _bonusClaimed = false;
  }
}
