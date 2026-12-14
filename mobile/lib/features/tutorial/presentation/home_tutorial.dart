import 'package:flutter/widgets.dart';

import '../../../shared/widgets/navigation/skin_bottom_nav.dart';
import 'skin_coach_marks.dart';

/// Elemen Home yang disorot tutorial, milik satu instance halaman Home.
class HomeTutorialTargets {
  final scanButton = GlobalKey(debugLabel: 'tutorial-scan-button');
  final journeyCard = GlobalKey(debugLabel: 'tutorial-journey-card');
  final settings = GlobalKey(debugLabel: 'tutorial-settings');
  final nav = SkinBottomNavTargets();

  /// Urutan mengikuti tata letak: konten Home dari atas, lalu bilah navigasi
  /// dari kiri ke kanan, dan terakhir tombol pengaturan di kanan atas.
  ///
  /// [hasBaseline]: scan awal sudah tersimpan, sehingga tombol utama Home
  /// menjadi Lihat Journey.
  List<SkinCoachMarkStep> steps({bool hasBaseline = false}) => [
        SkinCoachMarkStep(
          target: scanButton,
          radius: 22,
          title: hasBaseline ? 'Lihat Journey' : 'Mulai scan wajah',
          body: hasBaseline
              ? 'Scan awalmu sudah tersimpan. Ketuk Lihat Journey untuk '
                  'membuka grafik, timeline, dan check-in perjalananmu.'
              : 'Ketuk Mulai Scan untuk memotret wajahmu. SkinSight '
                  'mendeteksi jerawat, bekas jerawat (PIH), kemerahan, dan '
                  'lainnya dalam hitungan detik.',
        ),
        SkinCoachMarkStep(
          target: journeyCard,
          radius: 24,
          title: 'Laporan & check-in',
          body: 'Ringkasan hasil scan, jadwal check-in mingguan, dan aktivitas '
              '7 hari terakhir ada di kartu ini.',
        ),
        SkinCoachMarkStep(
          target: nav.education,
          radius: 20,
          title: 'Edukasi',
          body: 'Baca artikel perawatan kulit dan penjelasan setiap kondisi '
              'yang terdeteksi.',
        ),
        SkinCoachMarkStep(
          target: nav.scan,
          circle: true,
          title: 'Scan dari mana saja',
          body: 'Tombol bulat di tengah selalu siap untuk memulai scan baru.',
        ),
        SkinCoachMarkStep(
          target: nav.journey,
          radius: 20,
          title: 'Perjalanan kulit',
          body: 'Pantau setiap perjalanan perawatan secara terpisah dan lihat '
              'perkembangan kulitmu dari waktu ke waktu.',
        ),
        SkinCoachMarkStep(
          target: nav.profile,
          radius: 20,
          title: 'Profil',
          body: 'Kelola akun, foto profil, bantuan, dan tutorial ini. '
              'Tutorial bisa dibuka lagi dari menu Profil > Tutorial aplikasi.',
        ),
        SkinCoachMarkStep(
          target: settings,
          circle: true,
          padding: 4,
          title: 'Atur tampilan',
          body: 'Ubah gaya dan ukuran tulisan agar nyaman dibaca. '
              'Selamat merawat kulitmu!',
        ),
      ];
}
