part of 'components.dart';

Future<void> showMenuX(
  BuildContext context,
  Offset location,
  List<MenuEntry> entries,
) async {
  if (entries.isEmpty) return;
  final hasIcons = entries.any((entry) => entry.icon != null);
  final overlay =
      Navigator.of(
            context,
            rootNavigator: true,
          ).overlay!.context.findRenderObject()
          as RenderBox;
  final result = await _showChoiceMenu(
    context,
    useRootNavigator: true,
    position: RelativeRect.fromSize(
      overlay.globalToLocal(location) & Size.zero,
      overlay.size,
    ),
    width: hasIcons ? 242 : 216,
    items: [
      for (final (index, entry) in entries.indexed)
        _ChoiceEntry(
          index: index,
          last: index == entries.length - 1,
          label: entry.text,
          icon: entry.icon,
          reserveIcon: hasIcons,
          color: entry.color,
        ),
    ],
  );
  if (context.mounted && result != null) entries[result].onClick();
}

class MenuEntry {
  final String text;
  final IconData? icon;
  final Color? color;
  final void Function() onClick;

  MenuEntry({required this.text, this.icon, this.color, required this.onClick});
}

Future<int?> _showChoiceMenu(
  BuildContext context, {
  required bool useRootNavigator,
  required RelativeRect position,
  required double width,
  required List<_ChoiceEntry> items,
  int? initialValue,
}) {
  final minWidth = width.clamp(168.0, 450.0);
  return showMenu<int>(
    context: context,
    useRootNavigator: useRootNavigator,
    requestFocus: true,
    position: position,
    constraints: BoxConstraints(
      minWidth: minWidth,
      maxWidth: math.max(320, minWidth),
      maxHeight: 432,
    ),
    initialValue: initialValue,
    color: Theme.of(context).colorScheme.surfaceContainer,
    surfaceTintColor: Colors.transparent,
    elevation: 4,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    clipBehavior: Clip.antiAlias,
    menuPadding: const EdgeInsets.symmetric(vertical: 6),
    popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 260),
            reverseDuration: _choiceMotion,
            curve: Curves.easeOutCubic,
          ),
    items: items,
  );
}

class _ChoiceEntry extends PopupMenuEntry<int> {
  const _ChoiceEntry({
    required this.index,
    required this.last,
    required this.label,
    this.reserveIcon = false,
    this.selected,
    this.icon,
    this.color,
  });

  final int index;
  final bool last;
  final String label;
  final bool reserveIcon;
  final bool? selected;
  final IconData? icon;
  final Color? color;

  @override
  double get height => kMinInteractiveDimension + 2;

  @override
  bool represents(int? value) => index == value;

  @override
  State<_ChoiceEntry> createState() => _ChoiceEntryState();
}

class _ChoiceEntryState extends State<_ChoiceEntry> {
  bool pressed = false;
  // Match the popup surface, which keeps its opening color while dismissing.
  // In particular a theme choice must not flash the next theme in the menu.
  late final _theme = Theme.of(context);

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    final colors = theme.colorScheme;
    final selected = widget.selected == true;
    final duration = _choiceDuration(context);
    // A narrow seam connects adjacent actions. The current choice stands alone.
    final radius = selected || pressed
        ? BorderRadius.circular(pressed ? 10 : 24)
        : BorderRadius.vertical(
            top: Radius.circular(widget.index == 0 ? 18 : 5),
            bottom: Radius.circular(widget.last ? 18 : 5),
          );
    // Cover the route's rectangular initialValue highlight with the group surface.
    return ColoredBox(
      color: colors.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Semantics(
          role: ui.SemanticsRole.menuItem,
          selected: widget.selected,
          inMutuallyExclusiveGroup: widget.selected != null,
          child: Material(
            animationDuration: duration,
            color: selected
                ? colors.secondaryContainer
                : colors.surfaceContainerHigh,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              autofocus: selected,
              onHighlightChanged: (value) => setState(() => pressed = value),
              onTap: () {
                AppHaptics.select();
                Navigator.pop(context, widget.index);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 20, 10),
                  child: Row(
                    children: [
                      if (widget.reserveIcon) ...[
                        Icon(
                          widget.icon,
                          size: 20,
                          color: widget.color ?? colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          widget.label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: selected
                                ? colors.onSecondaryContainer
                                : widget.color ?? colors.onSurface,
                            fontWeight: selected ? FontWeight.bold : null,
                          ),
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 8),
                        AnimatedCheckIcon(
                          size: 20,
                          color: colors.onSecondaryContainer,
                        ),
                      ],
                    ],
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
