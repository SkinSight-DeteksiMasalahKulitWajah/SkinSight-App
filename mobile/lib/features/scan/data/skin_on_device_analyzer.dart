import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_litert/flutter_litert.dart';

import '../models/skin_analysis.dart';
import 'face_identity.dart';
import 'face_lock.dart';
import 'lesion_color_analyzer.dart';
import 'redness_color_analyzer.dart';

/// On-device inference pipeline for the three exported YOLOv8 LiteRT models.
///
/// Pipeline: ML Kit face detection -> largest-face crop with 12% context ->
/// 640x640 letterbox -> YOLOv8 raw-output decode/NMS -> real findings.
/// Redness additionally gets a colour-based second opinion
/// ([RednessColorAnalyzer]) for diffuse flushing the model tends to miss.
/// Skin type deliberately remains the existing UI demo value for now.
class SkinOnDeviceAnalyzer {
  SkinOnDeviceAnalyzer._();

  static final SkinOnDeviceAnalyzer instance = SkinOnDeviceAnalyzer._();

  static const int _inputSize = 640;
  static const int _anchors = 8400;
  // Detection confidence threshold for Acne / PIH / Dark Circle.
  static const double _detectionConfidenceThreshold = 0.15;
  static const double _nmsIouThreshold = 0.70;
  // Skor minimum agar temuan dihitung dan ditandai. Kandidat tetap disaring
  // dari 0,15 (agar NMS adil), tetapi skor 0,15-0,35 untuk Acne/PIH/Dark Circle
  // terlalu sering berupa pori, bayangan, atau rambut. Wrinkle memang berskor
  // rendah pada model ini, jadi tetap memakai ambang dasar.
  static const _minScoreByClass = <String, double>{
    'Acne': 0.35,
    'PIH': 0.35,
    'Dark Circle': 0.35,
    'Redness': 0.35,
  };
  static const double _facePadding = 0.12;
  // Batas per kelas (bukan gabungan): kelas berskor rendah seperti Wrinkle
  // tidak boleh tersingkir oleh ratusan kotak kelas lain yang skornya lebih tinggi.
  static const int _maxDetectionsPerClass = 100;
  // Potongan wajah lebih kecil dari ini diperbesar >2,8x ke 640 px sehingga
  // tekstur halus (kerutan) kabur; minta pengguna mendekatkan kamera.
  static const int _minFaceCropSide = 224;

  static const _modelVersion = 'skinsight-yolo11n-litert-all-conditions-v1';
  static const _detectionAsset =
      'assets/ml_models/all_conditions_detect_float32.tflite';

  /// Detektor khusus jerawat (YOLOv5, input NHWC, output [1, 25200, 6]).
  /// Model 5-kondisi hampir tidak menemukan jerawat kecil pada foto wajah
  /// penuh; model ini dipakai untuk kelas Acne.
  static const _acneAsset = 'assets/ml_models/acne_detect_float32.tflite';
  static const int _acneAnchors = 25200;

  /// Skor minimum jerawat (objectness x kelas). Uji 4 foto jerawat: 0,20
  /// dipilih setelah dibandingkan dengan 0,25 di BlueStacks.
  static const double _acneScoreThreshold = 0.20;
  static const double _acneNmsIou = 0.45;

  /// Jerawat yang sama sering terdeteksi di dua ubin dengan kotak yang
  /// sedikit bergeser; IoU-nya rendah, tetapi kotak yang lebih kecil
  /// tertutup sebagian besar. Bila irisan > 30% luas kotak terkecil,
  /// keduanya dianggap satu jerawat.
  static const double _acneOverlapOfSmaller = 0.30;

  /// Jerawat kecil hanya beberapa piksel bila wajah utuh dikecilkan ke 640;
  /// wajah juga dipotong 2x2 ubin (tumpang tindih 25%) agar ikut terdeteksi.
  static const int _acneTiles = 2;
  static const double _acneTileOverlap = 0.25;

  static const _detectionNames = <String>[
    'Acne',
    'PIH',
    'Dark Circle',
    'Redness',
    'Wrinkle',
  ];

  FaceDetector? _faceDetector;
  _YoloRuntime? _detectionRuntime;
  _YoloRuntime? _acneRuntime;
  Future<void>? _initializing;
  bool _disposed = false;

  SkinAnalysis? _lastAnalysis;
  Uint8List? _lastBytes;

  SkinAnalysis? get lastAnalysis => _lastAnalysis;

  void clearCache() {
    _lastAnalysis = null;
    _lastBytes = null;
  }

