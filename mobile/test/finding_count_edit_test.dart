import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skinsight/core/api/api_client.dart';
import 'package:skinsight/core/cache/local_cache.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/history/data/skin_history_repository.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/scan/data/finding_counts.dart';
import 'package:skinsight/features/scan/models/skin_analysis.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/features/scan/presentation/skin_result_page.dart';

import 'support/skin_demo_data.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

final _store = SkinJourneyStore.instance;
final _history = SkinHistoryRepository.instance;

Future<SkinAnalysis> _saveScan({int acne = 44}) => _history.saveLatest(
      _png,
      findings: const ['Acne'],
      skinType: 'Dry',
      modelConnected: true,
      detectionCounts: {'Acne': acne, 'PIH': 0, 'Redness': 0},
      modelVersion: 'uji',
      quality: 'pass',
    );

Future<void> _open(WidgetTester tester, Widget page,
    {Size size = const Size(390, 844), double textScale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: SkinTokens.theme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: page,
  ));
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _edit(WidgetTester tester, String name, String value) async {
  await _tapKey(tester, 'result-edit-count-$name');
  await tester.enterText(find.byKey(const Key('finding-count-field')), value);
  await tester.pumpAndSettle();
  await _tapKey(tester, 'finding-count-save');
}

void main() {
  tearDown(() {
    _store.resetForTesting();
    _history.clearLocal();
  });

  test('angka baru dipakai, hasil scan asli tetap tersimpan', () {
    final scan = SkinDemoData.forPhoto(_png); // Acne 4, Wrinkle 0
    final edited = scan.withCount('Acne', 9).withCount('Acne', 12);
    expect(edited.detectionCounts['Acne'], 12);
    expect(edited.scannedCount('Acne'), 4);
    expect(edited.isCountEdited('Acne'), isTrue);
    expect(edited.isCountEdited('PIH'), isFalse);

    final removed = edited.withCount('Acne', 0);
    expect(removed.visualFindings, isNot(contains('Acne')));
    expect(removed.withCount('Acne', 4).visualFindings, scan.visualFindings);
    expect(removed.withCount('Acne', 4).isCountEdited('Acne'), isFalse);
    expect(scan.withCount('Wrinkle', 2).visualFindings.last, 'Wrinkle');
    expect(scan.withCount('Acne', 5000).detectionCounts['Acne'],
        maxFindingCount);

    final restored = SkinAnalysis.fromApiJson(
        jsonDecode(jsonEncode(edited.toApiJson())) as Map<String, dynamic>);
    expect(restored.detectionCounts['Acne'], 12);
    expect(restored.scannedCount('Acne'), 4);
  });

  test('riwayat dan foto journey dari simpanan yang sama saling terhubung', () {
    const scan = 'scan-1765766175000000';
    expect(
        savedTogether(scan, const [
          'photo-1765766175900000-2',
          'photo-1765766175000900-1',
          'photo-1765769999000000-3',
        ]),
        'photo-1765766175000900-1');
    expect(savedTogether(scan, const ['photo-1765766179000000-1']), isNull);
    expect(savedTogether('scan-ab12cd34ef56', const [scan]), isNull);
  });

  test('mengubah dari riwayat ikut mengubah grafik dan timeline', () async {
    _store.beginNewJourney(name: 'Uji');
    final record = await _saveScan();
    expect(_store.metricHistory('Acne').single.value, 44);

    await _history.setFindingCount(record.id, 'Acne', 2);
    expect(_history.records.single.detectionCounts['Acne'], 2);
    expect(_store.photos.single.detectionCounts['Acne'], 2);
    expect(_store.photos.single.scannedCounts!['Acne'], 44);
    expect(_store.metricHistory('Acne').single.value, 2);
    expect(_store.timeline.tracks['Acne']!.latestValue, 2);

    await _history.setFindingCount(record.id, 'PIH', 3);
    expect(_store.trackedConditions, ['Acne', 'PIH']);

    await _history.setFindingCount(record.id, 'Acne', 0);
    expect(_store.trackedConditions, ['PIH']);
    expect(_store.timeline.tracks.containsKey('Acne'), isFalse);
    expect(_history.records.single.title, 'Temuan: PIH');
  });

  test('mengubah dari foto journey ikut mengubah riwayat, juga saat perjalanan lain aktif',
      () async {
    _store.beginNewJourney(name: 'Pertama');
    await _saveScan();
    final photo = _store.photos.single;
    _store.beginNewJourney(name: 'Kedua');
    await _history.setFindingCount(photo.id, 'Acne', 7);
    expect(_history.records.single.detectionCounts['Acne'], 7);
    expect(_store.photos, isEmpty);
    expect(_store.allPhotoIds, contains(photo.id));
  });

  test('foto draft check-in bisa diubah', () async {
    _store.beginNewJourney(name: 'Uji');
    _store.stageAnalysis(SkinDemoData.forPhoto(_png));
    await _history.setFindingCount(
        _store.pendingPhotos.single.id, 'Acne', 8);
    expect(_store.pendingPhotos.single.detectionCounts['Acne'], 8);
    expect(_store.pendingPhotos.single.scannedCounts!['Acne'], 4);
  });

  testWidgets('halaman hasil tersimpan: ubah, kembalikan, nolkan, tambah',
      (tester) async {
    _store.beginNewJourney(name: 'Uji');
    final record = (await tester.runAsync(_saveScan))!;
    await _open(tester, SkinResultPage(analysis: record, archived: true));

    await _edit(tester, 'Acne', '30');
    expect(find.text('30 titik'), findsOneWidget);
    expect(find.text('Diubah · hasil scan 44'), findsOneWidget);
    expect(_history.records.single.detectionCounts['Acne'], 30);

    // Tombol kurang, lalu kembali ke hasil scan.
    await _tapKey(tester, 'result-edit-count-Acne');
    await _tapKey(tester, 'finding-count-minus');
    await _tapKey(tester, 'finding-count-save');
    expect(_history.records.single.detectionCounts['Acne'], 29);
    await _tapKey(tester, 'result-edit-count-Acne');
    await _tapKey(tester, 'finding-count-reset');
    await _tapKey(tester, 'finding-count-save');
    expect(find.text('44 titik'), findsOneWidget);
    expect(find.textContaining('Diubah'), findsNothing);

    // Nol: pindah ke daftar "tidak terdeteksi", tetap bisa diisi lagi.
    await _edit(tester, 'Acne', '0');
    expect(find.byKey(const ValueKey('result-finding-Acne')), findsNothing);
    expect(find.text('Tidak ada temuan pada sesi ini.'), findsOneWidget);
    await _tapKey(tester, 'result-add-finding-Acne');
    await tester.enterText(find.byKey(const Key('finding-count-field')), '5');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'finding-count-save');
    expect(find.text('5 titik'), findsOneWidget);
    expect(_store.photos.single.detectionCounts['Acne'], 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kolom kosong tidak bisa disimpan; menutup lembar tidak mengubah',
      (tester) async {
    _store.beginNewJourney(name: 'Uji');
    final record = (await tester.runAsync(_saveScan))!;
    await _open(tester, SkinResultPage(analysis: record, archived: true));
    await _tapKey(tester, 'result-edit-count-Acne');
    await tester.enterText(find.byKey(const Key('finding-count-field')), '');
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('finding-count-save')))
            .onPressed,
        isNull);
    await tester.tapAt(const Offset(195, 10));
    await tester.pumpAndSettle();
    expect(_history.records.single.detectionCounts['Acne'], 44);
    expect(_history.records.single.scannedCounts, isNull);
  });

  testWidgets('hasil baru: angka yang diubah ikut tersimpan', (tester) async {
    _store
      ..beginNewJourney(name: 'Uji')
      ..consent = true;
    await _open(tester, SkinResultPage(analysis: SkinDemoData.forPhoto(_png)));
    // Lewati tutorial bila tampil.
    final skip = find.text('Lewati');
    if (skip.evaluate().isNotEmpty) {
      await tester.tap(skip.first);
      await tester.pumpAndSettle();
    }
    await _edit(tester, 'Acne', '11');
    expect(_history.records, isEmpty);
    await tester.tap(find.byKey(const Key('save-result')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_history.records.single.detectionCounts['Acne'], 11);
    expect(_history.records.single.scannedCount('Acne'), 4);
    expect(_store.photos.single.detectionCounts['Acne'], 11);
    expect(_store.photos.single.scannedCounts!['Acne'], 4);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('kumpulan foto awal: rata-rata mengikuti angka yang diubah',
      (tester) async {
    _store
      ..resetForTesting()
      ..beginNewJourney()
      ..consent = true;
    await _open(
        tester,
        SkinInitialScanPage(
          enableCamera: false,
          initialSessions: [
            SkinDemoData.forPhoto(_png), // Acne 4
            SkinDemoData.forPhoto(_png), // Acne 4
          ],
        ));
    final list = find
        .descendant(
          of: find.byKey(const Key('initial-scan-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    final card = find.byKey(const ValueKey('open-initial-scan-1'));
    await tester.scrollUntilVisible(card, 150, scrollable: list);
    await _tapKey(tester, 'open-initial-scan-1');
    await _edit(tester, 'Acne', '20');
    await _edit(tester, 'Acne', '10');
    await _tapKey(tester, 'result-back');
    final average = find.byKey(const ValueKey('initial-average-Acne'));
    await tester.scrollUntilVisible(average, 150, scrollable: list);
    expect(find.descendant(of: average, matching: find.text('7')),
        findsOneWidget); // (10 + 4) / 2
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(844, 390)]) {
    testWidgets(
        'tanpa overflow di ${size.width.toInt()}x${size.height.toInt()} dengan teks besar',
        (tester) async {
      var analysis = SkinDemoData.forPhoto(_png);
      for (final name in analysis.visualFindings) {
        analysis = analysis.withCount(name, 999);
      }
      await _open(tester, SkinResultPage(analysis: analysis, archived: true),
          size: size, textScale: 1.3);
      await _tapKey(tester, 'result-edit-count-Dark Circle');
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('finding-count-save')));
    });
  }

  group('sinkronisasi', () {
    late Directory tmp;
    late ApiClient original;
    late Map<String, Map<String, dynamic>> records;
    late bool online;
    Future<void> Function()? beforeHistoryResponse;
    Completer<void>? holdPost;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('skinsight_counts');
      LocalCache.instance
        ..overrideRoot = tmp
        ..useUser('user-a');
      original = ApiClient.instance;
      records = {};
      online = true;
      beforeHistoryResponse = null;
      holdPost = null;
      ApiClient.instance = ApiClient(
        baseUrl: 'http://localhost',
        tokenProvider: () => 'token-uji',
        client: MockClient((request) async {
          if (!online) return http.Response('{"detail":"mati"}', 503);
          final path = request.url.path;
          if (path.endsWith('/scan/records')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final hold = holdPost;
            holdPost = null;
            await hold?.future;
            records[body['id'] as String] = body;
            return http.Response('{}', 201);
          }
          if (path.contains('/scan/history/')) {
            records.remove(request.url.pathSegments.last);
            return http.Response('{}', 200);
          }
          if (path.endsWith('/scan/history')) {
            final body = jsonEncode(
                {'items': records.values.toList(), 'total': records.length});
            await beforeHistoryResponse?.call();
            return http.Response(body, 200);
          }
          return http.Response('{}', 200);
        }),
      );
      _store.beginNewJourney(name: 'Uji');
    });

    tearDown(() async {
      _store.resetForTesting();
      ApiClient.instance = original;
      await LocalCache.instance.writeJson('selesai', const {});
      await LocalCache.instance.clearUser();
      LocalCache.instance.overrideRoot = null;
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    int? server(String id) =>
        ((records[id]!['detection_counts'] as Map)['Acne'] as num?)?.toInt();
    int? local() => _history.records.single.detectionCounts['Acne'];

    test('tersimpan ke akun dan terbaca lagi setelah login ulang', () async {
      final id = (await _saveScan()).id;
      await _history.setFindingCount(id, 'Acne', 10);
      expect(server(id), 10);
      _history.clearLocal();
      await _history.pullFromServer();
      expect(local(), 10);
      expect(_history.records.single.scannedCount('Acne'), 44);
    });

    test('diubah saat offline: tidak tertimpa server dan dikirim ulang',
        () async {
      final id = (await _saveScan()).id;
      online = false;
      await _history.setFindingCount(id, 'Acne', 10);
      expect(server(id), 44);
      online = true;
      await _history.pullFromServer();
      expect(local(), 10);
      await _history.flushPending();
      expect(server(id), 10);
    });

    test('diubah saat riwayat sedang ditarik: tidak kembali ke angka lama',
        () async {
      final id = (await _saveScan()).id;
      beforeHistoryResponse = () => _history.setFindingCount(id, 'Acne', 10);
      await _history.pullFromServer();
      expect(local(), 10);
      expect(server(id), 10);
    });

    test('beberapa perubahan beruntun: yang terakhir menang', () async {
      final id = (await _saveScan()).id;
      final hold = holdPost = Completer<void>();
      final first = _history.setFindingCount(id, 'Acne', 10);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = _history.setFindingCount(id, 'Acne', 3);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      hold.complete();
      await Future.wait([first, second]);
      expect(server(id), 3);
      expect(local(), 3);
    });

    test('dihapus saat perubahan masih dikirim: tidak muncul lagi', () async {
      final id = (await _saveScan()).id;
      final hold = holdPost = Completer<void>();
      final edit = _history.setFindingCount(id, 'Acne', 10);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final delete = _history.delete(id);
      hold.complete();
      await Future.wait([edit, delete]);
      expect(records, isEmpty);
      expect(_history.records, isEmpty);
    });
  });
}
