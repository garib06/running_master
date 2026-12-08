import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:running_master/game/levels/level_definition.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:running_master/game/ui/result_popups.dart';
import 'package:running_master/game/ui/store_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, Widget popup, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: popup)));
  await tester.pump(const Duration(milliseconds: 1500));
}

void main() {
  const sizes = [
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(768, 1024),
  ];

  test('stars grow with the runners left over the Guardian', () {
    expect(GameResultPopup.starsFor(survivors: 4, guardian: 36), 1);
    expect(GameResultPopup.starsFor(survivors: 14, guardian: 36), 2);
    expect(GameResultPopup.starsFor(survivors: 40, guardian: 36), 3);
    expect(GameResultPopup.starsFor(survivors: 25, guardian: 16), 2);
  });

  test('the two-step tip is true', () {
    const gate = LevelEvent(
      at: 0,
      kind: LevelEventKind.gate,
      value: 0,
      label: '×3-10',
    );
    const plus = LevelEvent(
      at: 0,
      kind: LevelEventKind.gate,
      value: 10,
      label: '+10',
    );
    expect(gate.applyTo(10), lessThanOrEqualTo(plus.applyTo(10)));
    expect(gate.applyTo(11), greaterThan(plus.applyTo(11)));
  });

  for (final size in sizes) {
    testWidgets('PID win keeps only ad Next and Home on $size', (tester) async {
      await _pump(
        tester,
        GameResultPopup.win(
          level: 7,
          worldName: 'Starry Night',
          reward: 186,
          survivors: 93,
          stars: 3,
          nextShowsAd: true,
          onNext: () {},
          onHome: () {},
        ),
        size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Next Level · Ad'), findsOneWidget);
      expect(find.byKey(const ValueKey('victory-home')), findsOneWidget);
      expect(find.byKey(const ValueKey('victory-double-coins')), findsNothing);
      expect(find.text('Replay'), findsNothing);
    });

    testWidgets('win popup buttons work and fit on $size', (tester) async {
      final taps = <String>[];
      await _pump(
        tester,
        GameResultPopup.win(
          level: 7,
          worldName: 'Starry Night',
          reward: 186,
          survivors: 93,
          stars: 3,
          onNext: () => taps.add('next'),
          onDoubleCoins: () => taps.add('double'),
          onHome: () => taps.add('home'),
        ),
        size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('LEVEL COMPLETE!'), findsOneWidget);
      expect(find.text('+186'), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      for (final k in [
        'victory-next',
        'victory-double-coins',
        'victory-home',
      ]) {
        final r = tester.getRect(find.byKey(ValueKey(k)));
        expect(
          Offset.zero & size,
          isNot(
            predicate<Rect>(
              (s) =>
                  !s.contains(r.topLeft) ||
                  !s.contains(r.bottomRight - const Offset(.1, .1)),
            ),
          ),
          reason: '$k on $size',
        );
        await tester.tap(find.byKey(ValueKey(k)));
        await tester.pump();
      }
      expect(taps, ['next', 'double', 'home']);
    });

    testWidgets('loss popup buttons work and fit on $size', (tester) async {
      final taps = <String>[];
      await _pump(
        tester,
        GameResultPopup.lose(
          level: 4,
          worldName: 'Candy Hills',
          progress: .76,
          tip: GameResultPopup.tips.first,
          onRetry: () => taps.add('retry'),
          onUpgrade: () => taps.add('upgrade'),
          onHome: () => taps.add('home'),
        ),
        size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('LEVEL FAILED'), findsOneWidget);
      expect(find.text('76%'), findsOneWidget);
      for (final k in ['defeat-retry', 'defeat-upgrade', 'defeat-home']) {
        await tester.tap(find.byKey(ValueKey(k)));
        await tester.pump();
      }
      expect(taps, ['retry', 'upgrade', 'home']);
    });
  }

  testWidgets('Upgrade opens the Shop on its Upgrades tab', (tester) async {
    SharedPreferences.setMockInitialValues({'running_master.coins': 300});
    final game = RunningMasterGame();
    await tester.runAsync(game.loadProgress);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(home: StoreScreen(game: game, initialTab: 1)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('store-upgrade-army')), findsOneWidget);
  });
}
