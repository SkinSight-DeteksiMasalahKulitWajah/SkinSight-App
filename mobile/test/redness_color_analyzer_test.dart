import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:skinsight/features/scan/data/redness_color_analyzer.dart';

const _size = 400;
const _face = Rect.fromLTRB(40, 20, 360, 400);

/// Wajah sintetis: kulit rata [skin] dengan sedikit derau agar mirip foto.
img.Image _syntheticFace(List<int> skin, {int seed = 1}) {
  final random = math.Random(seed);
  final image = img.Image(width: _size, height: _size);
  img.fill(image, color: img.ColorRgb8(200, 200, 205)); // latar abu-abu
  for (var y = _face.top.toInt(); y < _face.bottom; y++) {
    for (var x = _face.left.toInt(); x < _face.right; x++) {
      int n(int v) => (v + random.nextInt(7) - 3).clamp(0, 255);
      image.setPixelRgb(x, y, n(skin[0]), n(skin[1]), n(skin[2]));
    }
  }
  return image;
}

void _ellipse(img.Image image, int cx, int cy, int rx, int ry, List<int> rgb) {
  for (var y = cy - ry; y <= cy + ry; y++) {
    for (var x = cx - rx; x <= cx + rx; x++) {
      final dx = (x - cx) / rx, dy = (y - cy) / ry;
      if (dx * dx + dy * dy <= 1) {
        image.setPixelRgb(x, y, rgb[0], rgb[1], rgb[2]);
      }
    }
  }
}

const _lightSkin = [224, 180, 155];
const _flush = [214, 120, 115];

void main() {
  test('pipi memerah terdeteksi sebagai dua area di posisi pipi', () {
    final image = _syntheticFace(_lightSkin);
    _ellipse(image, 110, 240, 45, 50, _flush); // pipi kiri
    _ellipse(image, 290, 240, 45, 50, _flush); // pipi kanan

    final regions = RednessColorAnalyzer.analyze(image, _face);

    expect(regions, hasLength(2));
    for (final region in regions) {
      final center = region.normalizedRect.center * _size.toDouble();
      final nearLeft = (center - const Offset(110, 240)).distance < 30;
      final nearRight = (center - const Offset(290, 240)).distance < 30;
      expect(nearLeft || nearRight, isTrue, reason: 'pusat area $center');
      expect(region.score, inInclusiveRange(0.4, 0.9));
    }
  });

  test('kulit rata tanpa kemerahan tidak menghasilkan area', () {
    expect(RednessColorAnalyzer.analyze(_syntheticFace(_lightSkin), _face), isEmpty);
  });

  test('kulit gelap rata tidak dianggap merah', () {
    expect(
      RednessColorAnalyzer.analyze(_syntheticFace(const [141, 96, 72]), _face),
      isEmpty,
    );
  });

  test('bibir merah tidak dihitung sebagai kemerahan kulit', () {
    final image = _syntheticFace(_lightSkin);
    _ellipse(image, 200, 320, 45, 16, const [200, 90, 100]);

    final regions = RednessColorAnalyzer.analyze(
      image,
      _face,
      mouthLeft: const Offset(155, 318),
      mouthRight: const Offset(245, 318),
      mouthBottom: const Offset(200, 336),
    );

    expect(regions, isEmpty);
  });

  test('bercak cokelat (bekas jerawat/PIH) tidak dianggap kemerahan', () {
    final image = _syntheticFace(_lightSkin);
    _ellipse(image, 110, 240, 45, 50, const [190, 125, 90]);
    _ellipse(image, 290, 240, 45, 50, const [190, 125, 90]);

    expect(RednessColorAnalyzer.analyze(image, _face), isEmpty);
  });

  test('kemerahan di pipi dan bercak cokelat di dahi: hanya pipi', () {
    final image = _syntheticFace(_lightSkin);
    _ellipse(image, 110, 240, 45, 50, _flush);
    _ellipse(image, 200, 80, 60, 25, const [190, 125, 90]);

    final regions = RednessColorAnalyzer.analyze(image, _face);

    expect(regions, hasLength(1));
    final center = regions.single.normalizedRect.center * _size.toDouble();
    expect((center - const Offset(110, 240)).distance, lessThan(30));
  });

  test('bintik merah kecil diabaikan (bukan kemerahan menyebar)', () {
    final image = _syntheticFace(_lightSkin);
    _ellipse(image, 120, 200, 5, 5, _flush);
    _ellipse(image, 280, 260, 4, 4, _flush);

    expect(RednessColorAnalyzer.analyze(image, _face), isEmpty);
  });
}
