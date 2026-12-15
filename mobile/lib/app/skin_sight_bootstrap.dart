import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api/cloud_sync.dart';
import '../core/settings/font_settings.dart';
import '../core/theme/skin_theme.dart';
import '../features/auth/models/auth_session.dart';
import '../features/history/data/skin_history_repository.dart';
import '../features/journeys/data/skin_journey_store.dart';
import '../features/notifications/data/skin_notification_center.dart';
import '../features/profile/models/profile_data.dart';
import 'skin_sight_app.dart';
import 'skin_sight_splash_screen.dart';

void runSkinSight() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _SkinSightBootstrap());
}

class _SkinSightBootstrap extends StatefulWidget {
  const _SkinSightBootstrap();

  @override
  State<_SkinSightBootstrap> createState() => _SkinSightBootstrapState();
}

class _SkinSightBootstrapState extends State<_SkinSightBootstrap> {
  bool _ready = false;
  bool _pendingPasswordRecovery = false;
  Object? _pendingAuthError;
  StreamSubscription<AuthState>? _bootstrapAuthSub;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  @override
  void dispose() {
    unawaited(_bootstrapAuthSub?.cancel());
    super.dispose();
  }

  void _attachBootstrapAuthListener() {
    if (!mounted || _bootstrapAuthSub != null) return;
    try {
      _bootstrapAuthSub =
          Supabase.instance.client.auth.onAuthStateChange.listen(
        (authState) {
          if (authState.event == AuthChangeEvent.passwordRecovery) {
            _pendingPasswordRecovery = true;
          }
        },
        onError: (Object error, StackTrace _) {
          if (error is! AuthRetryableFetchException) {
            _pendingAuthError = error;
          }
        },
      );
    } on Object {
      // Supabase tidak aktif.
    }
  }

  Future<void> _loadPreferences() async {
    try {
      await Future.wait([
        SkinFontSettings.instance.load(),
        AuthSession.instance.load(),
        _initializeSupabase().whenComplete(_attachBootstrapAuthListener),
      ]);

      // Tarik data pengguna (profil, riwayat scan, journey, notifikasi) dari server/Supabase.
      CloudSync.instance
        ..attach([
          ProfileData.syncTarget,
          SkinHistoryRepository.instance,
          SkinJourneyStore.instance,
          SkinNotificationCenter.instance,
        ])
        ..start();

      // Verifikasi sesi nyata: Jika Supabase aktif tapi tidak ada session aktif,
      // reset session lokal agar tidak otomatis lompat ke dashboard.
      try {
        if (Supabase.instance.client.auth.currentSession == null) {
          AuthSession.instance.signOut();
        }
      } catch (_) {
        // Mode offline/widget test
      }
    } catch (error, stackTrace) {
      debugPrint('Startup preferences could not be loaded: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      unawaited(_bootstrapAuthSub?.cancel());
      _bootstrapAuthSub = null;
      if (mounted) setState(() => _ready = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return SkinSightApp(
        respectPersistedSession: true,
        initialPasswordRecovery: _pendingPasswordRecovery,
        initialAuthError: _pendingAuthError,
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: SkinTokens.theme(),
      home: const SkinSightSplashScreen(),
    );
  }
}

Future<void> _initializeSupabase() async {
  const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://pzszjjjyrwdfehfwczyo.supabase.co',
  );
  const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_JHgDQ5XHEsw9dlaXe3fuNw_Zs0gVyq1',
  );
  if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) return;

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabaseAnonKey,
  );
}
