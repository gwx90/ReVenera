part of 'components.dart';

class Appbar extends StatefulWidget implements PreferredSizeWidget {
  const Appbar({
    required this.title,
    this.leading,
    this.actions,
    this.backgroundColor,
    this.style = AppbarStyle.blur,
    super.key,
  });

  final Widget title;

  final Widget? leading;

  final List<Widget>? actions;

  final Color? backgroundColor;

  final AppbarStyle style;

  @override
  State<Appbar> createState() => _AppbarState();

  @override
  Size get preferredSize => const Size.fromHeight(56);
}

class _AppbarState extends State<Appbar> {
  ScrollNotificationObserverState? _scrollNotificationObserver;
  bool _scrolledUnder = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollNotificationObserver?.removeListener(_handleScrollNotification);
    _scrollNotificationObserver = ScrollNotificationObserver.maybeOf(context);
    _scrollNotificationObserver?.addListener(_handleScrollNotification);
  }

  @override
  void dispose() {
    if (_scrollNotificationObserver != null) {
      _scrollNotificationObserver!.removeListener(_handleScrollNotification);
      _scrollNotificationObserver = null;
    }
    super.dispose();
  }

  void _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        defaultScrollNotificationPredicate(notification)) {
      final bool oldScrolledUnder = _scrolledUnder;
      final ScrollMetrics metrics = notification.metrics;
      switch (metrics.axisDirection) {
        case AxisDirection.up:
          // Scroll view is reversed
          _scrolledUnder = metrics.extentAfter > 0;
        case AxisDirection.down:
          _scrolledUnder = metrics.extentBefore > 0;
        case AxisDirection.right:
        case AxisDirection.left:
          // Scrolled under is only supported in the vertical axis, and should
          // not be altered based on horizontal notifications of the same
          // predicate since it could be a 2D scroller.
          break;
      }

      if (_scrolledUnder != oldScrolledUnder) {
        setState(() {
          // React to a change in MaterialState.scrolledUnder
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    var content = Container(
      decoration: BoxDecoration(
        color: widget.backgroundColor ??
            context.colorScheme.surface.toOpacity(0.86),
      ),
      height: _kAppBarHeight + context.padding.top,
      child: Row(
        children: [
          const SizedBox(width: 8),
          widget.leading ??
              Tooltip(
                message: "Back".tl,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
          const SizedBox(
            width: 16,
          ),
          Expanded(
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.titleLarge!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: widget.title,
            ),
          ),
          ...?widget.actions,
          const SizedBox(
            width: 8,
          )
        ],
      ).paddingTop(context.padding.top),
    );
    if (widget.style == AppbarStyle.shadow) {
      return Material(
        color: context.colorScheme.surface,
        elevation: _scrolledUnder ? 2 : 0,
        child: content,
      );
    } else {
      return BlurEffect(
        blur: _scrolledUnder ? 15 : 0,
        child: content,
      );
    }
  }
}

enum AppbarStyle {
  blur,
  shadow,
}

class SliverAppbar extends StatelessWidget {
  const SliverAppbar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.radius = 0,
    this.style = AppbarStyle.blur,
  });

  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double radius;

  final AppbarStyle style;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _MySliverAppBarDelegate(
        leading: leading,
        title: title,
        actions: actions,
        topPadding: MediaQuery.of(context).padding.top,
        radius: radius,
        style: style,
      ),
    );
  }
}

const _kAppBarHeight = 52.0;

