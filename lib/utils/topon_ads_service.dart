import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:secmtp_sdk/at_index.dart';

enum VictoryAdResult { unavailable, dismissed, completed }

enum _AdEvent { loaded, failed, completed, closed, ignored }

/// TopOn video placements for victory actions.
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

  static const _rewardedPlacementId = String.fromEnvironment(
    'TOPON_REWARDED_PLACEMENT_ID',
  );
  static const availabilityTimeout = Duration(seconds: 5);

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

  Future<VictoryAdResult> showInterstitial() => _showVideo(
    placement: _placementId,
    events: () => ATListenerManager.interstitialEventHandler
        .where((event) => event.placementID == _placementId)
        .map(
          (event) => switch (event.interstatus) {
            InterstitialStatus.interstitialAdDidFinishLoading =>
              _AdEvent.loaded,
            InterstitialStatus.interstitialAdFailToLoadAD ||
            InterstitialStatus.interstitialFailedToShow ||
            InterstitialStatus.interstitialDidFailToPlayVideo =>
              _AdEvent.failed,
            InterstitialStatus.interstitialAdDidEndPlaying =>
              _AdEvent.completed,
            InterstitialStatus.interstitialAdDidClose => _AdEvent.closed,
            _ => _AdEvent.ignored,
          },
        ),
    ready: () =>
        ATInterstitialManager.hasInterstitialAdReady(placementID: _placementId),
    load: () => ATInterstitialManager.loadInterstitialAd(
      placementID: _placementId,
      extraMap: const <String, Object?>{},
    ),
    show: () =>
        ATInterstitialManager.showInterstitialAd(placementID: _placementId),
  );

  Future<VictoryAdResult> showRewarded() => _showVideo(
    placement: _rewardedPlacementId,
    events: () => ATListenerManager.rewardedVideoEventHandler
        .where((event) => event.placementID == _rewardedPlacementId)
        .map(
          (event) => switch (event.rewardStatus) {
            RewardedStatus.rewardedVideoDidFinishLoading => _AdEvent.loaded,
            RewardedStatus.rewardedVideoDidFailToLoad ||
            RewardedStatus.rewardedVideoDidFailToPlay => _AdEvent.failed,
            RewardedStatus.rewardedVideoDidRewardSuccess => _AdEvent.completed,
            RewardedStatus.rewardedVideoDidClose => _AdEvent.closed,
            _ => _AdEvent.ignored,
          },
        ),
    ready: () =>
        ATRewardedManager.rewardedVideoReady(placementID: _rewardedPlacementId),
    load: () => ATRewardedManager.loadRewardedVideo(
      placementID: _rewardedPlacementId,
      extraMap: const <String, Object?>{},
    ),
    show: () =>
        ATRewardedManager.showRewardedVideo(placementID: _rewardedPlacementId),
  );

  Future<VictoryAdResult> _showVideo({
    required String placement,
    required Stream<_AdEvent> Function() events,
    required Future<bool> Function() ready,
    required Future<Object?> Function() load,
    required Future<Object?> Function() show,
  }) async {
    if (placement.isEmpty || kIsWeb) return VictoryAdResult.unavailable;
    final elapsed = Stopwatch()..start();
    Duration remaining() => availabilityTimeout - elapsed.elapsed;
    StreamSubscription<_AdEvent>? subscription;
    try {
      await initialize().timeout(remaining());
      if (!_initialized) return VictoryAdResult.unavailable;

      final loaded = Completer<bool>();
      final result = Completer<VictoryAdResult>();
      var showing = false;
      var earned = false;
      subscription = events().listen((event) {
        switch (event) {
          case _AdEvent.loaded:
            if (!loaded.isCompleted) loaded.complete(true);
          case _AdEvent.failed:
            if (!loaded.isCompleted) loaded.complete(false);
            if (showing && !result.isCompleted) {
              result.complete(VictoryAdResult.unavailable);
            }
          case _AdEvent.completed:
            if (showing) earned = true;
          case _AdEvent.closed:
            if (showing && !result.isCompleted) {
              result.complete(
                earned ? VictoryAdResult.completed : VictoryAdResult.dismissed,
              );
            }
          case _AdEvent.ignored:
            break;
        }
      });

      if (!await ready().timeout(remaining())) {
        await load().timeout(remaining());
        if (!await loaded.future.timeout(remaining()) ||
            !await ready().timeout(remaining())) {
          return VictoryAdResult.unavailable;
        }
      }
      if (remaining() <= Duration.zero) return VictoryAdResult.unavailable;
      showing = true;
      unawaited(
        show().then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            if (!result.isCompleted) {
              result.complete(VictoryAdResult.unavailable);
            }
          },
        ),
      );
      return await result.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => VictoryAdResult.dismissed,
      );
    } catch (error) {
      debugPrint('TopOn video unavailable: $error');
      return VictoryAdResult.unavailable;
    } finally {
      await subscription?.cancel();
    }
  }
}
