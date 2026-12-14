import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/skin_theme.dart';

/// Satu langkah tutorial: elemen yang disorot ([target]) dan penjelasannya.
class SkinCoachMarkStep {
  const SkinCoachMarkStep({
    required this.target,
    required this.title,
    required this.body,
    this.circle = false,
    this.radius = 18,
    this.padding = 6,
    this.reveal,
  });

  /// Kunci pada widget yang disorot. Bila widget tidak ditemukan, tooltip
  /// tetap tampil di tengah layar tanpa sorotan.
  final GlobalKey target;
  final String title;
  final String body;

  /// Sorotan berbentuk lingkaran (misalnya tombol scan bulat).
  final bool circle;
  final double radius;
  final double padding;

  /// Dipanggil bila [target] belum terbangun (misalnya item ListView di luar
  /// layar), agar halaman menggulir sampai widget itu ada. Lihat
  /// [revealInList].
  final Future<void> Function()? reveal;
}

/// Menggulir [controller] sampai [target] terbangun, dimulai dari atas.
/// Setelah itu sorotan memakai `Scrollable.ensureVisible` seperti biasa.
Future<void> revealInList(ScrollController controller, GlobalKey target) async {
  if (target.currentContext != null || !controller.hasClients) return;
  final position = controller.position;
  controller.jumpTo(position.minScrollExtent);
  await WidgetsBinding.instance.endOfFrame;
  for (var guard = 0; guard < 40 && target.currentContext == null; guard++) {
    if (!controller.hasClients) return;
    final now = controller.position;
    if (now.pixels >= now.maxScrollExtent) break;
    controller.jumpTo(
      math.min(now.pixels + now.viewportDimension * .8, now.maxScrollExtent),
    );
    await WidgetsBinding.instance.endOfFrame;
  }
}

/// Menunggu animasi masuk rute di [context] selesai, agar posisi sorotan
/// tidak meleset karena halaman masih bergeser.
Future<void> waitForRouteSettled(BuildContext context) async {
  final animation = ModalRoute.of(context)?.animation;
  if (animation == null || animation.isCompleted) return;
  final done = Completer<void>();
  void listener(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      animation.removeStatusListener(listener);
      if (!done.isCompleted) done.complete();
    }
  }

  animation.addStatusListener(listener);
  await done.future;
}

enum SkinCoachMarkResult { finished, skipped }

/// Membuka tutorial sorotan di atas halaman saat ini. Halaman di belakang
/// tetap terlihat tetapi tidak bisa disentuh. Tombol kembali HP = Lewati.
Future<SkinCoachMarkResult> showSkinCoachMarks(
  BuildContext context, {
  required List<SkinCoachMarkStep> steps,
}) async {
  if (steps.isEmpty) return SkinCoachMarkResult.finished;
  final result = await Navigator.of(context).push<SkinCoachMarkResult>(
    _SkinCoachMarkRoute(steps),
  );
  return result ?? SkinCoachMarkResult.skipped;
}

class _SkinCoachMarkRoute extends PageRoute<SkinCoachMarkResult> {
  _SkinCoachMarkRoute(this.steps)
      : super(settings: const RouteSettings(name: '/tutorial'));

  final List<SkinCoachMarkStep> steps;

  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      SkinCoachMarkOverlay(
        steps: steps,
        onClose: (result) {
          if (isCurrent) navigator?.pop(result);
        },
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
}

/// Lapisan gelap dengan sorotan + tooltip. Dipakai oleh [showSkinCoachMarks].
class SkinCoachMarkOverlay extends StatefulWidget {
  const SkinCoachMarkOverlay({
    super.key,
    required this.steps,
    required this.onClose,
  });

  final List<SkinCoachMarkStep> steps;
  final ValueChanged<SkinCoachMarkResult> onClose;

  @override
  State<SkinCoachMarkOverlay> createState() => _SkinCoachMarkOverlayState();
}

class _SkinCoachMarkOverlayState extends State<SkinCoachMarkOverlay> {
  static const _scrim = Color(0xB80B1210);
  static const _tooltip = Color(0xFF17211E);
  static const _edge = 16.0;
  static const _arrow = 10.0;

  int _index = 0;
  Rect? _target;
  bool _ready = false;
  bool _busy = true;
  bool _closed = false;
  Timer? _tracker;

  SkinCoachMarkStep get _step => widget.steps[_index];
  bool get _last => _index == widget.steps.length - 1;

  bool get _motion => !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(0));
    // Isi halaman bisa bergeser (data dimuat, banner check-in muncul), jadi
    // posisi target diperiksa ulang secara berkala; setState hanya bila berubah.
    _tracker = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _measure(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ukuran layar/rotasi/ukuran teks berubah: ukur ulang setelah tata letak.
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    _tracker?.cancel();
    super.dispose();
  }

