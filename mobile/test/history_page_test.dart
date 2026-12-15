import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/cache/local_cache.dart';
import 'package:skinsight/features/history/data/skin_history_repository.dart';
import 'package:skinsight/features/history/presentation/skin_history_page.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/scan/models/skin_analysis.dart';
import 'package:skinsight/main.dart';

import 'test_helpers.dart';

final _today = DateTime.now();
final _older = DateTime(_today.year, _today.month - 2, 10, 9);

SkinAnalysis _scan(String id, DateTime at, List<String> findings) =>
    SkinAnalysis(
      id: id,
      analyzedAt: at,
      score: 0,
      oil: 0,
      pores: 0,
      acne: 0,
      redness: 0,
      title: 'Temuan: ${findings.join(', ')}',
      skinType: 'Combination',
      visualFindings: findings,
      modelConnected: true,
      detectionCounts: {for (final f in findings) f: 2},
      modelVersion: 'uji',
    );

/// Isi riwayat lewat cache lokal, jalur yang sama dengan saat aplikasi dibuka
/// ulang, supaya tanggal scan bisa ditentukan.
Future<void> _seedHistory(List<SkinAnalysis> scans) async {
  final tmp = await Directory.systemTemp.createTemp('skinsight_history_test');
  LocalCache.instance.overrideRoot = tmp;
  LocalCache.instance.useUser('uji-riwayat');
  await LocalCache.instance.writeJson('scan_history', {
    'pending': <String>[],
    'records': [for (final s in scans) s.toApiJson(quality: 'pass')],
  });
  await SkinHistoryRepository.instance.loadFromCache();
  await LocalCache.instance.clearUser();
  LocalCache.instance.overrideRoot = null;
  if (await tmp.exists()) await tmp.delete(recursive: true);
}

void _useScreen(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _openHistory(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SkinHistoryPage()));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final history = SkinHistoryRepository.instance;

  setUp(() async {
    history.clearLocal();
    SkinJourneyStore.instance.resetForTesting();
    await _seedHistory([
      _scan('scan-baru', _today, const ['Acne']),
      _scan('scan-lama', _older, const ['Redness']),
    ]);
  });

  tearDown(() {
    history.clearLocal();
    SkinJourneyStore.instance.resetForTesting();
  });

  for (final size in const [Size(320, 568), Size(390, 844)]) {
    testWidgets('riwayat tampil rapi di lebar ${size.width.toInt()}px',
        (tester) async {
      _useScreen(tester, size);
      await _openHistory(tester);

      expect(find.text('Riwayat Kulit'), findsOneWidget);
      expect(find.text('Aktivitas yang tercatat'), findsOneWidget);
      expect(find.text('Jerawat'), findsOneWidget);
      expect(find.text('Kemerahan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('riwayat kosong menampilkan ajakan menyimpan scan',
      (tester) async {
    history.clearLocal();
    _useScreen(tester);
    await _openHistory(tester);

    expect(find.text('Belum ada aktivitas'), findsOneWidget);
  });

  testWidgets('tombol Lihat semua di Home membuka halaman riwayat',
      (tester) async {
    _useScreen(tester);
    await tester.pumpWidget(const SkinSightApp());
    await tester.pumpAndSettle();
    await enterHome(tester);
    final seeAll = find.byKey(const Key('home-see-all-history'));
    await tester.scrollUntilVisible(seeAll, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(seeAll);
    await tester.pumpAndSettle();
    await tester.tap(seeAll);
    await tester.pumpAndSettle();

    expect(find.text('Riwayat Kulit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('urutan bisa dibalik dari terbaru ke terlama', (tester) async {
    _useScreen(tester);
    await _openHistory(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;

    expect(top('Jerawat'), lessThan(top('Kemerahan')));

    await tester.tap(find.byKey(const Key('history-sort-toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Terlama'), findsOneWidget);
    expect(top('Kemerahan'), lessThan(top('Jerawat')));
  });

  // Hapus skip setelah bug diperbaiki.
  group('Bug diketahui', () {
    testWidgets('urutan check-in ikut dibalik bersama scan', (tester) async {
      history.clearLocal();
      final store = SkinJourneyStore.instance;
      store.beginNewJourney(name: 'Uji Urutan');
      store.finalizeCurrentJourney('Uji Urutan');
      for (final date in [DateTime(2026, 10, 8, 9), DateTime(2026, 10, 15, 9)]) {
        store.checkins.add(JourneyCheckin(
          date: date,
          dueDate: date,
          perClass: const {'Acne': 'Sama'},
          treatment: 'Ya',
          irritation: 'Tidak',
          photoIds: const [],
        ));
      }
      _useScreen(tester);
      await _openHistory(tester);
      double top(String text) =>
          tester.getTopLeft(find.textContaining(text)).dy;

      expect(top('15 Okt'), lessThan(top('8 Okt')));
      await tester.tap(find.byKey(const Key('history-sort-toggle')));
      await tester.pumpAndSettle();
      expect(top('8 Okt'), lessThan(top('15 Okt')));
    });
  }, skip: 
      'Di halaman Riwayat, tombol Terbaru/Terlama hanya mengurutkan scan. '
      'Daftar check-in tidak ikut berubah urutan.');

  testWidgets('filter tanggal hanya menampilkan scan hari itu',
      (tester) async {
    _useScreen(tester);
    await _openHistory(tester);
    await tester.tap(find.byKey(const Key('history-filter-date')));
    await tester.pumpAndSettle();

    expect(find.text('Pilih tanggal scan'), findsOneWidget);
    await tester.tap(find.text('Pilih')); // tanggal awal = hari ini
    await tester.pumpAndSettle();

    expect(find.text('Jerawat'), findsOneWidget);
    expect(find.text('Kemerahan'), findsNothing);

    await tester.tap(find.byKey(const Key('clear-history-filter')));
    await tester.pumpAndSettle();
    expect(find.text('Kemerahan'), findsOneWidget);
  });

  testWidgets('detail riwayat memakai halaman hasil tanpa tombol simpan',
      (tester) async {
    _useScreen(tester);
    await _openHistory(tester);
    await tester.tap(find.byKey(const Key('history-detail-scan-baru')));
    await tester.pumpAndSettle();

    expect(find.text('Hasil Analisis'), findsOneWidget);
    expect(find.byKey(const Key('result-finding-Acne')), findsOneWidget);
    expect(find.byKey(const Key('save-result')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('repository menyaring scan berdasarkan tanggal', () async {
    final records = await history.fetchHistory(date: _older);

    expect(records, hasLength(1));
    expect(records.single.id, 'scan-lama');
  });

  test('scan yang dihapus hilang dari riwayat', () async {
    await history.delete('scan-baru');
    expect(history.records.map((r) => r.id), ['scan-lama']);
  });
}
