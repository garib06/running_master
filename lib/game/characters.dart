/// Store roster: every playable runner, its coin price and theme colour.
///
/// Ids match the generated sheets (`atlases/players_<id>.png`, see
/// tools/assets/characters.py).
class CharacterInfo {
  const CharacterInfo(this.id, this.name, this.price, this.color);

  final String id;
  final String name;

  /// Coins to unlock (0 = owned from the start).
  final int price;

  /// Theme colour (paint splats, Store card accents) as 0xRRGGBB.
  final int color;

  static const String defaultId = 'classic';

  static const List<CharacterInfo> all = [
    CharacterInfo('classic', 'Classic', 0, 0x2f86f6),
    CharacterInfo('hero', 'Hero', 300, 0xe23a3a),
    CharacterInfo('ranger', 'Ranger', 300, 0x2f9a4a),
    CharacterInfo('ninja', 'Ninja', 300, 0x8b3cf0),
    CharacterInfo('robot', 'Robot', 300, 0x9aa8bd),
    CharacterInfo('guard', 'Gold Guard', 800, 0xf6bf2a),
    CharacterInfo('knight', 'Knight', 800, 0x2453c9),
    CharacterInfo('pirate', 'Pirate', 800, 0xc8323a),
    CharacterInfo('astronaut', 'Astronaut', 800, 0xdfe4ee),
    CharacterInfo('samurai', 'Samurai', 1500, 0xb3202c),
    CharacterInfo('viking', 'Viking', 1500, 0xe07a2a),
    CharacterInfo('skeleton', 'Skeleton', 1500, 0xf1ecdc),
    CharacterInfo('ice', 'Ice', 3000, 0x8fdcff),
    CharacterInfo('fire', 'Fire', 3000, 0xff6a1a),
    CharacterInfo('crystal', 'Crystal', 3000, 0xc35cff),
  ];

  static CharacterInfo byId(String id) =>
      all.firstWhere((c) => c.id == id, orElse: () => all.first);

  static bool exists(String id) => all.any((c) => c.id == id);

  /// Saved picks from the old recolour skins.
  static String migrate(String? saved) => switch (saved) {
    'Blue' || null => defaultId,
    'Mint' => 'ranger',
    'Gold' => 'guard',
    'Violet' => 'ninja',
    _ => exists(saved) ? saved : defaultId,
  };
}