class _MySliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double topPadding;

  final double radius;

  final AppbarStyle style;

  _MySliverAppBarDelegate({
    this.leading,
    required this.title,
    this.actions,
    required this.topPadding,
    this.radius = 0,
    this.style = AppbarStyle.blur,
  });

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    var body = Row(
      children: [
        const SizedBox(width: 8),
        leading ??
            (Navigator.of(context).canPop()
                ? Tooltip(
                    message: "Back".tl,
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  )
                : const SizedBox()),
        const SizedBox(
          width: 16,
        ),
        Expanded(
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.titleLarge!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: title,
          ),
        ),
        ...?actions,
        const SizedBox(
          width: 8,
        )
      ],
    ).paddingTop(topPadding);

    if (style == AppbarStyle.blur) {
      return SizedBox.expand(
        child: BlurEffect(
          blur: 15,
          child: Material(
            color: context.colorScheme.surface.toOpacity(0.86),
            elevation: 0,
            borderRadius: BorderRadius.circular(radius),
            child: body,
          ),
        ),
      );
    } else {
      return SizedBox.expand(
        child: Material(
          color: context.colorScheme.surface,
          elevation: shrinkOffset == 0 ? 0 : 2,
          borderRadius: BorderRadius.circular(radius),
          child: body,
        ),
      );
    }
  }

  @override
  double get maxExtent => _kAppBarHeight + topPadding;

  @override
  double get minExtent => _kAppBarHeight + topPadding;

  @override
  bool shouldRebuild(SliverPersistentHeaderDelegate oldDelegate) {
    return oldDelegate is! _MySliverAppBarDelegate ||
        leading != oldDelegate.leading ||
        title != oldDelegate.title ||
        actions != oldDelegate.actions ||
        topPadding != oldDelegate.topPadding ||
        radius != oldDelegate.radius ||
        style != oldDelegate.style;
  }
}

class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    this.controller,
    required this.tabs,
    this.actionButton,
    this.withUnderLine = true,
  });

  final TabController? controller;

  final List<Tab> tabs;

  final Widget? actionButton;

  final bool withUnderLine;

  @override
  State<AppTabBar> createState() => _AppTabBarState();
}

class _AppTabBarState extends State<AppTabBar> {
  TabController? _controller;
  final _scroll = ScrollController();
  final _keys = <GlobalKey>[];
  final _bounds = <Rect>[];
  int? _index;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(AppTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController();
  }

  void _syncController() {
    final next = widget.controller ?? DefaultTabController.of(context);
    final length = widget.tabs.length;
    if (_controller == next && length == _keys.length) return;
    _controller?.removeListener(_onTabChanged);
    if (_controller == null) {
      final saved = PageStorage.maybeOf(context)?.readState(context);
      if (saved is int && saved >= 0 && saved < length && saved < next.length) {
        next.index = saved;
      }
    }
    _controller = next;
    _index = next.index;
    next.addListener(_onTabChanged);
    if (_keys.length > length) _keys.removeRange(length, _keys.length);
    while (_keys.length < length) {
      _keys.add(GlobalKey());
    }
    _revealTab(animate: false);
  }

  void _onTabChanged() {
    final index = _controller!.index;
    if (_index == index) return;
    _index = index;
    PageStorage.maybeOf(context)?.writeState(context, index);
    _revealTab(animate: true);
  }

