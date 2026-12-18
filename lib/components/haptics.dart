import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/appdata.dart';

/// Feedback belongs to accepted actions, never raw pointer downs.
abstract final class AppHaptics {
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static void tap() => _queue(HapticFeedback.lightImpact);
  static void select() => _queue(HapticFeedback.selectionClick);
  static void longPress() => _queue(_twoPulses);

  static Timer? _secondPulse;

  static Future<void> _twoPulses() {
    // Start the interval at recognition, independently of platform latency.
    _secondPulse = Timer(const Duration(milliseconds: 90), () {
      _secondPulse = null;
      _queue(HapticFeedback.mediumImpact);
    });
    return HapticFeedback.selectionClick();
  }

  /// For controls using a GestureDetector or intentionally suppressing ink.
  static VoidCallback? withTap(VoidCallback? action) {
    if (action == null) return null;
    return () {
      tap();
      action();
    };
  }

  /// Disable the InkWell's built-in feedback when using this callback.
  static VoidCallback? withLongPress(VoidCallback? action) {
    if (action == null) return null;
    return () {
      longPress();
      action();
    };
  }

  static AsyncCallback? _pending;

  // A SwitchListTile can confirm both an ink tap and a value change. Prefer
  // the specific feedback and coalesce only this synchronous interaction.
  static void _queue(AsyncCallback effect) {
    if (!supported) return;
    _secondPulse?.cancel();
    _secondPulse = null;
    if (_pending == null) scheduleMicrotask(_play);
    if (_pending != _twoPulses) _pending = effect;
  }

  static Future<void> _play() async {
    final play = _pending!;
    _pending = null;
    if (appdata.settings['hapticFeedback'] != true) return;
    try {
      await play();
    } on MissingPluginException {
      // The host does not provide haptics.
    } on PlatformException {
      // An unavailable actuator must not interrupt the action.
    }
  }
}

/// Preserve Flutter's Material 3 ink animations. Canceled taps (including
/// scroll gestures) never confirm an ink feature.
class HapticSplashFactory extends InteractiveInkFeatureFactory {
  const HapticSplashFactory();

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    final create = defaultTargetPlatform == TargetPlatform.android
        ? _TapSparkle.new
        : _TapRipple.new;
    return create(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: onRemoved,
    );
  }
}

mixin _TapFeedback on InteractiveInkFeature {
  final _press = GestureBinding.instance.samplingClock.stopwatch()..start();

  @override
  void confirm() {
    // Long-press handlers own their feedback. A splash can start up to
    // kPressTimeout after pointer down.
    if (_press.elapsed < kLongPressTimeout - kPressTimeout) AppHaptics.tap();
    super.confirm();
  }
}

class _TapSparkle extends InkSparkle with _TapFeedback {
  _TapSparkle({
    required super.controller,
    required super.referenceBox,
    required super.position,
    required super.color,
    required super.textDirection,
    required super.containedInkWell,
    super.rectCallback,
    super.borderRadius,
    super.customBorder,
    super.radius,
    super.onRemoved,
  });
}

class _TapRipple extends InkRipple with _TapFeedback {
  _TapRipple({
    required super.controller,
    required super.referenceBox,
    required super.position,
    required super.color,
    required super.textDirection,
    required super.containedInkWell,
    super.rectCallback,
    super.borderRadius,
    super.customBorder,
    super.radius,
    super.onRemoved,
  });
}
