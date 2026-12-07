import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:running_master/game/ui/game_widgets.dart';

Widget _hud({
  required ValueNotifier<int> level,
  required ValueNotifier<int> coins,
  required ValueNotifier<double> progress,
}) {
  // Mirrors the wiring in `_runView`: level and coins rebuild the HUD,
  // progress is handed through as a listenable.
  return MaterialApp(
    home: Scaffold(
      backgroundColor: const Color(0xff336699),
      body: Align(
        alignment: Alignment.topCenter,
        child: ValueListenableBuilder<int>(
          valueListenable: level,
          builder: (context, lvl, _) => ValueListenableBuilder<int>(
            valueListenable: coins,
            builder: (context, c, _) => GameProgressHud(
              level: lvl,
              coins: c,
              progress: progress,
              onPause: () {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('progress ticks repaint only the track, not the top row', (
    tester,
  ) async {
    final level = ValueNotifier<int>(3);
    final coins = ValueNotifier<int>(120);
    final progress = ValueNotifier<double>(0);
    addTearDown(level.dispose);
    addTearDown(coins.dispose);
    addTearDown(progress.dispose);

    await tester.pumpWidget(
      _hud(level: level, coins: coins, progress: progress),
    );
    final initialBuilds = GameHudTopRow.debugBuildCount;
    expect(initialBuilds, greaterThan(0));

    final track = find.descendant(
      of: find.byType(GameProgressHud),
      matching: find.byType(CustomPaint),
    );
    CustomPainter trackPainter() =>
        tester.widgetList<CustomPaint>(track).last.painter!;
    final firstPainter = trackPainter();

    for (var i = 1; i <= 120; i++) {
      progress.value = i / RunningMasterGame.progressSteps;
      await tester.pump();
    }

    expect(GameHudTopRow.debugBuildCount, initialBuilds);
    expect(trackPainter(), isNot(same(firstPainter)));
    expect(tester.takeException(), isNull);

    // Coins still update the top row.
    coins.value = 130;
    await tester.pump();
    expect(GameHudTopRow.debugBuildCount, initialBuilds + 1);
    expect(find.text('130'), findsOneWidget);
  });

  testWidgets('track painter repaints only for progress or world changes', (
    tester,
  ) async {
    final level = ValueNotifier<int>(1);
    final coins = ValueNotifier<int>(0);
    final progress = ValueNotifier<double>(.25);
    addTearDown(level.dispose);
    addTearDown(coins.dispose);
    addTearDown(progress.dispose);

    await tester.pumpWidget(
      _hud(level: level, coins: coins, progress: progress),
    );
    final track = find.descendant(
      of: find.byType(GameProgressHud),
      matching: find.byType(CustomPaint),
    );
    CustomPainter painter() =>
        tester.widgetList<CustomPaint>(track).last.painter!;

    final before = painter();
    coins.value = 5;
    await tester.pump();
    expect(painter().shouldRepaint(before), isFalse);

    final samePlace = painter();
    progress.value = .5;
    await tester.pump();
    expect(painter().shouldRepaint(samePlace), isTrue);
  });

  for (final size in const [
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(430, 932),
    Size(768, 1024),
  ]) {
    testWidgets(
      'HUD lays out without overflow at ${size.width}x${size.height}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final level = ValueNotifier<int>(87);
        final coins = ValueNotifier<int>(9999999);
        final progress = ValueNotifier<double>(0);
        addTearDown(level.dispose);
        addTearDown(coins.dispose);
        addTearDown(progress.dispose);

        await tester.pumpWidget(
          _hud(level: level, coins: coins, progress: progress),
        );
        for (final p in const [0.0, .01, .5, 1.0]) {
          progress.value = p;
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
