import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Unit capsule (width 1, total height 1, depth 1) with smooth continuous
/// hemisphere caps and analytical normals.
GeometryBuilder buildRunnerCapsule() {
  final mesh = GeometryBuilder(deduplicate: false);
  const segments = 20;
  const capRings = 6;
  const midRings = 2;
  const totalRings = capRings * 2 + midRings;
  const radius = 0.5;
  const halfCyl = 0.22;

  for (var row = 0; row <= totalRings; row++) {
    final double y;
    final double r;
    final double ny;
    if (row <= capRings) {
      final phi = (math.pi / 2) * (row / capRings);
      ny = math.cos(phi);
      r = math.sin(phi) * radius;
      y = halfCyl + ny * (0.5 - halfCyl);
    } else if (row < capRings + midRings) {
      final t = (row - capRings) / midRings;
      ny = 0;
      r = radius;
      y = halfCyl * (1 - 2 * t);
    } else {
      final phi = (math.pi / 2) * ((row - capRings - midRings) / capRings);
      ny = -math.sin(phi);
      r = math.cos(phi) * radius;
      y = -halfCyl + ny * (0.5 - halfCyl);
    }

    for (var col = 0; col <= segments; col++) {
      final theta = col * math.pi * 2 / segments;
      final cx = math.cos(theta);
      final sz = math.sin(theta);
      final nx = r > 1e-4 ? cx * (r / radius) : 0.0;
      final nz = r > 1e-4 ? sz * (r / radius) : 0.0;
      final n = vm.Vector3(nx, ny, nz);
      if (n.length2 > 1e-6) {
        n.normalize();
      } else {
        n.setValues(0, ny >= 0 ? 1 : -1, 0);
      }
      mesh.normal(n);
      mesh.addVertex(vm.Vector3(r * cx, y, r * sz));
    }
  }

  for (var row = 0; row < totalRings; row++) {
    for (var col = 0; col < segments; col++) {
      final a = row * (segments + 1) + col;
      final b = a + segments + 1;
      mesh.addTriangle(a, a + 1, b);
      mesh.addTriangle(a + 1, b + 1, b);
    }
  }
  return mesh;
}

/// Plump rounded character torso spanning y = [-0.5, +0.5] with broad upper
/// shoulders, smooth curved waist, and rounded hip taper so limbs connect
/// cleanly without seams.
GeometryBuilder buildRunnerTorso() {
  final mesh = GeometryBuilder(deduplicate: false);
  const segments = 24;
  const rings = 16;

  for (var row = 0; row <= rings; row++) {
    final t = row / rings; // 0 = top pole, 1 = bottom pole
    final phi = math.pi * t;
    final sinPhi = math.sin(phi);
    final cosPhi = math.cos(phi);
    // Slightly fuller upper chest / shoulders and rounded pelvis.
    final chestBias = 1.0 + .16 * math.sin(phi * 1.05) - .09 * cosPhi;
    final rx = .50 * sinPhi * chestBias;
    final rz = .40 * sinPhi * (1.0 + .06 * math.sin(phi));
    final y = .50 * cosPhi;

    for (var col = 0; col <= segments; col++) {
      final theta = col * math.pi * 2 / segments;
      final cx = math.cos(theta);
      final sz = math.sin(theta);
      final n = vm.Vector3(
        sinPhi * cx / .50,
        cosPhi / .50,
        sinPhi * sz / .40,
      );
      if (n.length2 > 1e-6) {
        n.normalize();
      } else {
        n.setValues(0, cosPhi >= 0 ? 1 : -1, 0);
      }
      mesh.normal(n);
      mesh.addVertex(vm.Vector3(rx * cx, y, rz * sz));
    }
  }

  for (var row = 0; row < rings; row++) {
    for (var col = 0; col < segments; col++) {
      final a = row * (segments + 1) + col;
      final b = a + segments + 1;
      mesh.addTriangle(a, a + 1, b);
      mesh.addTriangle(a + 1, b + 1, b);
    }
  }
  return mesh;
}

