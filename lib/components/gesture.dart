part of 'components.dart';

class MouseBackDetector extends StatelessWidget {
  const MouseBackDetector({
    super.key,
    required this.onTapDown,
    required this.child,
  });

  final Widget child;

  final void Function() onTapDown;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (event.buttons == kBackMouseButton) {
          onTapDown();
        }
      },
      behavior: HitTestBehavior.translucent,
      child: child,
    );
  }
}

class AnimatedTapRegion extends StatefulWidget {
  const AnimatedTapRegion({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius = 0,
  });

  final Widget child;

  final void Function() onTap;

  final double borderRadius;

  @override
  State<AnimatedTapRegion> createState() => _AnimatedTapRegionState();
}

class _AnimatedTapRegionState extends State<AnimatedTapRegion> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        setState(() {
          isHovered = true;
        });
      },
      onExit: (_) {
        setState(() {
          isHovered = false;
        });
      },
      child: GestureDetector(
        onTap: AppHaptics.withTap(widget.onTap),
        child: AnimatedPhysicalModel(
          duration: _fastAnimationDuration,
          elevation: isHovered ? 3 : 1,
          color: context.colorScheme.surface,
          shadowColor: context.colorScheme.shadow,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gives even a very short tap a full press and release without delaying the
/// child's tap handler or claiming the surrounding scrollable's gesture.
class PressFeedback extends StatefulWidget {
  const PressFeedback({
    super.key,
    required this.child,
    this.scale = .966,
    this.transform,
  });

  final Widget child;
  final double scale;

  /// Replaces the default scale. The release can spring slightly below zero.
  final Widget Function(Offset origin, double press, Widget child)? transform;

  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback>
    with SingleTickerProviderStateMixin {
  static final _releaseSpring = SpringSimulation(
    Springs.expressiveFastSpatial,
    1,
    0,
    0,
  );
  late final AnimationController _motion;
  int? _pointer;
  Offset _origin = Offset.zero;
  Offset _localOrigin = Offset.zero;

  @override
  void initState() {
    super.initState();
    // Reduced motion can skip the animated builder for the entire lifetime.
    // Create the ticker here so dispose never has to look up TickerMode.
    _motion =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 95),
          reverseDuration: const Duration(milliseconds: 240),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && _pointer == null) {
            _motion.reverse();
          }
        });
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (_motion.isCompleted) _motion.reverse();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.transform?.call(Offset.zero, 0, widget.child) ??
          widget.child;
    }
    return Listener(
      onPointerDown: (event) {
        if (_pointer != null || event.buttons != kPrimaryButton) return;
        _pointer = event.pointer;
        _origin = event.position;
        _localOrigin = event.localPosition;
        _motion.forward();
      },
      onPointerMove: (event) {
        if ((event.position - _origin).distance > kTouchSlop) _release(event);
      },
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedBuilder(
        animation: _motion,
        child: widget.child,
        builder: (context, child) {
          final press =
              _motion.isAnimating && _motion.status == AnimationStatus.reverse
              ? _releaseSpring.x(
                  (1 - _motion.value) *
                      _motion.reverseDuration!.inMicroseconds /
                      Duration.microsecondsPerSecond,
                )
              : Curves.easeOutCubic.transform(_motion.value);
          return widget.transform?.call(_localOrigin, press, child!) ??
              Transform.scale(
                scale: 1 - (1 - widget.scale) * press,
                child: child,
              );
        },
      ),
    );
  }
}
