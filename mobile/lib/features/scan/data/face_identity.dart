import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_litert/flutter_litert.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

/// Membuat "sidik wajah" (embedding 128 angka) dengan MobileFaceNet.
///
/// Model: Qualcomm AI Hub MobileFaceNet (Apache-2.0, berdasarkan
/// github.com/foamliu/MobileFaceNet). Input: wajah 112x112 RGB bernilai 0..1
/// (NCHW, dua input identik), output: [2, 128]. Dua wajah dianggap orang yang
/// sama bila kemiripan kosinus sidiknya di atas ambang [FaceLock].
class FaceIdentity {
  FaceIdentity._();
  static final FaceIdentity instance = FaceIdentity._();

  static const _asset = 'assets/ml_models/face_recognizer.tflite';
  static const int _size = 112;
  // Kotak wajah ML Kit diperluas sedikit agar dahi dan dagu ikut, mirip data latih.
  static const double _boxScale = 1.2;

  Interpreter? _interpreter;
  Future<void>? _loading;

  Future<void> _ensureLoaded() => _loading ??= () async {
        final interpreter = await Interpreter.fromAsset(
          _asset,
          options: InterpreterOptions()..threads = 2,
        );
        final shape = interpreter.getInputTensor(0).shape;
        if (shape.toString() != const [1, 3, _size, _size].toString()) {
          interpreter.close();
          throw StateError('Input model pengenal wajah tidak sesuai: $shape');
        }
        if (!interpreter.isAllocated) interpreter.allocateTensors();
        _interpreter = interpreter;
      }();

  /// Sidik wajah ternormalisasi (panjang vektor = 1) untuk [face] pada [image].
  Future<List<double>> embed(img.Image image, Face face) async {
    try {
      await _ensureLoaded();
    } catch (_) {
      _loading = null; // izinkan percobaan ulang pada scan berikutnya
      rethrow;
    }
    final input = prepareInput(image, face);
    // Output [2, 128] disalin ke satu Float32List datar (jalur salin byte
    // langsung di flutter_litert). Wadah bertingkat List<Float32List> membuat
    // library mengisinya dengan List<double> sehingga gagal tipe data.
    final output = Float32List(2 * 128);
    _interpreter!.runForMultipleInputs([input, input], {0: output});
    return normalize(output.sublist(0, 128));
  }

  /// Potong wajah persegi, luruskan kemiringan mata, ubah ke 112x112 NCHW 0..1.
  static Float32List prepareInput(img.Image image, Face face) {
    final box = face.boundingBox;
    final side = math.max(box.width, box.height) * _boxScale;
    final cx = box.center.dx;
    final cy = box.center.dy;

    // Ambil area lebih besar dulu agar sudut tidak kosong setelah diputar.
    final big = side * 1.5;
    final x1 = (cx - big / 2).round().clamp(0, image.width - 1).toInt();
    final y1 = (cy - big / 2).round().clamp(0, image.height - 1).toInt();
    final x2 = (cx + big / 2).round().clamp(x1 + 1, image.width).toInt();
    final y2 = (cy + big / 2).round().clamp(y1 + 1, image.height).toInt();
    var region = img.copyCrop(image, x: x1, y: y1, width: x2 - x1, height: y2 - y1);

    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    if (leftEye != null && rightEye != null) {
      final angle = math.atan2(
            (rightEye.y - leftEye.y).toDouble(),
            (rightEye.x - leftEye.x).toDouble(),
          ) *
          180 /
          math.pi;
      // Mata ML Kit bisa tertukar kiri-kanan tergantung kamera; luruskan ke ±90°.
      var tilt = angle;
      if (tilt > 90) tilt -= 180;
      if (tilt < -90) tilt += 180;
      if (tilt.abs() > 3) {
        region = img.copyRotate(region, angle: -tilt);
      }
    }

    // Potong persegi di tengah area (pusat wajah) sebesar `side`.
    final crop = math.min(side.round(), math.min(region.width, region.height));
    final face112 = img.copyResize(
      img.copyCrop(
        region,
        x: ((region.width - crop) / 2).round(),
        y: ((region.height - crop) / 2).round(),
        width: crop,
        height: crop,
      ),
      width: _size,
      height: _size,
      interpolation: img.Interpolation.linear,
    );

    const plane = _size * _size;
    final input = Float32List(3 * plane);
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        final pixel = face112.getPixel(x, y);
        final offset = y * _size + x;
        input[offset] = pixel.r / 255.0;
        input[plane + offset] = pixel.g / 255.0;
        input[2 * plane + offset] = pixel.b / 255.0;
      }
    }
    return input;
  }

  static List<double> normalize(List<double> vector) {
    var sum = 0.0;
    for (final v in vector) {
      sum += v * v;
    }
    final norm = math.sqrt(sum);
    if (norm == 0) return List<double>.filled(vector.length, 0);
    return [for (final v in vector) v / norm];
  }

  /// Kemiripan kosinus dua sidik wajah (−1..1; makin tinggi makin mirip).
  static double similarity(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return -1;
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return -1;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }
}
