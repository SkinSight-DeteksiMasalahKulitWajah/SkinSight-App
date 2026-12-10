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
/// Scan pertama yang berhasil di sebuah akun menyimpan sidik wajahnya ke kolom
/// `profiles.face_embedding`. Scan berikutnya hanya diterima bila wajahnya mirip.
/// Sidik wajah tidak bisa diganti dari aplikasi (dijaga juga oleh trigger database).
class FaceLock {
  FaceLock({
    String? Function()? currentUserId,
    Future<Map<String, dynamic>?> Function()? loadProfile,
    Future<bool> Function(List<double> embedding)? saveReference,
  })  : _currentUserId = currentUserId ?? _defaultUserId,
        _loadProfile = loadProfile ?? _defaultLoadProfile,
        _saveReference = saveReference ?? _defaultSave;

  static final FaceLock instance = FaceLock();

  /// Kemiripan kosinus minimum agar dianggap orang yang sama.
  /// Kalibrasi 1.000 pasangan LFW: pada 0,30 orang lain lolos 1,0% dan pemilik
  /// ditolak 14,4% (LFW beda waktu/pose; scan frontal aplikasi lebih mudah).
  /// Naikkan untuk lebih ketat, turunkan bila pemilik sering ditolak.
  static const double matchThreshold = 0.30;

  final String? Function() _currentUserId;
  final Future<Map<String, dynamic>?> Function() _loadProfile;
  final Future<bool> Function(List<double> embedding) _saveReference;

  String? _userId;
  List<double>? _reference;

  /// Null bila belum diketahui (belum login atau profil belum dimuat).
  bool? get hasReference => _userId == null ? null : _reference != null;

  /// Lolos bila wajah cocok, atau mendaftarkan wajah bila akun belum punya.
  /// Melempar [FaceMismatchException] bila wajah berbeda.
  Future<void> verifyOrRegister(List<double> embedding) async {
    final uid = _currentUserId();
    if (uid == null) return; // tanpa akun (mode offline/tes): tidak dikunci
    if (_userId != uid) {
      _userId = uid;
      _reference = null;
    }

    if (_reference == null) {
      final profile = await _loadProfile();
      if (profile == null) {
        // Profil tidak bisa dimuat (mis. offline pertama kali): jangan blokir,
        // tetapi juga jangan mendaftarkan wajah tanpa tahu isi akun.
        debugPrint('FaceLock: profil belum tersedia, verifikasi dilewati.');
        return;
      }
      _reference = parseEmbedding(profile['face_embedding']);
    }

    final reference = _reference;
    if (reference == null) {
      // Akun belum punya wajah: scan ini menjadi wajah pemilik.
      _reference = embedding;
      final saved = await _saveReference(embedding);
      if (!saved) {
        debugPrint('FaceLock: gagal menyimpan wajah, dicoba lagi scan berikutnya.');
        _reference = null;
      }
      return;
    }

    if (FaceIdentity.similarity(reference, embedding) < matchThreshold) {
      throw const FaceMismatchException();
    }
  }

  /// Dipanggil saat keluar akun.
  void clear() {
    _userId = null;
    _reference = null;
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
        if (e.statusCode == 409) return false; // sudah terdaftar di perangkat lain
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
