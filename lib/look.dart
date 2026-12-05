/// Themes ("looks"): everything about how the launcher is drawn that a person
/// can change, in a form small enough to fit in a QR code.
///
/// A look is colours, the page pattern, the tile shape and a font. Pictures
/// (tab backgrounds, custom icons) are not part of it: they are kilobytes to
/// megabytes, and a QR code comfortably holds about one.
///
/// It becomes a Stagfoo mood ([toMood]), so every widget that already follows
/// the mood (the dock, pills, sheets and dialogs) follows the look too, and no
/// screen needs to know looks exist.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

enum PagePattern { checker, grid, dots, stripes, plain }

enum LookFont {
  outfit('Outfit'),
  mono('Space Mono'),
  sans('Sans'),
  serif('Serif');

  const LookFont(this.label);
  final String label;

  /// The family to ask for. Outfit and Space Mono come with the Stagfoo
  /// package; sans and serif are the phone's own, by Android's generic names.
  String get family => switch (this) {
        LookFont.outfit => SfFonts.display,
        LookFont.mono => SfFonts.mono,
        LookFont.sans => 'sans-serif',
        LookFont.serif => 'serif',
      };

  String? get package =>
      this == LookFont.outfit || this == LookFont.mono ? SfFonts.package : null;
}

@immutable
class Look {
  const Look({
    required this.name,
    required this.ground,
    required this.groundAlt,
    required this.glass,
    required this.rim,
    required this.ink,
    required this.inkSoft,
    required this.accent,
    this.pattern = PagePattern.checker,
    this.patternSize = 22,
    this.glow = true,
    this.radius = 26,
    this.rimWidth = 2,
    this.shadow = 1,
    this.gutter = 10,
    this.labels = true,
    this.font = LookFont.outfit,
  });

  final String name;

  /// The page, and the colour its pattern is drawn in.
  final Color ground, groundAlt;

  /// Tile fill (its alpha is how see-through tiles are) and tile border.
  final Color glass, rim;

  /// Text, quieter text, and the one colour for the main action.
  final Color ink, inkSoft, accent;

  final PagePattern pattern;

  /// The pattern's cell, in logical pixels.
  final double patternSize;

  /// Stagfoo's soft blurred colour spots over the page.
  final bool glow;

  /// Tile corner radius, border width, shadow strength (0 to 1) and the gap
  /// between tiles.
  final double radius, rimWidth, shadow, gutter;

  /// Names under app icons.
  final bool labels;

  final LookFont font;

  bool get dark => ground.computeLuminance() < 0.25;

  /// Text on the accent: near-black or white, whichever contrasts more.
  Color get onAccent {
    const darkInk = Color(0xFF0D0D11);
    final a = accent.computeLuminance();
    final onDark = (a + 0.05) / (darkInk.computeLuminance() + 0.05);
    final onWhite = 1.05 / (a + 0.05);
    return onDark > onWhite ? darkInk : Colors.white;
  }

  // ---------------------------------------------------------------- presets

  /// Stagfoo's bloom and night, exactly: "Auto" picks between these by the
  /// phone's light/dark setting, and they must draw just as before looks.
  static const bloom = Look(
    name: 'Bloom',
    ground: Color(0xFFFFE3EF),
    groundAlt: Color(0xFFFFCFE4),
    glass: Color(0x9EFFFFFF),
    rim: Color(0xEBFFFFFF),
    ink: Color(0xFF3F3A52),
    inkSoft: Color(0xFF8A879B),
    accent: Color(0xFF8E6FE0),
  );

  static const night = Look(
    name: 'Night',
    ground: Color(0xFF0D0D11),
    // Stagfoo's grid line colour at the 45% it is drawn with.
    groundAlt: Color(0x732E2E42),
    glass: Color(0xD9121218),
    rim: Color(0x1FFFFFFF),
    ink: Color(0xFFFFFFFF),
    inkSoft: Color(0xFFA0A0B5),
    accent: Color(0xFFC6FF00),
    pattern: PagePattern.grid,
    patternSize: 16,
  );

