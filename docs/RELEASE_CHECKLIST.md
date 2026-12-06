# Release Checklist

- [ ] Confirm PlayReferral package registration and cold/warm referral links for `com.running.master`.
- [ ] Manually delete remaining old `android/key.properties` and `android/app/upload-keystore.jks`; the execution policy rejected automated deletion.
- [ ] Add a new keystore plus local `android/key.properties`.
- [ ] Confirm TopOn app and placement credentials through existing configuration.
- [x] Run `dart format lib test`, `flutter analyze --no-pub`, and `flutter test`.
- [x] Build `flutter build apk --debug`.
- [ ] Install and verify the debug APK on an Android device.
- [ ] Verify portrait/cutout layouts, steering, offline play, progress, and pause/resume.
- [ ] Verify TopOn test placement/referral without repeatedly showing production ads.
- [ ] Profile crowd load and memory on low/mid-range hardware.
- [ ] Finish work listed in `IMPLEMENTATION_PROGRESS.md` before production claims.
