import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/settings/font_settings.dart';
import '../core/theme/skin_theme.dart';
import '../features/about/presentation/skin_about_page.dart';
import '../features/auth/data/auth_service.dart';
import '../features/auth/models/auth_session.dart';
import '../features/auth/presentation/skin_login_page.dart';
import '../features/auth/presentation/skin_reset_password_page.dart';
import '../features/history/presentation/skin_history_page.dart';
import '../features/home/presentation/skin_home_page.dart';
import '../features/journeys/presentation/skin_journeys_page.dart';
import '../features/legal/presentation/skin_legal_pages.dart';
import '../features/notifications/presentation/skin_notifications_page.dart';
import '../features/onboarding/presentation/skin_onboarding_page.dart';
import '../features/profile/models/profile_data.dart';
import '../features/profile/presentation/skin_account_page.dart';
import '../features/profile/presentation/skin_profile_page.dart';
import '../features/scan/presentation/skin_result_page.dart';
import '../features/settings/presentation/skin_settings_page.dart';
import '../features/start/presentation/skin_start_page.dart';
import '../features/support/presentation/skin_help_page.dart';

class SkinSightApp extends StatefulWidget {
  const SkinSightApp({
    super.key,
    this.respectPersistedSession = false,
    this.initialPasswordRecovery = false,
    this.initialAuthError,
    this.authStateStream,
    this.authServiceOverride,
  });

  final bool respectPersistedSession;
  final bool initialPasswordRecovery;
  final Object? initialAuthError;
  final Stream<AuthState>? authStateStream;
  final AuthService? authServiceOverride;

  @override
  State<SkinSightApp> createState() => _SkinSightAppState();
}

class _SkinSightAppState extends State<SkinSightApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _routeObserver = _RecoveryRouteObserver();

  StreamSubscription<AuthState>? _authSubscription;
  bool _pendingRecoveryNavigation = false;

  bool _isSupabaseAvailable() {
    try {
      Supabase.instance.client;
      return true;
    } on Object {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialPasswordRecovery) {
      _scheduleResetPasswordNavigation();
    }
    if (widget.initialAuthError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handleAuthStreamError(widget.initialAuthError!);
        }
      });
    }
    _subscribeAuthEvents();
  }

  @override
  void didUpdateWidget(covariant SkinSightApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.authStateStream != oldWidget.authStateStream) {
      unawaited(_authSubscription?.cancel());
      _authSubscription = null;
      _subscribeAuthEvents();
    }
  }

  void _subscribeAuthEvents() {
    final stream = widget.authStateStream ??
        (_isSupabaseAvailable()
            ? Supabase.instance.client.auth.onAuthStateChange
            : null);
    if (stream == null) return;

    _authSubscription = stream.listen(
      (authState) {
        if (authState.event == AuthChangeEvent.passwordRecovery) {
          _scheduleResetPasswordNavigation();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _handleAuthStreamError(error);
      },
    );
  }

  void _scheduleResetPasswordNavigation() {
    if (_routeObserver.isOnResetPassword || _pendingRecoveryNavigation) return;

    final navigator = _navigatorKey.currentState;
    if (navigator != null) {
      _pushResetPassword(navigator);
      return;
    }

    _pendingRecoveryNavigation = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingRecoveryNavigation = false;
      final nav = _navigatorKey.currentState;
      if (mounted && nav != null && !_routeObserver.isOnResetPassword) {
        _pushResetPassword(nav);
      }
    });
  }

  void _pushResetPassword(NavigatorState navigator) {
    navigator.pushNamedAndRemoveUntil(
      '/reset-password',
      (route) =>
          route.settings.name == '/' ||
          route.settings.name == '/login' ||
          route.settings.name == '/home' ||
          route.isFirst,
    );
  }

  void _handleAuthStreamError(Object error) {
    if (error is AuthRetryableFetchException) return;
    if (error is! AuthException) return;

    final message = friendlyAuthError(error);
    final messenger = _scaffoldMessengerKey.currentState;
    if (messenger != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scaffoldMessengerKey.currentState
          ?.showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSupabaseAvailable = _isSupabaseAvailable();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ProfileData()),
        Provider<AuthService>(
          create: (_) =>
              widget.authServiceOverride ??
              (isSupabaseAvailable ? SupabaseAuthService() : FakeAuthService()),
        ),
      ],
      child: AnimatedBuilder(
        animation: SkinFontSettings.instance,
        builder: (context, _) => MaterialApp(
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _scaffoldMessengerKey,
          navigatorObservers: [_routeObserver],
          debugShowCheckedModeBanner: false,
          initialRoute:
              widget.respectPersistedSession && AuthSession.instance.isSignedIn
                  ? '/home'
                  : '/',
          theme: SkinTokens.theme(
            fontFamily: SkinFontSettings.instance.fontFamily,
          ),
          builder: skinTextScaleBuilder,
          routes: {
            '/': (_) => const SkinStartPage(),
            '/home': (_) => const SkinHomePage(),
            '/education': (_) => const SkinHomePage(initialIndex: 1),
            '/journeys': (_) => const SkinJourneysPage(),
            // Keep the old path working for existing deep links.
            '/catalog': (_) => const SkinHomePage(initialIndex: 1),
            '/about': (_) => const SkinAboutPage(),
            '/login': (_) => const SkinLoginPage(),
            '/register': (_) => const SkinLoginPage(initialRegisterMode: true),
            '/auth': (_) => const SkinLoginPage(),
            '/reset-password': (_) => const SkinResetPasswordPage(),
            '/onboarding': (_) => const SkinOnboardingPage(),
            '/help': (_) => const SkinHelpPage(),
            '/history': (_) => const SkinHistoryPage(),
            '/notifications': (_) => const SkinNotificationsPage(),
            '/profile': (_) => const SkinProfilePage(),
            '/account': (_) => const SkinAccountPage(),
            '/settings': (_) => const SkinSettingsPage(),
            '/privacy': (_) => const SkinPrivacyPage(),
            '/terms': (_) => const SkinTermsPage(),
            '/result': (_) => const SkinResultPage(),
          },
        ),
      ),
    );
  }
}

class _RecoveryRouteObserver extends NavigatorObserver {
  final Set<Route<dynamic>> _activeResetRoutes = <Route<dynamic>>{};

  bool get isOnResetPassword => _activeResetRoutes.isNotEmpty;

  bool _isResetRoute(Route<dynamic>? route) =>
      route?.settings.name == '/reset-password';

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_isResetRoute(route)) {
      _activeResetRoutes.add(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _activeResetRoutes.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _activeResetRoutes.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) {
      _activeResetRoutes.remove(oldRoute);
    }
    if (_isResetRoute(newRoute) && newRoute != null) {
      _activeResetRoutes.add(newRoute);
    }
  }
}

/// Terapkan ukuran tulisan pilihan pengguna di atas ukuran teks sistem HP.
Widget skinTextScaleBuilder(BuildContext context, Widget? child) {
  final media = MediaQuery.of(context);
  final systemScale = media.textScaler.scale(14) / 14;
  final scale = systemScale * SkinFontSettings.instance.textSize.scale;
  return MediaQuery(
    data: media.copyWith(textScaler: TextScaler.linear(scale)),
    child: child ?? const SizedBox.shrink(),
  );
}
