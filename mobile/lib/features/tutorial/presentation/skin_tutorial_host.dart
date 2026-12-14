import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/skin_tutorial_store.dart';
import 'skin_coach_marks.dart';

/// Menjalankan tutorial sorotan satu [stage] di halaman [child]:
/// - tampil otomatis sekali per perangkat, hanya bila [steps] tidak kosong
///   (halaman memberi daftar kosong bila datanya tidak valid/belum siap);
/// - tidak muncul ulang saat halaman di-rebuild;
/// - bisa diulang lewat [SkinTutorialHost.replay] dari dalam [child].
class SkinTutorialHost extends StatefulWidget {
  const SkinTutorialHost({
    super.key,
    required this.stage,
    required this.steps,
    required this.child,
    this.listenable,
  });

  final SkinTutorialStage stage;

  /// Langkah yang berlaku saat ini. Hanya sertakan elemen yang benar-benar
  /// ada di halaman; daftar kosong berarti tutorial tidak relevan sekarang.
  final List<SkinCoachMarkStep> Function() steps;

  /// Data halaman yang bisa berubah (misalnya daftar journey selesai dimuat);
  /// tutorial dicek lagi saat berubah.
  final Listenable? listenable;

  final Widget child;

  /// Membuka ulang tutorial halaman terdekat (tombol bantuan di halaman).
  static Future<void> replay(BuildContext context) async {
    await context.findAncestorStateOfType<_SkinTutorialHostState>()?._run();
  }

  @override
  State<SkinTutorialHost> createState() => _SkinTutorialHostState();
}

class _SkinTutorialHostState extends State<SkinTutorialHost> {
  bool _autoHandled = false;
  bool _checking = false;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    widget.listenable?.addListener(_onData);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoStart());
  }

  @override
  void didUpdateWidget(SkinTutorialHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable?.removeListener(_onData);
      widget.listenable?.addListener(_onData);
    }
    // Halaman di-rebuild (state berubah, misalnya foto pertama masuk atau
    // analisis selesai): cek lagi apakah tahap ini sekarang relevan.
    _onData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Bergantung pada status rute: dipanggil lagi saat halaman kembali
    // terlihat setelah rute di atasnya ditutup.
    ModalRoute.of(context);
    _onData();
  }

  @override
  void dispose() {
    widget.listenable?.removeListener(_onData);
    super.dispose();
  }

  void _onData() {
    if (_autoHandled || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoStart());
  }

  bool get _isVisibleRoute => ModalRoute.of(context)?.isCurrent ?? true;

  Future<void> _maybeAutoStart() async {
    if (!mounted || _autoHandled || _checking || _running) return;
    // Belum relevan atau tertutup halaman lain: tunggu pemicu berikutnya.
    if (!_isVisibleRoute || widget.steps().isEmpty) return;
    _checking = true;
    final show = await SkinTutorialStore.instance.shouldAutoStart(widget.stage);
    _checking = false;
    if (!mounted || _autoHandled) return;
    if (!show) {
      _autoHandled = true;
      return;
    }
    if (!_isVisibleRoute || widget.steps().isEmpty) return;
    _autoHandled = true;
    // Batal tampil (halaman lain keburu dibuka): coba lagi pada pemicu
    // berikutnya, karena status belum ditandai sudah dilihat.
    if (!await _run()) _autoHandled = false;
  }

  /// `true` bila tutorial benar-benar ditampilkan.
  Future<bool> _run() async {
    if (_running || !mounted) return false;
    _running = true;
    try {
      await waitForRouteSettled(context);
      if (!mounted) return false;
      // Ada halaman lain di atas (pengguna sudah pindah): jangan menutupinya.
      if (!_isVisibleRoute) return false;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return false;
      final steps = widget.steps();
      if (steps.isEmpty) return false;
      await showSkinCoachMarks(context, steps: steps);
      await SkinTutorialStore.instance.markSeen(widget.stage);
      return true;
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
