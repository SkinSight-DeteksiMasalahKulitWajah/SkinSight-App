import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Deep link callback autentikasi (OAuth Google & reset password). Harus sama
/// dengan intent-filter di `android/app/src/main/AndroidManifest.xml` (dan
/// Info.plist iOS) serta daftar Redirect URLs di Supabase Dashboard.
const authRedirectTo = 'io.supabase.skinsight://login-callback/';

/// Hasil permintaan reset password.
/// - [sent]: permintaan diterima Supabase Auth dan email reset dikirim.
/// - [localFallback]: berjalan pada mode lokal/offline tanpa Supabase.
enum PasswordResetResult { sent, localFallback }

/// Kontrak auth agar UI bisa diuji tanpa jaringan.
/// Produksi: [SupabaseAuthService]. Tes/widget: [FakeAuthService].
abstract class AuthService {
  bool get isAuthenticated;
  Future<void> signUp(
      {required String name, required String email, required String password});
  Future<void> signIn({required String email, required String password});
  Future<void> signInWithGoogle();
  Future<void> signOut();
  Future<PasswordResetResult> requestPasswordReset(String email);
  Future<void> updatePassword(String newPassword);
}

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Validasi alamat email untuk form login / lupa password.
String? validateEmailInput(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) {
    return 'Email perlu diisi.';
  }
  if (!_emailPattern.hasMatch(email)) {
    return 'Masukkan alamat email yang valid.';
  }
  return null;
}

void validatePasswordReset(String email) {
  final error = validateEmailInput(email);
  if (error != null) {
    throw ArgumentError(error);
  }
}

/// Validasi input password baru untuk UI form reset password.
String? validateNewPasswordInput(String? value) {
  final password = value ?? '';
  if (password.isEmpty) {
    return 'Password baru perlu diisi.';
  }
  if (password.length < 6) {
    return 'Password minimal 6 karakter.';
  }
  return null;
}

/// Validasi panjang password baru pada layer service.
void validateNewPassword(String newPassword) {
  if (newPassword.length < 6) {
    throw ArgumentError('Password minimal 6 karakter.');
  }
}

void validateRegister(
    {required String name, required String email, required String password}) {
  if (name.trim().isEmpty) {
    throw ArgumentError('Nama perlu diisi.');
  }
  if (!email.contains('@')) {
    throw ArgumentError('Masukkan alamat email yang valid.');
  }
  if (password.length < 6) {
    throw ArgumentError('Password minimal 6 karakter.');
  }
}

