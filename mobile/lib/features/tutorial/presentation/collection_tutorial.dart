import 'package:flutter/widgets.dart';

import 'skin_coach_marks.dart';

/// Tutorial halaman Kumpulan Foto (jalur scan pertama), dua fase:
/// sebelum ada foto ([emptySteps]) dan setelah minimal satu foto
/// ([baselineSteps]). Status keduanya disimpan terpisah.
class CollectionTutorialTargets {
  final addCard = GlobalKey(debugLabel: 'tutorial-collection-add');
  final firstScan = GlobalKey(debugLabel: 'tutorial-collection-first-scan');
  final average = GlobalKey(debugLabel: 'tutorial-collection-average');
  final save = GlobalKey(debugLabel: 'tutorial-collection-save');

  List<SkinCoachMarkStep> emptySteps() => [
        SkinCoachMarkStep(
          target: addCard,
          radius: 28,
          title: 'Tambah 1-3 foto',
          body: 'Ambil hingga 3 foto dengan cahaya dan posisi wajah yang '
              'sama. Satu foto sudah cukup untuk mulai.',
        ),
        SkinCoachMarkStep(
          target: save,
          radius: 24,
          title: 'Simpan ke Journey',
          body: 'Aktif setelah ada minimal 1 foto. Hasilnya masuk Riwayat '
              'dan menjadi titik awal Skin Journey.',
        ),
      ];

  List<SkinCoachMarkStep> baselineSteps({
    required int photoCount,
    required bool canAddMore,
    required Future<void> Function(GlobalKey target) reveal,
  }) =>
      [
        SkinCoachMarkStep(
          target: firstScan,
          radius: 22,
          title: 'Foto tersimpan',
          body: canAddMore
              ? 'Ketuk foto untuk melihat hasilnya, atau hapus bila kurang '
                  'jelas. Kamu masih bisa menambah hingga 3 foto.'
              : 'Ketuk foto untuk melihat hasilnya, atau hapus bila kurang '
                  'jelas.',
          reveal: () => reveal(firstScan),
        ),
        SkinCoachMarkStep(
          target: average,
          radius: 22,
          title: 'Ringkasan baseline',
          body: 'Rata-rata temuan dari $photoCount foto ini menjadi '
              'pembanding untuk check-in berikutnya.',
          reveal: () => reveal(average),
        ),
        SkinCoachMarkStep(
          target: save,
          radius: 24,
          title: 'Simpan ke Journey',
          body: 'Beri nama perjalanan, lalu baseline tersimpan ke Riwayat dan '
              'Skin Journey. Timeline dan jadwal check-in dimulai di sini.',
        ),
      ];
}