  Future<void> _ensureInitialized() {
    if (_disposed) {
      throw StateError('SkinSight analyzer sudah ditutup.');
    }
    if (_faceDetector != null &&
        _detectionRuntime != null &&
        _acneRuntime != null) {
      return Future<void>.value();
    }
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.accurate,
          // Posisi mata dipakai untuk meluruskan wajah sebelum dikenali.
          enableLandmarks: true,
          enableContours: false,
          enableClassification: false,
          minFaceSize: 0.08,
        ),
      );

      _detectionRuntime = await _YoloRuntime.load(
        _detectionAsset,
        expectedOutputs: const [
          [1, 9, _anchors],
        ],
      );
      _acneRuntime = await _YoloRuntime.load(
        _acneAsset,
        inputShape: const [1, _inputSize, _inputSize, 3],
        expectedOutputs: const [
          [1, _acneAnchors, 6],
        ],
        flatOutput: true,
      );
    } catch (_) {
      await _closeRuntimes();
      await _faceDetector?.close();
      _faceDetector = null;
      _initializing = null;
      rethrow;
    }
  }

  /// Analyzes one photo and returns the same SkinAnalysis model used by the UI.
  /// Kandidat disaring dari skor 0.15; Acne/PIH/Dark Circle/Redness baru
  /// dihitung mulai 0.35 (lihat [_minScoreByClass]).
  /// Throws a readable error when no face is found or model assets are missing.
  Future<SkinAnalysis> analyze(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const SkinAnalysisException('File foto kosong. Ambil foto ulang.');
    }
    if (_lastAnalysis != null && _lastBytes != null) {
      final cachedBytes = _lastBytes!;
      if (identical(cachedBytes, bytes) ||
          (cachedBytes.length == bytes.length &&
              cachedBytes.isNotEmpty &&
              cachedBytes[0] == bytes[0] &&
              cachedBytes[cachedBytes.length ~/ 2] ==
                  bytes[bytes.length ~/ 2] &&
              cachedBytes[cachedBytes.length - 1] == bytes[bytes.length - 1])) {
        return _lastAnalysis!;
      }
    }
    await _ensureInitialized();

    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const SkinAnalysisException(
        'Format foto tidak dapat dibaca. Gunakan JPG atau PNG.',
      );
    }
    final oriented = img.bakeOrientation(decoded);

    final tempDirectory = await Directory.systemTemp.createTemp(
      'skinsight_face_',
    );
    final tempFile = File('${tempDirectory.path}/input_image.jpg');

    try {
      // Normalize EXIF orientation before ML Kit reads the file. This keeps
      // ML Kit face coordinates aligned with the decoded image used for crop.
      final uprightJpeg = img.encodeJpg(oriented, quality: 95);
      await tempFile.writeAsBytes(uprightJpeg, flush: true);
      final faces = await _faceDetector!.processImage(
        InputImage.fromFilePath(tempFile.path),
      );
      if (faces.isEmpty) {
        throw const SkinAnalysisException(
          'Wajah tidak terdeteksi. Hadap kamera, pastikan wajah terlihat jelas dan pencahayaan cukup.',
        );
      }

      // As in the original Python pipeline, only the largest face is analyzed.
      var largestFace = faces.first;
      for (final face in faces.skip(1)) {
        final area = face.boundingBox.width * face.boundingBox.height;
        final largestArea =
            largestFace.boundingBox.width * largestFace.boundingBox.height;
        if (area > largestArea) largestFace = face;
      }
      final faceRect = largestFace.boundingBox;
      final paddedCrop = _cropPaddedFace(oriented, faceRect);
      final faceCrop = paddedCrop.image;
      if (faceRect.width < 100 ||
          faceRect.height < 100 ||
          math.min(faceCrop.width, faceCrop.height) < _minFaceCropSide) {
        throw const SkinAnalysisException(
          'Wajah terlalu kecil atau terlalu jauh. Dekatkan wajah ke kamera dan ambil foto dengan pencahayaan cukup.',
        );
      }

      // Satu akun satu wajah: tolak bila wajah ini bukan pemilik akun.
      final embedding =
          await FaceIdentity.instance.embed(oriented, largestFace);
      await FaceLock.instance
          .verifyOrRegister(embedding.aligned, legacy: embedding.legacy);

      final normFaceRect = Rect.fromLTRB(
        (faceRect.left / oriented.width).clamp(0.0, 1.0),
        (faceRect.top / oriented.height).clamp(0.0, 1.0),
        (faceRect.right / oriented.width).clamp(0.0, 1.0),
        (faceRect.bottom / oriented.height).clamp(0.0, 1.0),
      );

      final prepared = _letterbox(faceCrop);

      final detectionOutput = await _detectionRuntime!.run(prepared.input);
      final detectionCandidates = _decodeCandidates(
        detectionOutput[0],
        classCount: 5,
        coefficientCount: 0,
        confidenceThreshold: _detectionConfidenceThreshold,
      );
      final detectionKept = _nonMaximumSuppression(detectionCandidates);
      final detectionCounts = <String, int>{
        for (final name in _detectionNames) name: 0,
      };
      final confidences = <String, double>{};
      final visualBoxes = <SkinVisualBox>[];

      for (final candidate in detectionKept) {
        final clipped = _toCropBox(candidate, prepared);
        if (clipped == null) continue;
        final name = _detectionNames[candidate.classId];
        // Jerawat berasal dari detektor khusus (lihat [_detectAcne]).
        if (name == 'Acne') continue;
        if (candidate.score <
            (_minScoreByClass[name] ?? _detectionConfidenceThreshold)) {
          continue;
        }
        detectionCounts[name] = (detectionCounts[name] ?? 0) + 1;
        confidences[name] = math
            .max(
              confidences[name] ?? 0.0,
              candidate.score,
            )
            .toDouble();

        final fullX1 = ((paddedCrop.paddedX1 + clipped.x1) / oriented.width)
            .clamp(0.0, 1.0);
        final fullY1 = ((paddedCrop.paddedY1 + clipped.y1) / oriented.height)
            .clamp(0.0, 1.0);
        final fullX2 = ((paddedCrop.paddedX1 + clipped.x2) / oriented.width)
            .clamp(0.0, 1.0);
        final fullY2 = ((paddedCrop.paddedY1 + clipped.y2) / oriented.height)
            .clamp(0.0, 1.0);
        if (fullX2 > fullX1 && fullY2 > fullY1) {
          visualBoxes.add(
            SkinVisualBox(
              label: name,
              score: candidate.score,
              normalizedRect: Rect.fromLTRB(fullX1, fullY1, fullX2, fullY2),
            ),
          );
        }
      }

      for (final box in await _detectAcne(faceCrop)) {
        final fullX1 =
            ((paddedCrop.paddedX1 + box.x1) / oriented.width).clamp(0.0, 1.0);
        final fullY1 =
            ((paddedCrop.paddedY1 + box.y1) / oriented.height).clamp(0.0, 1.0);
        final fullX2 =
            ((paddedCrop.paddedX1 + box.x2) / oriented.width).clamp(0.0, 1.0);
        final fullY2 =
            ((paddedCrop.paddedY1 + box.y2) / oriented.height).clamp(0.0, 1.0);
        if (fullX2 <= fullX1 || fullY2 <= fullY1) continue;
        detectionCounts['Acne'] = (detectionCounts['Acne'] ?? 0) + 1;
        confidences['Acne'] =
            math.max(confidences['Acne'] ?? 0.0, box.score).toDouble();
        visualBoxes.add(SkinVisualBox(
          label: 'Acne',
          score: box.score,
          normalizedRect: Rect.fromLTRB(fullX1, fullY1, fullX2, fullY2),
        ));
      }

      _reviewLesions(
        oriented,
        largestFace,
        visualBoxes: visualBoxes,
        detectionCounts: detectionCounts,
        confidences: confidences,
      );

      _addColorRedness(
        oriented,
        largestFace,
        visualBoxes: visualBoxes,
        detectionCounts: detectionCounts,
        confidences: confidences,
      );

      relabelInflamedPih(
        visualBoxes,
        detectionCounts: detectionCounts,
        confidences: confidences,
      );

      final visualFindings = <String>[
        for (final name in _detectionNames)
          if ((detectionCounts[name] ?? 0) > 0) name,
      ];

      final result = SkinAnalysis(
        id: 'ml-${DateTime.now().microsecondsSinceEpoch}',
        analyzedAt: DateTime.now(),
        selfieBytes: bytes,
        score: 0,
        oil: 0,
        pores: 0,
        acne: 0,
        redness: 0,
        title: visualFindings.isEmpty
            ? 'Tidak ada temuan visual yang lolos ambang model'
            : 'Temuan: ${visualFindings.join(', ')}',
        skinType: 'Dry', // Temporary dummy; skin-type model is not enabled.
        skinTypeConfidence: 0.86,
        visualFindings: visualFindings,
        modelConnected: true,
        isDemo: false,
        detectionCounts: detectionCounts,
        segmentationAreas: const {},
        classConfidences: confidences,
        modelVersion: _modelVersion,
        faceRect: normFaceRect,
        visualBoxes: visualBoxes,
        imageWidth: oriented.width,
        imageHeight: oriented.height,
      );
      _lastAnalysis = result;
      _lastBytes = bytes;
      return result;
    } on SkinAnalysisException {
      rethrow;
    } on FaceMismatchException {
      rethrow; // ditampilkan khusus (kartu merah) di layar scan
    } catch (error) {
      throw SkinAnalysisException(
        'Analisis on-device gagal: ${_readableError(error)}',
      );
    } finally {
      try {
        if (await tempFile.exists()) await tempFile.delete();
        if (await tempDirectory.exists()) {
          await tempDirectory.delete(recursive: true);
        }
      } catch (_) {
        // Temporary photo cleanup must not hide the inference result/error.
      }
    }
  }

  /// Pendukung ML untuk Acne/PIH (lihat [LesionColorAnalyzer]): membuang
  /// deteksi yang ternyata tahi lalat/krusta/bekas luka dan mengoreksi label
  /// Acne <-> PIH. Tidak menambah temuan di luar deteksi model.
  void _reviewLesions(
    img.Image image,
    Face face, {
    required List<SkinVisualBox> visualBoxes,
    required Map<String, int> detectionCounts,
    required Map<String, double> confidences,
  }) {
    final LesionReview review;
    try {
      final points = FacePoints(
        leftEye: _landmark(face, FaceLandmarkType.leftEye),
        rightEye: _landmark(face, FaceLandmarkType.rightEye),
        noseBase: _landmark(face, FaceLandmarkType.noseBase),
        mouthLeft: _landmark(face, FaceLandmarkType.leftMouth),
        mouthRight: _landmark(face, FaceLandmarkType.rightMouth),
        mouthBottom: _landmark(face, FaceLandmarkType.bottomMouth),
      );
      final spots = LesionColorAnalyzer.analyze(
        image,
        face.boundingBox,
        points: points,
      );
      review = LesionColorAnalyzer.review(
        visualBoxes,
        spots,
        lips: LesionColorAnalyzer.lipArea(image, points),
        // Tidak menambah PIH dari warna saja: di foto nyata bintik cokelat,
        // freckles, dan jerawat merah-kecokelatan ikut terhitung PIH.
        maxAdded: 0,
      );
    } catch (_) {
      return; // Pendukung saja: kegagalannya tidak boleh menggagalkan scan.
    }

    visualBoxes
      ..clear()
      ..addAll(review.boxes);
    for (final name in const ['Acne', 'PIH']) {
      final boxes = visualBoxes.where((b) => b.label == name);
      detectionCounts[name] = boxes.length;
      if (boxes.isEmpty) {
        confidences.remove(name);
      } else {
        confidences[name] = boxes.map((b) => b.score).reduce(math.max);
      }
    }
  }

  static Offset? _landmark(Face face, FaceLandmarkType type) {
    final position = face.landmarks[type]?.position;
    return position == null
        ? null
        : Offset(position.x.toDouble(), position.y.toDouble());
  }

  /// Pendukung ML untuk Redness: analisis warna kulit (lihat
  /// [RednessColorAnalyzer]). Area yang sudah ditemukan model tidak digandakan.
  void _addColorRedness(
    img.Image image,
    Face face, {
    required List<SkinVisualBox> visualBoxes,
    required Map<String, int> detectionCounts,
    required Map<String, double> confidences,
  }) {
    final List<RednessRegion> regions;
    try {
      regions = RednessColorAnalyzer.analyze(
        image,
        face.boundingBox,
        mouthLeft: _landmark(face, FaceLandmarkType.leftMouth),
        mouthRight: _landmark(face, FaceLandmarkType.rightMouth),
        mouthBottom: _landmark(face, FaceLandmarkType.bottomMouth),
      );
    } catch (_) {
      return; // Pendukung saja: kegagalannya tidak boleh menggagalkan scan.
    }

    final modelRedness = [
      for (final box in visualBoxes)
        if (box.label == 'Redness') box.normalizedRect,
    ];
    for (final region in regions) {
      final rect = region.normalizedRect;
      final duplicate = modelRedness.any((other) {
        final overlap = rect.intersect(other);
        if (overlap.width <= 0 || overlap.height <= 0) return false;
        final overlapArea = overlap.width * overlap.height;
        final smaller = math.min(
          rect.width * rect.height,
          other.width * other.height,
        );
        return smaller > 0 && overlapArea / smaller >= 0.5;
      });
      if (duplicate) continue;
      visualBoxes.add(
        SkinVisualBox(
            label: 'Redness', score: region.score, normalizedRect: rect),
      );
      detectionCounts['Redness'] = (detectionCounts['Redness'] ?? 0) + 1;
      confidences['Redness'] =
          math.max(confidences['Redness'] ?? 0.0, region.score).toDouble();
    }
  }

  /// Jerawat dari detektor khusus pada wajah utuh dan ubin-ubinnya,
  /// dalam koordinat piksel [faceCrop].
  Future<List<({double x1, double y1, double x2, double y2, double score})>>
      _detectAcne(img.Image faceCrop) async {
    final w = faceCrop.width, h = faceCrop.height;
    final regions = <(int, int, int, int)>[(0, 0, w, h)];
    final side =
        (math.max(w, h) / (_acneTiles - (_acneTiles - 1) * _acneTileOverlap))
            .round();
    final step = (side * (1 - _acneTileOverlap)).round();
    if (side < math.max(w, h)) {
      for (var y = 0;; y += step) {
        final y0 = math.min(y, math.max(0, h - side));
        for (var x = 0;; x += step) {
          final x0 = math.min(x, math.max(0, w - side));
          regions.add((
            x0,
            y0,
            math.min(side, w - x0),
            math.min(side, h - y0),
          ));
          if (x0 + side >= w) break;
        }
        if (y0 + side >= h) break;
      }
    }

    final found = <_YoloCandidate>[];
    for (final (x0, y0, rw, rh) in regions) {
      final region = (x0 == 0 && y0 == 0 && rw == w && rh == h)
          ? faceCrop
          : img.copyCrop(faceCrop, x: x0, y: y0, width: rw, height: rh);
      final prepared = _letterbox(region, nhwc: true);
      final output = await _acneRuntime!.run(prepared.input);
      for (final c in _decodeYolov5(
        output.first as Float32List,
        anchors: _acneAnchors,
        inputSize: _inputSize,
        confidenceThreshold: _acneScoreThreshold,
      )) {
        final box = _toCropBox(c, prepared);
        if (box == null) continue;
        found.add(_YoloCandidate(
          x1: box.x1 + x0,
          y1: box.y1 + y0,
          x2: box.x2 + x0,
          y2: box.y2 + y0,
          score: c.score,
          classId: 0,
          coefficients: const [],
        ));
      }
    }
    final kept = mergeAcneBoxes([
      for (final c in found)
        (rect: Rect.fromLTRB(c.x1, c.y1, c.x2, c.y2), score: c.score),
    ]);
    return [
      for (final c in kept)
        (
          x1: c.rect.left,
          y1: c.rect.top,
          x2: c.rect.right,
          y2: c.rect.bottom,
          score: c.score,
        ),
    ];
  }

  /// Gabungkan kotak jerawat yang menandai jerawat yang sama: skor
  /// tertinggi dipertahankan; kotak lain dibuang bila IoU > 0,45 atau
  /// irisannya > 30% luas kotak yang lebih kecil.
  @visibleForTesting
  static List<({Rect rect, double score})> mergeAcneBoxes(
    List<({Rect rect, double score})> boxes,
  ) {
    final sorted = [...boxes]..sort((a, b) => b.score.compareTo(a.score));
    final kept = <({Rect rect, double score})>[];
    for (final c in sorted) {
      final duplicate = kept.any((k) {
        final inter = c.rect.intersect(k.rect);
        if (inter.width <= 0 || inter.height <= 0) return false;
        final i = inter.width * inter.height;
        final a = c.rect.width * c.rect.height;
        final b = k.rect.width * k.rect.height;
        final union = a + b - i;
        final smaller = math.min(a, b);
        return (union > 0 && i / union > _acneNmsIou) ||
            (smaller > 0 && i / smaller > _acneOverlapOfSmaller);
      });
      if (!duplicate) kept.add(c);
    }
    return kept;
  }

  /// Decode keluaran YOLOv5 datar [anchors x 6]: cx, cy, w, h (0..1 atau
  /// piksel), objectness, skor kelas. Skor akhir = objectness x kelas.
  static List<_YoloCandidate> _decodeYolov5(
    Float32List data, {
    required int anchors,
    required int inputSize,
    required double confidenceThreshold,
  }) {
    final out = <_YoloCandidate>[];
    for (var i = 0; i < anchors; i++) {
      final o = i * 6;
      final obj = data[o + 4];
      if (!(obj >= confidenceThreshold)) continue;
      final score = obj * data[o + 5];
      if (!(score >= confidenceThreshold)) continue;
      var cx = data[o], cy = data[o + 1], bw = data[o + 2], bh = data[o + 3];
      if (math.max(math.max(cx, cy), math.max(bw, bh)) <= 2.0) {
        cx *= inputSize;
        cy *= inputSize;
        bw *= inputSize;
        bh *= inputSize;
      }
      if (bw <= 0 || bh <= 0) continue;
      out.add(_YoloCandidate(
        x1: cx - bw / 2,
        y1: cy - bh / 2,
        x2: cx + bw / 2,
        y2: cy + bh / 2,
        score: score,
        classId: 0,
        coefficients: const [],
      ));
    }
    return out;
  }

  /// Untuk tes: jumlah jerawat hasil decode YOLOv5 pada [data].
  @visibleForTesting
  static List<double> decodeYolov5ScoresForTesting(Float32List data,
          {required int anchors, double threshold = _acneScoreThreshold}) =>
      [
        for (final c in _decodeYolov5(data,
            anchors: anchors,
            inputSize: _inputSize,
            confidenceThreshold: threshold))
          c.score,
      ];

  /// Bintik "PIH" di dalam area kemerahan adalah jerawat yang masih meradang,
  /// bukan bekas jerawat (PIH berwarna cokelat dan tidak disertai kemerahan).
  @visibleForTesting
  static void relabelInflamedPih(
    List<SkinVisualBox> visualBoxes, {
    required Map<String, int> detectionCounts,
    required Map<String, double> confidences,
  }) {
    final redness = [
      for (final box in visualBoxes)
        if (box.label == 'Redness') box.normalizedRect,
    ];
    if (redness.isEmpty) return;
    var changed = false;
    for (var i = 0; i < visualBoxes.length; i++) {
      final box = visualBoxes[i];
      if (box.label != 'PIH') continue;
      final center = box.normalizedRect.center;
      if (!redness.any((r) => r.contains(center))) continue;
      visualBoxes[i] = SkinVisualBox(
        label: 'Acne',
        score: box.score,
        normalizedRect: box.normalizedRect,
      );
      changed = true;
    }
    if (!changed) return;
    for (final name in const ['Acne', 'PIH']) {
      final boxes = visualBoxes.where((b) => b.label == name);
      detectionCounts[name] = boxes.length;
      if (boxes.isEmpty) {
        confidences.remove(name);
      } else {
        confidences[name] = boxes.map((b) => b.score).reduce(math.max);
      }
    }
  }

  _PaddedFaceCrop _cropPaddedFace(img.Image source, Rect rect) {
    final width = source.width;
    final height = source.height;
    var x1 = rect.left.floor();
    var y1 = rect.top.floor();
    var x2 = rect.right.ceil();
    var y2 = rect.bottom.ceil();

    // ML Kit returns coordinates for the upright image. Clamp before padding.
    x1 = x1.clamp(0, width - 1).toInt();
    y1 = y1.clamp(0, height - 1).toInt();
    x2 = x2.clamp(x1 + 1, width).toInt();
    y2 = y2.clamp(y1 + 1, height).toInt();

    final faceWidth = x2 - x1;
    final faceHeight = y2 - y1;
    final padX = (faceWidth * _facePadding).round();
    final padY = (faceHeight * _facePadding).round();
    final paddedX1 = (x1 - padX).clamp(0, width - 1).toInt();
    final paddedY1 = (y1 - padY).clamp(0, height - 1).toInt();
    final paddedX2 = (x2 + padX).clamp(paddedX1 + 1, width).toInt();
    final paddedY2 = (y2 + padY).clamp(paddedY1 + 1, height).toInt();

    final cropped = img.copyCrop(
      source,
      x: paddedX1,
      y: paddedY1,
      width: paddedX2 - paddedX1,
      height: paddedY2 - paddedY1,
    );

    return _PaddedFaceCrop(
      image: cropped,
      paddedX1: paddedX1,
      paddedY1: paddedY1,
      paddedX2: paddedX2,
      paddedY2: paddedY2,
    );
  }

  _PreparedInput _letterbox(img.Image source, {bool nhwc = false}) {
    final scale = math
        .min(
          _inputSize / source.width,
          _inputSize / source.height,
        )
        .toDouble();
    final resizedWidth =
        (source.width * scale).round().clamp(1, _inputSize).toInt();
    final resizedHeight =
        (source.height * scale).round().clamp(1, _inputSize).toInt();
    final padX = _inputSize - resizedWidth;
    final padY = _inputSize - resizedHeight;
    // Same asymmetric rounding convention used by Ultralytics LetterBox.
    final left = (padX / 2 - 0.1).round();
    final top = (padY / 2 - 0.1).round();

    final resized = img.copyResize(
      source,
      width: resizedWidth,
      height: resizedHeight,
      interpolation: img.Interpolation.linear,
    );

    final planeSize = _inputSize * _inputSize;
    final input = Float32List(3 * planeSize);
    const paddingValue = 114.0 / 255.0;
    input.fillRange(0, input.length, paddingValue);

    for (var y = 0; y < resizedHeight; y++) {
      final targetY = y + top;
      for (var x = 0; x < resizedWidth; x++) {
        final pixel = resized.getPixel(x, y);
        final targetX = x + left;
        final offset = targetY * _inputSize + targetX;
        if (nhwc) {
          input[offset * 3] = pixel.r.toDouble() / 255.0;
          input[offset * 3 + 1] = pixel.g.toDouble() / 255.0;
          input[offset * 3 + 2] = pixel.b.toDouble() / 255.0;
        } else {
          input[offset] = pixel.r.toDouble() / 255.0;
          input[planeSize + offset] = pixel.g.toDouble() / 255.0;
          input[2 * planeSize + offset] = pixel.b.toDouble() / 255.0;
        }
      }
    }

    return _PreparedInput(
      input: input,
      sourceWidth: source.width,
      sourceHeight: source.height,
      scale: scale,
      left: left,
      top: top,
    );
  }

  List<_YoloCandidate> _decodeCandidates(
    Object prediction, {
    required int classCount,
    required int coefficientCount,
    required double confidenceThreshold,
  }) {
    final channels = prediction as List;
    if (channels.length != 1) {
      throw StateError('Batch output YOLO tidak sesuai.');
    }
    final channelData = channels[0] as List;
    final expectedChannels = 4 + classCount + coefficientCount;
    if (channelData.length != expectedChannels) {
      throw StateError(
        'Output YOLO memiliki ${channelData.length} channel, diharapkan $expectedChannels.',
      );
    }

    final candidates = <_YoloCandidate>[];
    final anchorCount = (channelData[0] as List).length;
    for (var anchor = 0; anchor < anchorCount; anchor++) {
      // Multi-label: satu area wajah bisa berisi beberapa kondisi sekaligus
      // (mis. kerutan dan jerawat). Dulu hanya kelas berskor tertinggi yang
      // diambil, sehingga Wrinkle sering kalah dan tidak pernah muncul.
      final hits = <(int, double)>[];
      for (var classIndex = 0; classIndex < classCount; classIndex++) {
        final score =
            ((channelData[4 + classIndex] as List)[anchor] as num).toDouble();
        if (score.isFinite && score >= confidenceThreshold) {
          hits.add((classIndex, score));
        }
      }
      if (hits.isEmpty) continue;

      final rawCx = ((channelData[0] as List)[anchor] as num).toDouble();
      final rawCy = ((channelData[1] as List)[anchor] as num).toDouble();
      final rawW = ((channelData[2] as List)[anchor] as num).toDouble();
      final rawH = ((channelData[3] as List)[anchor] as num).toDouble();
      if (![rawCx, rawCy, rawW, rawH].every((v) => v.isFinite) ||
          rawW <= 0 ||
          rawH <= 0) {
        continue;
      }

      // YOLOv8 LiteRT outputs box coordinates normalized to [0..1].
      // When normalized, scale up to the 640x640 letterbox coordinate space.
      final isNormalized =
          rawCx <= 2.0 && rawCy <= 2.0 && rawW <= 2.0 && rawH <= 2.0;
      final scaleFactor = isNormalized ? _inputSize.toDouble() : 1.0;

      final centerX = rawCx * scaleFactor;
      final centerY = rawCy * scaleFactor;
      final boxWidth = rawW * scaleFactor;
      final boxHeight = rawH * scaleFactor;

      final coefficients = <double>[];
      for (var index = 0; index < coefficientCount; index++) {
        coefficients.add(
          ((channelData[4 + classCount + index] as List)[anchor] as num)
              .toDouble(),
        );
      }
      for (final (classId, score) in hits) {
        candidates.add(
          _YoloCandidate(
            x1: centerX - boxWidth / 2,
            y1: centerY - boxHeight / 2,
            x2: centerX + boxWidth / 2,
            y2: centerY + boxHeight / 2,
            score: score,
            classId: classId,
            coefficients: coefficients,
          ),
        );
      }
    }
    return candidates;
  }

  List<_YoloCandidate> _nonMaximumSuppression(
    List<_YoloCandidate> candidates,
  ) {
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final kept = <_YoloCandidate>[];
    final keptByClass = <int, List<_YoloCandidate>>{};
    for (final candidate in candidates) {
      final sameClass =
          keptByClass.putIfAbsent(candidate.classId, () => <_YoloCandidate>[]);
      if (sameClass.length >= _maxDetectionsPerClass) continue;
      final suppressed = sameClass.any((previous) =>
          _intersectionOverUnion(candidate, previous) > _nmsIouThreshold);
      if (suppressed) continue;
      sameClass.add(candidate);
      kept.add(candidate);
    }
    return kept;
  }

  /// Untuk tes: decode keluaran YOLO lalu NMS, kembalikan (kelas, skor) yang lolos.
  @visibleForTesting
  List<(int, double)> decodeAndSuppressForTesting(
    Object prediction, {
    int classCount = 5,
    double confidenceThreshold = _detectionConfidenceThreshold,
  }) =>
      [
        for (final c in _nonMaximumSuppression(_decodeCandidates(
          prediction,
          classCount: classCount,
          coefficientCount: 0,
          confidenceThreshold: confidenceThreshold,
        )))
          (c.classId, c.score),
      ];

  double _intersectionOverUnion(_YoloCandidate a, _YoloCandidate b) {
    final left = math.max(a.x1, b.x1);
    final top = math.max(a.y1, b.y1);
    final right = math.min(a.x2, b.x2);
    final bottom = math.min(a.y2, b.y2);
    final intersection =
        math.max(0.0, right - left) * math.max(0.0, bottom - top);
    final areaA = math.max(0.0, a.x2 - a.x1) * math.max(0.0, a.y2 - a.y1);
    final areaB = math.max(0.0, b.x2 - b.x1) * math.max(0.0, b.y2 - b.y1);
    final union = areaA + areaB - intersection;
    return union <= 0 ? 0.0 : (intersection / union).toDouble();
  }

  _CropBox? _toCropBox(_YoloCandidate candidate, _PreparedInput prepared) {
    final x1 = ((candidate.x1 - prepared.left) / prepared.scale)
        .clamp(0.0, prepared.sourceWidth.toDouble())
        .toDouble();
    final y1 = ((candidate.y1 - prepared.top) / prepared.scale)
        .clamp(0.0, prepared.sourceHeight.toDouble())
        .toDouble();
    final x2 = ((candidate.x2 - prepared.left) / prepared.scale)
        .clamp(0.0, prepared.sourceWidth.toDouble())
        .toDouble();
    final y2 = ((candidate.y2 - prepared.top) / prepared.scale)
        .clamp(0.0, prepared.sourceHeight.toDouble())
        .toDouble();
    if (x2 <= x1 || y2 <= y1) return null;
    return _CropBox(x1, y1, x2, y2);
  }

  String _readableError(Object error) {
    final message = error.toString();
    return message.startsWith('Exception: ')
        ? message.substring('Exception: '.length)
        : message;
  }

  Future<void> _closeRuntimes() async {
    final runtime = _detectionRuntime;
    final acne = _acneRuntime;
    _detectionRuntime = null;
    _acneRuntime = null;
    await runtime?.close();
    await acne?.close();
  }

  Future<void> dispose() async {
    _disposed = true;
    await _faceDetector?.close();
    _faceDetector = null;
    await _closeRuntimes();
  }
}

