import 'dart:convert';
import 'dart:ui';

import 'package:flame/cache.dart';
import 'package:flutter/services.dart';

class ArtClip {
  ArtClip(Map<String, dynamic> data)
    : fps = (data['fps'] as num).toDouble(),
      loop = data['loop'] as bool,
      anchor = Offset(
        (data['anchor'][0] as num).toDouble(),
        (data['anchor'][1] as num).toDouble(),
      ),
      frames = (data['frames'] as List)
          .map((frame) {
            final values = (frame as List)
                .cast<num>()
                .map((n) => n.toDouble())
                .toList();
            return Rect.fromLTWH(values[0], values[1], values[2], values[3]);
          })
          .toList(growable: false);

  final double fps;
  final bool loop;
  final Offset anchor;
  final List<Rect> frames;

  int indexAt(double seconds) {
    final index = (seconds * fps).floor().clamp(0, 0x7fffffff);
    return loop ? index % frames.length : index.clamp(0, frames.length - 1);
  }
}

class RunnerArt {
  static const root = 'assets/generated/';
  final Images images = Images(prefix: root);
  final Paint paint = Paint()..filterQuality = FilterQuality.medium;
  late final Image atlas;
  late final Image roadAtlas;
  late final Image sceneryAtlas;
  late final ArtClip sceneryAnimation;
  late final ArtClip roadAnimation;
  late final Map<String, ArtClip> clips;
  late final List<String> backgrounds;
  late final Future<void> ready = _load();

  Future<void> _load() async {
    final data = jsonDecode(
      await rootBundle.loadString('${root}metadata/animations.json'),
    ) as Map<String, dynamic>;
    final entries = (data['clips'] as Map<String, dynamic>)
        .cast<String, Map<String, dynamic>>();
    clips = entries.map((name, raw) => MapEntry(name, ArtClip(raw)));
    backgrounds = (data['backgrounds'] as List).cast<String>();
    atlas = await images.load(entries.values.first['atlas'] as String);
    final road = data['road'] as Map<String, dynamic>;
    roadAnimation = ArtClip({
      'fps': road['fps'],
      'loop': true,
      'anchor': [0, 0],
      'frames': road['frames'],
    });
    roadAtlas = await images.load(road['atlas'] as String);
    final scenery = data['scenery'] as Map<String, dynamic>;
    sceneryAnimation = ArtClip({
      ...scenery,
      'loop': true,
      'anchor': [0, 0],
    });
    sceneryAtlas = await images.load(scenery['atlas'] as String);
  }

  Future<Image> background(int level) async {
    await ready;
    return images.load(backgrounds[((level - 1) ~/ 10) % backgrounds.length]);
  }

  void drawScenery(Canvas canvas, Rect destination, double seconds) {
    _drawLayer(canvas, sceneryAtlas, sceneryAnimation, destination, seconds);
  }

  void drawRoad(Canvas canvas, Rect destination, double seconds) {
    _drawLayer(canvas, roadAtlas, roadAnimation, destination, seconds);
  }

  void drawRoadLayer(Canvas canvas, Rect destination, double seconds) {
    _drawLayer(canvas, roadAtlas, roadAnimation, destination, seconds);
  }

  void _drawLayer(
    Canvas canvas,
    Image sheet,
    ArtClip clip,
    Rect destination,
    double seconds,
  ) {
    final position = seconds * clip.fps;
    final index = position.floor() % clip.frames.length;
    final blend = position - position.floor();
    roadPaint.color = const Color(0xffffffff);
    canvas.drawImageRect(sheet, clip.frames[index], destination, roadPaint);
    roadPaint.color = Color.fromRGBO(255, 255, 255, blend);
    canvas.drawImageRect(
      sheet,
      clip.frames[(index + 1) % clip.frames.length],
      destination,
      roadPaint,
    );
    roadPaint.color = const Color(0xffffffff);
  }

  final Paint roadPaint = Paint()..filterQuality = FilterQuality.low;

  void draw(
    Canvas canvas,
    String name,
    double seconds,
    Offset ground,
    double size,
  ) {
    final clip = clips[name]!;
    canvas.drawImageRect(
      atlas,
      clip.frames[clip.indexAt(seconds)],
      Rect.fromLTWH(
        ground.dx - size * clip.anchor.dx,
        ground.dy - size * clip.anchor.dy,
        size,
        size,
      ),
      paint,
    );
  }
}
