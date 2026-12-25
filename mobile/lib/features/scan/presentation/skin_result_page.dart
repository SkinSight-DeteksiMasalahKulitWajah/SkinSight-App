import 'dart:typed_data';
import 'package:flutter/material.dart';
import'../../education/data/skin_scan_education.dart';
import'../../education/presentation/education_result_screen.dart';
import'../../history/data/skin_history_repository.dart';
import'../../journeys/data/skin_journey_store.dart';
import'../data/skin_type_choice.dart';
import'../models/skin_analysis.dart';
import'../../../core/theme/skin_theme.dart';
import './widgets/finding_count_editor.dart';
import'./widgets/skin_analysis_view.dart';
import'./widgets/skin_type_picker.dart';
import'../../../shared/widgets/skin_page_background.dart';
import'../../../shared/widgets/design_system/skin_ui.dart';
import'../../progress/presentation/skin_progress_page.dart';
import '../../tutorial/data/skin_tutorial_store.dart';
import '../../tutorial/presentation/flow_tutorials.dart';
import '../../tutorial/presentation/skin_tutorial_host.dart';
import'./skin_scan_page.dart';

/// Hasil satu foto. Temuan visual dan jenis kulit berasal dari inference
/// on-device; jenis kulit bisa diganti pengguna lewat [SkinTypeChoice].
class SkinResultPage extends StatefulWidget {
  final Uint8List? selfieBytes;
  final SkinAnalysis? analysis;
  final bool archived;

  /// Hasil foto sementara sebelum dimasukkan ke pengumpulan scan pertama.
  final bool collectionReview;

  /// Dipakai untuk sesi foto di dalam check-in; tidak menyimpan baseline baru.
  final bool sessionPreview;

  /// Dipanggil saat jumlah temuan diubah, untuk hasil yang belum tersimpan.
  /// Bila null, perubahan langsung disimpan ke riwayat dan Skin Journey.
  final ValueChanged<SkinAnalysis>? onEdited;
  const SkinResultPage(
      {super.key,
      this.selfieBytes,
      this.analysis,
      this.archived = false,
      this.collectionReview = false,
      this.sessionPreview = false,
      this.onEdited});
  @override
  State<SkinResultPage> createState() => _SkinResultPageState();
}

class _SkinResultPageState extends State<SkinResultPage> {
  SkinAnalysis? _data;
  bool _saving = false;
  bool _saved = false;
  final _findingsKey = GlobalKey();
  final _tutorial = ResultTutorialTargets();

  /// Tutorial hanya untuk hasil scan baru yang valid dan belum disimpan;
  /// tidak untuk arsip, pratinjau pengumpulan, atau sesi foto check-in.
  bool get _isFreshResult {
    final a = _data;
    return !widget.archived &&
        !widget.collectionReview &&
        !widget.sessionPreview &&
        !_saved &&
        a != null &&
        (a.modelConnected || a.isDemo) &&
        (a.selfieBytes ?? widget.selfieBytes) != null;
  }

  String _formatSkinType(String type) =>
      skinTypeLabels[type] ??
      switch (type.toLowerCase()) {
        'dry' => 'Kering',
        'oily' => 'Berminyak',
        'normal' => 'Normal',
        'combination' => 'Kombinasi',
        _ => type,
      };

