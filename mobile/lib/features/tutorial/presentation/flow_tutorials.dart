import 'package:flutter/widgets.dart';

import 'skin_coach_marks.dart';

// Tutorial lanjutan setelah tur Home: hasil scan -> simpan ke Journey ->
// detail Journey/timeline -> daftar Journey -> check-in. Setiap kelas memegang
// GlobalKey milik satu instance halaman, dan hanya mengembalikan langkah
// untuk elemen yang benar-benar tampil.

/// Halaman hasil scan baru (bukan arsip/pratinjau sesi).
class ResultTutorialTargets {
  final summary = GlobalKey(debugLabel: 'tutorial-result-summary');
  final findings = GlobalKey(debugLabel: 'tutorial-result-findings');
  final firstFinding = GlobalKey(debugLabel: 'tutorial-result-first-finding');
  final save = GlobalKey(debugLabel: 'tutorial-result-save');

  List<SkinCoachMarkStep> steps({required bool hasFindings}) => [
        SkinCoachMarkStep(
          target: summary,
          radius: 30,
          title: 'Ringkasan hasil',
          body: 'Tanggal scan, jumlah jenis temuan, dan estimasi jenis '
              'kulitmu ada di sini. Hasil AI ini gambaran awal, bukan '
              'diagnosis.',
        ),
        SkinCoachMarkStep(
          target: findings,
          radius: 22,
          title: 'Temuan visual',
          body: hasFindings
              ? 'Setiap baris menunjukkan kondisi yang terdeteksi beserta '
                  'jumlah titiknya.'
              : 'Tidak ada temuan visual pada scan ini. Kondisi yang tidak '
                  'terdeteksi tetap dicatat.',
        ),
        if (hasFindings)
          SkinCoachMarkStep(
            target: firstFinding,
            radius: 14,
            title: 'Cara merawat',
            body: 'Ketuk temuan untuk membuka edukasi perawatan yang sesuai '
                'dengan hasil scan ini.',
          ),
        SkinCoachMarkStep(
          target: save,
          radius: 24,
          title: 'Simpan ke Journey',
          body: 'Hasil disimpan ke Riwayat sekaligus menjadi titik awal Skin '
              'Journey, lalu kamu diarahkan ke halaman Journey untuk '
              'memantau perubahannya.',
        ),
      ];
}

/// Detail Skin Journey setelah scan awal tersimpan.
class JourneyTutorialTargets {
  final summary = GlobalKey(debugLabel: 'tutorial-journey-summary');
  final checkin = GlobalKey(debugLabel: 'tutorial-journey-checkin');
  final chart = GlobalKey(debugLabel: 'tutorial-journey-chart');
  final timeline = GlobalKey(debugLabel: 'tutorial-journey-timeline');
  final help = GlobalKey(debugLabel: 'tutorial-journey-help');

  List<SkinCoachMarkStep> steps({
    required bool checkinDue,
    required Future<void> Function(GlobalKey target) reveal,
  }) =>
      [
        SkinCoachMarkStep(
          target: summary,
          radius: 28,
          title: 'Ringkasan perjalanan',
          body: 'Minggu ke berapa, jumlah sesi foto, check-in, dan kondisi '
              'yang sedang dipantau.',
          reveal: () => reveal(summary),
        ),
        if (checkinDue)
          SkinCoachMarkStep(
            target: checkin,
            radius: 24,
            title: 'Check-in jatuh tempo',
            body: 'Saatnya check-in. Ketuk di sini untuk mengisi kuis singkat '
                'dan menambah foto bila ingin.',
            reveal: () => reveal(checkin),
          ),
        SkinCoachMarkStep(
          target: chart,
          radius: 24,
          title: 'Grafik temuan',
          body: 'Pilih kondisi di atas grafik untuk membandingkan temuan '
              'antar tanggal.',
          reveal: () => reveal(chart),
        ),
        SkinCoachMarkStep(
          target: timeline,
          radius: 16,
          title: 'Timeline',
          body: checkinDue
              ? 'Scan, check-in, dan jadwal berikutnya tercatat berurutan. '
                  'Ketuk momen untuk melihat detailnya.'
              : 'Scan, check-in, dan jadwal berikutnya tercatat berurutan. '
                  'Saat check-in jatuh tempo, tombolnya muncul di atas.',
          reveal: () => reveal(timeline),
        ),
        SkinCoachMarkStep(
          target: help,
          circle: true,
          padding: 4,
          title: 'Panduan halaman',
          body: 'Ketuk ikon ini kapan saja untuk melihat panduan halaman '
              'Journey lagi.',
        ),
      ];
}

/// Daftar Skin Journey (hanya bila sudah ada perjalanan tersimpan).
class JourneysTutorialTargets {
  final firstCard = GlobalKey(debugLabel: 'tutorial-journeys-card');
  final firstMenu = GlobalKey(debugLabel: 'tutorial-journeys-menu');
  final newJourney = GlobalKey(debugLabel: 'tutorial-journeys-new');

  List<SkinCoachMarkStep> steps() => [
        SkinCoachMarkStep(
          target: firstCard,
          radius: 22,
          title: 'Perjalanan tersimpan',
          body: 'Setiap kartu adalah satu perjalanan. Ketuk kartu untuk '
              'membuka detail: grafik, timeline, dan check-in.',
        ),
        SkinCoachMarkStep(
          target: firstMenu,
          circle: true,
          padding: 2,
          title: 'Kelola perjalanan',
          body: 'Ganti nama, pin, tandai selesai, atau pindahkan ke sampah '
              'lewat menu ini.',
        ),
        SkinCoachMarkStep(
          target: newJourney,
          radius: 18,
          title: 'Perjalanan baru',
          body: 'Mau memantau masalah kulit lain? Mulai perjalanan baru '
              'dengan kuis dan scan awal.',
        ),
      ];
}

/// Halaman check-in mingguan.
class CheckinTutorialTargets {
  final quiz = GlobalKey(debugLabel: 'tutorial-checkin-quiz');
  final photos = GlobalKey(debugLabel: 'tutorial-checkin-photos');
  final confirm = GlobalKey(debugLabel: 'tutorial-checkin-confirm');

  List<SkinCoachMarkStep> steps({required bool canConfirm}) => [
        SkinCoachMarkStep(
          target: quiz,
          radius: 22,
          title: 'Kuis wajib',
          body: 'Ceritakan perubahan tiap kondisi yang dipantau. Kuis ini '
              'wajib diisi sebelum check-in bisa disimpan.',
        ),
        SkinCoachMarkStep(
          target: photos,
          radius: 22,
          title: 'Foto opsional',
          body: 'Tambah foto bila ingin membandingkan; tidak wajib.',
        ),
        SkinCoachMarkStep(
          target: confirm,
          radius: 24,
          title: 'Konfirmasi & simpan',
          body: canConfirm
              ? 'Kuis sudah lengkap. Ketuk untuk memasukkan check-in ini ke '
                  'timeline Journey.'
              : 'Tombol ini aktif setelah kuis selesai. Check-in lalu masuk '
                  'ke timeline Journey.',
        ),
      ];
}
