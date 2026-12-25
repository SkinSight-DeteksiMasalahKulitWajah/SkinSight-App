import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/cloud_storage.dart';
import '../../../core/api/cloud_sync.dart';
import '../../../core/api/supabase_direct.dart';
import '../../../core/cache/local_cache.dart';
import '../../scan/data/skin_type_choice.dart';

/// Data profil pengguna. Disimpan di tabel `profiles` lewat backend
/// (`GET/PUT /users/me`) dengan fallback otomatis langsung ke Supabase SDK.
/// Nilai dummy `Alea Kucing` hanya muncul pada mode offline/widget test tanpa
/// sesi Supabase; pengguna yang login (Google/email) selalu memakai data asli.
class ProfileData extends ChangeNotifier {
  ProfileData() {
    current = this;
    final uid = SupabaseDirect.currentUser?.id;
    if (_cachedAvatarBytes != null &&
        (_cachedAvatarUserId == null || _cachedAvatarUserId == uid)) {
      photoBytes = _cachedAvatarBytes;
      _loadedAvatarPath = _cachedAvatarPath;
    }
    final cached = remoteProfile;
    if (cached != null) {
      unawaited(_applyRemote(cached));
    } else {
      syncFromAuthImmediate(notify: false);
      if (photoBytes == null && uid == null) {
        unawaited(_loadOfflineFallbackAvatar());
      }
    }
  }

  /// Instance yang sedang dipakai UI; target penarikan data dari server.
  static ProfileData? current;
  static Map<String, dynamic>? _lastRemote;
  static Future<void>? _skinTypePush;
  static int _skinTypeRevision = 0;
  static Uint8List? _cachedAvatarBytes;
  static String? _cachedAvatarUserId;
  static String? _cachedAvatarPath;

  /// Pendaftar untuk [CloudSync.attach].
  static final CloudSyncable syncTarget = _ProfileSyncTarget();

  /// Salinan profil dari server terakhir (termasuk `face_embedding`), atau null.
  /// Salinan milik akun lain (sisa akun sebelumnya di HP ini) tidak pernah
  /// dikembalikan, karena pengecek wajah memakainya sebagai acuan pemilik.
  static Map<String, dynamic>? get remoteProfile {
    final profile = _lastRemote;
    return profile != null && _isCurrentUser(profile) ? profile : null;
  }

  /// Profil tanpa `id` atau tanpa sesi login (mode offline/tes) dianggap cocok.
  static bool _isCurrentUser(Map<String, dynamic> profile) {
    final uid = SupabaseDirect.currentUser?.id;
    final id = profile['id'];
    return uid == null || id == null || id.toString() == uid;
  }

  /// Tarik ulang profil dari server (dipakai pengecek wajah).
  static Future<void> refreshRemote() => _pullRemote();

  /// Simpan perubahan profil ke salinan lokal dan cache HP.
  static void rememberFields(Map<String, dynamic> fields) =>
      _cacheFields(fields);

  static const _offlineFallbackName = 'Alea Kucing';
  static const _offlineFallbackPhone = '+62 812-3456-7890';
  static const _offlineFallbackEmail = 'alea.kucing@email.com';
  static const _offlineAvatarPrefKey = 'skinsight_local_avatar_b64';

  String name = _offlineFallbackName;
  String phone = _offlineFallbackPhone;
  String email = _offlineFallbackEmail;
  Uint8List? photoBytes;
  String? _avatarPath;
  String? _loadedAvatarPath;
  bool _hasPendingAvatar = false;

  final List<Future<void>> _pendingWrites = [];

  ApiClient get _api => ApiClient.instance;

  /// Terapkan langsung identitas asli dari Supabase Auth (Google/email)
  /// agar nama dummy `Alea Kucing` tidak pernah tampil saat user sudah login.
  void syncFromAuthImmediate({bool notify = true}) {
    final user = SupabaseDirect.currentUser;
    if (user == null) return;
    final authName = SupabaseDirect.extractDisplayName(user);
    final authEmail = user.email?.trim();

    var changed = false;
    if (authName != null &&
        (SupabaseDirect.isPlaceholderName(name) ||
            name == _offlineFallbackName)) {
      name = authName;
      changed = true;
    }
    if (authEmail != null && authEmail.isNotEmpty && email != authEmail) {
      email = authEmail;
      changed = true;
    }
    if (phone == _offlineFallbackPhone) {
      phone = '';
      changed = true;
    }
    // Jangan unduh authAvatar (Google) secara prematur di sini karena bisa
    // menimpa foto kustom user sebelum `_loadFromCache()` / `_pullRemote()`
    // selesai memeriksa `profiles.avatar_url`.
    if (changed && notify) notifyListeners();
  }

