import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Unit capsule with analytical normals. Shared by all articulated limbs.
/// The straight middle prevents the pinched, bead-like joints of ellipsoids.
GeometryBuilder buildRunnerCapsule() {
  final mesh = GeometryBuilder(deduplicate: false);
  const segments = 20;
  const rings = 12;
  for (var row = 0; row <= rings; row++) {
    final a = math.pi * row / rings;
    final y = math.cos(a);
    final r = math.sin(a);
    for (var col = 0; col <= segments; col++) {
      final theta = col * math.pi * 2 / segments;
      final nx = r * math.cos(theta);
      final nz = r * math.sin(theta);
      mesh.normal(vm.Vector3(nx, y, nz));
      mesh.addVertex(
        vm.Vector3(
          nx * .5,
          y * .26 +
              (row < rings / 2
                  ? .24
                  : row > rings / 2
                  ? -.24
                  : 0),
          nz * .5,
        ),
      );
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
        ? .32
        : radius == .24
        ? .25
        : radius == .39
        ? .10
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
