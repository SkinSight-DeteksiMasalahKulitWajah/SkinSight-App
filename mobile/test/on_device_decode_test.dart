import 'dart:ui' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/scan/models/skin_analysis.dart';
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
      ([0.5, 0.95, 0.2, 0.02], [0.0, 0.0, 0.0, 0.0, 0.20]),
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
      (
        [0.7, 0.7, 0.1, 0.1],
        [0.01, 0.0, 0.0, 0.0, 0.0]
      ), // di bawah ambang 0.15
    ]));
    expect(kept, hasLength(1));
    expect(kept.single.$2, closeTo(0.6, 1e-9));
  });

  test('PIH di dalam area kemerahan dihitung sebagai jerawat', () {
    final boxes = <SkinVisualBox>[
      const SkinVisualBox(
          label: 'Redness',
          score: 0.5,
          normalizedRect: Rect.fromLTRB(0.2, 0.4, 0.5, 0.7)),
      const SkinVisualBox(
          label: 'PIH',
          score: 0.4,
          normalizedRect: Rect.fromLTRB(0.3, 0.5, 0.34, 0.54)),
      const SkinVisualBox(
          label: 'PIH',
          score: 0.45,
          normalizedRect: Rect.fromLTRB(0.6, 0.1, 0.64, 0.14)),
    ];
    final counts = {'PIH': 2, 'Acne': 0, 'Redness': 1};
    final conf = {'PIH': 0.45, 'Redness': 0.5};
    SkinOnDeviceAnalyzer.relabelInflamedPih(boxes,
        detectionCounts: counts, confidences: conf);
    expect(boxes.map((b) => b.label), ['Redness', 'Acne', 'PIH']);
    expect(counts['Acne'], 1);
    expect(counts['PIH'], 1);
    expect(conf['Acne'], 0.4);
  });

  test('jerawat yang terdeteksi dua kali digabung, jerawat berdekatan tidak',
      () {
    final kept = SkinOnDeviceAnalyzer.mergeAcneBoxes([
      // Jerawat A di dua ubin: kotak bergeser, IoU rendah.
      (rect: const Rect.fromLTRB(100, 100, 120, 120), score: 0.6),
      (rect: const Rect.fromLTRB(108, 104, 132, 128), score: 0.4),
      // Jerawat B bersebelahan dengan A, hanya bersinggungan tipis.
      (rect: const Rect.fromLTRB(118, 100, 138, 120), score: 0.5),
      // Jerawat C jauh.
      (rect: const Rect.fromLTRB(300, 300, 316, 316), score: 0.3),
    ]);
    expect(kept.map((k) => k.score), [0.6, 0.5, 0.3]);
  });
}
