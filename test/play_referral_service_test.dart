import 'package:running_master/utils/play_referral_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('real referral PID detection', () {
    test('rejects missing and sample debug PIDs', () {
      expect(PlayReferralService.isRealReferralPID(null), isFalse);
      expect(PlayReferralService.isRealReferralPID(''), isFalse);
      expect(
        PlayReferralService.isRealReferralPID('test_debug_pid_v3'),
        isFalse,
      );
    });

    test('accepts a non-empty real PID', () {
      expect(PlayReferralService.isRealReferralPID('partner-42'), isTrue);
      expect(PlayReferralService.isRealReferralPID(' partner-42 '), isTrue);
    });
  });
}