/// Feathered contact shadow, with opacity falling to zero at the perimeter.
GeometryBuilder buildRunnerShadow() {
  final mesh = GeometryBuilder(deduplicate: false);
  mesh.normal(vm.Vector3(0, 1, 0));
  const segments = 32;
  for (final radius in [0.0, .24, .39, .5]) {
    final alpha = radius == 0
        ? .42
        : radius == .24
        ? .30
        : radius == .39
        ? .12
        : 0.0;
    mesh.color(vm.Vector4(1, 1, 1, alpha));
    for (var i = 0; i <= segments; i++) {
      final a = i * math.pi * 2 / segments;
      mesh.addVertex(vm.Vector3(math.cos(a) * radius, 0, math.sin(a) * radius));
    }
  }
  for (var ring = 0; ring < 3; ring++) {
    for (var i = 0; i < segments; i++) {
      final a = ring * (segments + 1) + i;
      final b = a + segments + 1;
      mesh.addTriangle(a, a + 1, b);
      mesh.addTriangle(a + 1, b + 1, b);
    }
  }
  return mesh;
}

/// Procedural textures for the glossy striped runway, glowing translucent gates,
/// and crisp checkerboard finish strip (eliminates z-fighting from overlays).
class RunnerTextures {
  const RunnerTextures._();

  static Texture2D buildRoadTexture({
    int darkRgb = 0x664dc2,
    int lightRgb = 0x8e75ea,
  }) {
    const w = 128;
    const h = 128;
    final bytes = Uint8List(w * h * 4);
    final dr = (darkRgb >> 16) & 255;
    final dg = (darkRgb >> 8) & 255;
    final db = darkRgb & 255;
    final lr = (lightRgb >> 16) & 255;
    final lg = (lightRgb >> 8) & 255;
    final lb = lightRgb & 255;

    for (var y = 0; y < h; y++) {
      final v = y / h;
      // Smooth anti-aliased horizontal band alternating every 50% of tile V.
      final bandWave = (.5 + .5 * math.sin(v * math.pi * 2 - math.pi / 2));
      final band = ((bandWave - .5) * 4.5 + .5).clamp(0.0, 1.0);
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1);
        final centerDist = ((u - .5) * 2).abs();
        // Subtle center sheen + slight edge shading near the golden rails.
        final sheen = (1.0 - centerDist * centerDist) * .08;
        final edgeShade = (centerDist > .86 ? (centerDist - .86) / .14 * .14 : 0.0);
        final idx = (y * w + x) * 4;
        bytes[idx] = _lerpByte(dr, lr, band, sheen - edgeShade);
        bytes[idx + 1] = _lerpByte(dg, lg, band, sheen - edgeShade);
        bytes[idx + 2] = _lerpByte(db, lb, band, sheen - edgeShade);
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(),
    );
  }

  static Texture2D buildGatePanelTexture() {
    const w = 128;
    const h = 128;
    final bytes = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final v = y / (h - 1);
      final edgeV = math.min(v, 1 - v);
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1);
        final edgeU = math.min(u, 1 - u);
        final edge = math.min(edgeU, edgeV);
        final borderGlow = (1.0 - (edge / .14).clamp(0.0, 1.0));
        final dx = u - .5;
        final dy = v - .45;
        final radial = (1.0 - math.sqrt(dx * dx + dy * dy) * 1.3).clamp(0.0, 1.0);
        final sheen = ((1.0 - ((u * .7 + v * .5 - .65).abs() * 4.5)).clamp(0.0, 1.0)) * .28;
        final brightness = (170 + borderGlow * 85 + radial * 30 + sheen * 45)
            .clamp(0, 255)
            .round();
        final alpha = (132 + borderGlow * 108 + radial * 22).clamp(0, 248).round();
        final idx = (y * w + x) * 4;
        bytes[idx] = brightness;
        bytes[idx + 1] = brightness;
        bytes[idx + 2] = brightness;
        bytes[idx + 3] = alpha;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(
        mipmaps: true,
        addressMode: gpu.SamplerAddressMode.clampToEdge,
      ),
    );
  }

  static Texture2D buildCheckerFinishTexture() {
    const w = 256;
    const h = 64;
    const cols = 12;
    const rows = 3;
    final bytes = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final r = (y * rows) ~/ h;
      for (var x = 0; x < w; x++) {
        final c = (x * cols) ~/ w;
        final dark = (r + c).isEven;
        final idx = (y * w + x) * 4;
        if (dark) {
          bytes[idx] = 62;
          bytes[idx + 1] = 48;
          bytes[idx + 2] = 132;
        } else {
          bytes[idx] = 236;
          bytes[idx + 1] = 231;
          bytes[idx + 2] = 255;
        }
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(
        mipmaps: true,
        addressMode: gpu.SamplerAddressMode.clampToEdge,
      ),
    );
  }

  static int _lerpByte(int a, int b, double t, double offset) {
    final val = a + (b - a) * t + offset * 255;
    return val.clamp(0, 255).round();
  }
}

