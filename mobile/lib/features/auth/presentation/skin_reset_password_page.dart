import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/api/cloud_sync.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/skin_theme.dart';
import '../../../shared/widgets/design_system/skin_ui.dart';
import '../../../shared/widgets/skin_page_background.dart';
import '../../profile/models/profile_data.dart';
import '../data/auth_service.dart';
import '../models/auth_session.dart';

/// Halaman pembuatan password baru setelah pengguna mengetuk tautan pemulihan
/// (deep link `io.supabase.skinsight://login-callback/`) dari email reset.
class SkinResetPasswordPage extends StatefulWidget {
  const SkinResetPasswordPage({super.key});

  @override
  State<SkinResetPasswordPage> createState() => _SkinResetPasswordPageState();
}

class _SkinResetPasswordPageState extends State<SkinResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _submittedOnce = false;
  bool _busy = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _handleBack() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.maybePop();
    } else {
      navigator.pushReplacementNamed('/login');
    }
  }

  String? _validateConfirmPassword(String? value) {
    final confirm = value ?? '';
    if (confirm.isEmpty) {
      return 'Konfirmasi password perlu diisi.';
    }
    if (confirm != _passwordController.text) {
      return 'Konfirmasi password tidak cocok.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_submittedOnce) {
      setState(() => _submittedOnce = true);
    }
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_busy) return;

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);

    try {
      final auth = context.read<AuthService>();
      await auth.updatePassword(_passwordController.text);
      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);

      if (auth.isAuthenticated) {
        ProfileData.current?.syncFromAuthImmediate();
        unawaited(CloudSync.instance.refresh());
        AuthSession.instance.signIn();
        final destination = AuthSession.instance.hasCompletedOnboarding
            ? '/home'
            : '/onboarding';
        navigator.pushNamedAndRemoveUntil(destination, (_) => false);
      } else {
        navigator.pushNamedAndRemoveUntil('/login', (_) => false);
      }

      messenger.showSnackBar(
        const SnackBar(
          content: Text('Password baru berhasil disimpan.'),
        ),
      );
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = '${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData prefixIcon,
    required Widget suffixIcon,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SkinTokens.radiusSm),
      borderSide: const BorderSide(color: SkinTokens.border),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: AppColors.mistBottom,
      prefixIcon: Icon(prefixIcon, color: SkinTokens.muted, size: 20),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SkinTokens.radiusSm),
        borderSide: const BorderSide(color: SkinTokens.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SkinTokens.radiusSm),
        borderSide: const BorderSide(color: SkinTokens.coral),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SkinTokens.radiusSm),
        borderSide: const BorderSide(color: SkinTokens.coral, width: 1.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SkinTokens.background,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: SkinPageBackground(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth < 360 || constraints.maxHeight < 680;
                final horizontalPadding = compact ? 16.0 : 24.0;
                final verticalPadding = compact ? 10.0 : 16.0;
                final minBodyHeight = math.max(
                  0.0,
                  constraints.maxHeight - verticalPadding * 2,
                );
                final reserveTopForBack = constraints.maxHeight < 760;

                return SingleChildScrollView(
                  key: const Key('reset-password-scroll'),
                  physics: const ClampingScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: verticalPadding,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 420,
                        minHeight: minBodyHeight,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            child: SkinCircleButton(
                              key: const Key('reset-password-back'),
                              tooltip: 'Kembali',
                              icon: Icons.arrow_back_ios_new_rounded,
                              onPressed: _busy ? null : _handleBack,
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              top: reserveTopForBack ? 52 : 0,
                            ),
                            child: SkinCard(
                              key: const Key('reset-password-card'),
                              color: SkinTokens.surface,
                              borderColor: SkinTokens.border,
                              radius: compact ? 24 : 28,
                              padding: EdgeInsets.all(compact ? 20 : 26),
                              child: Form(
                                key: _formKey,
                                autovalidateMode: _submittedOnce
                                    ? AutovalidateMode.onUserInteraction
                                    : AutovalidateMode.disabled,
                                child: AutofillGroup(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Center(
                                        child: SkinIconTile(
                                          icon: Icons.lock_reset_rounded,
                                          size: compact ? 48 : 54,
                                        ),
                                      ),
                                      SizedBox(height: compact ? 14 : 18),
                                      Text(
                                        'Buat password baru',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: compact ? 20.5 : 22,
                                          fontWeight: FontWeight.w800,
                                          color: SkinTokens.ink,
                                          letterSpacing: -0.45,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Masukkan password baru untuk mengamankan kembali akun SkinSight-mu.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: compact ? 13 : 13.5,
                                          height: 1.45,
                                          color: SkinTokens.muted,
                                        ),
                                      ),
                                      SizedBox(height: compact ? 18 : 22),
                                      TextFormField(
                                        key: const Key('reset-password-new'),
                                        controller: _passwordController,
                                        obscureText: _obscurePassword,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        autofillHints: const [
                                          AutofillHints.newPassword,
                                        ],
                                        textInputAction: TextInputAction.next,
                                        enabled: !_busy,
                                        validator: validateNewPasswordInput,
                                        onChanged: (_) {
                                          if (_submittedOnce) {
                                            _formKey.currentState?.validate();
                                          }
                                        },
                                        decoration: _fieldDecoration(
                                          label: 'Password baru',
                                          hint: 'Minimal 6 karakter',
                                          prefixIcon:
                                              Icons.lock_outline_rounded,
                                          suffixIcon: IconButton(
                                            key: const Key(
                                              'reset-password-new-visibility',
                                            ),
                                            tooltip: _obscurePassword
                                                ? 'Tampilkan password baru'
                                                : 'Sembunyikan password baru',
                                            icon: Icon(
                                              _obscurePassword
                                                  ? Icons
                                                      .visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                              color: SkinTokens.muted,
                                              size: 20,
                                            ),
                                            onPressed: () => setState(() {
                                              _obscurePassword =
                                                  !_obscurePassword;
                                            }),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        key:
                                            const Key('reset-password-confirm'),
                                        controller: _confirmController,
                                        obscureText: _obscureConfirmPassword,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        autofillHints: const [
                                          AutofillHints.newPassword,
                                        ],
                                        textInputAction: TextInputAction.done,
                                        enabled: !_busy,
                                        validator: _validateConfirmPassword,
                                        onFieldSubmitted: (_) => _submit(),
                                        decoration: _fieldDecoration(
                                          label: 'Konfirmasi password baru',
                                          hint: 'Ulangi password baru',
                                          prefixIcon:
                                              Icons.verified_user_outlined,
                                          suffixIcon: IconButton(
                                            key: const Key(
                                              'reset-password-confirm-visibility',
                                            ),
                                            tooltip: _obscureConfirmPassword
                                                ? 'Tampilkan konfirmasi password'
                                                : 'Sembunyikan konfirmasi password',
                                            icon: Icon(
                                              _obscureConfirmPassword
                                                  ? Icons
                                                      .visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                              color: SkinTokens.muted,
                                              size: 20,
                                            ),
                                            onPressed: () => setState(() {
                                              _obscureConfirmPassword =
                                                  !_obscureConfirmPassword;
                                            }),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      const Row(
                                        children: [
                                          Icon(
                                            Icons.info_outline_rounded,
                                            size: 15,
                                            color: SkinTokens.muted,
                                          ),
                                          SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Gunakan minimal 6 karakter.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: SkinTokens.muted,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (_errorMessage != null) ...[
                                        const SizedBox(height: 14),
                                        SkinNotice(
                                          key: const Key(
                                            'reset-password-error',
                                          ),
                                          dense: true,
                                          tone: SkinTone.danger,
                                          icon: Icons.error_outline_rounded,
                                          message: _errorMessage!,
                                        ),
                                      ],
                                      SizedBox(height: compact ? 18 : 22),
                                      SkinGradientButton(
                                        key: const Key('reset-password-submit'),
                                        label: _busy
                                            ? 'Menyimpan...'
                                            : 'Simpan password',
                                        icon: Icons.check_rounded,
                                        busy: _busy,
                                        onPressed: _busy ? null : _submit,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
