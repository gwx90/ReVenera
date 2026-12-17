part of 'components.dart';

class HoverBox extends StatefulWidget {
  const HoverBox(
      {super.key, required this.child, this.borderRadius = BorderRadius.zero});

  final Widget child;

  final BorderRadius borderRadius;

  @override
  State<HoverBox> createState() => _HoverBoxState();
}

class _HoverBoxState extends State<HoverBox> {
  bool isHover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => isHover = true),
      onExit: (_) => setState(() => isHover = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        decoration: BoxDecoration(
            color: isHover
                ? Theme.of(context).colorScheme.surfaceContainerLow
                : null,
            borderRadius: widget.borderRadius),
        child: widget.child,
      ),
    );
  }
}

enum ButtonType { filled, outlined, text, normal }

class Button extends StatelessWidget {
  const Button(
      {super.key,
      required this.type,
      required this.child,
      this.isLoading = false,
      this.width,
      this.height,
      this.padding,
      this.color,
      this.onPressedAt,
      required this.onPressed});

  const Button.filled(
      {super.key,
      required this.child,
      required this.onPressed,
      this.width,
      this.height,
      this.padding,
      this.color,
      this.onPressedAt,
      this.isLoading = false})
      : type = ButtonType.filled;

  const Button.outlined(
      {super.key,
      required this.child,
      required this.onPressed,
      this.width,
      this.height,
      this.padding,
      this.color,
      this.onPressedAt,
      this.isLoading = false})
      : type = ButtonType.outlined;

  const Button.text(
      {super.key,
      required this.child,
      required this.onPressed,
      this.width,
      this.height,
      this.padding,
      this.color,
      this.onPressedAt,
      this.isLoading = false})
      : type = ButtonType.text;

  const Button.normal(
      {super.key,
      required this.child,
      required this.onPressed,
      this.width,
      this.height,
      this.padding,
      this.color,
      this.onPressedAt,
      this.isLoading = false})
      : type = ButtonType.normal;

  static Widget icon(
      {Key? key,
        required Widget icon,
        required VoidCallback onPressed,
        double? size,
        Color? color,
        String? tooltip,
        bool isLoading = false,
        HitTestBehavior behavior = HitTestBehavior.deferToChild}) {
    return _IconButton(
      key: key,
      icon: icon,
      onPressed: onPressed,
      size: size,
      color: color,
      tooltip: tooltip,
      behavior: behavior,
      isLoading: isLoading,
    );
  }

  final ButtonType type;

  final Widget child;

  final bool isLoading;

  final void Function() onPressed;

  final void Function(Offset location)? onPressedAt;

  final double? width;

  final double? height;

  final EdgeInsets? padding;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final foreground = switch (type) {
      ButtonType.filled =>
        color == colors.error ? colors.onError : colors.onPrimary,
      ButtonType.normal =>
        color == null ? colors.onSecondaryContainer : colors.onSurface,
      ButtonType.outlined || ButtonType.text => color ?? colors.primary,
    };
    final background = switch (type) {
      ButtonType.filled => color ?? colors.primary,
      ButtonType.normal => color ?? colors.secondaryContainer,
      ButtonType.outlined || ButtonType.text => Colors.transparent,
    };
    final style = ButtonStyle(
      foregroundColor: WidgetStatePropertyAll(foreground),
      backgroundColor: WidgetStatePropertyAll(background),
      side: type == ButtonType.outlined
          ? WidgetStatePropertyAll(BorderSide(color: color ?? colors.outline))
          : null,
      padding: WidgetStatePropertyAll(
        padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(76, 36)),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      animationDuration: reduced ? Duration.zero : _fastAnimationDuration,
      shape: WidgetStateProperty.resolveWith(
        (states) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            states.contains(WidgetState.pressed) ? 12 : 28,
          ),
        ),
      ),
    );

    void activate() {
      final at = onPressedAt;
      if (at == null) return onPressed();
      final origin = (context.findRenderObject() as RenderBox).localToGlobal(
        Offset.zero,
      );
      onPressed();
      at(origin);
    }

    // Keep the label's layout while busy so adjacent actions don't jump.
    final label = Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: !isLoading,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          maintainSemantics: true,
          child: DefaultTextStyle.merge(
            textAlign: TextAlign.center,
            child: child,
          ),
        ),
        if (isLoading) ExpressiveLoadingIndicator(size: 18, color: foreground),
      ],
    );
    final press = isLoading ? null : activate;
    final button = switch (type) {
      ButtonType.filled => FilledButton(
        style: style,
        onPressed: press,
        child: label,
      ),
      ButtonType.normal => FilledButton.tonal(
        style: style,
        onPressed: press,
        child: label,
      ),
      ButtonType.outlined => OutlinedButton(
        style: style,
        onPressed: press,
        child: label,
      ),
      ButtonType.text => TextButton(
        style: style,
        onPressed: press,
        child: label,
      ),
    };
    return SizedBox(
      width: width == null ? null : math.max(width!, kMinInteractiveDimension),
      height: height == null
          ? null
          : math.max(height!, kMinInteractiveDimension),
      child: PressFeedback(scale: isLoading ? 1 : .96, child: button),
    );
  }
}

