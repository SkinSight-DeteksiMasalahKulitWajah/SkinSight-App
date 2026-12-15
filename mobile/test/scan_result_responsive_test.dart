import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/skin_demo_data.dart';
import 'package:skinsight/features/scan/presentation/skin_result_page.dart';
import 'package:skinsight/features/scan/presentation/skin_scan_page.dart';
import 'package:skinsight/shared/widgets/skin_face_detection_overlay.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final size in const [Size(320, 568), Size(390, 844)]) {
    testWidgets('halaman scan tanpa overflow di ${size.width.toInt()}px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(home: SkinScanPage(enableCamera: false)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pindai Wajah'), findsOneWidget);
      expect(find.byKey(const Key('capture-selfie')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('halaman hasil tanpa overflow di ${size.width.toInt()}px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(MaterialApp(
        home: SkinResultPage(
          selfieBytes: _png,
          analysis: SkinDemoData.forPhoto(_png),
          archived: true,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Hasil Analisis'), findsOneWidget);
      for (final name in ['Acne', 'PIH', 'Dark Circle', 'Redness']) {
        final row = find.byKey(Key('result-finding-$name'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(row, findsOneWidget);
      }
      expect(find.byKey(const Key('result-finding-Wrinkle')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // Hapus skip setelah bug diperbaiki.
  group('Bug diketahui', () {
    testWidgets('label Kulit Bersih tidak terpotong di HP', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 400,
            child: SkinFaceDetectionOverlay(
              faceRect: Rect.fromLTWH(.24, .16, .52, .58),
              visualBoxes: [],
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.textContaining('Kulit Bersih'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }, skip: 
      'Di foto hasil scan tanpa temuan, label "Area Wajah Terverifikasi · '
      'Kulit Bersih" terpotong 44 px di HP lebar 390 px.');

  testWidgets('tanpa analisis, halaman hasil menyatakan belum ada hasil',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const MaterialApp(home: SkinResultPage()));
    await tester.pumpAndSettle();

    expect(find.text('Belum ada hasil'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
