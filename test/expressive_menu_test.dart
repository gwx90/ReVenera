import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  final colors = ColorScheme.fromSeed(
    seedColor: Colors.teal,
    brightness: Brightness.dark,
  );

  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(colorScheme: colors),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('opens a themed choice group and returns the tapped index', (
    tester,
  ) async {
    final results = <int>[];
    await tester.pumpWidget(
      host(
        Select(
          current: 'First',
          values: const ['First', 'Same', 'Same'],
          onTap: results.add,
        ),
      ),
    );
    final target = tester.getRect(find.byType(Select));
    expect(target.height, greaterThanOrEqualTo(48));
    await tester.tapAt(target.topCenter + const Offset(0, 1));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
      .5,
    );
    final check = find.byIcon(Icons.check_rounded);
    expect(check, findsOneWidget);
    expect(
      tester
          .widget<Material>(
            find.ancestor(of: check, matching: find.byType(Material)).first,
          )
          .color,
      colors.secondaryContainer,
    );
    await tester.tap(find.text('Same').last);
    await tester.pumpAndSettle();
    expect(results, [2]);
    expect(check, findsNothing);
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
      0,
    );
  });

  testWidgets(
    'choosing a theme keeps the closing popup in its original colors',
    (tester) async {
      final dark = ThemeData(colorScheme: colors);
      final light = ThemeData.light();
      final theme = ValueNotifier(dark);
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeData>(
          valueListenable: theme,
          builder: (_, value, child) => MaterialApp(
            theme: value,
            themeAnimationStyle: AnimationStyle.noAnimation,
            home: child,
          ),
          child: Scaffold(
            body: Center(
              child: Select(
                current: 'Dark',
                values: const ['Dark', 'Light'],
                onTap: (_) => theme.value = light,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(Select));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        Theme.of(tester.element(find.byType(Select))).brightness,
        Brightness.light,
      );
      final row = find
          .ancestor(of: find.text('Light'), matching: find.byType(Material))
          .first;
      expect(tester.widget<Material>(row).color, colors.surfaceContainerHigh);
      await tester.pumpAndSettle();
      expect(find.text('Light'), findsNothing);
    },
  );

  testWidgets('outside tap, Escape and back dismiss without a selection', (
    tester,
  ) async {
    final results = <int>[];
    await tester.pumpWidget(
      host(Select(current: null, values: const ['Option'], onTap: results.add)),
    );
    for (final dismiss in <Future<void> Function()>[
      () => tester.tapAt(const Offset(10, 10)),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.binding.handlePopRoute(),
    ]) {
      await tester.tap(find.byType(Select));
      await tester.pumpAndSettle();
      expect(find.text('Option'), findsOneWidget);
      await dismiss();
      await tester.pumpAndSettle();
      expect(find.text('Option'), findsNothing);
      expect(results, isEmpty);
    }
  });

  testWidgets(
    'action menus keep icons, destructive colors and single dispatch near the edge',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(300, 350));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final calls = <int>[];
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              child: const Text('Actions'),
              onPressed: () => showMenuX(context, const Offset(295, 340), [
                MenuEntry(
                  text: 'Details',
                  icon: Icons.info,
                  onClick: () => calls.add(1),
                ),
                MenuEntry(
                  text: 'Remove',
                  icon: Icons.delete,
                  color: colors.error,
                  onClick: () => calls.add(2),
                ),
              ]),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Actions'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Icon>(find.byIcon(Icons.delete)).color,
        colors.error,
      );
      expect(find.text('Details').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(calls, [2]);
      expect(find.text('Details'), findsNothing);
    },
  );

  testWidgets(
    'narrow viewport scrolls to the selected row and allows scrolling back',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(224, 310));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final values = List.generate(
        30,
        (i) => 'Option $i with a long translated label',
      );
      final results = <int>[];
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 125,
            child: Select(
              current: values.last,
              values: values,
              onTap: results.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(Select));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded).hitTestable(), findsOneWidget);
      await tester.scrollUntilVisible(find.text(values.first), -200);
      await tester.pumpAndSettle();
      await tester.tap(find.text(values.first));
      await tester.pumpAndSettle();
      expect(results, [0]);
    },
  );

  testWidgets(
    'selected semantics and keyboard navigation follow the active row',
    (tester) async {
      final results = <int>[];
      await tester.pumpWidget(
        host(
          Select(
            current: 'First',
            values: const ['First', 'Next'],
            onTap: results.add,
          ),
        ),
      );
      await tester.tap(find.byType(Select));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('First').last),
        isSemantics(isSelected: true),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(results, [1]);
    },
  );

  for (final width in [240.0, 550.0]) {
    testWidgets('settings at width $width open the same choice menu', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: width,
            child: const SelectSetting(
              title: 'A long translated language setting title',
              settingKey: 'language',
              optionTranslation: {'system': 'System', 'en-US': 'English'},
            ),
          ),
        ),
      );
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('English'), findsNothing);
    });
  }
}
