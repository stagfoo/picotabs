import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'app_cache.dart';
import 'app_icon.dart';
import 'app_picker_screen.dart';
import 'board.dart';
import 'grid.dart';
import 'launcher_bridge.dart';
import 'look.dart';
import 'look_background.dart';
import 'models.dart';
import 'shortcut_store.dart';
import 'small_animations.dart';
import 'store.dart';
import 'settings.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'themes_screen.dart';

/// The launcher: tabs across the top, a page of tiles under each.
///
/// A tab is a page and nothing more. That is deliberately less than a folder —
/// every tab's name is visible at once, so deciding where an app lives costs a
/// glance rather than opening things to look inside them.
///
/// The grid underneath is picopages': every tile has a real, stored (row, col)
/// rather than a position implied by list order, which is what makes a
/// deliberately empty cell a thing you can have.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _store = BoardStore();
  final _appCache = AppCache();
  final _shortcutStore = ShortcutStore();

  /// Shortcuts other apps have added here. Their tiles look them up in [_apps]
  /// like any app's.
  List<StoredShortcut> _shortcuts = [];
  static const _grid = GridPlacement(crossAxisCount: Metrics.columns);

  Board _board = Board.seed();
  Map<String, LaunchableApp> _apps = const {};
  TabController? _tabs;
  bool _loading = true;

  /// Arranging: tiles wobble, drag moves them, and the empty cells show.
  bool _organising = false;
  String? _dragging;

  /// Where each stored picture lives on disk, by id.
  ///
  /// Kept here rather than looked up per tile: the board names pictures by id
  /// and only the platform knows the paths, so one map read at load is the whole
  /// translation - and a tile that draws from it needs no Future to paint.
  Map<String, String> _media = const {};

  /// Smaller copies of big animated pictures, which tiles draw instead.
  final _small = SmallAnimations();

  /// True while the page is between tabs. Animated pictures hold still then,
  /// so a swipe only has to move the pages rather than decode GIF frames on
  /// two of them at once.
  final _swiping = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Settings.instance.addListener(_onSettings);
    unawaited(_load());
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _tabs?.dispose();
    _swiping.dispose();
    Settings.instance.removeListener(_onSettings);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onSettings() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_collectShortcuts().then((_) => _refreshApps()));
      unawaited(_checkThemeLink());
    }
  }

  Future<void> _load() async {
    try {
      final board = await _store.load();
      final cached = await _appCache.load();
      // Before the first frame: a tile whose picture arrived a moment later
      // would paint its fallback once and then jump.
      final media = await _loadMedia();
      _shortcuts = await _shortcutStore.load();
      for (final s in _shortcuts) {
        if (s.icon != null) LauncherBridge.instance.rememberIcon(s.app, s.icon!);
      }
      if (!mounted) return;
      setState(() {
        _board = board;
        _apps = _index([
          ...cached?.apps ?? const <LaunchableApp>[],
          for (final s in _shortcuts) s.app,
        ]);
        _media = media;
        _loading = false;
      });
      _rebuildTabs();
      _placeEverything();
      _prepareSmall();
      unawaited(_checkThemeLink());
      LauncherBridge.instance.onPlatformCalls(
        onHomePressed: () {},
        onShortcutsChanged: () => unawaited(_collectShortcuts()),
        onShortcutFailed: () => _toast("That shortcut couldn't be added"),
      );
      await _collectShortcuts();
      await _refreshApps();
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  /// The stored pictures, or none if the platform cannot say.
  ///
  /// Never throws: a launcher that will not draw because it could not list its
  /// wallpapers is worse than one drawing on its plain ground.
  Future<Map<String, String>> _loadMedia() async {
    try {
      return await LauncherBridge.instance.mediaFiles();
    } catch (e) {
      return const {};
    }
  }

  Future<void> _refreshApps() async {
    try {
      final apps = await LauncherBridge.instance.listApps();
      if (!mounted) return;
      final index = _index([...apps, for (final s in _shortcuts) s.app]);
      final installed = {for (final app in apps) app.packageName};

      // An app that is gone is taken off every tab it was on. Leaving it would
      // be a tile that cannot say what it is and does nothing when pressed.
      var changed = false;
      for (final tab in _board.tabs) {
        for (final tile in [...tab.tiles]) {
          // Pictures are not in the app list and never will be, so only app
          // tiles are checked against it - sweeping on id alone would clear
          // every image tile the first time the launcher looked.
          final appId = tile.appId;
          if (appId == null) continue;
          // A shortcut goes when the app behind it does, and not otherwise:
          // the system cannot list every kind back, so "not listed" is not
          // "gone".
          final shortcut = index[appId];
          final gone = shortcut != null && shortcut.isShortcut
              ? shortcut.packageName.isNotEmpty &&
                  !installed.contains(shortcut.packageName)
              : !index.containsKey(appId);
          if (gone) changed |= _board.remove(tab.id, appId);
        }
      }

      // Shortcuts no tab shows any more are forgotten, so the store does not
      // grow forever.
      final onBoard = {
        for (final tab in _board.tabs)
          for (final tile in tab.tiles) ?tile.appId,
      };
      final kept = [
        for (final s in _shortcuts)
          if (onBoard.contains(s.app.id)) s,
      ];
      if (kept.length != _shortcuts.length) {
        _shortcuts = kept;
        await _shortcutStore.save(_shortcuts);
      }

      setState(() => _apps = index);
      await _appCache.save(apps);
      if (changed) await _save();
    } catch (_) {
      // A refresh that fails leaves the last list in place, which beats an
      // empty launcher.
    }
  }

  /// Puts shortcuts another app asked to add ("Add to home screen") on the tab
  /// showing. The platform writes each request down as it arrives, since the
  /// launcher may not be running then; this collects them.
  Future<void> _collectShortcuts() async {
    List<StoredShortcutRecord> pending;
    try {
      pending = await LauncherBridge.instance.takePendingShortcuts();
    } catch (_) {
      return;
    }
    if (pending.isEmpty || !mounted) return;

    final tab = _here;
    final added = <String>[];
    for (final record in pending) {
      final app = record.shortcutId != null
          ? LaunchableApp.shortcut(
              packageName: record.packageName,
              id: record.shortcutId!,
              label: record.label,
            )
          : record.intentUri != null
              ? LaunchableApp.legacyShortcut(
                  uri: record.intentUri!,
                  label: record.label,
                  packageName: record.packageName,
                )
              : null;
      if (app == null) continue;
      _shortcuts = [
        for (final s in _shortcuts)
          if (s.app.id != app.id) s,
        StoredShortcut(app, record.icon),
      ];
      if (record.icon != null) {
        LauncherBridge.instance.rememberIcon(app, record.icon!);
      }
      // Already on this tab is fine: asking twice is not a reason to say no.
      _board.add(tab.id, app.id);
      added.add(app.label);
    }
    if (added.isEmpty) return;

    _grid.assignMissingPositions(tab.tiles.cast<GridItem>());
    setState(() => _apps = {
          ..._apps,
          for (final s in _shortcuts) s.app.id: s.app,
        });
    await _shortcutStore.save(_shortcuts);
    await _save();
    _toast(added.length == 1
        ? 'Added ${added.single} to ${tab.name}'
        : 'Added ${added.length} shortcuts to ${tab.name}');
  }

  static Map<String, LaunchableApp> _index(List<LaunchableApp> apps) =>
      {for (final app in apps) app.id: app};

  Future<void> _save() => _store.save(_board);

  /// Opens the picker and returns the new picture's id, or null if none came.
  ///
  /// The id is made here rather than by the platform so the caller can store it
  /// on a tile straight away; the file is named after it.
  Future<String?> _pickMedia() async {
    final mediaId = 'm-${DateTime.now().microsecondsSinceEpoch}';
    final path = await LauncherBridge.instance.pickMedia(mediaId);
    if (path == null) return null;
    if (mounted) setState(() => _media = {..._media, mediaId: path});
    _prepareSmall();
    return mediaId;
  }

  /// Offers a theme that arrived by link (a QR code scanned, a link tapped).
  Future<void> _checkThemeLink() async {
    final link = await LauncherBridge.instance.takeThemeLink();
    if (link == null || !mounted) return;
    final look = Look.fromLink(link);
    if (look == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("That theme link didn't work")));
      return;
    }
    await offerLook(context, look);
  }

  /// Makes smaller copies of any big animations, in the background, redrawing
  /// as each arrives.
  void _prepareSmall() {
    unawaited(_small.prepare(_media, () {
      if (mounted) setState(() {});
    }));
  }

  /// The file to draw for a picture: its smaller copy if it has one.
  String? _drawPath(String? mediaId) {
    final path = mediaId == null ? null : _media[mediaId];
    return path == null ? null : _small.pathFor(mediaId!, path);
  }

  /// Deletes one picture, for when a tile stops pointing at it.
  Future<void> _forgetMedia(String mediaId) async {
    final path = _media[mediaId];
    if (path != null) _small.forget(mediaId, path);
    await LauncherBridge.instance.removeMedia(mediaId);
    if (mounted) setState(() => _media = {..._media}..remove(mediaId));
  }

  /// Deletes every stored picture the board no longer mentions.
  ///
  /// Called after a save rather than before one: a crash between the two would
  /// otherwise leave the board pointing at files that had already gone.
  Future<void> _reapMedia() async {
    final keep = _board.mediaIds;
    await LauncherBridge.instance.reapMedia(keep.toList());
    if (mounted) {
      setState(() => _media = {
            for (final entry in _media.entries)
              if (keep.contains(entry.key)) entry.key: entry.value,
          });
    }
  }

  void _rebuildTabs() {
    final was = _tabs?.index ?? 0;
    _tabs?.dispose();
    _tabs = TabController(
      length: _board.tabs.length,
      vsync: this,
      initialIndex: was.clamp(0, _board.tabs.length - 1),
    )..addListener(() {
        if (mounted) setState(() {});
      });
    final tabs = _tabs!;
    tabs.animation!.addListener(() {
      final value = tabs.animation!.value;
      _swiping.value = (value - value.round()).abs() > 0.001;
    });
  }

  /// Gives every tile that has not got a position one, first fit.
  void _placeEverything() {
    for (final tab in _board.tabs) {
      _grid.assignMissingPositions(tab.tiles.cast<GridItem>());
    }
  }

  TabPage get _here => _board.tabs[(_tabs?.index ?? 0).clamp(0, _board.tabs.length - 1)];

  // ------------------------------------------------------------------ edits

  Future<void> _addApps() async {
    final tab = _here;
    final chosen = await showAppPicker(
      context,
      placeName: tab.name,
      accent: Paper.accent,
      installed: _apps.values.toList(),
      alreadyHere: {for (final tile in tab.tiles) ?tile.appId},
      alsoIn: {
        for (final app in _apps.keys)
          if (_board.tabsWith(app).where((t) => t.id != tab.id).isNotEmpty)
            app: [
              for (final other in _board.tabsWith(app))
                if (other.id != tab.id) other.name,
            ],
      },
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;

    for (final appId in chosen) {
      _board.add(tab.id, appId);
    }
    _grid.assignMissingPositions(tab.tiles.cast<GridItem>());
    setState(() {});
    await _save();
  }

  Future<void> _tileMenu(Tile tile) async {
    final appId = tile.appId;
    final app = appId == null ? null : _apps[appId];
    final elsewhere = appId == null
        ? const <TabPage>[]
        : _board.tabsWith(appId).where((t) => t.id != _here.id).toList();

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Paper.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                tile.isImage ? 'Picture' : (app?.label ?? tile.id),
                style: text(size: 15, weight: 600),
              ),
              subtitle: Text(
                tile.isImage
                    ? 'On ${_here.name}'
                    : elsewhere.isEmpty
                        ? 'Only on ${_here.name}'
                        : 'Also on ${elsewhere.map((t) => t.name).join(', ')}',
                style: text(size: 11, color: Paper.dim),
              ),
            ),
            Divider(height: 1, color: Paper.edge),
            ListTile(
              leading: Icon(Icons.open_with_rounded, color: Paper.dim),
              title: Text('Arrange', style: text(size: 14)),
              subtitle: Text('Drag tiles, pinch a tile to resize',
                  style: text(size: 11, color: Paper.dim)),
              onTap: () => Navigator.pop(context, 'organise'),
            ),
            // Only an app tile wears a custom icon. A picture tile already is
            // its picture, so "change the icon" there is just "change it".
            if (!tile.isImage)
              ListTile(
                leading: Icon(Icons.image_outlined, color: Paper.dim),
                title: Text(
                  tile.iconMediaId == null ? 'Custom icon' : 'Change icon',
                  style: text(size: 14),
                ),
                subtitle: Text('An image or a GIF, in place of the app icon',
                    style: text(size: 11, color: Paper.dim)),
                onTap: () => Navigator.pop(context, 'icon'),
              ),
            if (!tile.isImage && tile.iconMediaId != null)
              ListTile(
                leading: Icon(Icons.restore_rounded, color: Paper.dim),
                title: Text('Use the app icon again', style: text(size: 14)),
                onTap: () => Navigator.pop(context, 'icon:clear'),
              ),
            if (tile.isImage)
              ListTile(
                leading: Icon(Icons.image_outlined, color: Paper.dim),
                title: Text('Change picture', style: text(size: 14)),
                onTap: () => Navigator.pop(context, 'icon'),
              ),
            // Moving is an app idea: it is the same app seen from another tab.
            // A picture is one placement, so moving it would be deleting it
            // here and making a new one there, which is what taking it off and
            // adding it already is.
            if (!tile.isImage)
              for (final other in _board.tabs)
                if (other.id != _here.id && !other.holds(tile.id))
                  ListTile(
                    leading: Icon(Icons.drive_file_move_outlined,
                        color: Paper.dim),
                    title: Text('Move to ${other.name}', style: text(size: 14)),
                    onTap: () => Navigator.pop(context, 'move:${other.id}'),
                  ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline_rounded,
                  color: Paper.danger),
              title: Text('Take off ${_here.name}', style: text(size: 14)),
              subtitle: Text(
                tile.isImage
                    ? 'The picture is deleted with it'
                    : elsewhere.isEmpty
                        ? 'From the launcher, not from the phone'
                        : 'It stays on the other tabs',
                style: text(size: 11, color: Paper.dim),
              ),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;

    if (choice == 'organise') {
      setState(() => _organising = true);
      return;
    }
    if (choice == 'icon') {
      await _pickTileImage(tile);
      return;
    }
    if (choice == 'icon:clear') {
      final gone = tile.iconMediaId;
      _board.replace(_here.id, tile.id, (t) => t.withIcon(null));
      setState(() {});
      await _save();
      if (gone != null) await _forgetMedia(gone);
      return;
    }
    if (choice == 'remove') {
      await _removeTile(tile);
      return;
    }
    if (choice.startsWith('move:') && appId != null) {
      final target = choice.substring(5);
      _board.moveApp(_here.id, target, appId);
      _grid.assignMissingPositions(_board[target]!.tiles.cast<GridItem>());
    }
    setState(() {});
    await _save();
  }

  /// Picks a picture for [tile] - its own image, or its custom icon.
  Future<void> _pickTileImage(Tile tile) async {
    final previous = tile.isImage ? null : tile.iconMediaId;
    final mediaId = await _pickMedia();
    if (mediaId == null || !mounted) return;

    if (tile.isImage) {
      // A picture tile's image is its identity, so changing it replaces the
      // tile in place rather than editing one - the old file is reaped below.
      _board.replace(
        _here.id,
        tile.id,
        (t) => Tile.image(mediaId, id: t.id, row: t.row, col: t.col,
            colSpan: t.colSpan, rowSpan: t.rowSpan),
      );
    } else {
      _board.replace(_here.id, tile.id, (t) => t.withIcon(mediaId));
    }
    setState(() {});
    await _save();
    if (previous != null) await _forgetMedia(previous);
    await _reapMedia();
  }

  Future<void> _tabMenu(TabPage tab) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Paper.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tab.name, style: text(size: 15, weight: 600)),
              subtitle: Text('${tab.tiles.length} apps',
                  style: text(size: 11, color: Paper.dim)),
            ),
            Divider(height: 1, color: Paper.edge),
            ListTile(
              leading: Icon(Icons.edit_rounded, color: Paper.dim),
              title: Text('Rename', style: text(size: 14)),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: Icon(Icons.add_photo_alternate_outlined,
                  color: Paper.dim),
              title: Text('Add a picture', style: text(size: 14)),
              subtitle: Text('An image or a GIF, as a tile of its own',
                  style: text(size: 11, color: Paper.dim)),
              onTap: () => Navigator.pop(context, 'image'),
            ),
            ListTile(
              leading: Icon(Icons.wallpaper_rounded, color: Paper.dim),
              title: Text(
                tab.backgroundMediaId == null
                    ? 'Set a background'
                    : 'Change the background',
                style: text(size: 14),
              ),
              subtitle: Text('Behind this tab only',
                  style: text(size: 11, color: Paper.dim)),
              onTap: () => Navigator.pop(context, 'background'),
            ),
            if (tab.backgroundMediaId != null)
              ListTile(
                leading: Icon(Icons.layers_clear_rounded, color: Paper.dim),
                title: Text('Clear the background', style: text(size: 14)),
                onTap: () => Navigator.pop(context, 'background:clear'),
              ),
            if (_board.indexOf(tab.id) > 0)
              ListTile(
                leading: Icon(Icons.west_rounded, color: Paper.dim),
                title: Text('Move left', style: text(size: 14)),
                onTap: () => Navigator.pop(context, 'left'),
              ),
            if (_board.indexOf(tab.id) < _board.tabs.length - 1)
              ListTile(
                leading: Icon(Icons.east_rounded, color: Paper.dim),
                title: Text('Move right', style: text(size: 14)),
                onTap: () => Navigator.pop(context, 'right'),
              ),
            if (_board.tabs.length > 1)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Paper.danger),
                title: Text('Delete tab', style: text(size: 14)),
                subtitle: Text('And the ${tab.tiles.length} tiles on it',
                    style: text(size: 11, color: Paper.dim)),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;

    // The three that open a picker or delete files return on their own: they
    // save and reap for themselves, where the rest share the save below.
    if (choice == 'image') return _addImageTile(tab);
    if (choice == 'background') return _pickBackground(tab);
    if (choice == 'background:clear') {
      final gone = tab.backgroundMediaId;
      setState(() => tab.backgroundMediaId = null);
      await _save();
      if (gone != null) await _forgetMedia(gone);
      return;
    }

    switch (choice) {
      case 'rename':
        final name = await _askForName('Rename tab', tab.name);
        if (name == null || !mounted) return;
        _board.renameTab(tab.id, name);
      case 'left':
        _board.reorderTab(tab.id, _board.indexOf(tab.id) - 1);
      case 'right':
        _board.reorderTab(tab.id, _board.indexOf(tab.id) + 1);
      case 'delete':
        _board.removeTab(tab.id);
    }
    setState(_rebuildTabs);
    await _save();
  }

  /// Puts a picture on [tab] as a tile of its own.
  Future<void> _addImageTile(TabPage tab) async {
    final mediaId = await _pickMedia();
    if (mediaId == null || !mounted) return;
    if (_board.addImage(tab.id, mediaId) == null) {
      // The tab went while the picker was up. The file is already stored, so it
      // is handed straight back rather than left for the reap.
      await _forgetMedia(mediaId);
      return;
    }
    _grid.assignMissingPositions(tab.tiles.cast<GridItem>());
    setState(() {});
    await _save();
  }

  /// Sets the picture drawn behind [tab].
  Future<void> _pickBackground(TabPage tab) async {
    final previous = tab.backgroundMediaId;
    final mediaId = await _pickMedia();
    if (mediaId == null || !mounted) return;
    setState(() => tab.backgroundMediaId = mediaId);
    await _save();
    // Only once the board no longer mentions it.
    if (previous != null) await _forgetMedia(previous);
  }

  Future<void> _addTab() async {
    if (_board.tabs.length >= Board.maxTabs) {
      _toast('${Board.maxTabs} tabs is as many as fit across the top.');
      return;
    }
    final name = await _askForName('New tab', '');
    if (name == null || !mounted) return;
    final tab = _board.addTab(name);
    if (tab == null) return;
    setState(_rebuildTabs);
    _tabs?.animateTo(_board.tabs.length - 1);
    await _save();
  }

  Future<String?> _askForName(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Paper.surface,
        title: Text(title, style: text(size: 16, weight: 600)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: text(size: 15),
          decoration: InputDecoration(
            hintText: 'Home, Work, Games',
            hintStyle: text(size: 14, color: Paper.dim),
          ),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: text(size: 13, color: Paper.dim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text('Save', style: text(size: 13, weight: 600)),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Paper.ink,
        content: Text(message, style: text(size: 12, color: Paper.surface)),
      ),
    );
  }

  void _launch(Tile tile) {
    // A picture tile launches nothing. It used to fall through to the app
    // lookup, find no app, and announce "Not installed any more" - which is
    // both untrue and the opposite of reassuring about a picture you just
    // added. Its menu is on the long press, like every other tile's.
    if (tile.isImage) return;

    final app = _apps[tile.appId];
    if (app == null) {
      _toast('Not installed any more');
      return;
    }
    LauncherBridge.instance.open(app);
  }

  /// Takes [tile] off the tab it is on.
  ///
  /// Shared by the tile menu and the arrange-mode badge, so the two cannot
  /// disagree about what removing means - particularly for a picture, where it
  /// also decides whether the file goes.
  Future<void> _removeTile(Tile tile) async {
    final wasImage = tile.isImage;
    _board.remove(_here.id, tile.id);
    setState(() {});
    // Saved without it before anything is deleted, so a picture is only ever
    // removed once nothing can still be pointing at it.
    await _save();
    await _reapMedia();
    if (wasImage) _toast('Picture removed');
  }

  // ------------------------------------------------------------------- view

  @override
  Widget build(BuildContext context) {
    // Rebuilt when the phone switches between light and dark.
    SfMood.of(context);
    final controller = _tabs;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        // Home is where back goes on a launcher; the only thing it can leave
        // is arranging.
        if (!didPop && _organising) setState(() => _organising = false);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The mood's page: picopages' pink checker and bloom by day, the
        // night grid by night. Tiles sit on it as frosted cards.
        body: LookBackground(
          look: Paper.look,
          child: SafeArea(
          child: _loading || controller == null
              ? Center(
                  child: CircularProgressIndicator(color: Paper.accent),
                )
              : Column(
                  children: [
                    _tabBar(controller),
                    Expanded(
                      child: TabBarView(
                        controller: controller,
                        // Arranging and swiping between pages both want a
                        // horizontal drag, and the tile has to win or you
                        // cannot move one sideways at all.
                        physics: _organising
                            ? const NeverScrollableScrollPhysics()
                            : const AlwaysScrollableScrollPhysics(),
                        children: [
                          for (final tab in _board.tabs)
                            ValueListenableBuilder(
                              valueListenable: _swiping,
                              builder: (context, swiping, page) => TickerMode(
                                enabled: !swiping,
                                child: page!,
                              ),
                              child: _page(tab),
                            ),
                        ],
                      ),
                    ),
                    _actions(),
                  ],
                ),
          ),
        ),
      ),
    );
  }

  Widget _tabBar(TabController controller) {
    return SizedBox(
      height: Metrics.tabBarHeight,
      child: Row(
        children: [
          Expanded(
            child: TabBar(
              controller: controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              // The tab you are on is a frosted pill, as tabs are in
              // Stagfoo; the rest are plain words.
              indicator: ShapeDecoration(
                color: Paper.glass,
                shape: StadiumBorder(
                  side: BorderSide(color: Paper.rim, width: SfBorder.rim),
                ),
                shadows: [
                  BoxShadow(
                    color: Paper.shadow,
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              indicatorPadding: const EdgeInsets.symmetric(vertical: 8),
              labelPadding: const EdgeInsets.symmetric(horizontal: 18),
              padding: const EdgeInsets.only(left: 6),
              overlayColor: WidgetStateProperty.all(Colors.transparent),
              splashFactory: NoSplash.splashFactory,
              labelColor: Paper.ink,
              unselectedLabelColor: Paper.dim,
              labelStyle: text(size: 15, weight: 700),
              unselectedLabelStyle: text(size: 15, weight: 500),
              onTap: (index) {
                // A second tap on the tab you are already on opens its menu —
                // there is nowhere else to put it, and a long press there
                // fights the bar's own scrolling.
                if (index == controller.index && !controller.indexIsChanging) {
                  unawaited(_tabMenu(_board.tabs[index]));
                }
              },
              tabs: [
                for (final tab in _board.tabs)
                  Tab(height: Metrics.tabBarHeight, text: tab.name),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New tab',
            onPressed: _addTab,
            icon: Icon(Icons.add_rounded, size: 20, color: Paper.dim),
          ),
        ],
      ),
    );
  }

  /// One tab: its background, and the grid on top of it.
  Widget _page(TabPage tab) {
    final grid = _tabGrid(tab);
    final background = tab.backgroundMediaId == null
        ? null
        : _media[tab.backgroundMediaId];
    if (background == null) return grid;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Positioned.fill under the grid rather than a DecorationImage, because
        // a DecorationImage draws a still: an animated GIF as a background only
        // moves when it is a real Image widget.
        Positioned.fill(
          child: TickerMode(
            enabled: Settings.instance.playAnimations,
            child: Image.file(
            File(background),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
          ),
        ),
        // A wash over the picture so the tiles and their labels stay readable
        // on a bright or busy one. Enough to read against, not so much that the
        // picture stops being the thing you chose.
        Positioned.fill(
          child: ColoredBox(color: Paper.ground.withValues(alpha: 0.45)),
        ),
        grid,
      ],
    );
  }

  Widget _tabGrid(TabPage tab) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const columns = Metrics.columns;
        final gutter = Metrics.gutter;
        final cell =
            (constraints.maxWidth - (columns - 1) * gutter - gutter * 2) / columns;
        final step = cell + gutter;

        final rows = _grid.rowsUsed(tab.tiles.cast<GridItem>());
        // A row of headroom while arranging, so there is somewhere to drag a
        // tile *to* at the bottom of a full page.
        final height = (rows + (_organising ? 1 : 0)) * step;

        if (tab.tiles.isEmpty && !_organising) return _empty(tab);

        return SingleChildScrollView(
          padding: EdgeInsets.all(gutter),
          child: SizedBox(
            height: height <= 0 ? step : height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (_organising)
                  for (final gap in _grid.gaps(tab.tiles.cast<GridItem>()))
                    Positioned(
                      left: gap.$2 * step,
                      top: gap.$1 * step,
                      width: cell,
                      height: cell,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: Paper.gap, width: 1.5),
                          borderRadius:
                              BorderRadius.circular(Metrics.tileRadius),
                        ),
                      ),
                    ),
                // Where the held tile will land if it is let go now.
                for (final tile in tab.tiles)
                  if (tile.id == _dragging)
                    Positioned(
                      left: tile.col * step,
                      top: tile.row * step,
                      width: tile.colSpan * cell + (tile.colSpan - 1) * gutter,
                      height: tile.rowSpan * cell + (tile.rowSpan - 1) * gutter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Paper.accent.withValues(alpha: 0.12),
                          border: Border.all(color: Paper.accent, width: 2),
                          borderRadius:
                              BorderRadius.circular(Metrics.tileRadius),
                        ),
                      ),
                    ),
                // The held tile is painted last, so it rides over the others.
                for (final tile in [
                  ...tab.tiles.where((tile) => tile.id != _dragging),
                  ...tab.tiles.where((tile) => tile.id == _dragging),
                ])
                  _positioned(tile, cell, step, gutter, _tile(tab, tile, step)),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A tile in its cell. The others glide to wherever the reflow puts them;
  /// the held one follows the finger exactly, then settles into its cell on
  /// release.
  Widget _positioned(
      Tile tile, double cell, double step, double gutter, Widget child) {
    final held = tile.id == _dragging && _dragFrom != null;
    var left = tile.col * step;
    var top = tile.row * step;
    if (held) {
      final (row, col) = _dragFrom![tile.id]!;
      left = (col * step + _dragOffset.dx)
          .clamp(0.0, (Metrics.columns - tile.colSpan) * step);
      top = (row * step + _dragOffset.dy).clamp(0.0, _dragMaxRow * step);
    }
    return AnimatedPositioned(
      key: ValueKey(tile.id),
      duration: held ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      left: left,
      top: top,
      width: tile.colSpan * cell + (tile.colSpan - 1) * gutter,
      height: tile.rowSpan * cell + (tile.rowSpan - 1) * gutter,
      // Its own layer: a GIF's frames repaint the tile alone rather than the
      // whole grid, and a tile carried or reflowed moves as a picture already
      // painted.
      child: RepaintBoundary(child: child),
    );
  }

  Widget _tile(TabPage tab, Tile tile, double step) {
    final app = _apps[tile.appId];
    final dragging = _dragging == tile.id;

    final body = _TileBody(
      app: app,
      tile: tile,
      imagePath: _drawPath(tile.mediaId),
      iconPath: _drawPath(tile.iconMediaId),
      wobbling: _organising && !dragging,
      // Held on their current frame while arranging, so the reflow is the only
      // thing moving and stays smooth.
      // And always, when animated pictures are switched off in Settings.
      still: _organising || !Settings.instance.playAnimations,
      big: tile.colSpan > 1 || tile.rowSpan > 1,
    );

    if (!_organising) {
      return GestureDetector(
        onTap: () => _launch(tile),
        onLongPress: () => _tileMenu(tile),
        child: body,
      );
    }

    // While arranging, a plain drag moves the tile. The page's own horizontal
    // swipe is switched off above so the two cannot fight over it.
    return Stack(
      // Expand, or the tile is laid out loose and an icon tile shrinks to the
      // width of its label instead of filling its cell.
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // A Builder so the drag can find the page's scroll view above it.
        Builder(
          builder: (tileContext) => RawGestureDetector(
            gestures: {
              _TilePan: GestureRecognizerFactoryWithHandlers<_TilePan>(
                _TilePan.new,
                (pan) => pan
                  // The device's own touch slop, as the page's scroll uses.
                  // Without it the tile fell back to Flutter's 18px while
                  // Android's is nearer 8, and the scroll won every time.
                  ..gestureSettings = MediaQuery.maybeGestureSettingsOf(tileContext)
                  ..onStart = (details) {
                    setState(() {
                      _dragging = tile.id;
                      _dragOffset = Offset.zero;
                      _dragFrom = {
                        for (final t in tab.tiles) t.id: (t.row, t.col),
                      };
                      _dragTarget = (tile.row, tile.col);
                      // As far down as it can go: just below everything
                      // else, so the page cannot be dragged on forever.
                      _dragMaxRow = _grid.rowsUsed(tab.tiles
                          .where((t) => t.id != tile.id)
                          .cast<GridItem>().toList());
                    });
                    _startAutoScroll(tileContext, tab, tile, step,
                        details.globalPosition);
                  }
                  ..onUpdate = (details) {
                    _fingerY = details.globalPosition.dy;
                    _dragTile(tab, tile, details.delta, step);
                  }
                  ..onEnd = (_) {
                    _endDrag();
                  }
                  ..onCancel = _endDrag,
              ),
            },
            child: GestureDetector(
              onTap: () => _tileMenu(tile),
              child: body,
            ),
          ),
        ),
        // The way out. Removing used to live only behind a long press on the
        // tile, which is a thing you have to already know is there - so the
        // honest answer to "how do I take this off" was that there was no way
        // to find out. Arrange mode is where every launcher puts this, and a
        // badge says it is possible without anyone being told.
        //
        // Hidden on the tile being dragged: it follows the finger, and a
        // delete control under a moving thumb is one mis-release from taking
        // the tile away instead of putting it down.
        if (!dragging)
          Positioned(
            top: -4,
            left: -4,
            child: GestureDetector(
              // Painted after the body, so it is hit first and a clean tap on
              // it never reaches the pan that moves the tile.
              onTap: () => _removeTile(tile),
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Paper.danger,
                  shape: BoxShape.circle,
                  border: Border.all(color: Paper.surface, width: 2),
                ),
                child: const Icon(Icons.close_rounded,
                    size: 15, color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }

  /// Carries the held tile with the finger, and reflows the page round it
  /// whenever the cell under it changes.
  ///
  /// Every preview is worked out from [_dragFrom], the page as it was when the
  /// tile was picked up, so moving back over the start restores everything.
  void _dragTile(TabPage tab, Tile tile, Offset delta, double step) {
    final from = _dragFrom;
    if (from == null) return;
    _dragOffset += delta;
    final (row, col) = from[tile.id]!;
    final target = (
      (row + (_dragOffset.dy / step).round()).clamp(0, _dragMaxRow),
      (col + (_dragOffset.dx / step).round())
          .clamp(0, Metrics.columns - tile.colSpan),
    );
    setState(() {
      if (target == _dragTarget) return;
      _dragTarget = target;
      final layout = _grid.reflow(
          tab.tiles.cast<GridItem>(), from, tile.id, target.$1, target.$2);
      for (final t in tab.tiles) {
        final (r, c) = layout[t.id]!;
        t.row = r;
        t.col = c;
      }
    });
  }

  /// The drag in progress: how far the finger has carried the tile, the page
  /// as it was when it was picked up, the cell it would drop into now, and the
  /// lowest row it may go to.
  Offset _dragOffset = Offset.zero;
  Map<String, Cell>? _dragFrom;
  Cell? _dragTarget;
  int _dragMaxRow = 0;

  /// Scrolls the page while a tile is held near its top or bottom edge, so a
  /// tile can be carried to rows that are off screen. The finger stays still
  /// while the page moves under it, so every pixel scrolled is fed to the drag
  /// as if the finger had moved that far.
  ///
  /// An edge only scrolls once the finger has travelled toward it. A tile in
  /// the first or last visible row starts the drag already inside the edge,
  /// and scrolling from the moment it was picked up ran the page away under a
  /// tile that was only being moved sideways.
  Timer? _autoScroll;
  double _fingerY = 0;
  double _startY = 0;

  void _startAutoScroll(BuildContext tileContext, TabPage tab, Tile tile,
      double step, Offset finger) {
    _autoScroll?.cancel();
    _fingerY = finger.dy;
    _startY = finger.dy;
    final scrollable = Scrollable.maybeOf(tileContext);
    if (scrollable == null) return;
    const edge = 64.0;
    const toward = 24.0;
    const maxSpeed = 14.0;
    _autoScroll = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final box = scrollable.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || _dragging != tile.id) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      double speed = 0;
      if (_fingerY < top + edge && _fingerY < _startY - toward) {
        speed = -maxSpeed * ((top + edge - _fingerY) / edge).clamp(0.0, 1.0);
      } else if (_fingerY > bottom - edge && _fingerY > _startY + toward) {
        speed = maxSpeed * ((_fingerY - (bottom - edge)) / edge).clamp(0.0, 1.0);
      }
      if (speed == 0) return;
      final position = scrollable.position;
      final target = (position.pixels + speed)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      final moved = target - position.pixels;
      if (moved == 0) return;
      position.jumpTo(target);
      _dragTile(tab, tile, Offset(0, moved), step);
    });
  }

  void _endDrag() {
    _autoScroll?.cancel();
    _autoScroll = null;
    if (_dragging == null) return;
    setState(() {
      _dragging = null;
      _dragOffset = Offset.zero;
      _dragFrom = null;
      _dragTarget = null;
    });
    unawaited(_save());
  }

  Widget _empty(TabPage tab) {
    // SfStateView's layout, with the mascot's own seed: the view itself only
    // takes a name, and would draw the critter generated from it instead.
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SfCritter(
              seed: mascotSeed,
              name: mascot,
              mood: 'empty',
              size: 110,
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing on ${tab.name} yet',
              textAlign: TextAlign.center,
              style: text(size: 20, weight: 700),
            ),
            const SizedBox(height: 4),
            Text(
              'Add the apps you want on this tab.',
              textAlign: TextAlign.center,
              style: text(size: 14, weight: 400, color: Paper.dim),
            ),
            const SizedBox(height: 16),
            SfPill(
              label: 'Add apps',
              icon: Icons.add_rounded,
              accent: true,
              onPressed: _addApps,
            ),
          ],
        ),
      ),
    );
  }

  /// The dock along the bottom. Arranging has one way out, Done, and it is
  /// the screen's accent; otherwise everything here is a plain pill or icon,
  /// since the page itself is what you came for.
  Widget _actions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: SfGlass(
        radius: SfRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              if (_organising) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text('Drag tiles to move them',
                      style: text(size: 13, color: Paper.dim)),
                ),
                const Spacer(),
                SfPill(
                  label: 'Done',
                  accent: true,
                  onPressed: () => setState(() => _organising = false),
                ),
              ] else ...[
                SfPill(
                  label: 'Add apps',
                  icon: Icons.apps_rounded,
                  onPressed: _addApps,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Arrange',
                  onPressed: () => setState(() => _organising = true),
                  icon: Icon(Icons.open_with_rounded,
                      size: 22, color: Paper.ink),
                ),
                IconButton(
                  tooltip: 'Resize tiles',
                  onPressed: _resizeSheet,
                  icon: Icon(Icons.aspect_ratio_rounded,
                      size: 22, color: Paper.ink),
                ),
                IconButton(
                  tooltip: 'Settings',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SettingsScreen(
                          savedShortcuts: _shortcuts.length),
                    ),
                  ),
                  icon: Icon(Icons.settings_outlined,
                      size: 22, color: Paper.ink),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Resizing lives in a sheet rather than on a pinch.
  ///
  /// A pinch on a tile competes with the page's scroll and with the drag that
  /// moves it, and loses often enough to feel broken. A list of the tiles with
  /// their sizes is duller and works every time.
  Future<void> _resizeSheet() async {
    final tab = _here;
    if (tab.tiles.isEmpty) {
      _toast('Nothing on ${tab.name} to resize.');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Paper.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.6,
            builder: (context, scroll) => ListView(
              controller: scroll,
              children: [
                for (final tile in tab.tiles)
                  ListTile(
                    leading: SizedBox(
                      width: 34,
                      height: 34,
                      child: _TileFace(
                        tile: tile,
                        app: _apps[tile.appId],
                        imagePath: _drawPath(tile.mediaId),
                        iconPath: _drawPath(tile.iconMediaId),
                        size: 34,
                      ),
                    ),
                    title: Text(
                      tile.isImage
                          ? 'Picture'
                          : (_apps[tile.appId]?.label ?? tile.id),
                      style: text(size: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${tile.colSpan} × ${tile.rowSpan}',
                        style: text(size: 11, color: Paper.dim)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final size in const [(1, 1), (2, 1), (2, 2)])
                          TextButton(
                            onPressed: () {
                              final items = tab.tiles.cast<GridItem>();
                              if (!_grid.canResize(
                                  items, tile, size.$1, size.$2)) {
                                _toast('No room for ${size.$1} × ${size.$2} there.');
                                return;
                              }
                              tile.colSpan = size.$1;
                              tile.rowSpan = size.$2;
                              refresh(() {});
                              setState(() {});
                              unawaited(_save());
                            },
                            child: Text('${size.$1}×${size.$2}',
                                style: text(
                                  size: 12,
                                  weight: tile.colSpan == size.$1 &&
                                          tile.rowSpan == size.$2
                                      ? 600
                                      : 400,
                                )),
                          ),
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
}

/// One tile: the icon, its name, and a wobble while arranging.
/// What a tile shows: an app's icon, a picture standing in for one, or a
/// picture that is the whole tile.
///
/// One widget for all three so the fallback order is written once. A custom
/// icon that cannot be read falls back to the app's own icon rather than to
/// nothing - the file can go missing while the app is still perfectly
/// launchable, and a tile that has forgotten what it launches is worse than one
/// wearing the wrong picture.
class _TileFace extends StatelessWidget {
  const _TileFace({
    required this.tile,
    required this.app,
    required this.imagePath,
    required this.iconPath,
    required this.size,
    this.fill = false,
  });

  final Tile tile;
  final LaunchableApp? app;
  final String? imagePath;
  final String? iconPath;
  final double size;

  /// Cover the whole tile rather than sit as an icon inside it.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    if (tile.isImage) {
      final path = imagePath;
      if (path == null) {
        return Icon(Icons.broken_image_outlined,
            size: size * 0.55, color: Paper.dim);
      }
      return _picture(context, path, fill ? BoxFit.cover : BoxFit.contain);
    }

    // A custom icon is a picture of the tile, not a picture of the icon: cover,
    // so it fills whatever it has been given rather than sitting in the middle.
    final icon = iconPath;
    if (icon != null) return _picture(context, icon, BoxFit.cover);

    final installed = app;
    if (installed == null) {
      return Icon(Icons.help_outline_rounded, size: size * 0.55, color: Paper.dim);
    }
    return AppIconImage(app: installed, size: size);
  }

  Widget _picture(BuildContext context, String path, BoxFit fit) {
    return ClipRRect(
      // Filling, the corners have to match the tile's own radius; as an icon the
      // radius is a proportion of the glyph, the way an app icon is rounded.
      borderRadius:
          BorderRadius.circular(fill ? Metrics.tileRadius : size * 0.24),
      child: Image.file(
        File(path),
        fit: fit,
        // Infinity when filling, so the image takes the tile rather than a
        // square of it. Sizing it by `size` was the bug: a picture put on a 2x2
        // tile still drew at icon size in the middle of it.
        width: fill ? double.infinity : size,
        height: fill ? double.infinity : size,
        // Animated GIFs and WebPs play from here with nothing else needed, which
        // is the whole reason the platform side stores them byte for byte: a
        // re-encoded one would arrive as a still and never move.
        gaplessPlayback: true,
        // No cacheWidth: for an animation the engine ignores it and decodes
        // every frame at full size anyway. Big animations get a smaller copy
        // made instead (small_animations.dart), and that is the path drawn.
        errorBuilder: (context, error, stack) => Icon(
          Icons.broken_image_outlined,
          size: size * 0.55,
          color: Paper.dim,
        ),
      ),
    );
  }
}

class _TileBody extends StatefulWidget {
  const _TileBody({
    required this.app,
    required this.tile,
    required this.imagePath,
    required this.iconPath,
    required this.wobbling,
    required this.big,
    this.still = false,
  });

  final LaunchableApp? app;
  final Tile tile;
  final String? imagePath;
  final String? iconPath;
  final bool wobbling;
  final bool big;

  /// Animated pictures hold their current frame.
  final bool still;

  @override
  State<_TileBody> createState() => _TileBodyState();
}

class _TileBodyState extends State<_TileBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wobble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  @override
  void initState() {
    super.initState();
    if (widget.wobbling) _wobble.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_TileBody old) {
    super.didUpdateWidget(old);
    if (widget.wobbling && !_wobble.isAnimating) {
      _wobble.repeat(reverse: true);
    } else if (!widget.wobbling && _wobble.isAnimating) {
      _wobble.stop();
      _wobble.value = 0;
    }
  }

  @override
  void dispose() {
    _wobble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final item = widget.tile;

    // A picture tile is the picture: no label, no chrome, no padding. Boxing it
    // like an app would waste most of the room on a frame around something whose
    // whole point is to be looked at.
    final tile = item.isImage
        // No ClipRRect here: filling, the face clips itself to the tile radius,
        // and a second rounded clip over the same rectangle is a saveLayer for
        // nothing.
        ? SizedBox.expand(
            child: _TileFace(
              tile: item,
              app: null,
              imagePath: widget.imagePath,
              iconPath: null,
              // Only the fallback glyph reads this; the picture is sized by the
              // box it is given.
              size: 96,
              fill: true,
            ),
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final icon =
                  (constraints.biggest.shortestSide * 0.52).clamp(28.0, 72.0);
              final custom = widget.iconPath;
              final label = app?.label ?? item.id.split('/').first;
              return Container(
                // Stagfoo's glass card, without the blur: twenty backdrop
                // filters on one page is a lot to ask of a launcher, and
                // over the checker the tint reads as frosted anyway.
                decoration: BoxDecoration(
                  color: Paper.glass,
                  borderRadius: BorderRadius.circular(Metrics.tileRadius),
                  // A width of nothing means no border at all: Border.all at
                  // width 0 still draws a hairline.
                  border: Paper.look.rimWidth > 0
                      ? Border.all(color: Paper.rim, width: Paper.look.rimWidth)
                      : null,
                  boxShadow: [
                    if (Paper.look.shadow > 0)
                      BoxShadow(
                        color: Paper.shadow,
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                  ],
                ),
                // None at all under a custom picture: it is the face of the
                // tile, so inset it and the surface shows as a frame the
                // picture was never meant to sit in.
                padding: EdgeInsets.all(custom == null ? 6 : 0),
                child: custom == null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _TileFace(
                            tile: item,
                            app: app,
                            imagePath: null,
                            iconPath: null,
                            size: icon,
                          ),
                          if (Paper.look.labels) ...[
                          const SizedBox(height: 6),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: text(size: 11, weight: 600),
                          ),
                          ],
                        ],
                      )
                    // A picture fills the tile and the name goes on top of it,
                    // rather than the picture shrinking to leave a row for the
                    // name. A label below would make a 2x2 tile mostly empty
                    // surface with a small picture in the middle of it, which is
                    // what this used to do.
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          _TileFace(
                            tile: item,
                            app: app,
                            imagePath: null,
                            iconPath: custom,
                            size: icon,
                            fill: true,
                          ),
                          if (Paper.look.labels)
                          Positioned(
                            left: 6,
                            right: 6,
                            bottom: 6,
                            child: DecoratedBox(
                              // Its own dark pill, not the page's text colour:
                              // the picture behind it is unknown and may be any
                              // brightness, and a label that reads on the ground
                              // may vanish on a photograph.
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: text(size: 10, color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              );
            },
          );

    // Always present, only switched: adding and removing it would rebuild the
    // picture under it and flash.
    final shown = TickerMode(enabled: !widget.still, child: tile);
    if (!widget.wobbling) return shown;

    return AnimatedBuilder(
      animation: _wobble,
      builder: (context, child) => Transform.rotate(
        // Small: enough to say "these can be moved", not so much that the
        // labels become hard to read while you are deciding where to put them.
        angle: (_wobble.value - 0.5) * 0.024,
        child: child,
      ),
      child: shown,
    );
  }
}

/// A pan that claims a drag on a tile as soon as a scroll would.
///
/// A plain pan waits for twice the touch slop before it accepts, while the
/// page's vertical scroll accepts at the touch slop itself - so any drag on a
/// tile that started upward or downward went to the scroll, and the tile could
/// only ever be moved sideways. Accepting at the same distance settles it in
/// the tile's favour: the tile sits deeper in the hit test, so it sees each
/// move first. A drag that starts on empty space still scrolls the page.
class _TilePan extends PanGestureRecognizer {
  _TilePan() : super(debugOwner: null);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    return globalDistanceMoved.abs() >
        computeHitSlop(pointerDeviceKind, gestureSettings);
  }
}
