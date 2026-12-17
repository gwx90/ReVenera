import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

class _Offline extends Fake implements DataSync {
  @override
  Future<Res<bool>> uploadData() async => const Res(true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    appdata.settings['language'] = 'en-US';
    final dir = await Directory.systemTemp.createTemp('revenera-slider-');
    App.dataPath = dir.path;
    DataSync.instance = _Offline();
    addTearDown(() => dir.delete(recursive: true));
  });

  Finder card(IconData icon) => find
      .ancestor(of: find.byIcon(icon), matching: find.byType(DecoratedBox))
      .first;

  BorderRadius radii(WidgetTester tester, IconData icon) {
    final box = tester.widget<DecoratedBox>(card(icon));
    return (box.decoration as BoxDecoration).borderRadius! as BorderRadius;
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'tile scale has a full-width track and exact steps in $brightness',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        appdata.settings['comicTileScale'] = 1.0;
        final colors = ColorScheme.fromSeed(
          seedColor: Colors.green,
          brightness: brightness,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: readerTheme(
              brightness: brightness,
              primary: Colors.indigo,
              systemScheme: colors,
            ),
            home: const Material(child: ExploreSettings()),
          ),
        );
        final slider = find.byType(Slider);
        final rect = tester.getRect(slider);
        const icon = Icons.grid_view_rounded;
        final bounds = tester.getRect(card(icon));
        expect(bounds.left, 16);
        expect(bounds.right, 304);
        expect(radii(tester, icon), BorderRadius.circular(24));
        expect(rect.left, bounds.left + 16);
        expect(rect.right, bounds.right - 16);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(
          tester.getCenter(find.byIcon(icon)).dy,
          tester.getCenter(find.text('100%')).dy,
        );
        expect(
          tester.getBottomLeft(find.text('100%')).dy,
          lessThanOrEqualTo(rect.top),
        );
        final theme = SliderTheme.of(tester.element(slider));
        expect(theme.trackHeight, 16);
        expect(theme.thumbSize!.resolve({}), const Size(4, 44));
        expect(theme.activeTrackColor, colors.primary);
        expect(theme.inactiveTrackColor, colors.secondaryContainer);
        expect(theme.activeTickMarkColor, colors.secondaryContainer);
        expect(theme.inactiveTickMarkColor, colors.primary);
        final control = tester.widget<Slider>(slider);
        expect(control.divisions, 20);
        expect(control.semanticFormatterCallback!(1.2000000000000002), '120%');
        await tester.runAsync(() async {
          await tester.tapAt(rect.center + const Offset(14, 0));
          await appdata.saveData(false);
        });
        await tester.pumpAndSettle();
        expect(appdata.settings['comicTileScale'], 1.05);
        expect(find.text('105%'), findsOneWidget);
        final semantics = tester.getSemantics(slider).getSemanticsData();
        expect(semantics.label, 'Size of comic tile'.tl);
        expect(semantics.value, '105%');
        expect(semantics.increasedValue, '110%');
        expect(semantics.decreasedValue, '100%');
        // The outermost dots sit at the centres of the rounded caps.
        await tester.runAsync(() async {
          await tester.tapAt(rect.centerLeft + const Offset(8, 0));
          await appdata.saveData(false);
        });
        await tester.pumpAndSettle();
        expect(appdata.settings['comicTileScale'], .5);
      },
    );
  }

  testWidgets(
    'reader groups follow the active reading mode on a narrow phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 960);
      addTearDown(tester.view.reset);
      const timer = Icons.timer_rounded;
      const landscape = Icons.stay_current_landscape_rounded;
      const portrait = Icons.stay_current_portrait_rounded;
      const mouse = Icons.mouse_rounded;
      const outer = Radius.circular(24);
      const inner = Radius.circular(6);
      const first = BorderRadius.vertical(top: outer, bottom: inner);
      const last = BorderRadius.vertical(top: inner, bottom: outer);
      await tester.pumpWidget(
        const MaterialApp(home: Material(child: ReaderSettings())),
      );
      expect(radii(tester, timer), first);
      expect(radii(tester, landscape), BorderRadius.circular(6));
      expect(radii(tester, portrait), last);
      expect(
        tester.getRect(card(landscape)).top -
            tester.getRect(card(timer)).bottom,
        2,
      );
      expect(find.byIcon(mouse), findsNothing);

      final settings = appdata.settings;
      settings.setEnabledDeviceSpecificSettings(true);
      settings.setDeviceReaderSetting('readerMode', 'continuousTopToBottom');
      addTearDown(settings.resetDeviceReaderSettings);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(child: ReaderSettings(key: UniqueKey())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(landscape), findsNothing);
      expect(find.byIcon(portrait), findsNothing);
      expect(radii(tester, timer), first);
      expect(radii(tester, mouse), last);
      expect(
        tester.getRect(card(mouse)).top - tester.getRect(card(timer)).bottom,
        2,
      );
      final speed = tester.widget<Slider>(find.byType(Slider).at(1));
      expect(speed.divisions, 25);
      expect(speed.semanticFormatterCallback!(.7999999999999999), '0.8×');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reading sliders write integers to the selected scope', (
    tester,
  ) async {
    const key = 'autoPageTurningInterval';
    final changes = <String>[];
    final settings = appdata.settings;
    for (final scope in ['global', 'device', 'comic']) {
      if (scope == 'device') settings.setEnabledDeviceSpecificSettings(true);
      if (scope == 'comic') {
        settings.setEnabledComicSpecificSettings('id', 'source', true);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ReaderSettings(
              comicId: scope == 'comic' ? 'id' : null,
              comicSource: scope == 'comic' ? 'source' : null,
              onChanged: changes.add,
            ),
          ),
        ),
      );
      final slider = tester.widget<Slider>(find.byType(Slider).first);
      expect(slider.divisions, 19);
      expect(slider.semanticFormatterCallback!(7), '7 s');
      await tester.runAsync(() async {
        slider.onChanged!(6.0 + changes.length);
        await appdata.saveData(false);
      });
      await tester.pumpAndSettle();
    }
    expect(changes, [key, key, key]);
    expect(settings[key], isA<int>());
    expect(settings[key], 6);
    expect(settings.getDeviceReaderSetting(key), 7);
    expect(settings.getReaderSetting('id', 'source', key), 8);
  });

  testWidgets('long reversed chapters keep both endpoints and page semantics', (
    tester,
  ) async {
    final pages = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 200,
              child: CustomSlider(
                min: 1,
                max: 4097,
                value: 2001,
                divisions: 4096,
                reversed: true,
                focusNode: null,
                onChanged: pages.add,
              ),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final page = find.semantics.byValue('2001 / 4097');
    expect(page, findsOne);
    final semantics = page.evaluate().single.getSemanticsData();
    expect(semantics.increasedValue, '2002 / 4097');
    expect(semantics.decreasedValue, '2000 / 4097');
    expect(SliderTheme.of(tester.element(slider)).trackHeight, 16);
    final rect = tester.getRect(slider);
    await tester.tapAt(rect.centerLeft + const Offset(1, 0));
    await tester.tapAt(rect.centerRight - const Offset(1, 0));
    await tester.pumpAndSettle();
    expect(pages, [4097, 1]);
  });
}
