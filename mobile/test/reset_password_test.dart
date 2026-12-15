import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:skinsight/app/skin_sight_app.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/auth/data/auth_service.dart';
import 'package:skinsight/features/auth/models/auth_session.dart';
import 'package:skinsight/features/auth/presentation/skin_reset_password_page.dart';
import 'package:skinsight/features/profile/models/profile_data.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

bool _fontsLoaded = false;

Future<void> _ensureAppFontsLoaded() async {
  if (_fontsLoaded) return;
  final loader = FontLoader('PlusJakartaSans');
  for (final path in const [
    'assets/fonts/PlusJakartaSans-Light.ttf',
    'assets/fonts/PlusJakartaSans-Regular.ttf',
    'assets/fonts/PlusJakartaSans-Medium.ttf',
    'assets/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/fonts/PlusJakartaSans-Bold.ttf',
    'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
  }
  await loader.load();
  _fontsLoaded = true;
}

class _DelayedUpdatePasswordAuthService extends FakeAuthService {
  _DelayedUpdatePasswordAuthService(this.completer);

  final Completer<void> completer;

  @override
  Future<void> updatePassword(String newPassword) async {
    await completer.future;
    await super.updatePassword(newPassword);
  }
}

Widget _buildDirectResetApp({required AuthService authService}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ProfileData()),
      Provider<AuthService>(create: (_) => authService),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: SkinTokens.theme(),
      home: const SkinResetPasswordPage(),
      routes: {
        '/home': (_) => const Scaffold(body: Center(child: Text('HOME_PAGE'))),
        '/onboarding': (_) =>
            const Scaffold(body: Center(child: Text('ONBOARDING_PAGE'))),
        '/login': (_) =>
            const Scaffold(body: Center(child: Text('LOGIN_PAGE'))),
      },
    ),
  );
}

void main() {
  setUpAll(() async {
    await _ensureAppFontsLoaded();
  });

  setUp(() {
    AuthSession.instance.signOut();
    AuthSession.instance.completeOnboarding();
  });

  testWidgets('SkinResetPasswordPage memvalidasi input & toggle visibilitas',
      (tester) async {
    final fakeAuth = FakeAuthService();
    await tester.pumpWidget(_buildDirectResetApp(authService: fakeAuth));
    await tester.pumpAndSettle();

    // Submit kosong
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Password baru perlu diisi.'), findsOneWidget);
    expect(find.text('Konfirmasi password perlu diisi.'), findsOneWidget);

    // Input pendek
    await tester.enterText(find.byKey(const Key('reset-password-new')), '123');
    await tester.enterText(
      find.byKey(const Key('reset-password-confirm')),
      '123',
    );
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Password minimal 6 karakter.'), findsOneWidget);

    // Konfirmasi tidak cocok
    await tester.enterText(
      find.byKey(const Key('reset-password-new')),
      'rahasia123',
    );
    await tester.enterText(
      find.byKey(const Key('reset-password-confirm')),
      'beda123',
    );
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi password tidak cocok.'), findsOneWidget);

    // Toggle visibilitas
    expect(find.byTooltip('Tampilkan password baru'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reset-password-new-visibility')));
    await tester.pump();
    expect(find.byTooltip('Sembunyikan password baru'), findsOneWidget);

    expect(find.byTooltip('Tampilkan konfirmasi password'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reset-password-confirm-visibility')));
    await tester.pump();
    expect(find.byTooltip('Sembunyikan konfirmasi password'), findsOneWidget);
  });

  testWidgets('SkinResetPasswordPage submit sukses & state loading',
      (tester) async {
    final completer = Completer<void>();
    final fakeAuth = _DelayedUpdatePasswordAuthService(completer);

    await tester.pumpWidget(_buildDirectResetApp(authService: fakeAuth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('reset-password-new')),
      'baru12345',
    );
    await tester.enterText(
      find.byKey(const Key('reset-password-confirm')),
      'baru12345',
    );
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete();
    await tester.pumpAndSettle();

    expect(fakeAuth.updatedPasswords, ['baru12345']);
    expect(find.text('HOME_PAGE'), findsOneWidget);
    expect(find.text('Password baru berhasil disimpan.'), findsOneWidget);
  });

  testWidgets('SkinResetPasswordPage menampilkan error jika gagal simpan',
      (tester) async {
    final fakeAuth = FakeAuthService(
      simulatedUpdatePasswordError:
          Exception('Password baru harus berbeda dari password sebelumnya.'),
    );

    await tester.pumpWidget(_buildDirectResetApp(authService: fakeAuth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('reset-password-new')),
      'baru12345',
    );
    await tester.enterText(
      find.byKey(const Key('reset-password-confirm')),
      'baru12345',
    );
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reset-password-error')), findsOneWidget);
    expect(
      find.text('Password baru harus berbeda dari password sebelumnya.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reset-password-card')), findsOneWidget);
  });

  testWidgets('SkinSightApp warm-start menavigasi saat event passwordRecovery',
      (tester) async {
    final controller = StreamController<AuthState>.broadcast();
    addTearDown(controller.close);
    final fakeAuth = FakeAuthService();

    await tester.pumpWidget(
      SkinSightApp(
        authStateStream: controller.stream,
        authServiceOverride: fakeAuth,
      ),
    );
    await tester.pumpAndSettle();

    controller.add(const AuthState(AuthChangeEvent.passwordRecovery, null));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reset-password-card')), findsOneWidget);

    // Event duplikat tidak boleh mem-push rute kedua.
    controller.add(const AuthState(AuthChangeEvent.passwordRecovery, null));
    await tester.pumpAndSettle();
    expect(find.byType(SkinResetPasswordPage), findsOneWidget);

    // Submit password baru.
    await tester.enterText(
      find.byKey(const Key('reset-password-new')),
      'aman12345',
    );
    await tester.enterText(
      find.byKey(const Key('reset-password-confirm')),
      'aman12345',
    );
    await tester.tap(find.byKey(const Key('reset-password-submit')));
    await tester.pumpAndSettle();

    expect(fakeAuth.updatedPasswords, ['aman12345']);
    expect(find.text('Password baru berhasil disimpan.'), findsOneWidget);
  });

  testWidgets('SkinSightApp cold-start membuka SkinResetPasswordPage',
      (tester) async {
    final fakeAuth = FakeAuthService();

    await tester.pumpWidget(
      SkinSightApp(
        initialPasswordRecovery: true,
        authServiceOverride: fakeAuth,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reset-password-card')), findsOneWidget);
  });

  testWidgets('SkinSightApp menangani error stream auth tanpa crash',
      (tester) async {
    final controller = StreamController<AuthState>.broadcast();
    addTearDown(controller.close);

    await tester.pumpWidget(
      SkinSightApp(
        authStateStream: controller.stream,
        authServiceOverride: FakeAuthService(),
      ),
    );
    await tester.pumpAndSettle();

    controller.addError(
      const AuthException(
        'Email link is invalid or has expired',
        code: 'otp_expired',
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Tautan reset password sudah kedaluwarsa atau tidak valid. Silakan minta tautan baru.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('SkinResetPasswordPage bebas overflow di layar kecil & landscape',
      (tester) async {
    final fakeAuth = FakeAuthService();

    for (final size in const [Size(320, 568), Size(740, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });

      await tester.pumpWidget(_buildDirectResetApp(authService: fakeAuth));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
