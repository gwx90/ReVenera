part of 'components.dart';

/// A tap inverts the visible brightness, including when following the system.
/// Hold to choose an explicit preference or return to automatic switching.
class HomeThemeButton extends StatelessWidget {
  const HomeThemeButton({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final choices = {
      'system': 'Follow system'.tl,
      'light': 'Light'.tl,
      'dark': 'Dark'.tl,
    };
    return ExpressiveMenu(
      labels: choices.values.toList(),
      selectedIndex: choices.keys.toList().indexOf(mode),
      onSelected: (index) => onChanged(choices.keys.elementAt(index)),
      builder: (_, open) => Tooltip(
        triggerMode: TooltipTriggerMode.manual,
        message: dark ? 'Switch to light mode'.tl : 'Switch to dark mode'.tl,
        child: Semantics(
          onLongPressHint: 'Theme Mode'.tl,
          child: PressFeedback(
            scale: .90,
            child: IconButton.filledTonal(
              style: IconButton.styleFrom(
                backgroundColor: colors.tertiaryContainer,
                foregroundColor: colors.onTertiaryContainer,
                highlightColor: reduced ? null : Colors.transparent,
                animationDuration: Duration.zero,
                splashFactory: NoSplash.splashFactory,
                enableFeedback: false,
              ),
              onPressed: () {
                AppHaptics.select();
                onChanged(dark ? 'light' : 'dark');
              },
              onLongPress: () {
                AppHaptics.tap();
                open?.call();
              },
              icon: TweenAnimationBuilder<double>(
                tween: Tween(end: dark ? 0 : 1),
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 380),
                curve: Curves.easeInOutCubicEmphasized,
                builder: (context, moon, _) => CustomPaint(
                  size: const Size.square(24),
                  painter: _DayNightIcon(moon, colors.onTertiaryContainer),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sun grows into the moon's disc as its rays fold in. A moving cutout
/// forms the crescent without painting a second icon over the first.
class _DayNightIcon extends CustomPainter {
  const _DayNightIcon(this.moon, this.color);

  final double moon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    // Retract the rays before the disc overlaps them.
    if (moon < .5) {
      final rays = 1 - 2 * moon;
      canvas.save();
      canvas.rotate(moon * math.pi / 3);
      paint
        ..strokeWidth = 2.15 * rays
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 8; i++) {
        canvas.drawLine(
          const Offset(0, -7.7),
          Offset(0, -7.7 - 2.4 * rays),
          paint,
        );
        canvas.rotate(math.pi / 4);
      }
      canvas.restore();
    }
    final disc = Path()
      ..addOval(Rect.fromCircle(center: Offset.zero, radius: 5.45 + moon * 4));
    final shift = 13.0 - moon * 8.8;
    final shadow = Path()
      ..addOval(Rect.fromCircle(center: Offset(shift, -shift), radius: 8.4));
    canvas.drawPath(
      Path.combine(PathOperation.difference, disc, shadow),
      paint,
    );
    if (moon > .55) {
      final t = (moon - .55) / .45;
      canvas.translate(5.8, -5.8);
      canvas.scale(t);
      final star = Path()
        ..moveTo(0, -3.6)
        ..quadraticBezierTo(.65, -.65, 3.6, 0)
        ..quadraticBezierTo(.65, .65, 0, 3.6)
        ..quadraticBezierTo(-.65, .65, -3.6, 0)
        ..quadraticBezierTo(-.65, -.65, 0, -3.6);
      canvas.drawPath(star, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DayNightIcon old) =>
      moon != old.moon || color != old.color;
}