class SkinAnalysisException implements Exception {
  const SkinAnalysisException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _PreparedInput {
  const _PreparedInput({
    required this.input,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.scale,
    required this.left,
    required this.top,
  });

  final Float32List input;
  final int sourceWidth;
  final int sourceHeight;
  final double scale;
  final int left;
  final int top;
}

class _CropBox {
  const _CropBox(this.x1, this.y1, this.x2, this.y2);
  final double x1;
  final double y1;
  final double x2;
  final double y2;
}

class _YoloCandidate {
  const _YoloCandidate({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.score,
    required this.classId,
    required this.coefficients,
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double score;
  final int classId;
  final List<double> coefficients;
}

class _PaddedFaceCrop {
  const _PaddedFaceCrop({
    required this.image,
    required this.paddedX1,
    required this.paddedY1,
    required this.paddedX2,
    required this.paddedY2,
  });

  final img.Image image;
  final int paddedX1;
  final int paddedY1;
  final int paddedX2;
  final int paddedY2;
}

class _YoloRuntime {
  _YoloRuntime(this._interpreter, this._isolate, this._outputShapes,
      {this.flatOutput = false});

  final Interpreter _interpreter;
  final IsolateInterpreter _isolate;
  final List<List<int>> _outputShapes;

  /// Output disalin ke satu Float32List datar (jalur salin byte langsung),
  /// lebih cepat untuk output besar seperti [1, 25200, 6].
  final bool flatOutput;

  static Future<_YoloRuntime> load(
    String asset, {
    required List<List<int>> expectedOutputs,
    List<int> inputShape = const [1, 3, 640, 640],
    bool flatOutput = false,
  }) async {
    final options = InterpreterOptions()..threads = 4;
    final interpreter = await Interpreter.fromAsset(asset, options: options);
    try {
      final actualInput = interpreter.getInputTensor(0).shape;
      if (actualInput.toString() != inputShape.toString()) {
        throw StateError('Input tensor $asset tidak sesuai: $actualInput');
      }
      final actualOutputs = interpreter
          .getOutputTensors()
          .map((tensor) => tensor.shape)
          .toList(growable: false);
      if (actualOutputs.length != expectedOutputs.length) {
        throw StateError('Jumlah output tensor $asset tidak sesuai.');
      }
      for (var i = 0; i < expectedOutputs.length; i++) {
        if (actualOutputs[i].toString() != expectedOutputs[i].toString()) {
          throw StateError(
            'Output tensor $asset[$i] ${actualOutputs[i]} tidak sesuai dengan ${expectedOutputs[i]}.',
          );
        }
      }
      if (!interpreter.isAllocated) interpreter.allocateTensors();
      final isolate = await IsolateInterpreter.create(
        address: interpreter.address,
      );
      return _YoloRuntime(interpreter, isolate, actualOutputs,
          flatOutput: flatOutput);
    } catch (_) {
      interpreter.close();
      rethrow;
    }
  }

  Future<List<Object>> run(Float32List input) async {
    final outputBuffers = flatOutput
        ? [
            for (final shape in _outputShapes)
              Float32List(shape.fold(1, (a, b) => a * b)),
          ]
        : _outputShapes.map(_allocate).toList(growable: false);
    if (outputBuffers.length == 1) {
      await _isolate.run(input, outputBuffers.first);
    } else {
      await _isolate.runForMultipleInputs(
        [input],
        {for (var i = 0; i < outputBuffers.length; i++) i: outputBuffers[i]},
      );
    }
    return outputBuffers;
  }

  Object _allocate(List<int> shape, [int depth = 0]) {
    if (depth == shape.length - 1) {
      return Float32List(shape[depth]);
    }
    return List<Object>.generate(
      shape[depth],
      (_) => _allocate(shape, depth + 1),
      growable: false,
    );
  }

  Future<void> close() async {
    await _isolate.close();
    _interpreter.close();
  }
}
