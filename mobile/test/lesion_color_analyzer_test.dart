import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:skinsight/features/scan/data/lesion_color_analyzer.dart';
import 'package:skinsight/features/scan/models/skin_analysis.dart';

const _size = 400;
const _face = Rect.fromLTRB(40, 20, 360, 400);
const _skin = [224, 180, 155];

// Landmark di luar zona uji agar mata/hidung/bibir tidak menutupi bintik.
const _points = FacePoints(
  leftEye: Offset(120, 150),
  rightEye: Offset(280, 150),
  noseBase: Offset(200, 250),
  mouthLeft: Offset(160, 330),
  mouthRight: Offset(240, 330),
  mouthBottom: Offset(200, 345),
);

img.Image _syntheticFace({int seed = 3}) {
  final random = math.Random(seed);
  final image = img.Image(width: _size, height: _size);
  img.fill(image, color: img.ColorRgb8(200, 200, 205));
  for (var y = _face.top.toInt(); y < _face.bottom; y++) {
    for (var x = _face.left.toInt(); x < _face.right; x++) {
      int n(int v) => (v + random.nextInt(5) - 2).clamp(0, 255);
      image.setPixelRgb(x, y, n(_skin[0]), n(_skin[1]), n(_skin[2]));
    }
  }
  return image;
}

