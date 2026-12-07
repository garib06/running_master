import 'dart:convert';
import 'dart:ui';

import 'package:flame/cache.dart';
import 'package:flutter/services.dart';

class ArtClip {
  ArtClip(Map<String, dynamic> data)
    : atlas = data['atlas'] as String,
      fps = (data['fps'] as num).toDouble(),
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

  final String atlas;
  final double fps;
  final bool loop;
  final Offset anchor;
  final List<Rect> frames;

  int indexAt(double seconds) {
    final safeSeconds = seconds < 0 ? 0.0 : seconds;
    final index = (safeSeconds * fps).floor().clamp(0, 0x7fffffff);
    return loop ? index % frames.length : index.clamp(0, frames.length - 1);
  }
}

class RunnerArt {
  static const root = 'assets/generated/';
  final Images images = Images(prefix: root);
  final Paint paint = Paint()..filterQuality = FilterQuality.medium;

  final Map<String, Image> atlases = {};
  late final Image atlas;
  late final Image roadTile;
  late final Map<String, ArtClip> clips;
  late final List<WorldInfo> worlds;
  late final Future<void> ready = _load();

  // Loaded worlds (at most [_keepWorlds]); the most recently requested last.
  static const int _keepWorlds = 2;
  final Map<int, Future<WorldArt>> _worldLoads = {};
  final Map<int, WorldArt> _loadedWorlds = {};
  final List<int> _worldOrder = [];

  /// Most recently finished world (used while another one is still loading).
  WorldArt? lastWorld;

  Future<void> _load() async {
    final data = jsonDecode(
      await rootBundle.loadString('${root}metadata/animations.json'),
    ) as Map<String, dynamic>;
    final entries = (data['clips'] as Map<String, dynamic>)
        .cast<String, Map<String, dynamic>>();
    clips = entries.map((name, raw) => MapEntry(name, ArtClip(raw)));
    worlds = [
      for (final (i, w) in ((data['worlds'] as List?) ?? const []).indexed)
        WorldInfo(i, w as Map<String, dynamic>),
    ];

    final atlasPaths = <String>{
      for (final p in (data['atlases'] as List?) ?? const []) p as String,
      for (final clip in clips.values) clip.atlas,
    };
    final roadTilePath =
        (data['road_tile'] as String?) ?? 'atlases/road_tile.png';

    await Future.wait([
      for (final path in atlasPaths)
        images.load(path).then((img) => atlases[path] = img),
      images.load(roadTilePath).then((img) => roadTile = img),
    ]);

    // Default atlas: the classic Blue skin's runner sheet.
    atlas =
        atlases[clips['run']?.atlas] ??
        atlases['atlases/players_blue.png'] ??
        atlases.values.first;
  }

  Image atlasFor(String clipName) {
    final clip = clips[clipName];
    if (clip == null) return atlas;
    return atlases[clip.atlas] ?? atlas;
  }

  String skinPrefix(String selectedSkin) => switch (selectedSkin) {
    'Mint' => 'mint_',
    'Gold' => 'gold_',
    'Violet' => 'violet_',
    _ => '',
  };

  /// The world [index] if it is loaded, otherwise the last loaded one.
  WorldArt? worldOrFallback(int index) => _loadedWorlds[index] ?? lastWorld;

  /// Loads (once) the backdrop, ground/road/wall tiles and scenery atlas of
  /// world [index]. Only the [_keepWorlds] most recently requested worlds stay
  /// in memory.
  Future<WorldArt?> loadWorld(int index) async {
    await ready;
    if (worlds.isEmpty) return null;
    return _loadWorld(index % worlds.length);
  }

  Future<WorldArt> _loadWorld(int i) {
    _worldOrder
      ..remove(i)
      ..add(i);
    final pending = _worldLoads[i];
    if (pending != null) return pending;
    final info = worlds[i];
    final future = () async {
      final loaded = await Future.wait([
        images.load(info.backdrop),
        images.load(info.ground),
        images.load(info.road),
        images.load(info.roadWall),
        images.load(info.atlas),
      ]);
      final art = WorldArt(
        info,
        backdrop: loaded[0],
        ground: loaded[1],
        road: loaded[2],
        roadWall: loaded[3],
        atlas: loaded[4],
      );
      if (!_worldOrder.contains(i)) return art; // evicted while loading
      _warmUpload(loaded);
      _loadedWorlds[i] = art;
      lastWorld = art;
      _evictWorlds();
      return art;
    }();
    _worldLoads[i] = future;
    return future;
  }

