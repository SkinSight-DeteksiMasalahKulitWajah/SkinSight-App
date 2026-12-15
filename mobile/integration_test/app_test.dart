import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/auth/models/auth_session.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/scan/data/skin_on_device_analyzer.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/main.dart';

/// Foto wajah dengan kedua pipi dibuat memerah, agar ada temuan nyata.
/// Posisi pipi mengikuti letak wajah di assets/photos/scan_portrait.jpg.
Uint8List _withRedCheeks(Uint8List source) {
  final photo = img.decodeImage(source)!;
  final radius = photo.width * .065;
  for (final (cx, cy) in const [(.385, .535), (.625, .535)]) {
    final x0 = photo.width * cx, y0 = photo.height * cy;
    for (final p in photo) {
      final d = math.sqrt(math.pow(p.x - x0, 2) + math.pow(p.y - y0, 2));
      if (d >= radius) continue;
      final t = math.min(1.0, (1 - d / radius) * 2.5);
      p
        ..r = math.min(255, p.r + 18 * t)
        ..g = p.g * (1 - .34 * t)
        ..b = p.b * (1 - .28 * t);
    }
  }
  return img.encodeJpg(photo, quality: 95);
}

/// Test di perangkat Android sungguhan / emulator. Menjalankan AI asli
/// (ML Kit + LiteRT) dan alur aplikasi. Supabase tidak diinisialisasi, jadi
/// tidak ada data yang dikirim ke server.
///
/// Jalankan lewat tool/jalankan_test.dart --device ID.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final analyzer = SkinOnDeviceAnalyzer.instance;
  late Uint8List face;
  late Uint8List redFace;

  setUpAll(() async {
    final data = await rootBundle.load('assets/photos/scan_portrait.jpg');
    face = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    redFace = _withRedCheeks(face);
  });

  setUp(SkinJourneyStore.instance.resetForTesting);

  group('AI di perangkat', () {
    testWidgets('kulit bersih tidak menghasilkan temuan palsu',
        (tester) async {
      analyzer.clearCache();
      final result = await tester.runAsync(() => analyzer.analyze(face));

      expect(result!.modelConnected, isTrue);
      expect(result.faceRect, isNotNull);
      expect(result.visualFindings, isEmpty);
    });

    testWidgets('pipi memerah ditemukan sebagai Redness', (tester) async {
      analyzer.clearCache();
      final result = await tester.runAsync(() => analyzer.analyze(redFace));
      debugPrint('Temuan pipi memerah: ${result!.detectionCounts}');

      expect(result.visualFindings, contains('Redness'));
      expect(result.isDemo, isFalse);
      // Jumlah temuan per kondisi sama dengan jumlah kotak yang digambar.
      for (final name in SkinJourneyStore.detectionClasses) {
        expect(
          result.detectionCounts[name] ?? 0,
          result.visualBoxes.where((b) => b.label == name).length,
          reason: name,
        );
      }
      for (final box in result.visualBoxes) {
        final r = box.normalizedRect;
        expect(r.left >= 0 && r.top >= 0 && r.right <= 1 && r.bottom <= 1,
            isTrue,
            reason: '$r');
      }
    });

    testWidgets('jenis kulit berasal dari model', (tester) async {
      analyzer.clearCache();
      final result = await tester.runAsync(() => analyzer.analyze(face));
      debugPrint('Jenis kulit: ${result!.skinType} '
          '${result.skinTypeConfidence} wajah ${result.faceRect}');

      expect(result.skinType, isIn(['Combination', 'Dry', 'Normal', 'Oily']));
      // Peluang tertinggi dari 4 kelas selalu minimal 0,25.
      expect(result.skinTypeConfidence, inInclusiveRange(.25, 1));
    });

    testWidgets('foto yang sama memberi hasil yang sama', (tester) async {
      analyzer.clearCache();
      final first = await tester.runAsync(() => analyzer.analyze(redFace));
      analyzer.clearCache();
      final second = await tester.runAsync(() => analyzer.analyze(redFace));

      expect(identical(first, second), isFalse);
      expect(second!.detectionCounts, first!.detectionCounts);
    });

    testWidgets('foto tanpa wajah ditolak dengan pesan jelas', (tester) async {
      final blank = img.Image(width: 640, height: 640);
      img.fill(blank, color: img.ColorRgb8(200, 210, 200));
      Object? error;
      await tester.runAsync(() async {
        try {
          await analyzer.analyze(img.encodeJpg(blank));
        } catch (e) {
          error = e;
        }
      });
      expect('$error', contains('Wajah tidak terdeteksi'));
    });

    testWidgets('file yang bukan foto ditolak dengan pesan jelas',
        (tester) async {
      Object? error;
      await tester.runAsync(() async {
        try {
          await analyzer.analyze(Uint8List.fromList(List.filled(64, 7)));
        } catch (e) {
          error = e;
        }
      });
      expect('$error', contains('Format foto tidak dapat dibaca'));
    });
  });

  group('Alur aplikasi', () {
    testWidgets('login lalu membuka kuesioner dari tombol scan',
        (tester) async {
      AuthSession.instance.completeOnboarding();
      await tester.pumpWidget(const SkinSightApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('start-button')));
      await tester.pumpAndSettle();
      // Akun bawaan FakeAuthService, hanya ada di mode uji.
      await tester.enterText(
          find.byKey(const Key('login-email')), 'alea@skinsight.id');
      await tester.enterText(
          find.byKey(const Key('login-password')), 'skinsight123');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final submit = find.byKey(const Key('login-submit'));
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();

      final skip = find.byKey(const Key('tutorial-skip'));
      if (skip.evaluate().isNotEmpty) {
        await tester.tap(skip);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('bottom-scan')));
      await tester.pumpAndSettle();
      expect(find.text('Kuesioner Awal'), findsOneWidget);
    });

    testWidgets('foto dianalisis, disimpan, dan menjadi baseline timeline',
        (tester) async {
      final store = SkinJourneyStore.instance;
      store.beginNewJourney();
      store.consent = true;
      analyzer.clearCache();

      await tester.pumpWidget(MaterialApp(
        theme: SkinTokens.theme(),
        home: SkinInitialScanPage(
          enableCamera: false,
          capturePhoto: (_) async => redFace,
        ),
      ));
      await tester.pumpAndSettle();

      Future<void> skipTutorial() async {
        final skip = find.byKey(const Key('tutorial-skip'));
        if (skip.evaluate().isEmpty) return;
        await tester.tap(skip);
        await tester.pumpAndSettle();
      }

      await skipTutorial();
      await tester.tap(find.byKey(const Key('add-initial-scan')));
      // Layar analisis beranimasi terus, jadi tunggu sampai hasilnya muncul.
      final save = find.byKey(const Key('review-save-photo'));
      for (var i = 0; i < 240 && save.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pumpAndSettle();
      await skipTutorial();
      expect(find.text('Hasil Analisis'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await skipTutorial();

      expect(find.text('1/3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('save-initial-scans')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('new-journey-name-field')), 'Uji Perangkat');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-new-journey-name')));
      await tester.pumpAndSettle();

      expect(store.selectedJourneyName, 'Uji Perangkat');
      expect(store.photos, hasLength(1));
      expect(store.photos.single.modelConnected, isTrue);
      expect(store.hasBaseline, isTrue);
      expect(store.timeline.tracks.keys, contains('Redness'));
      // Timeline hanya memuat kondisi yang benar-benar ditemukan AI.
      expect(
        store.timeline.tracks.keys.toSet(),
        store.photos.single.visualFindings.toSet(),
      );
    });
  });
}
