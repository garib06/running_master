import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/audio/runner_audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements SfxBackend {
  final List<String> loaded = [];
  final List<({String asset, double volume, int maxVoices})> played = [];
  final List<bool> muteCalls = [];
  bool initialised = false;
  bool disposed = false;
  bool failInit = false;

  @override
  Future<void> init() async {
    if (failInit) throw StateError('no audio device');
    initialised = true;
  }

  @override
  Future<void> load(String asset) async => loaded.add(asset);

  @override
  void play(String asset, {required double volume, required int maxVoices}) =>
      played.add((asset: asset, volume: volume, maxVoices: maxVoices));

  @override
  void setMuted(bool muted) => muteCalls.add(muted);

  @override
  void dispose() => disposed = true;
}

void main() {
  late _FakeBackend backend;
  late RunnerAudioService audio;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backend = _FakeBackend();
    audio = RunnerAudioService.withBackend(backend);
    await audio.init();
  });

  test('every Sfx has a cue with a sane config', () {
    for (final sfx in Sfx.values) {
      final cue = sfxCues[sfx];
      expect(cue, isNotNull, reason: '$sfx has no cue');
      expect(cue!.asset, startsWith('assets/audio/sfx/'));
      expect(cue.volume, inInclusiveRange(0, 1));
      expect(cue.maxVoices, switch (sfx) {
        Sfx.balloonPop => 4,
        Sfx.firework => 3,
        _ => 2,
      });
    }
  });

  test('init preloads every distinct cue asset once', () {
    final assets = {for (final cue in sfxCues.values) cue.asset};
    expect(backend.initialised, isTrue);
    expect(backend.loaded, unorderedEquals(assets));
  });

  test('init survives a failing backend and play stays silent', () async {
    final broken = _FakeBackend()..failInit = true;
    final service = RunnerAudioService.withBackend(broken);
    await service.init();
    expect(broken.loaded, isEmpty);
    service.playCoin();
  });

  test('wrappers keep the legacy volumes', () {
    audio
      ..playBalloonPop()
      ..playCoin()
      ..playGate(positive: true)
      ..playGate(positive: false)
      ..playButton()
      ..playVictory()
      ..playCastleCaptureStart()
      ..playCastleCaptured()
      ..playDefeat();
    expect(backend.played.map((p) => p.volume), [
      closeTo(.76, 1e-9),
      .52,
      .58,
      .52,
      .55,
      .72,
      .72,
      .82,
      .65,
    ]);
    expect(backend.played.first.asset, 'assets/audio/sfx/balloon_pop.wav');
  });

  test('balloon pop honours its 55 ms cooldown (boss shares it)', () async {
    audio
      ..playBalloonPop()
      ..playBalloonPop(boss: true)
      ..playBalloonPop();
    expect(backend.played, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    audio.playBalloonPop(boss: true);
    expect(backend.played, hasLength(2));
    expect(backend.played.last.volume, closeTo(.95, 1e-9));
  });

  test('coin honours its 90 ms cooldown', () async {
    audio
      ..playCoin()
      ..playCoin();
    expect(backend.played, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    audio.playCoin();
    expect(backend.played, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    audio.playCoin();
    expect(backend.played, hasLength(2));
  });

  test('castle capture start honours its 900 ms cooldown', () async {
    audio
      ..playCastleCaptureStart()
      ..playCastleCaptureStart();
    expect(backend.played, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 950));
    audio.playCastleCaptureStart();
    expect(backend.played, hasLength(2));
  });

  test('uncooled cues play every time', () {
    audio
      ..playButton()
      ..playButton()
      ..playButton();
    expect(backend.played, hasLength(3));
  });

  test('nothing plays while sound is disabled', () async {
    await audio.setSoundEnabled(false);
    for (final sfx in Sfx.values) {
      audio.play(sfx);
    }
    expect(backend.played, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('running_master.sound_enabled'), isFalse);
  });

  test('inactive app mutes, plays nothing, and resume restores', () {
    audio.setAppActive(false);
    expect(backend.muteCalls, [true]);
    for (final sfx in Sfx.values) {
      audio.play(sfx);
    }
    expect(backend.played, isEmpty);

    audio.setAppActive(true);
    expect(backend.muteCalls, [true, false]);
    audio.playButton();
    expect(backend.played, hasLength(1));
  });

  test('saved preference is restored on init', () async {
    SharedPreferences.setMockInitialValues({
      'running_master.sound_enabled': false,
    });
    final service = RunnerAudioService.withBackend(_FakeBackend());
    await service.init();
    expect(service.soundEnabled, isFalse);
  });

  test('dispose releases the backend', () {
    audio.dispose();
    expect(backend.disposed, isTrue);
  });
}