/// Five-pointed royal golden crown geometry (`~1.0` diameter, `0.62` tall)
/// placed cleanly on the Home pedestal hero's head.
GeometryBuilder buildCrownGeometry() {
  final mesh = GeometryBuilder(deduplicate: false);
  const points = 5;
  const segsPerPoint = 4;
  const totalSegs = points * segsPerPoint;
  const baseRadius = 0.44;
  const rimRadius = 0.50;
  const rimHeight = 0.14;

  // Ring heights from top scalloped rim down to base band.
  for (var col = 0; col <= totalSegs; col++) {
    final u = col / totalSegs;
    final theta = u * math.pi * 2;
    final cx = math.cos(theta);
    final sz = math.sin(theta);
    final toothWave = (col % segsPerPoint) == 0 ? 1.0 : ((col % segsPerPoint) == 2 ? 0.0 : 0.48);
    final topY = rimHeight + 0.12 + toothWave * 0.34;
    final n = vm.Vector3(cx, .25, sz)..normalize();

    // Outer upper rim, outer lower band, inner lower band, inner upper rim.
    mesh
      ..normal(n)
      ..addVertex(vm.Vector3(rimRadius * cx, topY, rimRadius * sz))
      ..addVertex(vm.Vector3(baseRadius * cx, 0, baseRadius * sz));
  }

  for (var col = 0; col < totalSegs; col++) {
    final a = col * 2;
    final b = a + 1;
    final c = a + 2;
    final d = a + 3;
    mesh
      ..addTriangle(a, c, b)
      ..addTriangle(c, d, b);
  }

  // Solid crown base plate & central jewel dome top cap.
  final topBase = mesh.vertexCount;
  mesh.normal(vm.Vector3(0, 1, 0));
  final centerTop = mesh.addVertex(vm.Vector3(0, rimHeight * .9, 0));
  for (var col = 0; col <= totalSegs; col++) {
    final theta = (col / totalSegs) * math.pi * 2;
    mesh.addVertex(vm.Vector3(baseRadius * .92 * math.cos(theta), rimHeight * .75, baseRadius * .92 * math.sin(theta)));
  }
  for (var col = 0; col < totalSegs; col++) {
    final curr = topBase + 1 + col;
    mesh.addTriangle(centerTop, curr + 1, curr);
  }

  // Inner wall lining so crown points have clean double-sided silhouette.
  final innerBase = mesh.vertexCount;
  for (var col = 0; col <= totalSegs; col++) {
    final u = col / totalSegs;
    final theta = u * math.pi * 2;
    final cx = math.cos(theta);
    final sz = math.sin(theta);
    final toothWave = (col % segsPerPoint) == 0 ? 1.0 : ((col % segsPerPoint) == 2 ? 0.0 : 0.48);
    final topY = rimHeight + 0.12 + toothWave * 0.34;
    mesh
      ..normal(vm.Vector3(-cx, .15, -sz)..normalize())
      ..addVertex(vm.Vector3(rimRadius * .86 * cx, topY, rimRadius * .86 * sz))
      ..addVertex(vm.Vector3(baseRadius * .86 * cx, 0, baseRadius * .86 * sz));
  }
  for (var col = 0; col < totalSegs; col++) {
    final a = innerBase + col * 2;
    final b = a + 1;
    final c = a + 2;
    final d = a + 3;
    mesh
      ..addTriangle(a, b, c)
      ..addTriangle(c, b, d);
  }

  return mesh;
}

