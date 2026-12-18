import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final taps = <LibraryEntry>[];
  final pulses = <Object?>[];
  const hold = [
    'HapticFeedbackType.selectionClick',
    'HapticFeedbackType.mediumImpact',
  ];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(AppTranslation.init);
  setUp(() {
    appdata.settings['language'] = 'zh-CN';
    appdata.settings['hapticFeedback'] = true;
    taps.clear();
    pulses.clear();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') pulses.add(call.arguments);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    appdata.settings['hapticFeedback'] = true;
  });

  Future<void> show(
    WidgetTester tester, {
    bool reduced = false,
    int updates = 3,
  }) async {
    final counts = [0, 83, updates, 12345];
    await tester.pumpWidget(
      MaterialApp(
        theme: readerTheme(brightness: Brightness.dark, primary: Colors.blue),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: SizedBox(
              width: 296,
              height: 109,
              child: LibraryStrip(
                start: 0,
                stampSize: 36,
                children: [
                  for (final entry in LibraryEntry.values)
                    LibraryShortcut(
                      entry,
                      () => taps.add(entry),
                      count: counts[entry.index],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder icon(LibraryEntry entry) => find.byIcon(entry.icon);

  testWidgets('theme tap and hold give separate haptics and respect mute', (
    tester,
  ) async {
    final modes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: readerTheme(brightness: Brightness.dark, primary: Colors.blue),
        home: Material(
          child: Center(
            child: HomeThemeButton(mode: 'system', onChanged: modes.add),
          ),
        ),
      ),
    );
    final button = find.byType(HomeThemeButton);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(modes, ['light']);
    expect(pulses, ['HapticFeedbackType.selectionClick']);
    pulses.clear();
    await tester.longPress(button);
    await tester.pumpAndSettle();
    expect(modes, ['light']);
    expect(pulses, hold);
    pulses.clear();
    appdata.settings['hapticFeedback'] = false;
    await tester.tap(find.text('Dark'.tl));
    await tester.pumpAndSettle();
    expect(modes, ['light', 'dark']);
    expect(pulses, isEmpty);
  });

  testWidgets(
    'source names expand on hold and the compact balloon is one target',
    (tester) async {
      var opens = 0;
      const names = ['晨星漫画', '云上书架', '山海绘本', '蓝色星球'];
      Future<void> showSources({bool reduced = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 640),
                  disableAnimations: reduced,
                ),
                child: Center(
                  child: SizedBox(
                    width: 296,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SourceShortcut(
                        names: names,
                        updates: 0,
                        onTap: () => opens++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showSources();
      final source = find.byType(SourceShortcut);
      final title = find.text('Comic Source'.tl);
      final origin = tester.getTopLeft(title);
      final bounds = tester.getRect(source);
      expect(bounds.width, lessThanOrEqualTo(296 * .82));
      expect(find.text('4'), findsOneWidget);
      expect(find.text(names.take(2).join(' · ')), findsOneWidget);
      final finger = await tester.startGesture(tester.getCenter(title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(title), isNot(origin));
      expect(tester.getRect(source), bounds);
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(title), origin);
      expect(pulses, isEmpty);
      final held = await tester.startGesture(tester.getCenter(title));
      await tester.pump(const Duration(milliseconds: 500));
      expect(pulses, [hold.first]);
      await tester.pump(const Duration(milliseconds: 60));
      expect(pulses, [hold.first]);
      await tester.pump(const Duration(milliseconds: 60));
      expect(pulses, hold);
      await held.up();
      await tester.pumpAndSettle();
      for (final name in names) {
        expect(find.text(name), findsOneWidget);
      }
      expect(opens, 0);
      expect(pulses, hold);
      pulses.clear();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(pulses, ['HapticFeedbackType.lightImpact']);

      await showSources(reduced: true);
      final tap = await tester.startGesture(tester.getCenter(title));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(title), origin);
      await tap.up();
      await tester.pumpAndSettle();
      expect(opens, 2);
      pulses.clear();
      appdata.settings['hapticFeedback'] = false;
      await tester.longPress(title);
      await tester.pumpAndSettle();
      expect(find.text(names.last), findsOneWidget);
      expect(pulses, isEmpty);
      expect(opens, 2);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('each panel is one target with a full accessible count', (
    tester,
  ) async {
    await show(tester);
    expect(find.text('0'), findsNothing);
    for (final (i, count) in [0, 83, 3, 12345].indexed) {
      final entry = LibraryEntry.values[i];
      final cell = find.byType(LibraryShortcut).at(i);
      final semantics = tester.getSemantics(cell);
      expect(semantics.label, entry.title.tl);
      expect(semantics.value, '$count');
      if (count > 0) {
        expect(
          tester.getBottomLeft(find.text('$count')).dy,
          lessThan(tester.getTopLeft(icon(entry)).dy),
        );
      }
      await tester.tap(i.isEven ? icon(entry) : find.text(entry.title.tl));
      await tester.pumpAndSettle();
    }
    expect(taps, LibraryEntry.values);
    expect(pulses, List.filled(4, 'HapticFeedbackType.lightImpact'));
    await show(tester, updates: 0);
    expect(find.text('3'), findsNothing);
    expect(find.text('0'), findsNothing);
  });

  testWidgets(
    'press moves only the selected artwork, cancellation stays silent',
    (tester) async {
      await show(tester);
      final bell = icon(LibraryEntry.updates);
      final label = find.text('Follow Updates'.tl);
      final origin = tester.getTopLeft(bell);
      final anchor = tester.getTopLeft(label);
      final other = tester.getTopLeft(icon(LibraryEntry.images));
      final finger = await tester.startGesture(tester.getCenter(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(tester.getTopLeft(bell), isNot(origin));
      expect(tester.getTopLeft(label), anchor);
      expect(tester.getTopLeft(icon(LibraryEntry.images)), other);
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bell), origin);
      await tester.drag(label, const Offset(0, -90));
      await tester.pumpAndSettle();
      expect(taps, isEmpty);
      expect(pulses, isEmpty);
      await tester.tap(find.text('3'));
      expect(taps, [LibraryEntry.updates]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(tester.getTopLeft(bell), isNot(origin));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bell), origin);
      expect(pulses, hasLength(1));
    },
  );

  testWidgets('reduced motion and muted haptics leave tap actions working', (
    tester,
  ) async {
    appdata.settings['hapticFeedback'] = false;
    await show(tester, reduced: true);
    final clock = icon(LibraryEntry.history);
    final before = tester.getTopLeft(clock);
    final finger = await tester.startGesture(tester.getCenter(clock));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(clock), before);
    await finger.up();
    await tester.pumpAndSettle();
    expect(taps, [LibraryEntry.history]);
    expect(pulses, isEmpty);
  });
}
