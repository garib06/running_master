import 'dart:ui';

/// The 8 game worlds (backdrop, ground, road edges, roadside scenery). Each
/// level uses the next world, so consecutive levels always look different;
/// retrying a level keeps its world. Mirrors `tools/assets/worlds.py`.
class WorldTheme {
  const WorldTheme({
    required this.id,
    required this.name,
    required this.accent,
    required this.accent2,
    required this.sky,
    required this.night,
    required this.icon,
  });

  final String id;
  final String name;

  /// Main and secondary accent (banners, HUD, buttons).
  final Color accent;
  final Color accent2;

  /// Sky colour at the top of the screen (HUD contrast).
  final Color sky;
  final bool night;

  /// Short emoji-free glyph label used in the HUD chip.
  final String icon;

  static const List<WorldTheme> all = [
    WorldTheme(
      id: 'bay',
      name: 'Sunset Bay',
      accent: Color(0xffff6f8a),
      accent2: Color(0xffffd166),
      sky: Color(0xff5b4fc4),
      night: false,
      icon: 'BAY',
    ),
    WorldTheme(
      id: 'valley',
      name: 'Lavender Valley',
      accent: Color(0xff8a5cff),
      accent2: Color(0xffffd36b),
      sky: Color(0xff3f43a8),
      night: false,
      icon: 'VALLEY',
    ),
    WorldTheme(
      id: 'forest',
      name: 'Twilight Forest',
      accent: Color(0xff2fbf8a),
      accent2: Color(0xffffe08a),
      sky: Color(0xff232a6e),
      night: true,
      icon: 'FOREST',
    ),
    WorldTheme(
      id: 'candy',
      name: 'Candy Hills',
      accent: Color(0xffff5fae),
      accent2: Color(0xff7ee0d0),
      sky: Color(0xff8fb0ff),
      night: false,
      icon: 'CANDY',
    ),
    WorldTheme(
      id: 'frost',
      name: 'Frost Lake',
      accent: Color(0xff3f8cff),
      accent2: Color(0xffbdf3ff),
      sky: Color(0xff2c3a90),
      night: false,
      icon: 'FROST',
    ),
    WorldTheme(
      id: 'dunes',
      name: 'Desert Dusk',
      accent: Color(0xffff7a3d),
      accent2: Color(0xffffd166),
      sky: Color(0xff4a3f9e),
      night: false,
      icon: 'DUNES',
    ),
    WorldTheme(
      id: 'starry',
      name: 'Starry Night',
      accent: Color(0xff7b6cf6),
      accent2: Color(0xffffe36b),
      sky: Color(0xff0d0b33),
      night: true,
      icon: 'NIGHT',
    ),
  ];

  static int get count => all.length;

  /// World index for [level] (1-based): level 1 -> 0, 2 -> 1, ... wraps.
  static int indexForLevel(int level) =>
      ((level < 1 ? 1 : level) - 1) % all.length;

  static WorldTheme forLevel(int level) => all[indexForLevel(level)];
}