  @override
  void initState() {
    super.initState();
    // Scan production must pass a real on-device analysis. Do not fabricate
    // visual findings when this page is opened without an analysis payload.
    _data = widget.analysis;
  }

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: SkinTokens.slow,
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _save() async {
    final a = _data;
    final bytes = a?.selfieBytes ?? widget.selfieBytes;
    if (_saved || _saving || bytes == null || a == null) return;
    if (SkinJourneyStore.instance.consent != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Izinkan pemrosesan foto di kuesioner terlebih dahulu.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await SkinHistoryRepository.instance.saveLatest(
        bytes,
        findings: a.visualFindings,
        skinType: a.skinType,
        modelConnected: a.modelConnected,
        isDemo: a.isDemo,
        detectionCounts: a.detectionCounts,
        scannedCounts: a.scannedCounts,
        segmentationAreas: a.segmentationAreas,
        classConfidences: a.classConfidences,
        skinTypeConfidence: a.skinTypeConfidence,
        modelVersion: a.modelVersion,
        quality: a.modelConnected ? 'pass' : 'unchecked',
        faceRect: a.faceRect,
        visualBoxes: a.visualBoxes,
        imageWidth: a.imageWidth,
        imageHeight: a.imageHeight,
      );
      await SkinJourneyStore.instance.syncNow();
    } finally {
      if (mounted) {
        setState(() {
          _saved = true;
          _saving = false;
        });
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Hasil scan tersimpan ke Riwayat & Skin Journey.'),
      ),
    );
    Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const SkinProgressPage()));
  }

  Future<void> _editCount(String name) async {
    final before = _data;
    if (before == null || _saving || _saved) return;
    final count = await showFindingCountEditor(
      context,
      label: findingLabels[name] ?? name,
      count: before.detectionCounts[name] ?? 0,
      scanned: before.scannedCount(name),
    );
    final a = _data;
    if (!mounted || count == null || a == null) return;
    if (count == (a.detectionCounts[name] ?? 0)) return;
    final edited = a.withCount(name, count);
    setState(() => _data = edited);
    final onEdited = widget.onEdited;
    if (onEdited != null) {
      onEdited(edited);
    } else {
      // Hasil baru yang belum disimpan tidak ada di riwayat, jadi dilewati di
      // sana; jumlahnya ikut tersimpan lewat tombol Simpan.
      await SkinHistoryRepository.instance.setFindingCount(a.id, name, count);
    }
  }

  List<SkinMetric> _metrics(List<String> found, SkinAnalysis a) => [
        for (final c in found)
          (
            label: findingLabels[c] ?? c,
            value: _amount(c, a),
            fraction: ((a.detectionCounts[c] ?? 0) / 10).clamp(0.1, 1.0),
          ),
      ];

  String _amount(String name, SkinAnalysis a) =>
      '${a.detectionCounts[name] ?? 0} titik';

  /// Navigasi ke halaman DETAIL edukasi (bukan halaman/dialog yang sama)
  /// dengan membawa data hasil scan yang sedang dibuka.
  Future<void> _openEducation(SkinAnalysis analysis, {String? focus}) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EducationResultScreen(
          analysis: analysis,
          selfieBytes: widget.selfieBytes,
          focusFinding: focus,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SkinTypeChoice.instance,
        builder: (context, _) => _buildPage(context),
      );

  Widget _buildPage(BuildContext context) {
    final a = _data;
    final photo = a?.selfieBytes ?? widget.selfieBytes;
    final analysis = a != null && (a.modelConnected || a.isDemo) ? a : null;
    final hasData = analysis != null;
    final found = analysis?.visualFindings ?? const <String>[];
    final other = SkinJourneyStore.visualClasses
        .where((c) => !found.contains(c))
        .toList();
    final choice = SkinTypeChoice.instance.value;
    final type = analysis == null
        ? 'Belum diketahui'
        : SkinTypeChoice.instance.resolve(analysis.skinType)!;
    final typeDesc = switch (type) {
      'Dry' =>
        'Cenderung membutuhkan perhatian pada kelembapan dan toleransi bahan aktif.',
      'Oily' =>
        'Formulasi ringan dapat membantu kenyamanan, tanpa mengabaikan pelembap.',
      'Normal' => 'Fokuskan perawatan pada keluhan dan respons kulit.',
      'Combination' =>
        'Area T-zone dan pipi bisa memiliki kebutuhan yang berbeda.',
      _ => 'Estimasi jenis kulit belum tersedia.',
    };

    return SkinTutorialHost(
      stage: SkinTutorialStage.result,
      steps: () => _isFreshResult
          ? _tutorial.steps(hasFindings: found.isNotEmpty)
          : const [],
      child: Scaffold(
      backgroundColor: SkinTokens.backgroundLight,
      body: SkinPageBackground(
          child: SafeArea(
              bottom: false,
              child: Center(
                  child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: SkinTokens.maxWidth),
                // Seluruh isi dibangun sekaligus agar Scrollable.ensureVisible
                // ke seksi temuan selalu menemukan targetnya.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SkinReveal(
                        child: SkinAnalysisView(
                          photo: photo == null ? null : MemoryImage(photo),
                          photoHeight: 400,
                          badge: hasData
                              ? 'Jenis kulit: ${_formatSkinType(type)}'
                              : 'Belum ada hasil',
                          faceRect: analysis?.faceRect,
                          visualBoxes: analysis?.visualBoxes ?? const [],
                          imageWidth: analysis?.imageWidth,
                          imageHeight: analysis?.imageHeight,
                          backKey: const Key('result-back'),
                          onBack: () => Navigator.of(context).maybePop(),
                          trailing: analysis?.isDemo == true
                              ? const SkinPill(
                                  label: 'Demo',
                                  tone: SkinTone.warning,
                                  icon: Icons.science_outlined,
                                )
                              : null,
                          metrics: analysis != null
                              ? _metrics(found, analysis)
                              : const [],
                          emptyMessage: hasData
                              ? 'Tidak ada temuan visual pada sesi ini.'
                              : 'Hasil analisis belum tersedia.',
                          recommendationLabel: 'Lihat temuan',
                          // Edukasi dibuka dengan mengetuk temuan di daftar.
                          onRecommendation: () => _scrollTo(_findingsKey),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SkinTokens.pageInset - 4,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            KeyedSubtree(
                              key: _tutorial.summary,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                            Text(
                              widget.sessionPreview
                                  ? 'Hasil Sesi Foto'
                                  : 'Hasil Analisis',
                              style: SkinTokens.title,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (a != null)
                                  SkinFormat.longDate(a.analyzedAt),
                                hasData
                                    ? '${found.length} jenis temuan visual'
                                    : 'Hasil analisis belum tersedia',
                              ].join(' · '),
                              style: SkinTokens.caption,
                            ),
                            const SizedBox(height: 16),
                            SkinReveal(
                              delay: const Duration(milliseconds: 80),
                              child: _SkinTypeCard(
                                type: _formatSkinType(type),
                                description: typeDesc,
                                chosen: hasData && choice != null,
                                scanned: analysis?.skinType,
                              ),
                            ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            const SkinNotice(
                              key: Key('result-medical-disclaimer'),
                              tone: SkinTone.neutral,
                              icon: Icons.health_and_safety_outlined,
                              message:
                                  'Hasil AI ini hanya gambaran awal, bukan diagnosis. Untuk tindakan medis, konsultasikan dengan dokter.',
                            ),
                            const SizedBox(height: 26),
                            KeyedSubtree(
                              key: _tutorial.findings,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                            SkinSectionTitle(
                              key: _findingsKey,
                              title: 'Temuan visual',
                              subtitle:
                                  'Ketuk temuan untuk melihat cara merawatnya. Jumlah kurang tepat? Ketuk ikon pensil.',
                            ),
                            const SizedBox(height: 12),
                            if (hasData)
                              SkinCard(
                                key: const Key('result-compact-findings-v10'),
                                color: Colors.white,
                                borderColor: SkinTokens.border,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 4),
                                child: Column(children: [
                                  if (found.isEmpty)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 12),
                                      child: Text(
                                          'Tidak ada temuan pada sesi ini.',
                                          style: SkinTokens.caption),
                                    ),
                                  for (final c in found) ...[
                                    if (c != found.first)
                                      const Divider(
                                        height: 1,
                                        color: SkinTokens.border,
                                      ),
                                    if (c == found.first)
                                      KeyedSubtree(
                                        key: _tutorial.firstFinding,
                                        child: _findingRow(c, analysis),
                                      )
                                    else
                                      _findingRow(c, analysis),
                                  ],
                                ]),
                              )
                            else
                              const SkinCard(
                                child: SkinEmptyState(
                                  compact: true,
                                  icon: Icons.image_search_rounded,
                                  title: 'Belum ada hasil',
                                  message: 'Belum ada hasil yang tersimpan.',
                                ),
                              ),
                                ],
                              ),
                            ),
                            if (other.isNotEmpty && hasData) ...[
                              const SizedBox(height: 14),
                              const Row(children: [
                                Icon(Icons.remove_circle_outline,
                                    color: SkinTokens.muted, size: 16),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text('Tidak terdeteksi pada sesi ini',
                                      style: TextStyle(
                                        color: SkinTokens.muted,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      )),
                                ),
                              ]),
                              const SizedBox(height: 2),
                              const Text(
                                'Menurutmu ada? Ketuk untuk mengisi jumlahnya.',
                                style: SkinTokens.caption,
                              ),
                              Wrap(
                                spacing: 6,
                                children: [
                                  for (final c in other)
                                    Semantics(
                                      button: true,
                                      child: InkWell(
                                        key: ValueKey('result-add-finding-$c'),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        onTap: () => _editCount(c),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                              minHeight: 44),
                                          child: Align(
                                            widthFactor: 1,
                                            heightFactor: 1,
                                            child: SkinPill(
                                              icon: Icons.add_rounded,
                                              label: [
                                                findingLabels[c] ?? c,
                                                if (analysis.isCountEdited(c))
                                                  'hasil scan ${analysis.scannedCount(c)}',
                                              ].join(' · '),
                                              tone: SkinTone.neutral,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )))),
      bottomNavigationBar: widget.archived
          ? null
          : widget.collectionReview
              ? SkinBottomBar(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          key: const Key('review-retry-scan'),
                          onPressed: () => Navigator.of(context).pop('retry'),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Ulangi'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          key: const Key('review-save-photo'),
                          onPressed: () => Navigator.of(context).pop('save'),
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('Simpan Foto'),
                        ),
                      ),
                    ],
                  ),
                )
              : widget.sessionPreview
                  ? SkinBottomBar(
                      child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              key: const Key('session-preview-done'),
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.check_circle_outline),
                              label: const Text('Sesi masuk draft • Kembali'))))
                  : SkinBottomBar(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.of(context)
                                  .pushReplacement(MaterialPageRoute<void>(
                                builder: (_) => const SkinScanPage(),
                              )),
                              icon: const Icon(Icons.refresh_rounded, size: 20),
                              label: const Text('Ulangi'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: KeyedSubtree(
                              key: _tutorial.save,
                              child: FilledButton.icon(
                              key: const Key('save-result'),
                              onPressed: _saving || _saved ? null : _save,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.bookmark_add_outlined,
                                      size: 20,
                                    ),
                              label: Text(
                                _saving ? 'Menyimpan...' : 'Simpan ke Journey',
                              ),
                            ),
                            ),
                          ),
                        ],
                      ),
                    ),
      ),
    );
  }

  // Satu panel ringkas; setiap kelas satu BARIS, bukan kartu tinggi 156 px.
  Widget _findingRow(String name, SkinAnalysis a) {
    final amount = '${a.detectionCounts[name] ?? 0}';
    final color = findingColor(name);
    return Material(
      key: ValueKey('result-finding-$name'),
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _openEducation(a, focus: name),
        child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white)),
            child: Icon(findingIcon(name), color: color, size: 20)),
        const SizedBox(width: 12),
        Expanded(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(findingLabels[name] ?? name,
                style: const TextStyle(
                    color: SkinTokens.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15)),
            const SizedBox(height: 2),
            const Text('Lihat cara merawat',
                style: TextStyle(
                    color: SkinTokens.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
            if (a.isCountEdited(name))
              Text('Diubah · hasil scan ${a.scannedCount(name)}',
                  key: ValueKey('result-scanned-count-$name'),
                  style: SkinTokens.caption),
          ],
        )),
        const SizedBox(width: 12),
        Text(amount,
            style: const TextStyle(
                fontSize: 22,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: SkinTokens.ink)),
        const SizedBox(width: 4),
        const Text('titik',
            style: TextStyle(
                color: SkinTokens.muted,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
        IconButton(
          key: ValueKey('result-edit-count-$name'),
          tooltip: 'Ubah jumlah ${findingLabels[name] ?? name}',
          onPressed: () => _editCount(name),
          icon: const Icon(Icons.edit_outlined,
              color: SkinTokens.muted, size: 20),
        ),
      ]),
        ),
      ),
    );
  }
}

