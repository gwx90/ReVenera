part of 'components.dart';

/// A fan of comics and a speech balloon share one tap target.
class SourceShortcut extends StatelessWidget {
  const SourceShortcut({
    super.key,
    required this.names,
    required this.updates,
    required this.onTap,
  });

  static const height = 54.0;
  final List<String> names;
  final int updates;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fontSize = MediaQuery.textScalerOf(context).scale(16);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final shortcut = Semantics(
      button: true,
      child: InkWell(
        onTap: AppHaptics.withTap(onTap),
        splashFactory: NoSplash.splashFactory,
        highlightColor: reduced ? null : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        enableFeedback: false,
        child: PressFeedback(
          transform: (_, press, label) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: const Size(42, height),
                painter: _Volumes(press, colors),
              ),
              Flexible(child: _balloon(colors, label, press, rtl)),
            ],
          ),
          child: AnimatedSize(
            alignment: AlignmentDirectional.centerStart,
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: _label(context),
          ),
        ),
      ),
    );

    // The row reserves space for the theme button and its touch target.
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 112 + fontSize * 9),
      child: names.isEmpty
          ? shortcut
          : RawTooltip(
              semanticsTooltip: names.join(' · '),
              enableFeedback: false,
              onTriggered: AppHaptics.longPress,
              hoverDelay: const Duration(milliseconds: 450),
              touchDelay: const Duration(seconds: 3),
              positionDelegate: (box) => positionDependentBox(
                size: box.overlaySize,
                childSize: box.tooltipSize,
                target: box.target,
                verticalOffset: box.targetSize.height / 2 + 6,
                preferBelow: true,
                margin: 12,
              ),
              tooltipBuilder: (context, animation) => FadeTransition(
                opacity: animation,
                child: _namesPreview(context),
              ),
              child: shortcut,
            ),
    );
  }

  Widget _namesPreview(BuildContext context) {
    final colors = context.colorScheme;
    final size = MediaQuery.sizeOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.min(264, size.width * .8),
        maxHeight: size.height * .35,
      ),
      child: Material(
        color: colors.surfaceContainerHigh,
        elevation: 4,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final name in names)
                Container(
                  decoration: ShapeDecoration(
                    color: colors.tertiaryContainer,
                    shape: const StadiumBorder(),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    name,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context) {
    final colors = context.colorScheme;
    final text = Theme.of(context).textTheme;
    final detail = names.isEmpty
        ? '${'Venera Original'.tl} · ${'Community'.tl}'
        : updates > 0
        ? '@c updates'.tlParams({'c': updates})
        : names.take(2).join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'Comic Source'.tl,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (names.isNotEmpty) ...[
              const SizedBox(width: 7),
              Badge(
                backgroundColor: colors.tertiary,
                textColor: colors.onTertiary,
                largeSize: 18,
                textStyle: text.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                label: Text('${names.length}'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(
            color: updates > 0 ? colors.tertiary : colors.onSurfaceVariant,
            fontWeight: updates > 0 ? FontWeight.w700 : null,
          ),
        ),
      ],
    );
  }

  Widget _balloon(ColorScheme colors, Widget label, double press, bool rtl) {
    final shift = rtl ? -press : press;
    final fill = Color.lerp(
      colors.surfaceContainer,
      colors.tertiary,
      .14 + .09 * press,
    )!;
    return Transform.translate(
      offset: Offset(4 * shift, 0),
      child: Transform.scale(
        scale: 1 - .045 * press,
        child: CustomPaint(
          painter: _Balloon(fill, press, rtl),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 7, 13, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: label),
                const SizedBox(width: 12),
                Transform.translate(
                  offset: Offset(3 * shift, 0),
                  child: Icon(
                    names.isEmpty
                        ? Icons.add_rounded
                        : Icons.arrow_forward_rounded,
                    size: 20,
                    color: colors.tertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Balloon extends CustomPainter {
  const _Balloon(this.fill, this.press, this.rtl);
  final Color fill;
  final double press;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final body = Rect.fromLTWH(7, 0, size.width - 7, size.height);
    final radius = Radius.circular(19 - 8 * press);
    final y = size.height * .58;
    final tail = Path()
      ..moveTo(14, y - 12)
      ..quadraticBezierTo(8, y - 3, 1, y + 2)
      ..quadraticBezierTo(-1, y + 4, 2, y + 4)
      ..quadraticBezierTo(8, y + 5, 14, y + 3)
      ..close();
    final paint = Paint()..color = fill;
    canvas.drawRRect(RRect.fromRectAndRadius(body, radius), paint);
    canvas.drawPath(tail, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Balloon old) =>
      old.press != press || old.fill != fill || old.rtl != rtl;
}

class _Volumes extends CustomPainter {
  const _Volumes(this.press, this.colors);
  final double press;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final outline = Paint()
      ..color = colors.surfaceContainerLow
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final cover = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-13, -18, 26, 36),
      const Radius.circular(4),
    );
    void book(double dx, double dy, double angle, Color color) {
      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(angle);
      canvas.drawRRect(cover, paint..color = color);
      canvas.drawRRect(cover, outline);
      canvas.restore();
    }

    book(-4.6 - press * 3, -1, -.34 - press * .26, colors.secondaryContainer);
    book(.5, -2 - press * 1.8, -.09 - press * .16, colors.primary);
    canvas.translate(5.8 + press * 1.7, 1.4 - press * 1.3);
    canvas.rotate(.17 + .15 * press);
    final edge = colors.onTertiary;
    canvas.drawRRect(cover, paint..color = colors.tertiary);
    canvas.drawRRect(cover, outline);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-10, 12, 22, 3.4),
        const Radius.circular(2),
      ),
      paint..color = edge,
    );
    canvas.drawLine(
      const Offset(-8.6, -17),
      const Offset(-8.6, 10),
      Paint()
        ..color = edge.withValues(alpha: .35)
        ..strokeWidth = 1.2,
    );
    for (int y = 0; y < 4; y++) {
      for (int x = 0; x + y < 4; x++) {
        canvas.drawCircle(
          Offset(10.0 - x * 2.5, -14.0 + y * 2.5),
          .9 - .16 * (x + y),
          paint..color = edge.withValues(alpha: .36),
        );
      }
    }
    final bolt = Path()
      ..moveTo(3, -11)
      ..lineTo(-5.6, .2)
      ..lineTo(.4, .2)
      ..lineTo(-1, 7.6)
      ..lineTo(8.5, -4)
      ..lineTo(2, -4)
      ..close();
    canvas.drawPath(bolt, paint..color = edge);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Volumes old) =>
      old.colors != colors || old.press != press;
}
