import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light or dark. Follows the system until the user picks one; the pick is a
/// per-browser preference only.
class ThemeState extends ChangeNotifier {
  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> init() async {
    try {
      final v = (await SharedPreferences.getInstance()).getString('ui_theme');
      if (v == 'light') _mode = ThemeMode.light;
      if (v == 'dark') _mode = ThemeMode.dark;
    } catch (_) {}
  }

  /// [current] is what is on screen now, so the first tap always changes it.
  Future<void> toggle(Brightness current) async {
    _mode = current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance())
          .setString('ui_theme', _mode == ThemeMode.dark ? 'dark' : 'light');
    } catch (_) {}
  }
}
