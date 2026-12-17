part of 'components.dart';

const _searchBloom = StarBorder(
  points: 8,
  innerRadiusRatio: .72,
  pointRounding: .78,
  valleyRounding: .21,
);

/// The home search shortcut shares the title row with Settings.
class HomeAction extends StatelessWidget {
  const HomeAction(this.title, this.icon, this.onTap, {super.key});

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final colors = context.colorScheme;
    final compact =
        width < 320 || MediaQuery.textScalerOf(context).scale(14) > 18;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final action = AppHaptics.withTap(onTap);
    if (compact) {
      return PressFeedback(
        scale: .9,
        child: IconButton.filled(
          tooltip: title,
          onPressed: action,
          style: IconButton.styleFrom(
            shape: _searchBloom,
            enableFeedback: false,
            splashFactory: NoSplash.splashFactory,
            highlightColor: reduced ? null : Colors.transparent,
          ),
          icon: Icon(icon, size: 21),
        ),
      );
    }
    return PressFeedback(
      transform: (_, press, label) => Transform.scale(
        scale: 1 - .06 * press,
        child: TextButton(
          onPressed: action,
          style:
              TextButton.styleFrom(
                minimumSize: const Size(48, 40),
                maximumSize: Size(width < 344 ? 74 : 108, 48),
                padding: EdgeInsets.symmetric(horizontal: width < 344 ? 8 : 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: const Radius.circular(20),
                    bottomEnd: const Radius.circular(20),
                    topEnd: Radius.circular(10 + 10 * press),
                    bottomStart: Radius.circular(10 + 10 * press),
                  ),
                ),
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                splashFactory: NoSplash.splashFactory,
                enableFeedback: false,
                animationDuration: Duration.zero,
              ).copyWith(
                overlayColor: reduced
                    ? null
                    : const WidgetStateProperty.fromMap({
                        WidgetState.pressed: Colors.transparent,
                      }),
              ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.rotate(angle: -.4 * press, child: Icon(icon, size: 21)),
              const SizedBox(width: 5),
              Flexible(child: label),
            ],
          ),
        ),
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(title)),
    );
  }
}