  void updateName(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    name = trimmed;
    notifyListeners();
    _cacheFields({'full_name': trimmed});
    _trackWrite(_pushName(trimmed));
  }

  void updatePhone(String value) {
    final trimmed = value.trim();
    phone = trimmed;
    notifyListeners();
    _cacheFields({'phone': trimmed});
    _trackWrite(_pushFields({'phone': trimmed}));
  }

  /// Simpan jenis kulit pilihan pengguna; null berarti kembali memakai hasil
  /// scan. Langsung berlaku di HP, lalu disimpan ke akun. Bila gagal (mis.
  /// offline), dikirim ulang saat sinkron berikutnya.
  static Future<void> chooseSkinType(String? type) {
    _skinTypeRevision++;
    SkinTypeChoice.instance.apply(type);
    _cacheFields({
      'dominant_skin_type': SkinTypeChoice.instance.value,
      'pending_skin_type': true,
    });
    return _flushPendingSkinType();
  }

  static Future<void> _flushPendingSkinType() {
    if (remoteProfile?['pending_skin_type'] != true) return Future.value();
    return _skinTypePush ??=
        _pushSkinType().whenComplete(() => _skinTypePush = null);
  }

  static Future<void> _pushSkinType() async {
    final uid = SupabaseDirect.currentUser?.id;
    while (true) {
      final value = SkinTypeChoice.instance.value;
      final saved = await _pushFields({'dominant_skin_type': value});
      // Akun berganti saat menyimpan: jangan sentuh data akun baru.
      if (!saved || SupabaseDirect.currentUser?.id != uid) return;
      // Pilihan diganti lagi saat permintaan berjalan: kirim yang terbaru.
      if (SkinTypeChoice.instance.value != value) continue;
      _cacheFields({'pending_skin_type': false});
      return;
    }
  }

  /// Simpan foto profil secara lokal terlebih dahulu lalu sinkronkan ke
  /// Supabase Storage + kolom `profiles.avatar_url`.
  /// Mengembalikan `true` jika tersinkron ke server (atau berjalan di mode
  /// lokal/offline), dan `false` jika login aktif tetapi unggah/simpan server gagal.
  Future<bool> updatePhoto(Uint8List value) async {
    final uid = SupabaseDirect.currentUser?.id;
    photoBytes = value;
    _cachedAvatarBytes = value;
    _cachedAvatarUserId = uid;
    _hasPendingAvatar = true;
    notifyListeners();

    await _persistAvatarLocally(value, uid: uid);

    final canSyncCloud = SupabaseDirect.isSignedIn || _api.isAvailable;
    if (!canSyncCloud) {
      _hasPendingAvatar = false;
      return true;
    }

    _cacheFields({'pending_avatar': true});
    final pushFuture = _pushAvatar(value);
    _trackWrite(pushFuture.then((_) {}));
    return pushFuture;
  }

