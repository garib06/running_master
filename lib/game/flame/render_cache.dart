import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Small LRU of GPU images baked once from a [ui.Picture] and reused every
/// frame (static backdrops, count badges, gate labels). Evicted images are
/// disposed, so memory stays bounded.
class BakedImageCache<K> {
  BakedImageCache({required this.capacity});

  final int capacity;
  final LinkedHashMap<K, ui.Image> _images = LinkedHashMap<K, ui.Image>();

  int get length => _images.length;

  /// Returns the image for [key], baking it with [bake] on a miss.
  ui.Image obtain(K key, ui.Image Function() bake) {
    final hit = _images.remove(key);
    if (hit != null) {
      _images[key] = hit;
      return hit;
    }
    if (_images.length >= capacity) {
      _images.remove(_images.keys.first)?.dispose();
    }
    return _images[key] = bake();
  }

  void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  /// Records [paint] into a picture and rasterizes it at [pixelRatio] times
  /// the logical [width] x [height].
  static ui.Image bakeImage(
    double width,
    double height,
    double pixelRatio,
    void Function(ui.Canvas canvas) paint,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(pixelRatio);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (width * pixelRatio).ceil().clamp(1, 4096),
      (height * pixelRatio).ceil().clamp(1, 4096),
    );
    picture.dispose();
    return image;
  }
}

/// A textured triangle strip of [rows] + 1 rows with two vertices each (left
/// and right edge), drawn with `drawVertices`. Buffers are allocated once;
/// callers fill rows each frame with [setRow]. Several strips can share one
/// buffer ([strips] > 1) and draw in a single call.
class PerspectiveStrip {
  PerspectiveStrip({required this.rows, this.strips = 1})
    : positions = Float32List((rows + 1) * 4 * strips),
      texCoords = Float32List((rows + 1) * 4 * strips),
      indices = _buildIndices(rows, strips);

  final int rows;
  final int strips;
  final Float32List positions;
  final Float32List texCoords;
  final Uint16List indices;

  int get vertexCount => (rows + 1) * 2 * strips;

  /// Sets row [row] of strip [strip]: edge points (x0,y0)-(x1,y1) with
  /// texture coordinates (u0,v)-(u1,v).
  void setRow(
    int strip,
    int row,
    double x0,
    double y0,
    double x1,
    double y1,
    double u0,
    double u1,
    double v,
  ) {
    final i = (strip * (rows + 1) + row) * 4;
    positions[i] = x0;
    positions[i + 1] = y0;
    positions[i + 2] = x1;
    positions[i + 3] = y1;
    texCoords[i] = u0;
    texCoords[i + 1] = v;
    texCoords[i + 2] = u1;
    texCoords[i + 3] = v;
  }

  void draw(ui.Canvas canvas, ui.Paint paint) {
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: texCoords,
      indices: indices,
    );
    canvas.drawVertices(vertices, ui.BlendMode.srcOver, paint);
    vertices.dispose();
  }

  static Uint16List _buildIndices(int rows, int strips) {
    final out = Uint16List(rows * 6 * strips);
    var ptr = 0;
    for (var s = 0; s < strips; s++) {
      final base = s * (rows + 1) * 2;
      for (var row = 0; row < rows; row++) {
        final a = base + row * 2;
        out[ptr++] = a;
        out[ptr++] = a + 1;
        out[ptr++] = a + 2;
        out[ptr++] = a + 1;
        out[ptr++] = a + 3;
        out[ptr++] = a + 2;
      }
    }
    return out;
  }
}