  static const presets = [
    bloom,
    night,
    Look(
      name: 'Sorbet',
      ground: Color(0xFFFFF4D6),
      groundAlt: Color(0xFFFFE9B0),
      glass: Color(0xB3FFFFFF),
      rim: Color(0xFFFFFFFF),
      ink: Color(0xFF3B2F1E),
      inkSoft: Color(0xFF9A8466),
      accent: Color(0xFFFF6EC1),
      pattern: PagePattern.stripes,
      patternSize: 18,
      radius: 32,
      shadow: 0.8,
    ),
    Look(
      name: 'Lagoon',
      ground: Color(0xFF0B2540),
      groundAlt: Color(0xFF1B4470),
      glass: Color(0xB30E2E50),
      rim: Color(0x3300E1FF),
      ink: Color(0xFFE8F7FF),
      inkSoft: Color(0xFF8FB5CC),
      accent: Color(0xFF00E1FF),
      pattern: PagePattern.dots,
      patternSize: 20,
      radius: 20,
      rimWidth: 1.5,
      shadow: 0.6,
      font: LookFont.sans,
    ),
    Look(
      name: 'Paper',
      ground: Color(0xFFFBF6EC),
      groundAlt: Color(0xFFEDE3CF),
      glass: Color(0xF2FFFFFF),
      rim: Color(0xFFE2D6BE),
      ink: Color(0xFF2B2620),
      inkSoft: Color(0xFF857A6A),
      accent: Color(0xFFD9462B),
      pattern: PagePattern.plain,
      glow: false,
      radius: 10,
      rimWidth: 1,
      shadow: 0.3,
      font: LookFont.serif,
    ),
    Look(
      name: 'Terminal',
      ground: Color(0xFF050805),
      groundAlt: Color(0x2633FF66),
      glass: Color(0xCC0A140A),
      rim: Color(0x6633FF66),
      ink: Color(0xFF7CFF8A),
      inkSoft: Color(0xFF3FA85A),
      accent: Color(0xFF33FF66),
      pattern: PagePattern.grid,
      patternSize: 16,
      glow: false,
      radius: 4,
      rimWidth: 1,
      shadow: 0,
      gutter: 8,
      font: LookFont.mono,
    ),
  ];

  // ------------------------------------------------------------- the mood

  /// This look as a Stagfoo mood. Bloom and night come back as Stagfoo's own
  /// tokens, untouched; anything else has the roles a look does not set
  /// (surface, lines, shadow) worked out from the ones it does.
  SfMoodTokens toMood() {
    if (code == bloom.code) return SfMoodTokens.bloom;
    if (code == night.code) return SfMoodTokens.night;
    final base = dark ? SfMoodTokens.night : SfMoodTokens.bloom;
    final opaque = glass.withValues(alpha: glass.a < 0.85 ? 0.85 : glass.a);
    return SfMoodTokens(
      name: name,
      brightness: dark ? Brightness.dark : Brightness.light,
      bg: ground,
      bgAlt: groundAlt.withValues(alpha: 1),
      surface: Color.alphaBlend(opaque, ground),
      glass: glass,
      rim: rim,
      ink: ink,
      inkSoft: inkSoft,
      line: Color.lerp(ground, ink, 0.16)!,
      accent: accent,
      onAccent: onAccent,
      highlight: accent,
      good: base.good,
      shadow: dark
          ? Colors.black.withValues(alpha: 0.45 * shadow)
          : ink.withValues(alpha: 0.16 * shadow),
      glow: base.glow,
      bloomColors: base.bloomColors,
      pattern: pattern == PagePattern.grid ? SfPattern.grid : SfPattern.checker,
    );
  }

  /// The app's ThemeData for this look, font included.
  ThemeData toTheme() {
    final theme = SfTheme.build(toMood());
    if (font == LookFont.outfit) return theme;
    return theme.copyWith(
      textTheme: theme.textTheme.apply(
        fontFamily: font.family,
        package: font.package,
      ),
    );
  }

  // ------------------------------------------------------------ the code

  /// Version of the packed form. Bump it, and keep reading the old one, if a
  /// field is ever added: a QR code printed today should still work.
  static const _version = 1;
  static const _maxName = 32;

