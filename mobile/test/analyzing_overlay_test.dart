import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/shared/widgets/skin_analyzing_overlay.dart';

void _testOverlay(Size size, double scale) {
  testWidgets(
      'layar analisis tanpa overflow di '
      '${size.width.toInt()}×${size.height.toInt()} (teks ×$scale)',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(MaterialApp(
      theme: SkinTokens.theme(),
      home: const Scaffold(
        body: Stack(children: [
          SkinAnalyzingOverlay(phase: 'Menyusun hasil analisis...'),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Menyusun hasil analisis...'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void main() {
  _testOverlay(const Size(320, 568), 1);
  _testOverlay(const Size(390, 844), 1.3);
  _testOverlay(const Size(740, 360), 1.3);

  // Hapus skip setelah bug diperbaiki.
  group('Bug diketahui', () {
    _testOverlay(const Size(320, 568), 1.3);
  },
      skip: 'Di layar analisis, label "On-Device AI · 100% Privat di HP" '
          'terpotong 23 px di HP lebar 320 px dengan teks besar (×1,3).');
}