/// Faceted octahedral-table cut crystal diamond (`y = [-0.5..+0.5]`).
GeometryBuilder buildDiamondGeometry() {
  final mesh = GeometryBuilder(deduplicate: false);
  const sides = 8;
  const tableR = 0.28;
  const girdleR = 0.50;
  const tableY = 0.44;
  const girdleY = 0.12;
  const tipY = -0.50;

  // Flat top table cap (+Y).
  mesh.normal(vm.Vector3(0, 1, 0));
  final topCenter = mesh.addVertex(vm.Vector3(0, tableY, 0));
  for (var i = 0; i <= sides; i++) {
    final a = i * math.pi * 2 / sides;
    mesh.addVertex(vm.Vector3(tableR * math.cos(a), tableY, tableR * math.sin(a)));
  }
  for (var i = 0; i < sides; i++) {
    mesh.addTriangle(topCenter, topCenter + 2 + i, topCenter + 1 + i);
  }

  // Faceted upper bezel & lower pavilion triangles with flat crisp facet normals.
  for (var i = 0; i < sides; i++) {
    final a0 = i * math.pi * 2 / sides;
    final a1 = (i + 1) * math.pi * 2 / sides;
    final midA = (a0 + a1) * 0.5;
    final pT0 = vm.Vector3(tableR * math.cos(a0), tableY, tableR * math.sin(a0));
    final pT1 = vm.Vector3(tableR * math.cos(a1), tableY, tableR * math.sin(a1));
    final pG0 = vm.Vector3(girdleR * math.cos(a0), girdleY, girdleR * math.sin(a0));
    final pG1 = vm.Vector3(girdleR * math.cos(a1), girdleY, girdleR * math.sin(a1));
    final tip = vm.Vector3(0, tipY, 0);

    final bezelNormal = vm.Vector3(math.cos(midA), .62, math.sin(midA))..normalize();
    mesh.normal(bezelNormal);
    final iT0 = mesh.addVertex(pT0);
    final iT1 = mesh.addVertex(pT1);
    final iG0 = mesh.addVertex(pG0);
    final iG1 = mesh.addVertex(pG1);
    mesh
      ..addTriangle(iT0, iT1, iG0)
      ..addTriangle(iT1, iG1, iG0);

    final pavNormal = vm.Vector3(math.cos(midA), -.55, math.sin(midA))..normalize();
    mesh.normal(pavNormal);
    final iP0 = mesh.addVertex(pG0);
    final iP1 = mesh.addVertex(pG1);
    final iTip = mesh.addVertex(tip);
    mesh.addTriangle(iP0, iP1, iTip);
  }
  return mesh;
}

