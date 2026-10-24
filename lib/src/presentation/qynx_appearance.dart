import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qynx_qbank/src/presentation/theme.dart';

/// Stores only cosmetic preferences. Study content and entitlements stay remote.
class QynxAppearance extends ChangeNotifier {
  QynxAppearance(this._prefs);

  final SharedPreferencesAsync _prefs;
  ThemeMode mode = ThemeMode.system;
  NeoPalette palette = NeoPalette.qynxCyber;
  double textScale = 1;
  bool tintedExplanation = true;

  Future<void> load() async {
    final savedMode = await _prefs.getString('qynx_theme_mode');
    mode = ThemeMode.values.where((value) => value.name == savedMode)
        .firstOrNull ?? ThemeMode.system;
    final savedPalette = await _prefs.getString('qynx_palette');
    palette = NeoPalette.values.where((value) => value.name == savedPalette)
        .firstOrNull ?? NeoPalette.qynxCyber;
    if(!NeoPalette.featured.contains(palette)) palette=NeoPalette.qynxCyber;
    textScale = ((await _prefs.getDouble('qynx_text_scale')) ?? 1)
        .clamp(.85, 1.4).toDouble();
    tintedExplanation = await _prefs.getBool('qynx_explanation_tint') ?? true;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode value) async {
    mode = value;
    notifyListeners();
    await _prefs.setString('qynx_theme_mode', value.name);
  }

  Future<void> setPalette(NeoPalette value) async {
    palette = value;
    notifyListeners();
    await _prefs.setString('qynx_palette', value.name);
  }

  Future<void> setTextScale(double value) async {
    textScale = value.clamp(.85, 1.4).toDouble();
    notifyListeners();
    await _prefs.setDouble('qynx_text_scale', textScale);
  }

  Future<void> setTint(bool value) async {
    tintedExplanation = value;
    notifyListeners();
    await _prefs.setBool('qynx_explanation_tint', value);
  }
}

class QynxAppearanceScope extends InheritedNotifier<QynxAppearance> {
  const QynxAppearanceScope({required QynxAppearance appearance,
    required super.child, super.key}) : super(notifier: appearance);

  static QynxAppearance of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<
        QynxAppearanceScope>();
    if (scope == null || scope.notifier == null) {
      throw StateError('QYNX appearance is unavailable.');
    }
    return scope.notifier!;
  }
}

