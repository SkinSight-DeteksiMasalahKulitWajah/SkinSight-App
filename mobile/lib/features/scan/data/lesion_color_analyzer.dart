import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:image/image.dart' as img;

import '../models/skin_analysis.dart';
import 'skin_color.dart';

/// Jenis bintik/lesi hasil analisis warna lokal.
enum LesionKind {
  /// Jerawat meradang: lebih merah dari kulit sekitarnya, rona merah.
  acne,

  /// Bekas jerawat (post-inflammatory hyperpigmentation): lebih gelap,
  /// rona cokelat, tanpa kenaikan merah.
  pih,

  /// Tahi lalat: sangat gelap dan kontras, bulat. Bukan jerawat.
  mole,

  /// Krusta/keropeng (herpes, luka): luas, kekuningan atau bertekstur kasar.
  /// Bukan jerawat.
  crust,

  /// Garis memanjang (bekas luka, goresan, rambut). Bukan jerawat.
  line,

  /// Bintik cokelat kecil pada wajah berpola freckles (bintik-bintik rapat
  /// dan merata). Warnanya sama dengan PIH, jadi dibedakan dari polanya.
  /// Bukan jerawat dan bukan bekas jerawat.
  freckle,
}

class LesionSpot {
  const LesionSpot({
    required this.kind,
    required this.normalizedRect,
    required this.score,
    required this.deltaL,
    required this.deltaA,
    required this.deltaB,
    this.lineStart,
    this.lineEnd,
  });

  final LesionKind kind;

  /// Koordinat 0..1 terhadap foto utuh.
  final Rect normalizedRect;
  final double score;

  /// Selisih rata-rata L*, a*, b* terhadap kulit di sekitarnya.
  final double deltaL;
  final double deltaA;
  final double deltaB;

  /// Ujung-ujung sumbu utama untuk [LesionKind.line] (koordinat 0..1 foto).
  /// Garis diagonal punya kotak pembatas lebar, jadi pencocokan memakai
  /// jarak ke sumbu ini.
  final Offset? lineStart;
  final Offset? lineEnd;

  bool get isNotAcne =>
      kind == LesionKind.mole ||
      kind == LesionKind.crust ||
      kind == LesionKind.line ||
      kind == LesionKind.freckle;
}

/// Titik landmark ML Kit (piksel foto) untuk mengecualikan mata, alis,
/// lubang hidung, dan bibir yang warnanya memang berbeda dari kulit.
class FacePoints {
  const FacePoints({
    this.leftEye,
    this.rightEye,
    this.noseBase,
    this.mouthLeft,
    this.mouthRight,
    this.mouthBottom,
  });

  final Offset? leftEye;
  final Offset? rightEye;
  final Offset? noseBase;
  final Offset? mouthLeft;
  final Offset? mouthRight;
  final Offset? mouthBottom;
}

/// Hasil peninjauan deteksi model oleh analisis warna.
class LesionReview {
  const LesionReview({
    required this.boxes,
    required this.relabeled,
    required this.rejected,
    required this.added,
  });

  final List<SkinVisualBox> boxes;

  /// Kotak model yang labelnya dikoreksi (Acne <-> PIH).
  final int relabeled;

  /// Kotak model yang dibuang karena ternyata tahi lalat, krusta, atau garis.
  final int rejected;

  /// Bintik PIH yang ditambahkan karena terlewat oleh model.
  final int added;
}

/// Pendukung model ML untuk membedakan jerawat, bekas jerawat (PIH), dan
/// bintik yang bukan jerawat.
///
/// Tiap titik wajah dibandingkan dengan rata-rata kulit di sekitarnya
/// (jendela ~9% lebar wajah), sehingga yang terukur adalah kontras lokal,
/// bukan warna kulit seseorang. Bintik yang jelas lebih gelap atau lebih
/// merah dikelompokkan lalu diklasifikasi dari bentuk dan warnanya:
///
/// * memanjang -> garis (bekas luka, goresan, rambut);
/// * sangat gelap -> tahi lalat;
/// * luas dan kekuningan/kasar -> krusta (herpes, keropeng luka);
/// * lebih merah, rona merah -> jerawat;
/// * lebih gelap, tanpa kenaikan merah, warnanya pekat -> PIH;
/// * lebih gelap tapi kusam -> diabaikan (brewok, rambut halus, bayangan);
/// * PIH pada wajah yang dipenuhi bintik cokelat kecil -> freckles.
///
/// Model YOLO tetap sumber utama jerawat; analisis ini mengoreksi labelnya,
/// membuang deteksi yang bukan jerawat, dan menambah PIH yang terlewat.
class LesionColorAnalyzer {
  LesionColorAnalyzer._();

