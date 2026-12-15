import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';

const _sixToEight = '6–8 minggu pemakaian rutin';

SkinJourneyStore _startJourney({
  String m01 = 'Ya',
  String m02 = 'Rutin',
}) {
  final store = SkinJourneyStore.instance;
  store.resetForTesting();
  store.beginNewJourney(name: 'Uji Perawatan');
  store.setTestingDate(DateTime(2026, 12, 15));
  store.saveQuestionnaire({
    'M01': m01,
    'M02': m02,
    'M03': 'Tidak',
    'M04': 'Tidak',
    'M05': 'Rutin',
    'M06': 'Tidak',
    'M07': 'Acne',
    if (m01 == 'Ya') ...{
      'regimen_name': 'Benzoyl peroxide',
      'regimen_class': 'Acne',
      'regimen_start': DateTime(2026, 12, 1).toIso8601String(),
    },
  }, photoConsent: true);
  store.addPhoto(
    Uint8List.fromList([1, 2, 3]),
    visualFindings: const ['Acne'],
    detectionCounts: const {'Acne': 12},
    modelConnected: true,
    quality: 'pass',
    modelVersion: 'uji',
  );
  return store;
}

void _checkin(SkinJourneyStore store, String care,
    {DateTime? careDate, String careNote = ''}) {
  store.setTestingDate(DateTime(2026, 12, 22));
  store.saveDraftQuiz({'Acne': 'Sama'}, care, 'Tidak',
      careDate: careDate, careNote: careNote);
  expect(store.confirmCheckin(), isTrue);
}

List<String> _notes(SkinJourneyStore store, int week) =>
    store.timeline.content('Acne', week).notes;

void main() {
  test('tanpa check-in, hitungan perawatan memakai tanggal dari kuis awal', () {
    final store = _startJourney();
    // 12 Jan = 6 minggu sejak 1 Des.
    expect(_notes(store, 4), contains(contains(_sixToEight)));
  });

  test('perawatan "Berubah" memulai hitungan baru dari tanggal perubahan', () {
    final store = _startJourney();
    _checkin(store, 'Berubah',
        careDate: DateTime(2026, 12, 22), careNote: 'Adapalene');

    // 12 Jan baru 3 minggu sejak 22 Des: pesan 6–8 minggu tidak muncul.
    expect(_notes(store, 4), isNot(contains(contains(_sixToEight))));
    // 2 Feb = 6 minggu sejak 22 Des: pesan muncul lagi.
    expect(_notes(store, 7), contains(contains(_sixToEight)));
    // Catatan perawatan tampil di minggu check-in.
    expect(
        _notes(store, 1),
        contains(
            'Perawatan baru: Adapalene, mulai 22 Desember 2026. Hitungan minggu perawatan dimulai lagi dari tanggal ini.'));
  });

  test('"Berubah" tanpa tanggal memakai tanggal check-in', () {
    final store = _startJourney();
    _checkin(store, 'Berubah');
    expect(store.timeline.regimenAt(DateTime(2027, 1, 5))!.start,
        DateTime(2026, 12, 22));
  });

  test('perawatan "Tidak" menghentikan pesan minggu perawatan', () {
    final store = _startJourney();
    _checkin(store, 'Tidak');
    expect(_notes(store, 4), isNot(contains(contains(_sixToEight))));
    expect(_notes(store, 7), isNot(contains(contains(_sixToEight))));
  });

  test('M02 belum rutin memunculkan pesan di awal pemantauan', () {
    final store = _startJourney(m02: 'Kadang');
    expect(_notes(store, 0), contains(contains('belum dipakai rutin')));
  });

  test('M02 rutin atau tanpa perawatan tidak memunculkan pesan M02', () {
    var store = _startJourney(m02: 'Rutin');
    expect(_notes(store, 0), isNot(contains(contains('7 hari terakhir'))));
    store = _startJourney(m01: 'Tidak', m02: 'Tidak');
    expect(_notes(store, 0), isNot(contains(contains('7 hari terakhir'))));
  });
}
