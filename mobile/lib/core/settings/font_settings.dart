import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SkinFontChoice { roboto, handwritten }

/// Ukuran tulisan pilihan pengguna; dikalikan dengan ukuran teks sistem HP.
enum SkinTextSize {
  kecil('Kecil', 0.9),
  normal('Normal', 1.0),
  besar('Besar', 1.15),
  sangatBesar('Sangat besar', 1.3);

  const SkinTextSize(this.label, this.scale);
  final String label;
  final double scale;
}

class SkinFontSettings extends ChangeNotifier {
  SkinFontSettings._();

  static final instance = SkinFontSettings._();

  static const _preferenceKey = 'skinsight_font_choice_v2';
  static const _sizeKey = 'skinsight_text_size_v1';

  SkinFontChoice _choice = SkinFontChoice.roboto;
  SkinTextSize _textSize = SkinTextSize.normal;

  SkinFontChoice get choice => _choice;
  SkinTextSize get textSize => _textSize;

  String get fontFamily => switch (_choice) {
        // Nama enum dipertahankan agar preferensi lama tetap terbaca.
        SkinFontChoice.roboto => 'PlusJakartaSans',
        SkinFontChoice.handwritten => 'Kalam',
      };

  Future<void> load() async {
    try {
      final preferences = SharedPreferencesAsync();
      final stored = await preferences.getString(_preferenceKey);
      _choice = stored == SkinFontChoice.handwritten.name
          ? SkinFontChoice.handwritten
          : SkinFontChoice.roboto;
      final storedSize = await preferences.getString(_sizeKey);
      _textSize = SkinTextSize.values.firstWhere(
        (size) => size.name == storedSize,
        orElse: () => SkinTextSize.normal,
      );
    } on Object {
      _choice = SkinFontChoice.roboto;
      _textSize = SkinTextSize.normal;
    }
  }

  void selectTextSize(SkinTextSize value) {
    if (_textSize == value) return;
    _textSize = value;
    notifyListeners();
    unawaited(_saveString(_sizeKey, value.name));
  }

  void select(SkinFontChoice value) {
    if (_choice == value) return;
    _choice = value;
    notifyListeners();
    unawaited(_save(value));
  }

  Future<void> _save(SkinFontChoice value) =>
      _saveString(_preferenceKey, value.name);

  Future<void> _saveString(String key, String value) async {
    try {
      await SharedPreferencesAsync().setString(key, value);
    } on StateError {
      // Widget tests do not register a preferences platform implementation.
    }
  }
}
