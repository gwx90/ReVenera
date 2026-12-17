part of 'settings_page.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  void _chooseColor(String color) {
    if (color == appdata.settings['color']) return;
    AppHaptics.select();
    setState(() => appdata.settings.selectThemeColor(color));
    appdata.saveData();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final selected = appdata.settings['color'];
    final monet = selected == 'system';
    final floating = appdata.settings['floatingBar'] == true;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 210);
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text('Appearance'.tl)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, context.padding.bottom + 24),
          sliver: SliverList.list(
            children: [
              Material(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: SelectSetting(
                  title: 'Theme Mode'.tl,
                  settingKey: 'theme_mode',
                  optionTranslation: {
                    'system': 'System'.tl,
                    'light': 'Light'.tl,
                    'dark': 'Dark'.tl,
                  },
                ),
              ),
              const SizedBox(height: 12),
              Material(
                color: monet
                    ? colors.primaryContainer
                    : colors.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                  bottom: Radius.circular(6),
                ),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  secondary: Icon(
                    Icons.palette_rounded,
                    color: monet ? colors.onPrimaryContainer : colors.primary,
                  ),
                  title: Text(
                    'Monet dynamic colors'.tl,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: monet
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Use wallpaper colors on Android 12+ or the system accent when available.'
                        .tl,
                    style: TextStyle(
                      color: monet
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  value: monet,
                  onChanged: (enabled) {
                    if (enabled == monet) return;
                    _chooseColor(
                      enabled
                          ? 'system'
                          : appdata.settings['manualColor'] ?? 'purple',
                    );
                  },
                ),
              ),
              const SizedBox(height: 2),
              Material(
                color: colors.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(6),
                  bottom: Radius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Theme Color'.tl,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          for (final c in [
                            colors.primary,
                            colors.secondary,
                            colors.tertiary,
                          ])
                            Container(
                              margin: const EdgeInsetsDirectional.only(
                                start: 4,
                              ),
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (_, box) {
                          final columns = box.maxWidth >= 8 * 48
                              ? 8
                              : box.maxWidth >= 4 * 48
                              ? 4
                              : 2;
                          return Wrap(
                            runSpacing: 2,
                            children: [
                              for (final entry in themeSeeds.entries)
                                SizedBox(
                                  width: box.maxWidth / columns,
                                  child: Center(
                                    child: _swatch(
                                      entry,
                                      selected == entry.key,
                                      motion,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const _AppIconSetting(),
              const SizedBox(height: 12),
              Material(
                color: colors.surfaceContainerLow,
                animationDuration: motion,
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(24),
                  bottom: Radius.circular(floating ? 6 : 24),
                ),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  secondary: Icon(Icons.dock_rounded, color: colors.primary),
                  title: Text('Floating bottom bar'.tl),
                  subtitle: Text(
                    'On narrow screens, swipe the bar to switch tabs.'.tl,
                  ),
                  value: floating,
                  onChanged: (value) {
                    AppHaptics.select();
                    setState(() => appdata.settings['floatingBar'] = value);
                    appdata.saveData();
                  },
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(end: floating ? 1.0 : 0.0),
                duration: motion,
                curve: Curves.easeOutCubic,
                builder: (context, factor, child) {
                  if (factor == 0) return const SizedBox.shrink();
                  return ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: factor,
                      child: IgnorePointer(ignoring: !floating, child: child),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Material(
                    color: colors.surfaceContainerLow,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                      bottom: Radius.circular(24),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      secondary: Icon(
                        Icons.search_rounded,
                        color: colors.primary,
                      ),
                      title: Text('Search beside the floating bar'.tl),
                      subtitle: Text(
                        'Turn off to restore the original search position.'.tl,
                      ),
                      value: appdata.settings['floatingBarSearch'] == true,
                      onChanged: (value) {
                        AppHaptics.select();
                        setState(
                          () => appdata.settings['floatingBarSearch'] = value,
                        );
                        appdata.saveData();
                      },
                    ),
                  ),
                ),
              ),
              if (AppHaptics.supported) ...[
                const SizedBox(height: 12),
                Material(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    secondary: Icon(Icons.vibration, color: colors.primary),
                    title: Text('Haptic feedback'.tl),
                    subtitle: Text(
                      'Feel a light vibration on taps and selections.'.tl,
                    ),
                    value: appdata.settings['hapticFeedback'] == true,
                    onChanged: (value) {
                      if (value == appdata.settings['hapticFeedback']) return;
                      setState(
                        () => appdata.settings['hapticFeedback'] = value,
                      );
                      if (value) AppHaptics.select();
                      appdata.saveData();
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _swatch(
    MapEntry<String, Color> entry,
    bool selected,
    Duration motion,
  ) {
    final name = entry.key;
    final label = (name[0].toUpperCase() + name.substring(1)).tl;
    return Semantics(
      selected: selected,
      button: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          customBorder: const CircleBorder(),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          onTap: () => _chooseColor(name),
          child: SizedBox.square(
            dimension: 48,
            child: PressFeedback(
              scale: .90,
              child: Center(
                child: AnimatedContainer(
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  width: selected ? 42 : 36,
                  height: selected ? 42 : 36,
                  decoration: BoxDecoration(
                    color: entry.value,
                    borderRadius: BorderRadius.circular(selected ? 12 : 24),
                  ),
                  child: AnimatedScale(
                    duration: motion,
                    scale: selected ? 1 : 0,
                    child: Icon(
                      Icons.check_rounded,
                      color: entry.value.computeLuminance() > .3
                          ? Colors.black
                          : Colors.white,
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
