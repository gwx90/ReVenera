part of 'components.dart';

/// One tap sequence on the home header or the wide-layout rail.
class HomeLogo extends StatefulWidget {
  const HomeLogo({super.key});

  @override
  State<HomeLogo> createState() => _HomeLogoState();
}

class _HomeLogoState extends State<HomeLogo> {
  static const _goal = 8;
  Timer? _expiry;
  int _taps = 0;
  bool _opening = false;

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_opening) return;
    _expiry?.cancel();
    if (_taps + 1 < _goal) {
      AppHaptics.select();
      setState(() => _taps++);
      _expiry = Timer(const Duration(milliseconds: 1600), () {
        setState(() => _taps = 0);
      });
      return;
    }

    _opening = true;
    setState(() => _taps = 0);
    AppHaptics.tap();
    try {
      final dragon = await launcherIcons.unlockDragon();
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final active = launcherIcons.value == dragon;
      final change = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _DragonSheet(dragon, active),
      );
      if (change != true || !mounted) return;
      final target = active
          ? launcherIcons.choices.firstWhere((icon) => icon.id == 'write')
          : dragon;
      await launcherIcons.select(target);
    } on PlatformException {
      if (mounted) {
        context.showMessage(message: 'Could not change the app icon.'.tl);
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return ValueListenableBuilder(
      valueListenable: launcherIcons,
      builder: (context, icon, _) {
        final mark = Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: const BorderRadius.all(Radius.circular(16))
                .copyWith(bottomRight: const Radius.circular(5)),
          ),
          child: icon == null
              ? Icon(
                  Icons.auto_stories_rounded,
                  size: 23,
                  color: colors.onPrimary,
                )
              : Image.memory(
                  icon.mask,
                  color: colors.onPrimary,
                  gaplessPlayback: true,
                ),
        );
        if (!launcherIcons.hasDragon) {
          return SizedBox.square(dimension: 48, child: Center(child: mark));
        }
        return Semantics(
          label: App.name,
          button: true,
          value: _taps == 0 ? null : '$_taps / $_goal',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _tap,
            child: SizedBox.square(
              dimension: 48,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PressFeedback(scale: .84, child: mark),
                  if (_taps > 0)
                    Positioned(
                      bottom: 0,
                      child: Row(
                        children: [
                          for (var i = 0; i < _goal; i++)
                            Container(
                              width: 4,
                              height: 3,
                              margin: const EdgeInsets.symmetric(
                                horizontal: .7,
                              ),
                              decoration: ShapeDecoration(
                                color: i < _taps
                                    ? colors.primary
                                    : colors.outlineVariant,
                                shape: const StadiumBorder(),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DragonSheet extends StatelessWidget {
  const _DragonSheet(this.icon, this.active);
  final LauncherIcon icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'You found the White Dragon!'.tl,
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'She’s reading the same page as you.'.tl,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final themed in [false, true])
                  Expanded(
                    child: Column(
                      children: [
                        SizedBox.square(
                          dimension: 84,
                          child: themed
                              ? DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.primaryContainer,
                                  ),
                                  child: Image.memory(
                                    icon.mask,
                                    color: colors.onPrimaryContainer,
                                  ),
                                )
                              : Image.memory(icon.image),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          (themed ? 'Themed icon' : 'Color icon').tl,
                          style: text.labelLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const DragonCredit(),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)
                      .copyWith(bottomRight: const Radius.circular(6)),
                ),
              ),
              child: Text(
                (active ? 'Restore Co-author' : 'Use White Dragon').tl,
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text((active ? 'Close' : 'Not now').tl),
            ),
          ],
        ),
      ),
    );
  }
}

class DragonCredit extends StatelessWidget {
  const DragonCredit({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextButton.icon(
          icon: const Icon(Icons.open_in_new_rounded, size: 17),
          onPressed: () async {
            const source = 'https://www.bilibili.com/opus/1238613841710940181';
            try {
              if (await launchUrlString(source)) return;
            } on PlatformException {
              // Keep the original link available without a URL handler.
            }
            if (context.mounted) context.showMessage(message: source);
          },
          label: Text(
            'Character design · ZipZipPipe'.tl,
            textAlign: TextAlign.center,
          ),
        ),
        Text(
          'White Dragon · AI-assisted adaptation · Non-commercial use only'.tl,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
