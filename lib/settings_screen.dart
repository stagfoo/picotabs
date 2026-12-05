/// Settings: the look, being the home app, and what to do when something is
/// not working.
library;

import 'package:flutter/material.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'launcher_bridge.dart';
import 'look_background.dart';
import 'looks.dart';
import 'panels.dart';
import 'settings.dart';
import 'theme.dart';
import 'themes_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.savedShortcuts = 0});

  /// How many shortcuts from other apps are on the board, for the help sheet.
  final int savedShortcuts;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool? _isHome;
  String? _version;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Android's home-app picker is a resume: ask again then,
  // so the row says what was just chosen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final bridge = LauncherBridge.instance;
    bool? home;
    try {
      home = await bridge.isDefaultLauncher();
    } catch (_) {}
    final version = await bridge.appVersion();
    if (mounted) {
      setState(() {
        _isHome = home;
        _version = version;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final looks = Looks.instance;
    final settings = Settings.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([looks, settings]),
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: LookBackground(
          look: Paper.look,
          child: SafeArea(
            child: Column(
              children: [
                const TopBar(title: 'Settings'),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      Section(title: 'Look', children: [
                        _Row(
                          icon: Icons.palette_outlined,
                          title: 'Theme',
                          detail: looks.chosen?.name ?? 'Auto',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => const ThemesScreen()),
                          ),
                        ),
                        _SwitchRow(
                          icon: Icons.gif_box_outlined,
                          title: 'Play animated pictures',
                          subtitle: 'Off holds GIFs still, which saves battery',
                          value: settings.playAnimations,
                          onChanged: settings.setPlayAnimations,
                        ),
                      ]),
                      Section(title: 'Home app', children: [
                        _Row(
                          icon: _isHome == true
                              ? Icons.check_circle_rounded
                              : Icons.home_outlined,
                          iconColour: _isHome == true ? Paper.accent : null,
                          title: _isHome == true
                              ? 'Picotabs is your home app'
                              : 'Make Picotabs your home app',
                          subtitle: _isHome == true
                              ? 'Change it in Android\'s settings'
                              : 'So the home button comes here, and other '
                                  'apps can add shortcuts',
                          onTap: LauncherBridge.instance.openHomeSettings,
                        ),
                        _Row(
                          icon: Icons.add_to_home_screen_rounded,
                          title: 'Shortcuts from other apps',
                          subtitle: '"Add to home screen" in Chrome, Maps, '
                              'Contacts…',
                          onTap: () => _shortcutHelp(context),
                        ),
                      ]),
                      Section(title: 'Phone', children: [
                        _Row(
                          icon: Icons.settings_outlined,
                          title: 'Android settings',
                          onTap: LauncherBridge.instance.openSettings,
                        ),
                      ]),
                      Section(title: 'About', children: [
                        _Row(
                          icon: Icons.info_outline_rounded,
                          title: 'Picotabs${_version == null ? '' : ' $_version'}',
                          subtitle: 'See what is new, and newer versions',
                          onTap: () => LauncherBridge.instance.openUrl(
                              'https://github.com/stagfoo/picotabs/releases'),
                        ),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Why shortcuts might not be arriving, read off the phone rather than
  /// guessed: each line is something that has to be true for one to land.
  Future<void> _shortcutHelp(BuildContext context) async {
    Map<String, Object?> d;
    try {
      d = await LauncherBridge.instance.shortcutDiagnostics();
    } catch (_) {
      d = const {};
    }
    if (!context.mounted) return;
    final home = d['isDefaultLauncher'] == true;
    final host = d['isShortcutHost'] == true;
    final supported = d['isRequestPinShortcutSupported'] == true;
    final last = '${d['lastOutcome'] ?? 'none'}';

    Widget check(bool ok, String good, String bad) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
                size: 20, color: ok ? Paper.accent : Paper.danger),
            const SizedBox(width: 10),
            Expanded(child: Text(ok ? good : bad, style: text(size: 14))),
          ]),
        );

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Paper.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Shortcuts from other apps',
                  style: text(size: 20, weight: 700)),
              const SizedBox(height: 6),
              Text(
                'Use "Add to home screen" in another app, and the shortcut '
                'lands on the tab you were last on.',
                style: text(size: 13, color: Paper.dim),
              ),
              const SizedBox(height: 10),
              check(home, 'Picotabs is the home app',
                  'Picotabs is not the home app, so Android sends shortcuts '
                      'to the other one'),
              check(host, 'Picotabs can read pinned shortcuts',
                  'Picotabs cannot read pinned shortcuts yet (it needs to be '
                      'the home app)'),
              check(supported, 'This phone allows adding shortcuts',
                  'This phone says no app may add shortcuts right now'),
              const SizedBox(height: 8),
              Text('On your tabs: ${widget.savedShortcuts}',
                  style: text(size: 13, color: Paper.dim)),
              Text('Last request: $last',
                  style: text(size: 13, color: Paper.dim)),
              if (!home) ...[
                const SizedBox(height: 14),
                SfPill(
                  label: 'Make Picotabs the home app',
                  accent: true,
                  onPressed: LauncherBridge.instance.openHomeSettings,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.detail,
    this.iconColour,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? detail;
  final Color? iconColour;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(SfRadius.md),
      onTap: onTap,
      child: ConstrainedBox(
        // Stagfoo's minimum target.
        constraints: const BoxConstraints(minHeight: SfTarget.min),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(icon, size: 22, color: iconColour ?? Paper.dim),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text(size: 15, weight: 600)),
                  if (subtitle != null)
                    Text(subtitle!, style: text(size: 12, color: Paper.dim)),
                ],
              ),
            ),
            if (detail != null)
              Text(detail!, style: text(size: 14, color: Paper.dim)),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: Paper.dim),
          ]),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(SfRadius.md),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 22, color: Paper.dim),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text(size: 15, weight: 600)),
                if (subtitle != null)
                  Text(subtitle!, style: text(size: 12, color: Paper.dim)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ]),
      ),
    );
  }
}
