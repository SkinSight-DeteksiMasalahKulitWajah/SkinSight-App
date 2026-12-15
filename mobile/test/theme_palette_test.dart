import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/app_colors.dart';
import 'package:skinsight/core/theme/skin_theme.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final light = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  group('Opsi P2 Fresh Aloe AA+ palette', () {
    test('exposes exact Fresh Aloe AA+ tokens in AppColors and SkinTokens', () {
      expect(AppColors.darkAccent, const Color(0xFF337557));
      expect(AppColors.aloeDeepText, const Color(0xFF2B684D));
      expect(AppColors.forestDeep, const Color(0xFF245A42));
      expect(AppColors.aloe, const Color(0xFF3E8464));

      expect(SkinTokens.primary, const Color(0xFF337557));
      expect(SkinTokens.aquaDeep, const Color(0xFF2B684D));
      expect(SkinTokens.success, const Color(0xFF2B684D));
      expect(SkinTokens.hero, const Color(0xFF245A42));

      expect(
        SkinTokens.brandGradient.colors,
        const [Color(0xFF3A8060), Color(0xFF276047)],
      );
      expect(
        SkinTokens.deepGradient.colors,
        const [Color(0xFF3A8060), Color(0xFF2C6A4E), Color(0xFF245A42)],
      );
    });

    test('propagates Fresh Aloe AA+ primary across ThemeData components', () {
      final theme = SkinTokens.theme();

      expect(theme.colorScheme.primary, const Color(0xFF337557));
      expect(theme.colorScheme.secondary, const Color(0xFF2B684D));
      expect(theme.snackBarTheme.backgroundColor, const Color(0xFF337557));
      expect(theme.snackBarTheme.actionTextColor, AppColors.mintTint);
      expect(
        theme.floatingActionButtonTheme.backgroundColor,
        const Color(0xFF337557),
      );
      expect(theme.progressIndicatorTheme.color, const Color(0xFF337557));
    });

    test('meets WCAG AA (>= 4.5:1) across all primary & surface combinations',
        () {
      expect(
        _contrastRatio(AppColors.darkAccent, AppColors.white),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.darkAccent, AppColors.mistTop),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.darkAccent, AppColors.mintTint),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.aloeDeepText, AppColors.mintTint),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.forestDeep, AppColors.white),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        _contrastRatio(AppColors.white, SkinTokens.brandGradient.colors.first),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppColors.white, SkinTokens.brandGradient.colors.last),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        _contrastRatio(AppColors.mintTint, AppColors.darkAccent),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}