/// Heraldic chamfered castle shield emblem spanning `[-0.5..+0.5]` on all axes.
GeometryBuilder buildShieldGeometry() {
  final mesh = GeometryBuilder(deduplicate: false);
  final profile = [
    vm.Vector2(0.0, 0.48),
    vm.Vector2(0.46, 0.40),
    vm.Vector2(0.44, 0.02),
    vm.Vector2(0.28, -0.32),
    vm.Vector2(0.0, -0.50),
    vm.Vector2(-0.28, -0.32),
    vm.Vector2(-0.44, 0.02),
    vm.Vector2(-0.46, 0.40),
  ];
  const halfDepth = 0.50;

  // Front face (+Z) and back face (-Z).
  mesh.normal(vm.Vector3(0, 0, 1));
  final fCenter = mesh.addVertex(vm.Vector3(0, 0, halfDepth));
  for (final p in profile) {
    mesh.addVertex(vm.Vector3(p.x, p.y, halfDepth));
  }
  for (var i = 0; i < profile.length; i++) {
    final next = (i + 1) % profile.length;
    mesh.addTriangle(fCenter, fCenter + 1 + next, fCenter + 1 + i);
  }

  mesh.normal(vm.Vector3(0, 0, -1));
  final bCenter = mesh.addVertex(vm.Vector3(0, 0, -halfDepth));
  for (final p in profile) {
    mesh.addVertex(vm.Vector3(p.x, p.y, -halfDepth));
  }
  for (var i = 0; i < profile.length; i++) {
    final next = (i + 1) % profile.length;
    mesh.addTriangle(bCenter, bCenter + 1 + i, bCenter + 1 + next);
  }

  // Side bevel rim connecting front & back faces.
  for (var i = 0; i < profile.length; i++) {
    final p0 = profile[i];
    final p1 = profile[(i + 1) % profile.length];
    final nx = p1.y - p0.y;
    final ny = -(p1.x - p0.x);
    final sideNormal = vm.Vector3(-nx, -ny, 0);
    if (sideNormal.length2 > 1e-6) sideNormal.normalize();
    mesh.normal(sideNormal);
    final v0 = mesh.addVertex(vm.Vector3(p0.x, p0.y, halfDepth));
    final v1 = mesh.addVertex(vm.Vector3(p1.x, p1.y, halfDepth));
    final v2 = mesh.addVertex(vm.Vector3(p0.x, p0.y, -halfDepth));
    final v3 = mesh.addVertex(vm.Vector3(p1.x, p1.y, -halfDepth));
    mesh
      ..addTriangle(v0, v1, v2)
      ..addTriangle(v1, v3, v2);
  }
  return mesh;
}

/// Sculpted teardrop flame (`y = [0..1]`, width `1.0`) for castle torch braziers.
GeometryBuilder buildFlameGeometry() {
  final mesh = GeometryBuilder(deduplicate: false);
  const segs = 14;
  const rings = 9;
  for (var row = 0; row <= rings; row++) {
    final t = row / rings; // 0 = tip, 1 = bottom base
    final y = 1.0 - t;
    final r = 0.50 * math.sin(t * math.pi * 0.78) * (0.28 + 0.72 * t);
    final sway = 0.08 * math.sin((1.0 - t) * math.pi * 1.4);
    for (var col = 0; col <= segs; col++) {
      final a = col * math.pi * 2 / segs;
      final cx = math.cos(a);
      final sz = math.sin(a);
      final n = vm.Vector3(cx, (0.5 - t) * 0.8, sz);
      if (n.length2 > 1e-6) {
        n.normalize();
      } else {
        n.setValues(0, row == 0 ? 1 : -1, 0);
      }
      mesh
        ..normal(n)
        ..addVertex(vm.Vector3(r * cx + sway, y, r * sz));
    }
  }
  for (var row = 0; row < rings; row++) {
    for (var col = 0; col < segs; col++) {
      final a = row * (segs + 1) + col;
      final b = a + segs + 1;
      mesh
        ..addTriangle(a, a + 1, b)
        ..addTriangle(a + 1, b + 1, b);
    }
  }
  return mesh;
}

