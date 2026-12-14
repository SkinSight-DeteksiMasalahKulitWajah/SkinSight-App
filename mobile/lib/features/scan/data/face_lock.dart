import 'package:flutter/foundation.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/supabase_direct.dart';
import '../../profile/models/profile_data.dart';
import 'face_identity.dart';

/// Wajah ditolak karena bukan pemilik akun.
class FaceMismatchException implements Exception {
  const FaceMismatchException();

  static const message =
      'Wajah tidak sama dengan pemilik akun ini. Jika memakai kacamata, masker, '
      'topi, atau aksesoris lain di wajah, lepaskan dulu lalu scan ulang.';

  @override
  String toString() => message;
}

/// Aturan "satu akun satu wajah".
///
/// Scan pertama yang DISIMPAN di sebuah akun menyimpan sidik wajahnya ke kolom
/// `profiles.face_embedding` ([commitPending]). Scan yang hanya dianalisis lalu
/// diulang tidak mendaftarkan apa pun. Scan berikutnya hanya diterima bila
/// wajahnya mirip.
/// Sidik wajah tidak bisa diganti dari aplikasi (dijaga juga oleh trigger database).
class FaceLock {
  FaceLock({
    String? Function()? currentUserId,
    Future<Map<String, dynamic>?> Function()? loadProfile,
    Future<Map<String, dynamic>?> Function()? loadServerProfile,
    Future<bool> Function(List<double> embedding)? saveReference,
  })  : _currentUserId = currentUserId ?? _defaultUserId,
        _loadProfile = loadProfile ?? _defaultLoadProfile,
        _loadServerProfile =
            loadServerProfile ?? loadProfile ?? _defaultServerProfile,
        _saveReference = saveReference ?? _defaultSave;

  static final FaceLock instance = FaceLock();

  /// Kemiripan kosinus minimum untuk sidik wajah yang diselaraskan 5 titik.
  /// Uji foto lokal: orang berbeda median 0,07 (p90 0,21); foto orang yang sama
  /// dengan cahaya/kemiringan berbeda median 0,85. Naikkan untuk lebih ketat,
  /// turunkan bila pemilik sering ditolak.
  static const double matchThreshold = 0.25;

  /// Ambang untuk sidik potongan kotak lama (wajah yang didaftarkan sebelum
  /// penyelarasan dipakai; database tidak mengizinkan menggantinya).
  static const double legacyThreshold = 0.30;

  final String? Function() _currentUserId;
  final Future<Map<String, dynamic>?> Function() _loadProfile;
  final Future<Map<String, dynamic>?> Function() _loadServerProfile;
  final Future<bool> Function(List<double> embedding) _saveReference;

  String? _userId;
  List<double>? _reference;

  /// Sidik wajah scan terakhir di akun yang belum punya wajah; baru didaftarkan
  /// saat hasil scan disimpan.
  List<double>? _pending;

  /// Acuan sudah dicocokkan langsung dengan server untuk akun ini. Sebelum
  /// menolak wajah, acuan dari salinan lokal selalu dikonfirmasi ulang agar
  /// sisa data akun lain di HP tidak pernah memblokir akun baru.
  bool _confirmed = false;

  /// Null bila belum diketahui (belum login atau profil belum dimuat).
  bool? get hasReference => _userId == null ? null : _reference != null;

  /// Lolos bila wajah cocok. Akun yang belum punya wajah tidak dikunci;
  /// sidik scan ini disimpan sementara sampai hasilnya disimpan.
  /// Melempar [FaceMismatchException] bila wajah berbeda.
  ///
  /// [legacy]: sidik potongan kotak lama dari foto yang sama, untuk akun yang
  /// wajahnya didaftarkan dengan cara lama.
  Future<void> verifyOrRegister(List<double> embedding,
      {List<double>? legacy}) async {
    final uid = _currentUserId();
    if (uid == null) return; // tanpa akun (mode offline/tes): tidak dikunci
    _switchTo(uid);

    if (_reference == null) {
      var profile = await _loadProfile();
      if (profile != null && !_ownedBy(profile, uid)) {
        // Salinan lokal milik akun lain: ambil langsung dari server.
        profile = await _loadServerProfile();
        _confirmed = true;
      }
      if (profile == null || !_ownedBy(profile, uid)) {
        // Profil tidak bisa dimuat (mis. offline pertama kali): jangan blokir,
        // tetapi juga jangan mendaftarkan wajah tanpa tahu isi akun.
        debugPrint('FaceLock: profil belum tersedia, verifikasi dilewati.');
        return;
      }
      _reference = parseEmbedding(profile['face_embedding']);
    }

    if (_reference == null) {
      _pending = embedding;
      return;
    }

    var score = _score(_reference!, embedding, legacy);
    if (score >= 0) return;

    if (!_confirmed) {
      // Sebelum menolak, pastikan acuan memang wajah pemilik akun ini.
      _confirmed = true;
      final server = await _loadServerProfile();
      if (server == null || !_ownedBy(server, uid)) {
        debugPrint(
            'FaceLock: profil server tidak tersedia, verifikasi dilewati.');
        return;
      }
      _reference = parseEmbedding(server['face_embedding']);
      if (_reference == null) {
        _pending = embedding;
        return;
      }
      score = _score(_reference!, embedding, legacy);
      if (score >= 0) return;
    }

    debugPrint('FaceLock: wajah ditolak (selisih ambang '
        '${score.toStringAsFixed(3)}).');
    throw const FaceMismatchException();
  }

