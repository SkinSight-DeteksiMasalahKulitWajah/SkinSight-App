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

/// On-device inference pipeline for the unified 5-condition YOLO11 LiteRT model.
///
/// Pipeline: ML Kit face detection -> largest-face crop with 12% context ->
/// 640x640 letterbox -> YOLO11 raw-output decode/NMS -> real findings.
/// Redness additionally gets a colour-based second opinion
/// ([RednessColorAnalyzer]) for diffuse flushing the model tends to miss.
/// Skin type comes from a separate EfficientNetB0 classifier on the same crop.
class SkinOnDeviceAnalyzer {
  SkinOnDeviceAnalyzer._();

  static final SkinOnDeviceAnalyzer instance = SkinOnDeviceAnalyzer._();

  static const int _inputSize = 640;
  static const int _anchors = 8400;
  // Detection confidence threshold for Acne / PIH / Dark Circle.
  static const double _detectionConfidenceThreshold = 0.15;
  static const double _nmsIouThreshold = 0.70;
  // Skor minimum agar temuan dihitung dan ditandai. Kandidat tetap disaring
  // dari 0,15 (agar NMS adil), tetapi skor 0,15-0,35 untuk PIH/Dark Circle
  // terlalu sering berupa pori, bayangan, atau rambut. Acne memakai 0,20 karena
  // model ini jarang memberi skor tinggi untuk jerawat kecil. Wrinkle berskor
  // rendah pada model ini, jadi tetap memakai ambang dasar.
  static const _minScoreByClass = <String, double>{
    'Acne': 0.20,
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

  static const _skinTypeAsset = 'assets/ml_models/skin_type_float32.tflite';
  static const int _skinTypeInputSize = 224;

  /// Urutan keluaran model jenis kulit (abjad, sesuai folder data latih).
  static const _skinTypeNames = <String>[
    'Combination',
    'Dry',
    'Normal',
    'Oily',
  ];

  static const _detectionNames = <String>[
    'Acne',
    'PIH',
    'Dark Circle',
    'Redness',
    'Wrinkle',
  ];

  FaceDetector? _faceDetector;
  _LiteRtRuntime? _detectionRuntime;
  _LiteRtRuntime? _skinTypeRuntime;
  Future<void>? _initializing;

  SkinAnalysis? _lastAnalysis;
  Uint8List? _lastBytes;

  void clearCache() {
    _lastAnalysis = null;
    _lastBytes = null;
  }

  Future<void> _ensureInitialized() {
    if (_faceDetector != null &&
        _detectionRuntime != null &&
        _skinTypeRuntime != null) {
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

      _detectionRuntime = await _LiteRtRuntime.load(
        _detectionAsset,
        expectedInput: const [1, 3, _inputSize, _inputSize],
        expectedOutputs: const [
          [1, 9, _anchors],
        ],
      );
      _skinTypeRuntime = await _LiteRtRuntime.load(
        _skinTypeAsset,
        expectedInput: const [1, _skinTypeInputSize, _skinTypeInputSize, 3],
        expectedOutputs: const [
          [1, 4],
        ],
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
  /// Kandidat disaring dari skor 0.15, lalu dihitung sesuai ambang per kelas
  /// (lihat [_minScoreByClass]).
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

      final skinTypeOutput =
          await _skinTypeRuntime!.run(skinTypeInput(faceCrop));
      final skinType = decodeSkinType(
        (skinTypeOutput[0] as List).first as List<double>,
      );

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
        skinType: skinType.name,
        skinTypeConfidence: skinType.confidence,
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

  /// Piksel RGB mentah 0-255 (NHWC): penskalaan sudah ada di dalam model.
  @visibleForTesting
  static Float32List skinTypeInput(img.Image faceCrop) {
    final resized = img.copyResize(
      faceCrop,
      width: _skinTypeInputSize,
      height: _skinTypeInputSize,
      interpolation: img.Interpolation.linear,
    );
    final input = Float32List(_skinTypeInputSize * _skinTypeInputSize * 3);
    var offset = 0;
    for (final pixel in resized) {
      input[offset++] = pixel.r.toDouble();
      input[offset++] = pixel.g.toDouble();
      input[offset++] = pixel.b.toDouble();
    }
    return input;
  }

  /// Jenis kulit dengan peluang tertinggi.
  @visibleForTesting
  static ({String name, double confidence}) decodeSkinType(
    List<double> probabilities,
  ) {
    var best = 0;
    for (var i = 1; i < _skinTypeNames.length; i++) {
      if (probabilities[i] > probabilities[best]) best = i;
    }
    return (
      name: _skinTypeNames[best],
      confidence: probabilities[best].clamp(0.0, 1.0),
    );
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

  _PreparedInput _letterbox(img.Image source) {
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
        input[offset] = pixel.r.toDouble() / 255.0;
        input[planeSize + offset] = pixel.g.toDouble() / 255.0;
        input[2 * planeSize + offset] = pixel.b.toDouble() / 255.0;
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
    required double confidenceThreshold,
  }) {
    final channels = prediction as List;
    if (channels.length != 1) {
      throw StateError('Batch output YOLO tidak sesuai.');
    }
    final channelData = channels[0] as List;
    final expectedChannels = 4 + classCount;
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

      // YOLO11 LiteRT outputs box coordinates normalized to [0..1].
      // When normalized, scale up to the 640x640 letterbox coordinate space.
      final isNormalized =
          rawCx <= 2.0 && rawCy <= 2.0 && rawW <= 2.0 && rawH <= 2.0;
      final scaleFactor = isNormalized ? _inputSize.toDouble() : 1.0;

      final centerX = rawCx * scaleFactor;
      final centerY = rawCy * scaleFactor;
      final boxWidth = rawW * scaleFactor;
      final boxHeight = rawH * scaleFactor;

      for (final (classId, score) in hits) {
        candidates.add(
          _YoloCandidate(
            x1: centerX - boxWidth / 2,
            y1: centerY - boxHeight / 2,
            x2: centerX + boxWidth / 2,
            y2: centerY + boxHeight / 2,
            score: score,
            classId: classId,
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
    final runtimes = [_detectionRuntime, _skinTypeRuntime];
    _detectionRuntime = null;
    _skinTypeRuntime = null;
    for (final runtime in runtimes) {
      await runtime?.close();
    }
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
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double score;
  final int classId;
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

class _LiteRtRuntime {
  _LiteRtRuntime(this._interpreter, this._isolate, this._outputShapes);

  final Interpreter _interpreter;
  final IsolateInterpreter _isolate;
  final List<List<int>> _outputShapes;

  static Future<_LiteRtRuntime> load(
    String asset, {
    required List<int> expectedInput,
    required List<List<int>> expectedOutputs,
  }) async {
    final options = InterpreterOptions()..threads = 4;
    final interpreter = await Interpreter.fromAsset(asset, options: options);
    try {
      final actualInput = interpreter.getInputTensor(0).shape;
      if (actualInput.toString() != expectedInput.toString()) {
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
      return _LiteRtRuntime(interpreter, isolate, actualOutputs);
    } catch (_) {
      interpreter.close();
      rethrow;
    }
  }

  Future<List<Object>> run(Float32List input) async {
    final outputBuffers =
        _outputShapes.map(_allocate).toList(growable: false);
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
