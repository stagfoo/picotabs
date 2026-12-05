import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picotabs/look.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

void main() {
  group('the share code', () {
    test('every preset comes back exactly as it went in', () {
      for (final look in Look.presets) {
        final back = Look.fromCode(look.code);
        expect(back, look, reason: look.name);
        expect(back!.name, look.name);
        expect(back.font, look.font);
        expect(back.pattern, look.pattern);
        expect(back.rimWidth, look.rimWidth);
      }
    });

    test('is short enough for a small QR code', () {
      final long = Look.bloom.copyWith(name: 'x' * 200);
      expect(Look.bloom.link.length, lessThan(120));
      // Names are cut, so no look makes a big code.
      expect(long.code.length, lessThan(100));
      expect(Look.fromCode(long.code)!.name.length, 32);
    });

    test('carries names in any script', () {
      final look = Look.night.copyWith(name: 'ネオン 🌙');
      expect(Look.fromCode(look.code)!.name, 'ネオン 🌙');
    });

    test('gives null, never throws, for anything else', () {
      for (final junk in [
        '',
        'hello',
        '!!!',
        'AAAA',
        Look.bloom.code.substring(0, 20),
        // A future version this app cannot read.
        'Ag${Look.bloom.code.substring(2)}',
      ]) {
        expect(Look.fromCode(junk), isNull, reason: junk);
      }
    });

    test('clamps out-of-range numbers rather than trusting them', () {
      final wild = Look.bloom.copyWith(radius: 500, rimWidth: -3, gutter: 99);
      final back = Look.fromCode(wild.code)!;
      expect(back.radius, 40);
      expect(back.rimWidth, 0);
      expect(back.gutter, 20);
    });
  });

  group('links', () {
    test('the https link, picotabs:// and a bare code all read', () {
      final look = Look.presets[3];
      expect(Look.fromLink(look.link), look);
      expect(Look.fromLink('picotabs://theme/${look.code}'), look);
      expect(Look.fromLink('  ${look.code}\n'), look);
      expect(Look.fromLink('Lagoon, a Picotabs theme: ${look.link}'), look);
    });

    test('point at the page that hands over to the app', () {
      expect(Look.night.link, startsWith(Look.shareBase));
    });
  });

  group('as a mood', () {
    test('bloom and night are Stagfoo\'s own tokens, untouched', () {
      expect(identical(Look.bloom.toMood(), SfMoodTokens.bloom), isTrue);
      expect(identical(Look.night.toMood(), SfMoodTokens.night), isTrue);
    });

    test('light or dark follows the page colour', () {
      for (final look in Look.presets) {
        final dark = look.ground.computeLuminance() < 0.25;
        expect(look.toMood().brightness,
            dark ? Brightness.dark : Brightness.light,
            reason: look.name);
      }
    });

    test('text on the accent is readable', () {
      for (final look in Look.presets) {
        final a = look.accent.computeLuminance();
        final b = look.onAccent.computeLuminance();
        final ratio = (a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05));
        expect(ratio, greaterThan(3), reason: look.name);
      }
    });
  });
}