  static const int _gridWidth = 256;

  /// Kontras minimum agar suatu titik menjadi kandidat bintik.
  static const double _darkerBy = 8.0;
  static const double _redderBy = 6.0;
  static const double _yellowerBy = 7.0;
  static const double _moleDarkerBy = 20.0;

  /// PIH lebih pekat warnanya dari kulit; brewok/rambut halus lebih kusam.
  static const double _minPihChroma = 0.9;

  /// Bintik cokelat pekat kecil (2..12 titik grid) per 10.000 titik kulit
  /// di atas angka ini berarti wajah berpola freckles. Foto uji: freckles
  /// 39-60; jerawat, PIH, pori-pori, brewok <= 27.
  static const double _freckleDensity = 32;

  static const int _minArea = 6;
  static const double _maxAreaFraction = 0.004;
  static const double _maxMoleAreaFraction = 0.03;

  /// Menganalisis [faceRect] (piksel, koordinat [image]).
  static List<LesionSpot> analyze(
    img.Image image,
    Rect faceRect, {
    FacePoints points = const FacePoints(),
  }) {
    final fx1 = faceRect.left.floor().clamp(0, image.width - 1).toInt();
    final fy1 = faceRect.top.floor().clamp(0, image.height - 1).toInt();
    final fx2 = faceRect.right.ceil().clamp(fx1 + 1, image.width).toInt();
    final fy2 = faceRect.bottom.ceil().clamp(fy1 + 1, image.height).toInt();
    final faceW = fx2 - fx1;
    final faceH = fy2 - fy1;
    if (faceW < 32 || faceH < 32) return const [];

    final gw = _gridWidth;
    final gh = math.max(16, (gw * faceH / faceW).round());
    final sx = gw / faceW, sy = gh / faceH;
    final small = img.copyResize(
      img.copyCrop(image, x: fx1, y: fy1, width: faceW, height: faceH),
      width: gw,
      height: gh,
      interpolation: img.Interpolation.average,
    );

    final n = gw * gh;
    final lStar = Float64List(n),
        aStar = Float64List(n),
        bStar = Float64List(n);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        final p = small.getPixel(x, y);
        final lab = srgbToLab(p.r / 255.0, p.g / 255.0, p.b / 255.0);
        final i = y * gw + x;
        lStar[i] = lab.$1;
        aStar[i] = lab.$2;
        bStar[i] = lab.$3;
      }
    }

    // Titik landmark -> koordinat grid.
    Offset? grid(Offset? p) =>
        p == null ? null : Offset((p.dx - fx1) * sx, (p.dy - fy1) * sy);
    final eyes = <Offset>[
      grid(points.leftEye) ?? Offset(0.3 * gw, 0.36 * gh),
      grid(points.rightEye) ?? Offset(0.7 * gw, 0.36 * gh),
    ];
    final nose = grid(points.noseBase) ?? Offset(0.5 * gw, 0.62 * gh);
    var mouthC = Offset(0.5 * gw, 0.78 * gh);
    var mouthRx = 0.17 * gw;
    final ml = grid(points.mouthLeft), mr = grid(points.mouthRight);
    if (ml != null && mr != null) {
      var cy = (ml.dy + mr.dy) / 2;
      final mb = grid(points.mouthBottom);
      if (mb != null) cy = (cy * 2 + mb.dy) / 3;
      mouthC = Offset((ml.dx + mr.dx) / 2, cy);
      mouthRx = math.max(0.08 * gw, (mr.dx - ml.dx).abs() / 2 * 1.35);
    }
    final mouthRy = 0.07 * gh;

    bool inEllipse(int x, int y, double cx, double cy, double rx, double ry) {
      final dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
      return dx * dx + dy * dy <= 1;
    }

    // region: kulit bernuansa hangat (dasar perhitungan warna kulit sekitar).
    // analyzable: kulit ditambah titik gelap di dalam wajah, karena tahi lalat
    // hitam/abu-abu tidak berwarna kulit tetapi tetap harus dikenali.
    final region = Uint8List(n);
    final analyzable = Uint8List(n);
    final excluded = Uint8List(n);
    final mouth = Uint8List(n);
    var regionCount = 0;
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        final i = y * gw + x;
        final insideFace = inEllipse(x, y, gw / 2, gh / 2, gw * 0.5, gh * 0.55);
        if (insideFace && bStar[i] > 3 && aStar[i] > 1 && lStar[i] > 20) {
          region[i] = 1;
          regionCount++;
        }
        if (insideFace && (region[i] == 1 || lStar[i] < 60)) analyzable[i] = 1;
        if (inEllipse(x, y, mouthC.dx, mouthC.dy, mouthRx, mouthRy)) {
          mouth[i] = 1;
        }
        var ex = false;
        for (final eye in eyes) {
          ex = ex ||
              inEllipse(x, y, eye.dx, eye.dy, 0.15 * gw, 0.075 * gh) ||
              inEllipse(
                  x, y, eye.dx, eye.dy - 0.085 * gh, 0.17 * gw, 0.055 * gh);
        }
        ex = ex || inEllipse(x, y, nose.dx, nose.dy, 0.13 * gw, 0.055 * gh);
        if (ex) excluded[i] = 1;
      }
    }
    if (regionCount < n * 0.2) return const [];

    // Latar kulit lokal: rata-rata berbobot dua tahap (tahap kedua
    // mengabaikan titik yang jauh dari rata-rata, mis. bintik itu sendiri).
    final radius = math.max(9, (gw * 0.09).floor() | 1) ~/ 2;
    final w1 = Float64List(n);
    for (var i = 0; i < n; i++) {
      w1[i] = (region[i] == 1 && mouth[i] == 0) ? 1.0 : 0.0;
    }
    final lBg1 = _boxMean(lStar, w1, gw, gh, radius, fallback: lStar);
    final w2 = Float64List(n);
    for (var i = 0; i < n; i++) {
      w2[i] = (w1[i] > 0 && (lStar[i] - lBg1[i]).abs() <= 6) ? 1.0 : 0.0;
    }
    final lBg = _boxMean(lStar, w2, gw, gh, radius, fallback: lBg1);
    final aBg = _boxMean(aStar, w2, gw, gh, radius, fallback: aStar);
    final bBg = _boxMean(bStar, w2, gw, gh, radius, fallback: bStar);

    Rect toImageRect(int minX, int minY, int maxX, int maxY, int pad) =>
        Rect.fromLTRB(
          ((fx1 + (minX - pad) / sx) / image.width).clamp(0.0, 1.0),
          ((fy1 + (minY - pad) / sy) / image.height).clamp(0.0, 1.0),
          ((fx1 + (maxX + 1 + pad) / sx) / image.width).clamp(0.0, 1.0),
          ((fy1 + (maxY + 1 + pad) / sy) / image.height).clamp(0.0, 1.0),
        );
    final spots = <LesionSpot>[];
    final maxArea = math.max(40, (regionCount * _maxAreaFraction).round());
    final maxMoleArea = (regionCount * _maxMoleAreaFraction).round();

    // 1) Tahi lalat: inti yang sangat gelap (boleh tidak berwarna kulit).
    // Erosi satu titik menghapus rambut tipis (brewok, alis) yang menempel,
    // sehingga yang tersisa hanya bercak padat.
    final dark = Uint8List(n);
    for (var i = 0; i < n; i++) {
      if (analyzable[i] == 1 &&
          excluded[i] == 0 &&
          mouth[i] == 0 &&
          lStar[i] - lBg[i] <= -_moleDarkerBy) {
        dark[i] = 1;
      }
    }
    final core = Uint8List(n);
    for (var y = 1; y < gh - 1; y++) {
      for (var x = 1; x < gw - 1; x++) {
        var all = true;
        for (var dy = -1; dy <= 1 && all; dy++) {
          for (var dx = -1; dx <= 1 && all; dx++) {
            all = dark[(y + dy) * gw + x + dx] == 1;
          }
        }
        if (all) core[y * gw + x] = 1;
      }
    }
    final moleMask = Uint8List(n);
    for (final comp in _components(core, gw, gh)) {
      final s = _Shape.of(comp, gw);
      // Ukuran asli ~ inti + satu titik di tiap sisi (dibalik dari erosi).
      final boxArea = (s.width + 2) * (s.height + 2);
      if (comp.length < 4 || boxArea > maxMoleArea) continue;
      if (s.elongation >= 2.2 || s.fill < 0.5) continue;
      var dL = 0.0;
      for (final i in comp) {
        dL += lStar[i] - lBg[i];
      }
      for (var y = math.max(0, s.minY - 2);
          y <= math.min(gh - 1, s.maxY + 2);
          y++) {
        for (var x = math.max(0, s.minX - 2);
            x <= math.min(gw - 1, s.maxX + 2);
            x++) {
          moleMask[y * gw + x] = 1;
        }
      }
      spots.add(
        LesionSpot(
          kind: LesionKind.mole,
          score: 0.5,
          deltaL: dL / comp.length,
          deltaA: 0,
          deltaB: 0,
          normalizedRect: toImageRect(s.minX, s.minY, s.maxX, s.maxY, 2),
        ),
      );
    }

    // 2) Bintik pada kulit: lebih gelap, lebih merah, atau lebih kuning dari
    // kulit sekitarnya. Tepi area kulit (garis rambut, rahang, kain) mudah
    // salah dibaca, jadi bintik yang menyentuhnya diabaikan.
    // Lubang kecil di dalam kulit (sisik putih krusta, pantulan) ditutup dulu
    // agar tidak dianggap tepi; area non-kulit besar (latar, hijab) tetap tepi.
    final regionGrid = Float64List(n);
    for (var i = 0; i < n; i++) {
      regionGrid[i] = region[i].toDouble();
    }
    final density = _windowSums(regionGrid, gw, gh, 3);
    final filledGrid = Float64List(n);
    for (var i = 0; i < n; i++) {
      filledGrid[i] = region[i] == 1 || density[i] >= 0.6 * 49 ? 1.0 : 0.0;
    }
    final inner = _windowSums(filledGrid, gw, gh, 3);
    // Pola freckles: bintik gelap kecil yang sangat rapat di seluruh wajah.
    final tinyDark = Uint8List(n);
    var skinCount = 0;
    for (var i = 0; i < n; i++) {
      if (region[i] == 0 || excluded[i] == 1 || mouth[i] == 1) continue;
      skinCount++;
      // Hanya bintik cokelat pekat (freckles); pori-pori dan brewok kusam.
      if (lStar[i] - lBg[i] <= -6 &&
          aStar[i] * aStar[i] + bStar[i] * bStar[i] >=
              aBg[i] * aBg[i] + bBg[i] * bBg[i]) {
        tinyDark[i] = 1;
      }
    }
    var tinyCount = 0;
    for (final comp in _components(tinyDark, gw, gh)) {
      if (comp.length >= 2 && comp.length <= 12) tinyCount++;
    }
    final freckled =
        skinCount > 0 && tinyCount * 10000 / skinCount >= _freckleDensity;

    final candidate = Uint8List(n);
    for (var i = 0; i < n; i++) {
      if (region[i] == 0 || excluded[i] == 1 || mouth[i] == 1) continue;
      if (moleMask[i] == 1) continue;
      if (lStar[i] - lBg[i] <= -_darkerBy ||
          aStar[i] - aBg[i] >= _redderBy ||
          bStar[i] - bBg[i] >= _yellowerBy) {
        candidate[i] = 1;
      }
    }

    for (final comp in _components(candidate, gw, gh)) {
      final area = comp.length;
      if (area < _minArea) continue;
      if (comp.any((i) => inner[i] < 49)) continue;
      final s = _Shape.of(comp, gw);
      var sdL = 0.0, sdA = 0.0, sdB = 0.0, sL = 0.0, sLL = 0.0;
      var sA = 0.0, sB = 0.0, sABg = 0.0, sBBg = 0.0;
      for (final i in comp) {
        sdL += lStar[i] - lBg[i];
        sdA += aStar[i] - aBg[i];
        sdB += bStar[i] - bBg[i];
        sL += lStar[i];
        sLL += lStar[i] * lStar[i];
        sA += aStar[i];
        sB += bStar[i];
        sABg += aBg[i];
        sBBg += bBg[i];
      }
      final dL = sdL / area, dA = sdA / area, dB = sdB / area;
      final meanL = sL / area;
      final stdL = math.sqrt(math.max(0.0, sLL / area - meanL * meanL));
      final hue = (sA / area) / math.max(sB / area, 1.0);
      final bgHue = (sABg / area) / math.max(sBBg / area, 1.0);
      final textured = area >= 45 && stdL >= 6;

      LesionKind? kind;
      if (area > maxArea) {
        // Jerawat/PIH tidak sebesar ini; hanya krusta yang mungkin.
        if (area <= maxMoleArea &&
            (dB >= 5 || stdL >= 6) &&
            s.elongation < 3.5) {
          kind = LesionKind.crust;
        }
      } else if (dB >= _yellowerBy || textured) {
        // Jerawat dan PIH tidak menaikkan b* setinggi ini (<= ~5): kuning
        // atau kasar berarti krusta/keropeng (herpes, luka).
        kind = LesionKind.crust;
      } else if (s.elongation >= 3.0 && math.max(s.width, s.height) >= 6) {
        kind = LesionKind.line;
      } else if (s.fill < 0.35) {
        kind = null;
      } else if (dL <= -_moleDarkerBy) {
        kind = LesionKind.mole;
      } else if (hue < 0.8 * bgHue) {
        kind = null; // jauh lebih kuning dari kulit: rambut, bukan lesi
      } else if (dA >= _redderBy && hue >= 0.95) {
        kind = LesionKind.acne;
      } else if (dL <= -_darkerBy) {
        kind = dA < _redderBy || hue < 1.0 ? LesionKind.pih : LesionKind.acne;
      }
      if (kind == LesionKind.pih) {
        final chroma =
            math.sqrt(math.pow(sA / area, 2) + math.pow(sB / area, 2));
        final bgChroma =
            math.sqrt(math.pow(sABg / area, 2) + math.pow(sBBg / area, 2));
        if (chroma < _minPihChroma * math.max(bgChroma, 1.0)) {
          kind = null; // kusam: brewok, rambut halus, bayangan
        } else if (freckled) {
          kind = LesionKind.freckle;
        }
      }
      if (kind == null) continue;

      Offset? lineStart, lineEnd;
      if (kind == LesionKind.line) {
        Offset toImage(double gx, double gy) => Offset(
              ((fx1 + (gx + 0.5) / sx) / image.width).clamp(0.0, 1.0),
              ((fy1 + (gy + 0.5) / sy) / image.height).clamp(0.0, 1.0),
            );
        lineStart = toImage(
            s.cx - s.axisX * s.halfLength, s.cy - s.axisY * s.halfLength);
        lineEnd = toImage(
            s.cx + s.axisX * s.halfLength, s.cy + s.axisY * s.halfLength);
      }

      final score = switch (kind) {
        LesionKind.acne => (0.3 + (dA - _redderBy) * 0.03).clamp(0.3, 0.7),
        LesionKind.pih => (0.3 + (-dL - _darkerBy) * 0.025).clamp(0.3, 0.7),
        _ => 0.5,
      }
          .toDouble();
      spots.add(
        LesionSpot(
          kind: kind,
          score: score,
          deltaL: dL,
          deltaA: dA,
          deltaB: dB,
          normalizedRect: toImageRect(s.minX, s.minY, s.maxX, s.maxY, 2),
          lineStart: lineStart,
          lineEnd: lineEnd,
        ),
      );
    }
    return spots;
  }

  /// Meninjau kotak Acne/PIH model dengan [spots]:
  /// * kotak yang ternyata tahi lalat, krusta, atau garis dibuang;
  /// * label Acne/PIH dikoreksi bila warnanya jelas berlawanan;
  /// * kotak yang berpusat di bibir dibuang (jerawat tidak tumbuh di bibir;
  ///   lesi di sana umumnya herpes atau bibir pecah) bila [lips] diberikan;
  /// * pada wajah berpola freckles, kotak Acne tanpa bintik merah di
  ///   bawahnya dibuang (model sering membaca freckles sebagai jerawat);
  /// * bintik PIH yang tidak tertutup kotak model ditambahkan (maks [maxAdded]).
  static LesionReview review(
    List<SkinVisualBox> boxes,
    List<LesionSpot> spots, {
    Rect? lips,
    int maxAdded = 60,
  }) {
    final result = <SkinVisualBox>[];
    var relabeled = 0, rejected = 0, added = 0;
    final freckled = spots.any((s) => s.kind == LesionKind.freckle);
    for (final box in boxes) {
      if (box.label != 'Acne' && box.label != 'PIH') {
        result.add(box);
        continue;
      }
      if (lips != null && _inEllipse(lips, box.normalizedRect.center)) {
        rejected++;
        continue;
      }
      // Satu saja tahi lalat/krusta/garis di kotak ini sudah cukup untuk
      // membuangnya: krusta herpes sering terpecah menjadi bagian merah
      // (mirip jerawat) dan bagian kuning.
      final notAcne = _matchingSpot(
        box.normalizedRect,
        spots.where((s) => s.isNotAcne),
      );
      if (notAcne != null) {
        rejected++;
        continue;
      }
      final spot = _matchingSpot(
        box.normalizedRect,
        spots.where((s) => !s.isNotAcne),
      );
      if (spot == null) {
        if (freckled && box.label == 'Acne') {
          rejected++;
        } else {
          result.add(box);
        }
        continue;
      }
      var label = box.label;
      if (box.label == 'Acne' &&
          spot.kind == LesionKind.pih &&
          spot.deltaA < 3) {
        label = 'PIH';
      } else if (box.label == 'PIH' &&
          (spot.kind == LesionKind.acne || spot.deltaA >= 3)) {
        // Masih lebih merah dari kulit sekitarnya: jerawat meradang, bukan
        // bekas jerawat.
        label = 'Acne';
      }
      if (label != box.label) relabeled++;
      result.add(
        SkinVisualBox(
          label: label,
          score: box.score,
          normalizedRect: box.normalizedRect,
        ),
      );
    }

    final pihSpots = spots.where((s) => s.kind == LesionKind.pih).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    for (final spot in pihSpots) {
      if (added >= maxAdded) break;
      final center = spot.normalizedRect.center;
      final covered = result.any((box) =>
          (box.label == 'Acne' || box.label == 'PIH') &&
          _inflate(box.normalizedRect, 0.25).contains(center));
      if (covered) continue;
      result.add(
        SkinVisualBox(
          label: 'PIH',
          score: spot.score,
          normalizedRect: spot.normalizedRect,
        ),
      );
      added++;
    }
    return LesionReview(
      boxes: result,
      relabeled: relabeled,
      rejected: rejected,
      added: added,
    );
  }

  static LesionSpot? _matchingSpot(Rect box, Iterable<LesionSpot> spots) {
    LesionSpot? best;
    var bestOverlap = 0.0;
    final grown = _inflate(box, 0.25);
    for (final spot in spots) {
      final rect = spot.normalizedRect;
      final spotInBox = grown.contains(rect.center);
      final boxInSpot = rect.contains(box.center);
      // Garis (rambut/bekas luka) panjang hanya dihitung bila benar-benar
      // berpusat di kotak, agar jerawat di dekat alis tidak ikut dibuang.
      final bool matches;
      if (spot.kind != LesionKind.line) {
        matches = spotInBox || boxInSpot;
      } else if (spot.lineStart != null && spot.lineEnd != null) {
        matches = _lineCrossesBox(spot.lineStart!, spot.lineEnd!, box);
      } else {
        matches = spotInBox && boxInSpot;
      }
      if (!matches) continue;
      final overlap = rect.intersect(box);
      final area = overlap.width > 0 && overlap.height > 0
          ? overlap.width * overlap.height
          : 0.0;
      if (best == null || area > bestOverlap) {
        best = spot;
        bestOverlap = area;
      }
    }
    return best;
  }

  /// Apakah ruas garis melewati bagian tengah [box]. Dihitung dalam satuan
  /// kotak (lebar/tinggi kotak = 1) agar tidak bergantung rasio foto.
  static bool _lineCrossesBox(Offset a, Offset b, Rect box) {
    final w = math.max(box.width, 1e-6), h = math.max(box.height, 1e-6);
    final ax = (a.dx - box.center.dx) / w, ay = (a.dy - box.center.dy) / h;
    final bx = (b.dx - box.center.dx) / w, by = (b.dy - box.center.dy) / h;
    final vx = bx - ax, vy = by - ay;
    final len2 = vx * vx + vy * vy;
    final t = len2 == 0 ? 0.0 : (-(ax * vx + ay * vy) / len2).clamp(0.0, 1.0);
    final px = ax + t * vx, py = ay + t * vy;
    // Garis harus melewati separuh bagian tengah kotak.
    return px * px + py * py <= 0.25 * 0.25 * 2;
  }

  /// Komponen 8-tetangga dari [mask]; tiap komponen berisi indeks titiknya.
  static List<List<int>> _components(Uint8List mask, int w, int h) {
    final visited = Uint8List(mask.length);
    final result = <List<int>>[];
    final stack = <int>[];
    for (var start = 0; start < mask.length; start++) {
      if (mask[start] == 0 || visited[start] == 1) continue;
      final comp = <int>[];
      visited[start] = 1;
      stack.add(start);
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        comp.add(i);
        final x = i % w, y = i ~/ w;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx, ny = y + dy;
            if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
            final j = ny * w + nx;
            if (mask[j] == 1 && visited[j] == 0) {
              visited[j] = 1;
              stack.add(j);
            }
          }
        }
      }
      result.add(comp);
    }
    return result;
  }

  /// Kotak pembatas elips bibir (koordinat 0..1 foto) dari landmark mulut
  /// ML Kit, atau null bila landmark tidak lengkap.
  static Rect? lipArea(img.Image image, FacePoints points) {
    final ml = points.mouthLeft,
        mr = points.mouthRight,
        mb = points.mouthBottom;
    if (ml == null || mr == null || mb == null) return null;
    final halfWidth = (mr.dx - ml.dx).abs() / 2;
    final cornerY = (ml.dy + mr.dy) / 2;
    // Bibir atas setinggi ~0,7x tebal bibir bawah di atas garis sudut mulut.
    final lowerThickness = math.max(4.0, mb.dy - cornerY);
    final cx = (ml.dx + mr.dx) / 2;
    final top = cornerY - lowerThickness * 0.9;
    final bottom = mb.dy + lowerThickness * 0.15;
    return Rect.fromLTRB(
      (cx - halfWidth * 1.05) / image.width,
      top / image.height,
      (cx + halfWidth * 1.05) / image.width,
      bottom / image.height,
    );
  }

  static bool _inEllipse(Rect r, Offset p) {
    if (r.width <= 0 || r.height <= 0) return false;
    final dx = (p.dx - r.center.dx) / (r.width / 2);
    final dy = (p.dy - r.center.dy) / (r.height / 2);
    return dx * dx + dy * dy <= 1;
  }

  static Rect _inflate(Rect r, double fraction) => Rect.fromLTRB(
        r.left - r.width * fraction,
        r.top - r.height * fraction,
        r.right + r.width * fraction,
        r.bottom + r.height * fraction,
      );

  /// Jumlah [values] dalam jendela (2r+1)^2 di sekitar tiap titik (di luar
  /// gambar dihitung 0).
  static Float64List _windowSums(Float64List values, int w, int h, int r) {
    final integral = Float64List((w + 1) * (h + 1));
    for (var y = 0; y < h; y++) {
      var row = 0.0;
      for (var x = 0; x < w; x++) {
        row += values[y * w + x];
        integral[(y + 1) * (w + 1) + x + 1] =
            integral[y * (w + 1) + x + 1] + row;
      }
    }
    final out = Float64List(w * h);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - r), y1 = math.min(h, y + r + 1);
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - r), x1 = math.min(w, x + r + 1);
        out[y * w + x] = integral[y1 * (w + 1) + x1] -
            integral[y0 * (w + 1) + x1] -
            integral[y1 * (w + 1) + x0] +
            integral[y0 * (w + 1) + x0];
      }
    }
    return out;
  }

  /// Rata-rata berbobot dalam jendela persegi; [fallback] dipakai bila
  /// jendela tidak berisi titik berbobot.
  static Float64List _boxMean(
    Float64List values,
    Float64List weights,
    int w,
    int h,
    int r, {
    required Float64List fallback,
  }) {
    final weighted = Float64List(w * h);
    for (var i = 0; i < weighted.length; i++) {
      weighted[i] = values[i] * weights[i];
    }
    final num = _windowSums(weighted, w, h, r);
    final den = _windowSums(weights, w, h, r);
    final out = Float64List(w * h);
    for (var i = 0; i < out.length; i++) {
      out[i] = den[i] > 1e-6 ? num[i] / den[i] : fallback[i];
    }
    return out;
  }
}

