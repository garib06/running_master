# SDK Integration Verification

Static source audit only; runtime verification remains pending.

- TopOn Dart service, identifiers, placement behavior, package version, repositories, and app dependencies were retained.
- TopOn initialization remains a single startup call.
- PlayReferral service and install-referrer startup fetch were retained.
- Existing postback service remains, but no new game completion mapping is emitted pending contract confirmation.
- Android identity migration may require PlayReferral dashboard registration for `com.running.master`.
