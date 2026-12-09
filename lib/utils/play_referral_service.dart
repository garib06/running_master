import 'package:flutter/foundation.dart';
import 'package:play_install_referrer/play_install_referrer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads and persists Google Play install-referrer data for attribution.
class PlayReferralService {
  PlayReferralService._();

  static const _installReferrerKey = 'install_referrer';
  static const _clickTimestampKey = 'install_referrer_click_timestamp';
  static const _installBeginTimestampKey = 'install_begin_timestamp';
  static const _instantParamKey = 'install_instant_param';

  static const _pidKey = 'pid';
  static const _gidKey = 'gid';
  static const _uidKey = 'uid';
  static const _versionKey = 'version';

  static const _debugPidKey = 'debug_pid';
  static const _debugGidKey = 'debug_gid';
  static const _debugUidKey = 'debug_uid';
  static const _debugVersionKey = 'debug_version';

  static const _debugDefaults = <String, String>{
    _debugPidKey: 'test_debug_pid_v3',
    _debugGidKey: '<YOUR_GAME_ID>',
    _debugUidKey: '09c272fe-6de3-4ebf-bf29-1d0e1cf79e67',
    _debugVersionKey: '1',
  };

  static Future<void> fetchAndSaveInstallReferrer() async {
    final preferences = await SharedPreferences.getInstance();

    if (kDebugMode) {
      for (final entry in _debugDefaults.entries) {
        final value = preferences.getString(entry.key);
        if (value == null || value.isEmpty) {
          await preferences.setString(entry.key, entry.value);
        }
      }
      return;
    }

    try {
      final details = await PlayInstallReferrer.installReferrer;
      final referrer = details.installReferrer ?? '';

      await preferences.setString(_installReferrerKey, referrer);
      await preferences.setInt(
        _clickTimestampKey,
        details.referrerClickTimestampSeconds,
      );
      await preferences.setInt(
        _installBeginTimestampKey,
        details.installBeginTimestampSeconds,
      );
      await preferences.setString(
        _instantParamKey,
        details.googlePlayInstantParam.toString(),
      );

      for (final param in const [_pidKey, _gidKey, _uidKey, _versionKey]) {
        final value = _extractParam(referrer, param);
        if (value != null) {
          await preferences.setString(param, value);
        }
      }
    } catch (_) {
      // Referrer access is best-effort and must never interrupt app startup.
    }
  }

  static Future<void> setDebugOverrides({
    String? pid,
    String? gid,
    String? uid,
    String? version,
  }) async {
    if (!kDebugMode) return;

    final preferences = await SharedPreferences.getInstance();
    final values = <String, String?>{
      _debugPidKey: pid,
      _debugGidKey: gid,
      _debugUidKey: uid,
      _debugVersionKey: version,
    };
    for (final entry in values.entries) {
      final value = entry.value;
      if (value != null) {
        await preferences.setString(entry.key, value);
      }
    }
  }

  static Future<void> clearDebugOverrides() async {
    if (!kDebugMode) return;

    final preferences = await SharedPreferences.getInstance();
    for (final key in _debugDefaults.keys) {
      await preferences.remove(key);
    }
  }

  static Future<String?> getStoredInstallReferrer() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_installReferrerKey);
  }

  static Future<String?> getPIDFromStoredReferrer() =>
      _getStoredParam(_pidKey, _debugPidKey);

  /// Returns only a PID found in real stored referrer data, never a debug seed.
  static Future<String?> getRealPIDFromStoredReferrer() async {
    final preferences = await SharedPreferences.getInstance();
    final referrer = preferences.getString(_installReferrerKey) ?? '';
    return _realStoredPid(preferences, referrer);
  }

  static String? _realStoredPid(
    SharedPreferences preferences,
    String referrer,
  ) {
    final pid =
        _extractParam(referrer, _pidKey) ?? preferences.getString(_pidKey);
    return isRealReferralPID(pid) ? pid!.trim() : null;
  }

  /// A real PID is enough to attribute a level completion.
  static Future<ReferralAttribution?> getRealAttribution() async {
    final preferences = await SharedPreferences.getInstance();
    final referrer = preferences.getString(_installReferrerKey) ?? '';
    String? optionalId(String key, String debugKey) {
      final value = (_extractParam(referrer, key) ?? preferences.getString(key))
          ?.trim();
      if (value == null || value.isEmpty || value == _debugDefaults[debugKey]) {
        return null;
      }
      return value;
    }

    final pid = _realStoredPid(preferences, referrer);
    if (pid == null) return null;
    return ReferralAttribution(
      pid: pid,
      uid: optionalId(_uidKey, _debugUidKey),
      gid: optionalId(_gidKey, _debugGidKey),
    );
  }

  @visibleForTesting
  static bool isRealReferralPID(String? pid) {
    final value = pid?.trim();
    return value != null &&
        value.isNotEmpty &&
        value != _debugDefaults[_debugPidKey];
  }

  static Future<String?> getGIDFromStoredReferrer() =>
      _getStoredParam(_gidKey, _debugGidKey);

  static Future<String?> getUIDFromStoredReferrer() =>
      _getStoredParam(_uidKey, _debugUidKey);

  static Future<String?> getVersionFromStoredReferrer() =>
      _getStoredParam(_versionKey, _debugVersionKey);

  static Future<String?> _getStoredParam(String key, String debugKey) async {
    final preferences = await SharedPreferences.getInstance();

    if (kDebugMode) {
      final debugValue = preferences.getString(debugKey);
      if (debugValue != null && debugValue.isNotEmpty) return debugValue;
    }

    final cachedValue = preferences.getString(key);
    if (cachedValue != null && cachedValue.isNotEmpty) return cachedValue;

    final referrer = await getStoredInstallReferrer();
    if (referrer == null || referrer.isEmpty) return null;

    final value = _extractParam(referrer, key);
    if (value != null) {
      await preferences.setString(key, value);
    }
    return value;
  }

  static String? _extractParam(String referrer, String param) {
    final pattern = RegExp('(?:^|[?&])${RegExp.escape(param)}=([^&#]+)');
    return pattern.firstMatch(referrer)?.group(1);
  }
}

class ReferralAttribution {
  const ReferralAttribution({required this.pid, this.uid, this.gid});

  final String pid;
  final String? uid;
  final String? gid;
}
