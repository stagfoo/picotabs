/// Picking, making and sharing looks.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'launcher_bridge.dart';
import 'look.dart';
import 'look_background.dart';
import 'looks.dart';
import 'panels.dart';
import 'theme.dart';

class ThemesScreen extends StatelessWidget {
  const ThemesScreen({super.key});

  /// The look showing right now, Auto resolved to bloom or night: what Edit
  /// starts from and what Share sends.
  static Look get showing => Looks.instance.chosen ?? Paper.look;

  @override
  Widget build(BuildContext context) {
    final looks = Looks.instance;
    return ListenableBuilder(
      listenable: looks,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: LookBackground(
          look: Paper.look,
          child: SafeArea(
            child: Column(
              children: [
                TopBar(
                  title: 'Themes',
                  actions: [
                    IconButton(
                      tooltip: 'Paste a theme link',
                      onPressed: () => _paste(context),
                      icon: Icon(Icons.content_paste_rounded, color: Paper.ink),
                    ),
                  ],
                ),
                Expanded(
                  child: GridView.count(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.72,
                    children: [
                      LookCard(
                        // The phone's own setting, not the look showing.
                        look: MediaQuery.platformBrightnessOf(context) ==
                                Brightness.dark
                            ? Look.night
                            : Look.bloom,
                        label: 'Auto',
                        selected: looks.chosen == null,
                        onTap: () => looks.choose(null),
                      ),
                      for (final look in [
                        ...Look.presets,
                        ...looks.saved.where((l) => !looks.isPreset(l)),
                      ])
                        LookCard(
                          look: look,
                          selected: looks.chosen == look,
                          onTap: () => looks.choose(look),
                          onLongPress: looks.isPreset(look)
                              ? null
                              : () => _savedMenu(context, look),
                        ),
                    ],
                  ),
                ),
                Dock(children: [
                  SfPill(
                    label: 'Edit',
                    icon: Icons.tune_rounded,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => LookEditor(start: showing)),
                    ),
                  ),
                  const Spacer(),
                  SfPill(
                    label: 'Share',
                    icon: Icons.qr_code_2_rounded,
                    accent: true,
                    onPressed: () => showShareSheet(context, showing),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _paste(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!context.mounted) return;
    final look = Look.fromLink(data?.text ?? '');
    if (look == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('There is no theme link on the clipboard')));
      return;
    }
    await offerLook(context, look);
  }

  Future<void> _savedMenu(BuildContext context, Look look) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Paper.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(look.name, style: text(size: 15, weight: 600))),
          ListTile(
            leading: Icon(Icons.qr_code_2_rounded, color: Paper.dim),
            title: Text('Share', style: text(size: 14)),
            onTap: () => Navigator.pop(context, 'share'),
          ),
          ListTile(
            leading: Icon(Icons.tune_rounded, color: Paper.dim),
            title: Text('Edit', style: text(size: 14)),
            onTap: () => Navigator.pop(context, 'edit'),
          ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: Paper.danger),
            title: Text('Remove', style: text(size: 14, color: Paper.danger)),
            onTap: () => Navigator.pop(context, 'remove'),
          ),
        ]),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'share':
        await showShareSheet(context, look);
      case 'edit':
        await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => LookEditor(start: look)));
      case 'remove':
        if (Looks.instance.chosen == look) await Looks.instance.choose(null);
        await Looks.instance.forget(look);
    }
  }
}

/// Asks whether to use a look that arrived from a link, showing it first.
Future<void> offerLook(BuildContext context, Look look) async {
  final use = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Paper.surface,
      title: Text('Use "${look.name}"?', style: text(size: 20, weight: 700)),
      content: SizedBox(
        width: 150,
        height: 210,
        child: Center(
          child: SizedBox(width: 150, child: LookCard(look: look)),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('Not now', style: text(size: 14, color: Paper.dim)),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Use it'),
        ),
      ],
    ),
  );
  if (use == true) await Looks.instance.keep(look);
}

