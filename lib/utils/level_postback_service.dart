import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'play_referral_service.dart';

class LevelPostbackService {
  LevelPostbackService._();

  static const _endpoint = String.fromEnvironment(
    'POSTBACK_API_URL',
    defaultValue: 'https://v2.adzrewards.com/api/postback',
  );
  static const _secretKey = String.fromEnvironment(
    'POSTBACK_SECRET_KEY',
    defaultValue: 'India@2026',
  );

  /// Sends one completion event using the install's real referral attribution.
  static Future<void> reportVictory(int levelNumber) async {
    if (kIsWeb) return;
    try {
      final attribution = await PlayReferralService.getRealAttribution();
      if (attribution == null) return;
      await _sendLevelCompletion(
        attribution: attribution,
        levelNumber: levelNumber,
        adEvent: 'level_complete',
      );
    } catch (error) {
      debugPrint('Level completion attribution unavailable: $error');
    }
  }

  static Future<bool> _sendLevelCompletion({
    required ReferralAttribution attribution,
    required int levelNumber,
    required String adEvent,
  }) async {
    final uri = Uri.tryParse(_endpoint);
    if (_secretKey.isEmpty || uri == null || uri.scheme != 'https') {
      return false;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'secretKey': _secretKey,
            'pid': attribution.pid,
            'uid': ?attribution.uid,
            'gid': ?attribution.gid,
            'level_number': levelNumber,
            'metadata': {'source': 'run_and_raid_mobile', 'ad_event': adEvent},
          }),
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      await response.drain<void>().timeout(const Duration(seconds: 8));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (error) {
      debugPrint('Level completion postback failed: $error');
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
