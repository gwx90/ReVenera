part of 'components.dart';

/// Coordinate exits for visible rows, grid cells and thumbnails. A comic can
/// be visible twice on the updates page. Only commit the data change once.
class RemovalController extends ChangeNotifier {
  // Keep deadlines ordered, even if accessibility changes while a page is open.
  final window =
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .accessibleNavigation
      ? const Duration(seconds: 30)
      : const Duration(seconds: 15);
  final _stack = <({UndoAction action, Duration deadline})>[];
  final _clock = GestureBinding.instance.samplingClock.stopwatch()..start();
  Timer? _timer;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    // Leaving a page should neither delete files early nor retain UI timers.
    for (final entry in _stack) {
      final cleanup = entry.action.expire;
      if (cleanup != null) {
        Timer(entry.deadline - _clock.elapsed, () => _cleanup(cleanup));
      }
    }
    _stack.clear();
    super.dispose();
  }

  static void _cleanup(VoidCallback cleanup) {
    try {
      cleanup();
    } catch (error, stack) {
      Log.error('Removal cleanup', error, stack);
    }
  }

  void remember(Iterable<UndoAction> actions) {
    final deadline = _clock.elapsed + window;
    for (final action in actions) {
      _stack.add((action: action, deadline: deadline));
    }
    _refresh();
  }

  void _expire() {
    final now = _clock.elapsed;
    var expired = 0;
    while (expired < _stack.length && _stack[expired].deadline <= now) {
      final cleanup = _stack[expired++].action.expire;
      if (cleanup != null) _cleanup(cleanup);
    }
    if (expired > 0) _stack.removeRange(0, expired);
  }

  int get secondsLeft => _stack.isEmpty
      ? 0
      : ((_stack.last.deadline - _clock.elapsed).inMicroseconds /
                Duration.microsecondsPerSecond)
            .ceil()
            .clamp(1, window.inSeconds);

  void _refresh() {
    _timer?.cancel();
    _expire();
    if (_stack.isNotEmpty) {
      final now = _clock.elapsed;
      final nextTick =
          _stack.last.deadline - Duration(seconds: secondsLeft - 1);
      final next = _stack.first.deadline < nextTick
          ? _stack.first.deadline
          : nextTick;
      _timer = Timer(next - now, _refresh);
    }
    notifyListeners();
  }

  void undo() {
    _expire();
    if (_stack.isNotEmpty) _stack.removeLast().action.restore();
    _refresh();
  }

  Widget get bottomGap => SliverToBoxAdapter(
    child: ListenableBuilder(
      listenable: this,
      builder: (_, _) => SizedBox(height: _stack.isEmpty ? 0 : 84),
    ),
  );

  final _visible = <_RemovableItemState>{};
  final _pending = <Object>{};

  Future<void> remove(Iterable<Object> items, VoidCallback commit) async {
    final targets = items.toSet();
    if (targets.isEmpty || targets.any(_pending.contains)) return;
    _pending.addAll(targets);
    final cells = _visible
        .where((cell) => targets.contains(cell.widget.item))
        .toList();
    try {
      await Future.wait(cells.map((cell) => cell.animateOut()));
      if (!_disposed) commit();
    } finally {
      _pending.removeAll(targets);
      // Also restore the cell if a storage operation failed.
      for (final cell in cells) {
        if (cell.mounted) cell.exit.reset();
      }
    }
  }
}

class RemovableItem extends StatefulWidget {
  const RemovableItem({
    super.key,
    required this.controller,
    required this.item,
    required this.child,
    this.onRemove,
    this.collapse,
  });

  final RemovalController controller;
  final Object item;
  final Widget child;
  final Future<void> Function()? onRemove;
  final Axis? collapse;

  @override
  State<RemovableItem> createState() => _RemovableItemState();
}

