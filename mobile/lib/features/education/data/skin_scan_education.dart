import 'package:flutter/material.dart';

import '../../../core/theme/skin_theme.dart';

/// Label Bahasa Indonesia untuk nama kelas temuan.
const findingLabels = <String, String>{
  'Acne': 'Jerawat',
  'PIH': 'Noda (PIH)',
  'Dark Circle': 'Lingkar mata',
  'Redness': 'Kemerahan',
  'Wrinkle': 'Garis halus',
};

/// Label Bahasa Indonesia untuk jenis kulit.
const skinTypeLabels = <String, String>{
  'Dry': 'Kering',
  'Oily': 'Berminyak',
  'Normal': 'Normal',
  'Combination': 'Kombinasi',
};

IconData findingIcon(String name) => switch (name) {
      'Acne' => Icons.grain_rounded,
      'PIH' => Icons.blur_on_rounded,
      'Dark Circle' => Icons.remove_red_eye_outlined,
      'Redness' => Icons.brightness_5_outlined,
      _ => Icons.spa_outlined,
    };

// Warna temuan diredam agar selaras dengan palet sage.
Color findingColor(String name) => switch (name) {
      'Acne' => const Color(0xFFB8646B),
      'PIH' => const Color(0xFFA9803A),
      'Dark Circle' => const Color(0xFF7078A8),
      'Redness' => const Color(0xFFB0677E),
      _ => SkinTokens.aloe,
    };
