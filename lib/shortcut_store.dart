/// The shortcuts other apps have added to Picotabs ("Add to home screen" in
/// Chrome, a contact, a Maps route, a folder from a file manager).
///
/// Kept here, with the icon each arrived with, because the system does not
/// remember all of them: an older-style shortcut is handed over as a bare
/// intent and forgotten, and even a pinned one can only be listed back while
/// Picotabs is the default launcher. A tile pointing at one must still know
/// what it is and how to open it either way.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class StoredShortcut {
  const StoredShortcut(this.app, this.icon);
  final LaunchableApp app;
  final Uint8List? icon;

  Map<String, dynamic> toJson() => {
        ...app.toJson(),
        if (icon != null) 'icon': base64Encode(icon!),
      };

  static StoredShortcut? fromJson(Object? json) {
    if (json is! Map) return null;
    final map = json.cast<String, dynamic>();
    final app = LaunchableApp.fromJson(map);
    if (!app.isShortcut) return null;
    final icon = map['icon'] as String?;
    return StoredShortcut(app, icon == null ? null : base64Decode(icon));
  }
}

class ShortcutStore {
  static const _key = 'picotabs.shortcuts.v1';

  Future<List<StoredShortcut>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return [];
      return [
        for (final entry in jsonDecode(raw) as List)
          ?StoredShortcut.fromJson(entry),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<StoredShortcut> shortcuts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode([for (final s in shortcuts) s.toJson()]));
  }
}
