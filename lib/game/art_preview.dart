import 'package:material_ui/material_ui.dart';

import 'runner_art.dart';

class ArtPreview extends StatefulWidget {
  const ArtPreview({super.key, required this.art});
  final RunnerArt art;

  @override
  State<ArtPreview> createState() => _ArtPreviewState();
}

class _ArtPreviewState extends State<ArtPreview>
    with SingleTickerProviderStateMixin {
  String clip = 'run';
  double elapsed = 0;
  double speed = 1;
  int count = 1;
  int surface = 0;
  bool playing = true;
  Duration previous = Duration.zero;
  late final _ticker = createTicker((time) {
    final delta = (time - previous).inMicroseconds / 1000000;
    previous = time;
    if (playing && mounted) setState(() => elapsed += delta * speed);
  })..start();

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void step(int direction) {
    final sequence = widget.art.clips[clip]!;
    final frame =
        (sequence.indexAt(elapsed) + direction) % sequence.frames.length;
    setState(() {
      playing = false;
      elapsed = (frame + .001) / sequence.fps;
    });
  }

  @override
  Widget build(BuildContext context) {
    final art = widget.art;
    final sequence = art.clips[clip]!;
    return Scaffold(
      appBar: AppBar(title: const Text('Asset preview')),
      body: SafeArea(
        child: Column(
          children: [
            DropdownButton<String>(
              value: clip,
              items: [
                for (final key in art.clips.keys)
                  DropdownMenuItem(value: key, child: Text(key)),
              ],
              onChanged: (value) => setState(() {
                clip = value!;
                elapsed = 0;
              }),
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (surface == 2)
                    Image.asset(
                      '${RunnerArt.root}${art.worlds.first.backdrop}',
                      fit: BoxFit.cover,
                    )
                  else
                    ColoredBox(
                      color: surface == 0
                          ? Colors.white
                          : const Color(0xff15192b),
                    ),
                  CustomPaint(
                    painter: _PreviewPainter(art, clip, elapsed, count),
                  ),
                ],
              ),
            ),
            Text(
              'Frame ${sequence.indexAt(elapsed) + 1} / ${sequence.frames.length} • ${speed.toStringAsFixed(1)}×',
            ),
            Slider(
              value: speed,
              min: .25,
              max: 2,
              onChanged: (value) => setState(() => speed = value),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous frame',
                  onPressed: () => step(-1),
                  icon: const Icon(Icons.skip_previous),
                ),
                IconButton(
                  tooltip: 'Play or pause',
                  onPressed: () => setState(() => playing = !playing),
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
                IconButton(
                  tooltip: 'Next frame',
                  onPressed: () => step(1),
                  icon: const Icon(Icons.skip_next),
                ),
                IconButton(
                  tooltip: 'Change background',
                  onPressed: () => setState(() => surface = (surface + 1) % 3),
                  icon: const Icon(Icons.layers),
                ),
                TextButton(
                  onPressed: () => setState(() => count = count == 1 ? 300 : 1),
                  child: Text(count == 1 ? '300 sprites' : 'Single sprite'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.art, this.clip, this.elapsed, this.count);
  final RunnerArt art;
  final String clip;
  final double elapsed;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 1) {
      final anchor = Offset(size.width / 2, size.height * .73);
      final spriteSize = size.shortestSide * .75;
      art.draw(canvas, clip, elapsed, anchor, spriteSize);
      final pivot = art.clips[clip]!.anchor;
      canvas.drawRect(
        Rect.fromLTWH(
          anchor.dx - spriteSize * pivot.dx,
          anchor.dy - spriteSize * pivot.dy,
          spriteSize,
          spriteSize,
        ),
        Paint()
          ..color = Colors.teal
          ..style = PaintingStyle.stroke,
      );
      canvas.drawCircle(anchor, 4, Paint()..color = Colors.orange);
    } else {
      final stride = size.width / 15;
      for (var i = 0; i < count; i++) {
        art.draw(
          canvas,
          clip,
          elapsed + i * .037,
          Offset((i % 15 + .5) * stride, (i ~/ 15 + 1) * size.height / 21),
          stride * 1.35,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter oldDelegate) => true;
}
