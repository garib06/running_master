# Level Completion Reward Ads

Add an optional x2 Collect action to the level completion screen. It doubles the coins collected during that level after a shared interstitial closes. PID referred players also see that same interstitial placement when they press Next.

## In scope

- Add an x2 Collect button to the level completion screen.
- Show an ad when either a PID referred player or a normal player taps x2 Collect.
- Show an ad for PID referred players when they tap Next; retain direct Next behavior for normal players.
- Use one interstitial placement for both x2 Collect and PID-only Next.
- Track coins collected during the current level; after the x2 interstitial closes, add that same amount again to the persistent coin balance.
- Allow one x2 claim per completed level; prevent duplicate taps or ad callbacks from paying twice.
- If the x2 ad is unavailable, keep the coins already earned, show a retry message, and leave Next available.
- If the PID-only Next ad is unavailable, skip the ad and continue to the next level.
- Do not count the seeded debug PID (`test_debug_pid_v3`) as a real referral for the PID-only Next ad flow.
- Use the same interstitial placement for the PID-only Next action.
- Preserve the existing level advancement behavior.

## Current implementation

- Level completion currently shows Congratulations, the level number, an animated bird, and one Next button.
- `PlayReferralService.getPIDFromStoredReferrer()` exposes a PID. Debug mode seeds `test_debug_pid_v3`; this sample must not qualify as a real referral for the PID-only Next ad flow.
- The project depends on `secmtp_sdk: 1.0.18` (TopOn/AnyThink). Its app ID/key are configured; one shared interstitial placement ID is supplied through a Dart define.
- The level completion handler currently advances and resets the next level immediately when `showNextLevel()` runs.
- Each pickup currently adds one coin directly to the persistent balance; there is no per-level coin counter or level-clear coin reward yet.

## Open questions

- None currently. The interstitial placement ID must be supplied before ads can load.

## Implementation breakdown

1. **Use one TopOn interstitial placement.** Initialize the SDK once and use the same placement for x2 Collect and PID-only Next. Handle load, no-fill, close, and show-failure callbacks.
2. **Track coins per level.** Increment a level-only counter alongside each existing coin award, reset it when a fresh level begins, and keep the existing wallet persistence. On interstitial close, add the captured level count once; guard against duplicate callbacks and repeated taps.
3. **Add x2 Collect to the completion screen.** Show loading while the interstitial loads, grant the extra coins after it closes, show a retry message on no-fill/failure, and leave Next enabled.
4. **Gate Next ads by real referral.** Exclude `test_debug_pid_v3` from PID eligibility. Normal users advance directly. Real PID users use the shared interstitial; if it is unavailable, advance immediately.
5. **Validate the integrated flow.** Run formatting, Flutter analysis, existing tests, and Android build validation. Check that coins persist, x2 cannot be claimed twice for one completed level, and ad failures never trap the player. Live ad serving remains unverified until real TopOn app/placement configuration is supplied.

## Deferred

- Supply the single TopOn interstitial placement ID before live ads can load.
