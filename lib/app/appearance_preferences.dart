import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const appearancePreference = 'appearance';

const accents = {
  'Emerald': 0xff3fb950,
  'Sapphire': 0xff599df5,
  'Amethyst': 0xffb392f0,
  'Crimson': 0xffed646e,
  'Amber': 0xffe6ad49,
  'Arctic': 0xff68ced9,
  'Rose': 0xffef99bd,
  'Silver': 0xffb9c1ca,
};

const lightAccents = [
  0xff247a3b,
  0xff245eaa,
  0xff7148b1,
  0xffb52e41,
  0xff8b5a0a,
  0xff006c78,
  0xffa23c70,
  0xff59636f,
];

enum OdinPalette {
  dark(
    0x090b0d,
    0x111417,
    0x161b22,
    0x252b30,
    0xe6edf3,
    0x8b949e,
    0x3d464f,
    0x3fb950,
    0xff8585,
  ),
  light(
    0xf0f2f5,
    0xffffff,
    0xe9edf1,
    0xcdd3db,
    0x20262e,
    0x606b78,
    0xd3dae2,
    0x247a3b,
    0xb52e41,
  );

  const OdinPalette(
    this._background,
    this._surface,
    this._raised,
    this._border,
    this._text,
    this._secondary,
    this._progressTrack,
    this._success,
    this._error,
  );
  final int _background,
      _surface,
      _raised,
      _border,
      _text,
      _secondary,
      _progressTrack,
      _success,
      _error;
  bool get isLight => this == light;
  Color get background => _opaque(_background);
  Color get surface => _opaque(_surface);
  Color get raised => _opaque(_raised);
  Color get border => _opaque(_border);
  Color get text => _opaque(_text);
  Color get secondary => _opaque(_secondary);
  Color get progressTrack => _opaque(_progressTrack);
  Color get success => _opaque(_success);
  Color get error => _opaque(_error);
  Color preset(int index) =>
      Color(isLight ? lightAccents[index] : accents.values.elementAt(index));

  double minimumContrast(Color color) => [
    background,
    surface,
    raised,
  ].map((base) => contrast(color, base)).reduce(math.min);
}

extension OdinThemeColors on BuildContext {
  OdinPalette get odin => Theme.of(this).brightness == Brightness.light
      ? OdinPalette.light
      : OdinPalette.dark;
}

Color _opaque(int rgb) => Color(0xff000000 | (rgb & 0xffffff));
String colorHex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

double contrast(Color a, Color b) {
  final first = a.computeLuminance() + .05;
  final second = b.computeLuminance() + .05;
  return math.max(first, second) / math.min(first, second);
}

Color accentForeground(Color color) =>
    contrast(color, Colors.black) >= contrast(color, Colors.white)
    ? Colors.black
    : Colors.white;

Color correctedAccent(Color original, OdinPalette palette, {double floor = 2}) {
  if (palette.minimumContrast(original) >= floor) return original;
  final r = _linear(original.r);
  final g = _linear(original.g);
  final b = _linear(original.b);
  final l = math
      .pow(.4122214708 * r + .5363325363 * g + .0514459929 * b, 1 / 3)
      .toDouble();
  final m = math
      .pow(.2119034982 * r + .6806995451 * g + .1073969566 * b, 1 / 3)
      .toDouble();
  final s = math
      .pow(.0883024619 * r + .2817188376 * g + .6299787005 * b, 1 / 3)
      .toDouble();
  final lightness = .2104542553 * l + .7936177850 * m - .0040720468 * s;
  final a = 1.9779984951 * l - 2.4285922050 * m + .4505937099 * s;
  final chromaAxisB = .0259040371 * l + .7827717662 * m - .8086757660 * s;
  final target = palette.isLight ? 0.0 : 1.0;
  var low = 0.0;
  var high = 1.0;
  var result = palette.isLight ? Colors.black : Colors.white;
  // Evaluate rounded sRGB so the displayed color still meets the threshold.
  for (var i = 0; i < 20; i++) {
    final step = (low + high) / 2;
    final candidate = _gamutMappedOklab(
      lightness + (target - lightness) * step,
      a,
      chromaAxisB,
    );
    if (palette.minimumContrast(candidate) >= floor) {
      high = step;
      result = candidate;
    } else {
      low = step;
    }
  }
  return result;
}

