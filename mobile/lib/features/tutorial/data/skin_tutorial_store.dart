import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tahap tutorial interaktif. Status "sudah dilihat" disimpan terpisah per
/// tahap agar melewati satu tahap tidak menyembunyikan tahap lain.
enum SkinTutorialStage {
  /// Tur fitur utama di Home.
  home('skinsight_home_tutorial_seen_v1'),

  /// Hasil scan baru, sebelum disimpan ke Journey.
  result('skinsight_result_tutorial_seen_v1'),

  /// Detail Skin Journey setelah scan awal tersimpan.
  journey('skinsight_journey_tutorial_seen_v1'),

  /// Daftar perjalanan (hanya bila sudah ada perjalanan tersimpan).
  journeys('skinsight_journeys_tutorial_seen_v1'),

  /// Halaman check-in mingguan.
  checkin('skinsight_checkin_tutorial_seen_v1'),

  /// Kumpulan Foto (jalur scan pertama), sebelum ada foto.
  collection('skinsight_collection_tutorial_seen_v1'),

  /// Kumpulan Foto setelah minimal satu foto masuk baseline.
  collectionBaseline('skinsight_collection_baseline_tutorial_seen_v1');

  const SkinTutorialStage(this.storageKey);

  final String storageKey;
}

/// Tempat menyimpan status tutorial per tahap.
abstract interface class SkinTutorialStorage {
  Future<bool?> readSeen(SkinTutorialStage stage);
  Future<void> writeSeen(SkinTutorialStage stage, bool seen);
}

class _PreferencesTutorialStorage implements SkinTutorialStorage {
  const _PreferencesTutorialStorage();

  @override
  Future<bool?> readSeen(SkinTutorialStage stage) =>
      SharedPreferencesAsync().getBool(stage.storageKey);

  @override
  Future<void> writeSeen(SkinTutorialStage stage, bool seen) =>
      SharedPreferencesAsync().setBool(stage.storageKey, seen);
}

/// Penyimpanan di memori untuk tes.
@visibleForTesting
class MemorySkinTutorialStorage implements SkinTutorialStorage {
  MemorySkinTutorialStorage({bool? seen}) {
    if (seen != null) values[SkinTutorialStage.home] = seen;
  }

  final Map<SkinTutorialStage, bool> values = {};

  /// Status tahap Home (singkatan untuk tes lama).
  bool? get seen => values[SkinTutorialStage.home];
  set seen(bool? value) => value == null
      ? values.remove(SkinTutorialStage.home)
      : values[SkinTutorialStage.home] = value;

  /// Tandai semua tahap sudah dilihat.
  void seeAll() {
    for (final stage in SkinTutorialStage.values) {
      values[stage] = true;
    }
  }

  @override
  Future<bool?> readSeen(SkinTutorialStage stage) async => values[stage];

  @override
  Future<void> writeSeen(SkinTutorialStage stage, bool value) async =>
      values[stage] = value;
}

/// Status tutorial interaktif: tiap tahap tampil otomatis sekali per
/// perangkat, dan bisa diminta ulang dari menu Profil atau halaman terkait.
class SkinTutorialStore extends ChangeNotifier {
  SkinTutorialStore._();

  static final SkinTutorialStore instance = SkinTutorialStore._();

  @visibleForTesting
  SkinTutorialStorage storage = const _PreferencesTutorialStorage();

  bool _replayRequested = false;

  /// Ada permintaan membuka tutorial Home lagi yang belum dijalankan Home.
  bool get replayRequested => _replayRequested;

  /// `true` hanya bila status tersimpan bisa dibaca dan tahap ini belum
  /// pernah diselesaikan/dilewati. Bila penyimpanan tidak tersedia, tutorial
  /// tidak dimunculkan otomatis agar tidak menghalangi pengguna tiap sesi.
  Future<bool> shouldAutoStart([
    SkinTutorialStage stage = SkinTutorialStage.home,
  ]) async {
    try {
      return await storage.readSeen(stage) != true;
    } on Object {
      return false;
    }
  }

  /// Dipanggil saat tutorial tahap ini selesai atau dilewati.
  Future<void> markSeen([
    SkinTutorialStage stage = SkinTutorialStage.home,
  ]) async {
    try {
      await storage.writeSeen(stage, true);
    } on Object {
      // Penyimpanan tidak tersedia: tutorial mungkin muncul lagi, tidak fatal.
    }
  }

  /// Menu Profil > Tutorial aplikasi: tur Home dibuka lagi sekarang, dan
  /// tahap lanjutan (hasil scan, Journey, check-in) tampil lagi saat halaman
  /// itu dibuka berikutnya. Pengguna tidak perlu scan ulang untuk tahap
  /// Journey/check-in; tahap hasil scan muncul pada scan baru berikutnya.
  Future<void> requestFullReplay() async {
    requestReplay();
    for (final stage in SkinTutorialStage.values) {
      if (stage == SkinTutorialStage.home) continue;
      try {
        await storage.writeSeen(stage, false);
      } on Object {
        // Abaikan: tahap ini mungkin tidak tampil ulang otomatis.
      }
    }
  }

  void requestReplay() {
    _replayRequested = true;
    notifyListeners();
  }

  /// Mengambil permintaan ulang (sekali pakai).
  bool consumeReplay() {
    final requested = _replayRequested;
    _replayRequested = false;
    return requested;
  }

  @visibleForTesting
  void reset() {
    storage = const _PreferencesTutorialStorage();
    _replayRequested = false;
  }
}