  Future<void> _show(int index) async {
    if (!mounted) return;
    setState(() {
      _index = index;
      _busy = true;
    });
    var targetContext = _step.target.currentContext;
    final reveal = _step.reveal;
    if (targetContext == null && reveal != null) {
      await reveal();
      if (!mounted) return;
      targetContext = _step.target.currentContext;
    }
    if (targetContext != null &&
        targetContext.mounted &&
        Scrollable.maybeOf(targetContext) != null) {
      await Scrollable.ensureVisible(
        targetContext,
        alignment: .35,
        duration: _motion ? const Duration(milliseconds: 280) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    _measure(force: true);
    setState(() {
      _ready = true;
      _busy = false;
    });
  }

  void _measure({bool force = false}) {
    if (!mounted) return;
    final rect = _targetRect();
    final old = _target;
    final same = rect == null || old == null
        ? rect == old
        : (rect.topLeft - old.topLeft).distance < .5 &&
            (rect.width - old.width).abs() < .5 &&
            (rect.height - old.height).abs() < .5;
    if (same && !force) return;
    setState(() => _target = rect);
  }

  Rect? _targetRect() {
    final target = _step.target.currentContext?.findRenderObject();
    final overlay = context.findRenderObject();
    if (target is! RenderBox ||
        !target.attached ||
        !target.hasSize ||
        overlay is! RenderBox ||
        !overlay.hasSize) {
      return null;
    }
    final origin =
        target.localToGlobal(Offset.zero) - overlay.localToGlobal(Offset.zero);
    return origin & target.size;
  }

  RRect? _hole() {
    final target = _target;
    if (target == null) return null;
    final step = _step;
    if (step.circle) {
      final radius = target.longestSide / 2 + step.padding;
      return RRect.fromRectAndRadius(
        Rect.fromCircle(center: target.center, radius: radius),
        Radius.circular(radius),
      );
    }
    return RRect.fromRectAndRadius(
      target.inflate(step.padding),
      Radius.circular(step.radius + step.padding),
    );
  }

  void _next() {
    if (_busy || _closed) return;
    if (_last) {
      _close(SkinCoachMarkResult.finished);
    } else {
      _show(_index + 1);
    }
  }

  void _back() {
    if (_busy || _closed || _index == 0) return;
    _show(_index - 1);
  }

  void _close(SkinCoachMarkResult result) {
    if (_closed) return;
    _closed = true;
    _tracker?.cancel();
    widget.onClose(result);
  }

  @override
  Widget build(BuildContext context) {
    final hole = _hole();
    final duration =
        _motion ? const Duration(milliseconds: 320) : Duration.zero;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _close(SkinCoachMarkResult.skipped),
        const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _back,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: BlockSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // Menyerap semua sentuhan: elemen di belakang (termasuk
                    // yang disorot) tidak bisa diketuk selama tutorial.
                    GestureDetector(
                      key: const Key('tutorial-scrim'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: hole == null
                          ? CustomPaint(
                              size: size,
                              painter: const _SpotlightPainter(
                                hole: null,
                                color: _scrim,
                              ),
                            )
                          : TweenAnimationBuilder<RRect?>(
                              tween: _RRectTween(end: hole),
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) => CustomPaint(
                                size: size,
                                painter: _SpotlightPainter(
                                  hole: value,
                                  color: _scrim,
                                ),
                              ),
                            ),
                    ),
                    if (hole != null)
                      Positioned.fromRect(
                        rect: hole.outerRect,
                        child: const IgnorePointer(
                          child: SizedBox.expand(
                            key: Key('tutorial-spotlight'),
                          ),
                        ),
                      ),
                    if (_ready)
                      Positioned.fill(
                        child: AnimatedSwitcher(
                          duration: _motion
                              ? const Duration(milliseconds: 200)
                              : Duration.zero,
                          child: KeyedSubtree(
                            key: ValueKey(_index),
                            child: _placeTooltip(context, size, hole),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeTooltip(BuildContext context, Size size, RRect? hole) {
    final padding = MediaQuery.paddingOf(context);
    final width = math.min(size.width - _edge * 2, 340.0);
    final card = _TooltipCard(
      key: const Key('tutorial-tooltip'),
      color: _tooltip,
      step: _step,
      index: _index,
      total: widget.steps.length,
      onNext: _next,
      onBack: _index == 0 ? null : _back,
      onSkip: () => _close(SkinCoachMarkResult.skipped),
    );

    final top = padding.top + _edge;
    final bottom = size.height - padding.bottom - _edge;
    final rect = hole?.outerRect;
    final spaceAbove = rect == null ? 0.0 : rect.top - top - _arrow;
    final spaceBelow = rect == null ? 0.0 : bottom - rect.bottom - _arrow;

    // Target tidak ditemukan atau terlalu besar: tooltip di tengah/bawah
    // layar tanpa penunjuk.
    if (rect == null || math.max(spaceAbove, spaceBelow) < 150) {
      return Stack(
        children: [
          Positioned(
            left: (size.width - width) / 2,
            width: width,
            bottom: rect == null ? null : size.height - bottom,
            top: rect == null ? top : null,
            child: rect == null
                ? SizedBox(
                    height: bottom - top,
                    child: Center(child: card),
                  )
                : ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: bottom - top),
                    child: card,
                  ),
          ),
        ],
      );
    }

    final left = (rect.center.dx - width / 2)
        .clamp(_edge, math.max(_edge, size.width - _edge - width))
        .toDouble();
    final arrowX = (rect.center.dx - left).clamp(24.0, width - 24.0).toDouble();
    final below = spaceBelow >= spaceAbove;
    final arrow = CustomPaint(
      size: Size(width, _arrow),
      painter: _ArrowPainter(x: arrowX, up: below, color: _tooltip),
    );

    return Stack(
      children: [
        Positioned(
          left: left,
          width: width,
          top: below ? rect.bottom + 4 : null,
          bottom: below ? null : size.height - rect.top + 4,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (below ? spaceBelow : spaceAbove) - 4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (below) arrow,
                Flexible(child: card),
                if (!below) arrow,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TooltipCard extends StatelessWidget {
  const _TooltipCard({
    super.key,
    required this.color,
    required this.step,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
  });

  final Color color;
  final SkinCoachMarkStep step;
  final int index;
  final int total;
  final VoidCallback onNext;
  final VoidCallback? onBack;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final last = index == total - 1;
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Tutorial, langkah ${index + 1} dari $total',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(SkinTokens.radiusSm + 4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Hanya teks yang bisa digulir bila layar sempit/tulisan besar;
              // tombol selalu terlihat.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Langkah ${index + 1} dari $total',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: .3,
                                color: Color(0xFF9FD3BC),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _StepDots(index: index, total: total),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        step.title,
                        style: const TextStyle(
                          fontSize: 16.5,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        step.body,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: Color(0xFFD7E3DE),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (!last)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('tutorial-skip'),
                          onPressed: onSkip,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFB9C9C2),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: const Text('Lewati'),
                        ),
                      ),
                    ),
                  const Spacer(),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (onBack != null)
                        IconButton(
                          key: const Key('tutorial-back'),
                          onPressed: onBack,
                          tooltip: 'Kembali',
                          color: Colors.white,
                          icon: const Icon(Icons.arrow_back_rounded, size: 20),
                        ),
                      const SizedBox(width: 2),
                      _NextButton(last: last, onPressed: onNext),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tombol lanjut ringkas: kotak putih kecil berikon panah kanan (centang di
/// langkah terakhir). Area sentuh tetap 44 px agar mudah diketuk.
class _NextButton extends StatelessWidget {
  const _NextButton({required this.last, required this.onPressed});

  final bool last;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = last ? 'Selesai' : 'Lanjut';
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkResponse(
          key: const Key('tutorial-next'),
          onTap: onPressed,
          radius: 22,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SizedBox.square(
                  dimension: 30,
                  child: Icon(
                    last ? Icons.check_rounded : Icons.arrow_forward_rounded,
                    size: 19,
                    color: const Color(0xFF17211E),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.index, required this.total});

  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < total; i++)
            AnimatedContainer(
              duration: SkinTokens.fast,
              margin: const EdgeInsets.only(left: 4),
              width: i == index ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index
                    ? Colors.white
                    : Colors.white.withValues(alpha: .3),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

class _RRectTween extends Tween<RRect?> {
  _RRectTween({super.end});

  @override
  RRect? lerp(double t) => RRect.lerp(begin, end, t);
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({required this.hole, required this.color});

  final RRect? hole;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final hole = this.hole;
    if (hole == null) {
      canvas.drawRect(screen, Paint()..color = color);
      return;
    }
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(screen)
        ..addRRect(hole),
      Paint()..color = color,
    );
    canvas.drawRRect(
      hole.inflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = Colors.white.withValues(alpha: .16),
    );
    canvas.drawRRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .95),
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.color != color;
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({required this.x, required this.up, required this.color});

  final double x;
  final bool up;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final path = up
        ? (Path()
          ..moveTo(x - h, h)
          ..lineTo(x, 0)
          ..lineTo(x + h, h))
        : (Path()
          ..moveTo(x - h, 0)
          ..lineTo(x, h)
          ..lineTo(x + h, 0));
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.x != x || old.up != up || old.color != color;
}
