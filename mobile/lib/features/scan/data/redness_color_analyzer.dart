import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:image/image.dart' as img;

import 'skin_color.dart';

/// Satu area kemerahan hasil analisis warna, dalam koordinat ternormalisasi
/// (0..1) terhadap foto utuh.
class RednessRegion {
  const RednessRegion({
    required this.normalizedRect,
    required this.score,
    required this.areaFraction,
    required this.meanExcess,
  });

  final Rect normalizedRect;

  /// Keyakinan 0.4..0.9, naik bila area lebih luas dan lebih merah.
  final double score;

  /// Porsi area wajah yang ditutup area ini.
  final double areaFraction;

  /// Rata-rata selisih a* (CIELAB) piksel merah terhadap kulit normal.
  final double meanExcess;
}

/// Pendukung model ML untuk kelas Redness.
///
/// Model YOLO sering melewatkan kemerahan yang menyebar luas (rosacea, pipi
/// memerah) karena polanya tidak berbentuk objek. Analisis ini mengukur
/// warna kulit langsung: kanal a* CIELAB (sumbu hijau–merah) tiap piksel
/// dibandingkan dengan kulit normal orang itu sendiri (persentil ke-30 a*
/// di wajah, atau median dahi/bawah mata bila lebih rendah), sehingga adil untuk
/// warna kulit dan pencahayaan berbeda.
/// Piksel yang jauh lebih merah dikelompokkan menjadi area; area kecil atau
/// yang hanya sedikit lebih merah dibuang. Bibir dikecualikan.
class RednessColorAnalyzer {
  RednessColorAnalyzer._();

  /// Lebar grid analisis; wajah diperkecil ke sini agar cepat dan tak berisik.
  static const int _gridWidth = 96;
  static const int _cell = 4;

  /// Piksel dianggap merah bila a*-nya minimal sebesar ini di atas kulit
  /// normal DAN ronanya merah (a* >= 0.95 x b*). Syarat rona inilah yang
  /// memisahkan kemerahan dari bekas jerawat/PIH yang cokelat (a* < b*).
  static const double _pixelExcess = 7.0;
  static const double _minPixelA = 16.0;
  static const double _pixelHueRatio = 0.95;

  /// Area dipertahankan bila menutup >= 1,5% wajah, rata-rata a*-nya
  /// >= 8,5 satuan di atas kulit normal, dan ronanya jelas merah
  /// (rata-rata a*/b* >= 1,05; kemerahan nyata ~1,1–1,3, PIH cokelat < 0,9).
  static const double _minAreaFraction = 0.015;
  static const double _minMeanExcess = 8.5;
  static const double _minMeanHueRatio = 1.05;

  /// Zona patokan kulit normal (koordinat ternormalisasi kotak wajah ML Kit):
  /// dahi, bawah mata kiri, bawah mata kanan.
  static const List<Rect> _referenceZones = [
    Rect.fromLTRB(0.30, 0.02, 0.70, 0.20),
    Rect.fromLTRB(0.15, 0.30, 0.38, 0.40),
    Rect.fromLTRB(0.62, 0.30, 0.85, 0.40),
  ];