/// Toothed circular sawblade disc in the XZ plane (`y = [-0.5..+0.5]`, `r = 0.5`).
GeometryBuilder buildSawDiscGeometry() {
  final mesh = GeometryBuilder(deduplicate: false);
  const teeth = 12;
  const segs = teeth * 2;
  const innerR = 0.34;
  const outerR = 0.50;
  const halfY = 0.50;

  double radiusAt(int i) => i.isEven ? outerR : innerR;

  // Top face (+Y) & bottom face (-Y).
  mesh.normal(vm.Vector3(0, 1, 0));
  final tCenter = mesh.addVertex(vm.Vector3(0, halfY, 0));
  for (var i = 0; i <= segs; i++) {
    final a = i * math.pi * 2 / segs;
    final r = radiusAt(i);
    mesh.addVertex(vm.Vector3(r * math.cos(a), halfY, r * math.sin(a)));
  }
  for (var i = 0; i < segs; i++) {
    mesh.addTriangle(tCenter, tCenter + 2 + i, tCenter + 1 + i);
  }

  mesh.normal(vm.Vector3(0, -1, 0));
  final bCenter = mesh.addVertex(vm.Vector3(0, -halfY, 0));
  for (var i = 0; i <= segs; i++) {
    final a = i * math.pi * 2 / segs;
    final r = radiusAt(i);
    mesh.addVertex(vm.Vector3(r * math.cos(a), -halfY, r * math.sin(a)));
  }
  for (var i = 0; i < segs; i++) {
    mesh.addTriangle(bCenter, bCenter + 1 + i, bCenter + 2 + i);
  }

  // Vertical perimeter rim.
  for (var i = 0; i < segs; i++) {
    final a0 = i * math.pi * 2 / segs;
    final a1 = (i + 1) * math.pi * 2 / segs;
    final r0 = radiusAt(i);
    final r1 = radiusAt(i + 1);
    final midA = (a0 + a1) * .5;
    mesh.normal(vm.Vector3(math.cos(midA), 0, math.sin(midA)));
    final v0 = mesh.addVertex(vm.Vector3(r0 * math.cos(a0), halfY, r0 * math.sin(a0)));
    final v1 = mesh.addVertex(vm.Vector3(r1 * math.cos(a1), halfY, r1 * math.sin(a1)));
    final v2 = mesh.addVertex(vm.Vector3(r0 * math.cos(a0), -halfY, r0 * math.sin(a0)));
    final v3 = mesh.addVertex(vm.Vector3(r1 * math.cos(a1), -halfY, r1 * math.sin(a1)));
    mesh
      ..addTriangle(v0, v1, v2)
      ..addTriangle(v1, v3, v2);
  }
  return mesh;
}

