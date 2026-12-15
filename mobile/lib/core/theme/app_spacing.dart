/// Sistem jarak berbasis 8 px. Pakai konstanta ini, bukan angka langsung.
abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;

  /// Target sentuh minimum (WCAG / Material).
  static const touchTarget = 44.0;

}

/// Radius sudut yang dipakai bersama.
abstract final class AppRadii {
  static const pill = 999.0;
}
