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
      expect(find.textContaining('BUY'), findsOneWidget, reason: '$size');
    }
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
