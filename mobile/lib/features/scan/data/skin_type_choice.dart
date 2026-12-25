import 'package:flutter/foundation.dart';

/// Jenis kulit yang dipilih sendiri oleh pengguna, bila hasil scan terasa
/// kurang cocok.
///
/// Berlaku untuk seluruh akun: hasil scan, riwayat, dan timeline memakai
/// pilihan ini sampai pengguna kembali ke hasil scan. Hasil scan aslinya tidak
/// pernah ditimpa. Penyimpanan ke akun diurus `ProfileData.chooseSkinType`.
class SkinTypeChoice extends ChangeNotifier {
  SkinTypeChoice._();
  static final instance = SkinTypeChoice._();

  static const options = <String>['Dry', 'Oily', 'Combination', 'Normal'];

  String? _value;

  /// Null berarti mengikuti hasil scan.
  String? get value => _value;

  /// Jenis kulit yang ditampilkan untuk hasil scan [scanned].
  String? resolve(String? scanned) => _value ?? scanned;

  /// Nilai di luar [options] (mis. data lama) dianggap belum memilih.
  void apply(String? value) {
    final next = options.contains(value) ? value : null;
    if (next == _value) return;
    _value = next;
    notifyListeners();
  }
}
