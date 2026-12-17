part of 'components.dart';

const _choiceMotion = Duration(milliseconds: 180);

Duration _choiceDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : _choiceMotion;

/// One group of choices, or actions when [selectedIndex] is null.
class ExpressiveMenu extends StatefulWidget {
  const ExpressiveMenu({
    super.key,
    required this.labels,
    required this.builder,
    this.selectedIndex,
    this.onSelected,
    this.useRootNavigator = false,
  });

  final List<String> labels;
  final int? selectedIndex;
  final ValueChanged<int>? onSelected;
  final bool useRootNavigator;
  final Widget Function(bool expanded, VoidCallback? open) builder;

  @override
  State<ExpressiveMenu> createState() => _ExpressiveMenuState();
}

class _ExpressiveMenuState extends State<ExpressiveMenu> {
  bool expanded = false;

  Future<void> open() async {
    if (!mounted || expanded || widget.labels.isEmpty) return;
    final anchor = context.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(
              context,
              rootNavigator: widget.useRootNavigator,
            ).overlay!.context.findRenderObject()
            as RenderBox;
    final selected = widget.selectedIndex;
    final onSelected = widget.onSelected;
    final origin = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final rect = origin & anchor.size;
    setState(() => expanded = true);
    final result = await _showChoiceMenu(
      context,
      useRootNavigator: widget.useRootNavigator,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(rect.left, rect.bottom + 4, rect.width, 0),
        Offset.zero & overlay.size,
      ),
      width: rect.width,
      initialValue: selected,
      items: [
        for (var i = 0; i < widget.labels.length; i++)
          _ChoiceEntry(
            index: i,
            last: i == widget.labels.length - 1,
            label: widget.labels[i],
            selected: selected == null ? null : selected == i,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => expanded = false);
    if (result != null) onSelected?.call(result);
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      expanded: expanded,
      child: widget.builder(expanded, widget.labels.isEmpty ? null : open),
    ),
  );
}

class Select extends StatelessWidget {
  const Select({
    super.key,
    required this.current,
    required this.values,
    this.onTap,
    this.minWidth,
    this.selectedIndex,
  });

  final String? current;
  final List<String> values;
  final void Function(int index)? onTap;
  final double? minWidth;
  final int? selectedIndex;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final duration = _choiceDuration(context);
    return ExpressiveMenu(
      labels: values,
      selectedIndex:
          selectedIndex ?? (current == null ? -1 : values.indexOf(current!)),
      onSelected: onTap,
      useRootNavigator: true,
      builder: (expanded, open) {
        final radius = BorderRadius.circular(expanded ? 12 : 24);
        return TextButton(
          onPressed: open,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
            minimumSize: const Size(48, 36),
            padding: EdgeInsets.zero,
            backgroundColor: expanded
                ? colors.secondaryContainer
                : colors.surfaceContainerHighest,
            animationDuration: duration,
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          child: Semantics(
            label: current == null || current!.isEmpty ? 'Select'.tl : null,
            child: Container(
              constraints: BoxConstraints(
                minWidth: (minWidth ?? 32).clamp(32.0, double.infinity) + 24,
                minHeight: 36,
                maxWidth: math.max(240, (minWidth ?? 0) + 24),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: duration,
                      child: Text(
                        current ?? ' ',
                        key: ValueKey(current),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: expanded
                              ? colors.onSecondaryContainer
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExpressiveMenuArrow(expanded: expanded),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class ExpressiveMenuArrow extends StatelessWidget {
  const ExpressiveMenuArrow({super.key, required this.expanded});
  final bool expanded;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: expanded ? .5 : 0,
    duration: _choiceDuration(context),
    curve: Curves.easeOutCubic,
    child: Icon(
      Icons.keyboard_arrow_down_rounded,
      color: expanded
          ? context.colorScheme.onSecondaryContainer
          : context.colorScheme.primary,
    ),
  );
}

class FilterChipFixedWidth extends StatelessWidget {
  const FilterChipFixedWidth({
    required this.label,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final Widget label;

  final bool selected;

  final void Function(bool) onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final foreground = selected
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    final duration = _choiceDuration(context);
    // Reserve the same space for the check on both sides of a state change.
    // This lets Wrap lay out the label once, even with a new locale or scale.
    final start = selected ? 20.0 : 10.0;
    return TextButton(
      onPressed: () {
        AppHaptics.select();
        onSelected(true);
      },
      style: ButtonStyle(
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        minimumSize: const WidgetStatePropertyAll(Size(48, 36)),
        animationDuration: duration,
        foregroundColor: WidgetStatePropertyAll(foreground),
        backgroundColor: WidgetStatePropertyAll(
          selected ? colors.secondaryContainer : colors.surfaceContainerLow,
        ),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              states.contains(WidgetState.pressed)
                  ? 8
                  : selected
                  ? 12
                  : 22,
            ),
            side: BorderSide(
              color: selected ? Colors.transparent : colors.outlineVariant,
            ),
          ),
        ),
      ),
      child: Semantics(
        selected: selected,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              AnimatedPadding(
                padding: EdgeInsetsDirectional.only(
                  start: start,
                  end: 20 - start,
                ),
                duration: duration,
                curve: Curves.easeOutCubic,
                child: label,
              ),
              if (selected) AnimatedCheckIcon(size: 16, color: foreground),
            ],
          ),
        ),
      ),
    );
  }
}

class AnimatedCheckWidget extends AnimatedWidget {
  const AnimatedCheckWidget({
    super.key,
    required Animation<double> animation,
    this.size,
    this.color,
  }) : super(listenable: animation);

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Transform.scale(
    scale: Curves.easeOutCubic.transform(
      (listenable as Animation<double>).value,
    ),
    child: Icon(
      Icons.check_rounded,
      size: size,
      color: color ?? context.colorScheme.primary,
    ),
  );
}

class AnimatedCheckIcon extends StatefulWidget {
  const AnimatedCheckIcon({this.size, this.color, super.key});

  final double? size;
  final Color? color;

  @override
  State<AnimatedCheckIcon> createState() => _AnimatedCheckIconState();
}

class _AnimatedCheckIconState extends State<AnimatedCheckIcon>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: _choiceMotion,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedCheckWidget(
    animation: _controller,
    size: widget.size,
    color: widget.color,
  );
}

class OptionChip extends StatelessWidget {
  const OptionChip({
    super.key,
    required this.text,
    required this.isSelected,
    required this.onTap,
  });

  final String text;

  final bool isSelected;

  final void Function() onTap;

  @override
  Widget build(BuildContext context) => FilterChipFixedWidth(
    label: Text(text),
    selected: isSelected,
    onSelected: (_) => onTap(),
  );
}