/// Bentuk satu komponen: kotak pembatas, kepadatan, dan kelonjongan.
class _Shape {
  _Shape(
    this.minX,
    this.minY,
    this.maxX,
    this.maxY,
    this.fill,
    this.elongation,
    this.cx,
    this.cy,
    this.axisX,
    this.axisY,
    this.halfLength,
  );

  factory _Shape.of(List<int> pixels, int w) {
    var minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
    var sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0;
    for (final i in pixels) {
      final x = i % w, y = i ~/ w;
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
      sx += x;
      sy += y;
      sxx += x * x;
      syy += y * y;
      sxy += x * y;
    }
    final n = pixels.length;
    final mx = sx / n, my = sy / n;
    final cxx = sxx / n - mx * mx,
        cyy = syy / n - my * my,
        cxy = sxy / n - mx * my;
    final half = (cxx + cyy) / 2;
    final disc =
        math.sqrt(math.max(0.0, half * half - (cxx * cyy - cxy * cxy)));
    final elongation =
        math.sqrt(math.max(half + disc, 1e-6) / math.max(half - disc, 0.25));
    final fill = n / ((maxX - minX + 1) * (maxY - minY + 1));
    // Arah sumbu utama = vektor eigen nilai eigen terbesar; panjang setengah
    // sumbu ~ sqrt(3 * varian) (tepat untuk garis lurus seragam).
    final major = half + disc;
    var ux = 1.0, uy = 0.0;
    if (cxy.abs() > 1e-9) {
      ux = major - cyy;
      uy = cxy;
    } else if (cyy > cxx) {
      ux = 0.0;
      uy = 1.0;
    }
    final norm = math.sqrt(ux * ux + uy * uy);
    return _Shape(minX, minY, maxX, maxY, fill, elongation, mx, my, ux / norm,
        uy / norm, math.sqrt(3 * math.max(major, 0.0)));
  }

  final int minX, minY, maxX, maxY;
  final double fill, elongation;

  /// Titik berat dan arah sumbu utama (satuan grid).
  final double cx, cy, axisX, axisY, halfLength;
  int get width => maxX - minX + 1;
  int get height => maxY - minY + 1;
}
