/// The pieces every full-page screen is built from (Themes, Settings): a top
/// bar with a back button, glass sections with a label, and a dock at the foot.
library;

import 'package:flutter/material.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'theme.dart';

/// Back button and a title, with room for actions on the right.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(children: [
        IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.maybePop(context),
          icon: Icon(Icons.arrow_back_rounded, color: Paper.ink),
        ),
        Expanded(child: Text(title, style: text(size: 20, weight: 700))),
        ...actions,
      ]),
    );
  }
}

/// The glass pill along the bottom that holds a screen's actions.
class Dock extends StatelessWidget {
  const Dock({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: SfGlass(
        radius: SfRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(height: 56, child: Row(children: children)),
      ),
    );
  }
}

/// A glass panel with a Space Mono label.
class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SfGlass(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: TextStyle(
                fontFamily: SfFonts.mono,
                package: SfFonts.package,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.72,
                color: Paper.dim,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}
