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
import 'package:skinsight/features/history/presentation/skin_history_page.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/profile/models/profile_data.dart';
import 'package:skinsight/features/scan/data/skin_type_choice.dart';
import 'package:skinsight/features/scan/presentation/skin_initial_scan_page.dart';
import 'package:skinsight/features/scan/presentation/skin_result_page.dart';

import 'support/skin_demo_data.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

final _store = SkinJourneyStore.instance;
final _choice = SkinTypeChoice.instance;

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// Backend tiruan yang menyimpan satu profil.
class _Server {
  String? skinType;
  bool online = true;
  final puts = <String?>[];

  /// Dijalankan setelah server membaca profil, sebelum jawabannya sampai.
  Future<void> Function()? beforeSyncResponse;

  ApiClient get client => ApiClient(
        baseUrl: 'http://localhost',
        tokenProvider: () => 'token-uji',
        client: MockClient((request) async {
          if (!online) return http.Response('{"detail":"mati"}', 503);
          if (request.url.path.endsWith('/users/me')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            puts.add(skinType = body['dominant_skin_type'] as String?);
          }
          final body = jsonEncode({
            'id': 'user-a',
            'email': 'uji@example.com',
            'full_name': 'Uji',
            'dominant_skin_type': skinType,
          });
          if (request.url.path.endsWith('/users/sync')) {
            await beforeSyncResponse?.call();
          }
          return http.Response(body, 200);
        }),
      );
}

