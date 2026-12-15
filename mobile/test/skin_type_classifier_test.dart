import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:skinsight/features/scan/data/skin_on_device_analyzer.dart';

void main() {
  test('jenis kulit diambil dari peluang tertinggi', () {
    const expected = ['Combination', 'Dry', 'Normal', 'Oily'];
    for (var i = 0; i < expected.length; i++) {
      final result = SkinOnDeviceAnalyzer.decodeSkinType(
        [for (var j = 0; j < 4; j++) j == i ? 0.7 : 0.1],
      );
      expect(result.name, expected[i]);
      expect(result.confidence, 0.7);
    }
  });

  test('masukan model berupa piksel RGB 0-255 berukuran 224 x 224', () {
    final face = img.Image(width: 300, height: 400);
    img.fill(face, color: img.ColorRgb8(255, 128, 10));
    final input = SkinOnDeviceAnalyzer.skinTypeInput(face);
    expect(input.length, 224 * 224 * 3);
    expect(input.take(3), [255, 128, 10]);
    expect(input.last, 10);
  });
}
