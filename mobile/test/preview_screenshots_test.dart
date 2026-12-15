import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/education/data/skin_education_content.dart';
import 'package:skinsight/features/education/presentation/skin_education_page.dart';
import 'package:skinsight/features/education/presentation/widgets/skin_article_widgets.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/journeys/presentation/skin_journeys_page.dart';
import 'package:skinsight/features/progress/presentation/skin_progress_page.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/features/scan/presentation/skin_scan_page.dart';
import 'package:skinsight/shared/widgets/skin_analyzing_overlay.dart';

Future<void> _loadAppFonts() async {
  final loader = FontLoader('PlusJakartaSans');
  const weights = [
    'assets/fonts/PlusJakartaSans-Regular.ttf',
    'assets/fonts/PlusJakartaSans-Medium.ttf',
    'assets/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/fonts/PlusJakartaSans-Bold.ttf',
    'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
  ];
  for (final path in weights) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
  }
  await loader.load();
}

Uint8List _loadPortraitBytes() {
  final file = File('assets/photos/scan_portrait.jpg');
  if (file.existsSync()) {
    return file.readAsBytesSync();
  }
  // 1x1 transparent PNG fallback
  return Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);
}

Future<void> _captureToFile(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outputPath,
) async {
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final outFile = File(outputPath);
    outFile.parent.createSync(recursive: true);
    await outFile.writeAsBytes(byteData!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = SkinJourneyStore.instance;

  setUpAll(() async {
    await _loadAppFonts();
  });

  setUp(store.resetForTesting);
  tearDown(store.resetForTesting);

  Future<GlobalKey> pumpPhone(
    WidgetTester tester,
    Widget child, {
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: SkinTokens.theme(),
          home: child,
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return boundaryKey;
  }

  testWidgets('generate 26_journey_trash.png', (tester) async {
    final portrait = _loadPortraitBytes();
    final journey = store.beginNewJourney(name: 'Perawatan Jerawat Oktober');
    store.saveQuestionnaire(const {'M01': 'Tidak'}, photoConsent: true);
    store.setTestingDate(DateTime(2026, 10, 1));
    store.addPhoto(
      portrait,
      visualFindings: const ['Acne', 'Redness'],
      isDemo: true,
      modelConnected: true,
      detectionCounts: const {'Acne': 4, 'Redness': 2},
      modelVersion: 'skinsight-v2',
      quality: 'pass',
    );
    store.finalizeCurrentJourney('Perawatan Jerawat Oktober');
    store.moveJourneyToTrash(journey.id);

    final key = await pumpPhone(tester, const SkinJourneyTrashPage());
    await _captureToFile(tester, key, '../preview/screens/26_journey_trash.png');
  });

  testWidgets('generate 27_journey_complete.png', (tester) async {
    final portrait = _loadPortraitBytes();
    store.beginNewJourney(name: 'Perjalanan Kulit Sehat');
    store.saveQuestionnaire(const {'M01': 'Tidak'}, photoConsent: true);
    store.setTestingDate(DateTime(2026, 9, 1));
    store.addPhoto(
      portrait,
      visualFindings: const ['Acne', 'PIH'],
      isDemo: true,
      modelConnected: true,
      detectionCounts: const {'Acne': 5, 'PIH': 3},
      modelVersion: 'skinsight-v2',
      quality: 'pass',
    );
    store.checkins.add(
      JourneyCheckin(
        date: DateTime(2026, 9, 22),
        dueDate: DateTime(2026, 9, 22),
        perClass: const {'Acne': 'Membaik', 'PIH': 'Membaik'},
        treatment: 'Basic skincare rutin',
        irritation: 'Tidak',
        photoIds: [store.photos.single.id],
      ),
    );
    store.finalizeCurrentJourney('Perjalanan Kulit Sehat');
    store.completeSelectedJourneyForDemo();

    final key = await pumpPhone(tester, const SkinProgressPage());
    await _captureToFile(
      tester,
      key,
      '../preview/screens/27_journey_complete.png',
    );
  });

  testWidgets('generate 28_analyzing_overlay.png', (tester) async {
    final key = await pumpPhone(
      tester,
      const Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            SkinScanPage(enableCamera: false),
            SkinAnalyzingOverlay(
              phase: 'Memindai jerawat, kemerahan & kerutan...',
            ),
          ],
        ),
      ),
      settle: false,
    );
    await _captureToFile(
      tester,
      key,
      '../preview/screens/28_analyzing_overlay.png',
    );
  });

  testWidgets('generate 29_article_sheet.png', (tester) async {
    final key = await pumpPhone(tester, const SkinEducationPage());
    final ctx = tester.element(find.byType(SkinEducationPage));
    showSkinArticleSheet(ctx, skinFeaturedArticle);
    await tester.pumpAndSettle();
    await _captureToFile(
      tester,
      key,
      '../preview/screens/29_article_sheet.png',
    );
  });

  testWidgets('generate 30_initial_scan_filled.png', (tester) async {
    final portrait = _loadPortraitBytes();
    store.beginNewJourney(name: 'Baseline Baru');
    store.saveQuestionnaire(const {'M01': 'Tidak'}, photoConsent: true);
    store.setTestingDate(DateTime(2026, 10, 18));
    store.addPhoto(
      portrait,
      visualFindings: const ['Acne', 'Redness'],
      isDemo: true,
      modelConnected: true,
      detectionCounts: const {'Acne': 3, 'Redness': 2},
      modelVersion: 'skinsight-v2',
      quality: 'pass',
    );
    store.addPhoto(
      portrait,
      visualFindings: const ['Acne', 'PIH'],
      isDemo: true,
      modelConnected: true,
      detectionCounts: const {'Acne': 2, 'PIH': 1},
      modelVersion: 'skinsight-v2',
      quality: 'pass',
    );

    final key = await pumpPhone(
      tester,
      const SkinInitialScanPage(enableCamera: false),
    );
    await _captureToFile(
      tester,
      key,
      '../preview/screens/30_initial_scan_filled.png',
    );
  });
}
