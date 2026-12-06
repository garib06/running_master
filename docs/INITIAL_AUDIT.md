# Initial Repository Audit

- Flutter/Dart with Flame, SharedPreferences, flame_audio, `secmtp_sdk`, and `play_install_referrer`; no additional dependencies were added.
- No `.git` directory is present at this workspace path, so Git status/baseline is unavailable.
- Original active game was FlitFizz/Flappy Bird in `lib/game/flappy_game.dart`, exposed by `lib/main.dart`.
- TopOn: `lib/utils/topon_ads_service.dart`; referral: `lib/utils/play_referral_service.dart`; existing postback: `lib/utils/level_postback_service.dart`.
- TopOn repositories/dependencies are in `android/build.gradle.kts` and `android/app/build.gradle.kts`. They are retained.
- Previous Android namespace/application ID was `com.shape.matchgame`; activity package matched. App label was FlitFizz.
- Old ignored local signing files remain at `android/key.properties` and `android/app/upload-keystore.jks`. Contents were not read or exposed. The shell policy blocked deletion; manually remove them. Gradle rejects the old upload keystore filename and legacy alias for release signing.
- Existing Flappy Bird images/audio/source remain pending cleanup review. Test imports were migrated and runner logic tests were added; compatible legacy game-configuration and utility tests pass.
- PlayReferral dashboard package registration must be checked for `com.running.master`. TopOn IDs/configuration were not changed.
