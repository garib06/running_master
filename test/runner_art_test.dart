import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/runner_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled atlases decode and every frame fits its texture', () async {
    final art = RunnerArt();
    await art.ready;
    addTearDown(art.images.clearCache);
    for (final entry in art.clips.entries) {
      final clip = entry.value;
      expect(clip.frames, isNotEmpty, reason: entry.key);
      expect(clip.fps, greaterThan(0));
      for (final rect in clip.frames) {
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(art.atlas.width));
        expect(rect.bottom, lessThanOrEqualTo(art.atlas.height));
      }
    }
    for (var i = 0; i < 8; i++) {
      final image = await art.background(i * 10 + 1);
      expect(image.height, greaterThan(image.width));
    }
  });

  test(
    'animation order follows elapsed time and opening holds its last frame',
    () async {
      final art = RunnerArt();
      await art.ready;
      addTearDown(art.images.clearCache);
      final run = art.clips['run']!;
      for (var i = 0; i < run.frames.length; i++) {
        expect(run.indexAt((i + .25) / run.fps), i);
      }
      expect(run.indexAt((run.frames.length + .25) / run.fps), 0);
      final opening = art.clips['castle_open']!;
      expect(opening.indexAt(100), opening.frames.length - 1);
    },
  );
}
