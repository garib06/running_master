# Release Checklist

- [ ] Confirm PlayReferral package registration and cold/warm referral links for `com.running.master`.
- [ ] Keep the Run & Raid upload keystore in `android/app/upload-keystore.jks` and set `storeFile=app/upload-keystore.jks` in the ignored `android/key.properties`.
- [ ] Check that the release APK signer matches the registered Run & Raid upload certificate.
- [ ] Confirm TopOn app and placement credentials through existing configuration.
- [x] Run `dart format lib test`, `flutter analyze --no-pub`, and `flutter test`.
- [x] Build `flutter build apk --debug`.
- [ ] Install and verify the debug APK on an Android device.
- [ ] Verify portrait/cutout layouts, steering, offline play, progress, and pause/resume.
- [ ] Verify TopOn test placement/referral without repeatedly showing production ads.
- [ ] Profile crowd load and memory on low/mid-range hardware.
- [ ] Finish work listed in `IMPLEMENTATION_PROGRESS.md` before production claims.