String friendlyAuthError(Object e) {
  final msg = e.toString();
  if (e is TimeoutException || msg.contains('TimeoutException')) {
    return 'Koneksi ke server habis waktu. Periksa koneksi internet Anda lalu coba lagi.';
  }
  if (e is AuthRetryableFetchException) {
    if (e.statusCode == null) {
      return 'Gagal terhubung ke internet. Periksa koneksi data/WiFi HP Anda.';
    }
    return 'Server autentikasi sedang sibuk. Coba lagi beberapa saat.';
  }
  if (msg.contains('SocketException') ||
      msg.contains('Failed host lookup') ||
      msg.contains('No address associated with hostname') ||
      msg.contains('Network is unreachable') ||
      msg.contains('Connection refused') ||
      msg.contains('Connection reset') ||
      msg.contains('ClientException') ||
      msg.contains('HttpException')) {
    return 'Gagal terhubung ke internet. Periksa koneksi data/WiFi HP Anda.';
  }
  if (msg.contains('For security purposes, you can only request this after') ||
      msg.contains('over_request_rate_limit')) {
    return 'Terlalu banyak permintaan. Tunggu beberapa saat sebelum mencoba lagi.';
  }
  if (msg.contains('over_email_send_rate_limit') ||
      msg.contains('email rate limit exceeded')) {
    return 'Batas pengiriman email Supabase tercapai (rate limit). Tunggu sebentar atau gunakan login Google / matikan kirim email di Supabase.';
  }
  if (msg.contains('validation_failed') ||
      msg.contains('Unable to validate email address') ||
      msg.contains('email_address_invalid')) {
    return 'Masukkan alamat email yang valid.';
  }
  if (msg.contains('email_provider_disabled') ||
      msg.contains('Email provider is disabled')) {
    return 'Layanan reset password via email belum diaktifkan di server.';
  }
  if (msg.contains('user_banned')) {
    return 'Akun ini sedang dinonaktifkan.';
  }
  if (msg.contains('User already registered') ||
      msg.contains('already been registered')) {
    return 'Email sudah terdaftar. Silakan masuk.';
  }
  if (msg.contains('Invalid login credentials')) {
    return 'Email atau password salah.';
  }
  if (msg.contains('Email not confirmed')) {
    return 'Email belum dikonfirmasi. Cek inbox lalu masuk.';
  }
  if (msg.contains('signup is disabled') ||
      msg.contains('Signups not allowed')) {
    return 'Pendaftaran akun dinonaktifkan di Supabase.';
  }
  if (msg.contains('Database error saving new user') ||
      msg.contains('Database error creating new user')) {
    return 'Database error: trigger SQL profiles bermasalah.';
  }
  if (msg.contains('provider is not enabled') ||
      msg.contains('Unsupported provider')) {
    return 'Provider Google belum aktif di dashboard Supabase.';
  }
  if (e is AuthSessionMissingException ||
      msg.contains('session_missing') ||
      msg.contains('session_expired') ||
      msg.contains('session_not_found')) {
    return 'Sesi pemulihan password sudah habis atau tidak valid. Silakan minta tautan reset baru.';
  }
  if (e is AuthWeakPasswordException || msg.contains('weak_password')) {
    return 'Password terlalu lemah. Gunakan minimal 6 karakter yang lebih aman.';
  }
  if (msg.contains('same_password') ||
      msg.contains('New password should be different from the old password')) {
    return 'Password baru harus berbeda dari password sebelumnya.';
  }
  if (e is AuthPKCEGrantCodeExchangeError ||
      msg.contains('Code verifier could not be found') ||
      msg.contains('bad_code_verifier') ||
      msg.contains('flow_state_expired') ||
      msg.contains('flow_state_not_found') ||
      msg.contains('otp_expired') ||
      msg.contains('Email link is invalid or has expired')) {
    return 'Tautan reset password sudah kedaluwarsa atau tidak valid. Silakan minta tautan baru.';
  }
  if (e is AuthException) {
    return 'Gagal autentikasi: ${e.message}';
  }
  return 'Gagal autentikasi: $msg';
}

/// Implementasi asli Supabase. Trigger SQL `handle_new_user()` membuat `profiles`.
class SupabaseAuthService implements AuthService {
  SupabaseClient get _client => Supabase.instance.client;

  @override
  bool get isAuthenticated => _client.auth.currentSession != null;

  @override
  Future<void> signUp(
      {required String name,
      required String email,
      required String password}) async {
    validateRegister(name: name, email: email, password: password);
    try {
      await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'name': name.trim()},
      );
    } catch (e) {
      throw Exception(friendlyAuthError(e));
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth
          .signInWithPassword(email: email.trim(), password: password);
    } catch (e) {
      throw Exception(friendlyAuthError(e));
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    final auth = _client.auth;
    if (auth.currentSession != null) return; // Sesi tersimpan, siap masuk.

    final signedIn = Completer<void>();
    StreamSubscription<AuthState>? sub;
    try {
      // Mulai mendengarkan sebelum membuka browser agar event `signedIn`
      // dari deep-link callback (diproses otomatis oleh SDK) tidak terlewat.
      sub = auth.onAuthStateChange.listen((state) {
        if (state.event == AuthChangeEvent.signedIn && !signedIn.isCompleted) {
          signedIn.complete();
        }
      });
      await auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : authRedirectTo,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
    } catch (e) {
      await sub?.cancel();
      throw Exception(friendlyAuthError(e));
    }
    try {
      // Di mobile future di atas selesai begitu browser terbuka; tunggu
      // sampai sesi benar-benar terbentuk lewat deep link.
      if (!kIsWeb) await _waitForGoogleSession(signedIn.future);
    } finally {
      await sub.cancel();
    }
  }

  /// Menunggu sesi OAuth muncul dari callback, atau pengguna kembali ke app
  /// tanpa menyelesaikan login (dianggap dibatalkan).
  Future<void> _waitForGoogleSession(Future<void> signedIn) async {
    final auth = _client.auth;
    final returned = Completer<void>();
    final listener = AppLifecycleListener(onResume: () {
      if (!returned.isCompleted) returned.complete();
    });
    try {
      final first = await Future.any<String>([
        signedIn.then((_) => 'signed-in'),
        returned.future.then((_) => 'returned'),
      ]).timeout(
        const Duration(minutes: 2),
        onTimeout: () =>
            throw Exception('Tidak ada respons dari Google. Coba lagi.'),
      );

      if (first == 'returned' && auth.currentSession == null) {
        // Beri jeda singkat agar pemrosesan deep link (jika ada) selesai.
        try {
          await signedIn.timeout(const Duration(seconds: 3));
        } on TimeoutException {
          if (auth.currentSession == null) {
            throw Exception('Masuk dengan Google dibatalkan.');
          }
        }
      }
    } finally {
      listener.dispose();
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      throw Exception(friendlyAuthError(e));
    }
  }

  @override
  Future<PasswordResetResult> requestPasswordReset(String email) async {
    validatePasswordReset(email);
    final SupabaseClient client;
    try {
      client = _client;
    } on Object {
      throw Exception(
          'Layanan autentikasi cloud belum terhubung (mode lokal/offline).');
    }
    try {
      await client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: kIsWeb ? null : authRedirectTo,
      );
      return PasswordResetResult.sent;
    } catch (e) {
      throw Exception(friendlyAuthError(e));
    }
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    validateNewPassword(newPassword);
    final SupabaseClient client;
    try {
      client = _client;
    } on Object {
      throw Exception(
          'Layanan autentikasi cloud belum terhubung (mode lokal/offline).');
    }
    if (client.auth.currentSession == null) {
      throw Exception(
          'Sesi pemulihan password sudah habis atau tidak valid. Silakan minta tautan reset baru.');
    }
    try {
      await client.auth.updateUser(UserAttributes(password: newPassword));
    } catch (e) {
      throw Exception(friendlyAuthError(e));
    }
  }
}

