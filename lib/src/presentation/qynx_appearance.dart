import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qynx_qbank/src/presentation/theme.dart';

enum StudyStyle {
  classic('Classic', 'Clean exam sheet with compact, square answer rows.', Icons.article_outlined),
  glass('Liquid glass', 'Floating, rounded surfaces with soft depth.', Icons.blur_on_rounded),
  cockpit('Cyber cockpit', 'Technical grid, framed stem and signal accents.', Icons.dashboard_customize_outlined),
  focus('Focus', 'Narrow reading column with minimal visual noise.', Icons.center_focus_strong);
  const StudyStyle(this.label,this.description,this.icon);
  final String label,description;
  final IconData icon;
}

/// Stores only cosmetic preferences. Study content and entitlements stay remote.
class QynxAppearance extends ChangeNotifier {
  QynxAppearance(this._prefs);

  final SharedPreferencesAsync _prefs;
  ThemeMode mode = ThemeMode.system;
  NeoPalette dayPalette=NeoPalette.qynxCyber;
  NeoPalette nightPalette=NeoPalette.qynxCyber;
  NeoPalette get palette=>mode==ThemeMode.light?dayPalette:nightPalette;
  StudyStyle studyStyle=StudyStyle.glass;
  double textScale = 1;
  bool tintedExplanation = true;

  Future<void> load() async {
    final savedMode = await _prefs.getString('qynx_theme_mode');
    mode = ThemeMode.values.where((value) => value.name == savedMode)
        .firstOrNull ?? ThemeMode.system;
    NeoPalette parse(String? name,NeoPalette fallback)=>NeoPalette.values.where((p)=>p.name==name).firstOrNull??fallback;
    final previous=parse(await _prefs.getString('qynx_palette'),NeoPalette.qynxCyber);
    dayPalette=parse(await _prefs.getString('qynx_day_palette'),previous.darkOnly?NeoPalette.qynxCyber:previous);
    if(dayPalette.darkOnly) dayPalette=NeoPalette.qynxCyber;
    nightPalette=parse(await _prefs.getString('qynx_night_palette'),previous);
    final style=await _prefs.getString('qynx_study_style');
    studyStyle=StudyStyle.values.where((s)=>s.name==style).firstOrNull??StudyStyle.glass;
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

  Future<void> setPalette(NeoPalette value) => setPaletteFor(value,night:value.darkOnly || mode!=ThemeMode.light);
  Future<void> setPaletteFor(NeoPalette value,{required bool night}) async {
    if(!night && value.darkOnly) return;
    if(night) { nightPalette=value; } else { dayPalette=value; }
    mode=night?ThemeMode.dark:ThemeMode.light;
    notifyListeners();
    await _prefs.setString(night?'qynx_night_palette':'qynx_day_palette',value.name);
    await _prefs.setString('qynx_theme_mode',mode.name);
  }
  Future<void> setStudyStyle(StudyStyle value) async {
    studyStyle=value; notifyListeners();
    await _prefs.setString('qynx_study_style',value.name);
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
      throw StateError('MedFlux appearance is unavailable.');
    }
    return scope.notifier!;
  }
}