  /// The look packed into bytes and then base64url: about 80 characters, so
  /// its QR code stays small enough to scan off a phone screen.
  String get code {
    final name = utf8.encode(this.name.trim());
    final cut = name.length > _maxName ? name.sublist(0, _maxName) : name;
    final out = BytesBuilder()
      ..addByte(_version);
    for (final colour in [ground, groundAlt, glass, rim, ink, inkSoft, accent]) {
      final argb = colour.toARGB32();
      out.add([argb >> 24 & 0xFF, argb >> 16 & 0xFF, argb >> 8 & 0xFF, argb & 0xFF]);
    }
    out
      ..addByte(pattern.index)
      ..addByte(patternSize.round().clamp(4, 64))
      ..addByte(radius.round().clamp(0, 40))
      ..addByte((rimWidth * 10).round().clamp(0, 40))
      ..addByte((shadow * 100).round().clamp(0, 100))
      ..addByte(gutter.round().clamp(2, 20))
      ..addByte((labels ? 1 : 0) | (glow ? 2 : 0))
      ..addByte(font.index)
      ..addByte(cut.length)
      ..add(cut);
    return base64Url.encode(out.toBytes()).replaceAll('=', '');
  }

  /// The look in [code], or null if it is not one. Never throws: the code
  /// arrives from a QR code or a pasted link, so anything at all may be in it.
  static Look? fromCode(String code) {
    try {
      final padded = code.trim() + '=' * ((4 - code.trim().length % 4) % 4);
      final b = base64Url.decode(padded);
      if (b.length < 38 || b[0] != _version) return null;
      Color colour(int at) =>
          Color(b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3]);
      T pick<T>(List<T> values, int i) => i < values.length ? values[i] : values[0];
      final nameLength = b[37];
      if (b.length < 38 + nameLength) return null;
      return Look(
        ground: colour(1),
        groundAlt: colour(5),
        glass: colour(9),
        rim: colour(13),
        ink: colour(17),
        inkSoft: colour(21),
        accent: colour(25),
        pattern: pick(PagePattern.values, b[29]),
        patternSize: b[30].clamp(4, 64).toDouble(),
        radius: b[31].clamp(0, 40).toDouble(),
        rimWidth: b[32].clamp(0, 40) / 10,
        shadow: b[33].clamp(0, 100) / 100,
        gutter: b[34].clamp(2, 20).toDouble(),
        labels: b[35] & 1 != 0,
        glow: b[35] & 2 != 0,
        font: pick(LookFont.values, b[36]),
        name: utf8.decode(b.sublist(38, 38 + nameLength), allowMalformed: true),
      );
    } catch (_) {
      return null;
    }
  }

  /// The link a QR code carries. An https page rather than picotabs:// itself,
  /// because camera apps and Google Lens only offer to open web links: the
  /// page hands over to the app, and works as a plain link in a chat too.
  String get link => '$shareBase#$code';

  static const shareBase = 'https://stagfoo.github.io/picotabs/theme/';

  /// The look in any link or text that carries one: the https link, a
  /// picotabs:// link, or a bare code.
  static Look? fromLink(String text) {
    final trimmed = text.trim();
    final hash = trimmed.lastIndexOf('#');
    if (hash >= 0) return fromCode(trimmed.substring(hash + 1));
    const scheme = 'picotabs://theme/';
    if (trimmed.startsWith(scheme)) {
      return fromCode(trimmed.substring(scheme.length));
    }
    return fromCode(trimmed);
  }

  Look copyWith({
    String? name,
    Color? ground,
    Color? groundAlt,
    Color? glass,
    Color? rim,
    Color? ink,
    Color? inkSoft,
    Color? accent,
    PagePattern? pattern,
    double? patternSize,
    bool? glow,
    double? radius,
    double? rimWidth,
    double? shadow,
    double? gutter,
    bool? labels,
    LookFont? font,
  }) =>
      Look(
        name: name ?? this.name,
        ground: ground ?? this.ground,
        groundAlt: groundAlt ?? this.groundAlt,
        glass: glass ?? this.glass,
        rim: rim ?? this.rim,
        ink: ink ?? this.ink,
        inkSoft: inkSoft ?? this.inkSoft,
        accent: accent ?? this.accent,
        pattern: pattern ?? this.pattern,
        patternSize: patternSize ?? this.patternSize,
        glow: glow ?? this.glow,
        radius: radius ?? this.radius,
        rimWidth: rimWidth ?? this.rimWidth,
        shadow: shadow ?? this.shadow,
        gutter: gutter ?? this.gutter,
        labels: labels ?? this.labels,
        font: font ?? this.font,
      );

  @override
  bool operator ==(Object other) => other is Look && other.code == code;

  @override
  int get hashCode => code.hashCode;
}
