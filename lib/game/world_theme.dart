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
      id: 'city',
      name: 'Sunny City',
      accent: Color(0xff7a4cff),
      accent2: Color(0xffffc02e),
      sky: Color(0xff2f7fe0),
      night: false,
      icon: 'CITY',
    ),
    WorldTheme(
      id: 'snow',
      name: 'Snow Peaks',
      accent: Color(0xff2f7bff),
      accent2: Color(0xffd9f1ff),
      sky: Color(0xff3a86e0),
      night: false,
      icon: 'SNOW',
    ),
    WorldTheme(
      id: 'desert',
      name: 'Desert Canyon',
      accent: Color(0xffff7a1f),
      accent2: Color(0xffffd166),
      sky: Color(0xff3d8fe0),
      night: false,
      icon: 'SAND',
    ),
    WorldTheme(
      id: 'tropical',
      name: 'Tropic Lagoon',
      accent: Color(0xff14b8c8),
      accent2: Color(0xffffd23f),
      sky: Color(0xff2f8be6),
      night: false,
      icon: 'SEA',
    ),
    WorldTheme(
      id: 'sky',
      name: 'Cloud Kingdom',
      accent: Color(0xff8a5cff),
      accent2: Color(0xffffc94a),
      sky: Color(0xff4a8ff0),
      night: false,
      icon: 'SKY',
    ),
    WorldTheme(
      id: 'royal',
      name: 'Royal Valley',
      accent: Color(0xff2f6bff),
      accent2: Color(0xffffc531),
      sky: Color(0xff3384e0),
      night: false,
      icon: 'KING',
    ),
    WorldTheme(
      id: 'neon',
      name: 'Neon Metro',
      accent: Color(0xffff3cc7),
      accent2: Color(0xff36f1ff),
      sky: Color(0xff0b0626),
      night: true,
      icon: 'NEON',
    ),
    WorldTheme(
      id: 'lava',
      name: 'Lava Lands',
      accent: Color(0xffff4a1f),
      accent2: Color(0xffffb347),
      sky: Color(0xff2a0f2e),
      night: true,
      icon: 'LAVA',
    ),
  ];

  static int get count => all.length;

  /// World index for [level] (1-based): level 1 -> 0, 2 -> 1, ... wraps.
  static int indexForLevel(int level) =>
      ((level < 1 ? 1 : level) - 1) % all.length;

  static WorldTheme forLevel(int level) => all[indexForLevel(level)];
}
