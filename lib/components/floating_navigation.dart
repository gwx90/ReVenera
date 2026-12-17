part of 'components.dart';

/// Search is a separate action. Only the pill participates in tab dragging.
class FloatingNavigation extends StatefulWidget {
  const FloatingNavigation({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.searchAction,
    this.input,
  });

  final List<PaneItemEntry> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final PaneActionEntry? searchAction;
  final FloatingSearchField? input;

  static const height = 64.0;
  static const _inset = 4.0;
  static const _indicatorHeight = height - 2 * _inset;
  static const margin = 12.0;

  static bool enabled(BuildContext context) =>
      MediaQuery.sizeOf(context).width <= changePoint &&
      appdata.settings['floatingBar'] == true;

  static bool searchEnabled(BuildContext context) =>
      enabled(context) && appdata.settings['floatingBarSearch'] == true;

  @override
  State<FloatingNavigation> createState() => _FloatingNavigationState();
}

/// Result lists are replaced as queries change. Keep the editor outside them
/// so it retains its focus, selection and position, even on load errors.
class FloatingSearchResults extends StatefulWidget {
  const FloatingSearchResults({
    super.key,
    required this.controller,
    required this.child,
    this.onChanged,
    this.action,
  });

  final SearchBarController controller;
  final Widget child;
  final VoidCallback? onChanged;
  final Widget? action;

  // The editor is already open. Switch lists without sliding a second bar
  // across the first, and keep the usual route if search is at the top.
  static Future<void> open(BuildContext context, Widget page) async {
    if (ModalRoute.isCurrentOf(context) == false) return;
    if (!FloatingNavigation.searchEnabled(context)) {
      await context.to(() => page);
      return;
    }
    await Navigator.of(context).push(
      _FloatingSearchRoute(
        page,
        reduced: MediaQuery.disableAnimationsOf(context),
        results: true,
      ),
    );
  }

  @override
  State<FloatingSearchResults> createState() => _FloatingSearchResultsState();
}

