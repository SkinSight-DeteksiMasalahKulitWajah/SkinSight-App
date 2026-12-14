import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/scan/data/skin_demo_data.dart';
import 'package:skinsight/features/scan/models/skin_analysis.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/features/tutorial/data/skin_tutorial_store.dart';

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

Future<void> _pumpCollection(
  WidgetTester tester, {
  List<SkinAnalysis> sessions = const [],
  Future<Uint8List?> Function(int)? capture,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: SkinTokens.theme(),
    home: SkinInitialScanPage(
      enableCamera: false,
      initialSessions: sessions,
      capturePhoto: capture,
    ),
  ));
  await tester.pumpAndSettle();
}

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
  expect(tip.overlaps(rect), isFalse, reason: 'Tooltip $tip menutupi $rect');
}

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.byKey(_next));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final journeys = SkinJourneyStore.instance;
  late MemorySkinTutorialStorage storage;

  setUp(() {
    journeys.resetForTesting();
    journeys.consent = true;
    storage = MemorySkinTutorialStorage();
    SkinTutorialStore.instance.storage = storage;
  });

  tearDown(() {
    SkinTutorialStore.instance.reset();
    journeys.resetForTesting();
  });

  testWidgets('fase awal: tambah foto lalu Simpan ke Journey', (tester) async {
    _useScreen(tester);
    var captures = 0;
    await _pumpCollection(tester, capture: (_) async {
      captures++;
      return null;
    });

    expect(find.text('Langkah 1 dari 2'), findsOneWidget);
    expect(find.text('Tambah 1-3 foto'), findsOneWidget);
    _expectSpotlightOn(tester, find.byKey(const Key('add-initial-scan')));
    _expectSpotlightOn(tester, find.text('Tambah Foto'));

    // Tombol kamera yang disorot tidak bisa diketuk selama tutorial.
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('add-initial-scan'))),
    );
    await tester.pumpAndSettle();
    expect(captures, 0);

    await _tapNext(tester);
    expect(find.textContaining('Aktif setelah ada minimal 1 foto'),
        findsOneWidget);
    _expectSpotlightOn(tester, find.byKey(const Key('save-initial-scans')));

    await _tapNext(tester);
    expect(find.byKey(_tooltip), findsNothing);
    expect(storage.values[SkinTutorialStage.collection], isTrue);
    expect(storage.values[SkinTutorialStage.collectionBaseline], isNull);

    // Setelah ditutup, tombol kamera berfungsi seperti biasa.
    await tester.tap(find.byKey(const Key('add-initial-scan')));
    await tester.pumpAndSettle();
    expect(captures, 1);
    expect(find.byKey(_tooltip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fase baseline di layar kecil: foto, ringkasan, simpan',
      (tester) async {
    _useScreen(tester, const Size(320, 568));
    storage.values[SkinTutorialStage.collection] = true;
    await _pumpCollection(
      tester,
      sessions: [SkinDemoData.forPhoto(_png), SkinDemoData.forPhoto(_png)],
    );

    expect(find.text('Langkah 1 dari 3'), findsOneWidget);
    expect(find.textContaining('masih bisa menambah'), findsOneWidget);
    _expectSpotlightOn(tester, find.byKey(const Key('initial-scan-1')));

    await _tapNext(tester);
    expect(find.text('Ringkasan baseline'), findsOneWidget);
    expect(find.textContaining('dari 2 foto'), findsOneWidget);
    // Ringkasan ada di bawah daftar: halaman digulir sampai terlihat.
    _expectSpotlightOn(tester, find.text('Rata-rata Hasil'));
    // Sorotan tidak meluas ke tombol simpan di bilah bawah.
    expect(
      tester.getRect(find.byKey(_spotlight)).bottom,
      lessThan(tester.getRect(find.byKey(const Key('save-initial-scans'))).top),
    );

    await _tapNext(tester);
    expect(find.textContaining('Riwayat dan Skin Journey'), findsOneWidget);
    _expectSpotlightOn(tester, find.byKey(const Key('save-initial-scans')));

    // Kembali ke langkah foto di atas tetap akurat setelah digulir.
    await tester.tap(find.byKey(const Key('tutorial-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tutorial-back')));
    await tester.pumpAndSettle();
    _expectSpotlightOn(tester, find.byKey(const Key('initial-scan-1')));

    await tester.tap(find.byKey(_skip));
    await tester.pumpAndSettle();
    expect(find.byKey(_tooltip), findsNothing);
    expect(storage.values[SkinTutorialStage.collectionBaseline], isTrue);
    // Tombol simpan tetap aktif dan tidak tersentuh tutorial.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save-initial-scans')))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('fase baseline muncul saat foto berubah, bukan saat dibuka',
      (tester) async {
    _useScreen(tester);
    // Fase baseline sudah dilihat, fase awal belum: menghapus satu-satunya
    // foto membuat halaman kosong, dan fase awal tampil setelah rebuild.
    storage.values[SkinTutorialStage.collectionBaseline] = true;
    await _pumpCollection(tester, sessions: [SkinDemoData.forPhoto(_png)]);
    expect(find.byKey(_tooltip), findsNothing);

    await tester.tap(find.byKey(const Key('remove-initial-scan-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('initial-scan-empty')), findsOneWidget);
    expect(find.text('Tambah 1-3 foto'), findsOneWidget);
    await tester.tap(find.byKey(_skip));
    await tester.pumpAndSettle();
    expect(storage.values[SkinTutorialStage.collection], isTrue);
  });

  testWidgets('tidak tampil bila kedua fase sudah dilihat', (tester) async {
    _useScreen(tester);
    storage.seeAll();
    await _pumpCollection(tester);
    expect(find.byKey(_tooltip), findsNothing);
    await _pumpCollection(tester, sessions: [SkinDemoData.forPhoto(_png)]);
    expect(find.byKey(_tooltip), findsNothing);
  });

  testWidgets('tidak tampil saat foto sedang dianalisis', (tester) async {
    // Layar lebar: overlay analisis meluap dengan font tes di 390 px
    // (masalah lama yang juga membuat initial_scan_page_test gagal).
    _useScreen(tester, const Size(600, 900));
    await tester.pumpWidget(MaterialApp(
      theme: SkinTokens.theme(),
      home: SkinInitialScanPage(
        enableCamera: false,
        autoStartScan: true,
        capturePhoto: (_) async => _png,
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Menyusun hasil analisis...'), findsOneWidget);
    expect(find.byKey(_tooltip), findsNothing);
    expect(storage.values[SkinTutorialStage.collection], isNull);
    // Bersihkan halaman agar animasi analisis berhenti.
    await tester.pumpWidget(const SizedBox());
  });
}
