import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/crowd_formation.dart';
import 'package:running_master/game/runner_art.dart';
import 'package:running_master/game/world_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled multi-atlases decode and every frame fits its atlas texture',
    () async {
      final art = RunnerArt();
      await art.ready;
      addTearDown(art.images.clearCache);

      expect(art.atlases.length, greaterThanOrEqualTo(8));
      expect(art.roadTile.width, 256);
      expect(art.roadTile.height, 256);

      for (final entry in art.clips.entries) {
        final clip = entry.value;
        // Character and castle sheets load on demand (checked below).
        if (!art.atlases.containsKey(clip.atlas)) continue;
        final atlasImage = art.atlasFor(entry.key);
        expect(clip.frames, isNotEmpty, reason: entry.key);
        expect(clip.fps, greaterThan(0), reason: entry.key);
        for (final rect in clip.frames) {
          expect(
            rect.left,
            greaterThanOrEqualTo(1),
            reason: '${entry.key} left pad',
          );
          expect(
            rect.top,
            greaterThanOrEqualTo(1),
            reason: '${entry.key} top pad',
          );
          expect(
            rect.right,
            lessThanOrEqualTo(atlasImage.width - 1),
            reason: '${entry.key} right pad',
          );
          expect(
            rect.bottom,
            lessThanOrEqualTo(atlasImage.height - 1),
            reason: '${entry.key} bottom pad',
          );
        }
      }

      for (final skinPrefix in [for (final c in art.characters) c.prefix]) {
        for (final action in [
          'run',
          'idle',
          'idle_front',
          'attack',
          'attack_left',
          'fall',
          'cheer',
        ]) {
          expect(
            art.clips.containsKey('$skinPrefix$action'),
            isTrue,
            reason: '$skinPrefix$action',
          );
        }
      }

      for (final requiredClip in [
        'enemy',
        'enemy_idle',
        'enemy_attack',
        'enemy_fall',
        'enemy_swell',
        'boss',
        'boss_attack',
        'boss_swell',
        'castle_facade',
        'castle_interior',
        'castle_door_left',
        'castle_door_right',
        'gate_post',
        'gate_add',
        'gate_mul',
        'gate_bad',
        'coin',
        'diamond',
        'home_pedestal',
        'dust_puff',
        'burst',
        'pop_ring',
        'confetti',
        'sparkle',
        'runner_shadow',
        'crown',
        'lantern_glow',
        'enemy_attack_right',
      ]) {
        expect(
          art.clips.containsKey(requiredClip),
          isTrue,
          reason: requiredClip,
        );
      }

      // Every character has a looping Home pose and a Store turntable.
      for (final c in art.characters) {
        expect(art.clips['${c.prefix}idle_front']!.loop, isTrue);
        expect(art.clips['${c.prefix}spin']!.frames, hasLength(16));
        expect(art.clips['portrait_${c.id}'], isNotNull, reason: c.id);
      }
      for (final image in art.atlases.values) {
        expect(image.width, lessThanOrEqualTo(4096));
        expect(image.height, lessThanOrEqualTo(4096));
      }
    },
  );

  test('animation order follows elapsed time and non-looping clips clamp at last frame', () async {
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
    final swell = art.clips['enemy_swell']!;
    expect(swell.indexAt(100), swell.frames.length - 1);
  });

  group('directional run sheets', () {
    late RunnerArt art;
    setUpAll(() async {
      art = RunnerArt();
      await art.ready;
      await art.loadCharacter('guard');
    });
    tearDownAll(() => art.images.clearCache());

    /// Alpha-weighted x centroid of the head band (top 30% of the body),
    /// relative to the frame centre, averaged over a clip.
    Future<double> headShift(String clipName) async {
      final clip = art.clips[clipName]!;
      final atlas = art.atlasFor(clipName);
      final bytes = (await atlas.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      var total = 0.0;
      for (final r in clip.frames) {
        var top = -1;
        var bottom = -1;
        for (var y = r.top.toInt(); y < r.bottom.toInt(); y++) {
          for (var x = r.left.toInt(); x < r.right.toInt(); x++) {
            if (bytes.getUint8((y * atlas.width + x) * 4 + 3) > 128) {
              if (top < 0) top = y;
              bottom = y;
              break;
            }
          }
        }
        final bandEnd = top + ((bottom - top) * .3).round();
        var sum = 0.0;
        var weight = 0.0;
        for (var y = top; y <= bandEnd; y++) {
          for (var x = r.left.toInt(); x < r.right.toInt(); x++) {
            final a = bytes.getUint8((y * atlas.width + x) * 4 + 3) / 255;
            sum += a * (x - r.center.dx);
            weight += a;
          }
        }
        total += weight > 0 ? sum / weight / r.width : 0;
      }
      return total / clip.frames.length;
    }

    test('every skin has a 360-degree set (16 run headings, 8 idle and '
        'attack headings) in its own atlas, at one fixed cell size', () {
      for (final prefix in ['', 'guard_']) {
        final own = art.atlasFor('${prefix}run_d00');
        final period =
            art.clips['${prefix}run_d00']!.frames.length /
            art.clips['${prefix}run_d00']!.fps;
        final names = [
          ...CrowdFormation.clipNames(prefix, 'run'),
          for (final kind in ['idle', 'attack'])
            for (final (d, n) in CrowdFormation.clipNames(prefix, kind).indexed)
              if (d.isEven) n,
          '${prefix}fall',
          '${prefix}cheer',
        ];
        for (final name in names) {
          final clip = art.clips[name];
          expect(clip, isNotNull, reason: name);
          expect(identical(art.atlasFor(name), own), isTrue, reason: name);
          for (final f in clip!.frames) {
            // No per-frame fitting: a runner is the same size every frame.
            expect(f.width, 120, reason: name);
            expect(f.height, 144, reason: name);
          }
          if (name.contains('run_d')) {
            expect(clip.frames.length, 12, reason: name);
            expect(clip.frames.length / clip.fps, closeTo(period, .01));
          }
        }
        // Skins never share a runner atlas, so a crowd batches into one.
        if (prefix.isNotEmpty) {
          expect(identical(own, art.atlasFor('run_d00')), isFalse);
        }
      }
    });

    test('enemies have the same 360-degree set in the enemy atlas', () {
      final enemyAtlas = art.atlasFor('enemy_run_d08');
      for (final name in [
        ...CrowdFormation.clipNames('enemy_', 'run'),
        'enemy_idle_d08',
        'enemy_attack_d08',
        'enemy_run_front',
        'enemy_idle_front',
        'enemy_fall',
        'enemy_swell',
        'enemy',
      ]) {
        expect(art.clips[name], isNotNull, reason: name);
        expect(identical(art.atlasFor(name), enemyAtlas), isTrue);
      }
    });

    test('runner frames sit on a fully transparent background', () async {
      final atlas = art.atlasFor('guard_run_d00');
      final data = (await atlas.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      int alphaAt(int x, int y) => data.getUint8((y * atlas.width + x) * 4 + 3);
      for (final name in [
        ...CrowdFormation.clipNames('guard_', 'run'),
        'guard_fall',
        'guard_cheer',
      ]) {
        for (final f in art.clips[name]!.frames) {
          final x0 = f.left.round(), y0 = f.top.round();
          final x1 = f.right.round() - 1, y1 = f.bottom.round() - 1;
          for (var k = 0; k < 120; k += 7) {
            expect(alphaAt(x0 + k, y0), 0, reason: name);
            expect(alphaAt(x0 + k, y1), 0, reason: name);
            expect(alphaAt(x0, y0 + k), 0, reason: name);
            expect(alphaAt(x1, y0 + k), 0, reason: name);
          }
        }
      }
    });

    test(
      'left/right sheets actually lean the runner toward the heading',
      () async {
        for (final prefix in ['', 'guard_']) {
          final left = await headShift('${prefix}run_left');
          final back = await headShift('${prefix}run_back');
          final right = await headShift('${prefix}run_right');
          expect(left, lessThan(back - .02), reason: '${prefix}left');
          expect(right, greaterThan(back + .02), reason: '${prefix}right');
        }
        final eLeft = await headShift('enemy_run_left');
        final eFront = await headShift('enemy_run_front');
        final eRight = await headShift('enemy_run_right');
        expect(eLeft, lessThan(eFront - .02));
        expect(eRight, greaterThan(eFront + .02));
      },
    );
  });

  group('generated worlds', () {
    late RunnerArt art;
    setUpAll(() async {
      art = RunnerArt();
      await art.ready;
    });
    tearDownAll(() => art.images.clearCache());

    test('7 painted worlds in level order with every asset', () async {
      expect(art.worlds.map((w) => w.id).toList(), [
        for (final t in WorldTheme.all) t.id,
      ]);
      for (var i = 0; i < art.worlds.length; i++) {
        final world = (await art.loadWorld(i))!;
        final info = world.info;
        expect(world.backdrop.width, info.backdropWidth);
        expect(world.backdrop.height, info.backdropHeight);
        expect(info.horizonY, inExclusiveRange(0, info.backdropHeight));
        expect(world.backdrop.height, greaterThan(world.backdrop.width));
        expect(world.atlas.width, lessThanOrEqualTo(2048));
        expect(world.atlas.height, lessThanOrEqualTo(2048));
        for (final key in [
          'tree_a',
          'tree_b',
          'tree_c',
          'building_a',
          'building_b',
          'small_a',
          'small_b',
          'lamp',
          'banner',
        ]) {
          expect(info.prop(key), isNotNull, reason: '${info.id} $key');
        }
        expect(info.glow, isNotNull);

        // Road tile wraps vertically: top and bottom rows nearly match.
        final road = world.road;
        final bytes = (await road.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var diff = 0;
        for (var x = 0; x < road.width; x++) {
          for (var c = 0; c < 3; c++) {
            final top = bytes.getUint8(x * 4 + c);
            final bottom = bytes.getUint8(
              ((road.height - 1) * road.width + x) * 4 + c,
            );
            diff += (top - bottom).abs();
          }
        }
        expect(diff / (road.width * 3), lessThan(24), reason: info.id);

        // Every scenery sprite keeps a fully transparent 1px border.
        final atlasBytes = (await world.atlas.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int alphaAt(int x, int y) =>
            atlasBytes.getUint8((y * world.atlas.width + x) * 4 + 3);
        for (final clip in info.clips.values) {
          final r = clip.frames.first;
          final l = r.left.toInt(), t = r.top.toInt();
          final rr = r.right.toInt() - 1, b = r.bottom.toInt() - 1;
          for (var x = l; x <= rr; x++) {
            expect(alphaAt(x, t), 0, reason: '${info.id} top');
            expect(alphaAt(x, b), 0, reason: '${info.id} bottom');
          }
          for (var y = t; y <= b; y++) {
            expect(alphaAt(l, y), 0, reason: '${info.id} left');
            expect(alphaAt(rr, y), 0, reason: '${info.id} right');
          }
        }
      }
    });

    test('world index follows the level and never repeats back to back', () {
      for (var level = 1; level < 40; level++) {
        expect(WorldTheme.indexForLevel(level), (level - 1) % 7);
        expect(
          WorldTheme.indexForLevel(level),
          isNot(WorldTheme.indexForLevel(level + 1)),
        );
      }
      expect(WorldTheme.count, 7);
      expect(WorldTheme.forLevel(1).id, 'bay');
      expect(WorldTheme.forLevel(7).id, 'starry');
      expect(WorldTheme.forLevel(8).id, 'bay');
    });
  });
}
