import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/checkin/presentation/skin_checkin_page.dart';
import 'package:skinsight/features/checkin/presentation/skin_checkin_quiz_page.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/journeys/presentation/skin_journeys_page.dart';
import 'package:skinsight/features/progress/presentation/skin_progress_page.dart';
import 'package:skinsight/features/scan/data/skin_demo_data.dart';
import 'package:skinsight/features/scan/presentation/skin_result_page.dart';
import 'package:skinsight/features/tutorial/data/skin_tutorial_store.dart';
import 'package:skinsight/main.dart';

import 'test_helpers.dart';

const _tooltip = Key('tutorial-tooltip');
const _spotlight = Key('tutorial-spotlight');
const _next = Key('tutorial-next');
const _skip = Key('tutorial-skip');

final _png = Uint8List.fromList(base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
));

void _useScreen(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _pumpPage(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(theme: SkinTokens.theme(), home: page));
  await tester.pumpAndSettle();
}

/// Sorotan langkah aktif menutupi [target] dan tooltip berada di layar.
void _expectSpotlightOn(WidgetTester tester, Finder target) {
  final spot = tester.getRect(find.byKey(_spotlight)).inflate(1);
  final rect = tester.getRect(target);
  expect(
    spot.contains(rect.topLeft) && spot.contains(rect.bottomRight),
    isTrue,
    reason: 'Sorotan $spot harus menutupi $target $rect',
  );
  final screen = Offset.zero & tester.view.physicalSize;
  final tip = tester.getRect(find.byKey(_tooltip));
  expect(screen.inflate(.5).contains(tip.topLeft), isTrue, reason: '$tip');
  expect(screen.inflate(.5).contains(tip.bottomRight), isTrue, reason: '$tip');
}

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.byKey(_next));
  await tester.pumpAndSettle();
}

