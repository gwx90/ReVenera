import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    appdata.settings['language'] = 'en-US';
  });

  test(
    'double tap honors comic, device and global overrides with zoom off',
    () {
      final settings = appdata.settings;
      final saved = {
        for (final key in [
          'deviceId',
          'comicSpecificSettings',
          'deviceSpecificSettings',
          'quickCollectImage',
          'enableDoubleTapToZoom',
        ])
          key: settings[key],
      };
      addTearDown(() => saved.forEach((key, value) => settings[key] = value));
      settings['deviceId'] = 'fixture';
      settings['comicSpecificSettings'] = <String, dynamic>{};
      settings['deviceSpecificSettings'] = <String, dynamic>{};
      settings['enableDoubleTapToZoom'] = false;
      settings['quickCollectImage'] = 'DoubleTap';
      ReaderDoubleTapAction action() =>
          ReaderDoubleTapAction.resolve('book', 'source');
      expect(action(), ReaderDoubleTapAction.collect);
      settings.setEnabledDeviceSpecificSettings(true);
      settings.setDeviceReaderSetting('quickCollectImage', 'Swipe');
      expect(action(), ReaderDoubleTapAction.none);
      settings.setEnabledComicSpecificSettings('book', 'source', true);
      settings.setReaderSetting(
        'book',
        'source',
        'quickCollectImage',
        'DoubleTap',
      );
      expect(action(), ReaderDoubleTapAction.collect);
      settings.setDeviceReaderSetting('enableDoubleTapToZoom', true);
      expect(action(), ReaderDoubleTapAction.collect);
      settings.setEnabledComicSpecificSettings('book', 'source', false);
      expect(action(), ReaderDoubleTapAction.zoom);
    },
  );

  test(
    'collection requires a dominant swipe across the current reading axis',
    () {
      for (final mode in ReaderMode.values) {
        final vertical = mode.key.endsWith('TopToBottom');
        expect(mode.isCollectionSwipe(const Offset(-160, 10)), vertical);
        expect(mode.isCollectionSwipe(const Offset(0, 170)), !vertical);
        expect(mode.isCollectionSwipe(const Offset(150, 150)), isFalse);
        expect(mode.isCollectionSwipe(Offset.zero), isFalse);
      }
    },
  );

  Widget frame(Widget child, Brightness brightness) => MaterialApp(
    theme: readerTheme(brightness: brightness, primary: Colors.indigo),
    home: MediaQuery(
      data: const MediaQueryData(
        textScaler: TextScaler.linear(2),
        disableAnimations: true,
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );

  for (final brightness in Brightness.values) {
    for (final reversed in [false, true]) {
      testWidgets('page controls at 280dp, $brightness, reversed=$reversed', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(280, 540);
        addTearDown(tester.view.reset);
        final pages = <int>[];
        await tester.pumpWidget(
          frame(
            ReaderPageControls(
              page: 6,
              maxPage: 11,
              reversed: reversed,
              onPage: pages.add,
            ),
            brightness,
          ),
        );
        expect(find.text('6 / 11'), findsOneWidget);
        await tester.tap(find.byTooltip('First page'.tl));
        await tester.tap(find.byTooltip('Last page'.tl));
        expect(pages, [1, 11]);
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          if (FocusManager.instance.primaryFocus?.context
                  ?.findAncestorWidgetOfExactType<Slider>() !=
              null) {
            break;
          }
        }
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<Slider>(),
          isNotNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(pages.last, reversed ? 5 : 7);
        await tester.pumpWidget(
          frame(
            ReaderPageControls(
              page: 1,
              maxPage: 1,
              reversed: reversed,
              onPage: pages.add,
              previous: () => pages.add(-1),
              next: () => pages.add(-2),
            ),
            brightness,
          ),
        );
        expect(find.byType(Slider), findsNothing);
        await tester.tap(find.byIcon(Icons.first_page));
        await tester.tap(find.byIcon(Icons.last_page));
        expect(pages.skip(3), reversed ? [-2, -1] : [-1, -2]);
        expect(find.byTooltip('Previous chapter'.tl), findsOneWidget);
        expect(find.byTooltip('Next chapter'.tl), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'image picker supports keyboard, explicit cancel and direct hit',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      addTearDown(tester.view.reset);
      final selections = <int?>[];
      await tester.pumpWidget(
        frame(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selections.add(
                  await showGeneralDialog<int>(
                    context: context,
                    pageBuilder: (_, _, _) =>
                        ReaderImagePicker(start: 4, end: 6, imageAt: (_) => 5),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
          Brightness.dark,
        ),
      );
      for (final method in ['key', 'cancel', 'direct', 'button']) {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        switch (method) {
          case 'key':
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          case 'cancel':
            await tester.tap(find.text('Cancel'.tl));
          case 'direct':
            await tester.tapAt(const Offset(30, 580));
          case 'button':
            await tester.tap(find.text('Image 6'));
        }
        await tester.pumpAndSettle();
      }
      expect(selections, [4, null, 5, 5]);
      expect(tester.takeException(), isNull);
    },
  );
}