void main() {
  tearDown(() {
    ProfileData.syncTarget.clearLocal();
    _store.resetForTesting();
    SkinHistoryRepository.instance.clearLocal();
  });

  test('tanpa pilihan memakai hasil scan; nilai tak dikenal diabaikan', () {
    expect(_choice.resolve('Dry'), 'Dry');
    expect(_choice.resolve(null), isNull);
    _choice.apply('Sensitif');
    expect(_choice.value, isNull);
    _choice.apply('Oily');
    expect(_choice.resolve('Dry'), 'Oily');
  });

  test('tips timeline mengikuti pilihan, hasil scan dan jadwal tetap', () {
    _store.beginNewJourney(name: 'Uji');
    _store.addPhoto(_png,
        visualFindings: const ['Acne'],
        detectionCounts: const {'Acne': 3},
        skinType: 'Dry',
        modelConnected: true,
        quality: 'pass',
        modelVersion: 'uji');
    String notes() => _store.timeline.content('Acne', 0).notes.join('\n');
    final weeks = _store.timeline.tracks['Acne']!.horizon;
    expect(notes(), contains('cenderung kering'));

    _choice.apply('Oily');
    expect(notes(), contains('cenderung berminyak'));
    expect(notes(), isNot(contains('cenderung kering')));
    expect(_store.photos.single.skinType, 'Dry');
    expect(_store.timeline.tracks['Acne']!.horizon, weeks);

    _choice.apply(null);
    expect(notes(), contains('cenderung kering'));
  });

  testWidgets('halaman hasil: ganti jenis kulit lalu kembali ke hasil scan',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: SkinTokens.theme(),
      home: SkinResultPage(
          analysis: SkinDemoData.forPhoto(_png), archived: true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('ESTIMASI JENIS KULIT'), findsOneWidget);

    await _tapKey(tester, 'result-change-skin-type');
    expect(find.text('Pilih jenis kulitmu'), findsOneWidget);
    expect(find.text('Hasil scan ini: Kering'), findsOneWidget);
    await _tapKey(tester, 'skin-type-option-Oily');

    expect(find.text('JENIS KULIT PILIHANMU'), findsOneWidget);
    expect(find.text('Jenis kulit: Berminyak'), findsOneWidget);
    expect(find.text('Hasil scan: Kering'), findsOneWidget);

    await _tapKey(tester, 'result-change-skin-type');
    await _tapKey(tester, 'skin-type-option-scan');
    expect(find.text('ESTIMASI JENIS KULIT'), findsOneWidget);
    expect(find.text('Jenis kulit: Kering'), findsOneWidget);
    expect(find.byKey(const Key('result-scanned-skin-type')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('menutup lembar pilihan tidak mengubah apa pun', (tester) async {
    _phone(tester);
    _choice.apply('Normal');
    await tester.pumpWidget(MaterialApp(
      theme: SkinTokens.theme(),
      home: SkinResultPage(
          analysis: SkinDemoData.forPhoto(_png), archived: true),
    ));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'result-change-skin-type');
    await tester.tapAt(const Offset(195, 10));
    await tester.pumpAndSettle();
    expect(find.text('Pilih jenis kulitmu'), findsNothing);
    expect(_choice.value, 'Normal');
  });

  testWidgets('kumpulan foto awal: jenis kulit rata-rata bisa diganti',
      (tester) async {
    _phone(tester);
    _store
      ..resetForTesting()
      ..beginNewJourney()
      ..consent = true;
    await tester.pumpWidget(MaterialApp(
      theme: SkinTokens.theme(),
      home: SkinInitialScanPage(
        enableCamera: false,
        initialSessions: [SkinDemoData.forPhoto(_png)],
      ),
    ));
    await tester.pumpAndSettle();
    final change = find.byKey(const Key('initial-change-skin-type'));
    await tester.scrollUntilVisible(change, 150,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('initial-scan-list')),
              matching: find.byType(Scrollable),
            )
            .first);
    await _tapKey(tester, 'initial-change-skin-type');
    await _tapKey(tester, 'skin-type-option-Combination');
    expect(
      tester
          .widget<Text>(find.byKey(const Key('initial-average-skin-type')))
          .data,
      'Kombinasi',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('riwayat langsung mengikuti pilihan', (tester) async {
    _phone(tester);
    await SkinHistoryRepository.instance.saveLatest(null,
        findings: const ['Acne'], skinType: 'Dry', modelConnected: true);
    await tester.pumpWidget(MaterialApp(
        theme: SkinTokens.theme(), home: const SkinHistoryPage()));
    await tester.pumpAndSettle();
    expect(find.text('Kering'), findsOneWidget);

    _choice.apply('Oily');
    await tester.pumpAndSettle();
    expect(find.text('Berminyak'), findsOneWidget);
    expect(
        SkinHistoryRepository.instance.records.single.skinType, 'Dry');
  });

  group('penyimpanan ke akun', () {
    late Directory tmp;
    late _Server server;
    late ApiClient original;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('skinsight_skin_type');
      LocalCache.instance
        ..overrideRoot = tmp
        ..useUser('user-a');
      original = ApiClient.instance;
      server = _Server();
      ApiClient.instance = server.client;
    });

    tearDown(() async {
      ApiClient.instance = original;
      // Tunggu antrean tulis cache habis sebelum foldernya dihapus.
      await LocalCache.instance.writeJson('selesai', const {});
      await LocalCache.instance.clearUser();
      LocalCache.instance.overrideRoot = null;
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    Future<void> pull() => ProfileData.syncTarget.pullFromServer();

    test('tersimpan, terbaca lagi setelah login ulang, bisa dihapus', () async {
      await ProfileData.chooseSkinType('Oily');
      expect(server.skinType, 'Oily');

      ProfileData.syncTarget.clearLocal();
      expect(_choice.value, isNull);
      await pull();
      expect(_choice.value, 'Oily');

      await ProfileData.chooseSkinType(null);
      expect(server.puts, ['Oily', null]);
      await pull();
      expect(_choice.value, isNull);
    });

    test('gagal terkirim: tetap dipakai dan dikirim ulang saat sinkron',
        () async {
      server
        ..skinType = 'Dry'
        ..online = false;
      await ProfileData.chooseSkinType('Oily');
      expect(_choice.value, 'Oily');
      expect(server.skinType, 'Dry');

      server.online = true;
      await pull();
      expect(_choice.value, 'Oily');
      expect(server.skinType, 'Oily');
      expect(ProfileData.remoteProfile!['pending_skin_type'], isNot(true));
    });

    test('pilihan saat profil sedang ditarik tidak tertimpa data lama',
        () async {
      server
        ..skinType = 'Dry'
        ..beforeSyncResponse = () => ProfileData.chooseSkinType('Normal');
      await pull();
      expect(_choice.value, 'Normal');
      expect(server.skinType, 'Normal');
    });

    test('dua pilihan beruntun: yang terakhir yang tersimpan', () async {
      final first = ProfileData.chooseSkinType('Oily');
      final second = ProfileData.chooseSkinType('Combination');
      await Future.wait([first, second]);
      expect(server.skinType, 'Combination');
      expect(_choice.value, 'Combination');
    });

    test('pulih dari cache HP saat offline', () async {
      server.online = false;
      await ProfileData.chooseSkinType('Normal');
      await LocalCache.instance.writeJson('selesai', const {});
      ProfileData.syncTarget.clearLocal();
      await (ProfileData.syncTarget as LocalCacheable).loadFromCache();
      expect(_choice.value, 'Normal');
    });
  });
}