  Future<void> _persistAvatarLocally(Uint8List value, {String? uid}) async {
    if (uid != null) {
      LocalCache.instance.useUser(uid);
      await LocalCache.instance.writeBytes(_avatarCacheName, value);
    } else {
      await LocalCache.instance.writeBytes(_avatarCacheName, value);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_offlineAvatarPrefKey, base64Encode(value));
      } on Object catch (e) {
        debugPrint('Simpan foto lokal fallback gagal: $e');
      }
    }
  }

  Future<void> _loadOfflineFallbackAvatar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_offlineAvatarPrefKey);
      if (encoded == null || encoded.isEmpty || photoBytes != null) return;
      final bytes = base64Decode(encoded);
      if (bytes.isEmpty) return;
      photoBytes = bytes;
      _cachedAvatarBytes = bytes;
      notifyListeners();
    } on Object catch (e) {
      debugPrint('Muat foto lokal fallback gagal: $e');
    }
  }

  void _trackWrite(Future<void> future) {
    _pendingWrites.add(future);
    future.whenComplete(() => _pendingWrites.remove(future));
  }

  Future<void> _pushName(String fullName) async {
    await _pushFields({'full_name': fullName});
    await SupabaseDirect.updateAuthDisplayName(fullName);
  }

  static Future<bool> _pushFields(Map<String, dynamic> fields) async {
    final api = ApiClient.instance;
    if (!SupabaseDirect.isSignedIn && !api.isAvailable) return true;
    if (api.shouldAttemptBackend) {
      try {
        await api.put('/users/me', body: fields);
        return true;
      } on Object catch (e) {
        debugPrint('Simpan profil via backend gagal, fallback ke Supabase: $e');
      }
    }
    if (!SupabaseDirect.isSignedIn) return false;
    try {
      await SupabaseDirect.updateProfile(fields);
      return true;
    } on Object catch (e) {
      debugPrint('Simpan profil ke Supabase gagal: $e');
      return false;
    }
  }

  Future<bool> _pushAvatar(Uint8List bytes) async {
    if (!SupabaseDirect.isSignedIn && !_api.isAvailable) {
      _hasPendingAvatar = false;
      return true;
    }
    final uniqueFile = 'avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final path = await CloudStorage.upload(uniqueFile, bytes);
    if (path == null) {
      debugPrint('Unggah foto profil ke Storage gagal; ditandai pending.');
      return false;
    }
    _avatarPath = path;
    _loadedAvatarPath = path;
    _cachedAvatarPath = path;
    final saved = await _pushFields({'avatar_url': path});
    if (!saved) {
      debugPrint('Simpan avatar_url ke profil gagal; ditandai pending.');
      return false;
    }
    _hasPendingAvatar = false;
    _cacheFields({'avatar_url': path, 'pending_avatar': false});
    return true;
  }

  Future<void> _flushPendingAvatar() async {
    final isPending =
        _hasPendingAvatar || (remoteProfile?['pending_avatar'] == true);
    if (!isPending) return;
    final bytes =
        photoBytes ?? await LocalCache.instance.readBytes(_avatarCacheName);
    if (bytes == null || bytes.isEmpty) {
      _hasPendingAvatar = false;
      _cacheFields({'pending_avatar': false});
      return;
    }
    await _pushAvatar(bytes);
  }

  void _apply(Map<String, dynamic> json) {
    final user = SupabaseDirect.currentUser;
    final authName = SupabaseDirect.extractDisplayName(user);
    final authEmail = user?.email?.trim();
    final authAvatar = SupabaseDirect.extractAvatarUrl(user);

    final remoteName = (json['full_name'] as String?)?.trim();
    if (remoteName != null && !SupabaseDirect.isPlaceholderName(remoteName)) {
      name = remoteName;
    } else if (authName != null) {
      name = authName;
    }

    final phoneValue = (json['phone'] as String?)?.trim();
    phone = phoneValue ?? '';

    final emailValue = (json['email'] as String?)?.trim();
    if (emailValue != null && emailValue.isNotEmpty) {
      email = emailValue;
    } else if (authEmail != null && authEmail.isNotEmpty) {
      email = authEmail;
    }

    final isPendingAvatar =
        _hasPendingAvatar || (remoteProfile?['pending_avatar'] == true);
    if (!isPendingAvatar) {
      final remoteAvatar = (json['avatar_url'] as String?)?.trim();
      _avatarPath = (remoteAvatar != null && remoteAvatar.isNotEmpty)
          ? remoteAvatar
          : authAvatar;
    }
    notifyListeners();
  }

  static Future<void> _pullRemote() async {
    current?.syncFromAuthImmediate();
    final user = SupabaseDirect.currentUser;
    final api = ApiClient.instance;
    if (user == null && !api.isAvailable) return;

    // Jika ada foto baru yang belum selesai/gagal terunggah, unggah dulu
    // sebelum menarik data server agar foto baru tidak tertimpa foto lama.
    await current?._flushPendingAvatar();
    await _flushPendingSkinType();
    final skinTypeRevision = _skinTypeRevision;

    final displayName = SupabaseDirect.extractDisplayName(user);
    final avatarUrl = SupabaseDirect.extractAvatarUrl(user);

    Map<String, dynamic>? json;
    if (api.shouldAttemptBackend) {
      try {
        json = await api.post('/users/sync', body: {
          if (displayName != null) 'full_name': displayName,
          if (avatarUrl != null) 'avatar_url': avatarUrl,
        }) as Map<String, dynamic>;
      } on Object catch (e) {
        debugPrint('Sync profil via backend gagal, fallback ke Supabase: $e');
      }
    }

    json ??= await SupabaseDirect.syncProfile(
      fullName: displayName,
      avatarUrl: avatarUrl,
    );

    if (json == null) return;
    // Akun berganti saat permintaan berjalan: buang hasil akun lama.
    if (!_isCurrentUser(json)) return;

    final stillPending = current?._hasPendingAvatar == true ||
        remoteProfile?['pending_avatar'] == true;
    var merged = stillPending
        ? {
            ...json,
            if (current?._avatarPath != null)
              'avatar_url': current!._avatarPath,
            'pending_avatar': true,
          }
        : json;

    // Pilihan yang belum terkirim, atau diganti saat profil ditarik, tidak
    // boleh tertimpa data server yang lebih lama.
    if (remoteProfile?['pending_skin_type'] == true ||
        _skinTypeRevision != skinTypeRevision) {
      merged = {
        ...merged,
        'dominant_skin_type': SkinTypeChoice.instance.value,
        'pending_skin_type': remoteProfile?['pending_skin_type'] == true,
      };
    }

    _lastRemote = merged;
    SkinTypeChoice.instance.apply(merged['dominant_skin_type'] as String?);
    unawaited(LocalCache.instance.writeJson(_profileCacheName, merged));
    await current?._applyRemote(merged);
  }

  Future<void> _applyRemote(Map<String, dynamic> json) async {
    _apply(json);
    final isPending = _hasPendingAvatar || (json['pending_avatar'] == true);
    if (isPending) return;

    final path = _avatarPath;
    if (path != null &&
        path.isNotEmpty &&
        (photoBytes == null || _loadedAvatarPath != path)) {
      await _loadAvatarIfNeeded(path);
    }
  }

  Future<void> _loadAvatarIfNeeded(String path) async {
    try {
      Uint8List? bytes;
      if (path.startsWith('http://') || path.startsWith('https://')) {
        final resp = await http
            .get(Uri.parse(path))
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          bytes = resp.bodyBytes;
        }
      } else {
        bytes = await CloudStorage.download(path);
      }
      if (bytes != null && bytes.isNotEmpty && !_hasPendingAvatar) {
        photoBytes = bytes;
        _loadedAvatarPath = path;
        _cachedAvatarBytes = bytes;
        _cachedAvatarUserId = SupabaseDirect.currentUser?.id;
        _cachedAvatarPath = path;
        notifyListeners();
        unawaited(LocalCache.instance.writeBytes(_avatarCacheName, bytes));
      }
    } on Object catch (e) {
      debugPrint('Gagal memuat foto profil ($path): $e');
    }
    // Offline / gagal unduh: pakai salinan foto profil di HP.
    if (photoBytes == null) {
      final cached = await LocalCache.instance.readBytes(_avatarCacheName);
      if (cached != null) {
        photoBytes = cached;
        _cachedAvatarBytes = cached;
        _cachedAvatarUserId = SupabaseDirect.currentUser?.id;
        notifyListeners();
      }
    }
  }

  static const _profileCacheName = 'profile';
  static const _avatarCacheName = 'avatar.jpg';

  /// Perbarui salinan profil di cache HP setelah pengguna mengubah data.
  static void _cacheFields(Map<String, dynamic> fields) {
    final uid = SupabaseDirect.currentUser?.id;
    final updated = {
      ...?remoteProfile,
      if (uid != null) 'id': uid,
      ...fields,
    };
    _lastRemote = updated;
    unawaited(LocalCache.instance.writeJson(_profileCacheName, updated));
  }

  /// Pulihkan profil & foto dari cache HP (tampil langsung, juga saat offline).
  static Future<void> _loadFromCache() async {
    final cache = LocalCache.instance;
    final json = await cache.readJson(_profileCacheName);
    final avatar = await cache.readBytes(_avatarCacheName);
    final uid = SupabaseDirect.currentUser?.id;

    if (json != null && _isCurrentUser(json) && remoteProfile == null) {
      _lastRemote = json;
      SkinTypeChoice.instance.apply(json['dominant_skin_type'] as String?);
      current?._apply(json);
    }
    if (avatar != null && avatar.isNotEmpty) {
      _cachedAvatarBytes = avatar;
      _cachedAvatarUserId = uid;
      final cachedPath = (json?['avatar_url'] as String?)?.trim();
      if (cachedPath != null && cachedPath.isNotEmpty) {
        _cachedAvatarPath = cachedPath;
      }
      final profile = current;
      if (profile != null && profile.photoBytes == null) {
        profile.photoBytes = avatar;
        profile._loadedAvatarPath = _cachedAvatarPath;
        profile._hasPendingAvatar = json?['pending_avatar'] == true;
        profile.notifyListeners();
      }
    }
  }

  Future<void> _flush() async {
    await _flushPendingAvatar();
    await _flushPendingSkinType();
    if (_pendingWrites.isEmpty) return;
    await Future.wait(List<Future<void>>.of(_pendingWrites));
  }

  void _reset() {
    name = _offlineFallbackName;
    phone = _offlineFallbackPhone;
    email = _offlineFallbackEmail;
    photoBytes = null;
    _avatarPath = null;
    _loadedAvatarPath = null;
    _hasPendingAvatar = false;
    notifyListeners();
  }
}

class _ProfileSyncTarget implements CloudSyncable, LocalCacheable {
  @override
  Future<void> loadFromCache() => ProfileData._loadFromCache();

  @override
  Future<void> pullFromServer() => ProfileData._pullRemote();

  @override
  Future<void> flushPending() async {
    await ProfileData.current?._flush();
  }

  @override
  void clearLocal() {
    ProfileData._lastRemote = null;
    ProfileData._skinTypePush = null;
    SkinTypeChoice.instance.apply(null);
    ProfileData._cachedAvatarBytes = null;
    ProfileData._cachedAvatarUserId = null;
    ProfileData._cachedAvatarPath = null;
    ProfileData.current?._reset();
  }
}
