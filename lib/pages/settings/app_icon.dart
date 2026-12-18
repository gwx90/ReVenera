part of 'settings_page.dart';

extension on LauncherIcon {
  String get title => switch (id) {
    'write' => 'Co-author'.tl,
    'dragon' => 'White Dragon'.tl,
    _ => 'Classic V'.tl,
  };
}

class _AppIconSetting extends StatelessWidget {
  const _AppIconSetting();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: launcherIcons,
      builder: (context, icon, _) {
        if (icon == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: context.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Image.memory(
                icon.image,
                width: 42,
                height: 42,
                gaplessPlayback: true,
              ),
              title: Text('App icon'.tl),
              subtitle: Text(icon.title),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const _AppIconPicker(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AppIconPicker extends StatefulWidget {
  const _AppIconPicker();

  @override
  State<_AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<_AppIconPicker> {
  bool themed = false;
  bool failed = false;

  Future<void> _select(LauncherIcon icon) async {
    if (failed) setState(() => failed = false);
    try {
      await launcherIcons.select(icon);
      if (launcherIcons.value == icon) AppHaptics.select();
    } on PlatformException {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('App icon'.tl, style: text.headlineSmall),
            const SizedBox(height: 24),
            ValueListenableBuilder(
              valueListenable: launcherIcons,
              builder: (context, selected, _) => LayoutBuilder(
                builder: (context, box) {
                  final three =
                      launcherIcons.choices.length == 3 &&
                      box.maxWidth >= 300 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 17;
                  final columns = three ? 3 : (box.maxWidth >= 256 ? 2 : 1);
                  final width = (box.maxWidth - 12 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final icon in launcherIcons.choices)
                        SizedBox(
                          width: width,
                          child: _card(icon, icon == selected),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (failed)
              Semantics(
                liveRegion: true,
                child: Text(
                  'Could not change the app icon.'.tl,
                  style: TextStyle(color: colors.error),
                ),
              ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Preview themed icons'.tl),
              value: themed,
              onChanged: (value) => setState(() => themed = value),
            ),
            Text(
              'Your launcher controls themed colors. Android settings may still show the default icon.'
                  .tl,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (launcherIcons.dragon != null) const DragonCredit(),
          ],
        ),
      ),
    );
  }

  Widget _card(LauncherIcon icon, bool selected) {
    final colors = context.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surfaceContainerHigh,
        animationDuration: duration,
        borderRadius: BorderRadius.circular(selected ? 32 : 18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selected ? null : () => _select(icon),
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 30, 6, 16),
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: duration,
                      child: SizedBox.square(
                        key: ValueKey(themed),
                        dimension: 80,
                        child: themed
                            ? DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.primary,
                                ),
                                child: Image.memory(
                                  icon.mask,
                                  color: colors.onPrimary,
                                ),
                              )
                            : Image.memory(icon.image),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      icon.title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                PositionedDirectional(
                  top: 10,
                  end: 12,
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 22,
                    color: colors.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