/// A look in miniature: its page, three tiles, the accent and its name.
class LookCard extends StatelessWidget {
  const LookCard({
    super.key,
    required this.look,
    this.label,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final Look look;
  final String? label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // Shapes at a third of their size, so the card reads as the page shrunk.
    const scale = 0.45;
    final radius = look.radius * scale;
    Widget tile() => Container(
          decoration: BoxDecoration(
            color: look.glass,
            borderRadius: BorderRadius.circular(radius),
            border: look.rimWidth > 0
                ? Border.all(color: look.rim, width: look.rimWidth * scale + 0.5)
                : null,
          ),
        );
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: SfMotion.base,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? Paper.accent : Colors.transparent,
                  width: 3,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: LookBackground(
                  // No glow in a card: a 60px blur in a box this small is
                  // a smear, and a screen of them is slow.
                  look: look.copyWith(
                      glow: false, patternSize: look.patternSize * 0.6),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [
                      Expanded(
                        child: Row(children: [
                          Expanded(child: tile()),
                          const SizedBox(width: 6),
                          Expanded(child: tile()),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      Expanded(child: tile()),
                      const SizedBox(height: 8),
                      Container(
                        height: 14,
                        decoration: BoxDecoration(
                          color: look.accent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label ?? look.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: look.font.family,
              package: look.font.package,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Paper.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// The QR code, the link, and ways to send it.
Future<void> showShareSheet(BuildContext context, Look look) {
  final link = look.link;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Paper.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(look.name, style: text(size: 20, weight: 700)),
            const SizedBox(height: 4),
            Text('Scan with a phone camera to get this theme',
                style: text(size: 13, color: Paper.dim)),
            const SizedBox(height: 16),
            // Black on white whatever the theme: scanners want contrast, and
            // some cannot read light modules on dark.
            Container(
              width: 240,
              height: 240,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(SfRadius.md),
              ),
              child: CustomPaint(painter: QrPainter(link)),
            ),
            const SizedBox(height: 12),
            SelectableText(
              link,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: SfFonts.mono,
                package: SfFonts.package,
                fontSize: 11,
                color: Paper.dim,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SfPill(
                  label: 'Copy link',
                  icon: Icons.link_rounded,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: link));
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Link copied')));
                  },
                ),
                const SizedBox(width: 12),
                SfPill(
                  label: 'Send',
                  icon: Icons.ios_share_rounded,
                  accent: true,
                  onPressed: () => LauncherBridge.instance
                      .shareText('${look.name}, a Picotabs theme: $link'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class QrPainter extends CustomPainter {
  QrPainter(this.data)
      : _image = QrImage(QrCode(
          payload: QrPayload.fromString(data),
          errorCorrectLevel: QrErrorCorrectLevel.medium,
        ));

  final String data;
  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = _image.moduleCount;
    final cell = size.shortestSide / count;
    final paint = Paint()..color = Colors.black;
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (_image.isDark(row, col)) {
          // A hair over a cell, so neighbours meet without seams.
          canvas.drawRect(
              Rect.fromLTWH(col * cell, row * cell, cell + 0.5, cell + 0.5),
              paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.data != data;
}

// ------------------------------------------------------------------ editor

class LookEditor extends StatefulWidget {
  const LookEditor({super.key, required this.start});
  final Look start;

  @override
  State<LookEditor> createState() => _LookEditorState();
}

class _LookEditorState extends State<LookEditor> {
  // A preset is edited as a new theme of your own, never in place.
  late Look _draft = Look.presets.contains(widget.start)
      ? widget.start.copyWith(name: 'My ${widget.start.name}')
      : widget.start;
  late final _name = TextEditingController(text: _draft.name);

  /// What was showing before, to go back to if the edit is abandoned.
  final Look? _before = Looks.instance.chosen;
  bool _kept = false;

  @override
  void initState() {
    super.initState();
    // Live: the whole app, this screen included, wears the draft.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => Looks.instance.preview(_draft));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(Look look) {
    setState(() => _draft = look);
    Looks.instance.preview(look);
  }

  Future<void> _save() async {
    final name = _name.text.trim().isEmpty ? 'My theme' : _name.text.trim();
    _kept = true;
    await Looks.instance.keep(_draft.copyWith(name: name));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_kept) Looks.instance.preview(_before);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LookBackground(
          look: d,
          child: SafeArea(
            child: Column(
              children: [
                const TopBar(title: 'Edit theme'),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      Section(title: 'Name', children: [
                        TextField(
                          controller: _name,
                          maxLength: 32,
                          style: text(size: 16),
                          decoration: const InputDecoration(counterText: ''),
                        ),
                      ]),
                      Section(title: 'Colours', children: [
                        _ColourRow('Page', d.ground,
                            (c) => _set(_draft.copyWith(ground: c))),
                        _ColourRow('Pattern', d.groundAlt,
                            (c) => _set(_draft.copyWith(groundAlt: c))),
                        _ColourRow('Tiles', d.glass,
                            (c) => _set(_draft.copyWith(glass: c))),
                        _ColourRow('Tile edge', d.rim,
                            (c) => _set(_draft.copyWith(rim: c))),
                        _ColourRow('Text', d.ink,
                            (c) => _set(_draft.copyWith(ink: c))),
                        _ColourRow('Quiet text', d.inkSoft,
                            (c) => _set(_draft.copyWith(inkSoft: c))),
                        _ColourRow('Accent', d.accent,
                            (c) => _set(_draft.copyWith(accent: c))),
                      ]),
                      Section(title: 'Page pattern', children: [
                        _Choices<PagePattern>(
                          values: PagePattern.values,
                          selected: d.pattern,
                          label: (p) => switch (p) {
                            PagePattern.checker => 'Checker',
                            PagePattern.grid => 'Grid',
                            PagePattern.dots => 'Dots',
                            PagePattern.stripes => 'Stripes',
                            PagePattern.plain => 'Plain',
                          },
                          onSelected: (p) => _set(_draft.copyWith(pattern: p)),
                        ),
                        _SliderRow('Size', d.patternSize, 8, 40, 32,
                            (v) => _set(_draft.copyWith(patternSize: v))),
                        _SwitchRow('Glow', d.glow,
                            (v) => _set(_draft.copyWith(glow: v))),
                      ]),
                      Section(title: 'Tiles', children: [
                        _SliderRow('Corners', d.radius, 0, 40, 40,
                            (v) => _set(_draft.copyWith(radius: v))),
                        _SliderRow('Edge', d.rimWidth, 0, 4, 40,
                            (v) => _set(_draft.copyWith(rimWidth: v))),
                        _SliderRow('Shadow', d.shadow, 0, 1, 20,
                            (v) => _set(_draft.copyWith(shadow: v))),
                        _SliderRow('Gap', d.gutter, 4, 16, 12,
                            (v) => _set(_draft.copyWith(gutter: v))),
                        _SwitchRow('Names under icons', d.labels,
                            (v) => _set(_draft.copyWith(labels: v))),
                      ]),
                      Section(title: 'Font', children: [
                        _Choices<LookFont>(
                          values: LookFont.values,
                          selected: d.font,
                          label: (f) => f.label,
                          fontOf: (f) => f,
                          onSelected: (f) => _set(_draft.copyWith(font: f)),
                        ),
                      ]),
                    ],
                  ),
                ),
                Dock(children: [
                  SfPill(
                    label: 'Cancel',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  const Spacer(),
                  SfPill(label: 'Save', accent: true, onPressed: _save),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColourRow extends StatelessWidget {
  const _ColourRow(this.label, this.colour, this.onChanged);
  final String label;
  final Color colour;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showColourSheet(context, label, colour, onChanged),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: text(size: 15))),
          Text(_hex(colour),
              style: TextStyle(
                fontFamily: SfFonts.mono,
                package: SfFonts.package,
                fontSize: 12,
                color: Paper.dim,
              )),
          const SizedBox(width: 10),
          _Swatch(colour, size: 34),
        ]),
      ),
    );
  }
}

/// A colour on a checkerboard, so how see-through it is shows.
class _Swatch extends StatelessWidget {
  const _Swatch(this.colour, {this.size = 40, this.selected = false});
  final Color colour;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? Paper.accent : Paper.edge,
          width: selected ? 3 : 1.5,
        ),
      ),
      child: ClipOval(
        child: CustomPaint(
          painter: PatternPainter(const Look(
            name: '',
            ground: Colors.white,
            groundAlt: Color(0xFFD0D0D0),
            glass: Colors.white,
            rim: Colors.white,
            ink: Colors.black,
            inkSoft: Colors.grey,
            accent: Colors.black,
            patternSize: 6,
          )),
          child: ColoredBox(color: colour),
        ),
      ),
    );
  }
}

String _hex(Color c) {
  final argb = c.toARGB32();
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  final alpha = argb >> 24 & 0xFF;
  return alpha == 0xFF ? '#$rgb' : '#$rgb · ${(alpha / 2.55).round()}%';
}

/// Swatches, then hue, saturation, brightness and see-through sliders, with
/// every change shown live.
Future<void> showColourSheet(BuildContext context, String title, Color start,
    ValueChanged<Color> onChanged) {
  const swatches = [
    SfNeon.purple, SfNeon.lime, SfNeon.pink, SfNeon.cyan, SfNeon.green,
    SfNeon.yellow, Color(0xFF8E6FE0), Color(0xFFFF6FA5), Color(0xFFFFE3EF),
    Color(0xFFFFF4D6), Color(0xFFE8F7FF), Color(0xFFD9462B), Color(0xFF0B2540),
    Color(0xFF3F3A52), Color(0xFF0D0D11), Colors.white, Color(0xFFBDBDBD),
    Colors.black,
  ];
  var hsv = HSVColor.fromColor(start);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Paper.surface,
    showDragHandle: true,
    isScrollControlled: true,
    // See the page change behind it.
    barrierColor: Colors.transparent,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) {
        void set(HSVColor next) {
          setSheet(() => hsv = next);
          onChanged(next.toColor());
        }

        Widget slider(String label, double value, double max,
                ValueChanged<double> change) =>
            Row(children: [
              SizedBox(
                  width: 92, child: Text(label, style: text(size: 13))),
              Expanded(
                child: Slider(value: value, max: max, onChanged: change),
              ),
            ]);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(title, style: text(size: 20, weight: 700))),
                  _Swatch(hsv.toColor(), size: 40),
                ]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in swatches)
                      GestureDetector(
                        onTap: () => set(HSVColor.fromColor(c)
                            .withAlpha(hsv.alpha)),
                        child: _Swatch(c,
                            size: 36,
                            selected: hsv.toColor().withValues(alpha: 1) == c),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                slider('Hue', hsv.hue, 360, (v) => set(hsv.withHue(v))),
                slider('Colour', hsv.saturation, 1,
                    (v) => set(hsv.withSaturation(v))),
                slider('Brightness', hsv.value, 1,
                    (v) => set(hsv.withValue(v))),
                slider('Solid', hsv.alpha, 1, (v) => set(hsv.withAlpha(v))),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _SliderRow extends StatelessWidget {
  const _SliderRow(
      this.label, this.value, this.min, this.max, this.steps, this.onChanged);
  final String label;
  final double value, min, max;
  final int steps;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SizedBox(width: 80, child: Text(label, style: text(size: 15))),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          // Steps the share code can carry exactly, so a look comes out of a
          // QR code just as it went in.
          divisions: steps,
          onChanged: onChanged,
        ),
      ),
    ]);
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.label, this.value, this.onChanged);
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(child: Text(label, style: text(size: 15))),
      Switch(value: value, onChanged: onChanged),
    ]);
  }
}

class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.fontOf,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final LookFont Function(T)? fontOf;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          ChoiceChip(
            label: Text(
              label(v),
              style: TextStyle(
                fontFamily: fontOf?.call(v).family ?? Paper.look.font.family,
                package: fontOf != null
                    ? fontOf!(v).package
                    : Paper.look.font.package,
                fontWeight: FontWeight.w600,
                color: v == selected ? Paper.onAccent : Paper.ink,
              ),
            ),
            selected: v == selected,
            showCheckmark: false,
            onSelected: (_) => onSelected(v),
          ),
      ],
    );
  }
}