extension RunnerExtraTextures on RunnerTextures {
  static Texture2D buildChevronRoadTexture({
    int darkRgb = 0x6249bf,
    int lightRgb = 0x8d74ea,
  }) {
    const w = 128;
    const h = 128;
    final bytes = Uint8List(w * h * 4);
    final dr = (darkRgb >> 16) & 255;
    final dg = (darkRgb >> 8) & 255;
    final db = darkRgb & 255;
    final lr = (lightRgb >> 16) & 255;
    final lg = (lightRgb >> 8) & 255;
    final lb = lightRgb & 255;

    for (var y = 0; y < h; y++) {
      final v = y / h;
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1);
        final centerDist = ((u - .5) * 2).abs();
        // Smooth forward-pointing chevron bands matching the stylized track sheet.
        final chevronCoord = (v - centerDist * 0.22 + 1.0) % 1.0;
        final bandWave = .5 + .5 * math.sin(chevronCoord * math.pi * 2 - math.pi / 2);
        final band = ((bandWave - .5) * 5.0 + .5).clamp(0.0, 1.0);
        final sheen = (1.0 - centerDist * centerDist) * .09;
        final edgeShade = centerDist > .86 ? (centerDist - .86) / .14 * .14 : 0.0;
        final idx = (y * w + x) * 4;
        bytes[idx] = _lerp(dr, lr, band, sheen - edgeShade);
        bytes[idx + 1] = _lerp(dg, lg, band, sheen - edgeShade);
        bytes[idx + 2] = _lerp(db, lb, band, sheen - edgeShade);
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(),
    );
  }

  static Texture2D buildStoneMasonryTexture() {
    const w = 128;
    const h = 128;
    final bytes = Uint8List(w * h * 4);
    const rows = 4;
    const cols = 4;
    final cellH = h ~/ rows;
    final cellW = w ~/ cols;

    for (var y = 0; y < h; y++) {
      final row = y ~/ cellH;
      final ly = (y % cellH) / cellH;
      final offset = row.isOdd ? cellW ~/ 2 : 0;
      for (var x = 0; x < w; x++) {
        final sx = (x + offset) % w;
        final col = sx ~/ cellW;
        final lx = (sx % cellW) / cellW;

        final isMortar = ly < 0.08 || ly > 0.94 || lx < 0.06 || lx > 0.95;
        final blockTint = ((row * 7 + col * 13) % 5 - 2) * 0.015;
        final topHighlight = ly >= 0.08 && ly < 0.22 ? 0.05 : 0.0;
        final shade = isMortar ? -0.14 : (topHighlight + blockTint);

        final idx = (y * w + x) * 4;
        bytes[idx] = _clampByte(234 + shade * 255);
        bytes[idx + 1] = _clampByte(230 + shade * 255);
        bytes[idx + 2] = _clampByte(252 + shade * 255);
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(mipmaps: true),
    );
  }

  static Texture2D buildRoofShingleTexture() {
    const w = 128;
    const h = 128;
    final bytes = Uint8List(w * h * 4);
    const rows = 5;
    const cols = 6;
    final cellH = h / rows;
    final cellW = w / cols;

    for (var y = 0; y < h; y++) {
      final row = (y / cellH).floor();
      final ly = (y % cellH) / cellH;
      final xOff = row.isOdd ? cellW * 0.5 : 0.0;
      for (var x = 0; x < w; x++) {
        final sx = (x + xOff) % w;
        final lx = (sx % cellW) / cellW;
        final dx = (lx - 0.5) * 2.0;
        final scallop = 1.0 - (ly - dx * dx * 0.22);
        final rim = scallop < 0.14 ? -0.14 : (scallop > 0.85 ? 0.07 : 0.0);
        final idx = (y * w + x) * 4;
        bytes[idx] = _clampByte(126 + rim * 255);
        bytes[idx + 1] = _clampByte(54 + rim * 180);
        bytes[idx + 2] = _clampByte(232 + rim * 200);
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(mipmaps: true),
    );
  }

  static Texture2D buildCarpetTexture() {
    const w = 64;
    const h = 64;
    final bytes = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final weave = (y % 4 == 0) ? 8 : 0;
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1);
        final idx = (y * w + x) * 4;
        if (u < 0.12 || u > 0.88) {
          // Royal golden border.
          bytes[idx] = 255;
          bytes[idx + 1] = 204;
          bytes[idx + 2] = 44;
        } else {
          // Rich royal purple carpet weave.
          bytes[idx] = 122 + weave;
          bytes[idx + 1] = 42 + (weave ~/ 2);
          bytes[idx + 2] = 224 + weave;
        }
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(mipmaps: true),
    );
  }

  static Texture2D buildFinishBannerTexture() {
    const w = 256;
    const h = 64;
    const cols = 16;
    const rows = 4;
    final bytes = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final r = (y * rows) ~/ h;
      for (var x = 0; x < w; x++) {
        final c = (x * cols) ~/ w;
        final dark = (r + c).isEven;
        final idx = (y * w + x) * 4;
        if (dark) {
          bytes[idx] = 36;
          bytes[idx + 1] = 28;
          bytes[idx + 2] = 88;
        } else {
          bytes[idx] = 252;
          bytes[idx + 1] = 248;
          bytes[idx + 2] = 255;
        }
        bytes[idx + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      bytes,
      w,
      h,
      sampling: const TextureSampling(
        mipmaps: true,
        addressMode: gpu.SamplerAddressMode.clampToEdge,
      ),
    );
  }

  static int _lerp(int a, int b, double t, double offset) =>
      _clampByte(a + (b - a) * t + offset * 255);

  static int _clampByte(double v) => v.clamp(0, 255).round();
}

