import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'support/skin_demo_data.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/features/scan/presentation/skin_quiz_page.dart';
import 'package:skinsight/core/theme/skin_theme.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final size in const [Size(320, 568), Size(390, 844)]) {
    testWidgets('initial scan collection is responsive at ${size.width}px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: SkinTokens.theme(),
          home: const SkinInitialScanPage(enableCamera: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kumpulan Foto'), findsOneWidget);
      expect(find.byKey(const Key('initial-scan-empty')), findsOneWidget);
      expect(find.byKey(const Key('add-initial-scan')), findsOneWidget);
      expect(find.text('Foto'), findsNothing);
      expect(find.text('Output'), findsNothing);
      expect(find.text('Lihat rata-rata hasil'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('save-initial-scans')),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('completed questionnaire opens initial scan collection',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final store = SkinJourneyStore.instance;
    store.answers.clear();
    store.consent = null;
    store.saveQuestionnaire(
      const {
        'M01': 'Tidak',
        'M02': 'Tidak memakai',
        'M03': 'Tidak',
        'M04': 'Tidak',
        'M05': 'Kadang',
        'M06': 'Tidak',
        'M07': 'Acne|Redness',
      },
      photoConsent: true,
    );
    addTearDown(() {
      store.answers.clear();
      store.consent = null;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: SkinTokens.theme(),
        home: const SkinQuizPage(enableCamera: false),
      ),
    );
    await tester.pumpAndSettle();

    final continueButton = find.text('Lanjut ke Scan');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.text('Pindai Wajah'), findsOneWidget);
    expect(find.byKey(const Key('capture-selfie')), findsOneWidget);
    await tester.tap(find.byKey(const Key('scan-back')));
    await tester.pumpAndSettle();
    expect(find.text('Kumpulan Foto'), findsOneWidget);
    expect(find.text('Tambah Foto'), findsOneWidget);
    expect(find.text('Belum ada foto baseline'), findsOneWidget);
    expect(find.text('Buat baseline yang lebih konsisten'), findsNothing);
    expect(
      find.text(
        'Ambil hingga 3 foto dengan cahaya dan posisi wajah yang sama. Kamu tetap bisa menyimpan setelah 1 foto.',
      ),
      findsNothing,
    );
    expect(
      find.text(
        'Mulai dari foto tampak depan dengan pencahayaan merata.',
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('start-initial-scan')), findsNothing);
    await tester.tap(find.byKey(const Key('initial-scan-back')));
    await tester.pumpAndSettle();
    expect(find.text('Kuesioner Awal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Analisis AI (ML Kit + LiteRT) hanya jalan di HP, jadi di sini foto yang
  // sudah dianalisis dimasukkan langsung. AI diuji di integration_test/.
  testWidgets('tiga scan dirata-rata dan disimpan sebagai satu baseline',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final store = SkinJourneyStore.instance;
    store.resetForTesting();
    store.beginNewJourney();
    store.consent = true;
    addTearDown(store.resetForTesting);

    await tester.pumpWidget(
      MaterialApp(
        theme: SkinTokens.theme(),
        home: SkinInitialScanPage(
          enableCamera: false,
          // Jumlah Acne tiap foto: 4, 5, 6. Rata-rata 5.
          initialSessions: [
            for (var i = 0; i < 3; i++)
              SkinDemoData.forPhoto(_png, sessionIndex: i),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder acneAverage(String value) => find.descendant(
          of: find.byKey(const Key('initial-average-Acne')),
          matching: find.text(value),
        );
    final scroll = find
        .descendant(
          of: find.byKey(const Key('initial-scan-list')),
          matching: find.byType(Scrollable),
        )
        .first;

    expect(find.text('3/3'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('add-initial-scan')))
          .onPressed,
      isNull,
      reason: 'Maksimal 3 foto',
    );
    await tester.scrollUntilVisible(acneAverage('5'), 200, scrollable: scroll);
    expect(find.text('3 foto'), findsOneWidget);

    // Foto ke-3 (6 jerawat) dihapus: rata-rata 4 dan 5 dibulatkan jadi 5.
    await tester.scrollUntilVisible(
        find.byKey(const Key('remove-initial-scan-3')), -180,
        scrollable: scroll);
    await tester.ensureVisible(find.byKey(const Key('remove-initial-scan-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-initial-scan-3')));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    expect(find.byKey(const Key('initial-scan-3')), findsNothing);

    await tester.tap(find.byKey(const Key('save-initial-scans')));
    await tester.pumpAndSettle();
    expect(find.text('Beri nama perjalanan'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('new-journey-name-field')),
      'Journey Acne Oktober',
    );
    await tester.tap(find.byKey(const Key('confirm-new-journey-name')));
    await tester.pumpAndSettle();

    expect(store.photos, hasLength(1));
    expect(store.baselineDate, isNotNull);
    expect(store.photos.single.detectionCounts['Acne'], 5);
    expect(store.selectedJourneyName, 'Journey Acne Oktober');
    expect(store.journeys, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
