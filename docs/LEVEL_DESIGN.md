# Level Design

`LevelGenerator.create(id)` produces deterministic seeded definitions for any positive ID. Every fifth level is a boss encounter. Each level includes gate pairs, lane-targeted hazards, coins, periodic diamonds, one enemy/boss, and a finish reward pickup. Themes rotate every ten levels.

Validation checks ID, duration, sorted normalized event positions, gate labels, and minimum gate count. Route reachability and reaction-time checks are future work.
