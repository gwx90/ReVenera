part of 'components.dart';

class PaneItemEntry {
  String label;

  IconData icon;

  IconData activeIcon;

  PaneItemEntry({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class PaneActionEntry {
  String label;

  IconData icon;

  VoidCallback onTap;

  PaneActionEntry({
    required this.label,
    required this.icon,
    required this.onTap,
  });
}

class NaviPane extends StatefulWidget {
  const NaviPane({
    required this.paneItems,
    required this.paneActions,
    this.searchAction,
    required this.pageBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    required this.observer,
    required this.navigatorKey,
    super.key,
  });

  final List<PaneItemEntry> paneItems;

  final List<PaneActionEntry> paneActions;

  // Search is an action on the current tab, never a fifth destination.
  final PaneActionEntry? searchAction;

  final Widget Function(int page) pageBuilder;

  final void Function(int index)? onPageChanged;

  final int initialPage;

  final NaviObserver observer;

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<NaviPane> createState() => NaviPaneState();

  static NaviPaneState of(BuildContext context) {
    return context.findAncestorStateOfType<NaviPaneState>()!;
  }
}

typedef NaviItemTapListener = void Function(int);

class NaviPaneState extends State<NaviPane>
    with SingleTickerProviderStateMixin {
  bool _canPop = true;
  _FloatingSearchRoute? _floatingSearch;

  // Let the search route own the bar during both legs of the transition.
  // Keep the current tab mounted underneath, including its scroll position.
  void openFloatingSearch(Widget page) {
    if (_floatingSearch != null) return;
    final route = _FloatingSearchRoute(
      page,
      reduced: MediaQuery.disableAnimationsOf(context),
    );
    widget.navigatorKey.currentState!.push(route);
    _floatingSearch = route;
    mainViewUpdateHandler?.call();
    route.completed.then((_) {
      if (!mounted) return;
      _floatingSearch = null;
      mainViewUpdateHandler?.call();
    });
  }

  FloatingNavigation floatingBar({FloatingSearchField? input}) =>
      FloatingNavigation(
        items: widget.paneItems,
        selectedIndex: currentPage,
        onSelected: updatePage,
        searchAction: input != null || FloatingNavigation.searchEnabled(context)
            ? widget.searchAction
            : null,
        input: input,
      );

  late int _currentPage = widget.initialPage;
  int _pageDirection = 1;

  int get currentPage => _currentPage;

  set currentPage(int value) {
    if (value == _currentPage) return;
    _currentPage = value;
    widget.onPageChanged?.call(value);
  }

  void Function()? mainViewUpdateHandler;

  late AnimationController controller;

  final _naviItemTapListeners = <NaviItemTapListener>[];

  void addNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.add(listener);
  }

  void removeNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.remove(listener);
  }

  static const _kBottomBarHeight = 64.0;

  static const _kFoldedSideBarWidth = 84.0;

  static const _kSideBarWidth = 280.0;

  static const _kTopBarHeight = 64.0;

  double get bottomBarHeight =>
      (appdata.settings['floatingBar'] == true
          ? FloatingNavigation.height + 2 * FloatingNavigation.margin
          : _kBottomBarHeight) +
      MediaQuery.paddingOf(context).bottom;

  void updatePage(int index) {
    for (var listener in _naviItemTapListeners) {
      listener(index);
    }
    if (widget.observer.routes.length > 1) {
      widget.navigatorKey.currentState!.popUntil((route) => route.isFirst);
    }
    if (currentPage == index) {
      return;
    }
    setState(() {
      _pageDirection = (index - currentPage).sign;
      currentPage = index;
    });
    mainViewUpdateHandler?.call();
  }

  @override
  void initState() {
    controller = AnimationController(
      duration: const Duration(milliseconds: 250),
      lowerBound: 0,
      upperBound: 3,
      vsync: this,
    );
    super.initState();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  double? animationTarget;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.sizeOf(context).width;
    final target = width > changePoint2
        ? 3.0
        : width > changePoint
        ? 2.0
        : 0.0;
    if (animationTarget == target) return;
    // The compact top bar needs the entire width on its first frame.
    if (animationTarget == null ||
        target == 0 ||
        MediaQuery.disableAnimationsOf(context)) {
      controller.value = target;
    } else {
      controller.animateTo(target, curve: Curves.easeOutCubic);
    }
    animationTarget = target;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final sideInsets = (App.isMobile && mq.orientation == Orientation.landscape)
        ? EdgeInsets.only(
            left: math.max(mq.viewPadding.left, mq.systemGestureInsets.left),
            right: math.max(mq.viewPadding.right, mq.systemGestureInsets.right),
          )
        : EdgeInsets.zero;
    return _NaviPopScope(
      action: () {
        if (App.mainNavigatorKey!.currentState!.canPop()) {
          App.mainNavigatorKey!.currentState!.maybePop();
        } else {
          SystemNavigator.pop();
        }
      },
      popGesture: App.isIOS && context.width >= changePoint,
      child: AnimatedBuilder(
        animation: controller,
        child: buildMainView(),
        builder: (context, child) {
          final value = controller.value;
          Widget content = Stack(
            children: [
              if (value > 1)
                Positioned(
                  left: _kFoldedSideBarWidth * ((value - 2.0).clamp(-1.0, 0.0)),
                  top: 0,
                  bottom: 0,
                  child: buildLeft(),
                ),
              Positioned.fill(
                left:
                    _kFoldedSideBarWidth * ((value - 1).clamp(0, 1)) +
                    (_kSideBarWidth - _kFoldedSideBarWidth) *
                        ((value - 2).clamp(0, 1)),
                child: child!,
              ),
            ],
          );
          if (sideInsets != EdgeInsets.zero) {
            content = Padding(padding: sideInsets, child: content);
          }
          return content;
        },
      ),
    );
  }

  Widget buildMainView() {
    return HeroControllerScope(
      controller: MaterialApp.createMaterialHeroController(),
      child: PopScope(
        canPop: _canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            return;
          }
          widget.navigatorKey.currentState?.maybePop(result);
        },
        child: NotificationListener<NavigationNotification>(
          onNotification: (NavigationNotification notification) {
            final bool nextCanPop = !notification.canHandlePop;
            if (nextCanPop != _canPop) {
              setState(() {
                _canPop = nextCanPop;
              });
            }
            return false;
          },
          child: Navigator(
            observers: [widget.observer],
            key: widget.navigatorKey,
            onGenerateRoute: (settings) => AppPageRoute(
              preventRebuild: false,
              builder: (context) {
                return ThemeReveal(child: _NaviMainView(state: this));
              },
            ),
          ),
        ),
      ),
    );
  }

  List<PaneActionEntry> get _actions => [
    ?widget.searchAction,
    ...widget.paneActions,
  ];

  Widget buildTop({required bool searchAtBottom}) {
    final colors = context.colorScheme;
    final home = currentPage == 0;
    final title = Text(
      home ? App.name : widget.paneItems[currentPage].label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineMedium,
    );
    return Material(
      color: home ? colors.surfaceContainerLow : colors.surface,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: _kTopBarHeight,
          child: Row(
            children: [
              const SizedBox(width: 16),
              if (home) ...[const _BookMark(), const SizedBox(width: 10)],
              Expanded(
                child: home
                    ? FittedBox(
                        alignment: AlignmentDirectional.centerStart,
                        fit: BoxFit.scaleDown,
                        child: title,
                      )
                    : title,
              ),
              for (final action
                  in searchAtBottom ? widget.paneActions : _actions)
                if (home && action == widget.searchAction)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
                    child: HomeAction(action.label, action.icon, action.onTap),
                  )
                else
                  IconButton.filledTonal(
                    tooltip: action.label,
                    icon: Icon(action.icon),
                    onPressed: action.onTap,
                  ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildBottom() {
    return NavigationBar(
      height: _kBottomBarHeight,
      indicatorColor: context.colorScheme.primary,
      selectedIndex: currentPage,
      onDestinationSelected: (index) {
        AppHaptics.select();
        updatePage(index);
      },
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      destinations: [
        for (final entry in widget.paneItems)
          NavigationDestination(
            icon: Icon(entry.icon),
            selectedIcon: Icon(
              entry.activeIcon,
              color: context.colorScheme.onPrimary,
            ),
            label: entry.label,
          ),
      ],
    );
  }

  Widget buildLeft() {
    final expanded = controller.value == 3;
    final colors = context.colorScheme;
    return SizedBox(
      width:
          _kFoldedSideBarWidth +
          (_kSideBarWidth - _kFoldedSideBarWidth) *
              ((controller.value - 2).clamp(0, 1)),
      child: Material(
        color: colors.surfaceContainerLow,
        child: SafeArea(
          left: false,
          right: false,
          child: CustomScrollView(
            primary: false,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: expanded
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        children: [
                          if (expanded) const SizedBox(width: 10),
                          const _BookMark(),
                          if (expanded) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                App.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 24),
                      for (final (index, item) in widget.paneItems.indexed)
                        _RailButton(
                          label: item.label,
                          icon: currentPage == index
                              ? item.activeIcon
                              : item.icon,
                          selected: currentPage == index,
                          expanded: expanded,
                          onTap: () => updatePage(index),
                        ),
                      const Spacer(),
                      const SizedBox(height: 16),
                      for (final action in _actions)
                        _RailButton(
                          label: action.label,
                          icon: action.icon,
                          expanded: expanded,
                          onTap: action.onTap,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookMark extends StatelessWidget {
  const _BookMark();

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: const BorderRadius.all(Radius.circular(16))
            .copyWith(bottomRight: const Radius.circular(5)),
      ),
      child: ValueListenableBuilder(
        valueListenable: launcherIcons,
        builder: (_, icon, _) => icon == null
            ? Icon(Icons.auto_stories_rounded, size: 23, color: colors.onPrimary)
            : Image.memory(icon.mask, color: colors.onPrimary, gaplessPlayback: true),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.expanded,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool expanded;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final foreground = selected ? colors.onPrimary : colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: expanded ? '' : label,
          child: Material(
            animationDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            color: selected ? colors.primary : colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(selected ? 28 : 16),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: expanded ? 64 : 52,
                child: Row(
                  mainAxisAlignment: expanded
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: [
                    if (expanded) const SizedBox(width: 16),
                    Icon(icon, color: foreground),
                    if (expanded) ...[
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: foreground,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NaviObserver extends NavigatorObserver implements Listenable {
  var routes = Queue<Route>();

  int get pageCount {
    int count = 0;
    for (var route in routes) {
      if (route is AppPageRoute) {
        count++;
      }
    }
    return count;
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    routes.removeLast();
    notifyListeners();
  }

  @override
  void didPush(Route route, Route? previousRoute) {
    routes.addLast(route);
    notifyListeners();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    routes.remove(route);
    notifyListeners();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) {
      routes.add(newRoute);
    }
    notifyListeners();
  }

  List<VoidCallback> listeners = [];

  @override
  void addListener(VoidCallback listener) {
    listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
  }

  void notifyListeners() {
    for (var listener in listeners) {
      listener();
    }
  }
}

class _NaviPopScope extends StatelessWidget {
  const _NaviPopScope({
    required this.child,
    this.popGesture = false,
    required this.action,
  });

  final Widget child;
  final bool popGesture;
  final VoidCallback action;

  static bool panStartAtEdge = false;

  @override
  Widget build(BuildContext context) {
    Widget res = child;
    if (popGesture) {
      res = GestureDetector(
        onPanStart: (details) {
          if (details.globalPosition.dx < 64) {
            panStartAtEdge = true;
          }
        },
        onPanEnd: (details) {
          if (details.velocity.pixelsPerSecond.dx < 0 ||
              details.velocity.pixelsPerSecond.dx > 0) {
            if (panStartAtEdge) {
              action();
            }
          }
          panStartAtEdge = false;
        },
        child: res,
      );
    }
    return res;
  }
}

class _NaviMainView extends StatefulWidget {
  const _NaviMainView({required this.state});

  final NaviPaneState state;

  @override
  State<_NaviMainView> createState() => _NaviMainViewState();
}

class _NaviMainViewState extends State<_NaviMainView> {
  NaviPaneState get state => widget.state;

  @override
  void initState() {
    state.mainViewUpdateHandler = () {
      setState(() {});
    };
    super.initState();
  }

  @override
  void dispose() {
    state.mainViewUpdateHandler = null;
    super.dispose();
  }

  // Move in tab order, with a shorter crossfade than the slide. Keep the
  // outgoing page out of hit testing, accessibility and shared-element flights.
  Widget _pages(MediaQueryData media, bool compact, double bottom) {
    const ease = Cubic(.2, 0, 0, 1);
    const fade = Interval(0, .5, curve: ease);
    final index = state.currentPage;
    final home = index == 0;
    final slide = compact && !media.disableAnimations;
    return AnimatedSwitcher(
      duration: media.disableAnimations
          ? Duration.zero
          : compact
          ? const Duration(milliseconds: 380)
          : _fastAnimationDuration,
      // If a second tab change interrupts a slide, keep only the latest exit.
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          if (!media.disableAnimations && previous.isNotEmpty) previous.last,
          ?current,
        ],
      ),
      transitionBuilder: (child, progress) {
        final (tab, entryDirection) =
            (child.key! as ValueKey<(int, int)>).value;
        final leaving = tab != index;
        // When interrupted mid-entry, retrace the same curve from the
        // current position instead of jumping to the normal exit path.
        final exit = leaving && progress.status != AnimationStatus.forward;
        final direction = exit ? (tab - index).sign : entryDirection;
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: HeroMode(
              enabled: !leaving,
              child: FadeTransition(
                opacity: slide
                    ? progress.drive(
                        CurveTween(curve: exit ? fade.flipped : fade),
                      )
                    : progress,
                child: SlideTransition(
                  textDirection: Directionality.of(context),
                  position: progress
                      .drive(CurveTween(curve: exit ? ease.flipped : ease))
                      .drive(
                        Tween(
                          begin: Offset(slide ? direction * .5 : 0, 0),
                          end: Offset.zero,
                        ),
                      ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
      // Each tab owns its insets throughout its exit. Home scrolls behind the
      // floating bar, while fixed actions on other tabs must stay above it.
      child: Padding(
        key: ValueKey((index, state._pageDirection)),
        padding: EdgeInsets.only(bottom: home ? 0 : bottom),
        child: MediaQuery(
          data: media
              .removePadding(removeTop: compact, removeBottom: compact)
              .copyWith(
                padding: media.padding.copyWith(
                  top: compact ? 0 : media.padding.top,
                  bottom: compact ? (home ? bottom : 0) : media.padding.bottom,
                ),
              ),
          child: state.widget.pageBuilder(index),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width <= changePoint;
    final media = MediaQuery.of(context);
    return ListenableBuilder(
      listenable: appdata.settings,
      builder: (context, _) {
        final floating = FloatingNavigation.enabled(context);
        final home = state.currentPage == 0;
        final bottom = floating ? state.bottomBarHeight : 0.0;
        return ColoredBox(
          color: home
              ? context.colorScheme.surfaceContainerLow
              : context.colorScheme.surface,
          child: Column(
            children: [
              if (compact)
                state.buildTop(
                  searchAtBottom: FloatingNavigation.searchEnabled(context),
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _pages(media, compact, bottom),
                    if (floating)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        // The new route is offstage on its first frame and gone
                        // on its last. Keep the original bar at both endpoints.
                        child: AnimatedBuilder(
                          animation:
                              state._floatingSearch?.animation ??
                              kAlwaysDismissedAnimation,
                          child: state.floatingBar(),
                          builder: (_, bar) => Offstage(
                            offstage: state._floatingSearch?.showsBar ?? false,
                            child: bar,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (compact && !floating)
                MediaQuery.removePadding(
                  context: context,
                  removeTop: true, // buildTop already consumes the status bar.
                  child: state.buildBottom(),
                ),
            ],
          ),
        );
      },
    );
  }
}