class _RemovableItemState extends State<RemovableItem>
    with SingleTickerProviderStateMixin {
  static const _threshold = .4;
  final _progress = ValueNotifier<double>(0);
  bool _ticked = false;

  void _onSwipe(DismissUpdateDetails details) {
    _progress.value = details.progress;
    if (details.progress == 0) _ticked = false;
    if (details.reached && !_ticked) {
      _ticked = true;
      AppHaptics.select();
    }
  }

  late final exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 210),
  );

  @override
  void initState() {
    super.initState();
    widget.controller._visible.add(this);
  }

  @override
  void didUpdateWidget(RemovableItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller._visible.remove(this);
      widget.controller._visible.add(this);
    }
  }

  @override
  void dispose() {
    widget.controller._visible.remove(this);
    _progress.dispose();
    exit.dispose();
    super.dispose();
  }

  Future<void> animateOut() async {
    if (MediaQuery.disableAnimationsOf(context)) return;
    try {
      await exit.forward().orCancel;
    } on TickerCanceled {
      // The item scrolled out of the viewport during the exit.
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body = widget.child;
    final remove = widget.onRemove;
    if (remove != null) {
      final colors = context.colorScheme;
      Widget background(AlignmentDirectional side) =>
          ValueListenableBuilder<double>(
            valueListenable: _progress,
            builder: (context, progress, _) {
              if (progress == 0) return const SizedBox.shrink();
              final fraction = (progress / _threshold).clamp(0.0, 1.0);
              final size = 12 + 14 * fraction + 4 * progress;
              return FractionallySizedBox(
                alignment: side,
                widthFactor: progress,
                child: Container(
                  margin: const EdgeInsets.all(4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: EdgeInsets.all(size * .28),
                      decoration: BoxDecoration(
                        color: colors.error,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: size,
                        color: colors.onError,
                      ),
                    ),
                  ),
                ),
              );
            },
          );

      body = Semantics(
        onDismiss: remove,
        child: ClipRect(
          child: Dismissible(
            key: ValueKey(widget.item),
            direction: DismissDirection.horizontal,
            dismissThresholds: const {
              DismissDirection.startToEnd: _threshold,
              DismissDirection.endToStart: _threshold,
            },
            onUpdate: _onSwipe,
            resizeDuration: null,
            movementDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            background: background(AlignmentDirectional.centerStart),
            secondaryBackground: background(AlignmentDirectional.centerEnd),
            confirmDismiss: (_) async {
              await remove();
              // The owner removes the record after confirmation and animates
              // any other copies. A surviving item must always slide back.
              return false;
            },
            child: body,
          ),
        ),
      );
    }
    final remaining = ReverseAnimation(
      exit.drive(CurveTween(curve: Curves.easeInOutCubic)),
    );
    body = FadeTransition(
      opacity: remaining,
      child: ScaleTransition(
        scale: remaining.drive(Tween(begin: .76, end: 1.0)),
        child: body,
      ),
    );
    if (widget.collapse case final axis?) {
      body = SizeTransition(axis: axis, sizeFactor: remaining, child: body);
    }
    return AnimatedBuilder(
      animation: exit,
      builder: (_, child) =>
          IgnorePointer(ignoring: exit.value != 0, child: child),
      child: body,
    );
  }
}

Future<bool> confirmRemoval(BuildContext context, String details) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      final colors = context.colorScheme;
      return AlertDialog(
        icon: Icon(Icons.delete_outline_rounded, color: colors.error),
        title: Text('Remove'.tl),
        content: Text(details),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'.tl),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text('Remove'.tl),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Preserve each surviving cell's position when a removal changes its index.
/// Use the grid's geometry, so a move across rows also works in RTL layouts.
class _ReflowGrid extends StatelessWidget {
  const _ReflowGrid({
    required this.gridDelegate,
    required this.keys,
    required this.itemBuilder,
  });

  final SliverGridDelegate gridDelegate;
  final List<Key> keys;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final indices = {for (var i = 0; i < keys.length; i++) keys[i]: i};
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Scrolling changes the sliver constraints every frame, but not the
    // column geometry. Reuse the delegate and its lazily built children.
    (double, AxisDirection)? dimensions;
    Widget? grid;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final next = (
          constraints.crossAxisExtent,
          constraints.crossAxisDirection,
        );
        if (dimensions == next) return grid!;
        dimensions = next;
        final layout = gridDelegate.getLayout(constraints);
        return grid = SliverGrid(
          gridDelegate: gridDelegate,
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final cell = layout.getGeometryForChildIndex(index);
              final destination = Offset(
                cell.crossAxisOffset,
                cell.scrollOffset,
              );
              return TweenAnimationBuilder<Offset>(
                key: keys[index],
                tween: Tween(end: destination),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 320),
                curve: Curves.easeInOutCubicEmphasized,
                builder: (_, position, child) => Transform.translate(
                  offset: position - destination,
                  child: child,
                ),
                child: itemBuilder(context, index),
              );
            },
            childCount: keys.length,
            findChildIndexCallback: (key) => indices[key],
          ),
        );
      },
    );
  }
}

class RemovalUndoButton extends StatelessWidget {
  const RemovalUndoButton(this.controller, {super.key});

  final RemovalController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final remaining = controller.secondsLeft;
        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 185),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: remaining == 0
              ? const SizedBox.shrink()
              : _button(context, remaining),
        );
      },
    );
  }

  Widget _button(BuildContext context, int remaining) {
    final colors = context.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return FloatingActionButton.extended(
      heroTag: null,
      tooltip: 'Undo'.tl,
      extendedPadding: const EdgeInsetsDirectional.only(start: 14, end: 12),
      extendedIconLabelSpacing: 8,
      onPressed: controller.undo,
      icon: Badge.count(
        count: controller._stack.length,
        isLabelVisible: controller._stack.length > 1,
        child: const Icon(Icons.undo_rounded),
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 92, maxHeight: 36),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text('Undo'.tl)),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            label: '@n seconds left'.tlParams({'n': remaining}),
            excludeSemantics: true,
            child: SizedBox.square(
              dimension: 30,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(
                        end: remaining / controller.window.inSeconds,
                      ),
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 360),
                      curve: Curves.easeOutCubic,
                      builder: (_, value, _) => CircularProgressIndicator(
                        value: value,
                        color: colors.onPrimaryContainer,
                        backgroundColor: colors.onPrimaryContainer.withValues(
                          alpha: .16,
                        ),
                        strokeCap: StrokeCap.round,
                        strokeWidth: 3,
                      ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$remaining',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
