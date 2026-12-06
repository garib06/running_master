import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:secmtp_sdk/at_index.dart';

enum InterstitialResult { unavailable, closed }

/// TopOn wrapper using one interstitial placement for all game ad actions.
/// Missing placement configuration disables ads safely without blocking play.
class TopOnAdsService {
  TopOnAdsService._();

  static final TopOnAdsService instance = TopOnAdsService._();

  static const _appId = String.fromEnvironment(
    'TOPON_APP_ID',
    defaultValue: 'h6b13d83cb1f8c',
  );
  static const _appKey = String.fromEnvironment(
    'TOPON_APP_KEY',
    defaultValue: 'ae0af6ee3cec249083f11d1ac248933fe',
  );
  static const _placementId = String.fromEnvironment(
    'TOPON_INTERSTITIAL_PLACEMENT_ID',
    defaultValue: 'n6b13d9f2d696f',
  );

  bool _initialized = false;
  Future<void>? _initialization;

  bool get _hasAppConfig => _appId.isNotEmpty && _appKey.isNotEmpty;
  bool get isConfigured => _hasAppConfig && _placementId.isNotEmpty;

  Future<void> initialize() async {
    if (_initialized || !_hasAppConfig || kIsWeb) return;
    final existing = _initialization;
    if (existing != null) return existing;
    final pending = _initializeOnce();
    _initialization = pending;
    try {
      await pending;
    } finally {
      _initialization = null;
    }
  }

  Future<void> _initializeOnce() async {
    try {
      await ATInitManger.initSDK(appidStr: _appId, appidkeyStr: _appKey);
      await ATInitManger.start();
      _initialized = true;
    } catch (error) {
      debugPrint('TopOn initialization unavailable: $error');
    }
  }

  /// Both x2 Collect and PID-only Next use this same single ad placement.
  Future<InterstitialResult> showInterstitial() async {
    if (!isConfigured) return InterstitialResult.unavailable;
    await initialize();
    if (!_initialized) return InterstitialResult.unavailable;

    final loaded = Completer<bool>();
    final closed = Completer<InterstitialResult>();
    final subscription = ATListenerManager.interstitialEventHandler.listen((
      event,
    ) {
      if (event.placementID != _placementId) return;
      switch (event.interstatus) {
        case InterstitialStatus.interstitialAdDidFinishLoading:
          if (!loaded.isCompleted) loaded.complete(true);
        case InterstitialStatus.interstitialAdFailToLoadAD:
        case InterstitialStatus.interstitialFailedToShow:
        case InterstitialStatus.interstitialDidFailToPlayVideo:
          if (!loaded.isCompleted) loaded.complete(false);
          if (!closed.isCompleted) {
            closed.complete(InterstitialResult.unavailable);
          }
        case InterstitialStatus.interstitialAdDidClose:
          if (!closed.isCompleted) {
            closed.complete(InterstitialResult.closed);
          }
        default:
          break;
      }
    });

    try {
      await ATInterstitialManager.loadInterstitialAd(
        placementID: _placementId,
        extraMap: const <String, Object?>{},
      );
      if (!await loaded.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () => false,
      )) {
        return InterstitialResult.unavailable;
      }
      if (!await ATInterstitialManager.hasInterstitialAdReady(
        placementID: _placementId,
      )) {
        return InterstitialResult.unavailable;
      }
      await ATInterstitialManager.showInterstitialAd(placementID: _placementId);
      return await closed.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => InterstitialResult.unavailable,
      );
    } catch (error) {
      debugPrint('TopOn interstitial unavailable: $error');
      return InterstitialResult.unavailable;
    } finally {
      await subscription.cancel();
    }
  }
}