void _seedBaseline(SkinJourneyStore store, {bool checkinDue = false}) {
  store.saveQuestionnaire(const {'M01': 'Tidak'}, photoConsent: true);
  store.setTestingDate(DateTime(2026, 10, 1));
  store.addPhoto(
    _png,
    visualFindings: const ['Acne'],
    isDemo: true,
    modelConnected: true,
    detectionCounts: const {'Acne': 3},
    modelVersion: 'test-model',
    quality: 'pass',
  );
  // Seminggu setelah scan awal: check-in minggu ke-1 jatuh tempo.
  store.setTestingDate(
    checkinDue ? DateTime(2026, 10, 8, 9) : DateTime(2026, 10, 3, 9),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final journeys = SkinJourneyStore.instance;
  late MemorySkinTutorialStorage storage;

  setUp(() {
    journeys.resetForTesting();
    storage = MemorySkinTutorialStorage()..seen = true; // tur Home tidak ikut
    SkinTutorialStore.instance.storage = storage;
  });

  tearDown(() {
    SkinTutorialStore.instance.reset();
    journeys.setTestingDate(null);
    journeys.resetForTesting();
  });

  group('Hasil scan', () {
    Widget freshResult() => SkinResultPage(
        selfieBytes: _png, analysis: SkinDemoData.forPhoto(_png));

    testWidgets('tampil sekali untuk hasil scan baru, sampai Simpan ke Journey',
        (tester) async {
      _useScreen(tester);
      final analysis = SkinDemoData.forPhoto(_png);
      final first = analysis.visualFindings.first;
      await _pumpPage(
        tester,
        SkinResultPage(selfieBytes: _png, analysis: analysis),
      );

      expect(find.text('Simpan ke Journey'), findsOneWidget);
      expect(find.text('Ringkasan hasil'), findsOneWidget);
      _expectSpotlightOn(tester, find.text('Hasil Analisis'));

      await _tapNext(tester);
      expect(find.text('Temuan visual'), findsWidgets);
      _expectSpotlightOn(
        tester,
        find.byKey(const Key('result-compact-findings-v10')),
      );

      await _tapNext(tester);
      expect(find.text('Cara merawat'), findsOneWidget);
      _expectSpotlightOn(tester, find.byKey(ValueKey('result-finding-$first')));

      // Sentuhan pada temuan yang disorot tidak membuka edukasi.
      await tester.tapAt(
        tester.getCenter(find.byKey(ValueKey('result-finding-$first'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cara merawat'), findsOneWidget);

      await _tapNext(tester);
      expect(find.textContaining('ke Riwayat sekaligus'), findsOneWidget);
      _expectSpotlightOn(tester, find.byKey(const Key('save-result')));

      await _tapNext(tester);
      expect(find.byKey(_tooltip), findsNothing);
      expect(storage.values[SkinTutorialStage.result], isTrue);

      // Rebuild halaman yang sama tidak memunculkannya lagi.
      await _pumpPage(tester, freshResult());
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(_tooltip), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tidak tampil untuk arsip, pratinjau, atau data tidak valid',
        (tester) async {
      _useScreen(tester);
      final analysis = SkinDemoData.forPhoto(_png);
      // Key unik: tiap halaman punya State baru, seperti rute di aplikasi.
      for (final page in [
        SkinResultPage(key: UniqueKey(), analysis: analysis, archived: true),
        SkinResultPage(
          key: UniqueKey(),
          analysis: analysis,
          collectionReview: true,
        ),
        SkinResultPage(
          key: UniqueKey(),
          selfieBytes: _png,
          analysis: analysis,
          sessionPreview: true,
        ),
        SkinResultPage(key: UniqueKey()),
      ]) {
        await _pumpPage(tester, page);
        expect(find.byKey(_tooltip), findsNothing, reason: '$page');
      }
      expect(storage.values[SkinTutorialStage.result], isNull);
    });

    testWidgets('Lewati menyimpan status tahap hasil saja', (tester) async {
      _useScreen(tester);
      await _pumpPage(tester, freshResult());
      await tester.tap(find.byKey(_skip));
      await tester.pumpAndSettle();
      expect(find.byKey(_tooltip), findsNothing);
      expect(storage.values[SkinTutorialStage.result], isTrue);
      expect(storage.values[SkinTutorialStage.journey], isNull);
      expect(storage.values[SkinTutorialStage.checkin], isNull);
    });
  });

  group('Detail Journey', () {
    testWidgets('tanpa check-in jatuh tempo: ringkasan, grafik, timeline',
        (tester) async {
      _useScreen(tester);
      _seedBaseline(journeys);
      expect(journeys.hasCheckinDue, isFalse);
      await _pumpPage(tester, const SkinProgressPage());

      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      _expectSpotlightOn(tester, find.textContaining('Minggu ke-'));
      await _tapNext(tester);
      expect(find.text('Grafik temuan'), findsOneWidget);
      await _tapNext(tester);
      // Timeline ada di bawah layar: halaman digulir sampai terlihat.
      _expectSpotlightOn(
        tester,
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Timeline'),
        ),
      );
      await _tapNext(tester);
      _expectSpotlightOn(
        tester,
        find.byKey(const Key('journey-tutorial-help')),
      );
      await _tapNext(tester);
      expect(find.byKey(_tooltip), findsNothing);
      expect(storage.values[SkinTutorialStage.journey], isTrue);

      // Tombol bantuan membuka ulang panduan tanpa scan ulang.
      await tester.tap(find.byKey(const Key('journey-tutorial-help')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      // Kembali dari langkah timeline ke ringkasan di atas tetap akurat.
      await _tapNext(tester);
      await _tapNext(tester);
      expect(find.text('Langkah 3 dari 4'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tutorial-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tutorial-back')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      _expectSpotlightOn(tester, find.textContaining('Minggu ke-'));
      await tester.tap(find.byKey(_skip));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('check-in jatuh tempo ikut disorot', (tester) async {
      _useScreen(tester);
      _seedBaseline(journeys, checkinDue: true);
      expect(journeys.hasCheckinDue, isTrue);
      await _pumpPage(tester, const SkinProgressPage());

      expect(find.text('Langkah 1 dari 5'), findsOneWidget);
      await _tapNext(tester);
      expect(find.text('Check-in jatuh tempo'), findsOneWidget);
      _expectSpotlightOn(
        tester,
        find.byKey(const Key('journey-checkin-shortcut')),
      );
      // Tombol check-in yang disorot tidak bisa diketuk selama tutorial.
      await tester.tapAt(
        tester.getCenter(find.byKey(const Key('journey-start-checkin'))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SkinCheckinPage), findsNothing);
      expect(find.text('Check-in jatuh tempo'), findsOneWidget);
    });

    testWidgets('tidak tampil sebelum ada scan awal', (tester) async {
      _useScreen(tester);
      await _pumpPage(tester, const SkinProgressPage());
      expect(find.byKey(_tooltip), findsNothing);
      expect(find.byKey(const Key('journey-tutorial-help')), findsNothing);
      expect(storage.values[SkinTutorialStage.journey], isNull);
    });
  });

  group('Daftar Journey', () {
    testWidgets('hanya tampil bila ada perjalanan tersimpan', (tester) async {
      _useScreen(tester);
      await _pumpPage(tester, const SkinJourneysPage());
      expect(find.byKey(_tooltip), findsNothing);
      expect(storage.values[SkinTutorialStage.journeys], isNull);
    });

    testWidgets('menjelaskan kartu, menu, dan perjalanan baru', (tester) async {
      _useScreen(tester);
      _seedBaseline(journeys);
      journeys.finalizeCurrentJourney('Jerawat pipi');
      final id = journeys.journeys.single.id;
      await _pumpPage(tester, const SkinJourneysPage());

      expect(find.text('Perjalanan tersimpan'), findsOneWidget);
      _expectSpotlightOn(tester, find.byKey(Key('journey-card-$id')));
      await tester.tapAt(
        tester.getCenter(find.byKey(Key('journey-card-$id'))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SkinProgressPage), findsNothing);

      await _tapNext(tester);
      _expectSpotlightOn(tester, find.byKey(Key('journey-menu-$id')));
      await _tapNext(tester);
      _expectSpotlightOn(tester, find.byKey(const Key('start-new-journey')));
      await _tapNext(tester);
      expect(storage.values[SkinTutorialStage.journeys], isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('Check-in', () {
    testWidgets('kuis wajib, foto opsional, konfirmasi aktif setelah kuis',
        (tester) async {
      _useScreen(tester, const Size(320, 568));
      _seedBaseline(journeys, checkinDue: true);
      await _pumpPage(tester, const SkinCheckinPage());

      expect(find.text('Kuis wajib'), findsOneWidget);
      _expectSpotlightOn(tester, find.text('Kuis check-in'));
      // Ketukan pada kartu kuis yang disorot tidak membuka kuis.
      await tester.tapAt(tester.getCenter(find.text('Kuis check-in')));
      await tester.pumpAndSettle();
      expect(find.byType(SkinCheckinQuizPage), findsNothing);

      await _tapNext(tester);
      _expectSpotlightOn(tester, find.text('Sesi scan (opsional)'));
      await _tapNext(tester);
      expect(find.textContaining('aktif setelah kuis selesai'), findsOneWidget);
      _expectSpotlightOn(tester, find.byKey(const Key('checkin-confirm')));
      final confirm = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('checkin-confirm')),
      );
      expect(confirm.onPressed, isNull);

      await _tapNext(tester);
      expect(storage.values[SkinTutorialStage.checkin], isTrue);

      await tester.tap(find.byKey(const Key('checkin-tutorial-help')));
      await tester.pumpAndSettle();
      expect(find.text('Kuis wajib'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(_tooltip), findsNothing);
      expect(find.byType(SkinCheckinPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Home setelah scan awal', () {
    testWidgets('CTA tetap Mulai Scan sebelum hasil tersimpan', (tester) async {
      _useScreen(tester);
      storage.seeAll();
      await tester.pumpWidget(const SkinSightApp());
      await tester.pumpAndSettle();
      await enterHome(tester);
      await tester.pumpAndSettle();
      expect(find.text('Mulai Scan'), findsOneWidget);
      expect(find.byKey(const Key('open-skin-journey')), findsOneWidget);
      expect(find.text('Lihat Journey'), findsNothing);
    });

    testWidgets('CTA menjadi Lihat Journey dan membuka detail Journey',
        (tester) async {
      _useScreen(tester);
      storage.seeAll();
      _seedBaseline(journeys);
      await tester.pumpWidget(const SkinSightApp());
      await tester.pumpAndSettle();
      await enterHome(tester);
      await tester.pumpAndSettle();

      expect(find.text('Mulai Scan'), findsNothing);
      expect(find.byKey(const Key('open-skin-journey')), findsNothing);
      await tester.tap(find.byKey(const Key('home-open-journey-detail')));
      await tester.pumpAndSettle();
      expect(find.byType(SkinProgressPage), findsOneWidget);
      expect(find.text(journeys.selectedJourneyName), findsWidgets);
      // Scan baru tetap lewat tombol scan bulat.
      expect(find.byKey(const Key('bottom-scan')), findsOneWidget);
    });

    testWidgets('tur Home menyesuaikan langkah pertama dengan Lihat Journey',
        (tester) async {
      _useScreen(tester);
      storage
        ..seeAll()
        ..seen = null;
      _seedBaseline(journeys);
      await tester.pumpWidget(const SkinSightApp());
      await tester.pumpAndSettle();
      await enterHome(tester);
      await tester.pumpAndSettle();

      expect(find.text('Langkah 1 dari 7'), findsOneWidget);
      expect(find.text('Lihat Journey'), findsWidgets);
      _expectSpotlightOn(
        tester,
        find.byKey(const Key('home-open-journey-detail')),
      );
      await tester.tap(find.byKey(_skip));
      await tester.pumpAndSettle();
    });

    testWidgets('Profil > Tutorial aplikasi membuka ulang semua tahap',
        (tester) async {
      _useScreen(tester);
      storage.seeAll();
      await tester.pumpWidget(const SkinSightApp());
      await tester.pumpAndSettle();
      await enterHome(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('bottom-profile')));
      await tester.pumpAndSettle();
      final tile = find.byKey(const Key('profile-open-tutorial'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.text('Langkah 1 dari 7'), findsOneWidget);
      for (final stage in SkinTutorialStage.values) {
        if (stage == SkinTutorialStage.home) continue;
        expect(storage.values[stage], isFalse, reason: '$stage');
      }
      await tester.tap(find.byKey(_skip));
      await tester.pumpAndSettle();
    });
  });
}
