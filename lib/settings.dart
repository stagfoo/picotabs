/// App-wide preferences that are not part of a look.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Settings extends ChangeNotifier {
  Settings._();
  static final instance = Settings._();

  static const _playKey = 'picotabs.settings.playAnimations';

  /// Whether GIFs and animated WebPs move. Off holds every one on its first
  /// frame: a page of them redrawing all day is real battery on a home screen.
  bool playAnimations = true;

  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      playAnimations = prefs.getBool(_playKey) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setPlayAnimations(bool value) async {
    playAnimations = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_playKey, value);
  }
}
