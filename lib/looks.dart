/// Which look is showing, and the ones somebody has made or been sent.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'look.dart';

class Looks extends ChangeNotifier {
  Looks._();
  static final instance = Looks._();

  static const _chosenKey = 'picotabs.look.v1';
  static const _savedKey = 'picotabs.looks.saved.v1';

  /// The look showing, or null for Auto: Stagfoo's bloom or night by the
  /// phone's own light/dark setting, which is what there was before looks.
  Look? chosen;

  /// Looks made in the editor or received from a link, newest first.
  List<Look> saved = [];

  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_chosenKey);
      chosen = code == null ? null : Look.fromCode(code);
      final list = prefs.getString(_savedKey);
      if (list != null) {
        saved = [
          for (final c in (jsonDecode(list) as List).whereType<String>())
            ?Look.fromCode(c),
        ];
      }
      notifyListeners();
    } catch (_) {
      // A broken entry leaves Auto showing, which is never wrong.
    }
  }

  /// Shows [look] (null for Auto) and remembers it.
  Future<void> choose(Look? look) async {
    chosen = look;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (look == null) {
      await prefs.remove(_chosenKey);
    } else {
      await prefs.setString(_chosenKey, look.code);
    }
  }

  /// Shows [look] without remembering it: the editor's live preview.
  void preview(Look? look) {
    chosen = look;
    notifyListeners();
  }

  /// Keeps [look] in the saved list (replacing one of the same name) and
  /// shows it.
  Future<void> keep(Look look) async {
    saved = [look, ...saved.where((l) => l.name != look.name && l != look)];
    await _writeSaved();
    await choose(look);
  }

  Future<void> forget(Look look) async {
    saved = saved.where((l) => l != look).toList();
    await _writeSaved();
    notifyListeners();
  }

  bool isPreset(Look look) => Look.presets.contains(look);

  Future<void> _writeSaved() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _savedKey, jsonEncode([for (final l in saved) l.code]));
  }

  @visibleForTesting
  void reset() {
    chosen = null;
    saved = [];
    _loaded = false;
  }
}
