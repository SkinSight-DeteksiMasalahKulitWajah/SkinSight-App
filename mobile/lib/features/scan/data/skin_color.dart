import 'dart:math' as math;

/// sRGB (0..1) ke CIELAB (D65): (L*, a*, b*).
///
/// a* adalah sumbu hijau–merah (naik pada kemerahan dan jerawat meradang),
/// b* sumbu biru–kuning (naik pada keropeng/krusta), L* kecerahan (turun pada
/// PIH dan tahi lalat).
(double, double, double) srgbToLab(double r, double g, double b) {
  double lin(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  final rl = lin(r), gl = lin(g), bl = lin(b);
  final x = (0.4124 * rl + 0.3576 * gl + 0.1805 * bl) / 0.95047;
  final y = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
  final z = (0.0193 * rl + 0.1192 * gl + 0.9505 * bl) / 1.08883;
  double f(double t) =>
      t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final fx = f(x), fy = f(y), fz = f(z);
  return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
}