  /// Selisih kemiripan terbaik terhadap ambangnya (>= 0 berarti cocok).
  static double _score(
      List<double> reference, List<double> embedding, List<double>? legacy) {
    var best = FaceIdentity.similarity(reference, embedding) - matchThreshold;
    if (legacy != null) {
      best = [
        best,
        FaceIdentity.similarity(reference, legacy) - legacyThreshold,
      ].reduce((a, b) => a > b ? a : b);
    }
    return best;
  }

  void _switchTo(String uid) {
    if (_userId == uid) return;
    _userId = uid;
    _reference = null;
    _pending = null;
    _confirmed = false;
  }

  /// Dipanggil saat hasil scan disimpan: wajah scan terakhir menjadi wajah
  /// pemilik bila akun belum punya. Tidak melakukan apa pun bila sudah punya.
  Future<void> commitPending() async {
    final uid = _currentUserId();
    final pending = _pending;
    if (uid == null || uid != _userId || pending == null) return;
    if (_reference != null) {
      _pending = null;
      return;
    }
    _pending = null;
    _reference = pending;
    _confirmed = true;
    final saved = await _saveReference(pending);
    if (!saved) {
      debugPrint(
          'FaceLock: gagal menyimpan wajah, dicoba lagi scan berikutnya.');
      // Server menolak (mis. wajah sudah terdaftar): muat ulang acuan nanti.
      _reference = null;
      _confirmed = false;
    }
  }

  /// Profil tanpa `id` (mis. data tes) dianggap milik akun aktif.
  static bool _ownedBy(Map<String, dynamic> profile, String uid) {
    final id = profile['id'];
    return id == null || id.toString() == uid;
  }

  /// Dipanggil saat keluar akun.
  void clear() {
    _userId = null;
    _reference = null;
    _pending = null;
    _confirmed = false;
  }

  static List<double>? parseEmbedding(Object? raw) {
    if (raw is! List || raw.isEmpty) return null;
    try {
      return [for (final v in raw) (v as num).toDouble()];
    } on Object {
      return null;
    }
  }

  static String? _defaultUserId() => SupabaseDirect.currentUser?.id;

  static Future<Map<String, dynamic>?> _defaultLoadProfile() async {
    final cached = ProfileData.remoteProfile;
    if (cached != null && cached.containsKey('face_embedding')) return cached;
    return _defaultServerProfile();
  }

  static Future<Map<String, dynamic>?> _defaultServerProfile() async {
    await ProfileData.refreshRemote();
    return ProfileData.remoteProfile;
  }

  static Future<bool> _defaultSave(List<double> embedding) async {
    final api = ApiClient.instance;
    final fields = {'face_embedding': embedding};
    if (api.shouldAttemptBackend) {
      try {
        await api.put('/users/me', body: fields);
        ProfileData.rememberFields(fields);
        return true;
      } on ApiException catch (e) {
        if (e.statusCode == 409)
          return false; // sudah terdaftar di perangkat lain
        debugPrint('Simpan wajah via backend gagal, fallback ke Supabase: $e');
      } on Object catch (e) {
        debugPrint('Simpan wajah via backend gagal, fallback ke Supabase: $e');
      }
    }
    try {
      await SupabaseDirect.updateProfile(fields);
      ProfileData.rememberFields(fields);
      return true;
    } on Object catch (e) {
      debugPrint('Simpan wajah ke Supabase gagal: $e');
      return false;
    }
  }
}
