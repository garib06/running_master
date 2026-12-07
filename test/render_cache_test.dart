import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:running_master/game/flame/baked_labels.dart';
import 'package:running_master/game/flame/render_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ui.Image bake() => BakedImageCache.bakeImage(
    4,
    4,
    1,
    (c) => c.drawRect(
      const Rect.fromLTWH(0, 0, 4, 4),
      Paint()..color = const Color(0xffff0000),
    ),
  );

  test('baked image cache reuses hits and disposes evicted images', () {
    final cache = BakedImageCache<int>(capacity: 2);
    var bakes = 0;
    ui.Image make() {
      bakes++;
      return bake();
    }

    final a = cache.obtain(1, make);
    expect(identical(cache.obtain(1, make), a), isTrue);
    cache.obtain(2, make);
    cache.obtain(1, make); // 1 is now most recent
    cache.obtain(3, make); // evicts 2
    expect(bakes, 3);
    expect(cache.length, 2);
    cache.obtain(2, make);
    expect(bakes, 4);
    cache.clear();
    expect(cache.length, 0);
    expect(a.debugDisposed, isTrue);
  });

  test('perspective strip sizes buffers and indices per strip', () {
    final strip = PerspectiveStrip(rows: 24, strips: 2);
    expect(strip.vertexCount, 25 * 2 * 2);
    expect(strip.positions.length, strip.vertexCount * 2);
    expect(strip.indices.length, 24 * 6 * 2);
    expect(
      strip.indices.reduce((a, b) => a > b ? a : b),
      strip.vertexCount - 1,
    );
    strip.setRow(1, 3, 10, 20, 30, 40, -1, 1, 5);
    final i = (25 + 3) * 4;
    expect(strip.positions.sublist(i, i + 4), [10, 20, 30, 40]);
    expect(strip.texCoords.sublist(i, i + 4), [-1, 5, 1, 5]);
  });

  test('count badges reuse baked bubbles while the number changes', () {
    final labels = BakedLabels();
    addTearDown(labels.dispose);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var n = 10; n < 100; n++) {
      labels.drawBadge(
        canvas,
        const Size(390, 844),
        text: '$n',
        rawPoint: const Offset(200, 400),
        fontSize: 22,
        pulse: (n % 5) / 5,
      );
    }
    // 90 different numbers, same colour and width bucket: one bubble.
    expect(labels.cachedBadgeCount, 1);
    labels.drawBadge(
      canvas,
      const Size(390, 844),
      text: '12',
      rawPoint: const Offset(200, 400),
      fontSize: 22,
      enemy: true,
    );
    expect(labels.cachedBadgeCount, 2);
    for (var i = 0; i < 20; i++) {
      labels.drawGateLabel(
        canvas,
        text: '+10',
        center: const Offset(100, 300),
        fontSize: 14.0 + i,
      );
    }
    expect(labels.cachedGateCount, 1);
    recorder.endRecording().dispose();
  });
}
