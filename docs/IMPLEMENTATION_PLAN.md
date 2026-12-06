# Implementation Plan

1. Audit repository and SDK touchpoints. Done; see `INITIAL_AUDIT.md`.
2. Migrate identity and remove old local signing material. Identity is done; deletion was blocked by shell policy.
3. Replace active Flappy Bird entry point while retaining SDK services. Done for app entry; legacy source/assets remain.
4. Add Canvas pseudo-3D runner, drag steering, crowd, gates/hazards/pickups/enemy events, and persistence. Initial slice implemented.
5. Add 100+ deterministic generated levels and validation. Implemented as generated definitions, not authored JSON.
6. Implement detailed battles/bosses, individual collisions, economy breadth, skins/kingdom, audio/settings. Remaining.
7. Add/repair tests and verify builds/performance. Remaining.

This is a playable foundation, not the complete production scope in the master prompt. Per-unit swept collision, full combat, authored environment assets, skins, kingdom, boss attack patterns, full audio, and measured performance remain outstanding.
