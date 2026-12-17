import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

// Exercise the plugin's public channel. Android returns five tonal ramps
// (primary, secondary, tertiary, neutral and neutral variant).
void mockColors({bool palette = false, Color? accent}) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, (call) async {
    if (call.method == DynamicColorPlugin.accentColorMethodName) {
      return accent?.toARGB32();
    }
    if (!palette || call.method != DynamicColorPlugin.methodName) return null;
    return Int64List.fromList([
      for (final hue in [120.0, 150.0, 215.0, 170.0, 185.0])
        for (final tone in [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 99, 100])
          HSLColor.fromAHSL(1, hue, .45, tone / 100).toColor().toARGB32(),
    ]);
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Monet retains both system palettes and fills the M3 surface roles',
    () async {
      mockColors(palette: true);
      final system = (await DynamicColorPlugin.getCorePalette())!;
      final palette = (await loadSystemPalette())!;
      for (final scheme in [palette.light, palette.dark]) {
        final original = system.toColorScheme(brightness: scheme.brightness);
        final theme = readerTheme(
          brightness: scheme.brightness,
          primary: Colors.purple,
          systemScheme: scheme,
        );
        expect(theme.textTheme.titleMediumEmphasized, isNotNull);
        expect([
          theme.filledButtonTheme.variant,
          theme.elevatedButtonTheme.variant,
          theme.outlinedButtonTheme.variant,
          theme.textButtonTheme.variant,
          theme.floatingActionButtonTheme.variant,
        ], everyElement(StyleVariant.material3Expressive));
        expect(theme.colorScheme.primary, original.primary);
        expect(theme.colorScheme.tertiary, original.tertiary);
        expect(
          theme.colorScheme.secondaryContainer,
          original.secondaryContainer,
        );
        expect(
          theme.colorScheme.surfaceContainerHighest,
          isNot(theme.colorScheme.surfaceContainerLow),
        );
      }
      expect(palette.light.primary, isNot(palette.dark.primary));
    },
  );

  test('a platform accent works without an Android palette', () async {
    mockColors(accent: Colors.orange);
    final palette = (await loadSystemPalette())!;
    expect(
      palette.light.primary,
      ColorScheme.fromSeed(seedColor: Colors.orange).primary,
    );
    expect(palette.dark.brightness, Brightness.dark);
  });

  test(
    'no dynamic color on legacy devices leaves the manual fallback intact',
    () async {
      mockColors();
      expect(await loadSystemPalette(), isNull);
    },
  );

  testWidgets('compact home search keeps its label or a named touch target', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var taps = 0;
    for (final (width, scale, labeled) in [
      (360.0, 1.0, true),
      (320.0, 1.0, true),
      (280.0, 1.0, false),
      (360.0, 2.0, false),
    ]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 640),
                textScaler: TextScaler.linear(scale),
              ),
              child: Center(
                child: HomeAction('Search', Icons.search_rounded, () => taps++),
              ),
            ),
          ),
        ),
      );
      final action = find.byType(HomeAction);
      final target = labeled ? find.text('Search') : find.byTooltip('Search');
      expect(target.hitTestable(), findsOneWidget);
      expect(tester.getSize(action).width, lessThan(width / 3));
      expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(taps, 4);
  });

  testWidgets(
    'floating tabs avoid extra press effects and support keyboard reselection',
    (tester) async {
      final calls = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: FloatingNavigation(
              items: [
                for (final label in ['Home', 'Library'])
                  PaneItemEntry(
                    label: label,
                    icon: Icons.star_border,
                    activeIcon: Icons.star,
                  ),
              ],
              selectedIndex: 0,
              onSelected: calls.add,
            ),
          ),
        ),
      );
      final home = find.text('Home');
      final origin = tester.getTopLeft(home);
      final touch = await tester.startGesture(tester.getCenter(home));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getTopLeft(home), origin);
      expect(calls, isEmpty);
      await touch.up();
      await tester.pumpAndSettle();
      expect(calls, [0]);

      final ink = tester.widget<InkWell>(
        find.ancestor(of: home, matching: find.byType(InkWell)),
      );
      expect(ink.splashFactory, NoSplash.splashFactory);
      expect(ink.highlightColor, Colors.transparent);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(home),
        isSemantics(
          isButton: true,
          isSelected: true,
          isFocused: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls, [0, 0]);
    },
  );

  testWidgets(
    'floating bar respects the gesture inset, snaps on drag, and leaves the rail unchanged',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 792);
      tester.view.padding = const FakeViewPadding(bottom: 24);
      addTearDown(tester.view.reset);
      var selected = 0;
      final calls = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: NaviPane(
              navigatorKey: GlobalKey<NavigatorState>(),
              observer: NaviObserver(),
              paneItems: [
                for (final label in [
                  'Home',
                  'Library',
                  'Explore',
                  'Categories',
                ])
                  PaneItemEntry(
                    label: label,
                    icon: Icons.star_border,
                    activeIcon: Icons.star,
                  ),
              ],
              paneActions: const [],
              onPageChanged: (i) {
                selected = i;
                calls.add(i);
              },
              pageBuilder: (i) => Text('Content $i'),
            ),
          ),
        ),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      appdata.settings['floatingBar'] = true;
      await tester.pumpAndSettle();
      final bar = find.byType(FloatingNavigation);
      expect(bar, findsOneWidget);
      expect(tester.getBottomLeft(bar).dy, 792);
      expect(
        tester.getBottomLeft(find.text('Home')).dy,
        lessThan(792 - 24 - 8),
      );
      expect(find.byType(NavigationBar), findsNothing);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Home')),
      );
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveTo(tester.getCenter(find.text('Categories')));
      await tester.pump();
      expect(calls, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, [3]);
      expect(find.text('Content 3'), findsOneWidget);
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(selected, 2);
      tester.view.physicalSize = const Size(900, 500);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(find.text('Content 2'), findsOneWidget);
      appdata.settings['floatingBar'] = false;
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Content 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('swatches press inside a stable ripple-free target', (
    tester,
  ) async {
    await tester.runAsync(AppTranslation.init);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppearanceSettings())),
    );
    final target = find.descendant(
      of: find.byTooltip('Purple'.tl),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(target), const Size.square(48));
    expect(
      tester.widget<InkWell>(target).splashFactory,
      NoSplash.splashFactory,
    );
    final swatch = find.descendant(
      of: target,
      matching: find.byType(AnimatedContainer),
    );
    final start = tester.getTopLeft(swatch);
    final gesture = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(swatch).dx, greaterThan(start.dx));
    expect(tester.getSize(target), const Size.square(48));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(swatch), start);
  });

  testWidgets(
    'a quick tap has a visible press and a full return without delaying activation',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: PressFeedback(
                child: FilledButton(
                  onPressed: () => taps++,
                  child: const Text('Import'),
                ),
              ),
            ),
          ),
        ),
      );
      final label = find.text('Import');
      final normal = tester.getTopLeft(label);
      await tester.tap(label);
      expect(taps, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(label).dx, greaterThan(normal.dx));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(label), normal);
    },
  );
}
