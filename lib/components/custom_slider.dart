import 'package:material_ui/material_ui.dart';

import 'haptics.dart';

SliderThemeData expressiveSliderTheme(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return SliderTheme.of(context).copyWith(
    trackHeight: 16,
    trackGap: 8,
    trackShape: const GappedSliderTrackShape(),
    thumbShape: const HandleThumbShape(),
    thumbSize: WidgetStateProperty.resolveWith(
      (states) => Size(states.contains(WidgetState.pressed) ? 2 : 4, 44),
    ),
    thumbColor: colors.primary,
    activeTrackColor: colors.primary,
    inactiveTrackColor: colors.secondaryContainer,
    activeTickMarkColor: colors.secondaryContainer,
    inactiveTickMarkColor: colors.primary,
    tickMarkShape: const _SliderTicks(),
  );
}

// Flutter skips overly dense ticks. Keep the gap clear during thumb motion too.
class _SliderTicks extends RoundSliderTickMarkShape {
  const _SliderTicks() : super(tickMarkRadius: 2);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    required bool isEnabled,
  }) {
    if ((center.dx - thumbCenter.dx).abs() <
        sliderTheme.trackGap! + tickMarkRadius!) {
      return;
    }
    super.paint(
      context,
      center,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      isEnabled: isEnabled,
    );
  }
}

/// Flutter ends a Slider interaction even when a scroll or a system gesture
/// cancels it. Only a pointer release followed by onChangeEnd earns a tick.
class ExpressiveSlider extends StatefulWidget {
  const ExpressiveSlider({super.key, required this.builder});

  final Slider Function(ValueChanged<double> onChangeEnd) builder;

  @override
  State<ExpressiveSlider> createState() => _ExpressiveSliderState();
}

class _ExpressiveSliderState extends State<ExpressiveSlider> {
  bool _released = false;

  void _onChangeEnd(double _) {
    if (_released) AppHaptics.select();
    _released = false;
  }

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: expressiveSliderTheme(context),
      child: Listener(
        onPointerDown: (_) => _released = false,
        onPointerUp: (_) => _released = true,
        child: widget.builder(_onChangeEnd),
      ),
    );
  }
}

/// The reading direction controls the track independently of the UI locale.
class CustomSlider extends StatelessWidget {
  const CustomSlider({
    required this.min,
    required this.max,
    required this.value,
    required this.divisions,
    required this.onChanged,
    required this.focusNode,
    this.reversed = false,
    super.key,
  });

  final double min;
  final double max;
  final double value;
  final int divisions;
  final ValueChanged<double> onChanged;
  final FocusNode? focusNode;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    if (max <= min) return const SizedBox(height: 48);
    return Directionality(
      textDirection: reversed ? TextDirection.rtl : TextDirection.ltr,
      child: ExpressiveSlider(
        builder: (onChangeEnd) => Slider(
          focusNode: focusNode,
          min: min,
          max: max,
          divisions: divisions,
          value: value,
          label: '${value.round()} / ${max.round()}',
          semanticFormatterCallback: (page) =>
              '${page.round()} / ${max.round()}',
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}
