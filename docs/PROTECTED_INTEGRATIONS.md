# Protected Integrations

| File | Role | Change |
| --- | --- | --- |
| `lib/utils/topon_ads_service.dart` | TopOn init/interstitial | None |
| `lib/utils/play_referral_service.dart` | Install-referrer attribution | None |
| `lib/utils/level_postback_service.dart` | Existing attributed postback | None; no new mapping assumed |
| `android/build.gradle.kts` | TopOn Maven repositories | None |
| `android/app/build.gradle.kts` | TopOn runtime dependencies | Namespace/signing only; dependencies retained |
| `android/app/src/main/AndroidManifest.xml` | Android app declaration/permissions | Display label changed; SDK entries retained |

TopOn initializes once at startup and the referral fetch remains. Existing Flappy Bird ad/postback UI flows were not copied because gameplay event semantics are ambiguous. No new postbacks are emitted.

External follow-up: register/update PlayReferral for `com.running.master`, add new TopOn values via existing configuration, and replace the old signing files with new credentials.
