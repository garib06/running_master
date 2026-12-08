import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every sound effect the game can trigger.
enum Sfx {
  balloonPop,
  coin,
  gatePositive,
  gateNegative,
  button,
  victory,
  castleCaptureStart,
  castleCaptured,
  defeat,
  doorOpen,
  crowdCheer,
  fanfare,
  firework,
}

/// Static description of one sound effect.
class SfxCue {
  const SfxCue(
    this.asset, {
    required this.volume,
    this.cooldownMs = 0,
    this.maxVoices = 2,
  });

  /// Flutter asset key of the preloaded WAV.
  final String asset;

  /// Base playback volume (0..1), multiplied by the per-call scale.
  final double volume;

  /// Minimum gap between two plays of this cue; 0 means no throttling.
  final int cooldownMs;

  /// Maximum simultaneous voices of this cue's audio source.
  final int maxVoices;
}

const String _sfxDir = 'assets/audio/sfx';

/// Single source of truth for every sound effect.
const Map<Sfx, SfxCue> sfxCues = {
  Sfx.balloonPop: SfxCue(
    '$_sfxDir/balloon_pop.wav',
    volume: 1,
    cooldownMs: 55,
    maxVoices: 4,
  ),
  Sfx.coin: SfxCue('$_sfxDir/coin_pickup.wav', volume: .52, cooldownMs: 90),
  Sfx.gatePositive: SfxCue('$_sfxDir/milestone.wav', volume: .58),
  Sfx.gateNegative: SfxCue('$_sfxDir/hit.wav', volume: .52),
  Sfx.button: SfxCue('$_sfxDir/button.wav', volume: .55),
  Sfx.victory: SfxCue('$_sfxDir/milestone.wav', volume: .72),
  Sfx.castleCaptureStart: SfxCue(
    '$_sfxDir/castle_capture_start.wav',
    volume: .72,
    cooldownMs: 900,
  ),
  Sfx.castleCaptured: SfxCue('$_sfxDir/castle_captured.wav', volume: .82),
  Sfx.defeat: SfxCue('$_sfxDir/game_over.wav', volume: .65),
  Sfx.doorOpen: SfxCue('$_sfxDir/door_open.wav', volume: .7, cooldownMs: 800),
  Sfx.crowdCheer: SfxCue(
    '$_sfxDir/crowd_cheer.wav',
    volume: .62,
    cooldownMs: 800,
  ),
  Sfx.fanfare: SfxCue('$_sfxDir/fanfare.wav', volume: .66, cooldownMs: 800),
  Sfx.firework: SfxCue(
    '$_sfxDir/firework.wav',
    volume: .5,
    cooldownMs: 220,
    maxVoices: 3,
  ),
};

/// Low-level audio engine used by [RunnerAudioService]; swappable in tests.
abstract interface class SfxBackend {
  Future<void> init();
  Future<void> load(String asset);
  void play(String asset, {required double volume, required int maxVoices});
  void setMuted(bool muted);
  void dispose();
}

/// `flutter_soloud` (FFI, native mixer) backend: preloaded sources, no
/// method-channel hop per play.
class SoLoudSfxBackend implements SfxBackend {
  final Map<String, AudioSource> _sources = {};

  SoLoud get _soloud => SoLoud.instance;

  @override
  Future<void> init() async {
    if (_soloud.isInitialized) return;
    await _soloud.init();
  }

  @override
  Future<void> load(String asset) async {
    if (_sources.containsKey(asset)) return;
    _sources[asset] = await _soloud.loadAsset(asset);
  }

  @override
  void play(String asset, {required double volume, required int maxVoices}) {
    final source = _sources[asset];
    if (source == null) return;
    if (source.handles.length >= maxVoices) return;
    _soloud.play(source, volume: volume);
  }

  @override
  void setMuted(bool muted) {
    if (!_soloud.isInitialized) return;
    _soloud.setGlobalVolume(muted ? 0 : 1);
  }

  @override
  void dispose() {
    _sources.clear();
    if (_soloud.isInitialized) _soloud.deinit();
  }
}

/// Preloaded, throttled sound-effects manager.
class RunnerAudioService {
  RunnerAudioService._(this._backend);

  /// Builds an isolated service around [backend] for tests.
  @visibleForTesting
  RunnerAudioService.withBackend(SfxBackend backend) : _backend = backend;

  static final RunnerAudioService instance = RunnerAudioService._(
    SoLoudSfxBackend(),
  );
  static const String _prefKey = 'running_master.sound_enabled';

  final SfxBackend _backend;
  final ValueNotifier<bool> soundEnabledListenable = ValueNotifier<bool>(true);
  final Map<Sfx, Stopwatch> _lastPlayed = {};

  Future<void>? _initFuture;
  bool _appActive = true;

  bool get soundEnabled => soundEnabledListenable.value;

  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      soundEnabledListenable.value = prefs.getBool(_prefKey) ?? true;
    } catch (_) {}

    try {
      await _backend.init();
    } catch (_) {
      // Audio stays optional in headless/test runs and on broken devices.
      return;
    }
    for (final asset in {for (final cue in sfxCues.values) cue.asset}) {
      try {
        await _backend.load(asset);
      } catch (_) {}
    }
    if (!_appActive) _setMuted(true);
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
    if (_appActive == active) return;
    _appActive = active;
    _setMuted(!active);
  }

  /// Releases the native engine. The service can be re-initialised later.
  void dispose() {
    _initFuture = null;
    _lastPlayed.clear();
    try {
      _backend.dispose();
    } catch (_) {}
  }

  /// Plays [sfx] unless sound is off, the app is backgrounded, or the cue is
  /// still cooling down. Never blocks the caller.
  void play(Sfx sfx, {double volumeScale = 1}) {
    if (!soundEnabled || !_appActive) return;
    final cue = sfxCues[sfx]!;
    if (cue.cooldownMs > 0) {
      final watch = _lastPlayed[sfx];
      if (watch != null && watch.elapsedMilliseconds < cue.cooldownMs) return;
      (_lastPlayed[sfx] ??= Stopwatch())
        ..reset()
        ..start();
    }
    try {
      _backend.play(
        cue.asset,
        volume: (cue.volume * volumeScale).clamp(0.0, 1.0),
        maxVoices: cue.maxVoices,
      );
    } catch (_) {
      // Restricted audio devices must never interrupt gameplay.
    }
  }

  void playBalloonPop({bool boss = false}) =>
      play(Sfx.balloonPop, volumeScale: boss ? .95 : .76);

  void playCoin() => play(Sfx.coin);

  void playGate({required bool positive}) =>
      play(positive ? Sfx.gatePositive : Sfx.gateNegative);

  void playButton() => play(Sfx.button);

  void playVictory() => play(Sfx.victory);

  void playCastleCaptureStart() => play(Sfx.castleCaptureStart);

  void playCastleCaptured() => play(Sfx.castleCaptured);

  void playDefeat() => play(Sfx.defeat);

  void _setMuted(bool muted) {
    try {
      _backend.setMuted(muted);
    } catch (_) {}
  }
}
