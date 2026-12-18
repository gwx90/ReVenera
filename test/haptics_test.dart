import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  const tap = 'HapticFeedbackType.lightImpact';
  const select = 'HapticFeedbackType.selectionClick';
  final pulses = <String?>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    pulses.clear();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        pulses.add(call.arguments as String?);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    appdata.settings['hapticFeedback'] = true;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: readerTheme(brightness: Brightness.light, primary: Colors.blue),
        home: Material(child: child),
      ),
    );
    await tester.pump();
    expect(pulses, isEmpty);
  }

  testWidgets(
    'only completed taps give feedback, including wrapped and custom controls',
    (tester) async {
      var count = 0;
      void press() => count++;
      await show(
        tester,
        ListView(
          children: [
            HomeAction('History', Icons.history, press),
            PressFeedback(
              child: IconButton(
                icon: const Icon(Icons.search),
                onPressed: press,
              ),
            ),
            Button.filled(onPressed: press, child: const Text('Import')),
            FilledButton(onPressed: null, child: const Text('Disabled')),
            Button.filled(
              isLoading: true,
              onPressed: press,
              child: const Text('Loading'),
            ),
            const SizedBox(height: 1200),
          ],
        ),
      );
      for (final target in [
        find.text('History'),
        find.byIcon(Icons.search),
        find.text('Import'),
      ]) {
        await tester.tap(target);
        await tester.pump();
        expect(pulses, [tap]);
        pulses.clear();
      }
      await tester.tap(find.text('Disabled'));
      await tester.tap(find.byType(Button).last);
      final position = tester.getCenter(find.text('History'));
      final finger = await tester.startGesture(position);
      await tester.pump(const Duration(milliseconds: 120));
      await finger.cancel();
      await tester.dragFrom(position, const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 300));
      expect(count, 3);
      expect(pulses, isEmpty);
    },
  );

  testWidgets('a switch and its surrounding tile give one selection tick', (
    tester,
  ) async {
    await show(
      tester,
      SwitchListTile(
        title: const Text('Option'),
        value: false,
        onChanged: (_) => AppHaptics.select(),
      ),
    );
    await tester.tap(find.text('Option'));
    await tester.pumpAndSettle();
    expect(pulses, [select]);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(pulses, [select, select]);
    appdata.settings['hapticFeedback'] = false;
    await tester.tap(find.text('Option'));
    await tester.pumpAndSettle();
    expect(pulses, [select, select]);
  });

  testWidgets('ordinary ink keeps just the platform hold', (tester) async {
    await show(
      tester,
      InkWell(onTap: () {}, onLongPress: () {}, child: const Text('Hold')),
    );
    final pointer = await tester.startGesture(
      tester.getCenter(find.text('Hold')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 450));
    await pointer.up();
    await tester.pumpAndSettle();
    expect(pulses, [null]);
  });

  testWidgets('accepted holds emit one pair without extra ink feedback', (
    tester,
  ) async {
    var actions = 0;
    await show(
      tester,
      InkWell(
        enableFeedback: false,
        onTap: () {},
        onLongPress: AppHaptics.withLongPress(() => actions++),
        child: const Text('Hold'),
      ),
    );
    await tester.longPress(find.text('Hold'));
    await tester.pumpAndSettle();
    expect(actions, 1);
    expect(pulses, [select, 'HapticFeedbackType.mediumImpact']);
    expect(AppHaptics.withLongPress(null), isNull);

    pulses.clear();
    appdata.settings['hapticFeedback'] = false;
    await tester.longPress(find.text('Hold'));
    await tester.pumpAndSettle();
    expect(actions, 2);
    expect(pulses, isEmpty);
  });

  testWidgets('muting or a new action cancels a pending second pulse', (
    tester,
  ) async {
    AppHaptics.longPress();
    await tester.pump();
    expect(pulses, [select]);
    appdata.settings['hapticFeedback'] = false;
    await tester.pump(const Duration(milliseconds: 150));
    expect(pulses, [select]);

    appdata.settings['hapticFeedback'] = true;
    AppHaptics.longPress();
    await tester.pump();
    AppHaptics.tap();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(pulses, [select, select, tap]);
  });

  testWidgets('floating destinations and separate search pulse once', (
    tester,
  ) async {
    await show(
      tester,
      Center(
        child: FloatingNavigation(
          selectedIndex: 0,
          items: [
            for (final label in ['Home', 'Explore', 'Library'])
              PaneItemEntry(
                label: label,
                icon: Icons.book_outlined,
                activeIcon: Icons.book,
              ),
          ],
          onSelected: (_) {},
          searchAction: PaneActionEntry(
            label: 'Search',
            icon: Icons.search,
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Explore'));
    await tester.pump();
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(pulses, [select, tap]);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Home')),
    );
    await finger.moveBy(const Offset(32, 0));
    await finger.moveTo(tester.getCenter(find.text('Library')));
    await tester.pump();
    expect(pulses.length, 2);
    await finger.up();
    await tester.pumpAndSettle();
    expect(pulses, [select, tap, select]);
  });

  testWidgets('reader seek emits once per gesture, not once per page', (
    tester,
  ) async {
    await show(
      tester,
      Center(
        child: CustomSlider(
          min: 1,
          max: 400,
          value: 1,
          divisions: 399,
          onChanged: (_) {},
          focusNode: null,
        ),
      ),
    );
    final slider = find.byType(Slider);
    await tester.tap(slider);
    await tester.pump();
    expect(pulses, [select]);
    final drag = await tester.startGesture(tester.getCenter(slider));
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(14, 0));
      await tester.pump();
    }
    expect(pulses, [select]);
    await drag.up();
    await tester.pumpAndSettle();
    expect(pulses, [select, select]);
    final canceled = await tester.startGesture(tester.getCenter(slider));
    await tester.pump(const Duration(milliseconds: 150));
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(pulses, [select, select]);
  });

  testWidgets('scrolling a settings list from a slider stays quiet', (
    tester,
  ) async {
    await show(
      tester,
      ListView(
        children: [
          const SizedBox(height: 100),
          ExpressiveSlider(
            builder: (end) => Slider(
              value: .5,
              divisions: 10,
              onChanged: (_) {},
              onChangeEnd: end,
            ),
          ),
          const SizedBox(height: 1200),
        ],
      ),
    );
    final track = find.byType(Slider);
    await tester.tap(track);
    await tester.pumpAndSettle();
    expect(pulses, [select]);
    final scroll = await tester.startGesture(tester.getCenter(track));
    await tester.pump(const Duration(milliseconds: 120));
    await scroll.moveBy(const Offset(0, -30));
    await scroll.moveBy(const Offset(0, -40));
    await scroll.up();
    await tester.pumpAndSettle();
    expect(pulses, [select]);
  });

  testWidgets(
    'rapid taps stay distinct and disabling feedback silences both paths',
    (tester) async {
      var calls = 0;
      await show(
        tester,
        Column(
          children: [
            TextButton(onPressed: () => calls++, child: const Text('Tap')),
            Button.filled(
              onPressed: () => calls++,
              child: const Text('Custom'),
            ),
          ],
        ),
      );
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Tap'));
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(pulses, [tap, tap]);
      appdata.settings['hapticFeedback'] = false;
      await tester.tap(find.text('Tap'));
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(pulses, [tap, tap]);
      expect(calls, 4);
    },
  );

  testWidgets('iOS keeps Material ripple and light tap feedback', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await show(
        tester,
        IconButton(icon: const Icon(Icons.add), onPressed: () {}),
      );
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(pulses, [tap]);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('desktop stays silent', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await show(
      tester,
      IconButton(icon: const Icon(Icons.add), onPressed: AppHaptics.select),
    );
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(pulses, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });
}