class _SkinTypeCard extends StatelessWidget {
  const _SkinTypeCard({
    required this.type,
    required this.description,
    required this.chosen,
    required this.scanned,
  });

  final String type;
  final String description;

  /// True bila [type] dipilih pengguna, bukan hasil scan.
  final bool chosen;

  /// Hasil scan asli; null bila hasil analisis belum ada.
  final String? scanned;

  @override
  Widget build(BuildContext context) {
    return SkinCard(
      padding: const EdgeInsets.all(18),
      radius: 30,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            const SkinIconTile(icon: Icons.water_drop_outlined, size: 50),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chosen ? 'JENIS KULIT PILIHANMU' : 'ESTIMASI JENIS KULIT',
                    style: SkinTokens.eyebrow,
                  ),
                  const SizedBox(height: 4),
                  Text(type, style: SkinTokens.number.copyWith(fontSize: 24)),
                ],
              ),
            ),
            if (scanned != null)
              SkinTypeChangeButton(
                key: const Key('result-change-skin-type'),
                scanned: scanned,
              ),
          ]),
          const SizedBox(height: 12),
          Text(description, style: SkinTokens.caption),
          if (chosen && skinTypeLabels.containsKey(scanned)) ...[
            const SizedBox(height: 6),
            Text(
              'Hasil scan: ${skinTypeLabels[scanned]}',
              key: const Key('result-scanned-skin-type'),
              style: SkinTokens.caption,
            ),
          ],
        ],
      ),
    );
  }
}
