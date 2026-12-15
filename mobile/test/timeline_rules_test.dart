import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';

final _store = SkinJourneyStore.instance;
final _start = DateTime(2026, 10, 1);

void _scan(DateTime date, Map<String, int> counts, {String? skinType}) {
  _store.setTestingDate(date);
  _store.addPhoto(
    Uint8List.fromList([1, 2, 3]),
    visualFindings: [
      for (final e in counts.entries)
        if (e.value > 0) e.key,
    ],
    detectionCounts: counts,
    skinType: skinType,
    modelConnected: true,
    quality: 'pass',
    modelVersion: 'uji',
  );
}

void _baseline(
  Map<String, int> counts, {
  Map<String, String> answers = const {},
  String? skinType,
}) {
  _store.resetForTesting();
  _store.beginNewJourney(name: 'Uji Aturan');
  _store.saveQuestionnaire({
    'M01': 'Tidak',
    'M02': 'Tidak memakai',
    'M03': 'Tidak',
    'M04': 'Tidak',
    'M05': 'Rutin',
    'M06': 'Tidak',
    'M07': 'Belum yakin',
    ...answers,
  }, photoConsent: true);
  _scan(_start, counts, skinType: skinType);
}

void _checkin(DateTime date, Map<String, String> perClass,
    {String irritation = 'Tidak',
    Map<String, Map<String, String>> followups = const {}}) {
  _store.setTestingDate(date);
  _store.saveDraftQuiz(perClass, 'Ya', irritation, followups: followups);
  expect(_store.confirmCheckin(), isTrue);
}

List<String> _notes(String name, int week) =>
    _store.timeline.content(name, week).notes;

