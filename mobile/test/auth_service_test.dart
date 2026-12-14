import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/auth/data/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('FakeAuthService signUp dan signIn berhasil', () async {
    final auth = FakeAuthService();
    await auth.signUp(
        name: 'Alea',
        email: 'alea.baru@skinsight.id',
        password: 'skinsight123');
    await auth.signIn(
        email: 'alea.baru@skinsight.id', password: 'skinsight123');
    await auth.signIn(email: 'alea@skinsight.id', password: 'skinsight123');
  });

  test('validateRegister menolak nama kosong dan password pendek', () {
    expect(
        () => validateRegister(name: '', email: 'a@b.id', password: '123456'),
        throwsArgumentError);
    expect(
        () => validateRegister(
            name: 'Alea', email: 'tidak-valid', password: '123456'),
        throwsArgumentError);
    expect(
        () => validateRegister(name: 'Alea', email: 'a@b.id', password: '123'),
        throwsArgumentError);
  });

  test('FakeAuthService signOut berhasil tanpa sesi', () async {
    final auth = FakeAuthService();
    await auth.signOut();
  });

  test('FakeAuthService menolak password salah', () async {
    final auth = FakeAuthService();
    expect(
      () => auth.signIn(email: 'alea@skinsight.id', password: 'salah-password'),
      throwsException,
    );
  });

  test('FakeAuthService menolak email tak terdaftar', () async {
    final auth = FakeAuthService();
    expect(
      () => auth.signIn(email: 'asing@skinsight.id', password: 'skinsight123'),
      throwsException,
    );
  });

  test('FakeAuthService menerima akun hasil signUp', () async {
    final auth = FakeAuthService();
    await auth.signUp(
        name: 'Baru', email: 'baru@skinsight.id', password: 'rahasia123');
    await auth.signIn(email: 'baru@skinsight.id', password: 'rahasia123');
  });

  test('validateEmailInput dan validatePasswordReset menolak input tidak valid',
      () {
    expect(validateEmailInput(''), 'Email perlu diisi.');
    expect(validateEmailInput('   '), 'Email perlu diisi.');
    expect(validateEmailInput('tidak-valid'),
        'Masukkan alamat email yang valid.');
    expect(validateEmailInput('alea@'), 'Masukkan alamat email yang valid.');
    expect(
        validateEmailInput('@skinsight.id'), 'Masukkan alamat email yang valid.');
    expect(validateEmailInput('a@b'), 'Masukkan alamat email yang valid.');
    expect(validateEmailInput('  alea@skinsight.id  '), isNull);

    expect(() => validatePasswordReset(''), throwsArgumentError);
    expect(() => validatePasswordReset('salah'), throwsArgumentError);
    expect(() => validatePasswordReset('  alea@skinsight.id  '), returnsNormally);
  });

  test('FakeAuthService requestPasswordReset mencatat email dan trim spasi',
      () async {
    final auth = FakeAuthService();
    final result = await auth.requestPasswordReset('  alea@skinsight.id  ');
    expect(result, PasswordResetResult.localFallback);
    expect(auth.resetPasswordRequests, ['alea@skinsight.id']);
    expect(auth.lastResetPasswordEmail, 'alea@skinsight.id');
  });

  test('FakeAuthService requestPasswordReset menolak email tidak valid',
      () async {
    final auth = FakeAuthService();
    await expectLater(
      () => auth.requestPasswordReset('tidak-valid'),
      throwsArgumentError,
    );
    expect(auth.resetPasswordRequests, isEmpty);
  });

  test('FakeAuthService requestPasswordReset meneruskan simulatedResetError',
      () async {
    final auth = FakeAuthService(
      simulatedResetError: Exception('Koneksi gagal'),
    );
    await expectLater(
      () => auth.requestPasswordReset('alea@skinsight.id'),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Koneksi gagal'),
        ),
      ),
    );
  });

  test('SupabaseAuthService requestPasswordReset aman saat belum terinisialisasi',
      () async {
    final auth = SupabaseAuthService();
    await expectLater(
      () => auth.requestPasswordReset('tidak-valid'),
      throwsArgumentError,
    );
    await expectLater(
      () => auth.requestPasswordReset('alea@skinsight.id'),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('mode lokal/offline'),
        ),
      ),
    );
  });

  test('friendlyAuthError memetakan error reset password ke Bahasa Indonesia',
      () {
    expect(
      friendlyAuthError(TimeoutException('timeout')),
      contains('habis waktu'),
    );
    expect(
      friendlyAuthError(AuthRetryableFetchException(message: 'offline')),
      contains('Gagal terhubung ke internet'),
    );
    expect(
      friendlyAuthError(
        const AuthException(
          'For security purposes, you can only request this after 60 seconds.',
        ),
      ),
      contains('Terlalu banyak permintaan'),
    );
    expect(
      friendlyAuthError(const AuthException('Unable to validate email address')),
      'Masukkan alamat email yang valid.',
    );
    expect(
      friendlyAuthError(const AuthException('email_provider_disabled')),
      contains('belum diaktifkan'),
    );
  });
}
