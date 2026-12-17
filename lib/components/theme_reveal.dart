import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

/// Reveal a newly applied theme under the previous frame of the current page.
/// Keeping the boundary within the route leaves popup menus free to dismiss.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  Offset? _tap;
  ColorScheme? _colors;
  _RevealPainter? _reveal;

  @override
  void initState() {
    super.initState();
    _progress =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 440),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) setState(_clear);
        });
    WidgetsBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  // The mode menu is on a separate route. Keep the release position only
  // through this frame so keyboard actions never reuse a previous tap.
  void _onPointer(PointerEvent event) {
    if (event is! PointerUpEvent) return;
    _tap = event.position;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tap = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final previous = _colors;
    final colors = Theme.of(context).colorScheme;
    _colors = colors;
    final disabled = MediaQuery.disableAnimationsOf(context);
    final size = MediaQuery.sizeOf(context);
    if (disabled ||
        !TickerMode.valuesOf(context).enabled ||
        (_reveal != null && _reveal!.viewport != size)) {
      _progress.stop();
      _clear();
      return;
    }
    if (previous == null || colors == previous) return;

    final box = context.findRenderObject() as _PageLayer;
    final frame = box.capture(View.of(context).devicePixelRatio);
    _clear();
    if (frame == null) return;
    final next = _RevealPainter(
      frame,
      size,
      _tap == null ? box.size.center(Offset.zero) : box.globalToLocal(_tap!),
      colors.primary,
      _progress,
    );
    _reveal = next;
    _progress.reset();
    // Building a new palette can take longer than one vsync. Start the clock
    // after that frame so the first visible circle stays close to the tap.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reveal == next) _progress.forward();
    });
  }

  void _clear() {
    _reveal?.frame.dispose();
    _reveal = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _progress.dispose();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PageBoundary(
    child: CustomPaint(
      foregroundPainter: _reveal,
      child: RepaintBoundary(child: widget.child),
    ),
  );
}

class _PageBoundary extends RepaintBoundary {
  const _PageBoundary({required super.child});

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _PageLayer();
}

class _PageLayer extends RenderRepaintBoundary {
  ui.Image? capture(double ratio) {
    // Take the last painted layer, even when a second tap interrupted an
    // animation and its next frame is already marked dirty.
    final painted = layer;
    if (painted is! OffsetLayer ||
        !hasSize ||
        size.isEmpty ||
        !painted.supportsRasterization()) {
      return null;
    }
    // Bound transient texture memory on large high-density displays.
    final limit = math.sqrt(5000000 / (size.width * size.height));
    return painted.toImageSync(
      Offset.zero & size,
      pixelRatio: math.min(ratio, limit),
    );
  }
}

class _RevealPainter extends CustomPainter {
  _RevealPainter(
    this.frame,
    this.viewport,
    this.origin,
    this.accent,
    this.progress,
  ) : super(repaint: progress);

  final ui.Image frame;
  final Size viewport;
  final Offset origin;
  final Color accent;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final t = const Cubic(.23, .21, .28, 1).transform(progress.value);
    if (t >= 1) return;
    final bounds = Offset.zero & size;
    final farthest = Offset(
      math.max(origin.dx, size.width - origin.dx),
      math.max(origin.dy, size.height - origin.dy),
    ).distance;
    final radius = farthest * t;
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));
    canvas.save();
    canvas.clipPath(outside);
    canvas.drawImageRect(
      frame,
      Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
      bounds,
      Paint(),
    );
    canvas.restore();

    // A light tint along the inside edge keeps similar dark surfaces legible.
    if (radius > 0) {
      final start = math.max(0.0, 1 - 48 / radius);
      final edge = ui.Gradient.radial(
        origin,
        radius,
        [accent.withAlpha(0), accent.withValues(alpha: .14 * (1 - t * t))],
        [start, 1],
      );
      canvas.save();
      canvas.clipRect(bounds);
      canvas.drawCircle(origin, radius, Paint()..shader = edge);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RevealPainter oldDelegate) => oldDelegate != this;
}
