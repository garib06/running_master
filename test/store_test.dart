import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:running_master/game/running_master_game.dart';
import 'package:running_master/game/runner_art.dart';
import 'package:running_master/game/ui/store_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('character roster', () {
    test('15 characters, classic free, prices by tier', () {
      expect(CharacterInfo.all, hasLength(15));
      expect(CharacterInfo.all.first.id, CharacterInfo.defaultId);
      expect(CharacterInfo.all.first.price, 0);
      expect(CharacterInfo.all.map((c) => c.id).toSet(), hasLength(15));
      for (final c in CharacterInfo.all.skip(1)) {
        expect([300, 800, 1500, 3000], contains(c.price), reason: c.id);
      }
    });

    test('old recolour skins migrate to the new roster', () {
      expect(CharacterInfo.migrate(null), 'classic');
      expect(CharacterInfo.migrate('Blue'), 'classic');
      expect(CharacterInfo.migrate('Mint'), 'ranger');
      expect(CharacterInfo.migrate('Gold'), 'guard');
      expect(CharacterInfo.migrate('Violet'), 'ninja');
      expect(CharacterInfo.migrate('viking'), 'viking');
      expect(CharacterInfo.migrate('nope'), 'classic');
    });

    test('generated sheets match the roster', () async {
      final art = RunnerArt();
      addTearDown(art.images.clearCache);
      await art.ready;
      expect(art.characters.map((c) => c.id).toSet(), {
        for (final c in CharacterInfo.all) c.id,
      });
      // Only the classic runner is resident until another is picked.
      expect(art.isCharacterLoaded('classic'), isTrue);
      expect(art.isCharacterLoaded('fire'), isFalse);
      expect(art.skinPrefix('fire'), '');
      await art.loadCharacter('fire');
      expect(art.isCharacterLoaded('fire'), isTrue);
      expect(art.skinPrefix('fire'), 'fire_');
      // Browsing many characters keeps a bounded number of sheets.
      for (final id in ['hero', 'ninja', 'robot', 'knight']) {
        await art.loadCharacter(id);
      }
      final loaded = CharacterInfo.all
          .where((c) => art.isCharacterLoaded(c.id))
          .length;
      expect(loaded, lessThanOrEqualTo(4));
    });
  });

  test('Store previews load without the full gameplay sheets', () async {
    final art = RunnerArt();
    addTearDown(art.images.clearCache);
    await art.ready;
    for (final id in ['hero', 'ninja', 'robot', 'knight', 'pirate', 'fire']) {
      await art.loadPreview(id);
      expect(art.isPreviewLoaded(id), isTrue, reason: id);
      expect(art.isCharacterLoaded(id), isFalse, reason: id);
    }
    expect(art.atlases.keys.where((k) => k.startsWith('atlases/players_')), [
      'atlases/players_classic.png',
    ]);
    // Browsing further keeps a bounded number of previews.
    for (final id in ['samurai', 'viking', 'skeleton', 'ice', 'crystal']) {
      await art.loadPreview(id);
    }
    final previews = art.atlases.keys.where(
      (k) =>
          k.startsWith('atlases/preview_') &&
          k != 'atlases/preview_classic.png',
    );
    expect(previews.length, lessThanOrEqualTo(6));
    // Picking one still loads its full sheet.
    await art.loadCharacter('crystal');
    expect(art.isCharacterLoaded('crystal'), isTrue);
  });

  group('buying', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'running_master.coins': 1000,
        'running_master.selected_skin': 'Gold',
      });
    });

    test('saved Gold pick migrates to an owned Gold Guard', () async {
      final game = RunningMasterGame();
      addTearDown(game.dispose);
      await game.loadProgress();
      expect(game.selectedSkin, 'guard');
      expect(game.owns('guard'), isTrue);
      expect(game.owns('classic'), isTrue);
    });

    test('buy deducts coins, persists and selects', () async {
      final game = RunningMasterGame();
      addTearDown(game.dispose);
      await game.loadProgress();
      expect(await game.buyCharacter('fire'), isFalse); // 3000 > 1000
      expect(await game.buyCharacter('ninja'), isTrue);
      expect(game.coins, 700);
      expect(game.selectedSkin, 'ninja');
      expect(await game.buyCharacter('ninja'), isFalse); // already owned
      final next = RunningMasterGame();
      addTearDown(next.dispose);
      await next.loadProgress();
      expect(next.coins, 700);
      expect(next.owns('ninja'), isTrue);
      expect(next.selectedSkin, 'ninja');
    });

    test('cannot select a character that is not owned', () async {
      final game = RunningMasterGame();
      addTearDown(game.dispose);
      await game.loadProgress();
      await game.selectSkin('crystal');
      expect(game.selectedSkin, 'guard');
    });
  });

  testWidgets('Store screen fits every supported size without overflow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'running_master.coins': 500});
    final game = RunningMasterGame();
    await tester.runAsync(() async {
      await game.loadProgress();
      await game.art.ready;
    });
    for (final size in const [
      Size(320, 568),
      Size(360, 640),
      Size(390, 844),
      Size(768, 1024),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StoreScreen(game: game)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byKey(const ValueKey('store-card-classic')), findsOneWidget);
      // Tap a card: focus moves and the button offers to buy it.
      await tester.tap(find.byKey(const ValueKey('store-card-hero')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('Buy'), findsOneWidget, reason: '$size');
      // Upgrades tab fits too.
      await tester.tap(find.byKey(const ValueKey('store-tab-1')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'upgrades $size');
      expect(find.byKey(const ValueKey('store-upgrade-army')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-tab-0')));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpWidget(const SizedBox());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    game.dispose();
  });

  testWidgets('the turning character repaints alone, not the card grid', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'running_master.coins': 500});
    final game = RunningMasterGame();
    await tester.runAsync(() async {
      await game.loadProgress();
      await game.art.ready;
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StoreScreen(game: game)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    RenderRepaintBoundary boundaryAbove(Finder f) => tester.renderObject(
      find.ancestor(of: f, matching: find.byType(RepaintBoundary)).first,
    ) as RenderRepaintBoundary;
    final grid = boundaryAbove(find.byType(GridView));
    final spin = boundaryAbove(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_SpinPainter',
      ),
    );
    final gridBefore =
        grid.debugSymmetricPaintCount + grid.debugAsymmetricPaintCount;
    final spinBefore =
        spin.debugSymmetricPaintCount + spin.debugAsymmetricPaintCount;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final gridPaints =
        grid.debugSymmetricPaintCount +
        grid.debugAsymmetricPaintCount -
        gridBefore;
    final spinPaints =
        spin.debugSymmetricPaintCount +
        spin.debugAsymmetricPaintCount -
        spinBefore;
    expect(gridPaints, 0);
    expect(spinPaints, greaterThan(0));
    // About 4 frames a second for a 16-frame turn in 4 s, not 60.
    expect(spinPaints, lessThan(20));
    await tester.pumpWidget(const SizedBox());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    game.dispose();
  });

  testWidgets('Upgrades tab buys Army and Income with coins', (tester) async {
    SharedPreferences.setMockInitialValues({'running_master.coins': 120});
    final game = RunningMasterGame();
    await tester.runAsync(() async {
      await game.loadProgress();
      await game.art.ready;
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StoreScreen(game: game)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('store-tab-1')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(game.upgradeCost(army: true), 50);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('buy-army')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(game.armyUpgrade, 1);
    expect(game.coins, 70);
    expect(game.upgradeCost(army: true), 90);
    // 70 < 90: refused, nothing spent.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('buy-army')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 400));
    expect(game.armyUpgrade, 1);
    expect(game.coins, 70);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('running_master.army'), 1);
    expect(prefs.getInt('running_master.coins'), 70);
    await tester.pumpWidget(const SizedBox());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    game.dispose();
  });

  test('every world has a themed castle with all parts', () async {
    final art = RunnerArt();
    addTearDown(art.images.clearCache);
    await art.ready;
    for (var i = 0; i < art.worlds.length; i++) {
      final world = (await art.loadWorld(i))!;
      final castle = world.info.castle!;
      expect(world.castle, isNotNull);
      expect(castle.facades, hasLength(3));
      for (final name in [
        ...castle.facades,
        castle.interior,
        castle.doorLeft,
        castle.doorRight,
        castle.flag,
      ]) {
        expect(art.clips[name], isNotNull, reason: name);
        expect(art.clips[name]!.atlas, castle.atlas, reason: name);
      }
      expect(castle.portal.left, greaterThan(.3));
      expect(castle.portal.right, lessThan(.7));
      expect(castle.portal.bottom, lessThanOrEqualTo(1));
    }
  });
}
