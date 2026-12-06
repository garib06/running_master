import 'package:flutter_scene/scene.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Standalone entry point for checking the Android GPU before migrating gameplay.
void main() => runApp(const MaterialApp(home: SceneGpuCheck()));

class SceneGpuCheck extends StatefulWidget {
  const SceneGpuCheck({super.key});

  @override
  State<SceneGpuCheck> createState() => _SceneGpuCheckState();
}

class _SceneGpuCheckState extends State<SceneGpuCheck> {
  Scene? _scene;
  late final Future<void> _ready = _initialize();
  final _camera = PerspectiveCamera(
    position: vm.Vector3(2.6, 2, 4),
    target: vm.Vector3(0, .45, 0),
  );

  Future<void> _initialize() async {
    await Scene.initializeStaticResources();
    if (!mounted) return;
    final scene = Scene();
    _scene = scene;
    final blue = PhysicallyBasedMaterial()
      ..baseColorFactor = vm.Vector4(.01, .28, .95, 1)
      ..roughnessFactor = .25
      ..metallicFactor = 0;
    final lavender = PhysicallyBasedMaterial()
      ..baseColorFactor = vm.Vector4(.58, .38, .8, 1)
      ..roughnessFactor = .8
      ..metallicFactor = 0;
    scene.add(
      Node(mesh: Mesh(SphereGeometry(radius: .65), blue))
        ..position = vm.Vector3(0, .67, 0),
    );
    scene.add(
      Node(mesh: Mesh(CuboidGeometry(vm.Vector3(3, .16, 3)), lavender))
        ..position = vm.Vector3(0, -.08, 0),
    );
  }

  @override
  void dispose() {
    _scene?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Running Master GPU check')),
    body: FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Flutter Scene: ${snapshot.error}'));
        }
        if (_scene == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return SceneView(
          _scene!,
          camera: _camera,
          errorBuilder: (context, error, retry) =>
              Center(child: Text('Flutter Scene: $error')),
        );
      },
    ),
  );
}
