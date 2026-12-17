part of 'components.dart';

enum LibraryEntry {
  history('History', Icons.history_rounded),
  local('Local', Icons.collections_bookmark_rounded),
  updates('Follow Updates', Icons.notifications_active_rounded),
  images('Image Favorites', Icons.photo_rounded);

  const LibraryEntry(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// A row of consecutive [LibraryEntry]s. Only the painted boundaries move,
/// so a finger near a seam can't change its tap target mid-gesture.
class LibraryStrip extends StatelessWidget {
  const LibraryStrip({
    super.key,
    required this.start,
    required this.stampSize,
    required this.children,
  });

  final int start;
  final double stampSize;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: LayoutBuilder(
        builder: (context, box) => PressFeedback(
          transform: (origin, press, row) {
            final x = rtl ? box.maxWidth - origin.dx : origin.dx;
            final index = (x * children.length / math.max(box.maxWidth, 1))
                .floor()
                .clamp(0, children.length - 1);
            return CustomPaint(
              painter: _ComicPanels(
                colors,
                start,
                children.length,
                index,
                press,
                rtl,
              ),
              child: _StripPress(
                entry: LibraryEntry.values[start + index],
                press: press,
                size: stampSize,
                child: row,
              ),
            );
          },
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final child in children) Expanded(child: child)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Share one spring across the strip without rebuilding the other buttons.
class _StripPress extends InheritedModel<LibraryEntry> {
  const _StripPress({
    required this.entry,
    required this.press,
    required this.size,
    required super.child,
  });

  final LibraryEntry entry;
  final double press;
  final double size;

  @override
  bool updateShouldNotify(_StripPress old) =>
      entry != old.entry || press != old.press || size != old.size;

  @override
  bool updateShouldNotifyDependent(
    _StripPress old,
    Set<LibraryEntry> entries,
  ) =>
      size != old.size ||
      entries.contains(entry) ||
      entries.contains(old.entry);
}

class _ComicPanels extends CustomPainter {
  const _ComicPanels(
    this.colors,
    this.start,
    this.columns,
    this.active,
    this.press,
    this.rtl,
  );

  final ColorScheme colors;
  final int start, columns, active;
  final double press;
  final bool rtl;

  // Reuse the same halftone in each corner throughout the animation.
  static final _dots = _halftone();

  static Path _halftone() {
    final dots = Path();
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x + y < 8; x++) {
        final dx = x * 7.0 + (y.isEven ? 0 : 3.5);
        dots.addOval(
          Rect.fromCircle(
            center: Offset(dx, y * 6.0 + 2),
            radius: 1.6 - .18 * (x + y),
          ),
        );
      }
    }
    return dots;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final w = size.width / columns;
    final h = size.height;
    final slant = math.min(w * .065, 6.0);
    // A touched panel straightens and pushes its two gutters outwards.
    double seam(int i, double direction) {
      if (i == 0 || i == columns) return 0;
      final rest = i.isOdd ? slant : -slant;
      if (i != active && i != active + 1) return rest * direction;
      return ui.lerpDouble(
        rest * direction,
        i == active ? -slant : slant,
        press,
      )!;
    }

    for (var i = 0; i < columns; i++) {
      final left = w * i + (i == 0 ? 0 : 2);
      final right = w * (i + 1) - (i == columns - 1 ? 0 : 2);
      final shape = Path()
        ..moveTo(left + seam(i, 1), 0)
        ..lineTo(right + seam(i + 1, 1), 0)
        ..lineTo(right + seam(i + 1, -1), h)
        ..lineTo(left + seam(i, -1), h)
        ..close();
      final tone = start + i == LibraryEntry.updates.index
          ? colors.tertiary
          : colors.primary;
      final tint = i.isEven ? .13 : .04;
      final base = Color.lerp(
        colors.surfaceContainer,
        tone,
        tint + (i == active ? .10 * press : 0),
      )!;
      canvas.drawPath(shape, Paint()..color = base);
      canvas.save();
      canvas.clipPath(shape);
      canvas.translate(left - slant, 0);
      canvas.drawPath(_dots, Paint()..color = tone.withValues(alpha: .26));
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ComicPanels old) =>
      colors != old.colors ||
      start != old.start ||
      columns != old.columns ||
      press != old.press ||
      active != old.active ||
      rtl != old.rtl;
}

class LibraryShortcut extends StatelessWidget {
  const LibraryShortcut(
    this.entry,
    this.onTap, {
    super.key,
    required this.count,
  });

  final LibraryEntry entry;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final text = Theme.of(context).textTheme;
    final updated = entry == LibraryEntry.updates && count > 0;
    final strip = InheritedModel.inheritFrom<_StripPress>(
      context,
      aspect: entry,
    )!;
    final (paper, ink) = switch (entry) {
      LibraryEntry.history => (colors.primary, colors.onPrimary),
      LibraryEntry.local => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      LibraryEntry.updates when updated => (colors.tertiary, colors.onTertiary),
      LibraryEntry.updates => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      LibraryEntry.images => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
    };
    return Semantics(
      button: true,
      value: '$count',
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: MediaQuery.disableAnimationsOf(context)
            ? null
            : Colors.transparent,
        enableFeedback: false,
        onTap: AppHaptics.withTap(onTap),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Column(
              children: [
                const SizedBox(height: 28),
                _stamp(
                  strip.size,
                  paper,
                  ink,
                  entry == strip.entry ? strip.press : 0,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      entry.title.tl,
                      textAlign: TextAlign.center,
                      style: text.labelLarge?.copyWith(height: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            if (count > 0)
              PositionedDirectional(
                top: 6,
                end: 11,
                height: 18,
                child: ExcludeSemantics(
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 19,
                      maxWidth: 46,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: ShapeDecoration(
                      color: updated
                          ? colors.tertiary
                          : colors.surfaceContainerLowest,
                      shape: const StadiumBorder(),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$count',
                        style: text.labelMedium?.copyWith(
                          color: updated ? colors.onTertiary : colors.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stamp(double side, Color paper, Color ink, double press) {
    final t = press.clamp(0.0, 1.0);
    final (shape, tilt, angle) = switch (entry) {
      LibraryEntry.history => (
        StarBorder(
          points: 10,
          innerRadiusRatio: .80 + .15 * t,
          pointRounding: .75,
          valleyRounding: .24,
        ),
        -.30 * press,
        -.72 * press,
      ),
      LibraryEntry.local => (
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            side * (.14 + .36 * t),
          ).copyWith(topRight: Radius.circular(side * .5)),
        ),
        -.10 + .20 * press,
        -.10 + .20 * press,
      ),
      LibraryEntry.updates => (
        StarBorder(
          points: 4,
          rotation: 45,
          innerRadiusRatio: .49 + .21 * t,
          pointRounding: .78,
          valleyRounding: .21,
        ),
        .20 * press,
        .35 * press,
      ),
      LibraryEntry.images => (
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(side * (.29 + .21 * t)),
        ),
        .18 - .30 * press,
        .18 - .30 * press,
      ),
    };
    return Transform.scale(
      scale: (entry == LibraryEntry.updates ? 1.12 : 1.0) - .09 * press,
      child: Transform.rotate(
        angle: tilt,
        child: Container(
          width: side,
          height: side,
          alignment: Alignment.center,
          decoration: ShapeDecoration(shape: shape, color: paper),
          child: Transform.rotate(
            angle: angle - tilt,
            alignment: entry == LibraryEntry.updates
                ? const Alignment(0, -.5)
                : Alignment.center,
            child: Icon(entry.icon, color: ink, size: side * .59),
          ),
        ),
      ),
    );
  }
}
