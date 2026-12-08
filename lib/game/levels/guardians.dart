/// The Guardian bosses that end every level, and which one guards which
/// level.
class GuardianInfo {
  const GuardianInfo(this.id, this.name, this.badge, this.color);

  /// Sheet / sound id ('knight' is the classic purple-and-gold boss).
  final String id;

  /// Display name.
  final String name;

  /// Short upper-case label for the in-game count badge.
  final String badge;

  /// Accent colour (ARGB).
  final int color;

  /// Clip prefix in animations.json: `boss`, `boss_attack`, `boss_swell` for
  /// the knight, `boss_<id>`, `boss_<id>_attack`, ... for the others.
  String get prefix => id == 'knight' ? 'boss' : 'boss_$id';

  /// The sprite sheet holding this Guardian's clips.
  String get atlas =>
      id == 'knight' ? 'atlases/boss.png' : 'atlases/boss_$id.png';
}

abstract final class Guardians {
  static const knight = GuardianInfo(
    'knight',
    'Royal Knight',
    'KNIGHT',
    0xff8a4dff,
  );

  static const List<GuardianInfo> all = [
    knight,
    GuardianInfo('golem', 'Stone Golem', 'GOLEM', 0xff8e93a6),
    GuardianInfo('ogre', 'Swamp Ogre', 'OGRE', 0xff7cbf4e),
    GuardianInfo('yeti', 'Frost Yeti', 'YETI', 0xff7fc8ff),
    GuardianInfo('magma', 'Magma Brute', 'MAGMA', 0xffff7a1a),
    GuardianInfo('pharaoh', 'Sand Pharaoh', 'PHARAOH', 0xfff4c430),
    GuardianInfo('shadow', 'Shadow Samurai', 'SAMURAI', 0xffc8324a),
  ];

  static GuardianInfo byId(String id) =>
      all.firstWhere((g) => g.id == id, orElse: () => knight);

  /// The Guardian of [level]. Levels come in shuffled blocks of seven, so
  /// every Guardian shows up once per block in a random-looking order, the
  /// same one never guards two levels in a row, and level 1 is the knight.
  /// Independent of the level layout generator, so layouts never change.
  static GuardianInfo forLevel(int level) {
    final i = _index(level);
    final block = i ~/ all.length;
    final order = _block(block);
    if (block > 0 && order.first == _block(block - 1).last) {
      final t = order[0];
      order[0] = order[1];
      order[1] = t;
    }
    return all[order[i % all.length]];
  }

  static int _index(int level) => level < 1 ? 0 : level - 1;

  static List<int> _block(int b) {
    final order = List<int>.generate(all.length, (i) => i);
    var seed = (b * 2654435761 + 0x9e3779b9) & 0x7fffffff;
    for (var i = order.length - 1; i > 0; i--) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      final j = seed % (i + 1);
      final t = order[i];
      order[i] = order[j];
      order[j] = t;
    }
    if (b == 0) {
      final k = order.indexOf(0);
      order[k] = order[0];
      order[0] = 0;
    }
    return order;
  }
}
