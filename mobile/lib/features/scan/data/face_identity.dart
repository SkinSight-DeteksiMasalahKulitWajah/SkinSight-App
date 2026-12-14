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
  ///
  /// `aligned`: wajah diselaraskan 5 titik (mata, hidung, sudut mulut) seperti
  /// data latih model; jauh lebih stabil dan lebih membedakan orang.
  /// `legacy`: potongan kotak lama, hanya untuk mencocokkan wajah yang
  /// didaftarkan sebelum penyelarasan dipakai.
  Future<({List<double> aligned, List<double> legacy})> embed(
      img.Image image, Face face) async {
    try {
      await _ensureLoaded();
    } catch (_) {
      _loading = null; // izinkan percobaan ulang pada scan berikutnya
      rethrow;
    }
    final legacyInput = prepareInput(image, face);
    final alignedInput = prepareAlignedInput(image, face) ?? legacyInput;
    // Model menerima dua wajah sekaligus; output [2, 128] disalin ke satu
    // Float32List datar (jalur salin byte langsung di flutter_litert). Wadah
    // bertingkat List<Float32List> membuat library mengisinya dengan
    // List<double> sehingga gagal tipe data.
    final output = Float32List(2 * 128);
    _interpreter!
        .runForMultipleInputs([alignedInput, legacyInput], {0: output});
    return (
      aligned: normalize(output.sublist(0, 128)),
      legacy: normalize(output.sublist(128, 256)),
    );
  }

  /// Posisi 5 titik wajah standar pada gambar 112x112 (urut gambar kiri-kanan):
  /// mata, mata, hidung, sudut mulut, sudut mulut.
  static const _template = <List<double>>[
    [38.2946, 51.6963],
    [73.5318, 51.5014],
    [56.0252, 71.7366],
    [41.5493, 92.3655],
    [70.7299, 92.2041],
  ];

  /// Wajah 112x112 yang diselaraskan ke [_template] dengan transformasi
  /// similaritas (geser, putar, skala). Null bila titik wajah tidak lengkap.
  static Float32List? prepareAlignedInput(img.Image image, Face face) {
    math.Point<int>? at(FaceLandmarkType type) =>
        face.landmarks[type]?.position;
    final eyes = [at(FaceLandmarkType.leftEye), at(FaceLandmarkType.rightEye)];
    final nose = at(FaceLandmarkType.noseBase);
    final mouth = [
      at(FaceLandmarkType.leftMouth),
      at(FaceLandmarkType.rightMouth),
    ];
    if (nose == null || eyes.contains(null) || mouth.contains(null)) {
      return null;
    }
    // Urutkan menurut posisi di gambar agar tidak bergantung pada kamera cermin.
    eyes.sort((a, b) => a!.x.compareTo(b!.x));
    mouth.sort((a, b) => a!.x.compareTo(b!.x));
    final src = [
      for (final p in [...eyes, nose, ...mouth])
        [p!.x.toDouble(), p.y.toDouble()],
    ];
    final m = similarityTransform(src, _template);
    if (m == null) return null;
    return _sampleAligned(image, m);
  }

  /// Transformasi similaritas kuadrat terkecil (Umeyama, tanpa cermin) yang
  /// memetakan [src] ke [dst]: `[a, b, tx, ty]` untuk
  /// x' = a·x − b·y + tx, y' = b·x + a·y + ty.
  static List<double>? similarityTransform(
      List<List<double>> src, List<List<double>> dst) {
    final n = src.length;
    var sx = 0.0, sy = 0.0, dx = 0.0, dy = 0.0;
    for (var i = 0; i < n; i++) {
      sx += src[i][0];
      sy += src[i][1];
      dx += dst[i][0];
      dy += dst[i][1];
    }
    sx /= n;
    sy /= n;
    dx /= n;
    dy /= n;
    var norm = 0.0, dot = 0.0, cross = 0.0;
    for (var i = 0; i < n; i++) {
      final ax = src[i][0] - sx, ay = src[i][1] - sy;
      final bx = dst[i][0] - dx, by = dst[i][1] - dy;
      norm += ax * ax + ay * ay;
      dot += ax * bx + ay * by;
      cross += ax * by - ay * bx;
    }
    if (norm < 1e-6) return null;
    final a = dot / norm, b = cross / norm;
    return [a, b, dx - (a * sx - b * sy), dy - (b * sx + a * sy)];
  }

  /// Ambil 112x112 (bilinear, luar gambar = hitam) ke NCHW 0..1.
  static Float32List _sampleAligned(img.Image image, List<double> m) {
    final a = m[0], b = m[1], tx = m[2], ty = m[3];
    final det = a * a + b * b;
    const plane = _size * _size;
    final input = Float32List(3 * plane);
    final w = image.width, h = image.height;
    for (var v = 0; v < _size; v++) {
      for (var u = 0; u < _size; u++) {
        // Balikan transformasi: koordinat gambar asal untuk piksel (u, v).
        final px = u - tx, py = v - ty;
        final x = (a * px + b * py) / det;
        final y = (-b * px + a * py) / det;
        final x0 = x.floor(), y0 = y.floor();
        final fx = x - x0, fy = y - y0;
        var r = 0.0, g = 0.0, bl = 0.0;
        for (var k = 0; k < 4; k++) {
          final xi = x0 + (k & 1), yi = y0 + (k >> 1);
          if (xi < 0 || yi < 0 || xi >= w || yi >= h) continue;
          final weight =
              ((k & 1) == 1 ? fx : 1 - fx) * ((k >> 1) == 1 ? fy : 1 - fy);
          final pixel = image.getPixel(xi, yi);
          r += pixel.r * weight;
          g += pixel.g * weight;
          bl += pixel.b * weight;
        }
        final offset = v * _size + u;
        input[offset] = r / 255.0;
        input[plane + offset] = g / 255.0;
        input[2 * plane + offset] = bl / 255.0;
      }
    }
    return input;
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
    var region =
        img.copyCrop(image, x: x1, y: y1, width: x2 - x1, height: y2 - y1);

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
