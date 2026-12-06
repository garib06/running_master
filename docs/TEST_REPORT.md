# Test Report

## Results

- `dart format lib test`: passed.
- `flutter analyze --no-pub`: passed with no issues.
- `flutter test`: passed (10 tests).
- Added coverage: gate arithmetic bounds and deterministic validity of levels 1–100, including boss cadence.
- `flutter build apk --debug`: passed. Artifact: `build/app/outputs/flutter-apk/app-debug.apk`.
- Not verified: device gameplay/layout, performance, TopOn runtime behavior, and PlayReferral cold/warm links.