class _FloatingSearchResultsState extends State<FloatingSearchResults> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: Material(
                color: Colors.transparent,
                clipBehavior: Clip.hardEdge,
                child: widget.child,
              ),
            ),
          ),
          _FloatingBar(
            progress: kAlwaysCompleteAnimation,
            input: FloatingSearchField(
              controller: widget.controller,
              focusNode: _focus,
              enabled: true,
              action: widget.action,
              onChanged: widget.onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingBar extends StatelessWidget {
  const _FloatingBar({
    required this.progress,
    this.tabs,
    this.tabCount = 0,
    this.input,
    this.search,
  });

  final Animation<double> progress;
  final Widget? tabs;
  final int tabCount;
  final FloatingSearchField? input;
  final PaneActionEntry? search;

  @override
  Widget build(BuildContext context) {
    final showSearch = search != null || input != null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 312 ? 8 : 12,
          vertical: FloatingNavigation.margin,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: showSearch ? 480 : 416),
            child: LayoutBuilder(
              builder: (context, box) {
                // Align the search shape with the colored tab, including the
                // outer inset. Preserve a 48 dp target on compact screens.
                const inset = FloatingNavigation._inset;
                const spacing = 8.0;
                final size =
                    (box.maxWidth - tabCount * 48 - 3 * inset - spacing).clamp(
                      48.0,
                      FloatingNavigation._indicatorHeight,
                    );
                final gap = showSearch ? size + spacing + inset : 0.0;
                return AnimatedBuilder(
                  animation: progress,
                  child: tabs,
                  builder: (context, tabs) {
                    final t = const Cubic(
                      .3,
                      0,
                      .2,
                      1,
                    ).transform(progress.value);
                    // Fade through so the back arrow never overlaps the tab labels.
                    final labels = (1 - t / .42).clamp(0.0, 1.0);
                    final field = ((t - .42) / .58).clamp(0.0, 1.0);
                    final colors = context.colorScheme;
                    return SizedBox(
                      height: FloatingNavigation.height,
                      child: Stack(
                        alignment: AlignmentDirectional.centerEnd,
                        clipBehavior: Clip.none,
                        children: [
                          PositionedDirectional(
                            start: 0,
                            end: gap * (1 - t),
                            top: 0,
                            bottom: 0,
                            child: _surface(
                              colors: colors,
                              tabWidth: box.maxWidth - gap,
                              tabs: tabs,
                              labels: labels,
                              field: field,
                            ),
                          ),
                          if (showSearch)
                            PositionedDirectional(
                              end: ui.lerpDouble(inset, 8, t)!,
                              child: _searchButton(size + (48 - size) * t, t),
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _surface({
    required ColorScheme colors,
    required double tabWidth,
    required Widget? tabs,
    required double labels,
    required double field,
  }) {
    return Material(
      key: const Key('floating-bar-surface'),
      elevation: 3,
      shadowColor: colors.shadow.withValues(alpha: .36),
      color: colors.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Keep all four tab centers fixed as the surface grows.
          if (tabs != null && labels > 0)
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: tabWidth,
              child: IgnorePointer(
                ignoring: input != null,
                child: Opacity(
                  opacity: labels,
                  child: Transform.scale(
                    scale: .88 + .12 * labels,
                    child: tabs,
                  ),
                ),
              ),
            ),
          if (input != null)
            PositionedDirectional(
              key: const Key('floating-input-layer'),
              start: 6,
              top: 0,
              bottom: 0,
              end: 58,
              child: Opacity(
                opacity: field,
                child: Transform.translate(
                  offset: Offset(0, 8 * (1 - field)),
                  child: input,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _searchButton(double size, double t) {
    return SizedBox.square(
      dimension: size,
      child: PressFeedback(
        scale: .94,
        child: IconButton.filled(
          tooltip: search?.label ?? 'Search'.tl,
          onPressed: AppHaptics.withTap(
            input == null
                ? search?.onTap
                : input!.enabled
                ? input!.submit
                : null,
          ),
          icon: Icon(search?.icon ?? Icons.search_rounded, size: 26 - t),
          style: ButtonStyle(
            // Drive the shape from the route, including predictive back.
            animationDuration: Duration.zero,
            shape: WidgetStatePropertyAll(
              OutlinedBorder.lerp(_searchBloom, const CircleBorder(), t),
            ),
            splashFactory: NoSplash.splashFactory,
            enableFeedback: false,
            overlayColor: const WidgetStateProperty.fromMap({
              WidgetState.pressed: Colors.transparent,
            }),
            elevation: WidgetStatePropertyAll(3 * (1 - t)),
          ),
        ),
      ),
    );
  }
}

class _FloatingNavigationState extends State<FloatingNavigation> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    return _FloatingBar(
      tabs: _tabs(context),
      tabCount: widget.items.length,
      input: widget.input,
      search: widget.searchAction,
      progress: widget.input == null
          ? kAlwaysDismissedAnimation
          : ModalRoute.of(context)!.animation!,
    );
  }

  Widget _tabs(BuildContext context) {
    final colors = context.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final large = MediaQuery.textScalerOf(context).scale(12) > 14;
    final count = widget.items.length;
    final position = _drag ?? widget.selectedIndex.toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: FloatingNavigation._inset,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth / count;
          void track(Offset local) {
            final x = rtl ? box.maxWidth - local.dx : local.dx;
            setState(() => _drag = (x / width - .5).clamp(0.0, count - 1.0));
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => track(d.localPosition),
            onHorizontalDragUpdate: (d) => track(d.localPosition),
            onHorizontalDragCancel: () => setState(() => _drag = null),
            onHorizontalDragEnd: (_) {
              final index = _drag?.round();
              setState(() => _drag = null);
              if (index != null) {
                if (index != widget.selectedIndex) AppHaptics.select();
                widget.onSelected(index);
              }
            },
            child: TweenAnimationBuilder<Rect>(
              tween: _TabBounds(position),
              duration: reduced || _drag != null
                  ? Duration.zero
                  : _TabSpring.duration,
              builder: (context, bounds, _) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    PositionedDirectional(
                      start: bounds.left * width,
                      width: bounds.width * width,
                      top: FloatingNavigation._inset,
                      bottom: FloatingNavigation._inset,
                      child: DecoratedBox(
                        key: const Key('floating-tab-indicator'),
                        decoration: ShapeDecoration(
                          color: colors.primary,
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (final (i, item) in widget.items.indexed)
                          Expanded(
                            child: _tab(
                              context,
                              i,
                              item,
                              (bounds.center.dx - i - .5).abs() < .5,
                              large,
                              reduced,
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    int index,
    PaneItemEntry item,
    bool active,
    bool large,
    bool reduced,
  ) {
    final colors = context.colorScheme;
    final foreground = active ? colors.onPrimary : colors.onSurfaceVariant;
    return Semantics(
      selected: index == widget.selectedIndex,
      button: true,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        customBorder: const StadiumBorder(),
        onTap: () {
          AppHaptics.select();
          widget.onSelected(index);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: large ? 26 : 32,
              child: Center(
                child: AnimatedScale(
                  scale: active ? 1.1 : 1,
                  duration: reduced ? Duration.zero : _TabSpring.duration,
                  curve: const _TabSpring(),
                  child: Icon(
                    active ? item.activeIcon : item.icon,
                    size: large ? 21 : 23,
                    color: foreground,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: large ? 24 : 16,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(
                    color: foreground,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                  child: Text(item.label, maxLines: 1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Logical tab units keep the leading edge ahead in either text direction.
// TweenAnimationBuilder also resumes from the current bounds on reversal.
class _TabBounds extends Tween<Rect> {
  _TabBounds(double position) : super(end: Rect.fromLTWH(position, 0, 1, 1));

  @override
  Rect lerp(double t) {
    final from = begin!;
    final to = end!;
    final travel = to.center.dx - from.center.dx;
    final center = from.center.dx + travel * Curves.easeOutCubic.transform(t);
    final stretch =
        travel.abs().clamp(0.0, 1.0) *
        .42 *
        (const _TabSpring().transform(t) - Curves.easeInOut.transform(t));
    final width = ui.lerpDouble(from.width, 1, t)! + stretch;
    // Let the leading edge arrive first, then pull the tail into place.
    return Rect.fromCenter(
      center: Offset(center - travel.sign * stretch * .42, .5),
      width: width,
      height: 1,
    );
  }
}

/// Use the same damped response for tap and drag selection.
class _TabSpring extends Curve {
  const _TabSpring();
  static const duration = Duration(milliseconds: 360);
  static final _simulation = SpringSimulation(
    Springs.expressiveFastSpatial,
    0,
    1,
    0,
  );

  @override
  double transformInternal(double t) =>
      _simulation.x(t * duration.inMilliseconds / 1000);
}

/// The bar animates with the route, including a canceled Android back gesture.
/// Keep the pane still and let the route handle focus, history and system back.
class _FloatingSearchRoute extends AppPageRoute<void> {
  _FloatingSearchRoute(
    Widget page, {
    required this.reduced,
    this.results = false,
  }) : super(builder: (_) => page, allowSnapshotting: false);

  final bool reduced;
  final bool results;

  bool get showsBar => !offstage && !animation!.isDismissed;

  @override
  Duration get transitionDuration =>
      reduced ? Duration.zero : Duration(milliseconds: results ? 220 : 400);

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => super.buildTransitions(
    context,
    kAlwaysCompleteAnimation,
    secondaryAnimation,
    results ? FadeTransition(opacity: animation, child: child) : child,
  );
}

/// The same controller contract as the pinned search bar, including tag edits.
class FloatingSearchField extends StatefulWidget {
  const FloatingSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    this.onChanged,
    this.action,
  });

  final SearchBarController controller;
  final FocusNode focusNode;
  final VoidCallback? onChanged;
  final Widget? action;
  final bool enabled;

  void submit() {
    if (!enabled) return;
    if (controller.text.trim().isEmpty) {
      focusNode.requestFocus();
    } else {
      focusNode.unfocus();
      controller.onSearch?.call(controller.text);
    }
  }

  @override
  State<FloatingSearchField> createState() => _FloatingSearchFieldState();
}

class _FloatingSearchFieldState extends State<FloatingSearchField>
    with _SearchBarMixin {
  late final TextEditingController _editing;

  @override
  void initState() {
    super.initState();
    _editing = TextEditingController(text: widget.controller.currentText);
    widget.controller._state = this;
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _editing.dispose();
    super.dispose();
  }

  @override
  void setText(String text) {
    _editing.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  String getText() => _editing.text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        BackButton(
          onPressed: () {
            widget.focusNode.unfocus();
            Navigator.of(context).maybePop();
          },
        ),
        const SizedBox(width: 4),
        Expanded(
          child: TextField(
            controller: _editing,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            textInputAction: TextInputAction.search,
            onChanged: (_) => widget.onChanged?.call(),
            onSubmitted: (_) => widget.submit(),
            decoration: InputDecoration(
              hintText: 'Search'.tl,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              filled: false,
              border: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _editing,
          builder: (context, value, _) =>
              value.text.isEmpty || ModalRoute.isCurrentOf(context) == false
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear'.tl,
                  icon: const Icon(Icons.clear_rounded),
                  onPressed: () {
                    _editing.clear();
                    widget.onChanged?.call();
                    widget.focusNode.requestFocus();
                  },
                ),
        ),
        if (widget.action != null) widget.action!,
      ],
    );
  }
}