/// Double untuk widget test / mode tanpa Supabase: cek kredensial di memori.
/// Akun dummy `alea@skinsight.id` / `skinsight123` bawaan agar alur widget
/// test tetap jalan; akun baru ikut terdaftar lewat [signUp].
class FakeAuthService implements AuthService {
  FakeAuthService({
    this.simulatedResetError,
    this.simulatedResetResult = PasswordResetResult.localFallback,
    this.simulatedUpdatePasswordError,
    bool initialAuthenticated = false,
  }) : _fakeSignedIn = initialAuthenticated;

  final Object? simulatedResetError;
  final PasswordResetResult simulatedResetResult;
  final Object? simulatedUpdatePasswordError;

  final List<String> resetPasswordRequests = <String>[];
  final List<String> updatedPasswords = <String>[];

  String? get lastResetPasswordEmail =>
      resetPasswordRequests.isEmpty ? null : resetPasswordRequests.last;

  final Map<String, String> _passwords = {
    'alea@skinsight.id': 'skinsight123',
    'admin@skinsight.id': 'skinsight123',
  };
  bool _fakeSignedIn;
  String? _activeEmail;

  @override
  bool get isAuthenticated => _fakeSignedIn;

  @override
  Future<void> signUp(
      {required String name,
      required String email,
      required String password}) async {
    validateRegister(name: name, email: email, password: password);
    final key = email.trim();
    if (_passwords.containsKey(key)) {
      throw Exception('Email sudah terdaftar. Silakan masuk.');
    }
    _passwords[key] = password;
    _activeEmail = key;
    _fakeSignedIn = true;
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    final key = email.trim();
    if (_passwords[key] != password) {
      throw Exception('Email atau password salah.');
    }
    _activeEmail = key;
    _fakeSignedIn = true;
  }

  @override
  Future<void> signInWithGoogle() async {
    _fakeSignedIn = true;
  }

  @override
  Future<void> signOut() async {
    _activeEmail = null;
    _fakeSignedIn = false;
  }

  @override
  Future<PasswordResetResult> requestPasswordReset(String email) async {
    validatePasswordReset(email);
    if (simulatedResetError != null) {
      if (simulatedResetError is Exception) {
        throw simulatedResetError!;
      }
      throw Exception('$simulatedResetError');
    }
    final key = email.trim();
    resetPasswordRequests.add(key);
    _activeEmail ??= key;
    return simulatedResetResult;
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    validateNewPassword(newPassword);
    if (simulatedUpdatePasswordError != null) {
      if (simulatedUpdatePasswordError is Exception) {
        throw simulatedUpdatePasswordError!;
      }
      throw Exception('$simulatedUpdatePasswordError');
    }
    updatedPasswords.add(newPassword);
    if (_activeEmail != null) {
      _passwords[_activeEmail!] = newPassword;
    }
    _fakeSignedIn = true;
  }
}