  /// Menganalisis [faceRect] (piksel, koordinat [image]).
  ///
  /// [mouthLeft], [mouthRight], [mouthBottom] adalah landmark ML Kit (piksel);
  /// bila tidak ada, posisi mulut diperkirakan dari proporsi wajah.
  static List<RednessRegion> analyze(
    img.Image image,
    Rect faceRect, {
    Offset? mouthLeft,
    Offset? mouthRight,
    Offset? mouthBottom,
  }) {
    final fx1 = faceRect.left.floor().clamp(0, image.width - 1).toInt();
    final fy1 = faceRect.top.floor().clamp(0, image.height - 1).toInt();
    final fx2 = faceRect.right.ceil().clamp(fx1 + 1, image.width).toInt();
    final fy2 = faceRect.bottom.ceil().clamp(fy1 + 1, image.height).toInt();
    final faceW = fx2 - fx1;
    final faceH = fy2 - fy1;
    if (faceW < 16 || faceH < 16) return const [];

    final gw = _gridWidth;
    final gh = math.max(_cell, (gw * faceH / faceW).round());
    final small = img.copyResize(
      img.copyCrop(image, x: fx1, y: fy1, width: faceW, height: faceH),
      width: gw,
      height: gh,
      interpolation: img.Interpolation.average,
    );

    // Elips mulut dalam koordinat ternormalisasi wajah.
    var mouthCx = 0.5, mouthCy = 0.78, mouthRx = 0.17, mouthRy = 0.07;
    if (mouthLeft != null && mouthRight != null) {
      final cx = (mouthLeft.dx + mouthRight.dx) / 2;
      var cy = (mouthLeft.dy + mouthRight.dy) / 2;
      if (mouthBottom != null) cy = (cy * 2 + mouthBottom.dy) / 3;
      mouthCx = (cx - fx1) / faceW;
      mouthCy = (cy - fy1) / faceH;
      final halfWidth = (mouthRight.dx - mouthLeft.dx).abs() / 2 / faceW;
      mouthRx = math.max(0.08, halfWidth * 1.35);
    }

    final count = gw * gh;
    final aStar = List<double>.filled(count, 0);
    final bStar = List<double>.filled(count, 0);
    final skin = List<bool>.filled(count, false);
    final skinA = <double>[];
    final referenceA = List.generate(_referenceZones.length, (_) => <double>[]);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        final p = small.getPixel(x, y);
        final lab = srgbToLab(p.r / 255.0, p.g / 255.0, p.b / 255.0);
        final i = y * gw + x;
        aStar[i] = lab.$2;
        bStar[i] = lab.$3;
        final nx = (x + 0.5) / gw - mouthCx;
        final ny = (y + 0.5) / gh - mouthCy;
        final inMouth = (nx / mouthRx) * (nx / mouthRx) +
                (ny / mouthRy) * (ny / mouthRy) <=
            1;
        // Kulit: tidak terlalu gelap (rambut/bayangan) atau terlalu terang
        // (pantulan), dan bernuansa hangat (bukan latar abu-abu/biru).
        final isSkin = !inMouth &&
            lab.$1 > 30 &&
            lab.$1 < 95 &&
            lab.$2 > 4 &&
            lab.$3 > 2;
        skin[i] = isSkin;
        if (!isSkin) continue;
        skinA.add(lab.$2);
        final point = Offset((x + 0.5) / gw, (y + 0.5) / gh);
        for (var z = 0; z < _referenceZones.length; z++) {
          if (_referenceZones[z].contains(point)) referenceA[z].add(lab.$2);
        }
      }
    }
    if (skinA.length < count * 0.15) return const [];
    skinA.sort();
    // Kulit normal = persentil ke-30 a* wajah. Bila kemerahan menutup
    // sebagian besar wajah, persentil itu ikut naik sehingga kemerahan
    // tampak ringan. Karena itu zona yang jarang ikut memerah (dahi, bawah
    // mata) juga diukur, dan patokan terendah yang dipakai.
    var baseline = skinA[(skinA.length * 0.30).floor()];
    for (final zone in referenceA) {
      if (zone.length < 30) continue;
      zone.sort();
      baseline = math.min(baseline, zone[zone.length ~/ 2]);
    }

    final red = List<bool>.filled(count, false);
    for (var i = 0; i < count; i++) {
      if (!skin[i]) continue;
      final a = aStar[i];
      // Merah, bukan sekadar kuning/oranye: a* harus menyaingi b*.
      red[i] = a >= baseline + _pixelExcess &&
          a >= _minPixelA &&
          a >= _pixelHueRatio * bStar[i];
    }

    // Sel 4x4 dianggap merah bila separuh kulitnya merah: meredam bintik.
    final cols = gw ~/ _cell;
    final rows = gh ~/ _cell;
    final cells = List<bool>.filled(cols * rows, false);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        var skinCount = 0, redCount = 0;
        for (var dy = 0; dy < _cell; dy++) {
          for (var dx = 0; dx < _cell; dx++) {
            final i = (r * _cell + dy) * gw + c * _cell + dx;
            if (skin[i]) skinCount++;
            if (red[i]) redCount++;
          }
        }
        cells[r * cols + c] = skinCount >= 4 && redCount * 2 >= skinCount;
      }
    }

    // Zona anatomi tiap sel. Sel hanya tersambung dengan sel sezona agar
    // kemerahan pipi-hidung-pipi tidak menjadi satu kotak selebar wajah.
    final zoneOf = List<int>.generate(cells.length, (i) {
      final nx = (i % cols + 0.5) / cols, ny = (i ~/ cols + 0.5) / rows;
      if (ny < 0.27) return 0; // dahi
      if (ny >= 0.72) return 4; // dagu & rahang
      if (nx < 0.36) return 1; // pipi kiri (pada foto)
      if (nx > 0.64) return 2; // pipi kanan (pada foto)
      return ny < 0.66 ? 3 : 4; // hidung : dagu
    });

    // Satu kotak per zona: area yang lolos dalam zona yang sama digabung.
    final zones = <int, _ZoneAggregate>{};
    final visited = List<bool>.filled(cells.length, false);
    for (var start = 0; start < cells.length; start++) {
      if (!cells[start] || visited[start]) continue;
      final component = <int>[];
      final stack = <int>[start];
      visited[start] = true;
      while (stack.isNotEmpty) {
        final cur = stack.removeLast();
        component.add(cur);
        final cr = cur ~/ cols, cc = cur % cols;
        for (var dr = -1; dr <= 1; dr++) {
          for (var dc = -1; dc <= 1; dc++) {
            final nr = cr + dr, nc = cc + dc;
            if (nr < 0 || nr >= rows || nc < 0 || nc >= cols) continue;
            final n = nr * cols + nc;
            if (cells[n] && !visited[n] && zoneOf[n] == zoneOf[start]) {
              visited[n] = true;
              stack.add(n);
            }
          }
        }
      }

      final areaFraction = component.length / cells.length;
      if (areaFraction < _minAreaFraction) continue;

      var minR = rows, maxR = -1, minC = cols, maxC = -1;
      var excessSum = 0.0, aSum = 0.0, bSum = 0.0;
      var redPixels = 0;
      for (final cell in component) {
        final r = cell ~/ cols, c = cell % cols;
        minR = math.min(minR, r);
        maxR = math.max(maxR, r);
        minC = math.min(minC, c);
        maxC = math.max(maxC, c);
        for (var dy = 0; dy < _cell; dy++) {
          for (var dx = 0; dx < _cell; dx++) {
            final i = (r * _cell + dy) * gw + c * _cell + dx;
            if (red[i]) {
              excessSum += aStar[i] - baseline;
              aSum += aStar[i];
              bSum += bStar[i];
              redPixels++;
            }
          }
        }
      }
      if (redPixels == 0) continue;
      if (excessSum / redPixels < _minMeanExcess) continue;
      if (aSum < _minMeanHueRatio * bSum) continue; // cenderung cokelat

      final zone = zones.putIfAbsent(zoneOf[start], () => _ZoneAggregate(rows, cols));
      zone
        ..minR = math.min(zone.minR, minR)
        ..maxR = math.max(zone.maxR, maxR)
        ..minC = math.min(zone.minC, minC)
        ..maxC = math.max(zone.maxC, maxC)
        ..cells += component.length
        ..excessSum += excessSum
        ..redPixels += redPixels;
    }

    final regions = <RednessRegion>[];
    for (final zone in zones.values) {
      final areaFraction = zone.cells / cells.length;
      final meanExcess = zone.excessSum / zone.redPixels;
      final left = fx1 + zone.minC * _cell / gw * faceW;
      final right = fx1 + (zone.maxC + 1) * _cell / gw * faceW;
      final top = fy1 + zone.minR * _cell / gh * faceH;
      final bottom = fy1 + (zone.maxR + 1) * _cell / gh * faceH;
      final score = (0.45 +
              0.03 * (meanExcess - _minMeanExcess) +
              1.5 * areaFraction)
          .clamp(0.4, 0.9)
          .toDouble();
      regions.add(
        RednessRegion(
          normalizedRect: Rect.fromLTRB(
            (left / image.width).clamp(0.0, 1.0),
            (top / image.height).clamp(0.0, 1.0),
            (right / image.width).clamp(0.0, 1.0),
            (bottom / image.height).clamp(0.0, 1.0),
          ),
          score: score,
          areaFraction: areaFraction,
          meanExcess: meanExcess,
        ),
      );
    }
    regions.sort((a, b) => b.areaFraction.compareTo(a.areaFraction));
    return regions;
  }
}

/// Gabungan area kemerahan dalam satu zona wajah.
class _ZoneAggregate {
  _ZoneAggregate(int rows, int cols)
      : minR = rows,
        minC = cols;

  int minR;
  int maxR = -1;
  int minC;
  int maxC = -1;
  int cells = 0;
  double excessSum = 0;
  int redPixels = 0;
}
