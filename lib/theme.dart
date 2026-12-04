/// The look: Stagfoo's bloom mood (picopages' pink checker and frosted glass)
/// in light mode, and night (obsidian grid, lime accent) in dark mode.
///
/// Every value comes from the stagfoo_design package. [Paper] keeps the role
/// names the rest of the app already used, so the screens ask for "ink" or
/// "edge" and get whichever mood is showing.
library;

import 'package:flutter/material.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'card_style.dart';

/// The mascot: a Stagfoo critter. Seed 998375 is the stack of rectangles (tabs
/// over tiles) picked from the mascot maker's candidates for "picotabs"; the
/// name gives its faces for each state.
const mascot = 'picotabs';
const mascotSeed = 998375;

class Paper {
  /// The mood showing now. Set by the app's builder from the theme, which
  /// follows the phone's light/dark setting.
  static SfMoodTokens mood = SfMoodTokens.bloom;

  static bool get night => mood.brightness == Brightness.dark;

  static Color get ground => mood.bg;
  static Color get surface => mood.surface;
  static Color get glass => mood.glass;
  static Color get rim => mood.rim;
  static Color get edge => mood.line;
  static Color get ink => mood.ink;
  static Color get dim => mood.inkSoft;
  static Color get accent => mood.accent;
  static Color get onAccent => mood.onAccent;
  static Color get shadow => mood.shadow;

  /// Removing things. The theme's error red, not an accent: it is a warning.
  static const danger = Color(0xFFE5484D);

  /// The cell outline shown while arranging. Only ever visible then: a grid
  /// drawn all the time is a spreadsheet.
  static Color get gap => mood.ink.withValues(alpha: night ? 0.18 : 0.14);
}

class Metrics {
  /// Four across, matching picopages. Locked, because a tile's stored column
  /// only means anything against a fixed count — change it and every saved
  /// layout shifts.
  static const columns = 4;

  static const gutter = 10.0;

  /// Stagfoo's card radius. Tiles are cards.
  static const tileRadius = SfRadius.lg;
  static const tabBarHeight = 52.0;
}

Color colorOf(String key) => Color(colorForKey(key).value);

/// What to draw on top of [background].
///
/// The threshold is the WCAG contrast crossover: dark text reads on a
/// background above about 0.179 relative luminance, white below it.
Color onPaperFor(Color background) => background.computeLuminance() > 0.179
    ? const Color(0xFF221F1A)
    : Colors.white;

Color onPaperForKey(String key) => onPaperFor(colorOf(key));

/// Outfit, Stagfoo's typeface, at any size and weight.
TextStyle text({
  required double size,
  int weight = 500,
  Color? color,
  double? letterSpacing,
  double? height,
}) =>
    TextStyle(
      fontFamily: SfFonts.display,
      package: SfFonts.package,
      fontSize: size,
      color: color ?? Paper.ink,
      fontWeight: FontWeight.values.firstWhere(
        (candidate) => candidate.value == weight,
        orElse: () => FontWeight.normal,
      ),
      fontVariations: [FontVariation('wght', weight.toDouble())],
      letterSpacing: letterSpacing,
      height: height,
    );