void main() {
  tearDown(_store.resetForTesting);

  // (kondisi, jumlah temuan, lama pemantauan dalam minggu)
  const bands = <(String, int, int)>[
    ('Acne', 1, 4),
    ('Acne', 4, 4),
    ('Acne', 5, 8),
    ('Acne', 9, 8),
    ('Acne', 10, 12),
    ('PIH', 1, 8),
    ('PIH', 5, 8),
    ('PIH', 6, 12),
    ('PIH', 11, 12),
    ('PIH', 12, 24),
    ('Dark Circle', 1, 4),
    ('Dark Circle', 2, 8),
    ('Dark Circle', 3, 12),
    ('Redness', 4, 4),
    ('Redness', 5, 8),
    ('Redness', 10, 12),
    ('Wrinkle', 3, 8),
    ('Wrinkle', 4, 12),
    ('Wrinkle', 8, 24),
  ];
  group('lama pemantauan', () {
    for (final (name, count, weeks) in bands) {
      test('$count $name dipantau $weeks minggu', () {
        _baseline({name: count});
        expect(_store.timeline.tracks[name]!.horizon, weeks);
      });
    }

    test('kondisi tanpa temuan tidak masuk timeline', () {
      _baseline({'Acne': 3, 'PIH': 0});
      expect(_store.timeline.tracks.keys, ['Acne']);
    });

    test('temuan bertambah banyak memperpanjang pemantauan', () {
      _baseline({'Acne': 3});
      _scan(DateTime(2026, 10, 8), {'Acne': 12});
      expect(_store.timeline.tracks['Acne']!.horizon, 12);
    });

    test('temuan berkurang tidak memotong pemantauan', () {
      _baseline({'Acne': 12});
      _scan(DateTime(2026, 10, 8), {'Acne': 2});
      expect(_store.timeline.tracks['Acne']!.horizon, 12);
    });
  });

  test('masalah pilihan pengguna (M07) ditampilkan lebih dulu', () {
    _baseline({'Acne': 3, 'PIH': 3, 'Redness': 3},
        answers: {'M07': 'Redness'});
    expect(_store.timeline.classesAt(0), ['Redness', 'Acne', 'PIH']);
  });

  group('jawaban kuis awal muncul di timeline', () {
    test('M03 iritasi berat menyarankan dokter', () {
      _baseline({'Acne': 3}, answers: {'M03': 'Sedang-berat'});
      expect(_notes('Acne', 0), contains(contains('Iritasimu cukup berat')));
      expect(_notes('Acne', 3),
          isNot(contains(contains('Iritasimu cukup berat'))));
    });

    test('M04 pernah bereaksi terhadap produk', () {
      _baseline({'Acne': 3}, answers: {'M04': 'Ya'});
      expect(_notes('Acne', 0), contains(contains('area kecil dulu')));
    });

    test('M05 sunscreen hanya untuk PIH dan Wrinkle', () {
      _baseline({'PIH': 3, 'Acne': 3}, answers: {'M05': 'Tidak'});
      expect(_notes('PIH', 0), contains(contains('Sunscreen belum rutin')));
      expect(_notes('Acne', 0),
          isNot(contains(contains('Sunscreen belum rutin'))));
    });

    test('M06 sedang dirawat dokter', () {
      _baseline({'Redness': 3}, answers: {'M06': 'Ya'});
      expect(_notes('Redness', 1), contains(contains('dirawat dokter')));
    });

    const skinTips = {
      'Dry': 'cenderung kering',
      'Oily': 'cenderung berminyak',
      'Combination': 'Kulit kombinasi',
      'Normal': 'Kulitmu normal',
    };
    for (final tip in skinTips.entries) {
      test('tips jenis kulit ${tip.key}', () {
        _baseline({'Acne': 3}, skinType: tip.key);
        expect(_notes('Acne', 0), contains(contains(tip.value)));
      });
    }
  });

  group('laporan check-in muncul di timeline', () {
    test('minggu yang sama dan minggu berikutnya', () {
      _baseline({'Acne': 12});
      _checkin(DateTime(2026, 10, 8), {'Acne': 'Memburuk'},
          irritation: 'Sedang-berat',
          followups: {
            'Acne': {'new_lesions': 'ya', 'pain_scars': 'ya'}
          });

      expect(
          _notes('Acne', 1),
          containsAll([
            'Laporanmu minggu ini: Memburuk.',
            'Kamu melaporkan jerawat baru. Hindari memencetnya.',
          ]));
      expect(
          _notes('Acne', 2),
          containsAll([
            contains('merasa kondisinya memburuk'),
            contains('pernah mengalami iritasi cukup berat'),
            contains('jerawat nyeri atau berbekas'),
          ]));
    });

    test('hanya satu check-in per minggu', () {
      _baseline({'Acne': 12});
      _checkin(DateTime(2026, 10, 8), {'Acne': 'Sama'});
      expect(_store.hasCheckinDue, isFalse);
      _store.saveDraftQuiz({'Acne': 'Sama'}, 'Ya', 'Tidak');
      expect(_store.confirmCheckin(), isFalse);
      expect(_store.checkins, hasLength(1));

      _store.setTestingDate(DateTime(2026, 10, 15));
      expect(_store.hasCheckinDue, isTrue);
    });
  });

  group('akhir pemantauan', () {
    test('bisa ditutup setelah dua scan bersih dan laporan tidak memburuk',
        () {
      _baseline({'Acne': 3});
      _scan(DateTime(2026, 10, 15), {'Acne': 0});
      expect(_store.timeline.canClose('Acne'), isFalse,
          reason: 'baru satu scan bersih');
      _scan(DateTime(2026, 10, 22), {'Acne': 0});
      expect(_store.timeline.canClose('Acne'), isFalse,
          reason: 'belum ada laporan');
      _checkin(DateTime(2026, 10, 22, 18), {'Acne': 'Membaik'});

      expect(_store.timeline.canClose('Acne'), isTrue);
      expect(_store.closeCondition('Acne'), isTrue);
      expect(_store.selectedJourneyStatus, JourneyStatus.completed);
    });

    test('iritasi berat mencegah penutupan', () {
      _baseline({'Acne': 3});
      _scan(DateTime(2026, 10, 15), {'Acne': 0});
      _scan(DateTime(2026, 10, 22), {'Acne': 0});
      _checkin(DateTime(2026, 10, 22, 18), {'Acne': 'Membaik'},
          irritation: 'Sedang-berat');
      expect(_store.timeline.canClose('Acne'), isFalse);
    });

    test('temuan masih ada di akhir siklus memperpanjang 4 minggu', () {
      _baseline({'Acne': 3});
      _scan(DateTime(2026, 10, 29), {'Acne': 3});
      expect(_store.timeline.tracks['Acne']!.horizon, 8);
    });

    test('tanpa data di akhir siklus, pemantauan menunggu review', () {
      _baseline({'Dark Circle': 2, 'Acne': 3});
      _store.setTestingDate(DateTime(2027, 3, 1));
      expect(_store.timeline.tracks['Acne']!.reviewState, 'pending');
    });
  });
}
