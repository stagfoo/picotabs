/// The page behind the tiles: a look's ground, its pattern and the glow.
///
/// Stagfoo's own SfBackground, widened to the patterns a look can have. For
/// bloom and night it draws exactly what SfBackground does.
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'look.dart';

class LookBackground extends StatelessWidget {
  const LookBackground({super.key, required this.look, this.child});

  final Look look;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final mood = look.toMood();
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: look.ground),
        RepaintBoundary(child: CustomPaint(painter: PatternPainter(look))),
        if (look.glow)
          IgnorePointer(
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
                child: Opacity(
                  opacity: look.dark ? 0.18 : 0.5,
                  child: CustomPaint(painter: _GlowPainter(mood.bloomColors)),
                ),
              ),
            ),
          ),
        ?child,
      ],
    );
  }
}

class PatternPainter extends CustomPainter {
  PatternPainter(this.look);
  final Look look;

  @override
  void paint(Canvas canvas, Size size) {
    final s = look.patternSize;
    final paint = Paint()..color = look.groundAlt;
    switch (look.pattern) {
      case PagePattern.checker:
        for (var y = 0.0, r = 0; y < size.height; y += s, r++) {
          for (var x = (r.isOdd ? s : 0.0); x < size.width; x += s * 2) {
            canvas.drawRect(Rect.fromLTWH(x, y, s, s), paint);
          }
        }
      case PagePattern.grid:
        paint.strokeWidth = 1;
        for (var x = 0.0; x < size.width; x += s) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (var y = 0.0; y < size.height; y += s) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case PagePattern.dots:
        final r = (s * 0.14).clamp(1.0, 6.0);
        for (var y = s / 2, row = 0; y < size.height; y += s, row++) {
          for (var x = row.isOdd ? s : s / 2; x < size.width; x += s) {
            canvas.drawCircle(Offset(x, y), r, paint);
          }
        }
      case PagePattern.stripes:
        // Diagonal, half the cell wide.
        paint
          ..strokeWidth = s / 2
          ..style = PaintingStyle.stroke;
        for (var x = -size.height; x < size.width; x += s * 1.4) {
          canvas.drawLine(
              Offset(x, size.height), Offset(x + size.height, 0), paint);
        }
      case PagePattern.plain:
        break;
    }
  }

  @override
  bool shouldRepaint(PatternPainter old) => old.look != look;
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.colors);
  final List<Color> colors;
  static const _spots = [
    Offset(.12, .10),
    Offset(.90, .18),
    Offset(.85, .88),
    Offset(.10, .85),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.35;
    for (var i = 0; i < colors.length && i < _spots.length; i++) {
      canvas.drawCircle(
        Offset(_spots[i].dx * size.width, _spots[i].dy * size.height),
        r,
        Paint()..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => !listEquals(old.colors, colors);
}