void _disc(img.Image image, int cx, int cy, int r, List<int> rgb) {
  for (var y = cy - r; y <= cy + r; y++) {
    for (var x = cx - r; x <= cx + r; x++) {
      if ((x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r) {
        image.setPixelRgb(x, y, rgb[0], rgb[1], rgb[2]);
      }
    }
  }
}

// Î”L* ~ -12 terhadap kulit, a* hampir sama: seperti PIH asli (Î”L -8..-16).
const _brownPih = [192, 150, 128];
const _redAcne = [214, 120, 118];
const _blackMole = [60, 45, 45];
const _yellowCrust = [214, 170, 80];
// Cokelat pekat seperti freckles: lebih gelap ~12 dan lebih pekat dari kulit.
const _freckle = [200, 145, 115];

Rect _norm(double l, double t, double r, double b) =>
    Rect.fromLTRB(l / _size, t / _size, r / _size, b / _size);

List<LesionSpot> _spotsNear(List<LesionSpot> spots, Offset px) => [
      for (final s in spots)
        if (s.normalizedRect.inflate(0.01).contains(px / _size.toDouble())) s,
    ];

void main() {
  test('kulit rata tanpa bintik tidak menghasilkan lesi', () {
    final spots = LesionColorAnalyzer.analyze(_syntheticFace(), _face, points: _points);
    expect(spots.where((s) => !s.isNotAcne), isEmpty);
  });

  test('bintik cokelat = PIH, bintik merah = jerawat', () {
    final image = _syntheticFace();
    _disc(image, 110, 220, 5, _brownPih);
    _disc(image, 290, 220, 5, _redAcne);

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);

    expect(_spotsNear(spots, const Offset(110, 220)).map((s) => s.kind),
        contains(LesionKind.pih));
    expect(_spotsNear(spots, const Offset(290, 220)).map((s) => s.kind),
        contains(LesionKind.acne));
  });

  test('tahi lalat hitam dikenali dan deteksi jerawat di atasnya dibuang', () {
    final image = _syntheticFace();
    _disc(image, 110, 220, 9, _blackMole);

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    expect(_spotsNear(spots, const Offset(110, 220)).map((s) => s.kind),
        contains(LesionKind.mole));

    final review = LesionColorAnalyzer.review([
      SkinVisualBox(label: 'Acne', score: 0.6, normalizedRect: _norm(100, 210, 120, 230)),
    ], spots);
    expect(review.boxes.where((b) => b.label == 'Acne'), isEmpty);
    expect(review.rejected, 1);
  });

  test('krusta kekuningan (herpes/keropeng) bukan jerawat', () {
    final image = _syntheticFace();
    _disc(image, 290, 220, 7, _yellowCrust);

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    expect(_spotsNear(spots, const Offset(290, 220)).map((s) => s.kind),
        contains(LesionKind.crust));

    final review = LesionColorAnalyzer.review([
      SkinVisualBox(label: 'Acne', score: 0.5, normalizedRect: _norm(282, 212, 298, 228)),
    ], spots);
    expect(review.rejected, 1);
  });

  test('garis memanjang (bekas luka/goresan) bukan jerawat', () {
    final image = _syntheticFace();
    for (var x = 90; x <= 150; x++) {
      for (var y = 218; y <= 221; y++) {
        image.setPixelRgb(x, y, 150, 100, 90);
      }
    }

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    final near = _spotsNear(spots, const Offset(120, 220));
    expect(near.map((s) => s.kind), contains(LesionKind.line));
    expect(near.where((s) => !s.isNotAcne), isEmpty);
  });

  test('bintik kusam (brewok/rambut halus) bukan PIH', () {
    final image = _syntheticFace();
    _disc(image, 110, 220, 5, [158, 150, 146]);

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    expect(
      _spotsNear(spots, const Offset(110, 220))
          .where((s) => s.kind == LesionKind.pih || s.kind == LesionKind.acne),
      isEmpty,
    );
  });

  test('wajah berpola freckles: bintik cokelat bukan PIH, Acne palsu dibuang', () {
    final image = _syntheticFace();
    for (var y = 40; y < 390; y += 11) {
      for (var x = 60; x < 345; x += 11) {
        _disc(image, x, y, 1, _freckle);
      }
    }
    _disc(image, 293, 222, 4, _freckle);

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    expect(spots.where((s) => s.kind == LesionKind.pih), isEmpty);
    expect(spots.where((s) => s.kind == LesionKind.freckle), isNotEmpty);

    final review = LesionColorAnalyzer.review([
      SkinVisualBox(label: 'Acne', score: 0.4, normalizedRect: _norm(286, 215, 300, 229)),
    ], spots);
    expect(review.boxes, isEmpty);
    expect(review.added, 0);
  });

  test('goresan diagonal: kotak di atas garis dibuang, di luar garis tetap', () {
    final image = _syntheticFace();
    for (var t = 0; t <= 80; t++) {
      _disc(image, 90 + t, 180 + t, 1, const [196, 118, 108]);
    }

    final spots = LesionColorAnalyzer.analyze(image, _face, points: _points);
    final review = LesionColorAnalyzer.review([
      SkinVisualBox(label: 'Acne', score: 0.5, normalizedRect: _norm(123, 213, 137, 227)),
      // Di dalam kotak pembatas goresan, tapi jauh dari garisnya.
      SkinVisualBox(label: 'Acne', score: 0.5, normalizedRect: _norm(93, 243, 107, 257)),
    ], spots);
    expect(review.rejected, 1);
    expect(review.boxes.single.normalizedRect, _norm(93, 243, 107, 257));
  });

  group('review', () {
    LesionSpot spot(LesionKind kind, Rect r, {double dA = 0}) => LesionSpot(
          kind: kind,
          normalizedRect: r,
          score: 0.4,
          deltaL: -10,
          deltaA: dA,
          deltaB: 0,
        );

    test('label Acne dikoreksi menjadi PIH bila bintiknya cokelat datar', () {
      final r = _norm(100, 100, 110, 110);
      final review = LesionColorAnalyzer.review(
        [SkinVisualBox(label: 'Acne', score: 0.5, normalizedRect: r)],
        [spot(LesionKind.pih, r, dA: 1)],
      );
      expect(review.boxes.single.label, 'PIH');
      expect(review.relabeled, 1);
    });

    test('label PIH dikoreksi menjadi Acne bila bintiknya merah', () {
      final r = _norm(100, 100, 110, 110);
      final review = LesionColorAnalyzer.review(
        [SkinVisualBox(label: 'PIH', score: 0.5, normalizedRect: r)],
        [spot(LesionKind.acne, r, dA: 9)],
      );
      expect(review.boxes.single.label, 'Acne');
    });

    test('deteksi di bibir dibuang (herpes/bibir pecah, bukan jerawat)', () {
      final review = LesionColorAnalyzer.review(
        [SkinVisualBox(label: 'Acne', score: 0.5, normalizedRect: _norm(195, 325, 205, 335))],
        const [],
        lips: _norm(150, 310, 250, 350),
      );
      expect(review.boxes, isEmpty);
      expect(review.rejected, 1);
    });

    test('PIH yang terlewat model ditambahkan, yang sudah tertutup tidak', () {
      final covered = _norm(100, 100, 110, 110);
      final missed = _norm(200, 200, 210, 210);
      final review = LesionColorAnalyzer.review(
        [SkinVisualBox(label: 'Acne', score: 0.6, normalizedRect: covered)],
        [spot(LesionKind.pih, covered, dA: 7), spot(LesionKind.pih, missed)],
      );
      expect(review.added, 1);
      expect(review.boxes.where((b) => b.label == 'PIH').single.normalizedRect, missed);
    });

    test('kelas lain (Wrinkle, Redness) tidak disentuh', () {
      final r = _norm(100, 100, 110, 110);
      final review = LesionColorAnalyzer.review(
        [SkinVisualBox(label: 'Wrinkle', score: 0.3, normalizedRect: r)],
        [spot(LesionKind.mole, r)],
      );
      expect(review.boxes.single.label, 'Wrinkle');
    });
  });
}
