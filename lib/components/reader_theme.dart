import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';

const themeSeeds = <String, Color>{
  'purple': Color(0xff6750a4),
  'blue': Color(0xff2765c6),
  'cyan': Color(0xff00889f),
  'green': Color(0xff24854a),
  'yellow': Color(0xffd4a51d),
  'orange': Color(0xffde651d),
  'red': Color(0xffc43137),
  'pink': Color(0xffc94581),
};

typedef SystemPalette = ({ColorScheme light, ColorScheme dark});

/// Preserve the system's accent pairs and use its neutral ramp for surfaces.
Future<SystemPalette?> loadSystemPalette() async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) {
      ColorScheme scheme(Brightness brightness) {
        final dark = brightness == Brightness.dark;
        Color neutral(int tone) => Color(palette.neutral.get(tone));
        return palette
            .toColorScheme(brightness: brightness)
            .copyWith(
              surface: neutral(dark ? 6 : 98),
              surfaceBright: neutral(dark ? 24 : 98),
              surfaceDim: neutral(dark ? 6 : 87),
              surfaceContainerLowest: neutral(dark ? 4 : 100),
              surfaceContainerLow: neutral(dark ? 10 : 96),
              surfaceContainer: neutral(dark ? 12 : 94),
              surfaceContainerHigh: neutral(dark ? 17 : 92),
              surfaceContainerHighest: neutral(dark ? 22 : 90),
            );
      }

      return (light: scheme(Brightness.light), dark: scheme(Brightness.dark));
    }
  } on PlatformException {
    // Platforms without Android palettes may still supply an accent.
  }
  try {
    final accent = await DynamicColorPlugin.getAccentColor();
    if (accent == null) return null;
    return (
      light: ColorScheme.fromSeed(seedColor: accent),
      dark: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ),
    );
  } on PlatformException {
    return null;
  }
}

/// Keep all surfaces, navigation and content in the same dynamic palette.
ThemeData readerTheme({
  required Brightness brightness,
  required Color primary,
  ColorScheme? systemScheme,
  bool useCjkFallbacks = false,
}) {
  assert(systemScheme == null || systemScheme.brightness == brightness);
  final colors =
      systemScheme ??
      SeedColorScheme.fromSeeds(
        primaryKey: primary,
        brightness: brightness,
        tones: FlexTones.vividBackground(brightness),
      );
  const expressive = StyleVariant.material3Expressive;
  final theme = ThemeData(
    typography: Typography.material2025(
      platform: defaultTargetPlatform,
      colorScheme: colors,
    ),
    useMaterial3: true,
    splashFactory: AppHaptics.supported ? const HapticSplashFactory() : null,
    colorScheme: colors,
    fontFamily: useCjkFallbacks ? 'Noto Sans CJK' : null,
    fontFamilyFallback: useCjkFallbacks
        ? const [
            'Segoe UI',
            'Noto Sans SC',
            'Noto Sans TC',
            'Noto Sans',
            'Microsoft YaHei',
            'PingFang SC',
            'Arial',
            'sans-serif',
          ]
        : null,
  );
  final type = theme.textTheme;
  const rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(24)),
  );
  const field = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(18)),
    borderSide: BorderSide.none,
  );
  return theme.copyWith(
    textTheme: type.copyWith(
      labelLarge: type.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      headlineMedium: type.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
      titleLarge: type.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: type.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      elevation: 0,
      indicatorColor: colors.secondaryContainer,
      indicatorShape: const StadiumBorder(),
      labelPadding: const EdgeInsets.only(top: 4),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.onSecondaryContainer
              : colors.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.selected);
        return type.labelMedium?.copyWith(
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? colors.onSurface : colors.onSurfaceVariant,
        );
      }),
    ),
    filledButtonTheme: const FilledButtonThemeData(variant: expressive),
    elevatedButtonTheme: const ElevatedButtonThemeData(variant: expressive),
    outlinedButtonTheme: const OutlinedButtonThemeData(variant: expressive),
    textButtonTheme: const TextButtonThemeData(variant: expressive),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainerHigh,
      border: field,
      focusedBorder: field.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceContainer,
      shape: rounded,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerHigh,
      elevation: 0,
      shape: rounded,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      variant: expressive,
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.primary,
      linearTrackColor: colors.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
    ),
  );
}
