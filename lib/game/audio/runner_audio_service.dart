import 'dart:async';

import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

/// Pooled, throttled sound-effects manager backed by `flame_audio`.
class RunnerAudioService {
  RunnerAudioService._();

  static final RunnerAudioService instance = RunnerAudioService._();
  static const String _prefKey = 'running_master.sound_enabled';
  static const List<String> _sfxNames = [
    'balloon_pop',
    'coin_pickup',
    'button',
    'milestone',
    'game_over',
    'hit',
    'castle_capture_start',
    'castle_captured',
  ];

  final Map<String, AudioPool> _pools = {};
  final ValueNotifier<bool> soundEnabledListenable = ValueNotifier<bool>(true);
  final Stopwatch _popCooldown = Stopwatch();
  final Stopwatch _coinCooldown = Stopwatch();
  final Stopwatch _castleStartCooldown = Stopwatch();

  bool _initialized = false;
  bool _initializing = false;
  bool _appActive = true;

  bool get soundEnabled => soundEnabledListenable.value;

  Future<void> init() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    try {
      try {
        final prefs = await SharedPreferences.getInstance();
        soundEnabledListenable.value = prefs.getBool(_prefKey) ?? true;
      } catch (_) {}

      try {
        await FlameAudio.audioCache.loadAll([
          for (final name in _sfxNames) 'sfx/$name.wav',
        ]);
      } catch (_) {
        // Audio remains safely optional in headless/test runs.
      }

      for (final name in _sfxNames) {
        try {
          _pools[name] = await FlameAudio.createPool(
            'sfx/$name.wav',
            minPlayers: 1,
            maxPlayers: name == 'balloon_pop' ? 4 : 2,
          );
        } catch (_) {}
      }
      _initialized = true;
    } finally {
      _initializing = false;
    }
  }

  Future<void> setSoundEnabled(bool enabled) async {
    if (soundEnabledListenable.value == enabled) return;
    soundEnabledListenable.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, enabled);
    } catch (_) {}
  }

  void setAppActive(bool active) {
    _appActive = active;
  }

  void playBalloonPop({bool boss = false}) {
    if (!soundEnabled || !_appActive) return;
    if (_popCooldown.isRunning && _popCooldown.elapsedMilliseconds < 55) {
      return;
    }
    _popCooldown
      ..reset()
      ..start();
    _play('balloon_pop', volume: boss ? .95 : .76);
  }

  void playCoin() {
    if (!soundEnabled || !_appActive) return;
    if (_coinCooldown.isRunning && _coinCooldown.elapsedMilliseconds < 90) {
      return;
    }
    _coinCooldown
      ..reset()
      ..start();
    _play('coin_pickup', volume: .52);
  }

  void playGate({required bool positive}) {
    if (!soundEnabled || !_appActive) return;
    _play(positive ? 'milestone' : 'hit', volume: positive ? .58 : .52);
  }

  void playButton() {
    if (!soundEnabled || !_appActive) return;
    _play('button', volume: .55);
  }

  void playVictory() {
    if (!soundEnabled || !_appActive) return;
    _play('milestone', volume: .72);
  }

  void playCastleCaptureStart() {
    if (!soundEnabled || !_appActive) return;
    if (_castleStartCooldown.isRunning &&
        _castleStartCooldown.elapsedMilliseconds < 900) {
      return;
    }
    _castleStartCooldown
      ..reset()
      ..start();
    _play('castle_capture_start', volume: .72);
  }

  void playCastleCaptured() {
    if (!soundEnabled || !_appActive) return;
    _play('castle_captured', volume: .82);
  }

  void playDefeat() {
    if (!soundEnabled || !_appActive) return;
    _play('game_over', volume: .65);
  }

  void _play(String name, {required double volume}) {
    unawaited(_dispatch(name, volume));
  }

  Future<void> _dispatch(String name, double volume) async {
    try {
      final pool = _pools[name];
      if (pool != null) {
        await pool.start(volume: volume);
      } else {
        await FlameAudio.play('sfx/$name.wav', volume: volume);
      }
    } catch (_) {
      // Headless tests and restricted audio devices remain uninterrupted.
    }
  }
}