  void _revealTab({required bool animate}) {
    // Use the horizontal position only. A tab in a dialog or sliver must
    // never scroll its enclosing page when the controller changes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = _controller!.index;
      if (index >= _keys.length) return;
      final tab = _keys[index].currentContext?.findRenderObject();
      if (tab == null) return;
      _scroll.position.ensureVisible(
        tab,
        alignment: .5,
        duration: animate ? _choiceDuration(context) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTabChanged);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tabs.isEmpty) return const SizedBox.shrink();
    final colors = context.colorScheme;
    final label = Theme.of(context).textTheme.labelLarge!;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(label.fontSize!) *
        (label.height ?? 1.5);
    var height = kMinInteractiveDimension;
    for (final tab in widget.tabs) {
      final stacked =
          tab.icon != null && (tab.text != null || tab.child != null);
      final extra = stacked ? 24 + (tab.iconMargin?.vertical ?? 2.0) : 0.0;
      height = math.max(
        height,
        math.max(tab.preferredSize.height, lineHeight + extra + 16),
      );
    }
    return Container(
      height: height.ceilToDouble(),
      width: double.infinity,
      foregroundDecoration: widget.withUnderLine
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant, width: .6),
              ),
            )
          : null,
      child: SmoothScrollProvider(
        controller: _scroll,
        builder: (context, scroll, physics) => SingleChildScrollView(
          key: const PageStorageKey('scroll'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          controller: scroll,
          physics: physics is BouncingScrollPhysics
              ? const ClampingScrollPhysics()
              : physics,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTabs(context),
              if (widget.actionButton != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(child: widget.actionButton),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context) {
    final controller = _controller!;
    return Semantics(
      role: ui.SemanticsRole.tabBar,
      container: true,
      explicitChildNodes: true,
      child: CustomPaint(
        painter: _IndicatorPainter(
          controller: controller,
          color: context.colorScheme.secondaryContainer,
          bounds: _bounds,
          reduced: MediaQuery.disableAnimationsOf(context),
        ),
        // Only the indicator repaints on every frame of a swipe.
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => _TabRow(
            bounds: _bounds,
            children: [
              for (final (i, tab) in widget.tabs.indexed)
                _buildTab(context, tab, i, i == controller.index),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab(BuildContext context, Tab tab, int index, bool selected) {
    final colors = context.colorScheme;
    final foreground = selected
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    return Semantics(
      key: _keys[index],
      role: ui.SemanticsRole.tab,
      selected: selected,
      label: MaterialLocalizations.of(
        context,
      ).tabLabel(tabIndex: index + 1, tabCount: widget.tabs.length),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          // The moving indicator already provides feedback. Ink would paint a
          // second pill at the destination before the indicator arrives.
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          customBorder: const StadiumBorder(),
          onTap: () {
            AppHaptics.select();
            _controller!.animateTo(
              index,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : null,
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.labelLarge!.copyWith(
                color: foreground,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: foreground),
                child: tab,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabRow extends Row {
  const _TabRow({required this.bounds, required super.children})
    : super(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
      );

  final List<Rect> bounds;

  @override
  RenderFlex createRenderObject(BuildContext context) =>
      _RenderTabFlex(textDirection: Directionality.of(context), bounds: bounds);
}

class _RenderTabFlex extends RenderFlex {
  _RenderTabFlex({required super.textDirection, required this.bounds})
    : super(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
      );

  final List<Rect> bounds;

  @override
  void performLayout() {
    super.performLayout();
    bounds.clear();
    RenderBox? child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as FlexParentData;
      bounds.add(parentData.offset & child.size);
      child = parentData.nextSibling;
    }
  }
}

class _IndicatorPainter extends CustomPainter {
  _IndicatorPainter({
    required this.controller,
    required this.color,
    required this.bounds,
    required this.reduced,
  }) : super(repaint: controller.animation);

  final TabController controller;
  final Color color;
  final List<Rect> bounds;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    if (bounds.isEmpty || controller.animation == null) return;
    final position = reduced
        ? controller.index.toDouble()
        : controller.animation!.value;
    final value = position.clamp(0.0, (bounds.length - 1).toDouble());
    final from = bounds[value.floor()];
    final to = bounds[value.ceil()];
    final progress = value - value.floor();
    // Stretch between the measured tab bounds, contracting to a pill at rest.
    final distance = (controller.index - controller.previousIndex).abs();
    final phase = controller.indexIsChanging && distance > 1
        ? ((value - controller.previousIndex).abs() / distance).clamp(0.0, 1.0)
        : progress;
    final stretch = 12 * math.sin(math.pi * phase);
    final rect = Rect.lerp(from, to, progress)!;
    final indicator = Rect.fromLTRB(
      rect.left + 2 - stretch,
      rect.top + 5,
      rect.right - 2 + stretch,
      rect.bottom - 5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(indicator, Radius.circular(indicator.height / 2)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_IndicatorPainter oldDelegate) =>
      controller != oldDelegate.controller ||
      color != oldDelegate.color ||
      reduced != oldDelegate.reduced;
}

class TabViewBody extends StatelessWidget {
  /// Show the child at the current tab index without requiring a viewport.
  const TabViewBody({super.key, required this.children, this.controller});

  final List<Widget> children;
  final TabController? controller;

  @override
  Widget build(BuildContext context) {
    final tabs = controller ?? DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) => Semantics(
        role: ui.SemanticsRole.tabPanel,
        child: children[tabs.index],
      ),
    );
  }
}

class SearchBarController {
  _SearchBarMixin? _state;

  final void Function(String text)? onSearch;

  String currentText;

  void setText(String text) {
    _state?.setText(text);
  }

  String get text => _state?.getText() ?? '';

  set text(String text) {
    setText(text);
  }

  SearchBarController({this.onSearch, this.currentText = ''});
}

abstract mixin class _SearchBarMixin {
  void setText(String text);

  String getText();
}

class SliverSearchBar extends StatelessWidget {
  const SliverSearchBar({
    super.key,
    required this.controller,
    this.onChanged,
    this.action,
    this.focusNode,
  });

  final SearchBarController controller;
  final ValueChanged<String>? onChanged;
  final Widget? action;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _SliverSearchBarDelegate(
      AppSearchBar.heightOf(context),
      AppSearchBar(
        controller: controller,
        onChanged: onChanged,
        action: action,
        focusNode: focusNode,
      ),
    ),
  );
}

class _SliverSearchBarDelegate extends SliverPersistentHeaderDelegate {
  const _SliverSearchBarDelegate(this.height, this.child);

  final double height;
  final AppSearchBar child;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  double get maxExtent => height;

  @override
  double get minExtent => height;

  @override
  bool shouldRebuild(_SliverSearchBarDelegate oldDelegate) =>
      height != oldDelegate.height || child != oldDelegate.child;
}

class AppSearchBar extends StatefulWidget {
  const AppSearchBar({
    super.key,
    required this.controller,
    this.action,
    this.onChanged,
    this.focusNode,
  });

  final SearchBarController controller;
  final Widget? action;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;

  static double heightOf(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge!;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        (style.height ?? 1.5);
    return MediaQuery.paddingOf(context).top +
        math.max(56, line.ceilToDouble() + 16);
  }

  @override
  State<AppSearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<AppSearchBar> with _SearchBarMixin {
  late final TextEditingController _editing;
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _editing = TextEditingController(text: widget.controller.currentText);
    widget.controller._state = this;
  }

  @override
  void didUpdateWidget(AppSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    if (oldWidget.controller._state == this) oldWidget.controller._state = null;
    widget.controller._state = this;
    setText(widget.controller.currentText);
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _editing.dispose();
    _ownFocus?.dispose();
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
    final colors = context.colorScheme;
    return Container(
      height: AppSearchBar.heightOf(context),
      color: colors.surface,
      padding: EdgeInsets.fromLTRB(
        12,
        MediaQuery.paddingOf(context).top + 4,
        12,
        4,
      ),
      child: SearchBar(
        controller: _editing,
        focusNode: _focus,
        hintText: 'Search'.tl,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.controller.onSearch,
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 4),
        ),
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        leading: const BackButton(),
        trailing: [
          ValueListenableBuilder(
            valueListenable: _editing,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear'.tl,
                    iconSize: 20,
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () {
                      _editing.clear();
                      widget.onChanged?.call('');
                      _focus.requestFocus();
                    },
                  ),
          ),
          ?widget.action,
        ],
      ),
    );
  }
}

class TabActionButton extends StatelessWidget {
  const TabActionButton({
    super.key,
    required this.icon,
    required this.text,
    required this.onPressed,
  });

  final Icon icon;

  final String text;

  final void Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        animationDuration: _choiceDuration(context),
        backgroundColor: colors.surfaceContainerHigh,
        foregroundColor: colors.primary,
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(48, 36),
        iconSize: 20,
      ),
      onPressed: onPressed,
      icon: icon,
      label: Text(text),
    );
  }
}
