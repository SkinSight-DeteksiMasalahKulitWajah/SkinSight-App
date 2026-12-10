import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/scan/data/skin_on_device_analyzer.dart';

/// Bangun keluaran YOLO palsu berbentuk [1][4 + kelas][anchor].
/// Setiap anchor: kotak (cx, cy, w, h) ternormalisasi + skor per kelas.
List<Object> _prediction(List<(List<double> box, List<double> scores)> anchors,
    {int classCount = 5}) {
  final channels = List.generate(4 + classCount, (_) => <double>[]);
  for (final (box, scores) in anchors) {
    for (var i = 0; i < 4; i++) {
      channels[i].add(box[i]);
    }
    for (var c = 0; c < classCount; c++) {
      channels[4 + c].add(scores[c]);
    }
  }
  return [channels];
}

void main() {
  final analyzer = SkinOnDeviceAnalyzer.instance;
  const acne = 0, wrinkle = 4;

  test('satu area dengan jerawat dan kerutan menghasilkan kedua kelas', () {
    final kept = analyzer.decodeAndSuppressForTesting(_prediction([
      ([0.5, 0.5, 0.1, 0.1], [0.80, 0.0, 0.0, 0.0, 0.30]),
    ]));
    final classes = kept.map((e) => e.$1).toSet();
    expect(classes, containsAll([acne, wrinkle]));
  });

  test('kerutan berskor rendah tidak tersingkir oleh banyak kotak kelas lain',
      () {
    final anchors = <(List<double>, List<double>)>[
      // 150 jerawat berskor tinggi di posisi berbeda (tidak saling tumpang tindih).
      for (var i = 0; i < 150; i++)
        (
          [0.02 + (i % 15) * 0.065, 0.02 + (i ~/ 15) * 0.09, 0.01, 0.01],
          [0.9, 0.0, 0.0, 0.0, 0.0]
        ),
      // Satu kerutan berskor rendah.
      ([0.5, 0.95, 0.2, 0.02], [0.0, 0.0, 0.0, 0.0, 0.12]),
    ];
    final kept = analyzer.decodeAndSuppressForTesting(_prediction(anchors));
    expect(kept.where((e) => e.$1 == wrinkle), hasLength(1));
    // Batas per kelas: jerawat maksimal 100 kotak.
    expect(kept.where((e) => e.$1 == acne).length, lessThanOrEqualTo(100));
  });

  test('skor di bawah ambang tetap dibuang dan kotak kembar disatukan', () {
    final kept = analyzer.decodeAndSuppressForTesting(_prediction([
      ([0.3, 0.3, 0.1, 0.1], [0.6, 0.0, 0.0, 0.0, 0.0]),
      ([0.3, 0.3, 0.1, 0.1], [0.5, 0.0, 0.0, 0.0, 0.0]), // tumpang tindih penuh
      ([0.7, 0.7, 0.1, 0.1], [0.01, 0.0, 0.0, 0.0, 0.0]), // di bawah ambang 0.05
    ]));
    expect(kept, hasLength(1));
    expect(kept.single.$2, closeTo(0.6, 1e-9));
  });
}