  /// Draws each image once into a 1x1 offscreen picture so the GPU upload
  /// happens now (while loading) instead of in the first gameplay frames.
  static void _warmUpload(List<Image> images) {
    // Tests dispose images on teardown; only checkable with asserts on.
    var disposed = false;
    assert(() {
      disposed = images.any((img) => img.debugDisposed);
      return true;
    }());
    if (disposed) return;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint();
    for (final img in images) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        const Rect.fromLTWH(0, 0, 1, 1),
        paint,
      );
    }
    final picture = recorder.endRecording();
    picture.toImageSync(1, 1).dispose();
    picture.dispose();
  }

  void _evictWorlds() {
    while (_worldOrder.length > _keepWorlds) {
      final old = _worldOrder.removeAt(0);
      final art = _loadedWorlds.remove(old);
      _worldLoads.remove(old);
      if (art == null || identical(art, lastWorld)) continue;
      for (final path in art.info.paths) {
        images.clear(path);
      }
    }
  }

  void draw(
    Canvas canvas,
    String name,
    double seconds,
    Offset ground,
    double size,
  ) {
    final clip = clips[name]!;
    final src = clip.frames[clip.indexAt(seconds)];
    final aspect = src.height > 0 ? src.width / src.height : 1.0;
    final drawH = size;
    final drawW = size * aspect;
    canvas.drawImageRect(
      atlasFor(name),
      src,
      Rect.fromLTWH(
        ground.dx - drawW * clip.anchor.dx,
        ground.dy - drawH * clip.anchor.dy,
        drawW,
        drawH,
      ),
      paint,
    );
  }
}

/// Static description of one generated world (from animations.json).
class WorldInfo {
  WorldInfo(this.index, Map<String, dynamic> data)
    : id = data['id'] as String,
      name = data['name'] as String,
      night = data['night'] as bool? ?? false,
      backdrop = data['backdrop'] as String,
      backdropWidth = (data['backdrop_size'][0] as num).toDouble(),
      backdropHeight = (data['backdrop_size'][1] as num).toDouble(),
      horizonY = (data['horizon_y'] as num).toDouble(),
      ground = data['ground'] as String,
      road = data['road'] as String,
      roadWall = data['road_wall'] as String,
      atlas = data['atlas'] as String,
      propPpu = (data['prop_ppu'] as num).toDouble(),
      lampHead = Offset(
        (data['lamp_head'][0] as num).toDouble(),
        (data['lamp_head'][1] as num).toDouble(),
      ),
      mist = _color(data['mist'] as String),
      accent = _color(data['accent'] as String),
      accent2 = _color(data['accent2'] as String),
      clips = (data['clips'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, ArtClip(v as Map<String, dynamic>)),
      ),
      props = (data['props'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, (v as Map<String, dynamic>)['clip'] as String),
      );

  final int index;
  final String id;
  final String name;
  final bool night;
  final String backdrop;
  final double backdropWidth;
  final double backdropHeight;

  /// Backdrop pixel row that must sit on the game's horizon.
  final double horizonY;
  final String ground;
  final String road;
  final String roadWall;
  final String atlas;

  /// Sprite pixels per world unit for every scenery prop.
  final double propPpu;

  /// Lamp light position (x right, y up) in world units from the pole base.
  final Offset lampHead;
  final Color mist;
  final Color accent;
  final Color accent2;
  final Map<String, ArtClip> clips;

  /// Prop key (tree_a, building_b, lamp, banner, ...) -> clip name.
  final Map<String, String> props;

  ArtClip prop(String key) => clips[props[key]]!;
  ArtClip get glow => clips['${id}_glow']!;

  List<String> get paths => [backdrop, ground, road, roadWall, atlas];

  static Color _color(String hex) =>
      Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
}

/// A loaded world's images.
class WorldArt {
  WorldArt(
    this.info, {
    required this.backdrop,
    required this.ground,
    required this.road,
    required this.roadWall,
    required this.atlas,
  });

  final WorldInfo info;
  final Image backdrop;
  final Image ground;
  final Image road;
  final Image roadWall;
  final Image atlas;
}