/// Process-wide cache of immutable procedural geometries and baked textures
/// shared across all [RunnerWorld] instances (Home, Gameplay, Victory preview).
///
/// `Scene.dispose()` only disposes per-scene render targets and histories, not
/// shared [Geometry] or [Texture2D] assets, so reusing these avoids repeated
/// procedural tessellation, CPU texture synthesis, and GPU buffer uploads.
class RunnerResourceCache {
  RunnerResourceCache._();

  static RunnerResourceCache? _instance;
  static RunnerResourceCache get instance =>
      _instance ??= RunnerResourceCache._();

  static const int _maxTrackPlanes = 12;

  GeometryBufferArena? _arena;
  GeometryBufferArena get arena =>
      _arena ??= GeometryBufferArena(blockSizeInBytes: 2 * 1024 * 1024);

  late final Geometry cube = CuboidGeometry(vm.Vector3.all(1));
  late final Geometry sphere = SphereGeometry(radius: .5, segments: 24, rings: 16);
  late final Geometry cylinder = CylinderGeometry(radialSegments: 20);
  late final Geometry cone = CylinderGeometry(
    topRadius: 0,
    bottomRadius: .5,
    radialSegments: 24,
  );
  late final Geometry torus = TorusGeometry(
    radius: .5,
    tubeRadius: .16,
    radialSegments: 20,
    tubularSegments: 10,
  );
  late final Geometry trunk = CylinderGeometry(
    bottomRadius: .32,
    topRadius: .20,
    height: 1,
  );
  late final Geometry torso = buildRunnerTorso().build(bufferArena: arena);
  late final Geometry capsule = buildRunnerCapsule().build(bufferArena: arena);
  late final Geometry runnerShadow = buildRunnerShadow().build(
    bufferArena: arena,
  );
  late final Geometry crown = buildCrownGeometry().build(bufferArena: arena);
  late final Geometry diamond = buildDiamondGeometry().build(bufferArena: arena);
  late final Geometry shield = buildShieldGeometry().build(bufferArena: arena);
  late final Geometry flame = buildFlameGeometry().build(bufferArena: arena);
  late final Geometry sawDisc = buildSawDiscGeometry().build(bufferArena: arena);
  late final Geometry portraitRoadPlane = PlaneGeometry(
    width: 9.2,
    depth: 46,
  );
  late final Geometry finishStripPlane = PlaneGeometry(
    width: 9.0,
    depth: 2.2,
  );

  late final Texture2D roadTexture = RunnerExtraTextures.buildChevronRoadTexture();
  late final Texture2D gateTexture = RunnerTextures.buildGatePanelTexture();
  late final Texture2D checkerTexture =
      RunnerTextures.buildCheckerFinishTexture();
  late final Texture2D stoneMasonryTexture =
      RunnerExtraTextures.buildStoneMasonryTexture();
  late final Texture2D roofShingleTexture =
      RunnerExtraTextures.buildRoofShingleTexture();
  late final Texture2D carpetTexture =
      RunnerExtraTextures.buildCarpetTexture();
  late final Texture2D finishBannerTexture =
      RunnerExtraTextures.buildFinishBannerTexture();

  final Map<int, PlaneGeometry> _trackPlanes = <int, PlaneGeometry>{};

  PlaneGeometry trackRoadPlane(double depth) {
    final key = (depth * 10).round();
    final existing = _trackPlanes[key];
    if (existing != null) return existing;
    if (_trackPlanes.length >= _maxTrackPlanes) {
      _trackPlanes.remove(_trackPlanes.keys.first);
    }
    return _trackPlanes[key] = PlaneGeometry(width: 9.2, depth: depth);
  }

  /// Drops non-core cached planes (e.g. varied track lengths) under OS memory
  /// pressure without disrupting active geometry references.
  static void trimTransientCaches() {
    _instance?._trackPlanes.clear();
  }
}