class _IconButton extends StatefulWidget {
  const _IconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size,
    this.color,
    this.tooltip,
    this.isLoading = false,
    this.behavior = HitTestBehavior.deferToChild,
  });

  final Widget icon;

  final VoidCallback onPressed;

  final double? size;

  final String? tooltip;

  final Color? color;

  final HitTestBehavior behavior;

  final bool isLoading;

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final size = widget.size ?? 24;
    final color = widget.color ?? context.colorScheme.primary;
    final press = AppHaptics.withTap(
      widget.isLoading ? null : widget.onPressed,
    );
    return Semantics(
      button: true,
      enabled: press != null,
      child: FocusableActionDetector(
        enabled: press != null,
        mouseCursor: press == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => press?.call(),
          ),
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTap: press,
          child: Tooltip(
            message: widget.tooltip ?? '',
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: ColoredBox(
                color: Colors.transparent,
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: AnimatedContainer(
                    duration: _choiceDuration(context),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(
                        alpha: _focused
                            ? .16
                            : _hovered
                            ? .10
                            : 0,
                      ),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: widget.isLoading
                        ? ExpressiveLoadingIndicator(color: color, size: size)
                        : IconTheme(
                            data: IconThemeData(size: size, color: color),
                            child: widget.icon,
                          ),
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

class MenuButton extends StatefulWidget {
  const MenuButton({super.key, required this.entries});

  final List<MenuEntry> entries;

  @override
  State<MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<MenuButton> {
  bool _expanded = false;

  Future<void> _open() async {
    if (_expanded) return;
    final anchor = context.findRenderObject() as RenderBox;
    final origin = anchor.localToGlobal(Offset(0, anchor.size.height + 4));
    setState(() => _expanded = true);
    try {
      await showMenuX(context, origin, widget.entries);
    } finally {
      if (mounted) setState(() => _expanded = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final duration = _choiceDuration(context);
    return Semantics(
      expanded: _expanded,
      child: SizedBox.square(
        dimension: kMinInteractiveDimension,
        child: IconButton.filledTonal(
          tooltip: 'more'.tl,
          onPressed: widget.entries.isEmpty ? null : _open,
          style: IconButton.styleFrom(
            animationDuration: duration,
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(36),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: _expanded
                ? colors.secondaryContainer
                : colors.surfaceContainerHigh,
            foregroundColor: _expanded
                ? colors.onSecondaryContainer
                : colors.onSurfaceVariant,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(_expanded ? 12 : 20),
            ),
          ),
          icon: AnimatedRotation(
            turns: _expanded ? .25 : 0,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: const Icon(Icons.more_horiz),
          ),
        ),
      ),
    );
  }
}
