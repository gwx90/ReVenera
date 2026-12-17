part of 'components.dart';

class ReadingProgressWave extends StatelessWidget {
  const ReadingProgressWave({super.key, required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => Semantics(
    value: '${(100 * value).round()}%',
    child: CustomPaint(
      size: const Size.fromHeight(10),
      painter: _ReadingWave(
        value,
        context.colorScheme.primary,
        Directionality.of(context) == TextDirection.rtl,
      ),
    ),
  );
}

/// The wave ends at the saved page. Fit whole half-waves so the last
/// stroke meets the center line even when there are only a few pixels left.
class _ReadingWave extends CustomPainter {
  const _ReadingWave(this.value, this.color, this.rtl);

  final double value;
  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 4) return;
    canvas.save();
    canvas.translate(rtl ? size.width - 2 : 2, size.height / 2);
    if (rtl) canvas.scale(-1, 1);
    final length = size.width - 4;
    final end = length * value;
    final count = (end / 11).round().clamp(1, 48);
    final step = end / count;
    final amplitude = (step * .5).clamp(0.0, 5.0);
    final wave = Path()..moveTo(0, 0);
    for (int i = 0; i < count; i++) {
      wave.quadraticBezierTo(
        step * (i + .5),
        i.isEven ? -amplitude : amplitude,
        step * (i + 1),
        0,
      );
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(wave, paint);
    if (length - end > 8) {
      paint.color = color.withValues(alpha: .22);
      canvas.drawLine(Offset(end + 8, 0), Offset(length, 0), paint);
      canvas.drawCircle(
        Offset(length, 0),
        2,
        paint
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReadingWave old) =>
      value != old.value || color != old.color || rtl != old.rtl;
}

/// Keep pull gestures and indeterminate loading on the same Material shape.
/// A fixed position stops the motion when the system requests reduced motion.
class ExpressiveLoadingIndicator extends StatelessWidget {
  const ExpressiveLoadingIndicator({
    super.key,
    this.size = 40,
    this.color,
    this.pullProgress,
  });

  final double size;
  final Color? color;
  final double? pullProgress;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: LoadingIndicator(
          value: reduced ? 0 : pullProgress,
          color: color,
          semanticsLabel: 'Loading'.tl,
          constraints: BoxConstraints.tightFor(width: size, height: size),
        ),
      ),
    );
  }
}

/// Flutter handles arming and cancellation. Reserve room for the shape while
/// refreshing without changing scroll extents or rebuilding the list.
class ExpressiveRefreshIndicator extends StatefulWidget {
  const ExpressiveRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
    this.indicatorKey,
  });
  final Widget child;
  final RefreshCallback onRefresh;
  final GlobalKey<RefreshIndicatorState>? indicatorKey;

  @override
  State<ExpressiveRefreshIndicator> createState() =>
      _ExpressiveRefreshIndicatorState();
}

class _ExpressiveRefreshIndicatorState extends State<ExpressiveRefreshIndicator>
    with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  final _bounce = ValueNotifier<double>(0);
  late final _placement = Listenable.merge([_reveal, _bounce]);
  bool _pulling = false;
  double _distance = 0;

  void _status(RefreshIndicatorStatus? status) {
    switch (status) {
      case RefreshIndicatorStatus.drag:
        _distance = 0;
        _pulling = true;
        _reveal.value = 0;
      case RefreshIndicatorStatus.armed:
        _reveal.value = 1;
      case RefreshIndicatorStatus.snap:
      case RefreshIndicatorStatus.refresh:
        setState(() => _pulling = false);
        _reveal.forward();
      case RefreshIndicatorStatus.canceled:
      case RefreshIndicatorStatus.done:
        _reveal.reverse();
      case null:
        break;
    }
  }

  bool _scroll(ScrollNotification event) {
    final metrics = event.metrics;
    if (event.depth != 0 || metrics.axisDirection != AxisDirection.down) {
      return false;
    }
    // BouncingScrollPhysics already opens a gap until the list springs back.
    _bounce.value = math.max(0.0, metrics.minScrollExtent - metrics.pixels);
    if (!_pulling) return false;
    final delta = switch (event) {
      OverscrollNotification() => event.overscroll,
      ScrollUpdateNotification() => event.scrollDelta ?? 0.0,
      _ => 0.0,
    };
    if (delta != 0) {
      _distance = math.max(0, _distance - delta);
      _reveal.value =
          _distance / math.max(1, event.metrics.viewportDimension / 6);
    }
    return false;
  }

  @override
  void dispose() {
    _bounce.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        ClipRect(
          child: AnimatedBuilder(
            animation: _placement,
            builder: (context, child) {
              final value = reduced && _reveal.value > 0 ? 1.0 : _reveal.value;
              final gap = math.max(0.0, 56 * value - _bounce.value);
              return Transform.translate(offset: Offset(0, gap), child: child);
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: _scroll,
              child: RefreshIndicator.noSpinner(
                key: widget.indicatorKey,
                onRefresh: widget.onRefresh,
                onStatusChange: _status,
                child: widget.child,
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _reveal,
              builder: (context, _) {
                final value = _reveal.value;
                if (value == 0) return const SizedBox.shrink();
                return Center(
                  child: Transform.translate(
                    offset: Offset(0, reduced ? 0 : (value - 1) * 44),
                    child: Transform.scale(
                      scale: reduced ? 1 : value,
                      child: ExpressiveLoadingIndicator(
                        pullProgress: _pulling ? value : null,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Fall back to the waiting shape only until the image size is known.
class ImageLoadProgress extends StatelessWidget {
  const ImageLoadProgress(this.event, {super.key, this.size = 28});
  final ImageChunkEvent? event;
  final double size;

  @override
  Widget build(BuildContext context) {
    final total = event?.expectedTotalBytes;
    if (total == null || total <= 0) {
      return ExpressiveLoadingIndicator(size: size);
    }
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: 3,
        backgroundColor: context.colorScheme.surfaceContainerHigh,
        value: (event!.cumulativeBytesLoaded / total).clamp(0.0, 1.0),
      ),
    );
  }
}

class ExpressiveRefreshButton extends StatefulWidget {
  const ExpressiveRefreshButton({
    super.key,
    required this.onPressed,
    this.tooltip,
    this.floating = false,
  });
  final VoidCallback onPressed;
  final String? tooltip;
  final bool floating;

  @override
  State<ExpressiveRefreshButton> createState() =>
      _ExpressiveRefreshButtonState();
}

class _ExpressiveRefreshButtonState extends State<ExpressiveRefreshButton> {
  double _turns = 0;

  void _press() {
    if (!MediaQuery.disableAnimationsOf(context)) setState(() => _turns++);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.tooltip ?? 'Refresh'.tl;
    final icon = AnimatedRotation(
      turns: _turns,
      curve: Curves.easeOutBack,
      duration: const Duration(milliseconds: 480),
      child: const Icon(Icons.refresh_rounded),
    );
    return widget.floating
        ? FloatingActionButton(tooltip: label, onPressed: _press, child: icon)
        : IconButton(tooltip: label, onPressed: _press, icon: icon);
  }
}