double _linear(double channel) => channel <= .04045
    ? channel / 12.92
    : math.pow((channel + .055) / 1.055, 2.4).toDouble();

Color _gamutMappedOklab(double lightness, double a, double b) {
  // Scale both chroma axes together only when necessary to stay in sRGB.
  (double, double, double) rgb(double scale) {
    double cube(double value) => value * value * value;
    final l = cube(lightness + (.3963377774 * a + .2158037573 * b) * scale);
    final m = cube(lightness - (.1055613458 * a + .0638541728 * b) * scale);
    final s = cube(lightness - (.0894841775 * a + 1.2914855480 * b) * scale);
    return (
      4.0767416621 * l - 3.3077115913 * m + .2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - .3413193965 * s,
      -.0041960863 * l - .7034186147 * m + 1.7076147010 * s,
    );
  }

  bool inGamut((double, double, double) color) => [
    color.$1,
    color.$2,
    color.$3,
  ].every((channel) => channel >= 0 && channel <= 1);
  var color = rgb(1);
  if (!inGamut(color)) {
    var low = 0.0;
    var high = 1.0;
    color = rgb(0);
    for (var i = 0; i < 14; i++) {
      final mid = (low + high) / 2;
      final candidate = rgb(mid);
      if (inGamut(candidate)) {
        low = mid;
        color = candidate;
      } else {
        high = mid;
      }
    }
  }
  int srgb(double linear) {
    final channel = linear <= .0031308
        ? 12.92 * linear
        : 1.055 * math.pow(linear, 1 / 2.4) - .055;
    return (channel * 255).round().clamp(0, 255);
  }

  return Color.fromARGB(255, srgb(color.$1), srgb(color.$2), srgb(color.$3));
}

class OdinAppearance {
  const OdinAppearance({
    this.palette = OdinPalette.dark,
    this.preset = 0,
    this.custom,
    this.doNotAdjust = false,
  });

  static const customIndex = 8;
  // Stage 4 always stored an RGB value. Preserve it when this bit is absent.
  static const _noCustom = 1 << 30;
  final OdinPalette palette;
  final int preset;
  final Color? custom;
  final bool doNotAdjust;
  bool get isCustom => preset == customIndex;
  Color get accent {
    if (!isCustom) return palette.preset(preset);
    final raw = custom ?? palette.preset(0);
    return doNotAdjust ? raw : correctedAccent(raw, palette);
  }

  Color get externalAccent => correctedAccent(accent, palette, floor: 4.5);

  // One SQLite preference keeps the applied identity and its saved draft atomic.
  int get encoded =>
      ((custom?.toARGB32() ?? accents.values.first) & 0xffffff) |
      (custom == null ? _noCustom : 0) |
      (doNotAdjust ? 1 << 24 : 0) |
      (preset << 25) |
      (palette.index << 29);

  factory OdinAppearance.fromPreferences(Map<String, int> preferences) {
    final encoded = preferences[appearancePreference];
    if (encoded != null) {
      final preset = (encoded >> 25) & 15;
      if (preset <= customIndex) {
        return OdinAppearance(
          palette: OdinPalette.values[(encoded >> 29) & 1],
          preset: preset,
          custom: encoded & _noCustom == 0 ? _opaque(encoded) : null,
          doNotAdjust: (encoded & (1 << 24)) != 0,
        );
      }
    }
    final legacy = preferences['accent'];
    if (legacy == null) return const OdinAppearance();
    final preset = accents.values.toList().indexOf(_opaque(legacy).toARGB32());
    return preset >= 0
        ? OdinAppearance(preset: preset)
        : OdinAppearance(preset: customIndex, custom: _opaque(legacy));
  }

  OdinAppearance copyWith({
    OdinPalette? palette,
    int? preset,
    Color? custom,
    bool? doNotAdjust,
  }) => OdinAppearance(
    palette: palette ?? this.palette,
    preset: preset ?? this.preset,
    custom: custom ?? this.custom,
    doNotAdjust: doNotAdjust ?? this.doNotAdjust,
  );
}
