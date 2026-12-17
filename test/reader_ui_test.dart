import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/catalog.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    appdata.settings['language'] = 'en-US';
    appdata.settings['showFavoriteStatusOnTile'] = false;
  });

  setUp(() {
    // Do not reuse asset futures scheduled on an earlier test's fake clock.
    for (final catalog in BuiltInCatalog.values) {
      rootBundle.evict(catalog.asset);
    }
  });

  Widget frame(Widget child, Brightness brightness) => MaterialApp(
    theme: readerTheme(brightness: brightness, primary: Colors.indigo),
    home: child,
  );

  Future<void> settleBundle(WidgetTester tester, BuiltInCatalog catalog) async {
    await tester.runAsync(() => rootBundle.loadString(catalog.asset));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'both catalogs work offline and preserve the origin of a shared key',
    (tester) async {
      final requests = <String>[];
      final selected = <SourceEntry>[];
      final page = ComicSourceList(
        initialCatalog: communityCatalog,
        fetch: (url) async {
          requests.add(url);
          throw Exception('offline');
        },
        onAdd: (entry) async => selected.add(entry),
        onUpdate: (_) async => fail('no installed source'),
      );
      await tester.pumpWidget(frame(page, Brightness.dark));
      await settleBundle(tester, BuiltInCatalog.community);
      expect(requests, [communityCatalog]);
      expect(
        find.text(
          'Showing the bundled catalog. Connect to install sources.'.tl,
        ),
        findsOneWidget,
      );
      expect(selected, isEmpty);
      await tester.enterText(find.byType(TextField).last, 'copy_manga');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'.tl).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Venera Original'.tl));
      await settleBundle(tester, BuiltInCatalog.original);
      await tester.tap(find.text('Add'.tl).first);
      await tester.pumpAndSettle();
      expect(requests, [communityCatalog, officialCatalog, officialMirror]);
      expect(selected.map((e) => e.key), ['copy_manga', 'copy_manga']);
      expect(
        selected.first.url,
        contains('Souitou-iop/venerax-configs-enhanced'),
      );
      expect(selected.last.url, contains('venera-app/venera-configs'));
      expect(appdata.settings['comicSourceListUrl'], officialCatalog);
      expect(ComicSource.isEmpty, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a late response cannot replace another catalog or change its selection',
    (tester) async {
      final delayed = Completer<String>();
      final page = ComicSourceList(
        initialCatalog: communityCatalog,
        fetch: (url) async {
          if (url == communityCatalog) return delayed.future;
          return '[{"key":"one","name":"Live","version":"1.0.1","fileName":"one.js"}]';
        },
        onAdd: (_) async => fail('unexpected installation'),
        onUpdate: (_) async => fail('unexpected update'),
      );
      await tester.pumpWidget(frame(page, Brightness.light));
      await settleBundle(tester, BuiltInCatalog.community);
      expect(find.text('拷贝漫画'), findsOneWidget);
      await tester.tap(find.text('Venera Original'.tl));
      await tester.pumpAndSettle();
      delayed.complete(
        '[{"key":"one","name":"Stale","version":"1.0.1","fileName":"one.js"}]',
      );
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Stale'), findsNothing);
      expect(find.text('拷贝漫画'), findsNothing);
      expect(appdata.settings['comicSourceListUrl'], officialCatalog);
    },
  );

  testWidgets('catalog filters by description and preserves the last working URL', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 670);
    addTearDown(tester.view.reset);
    SourceEntry? selected;
    final page = ComicSourceList(
      onAdd: (entry) async {
        selected = entry;
      },
      onUpdate: (_) async {
        fail('No source is installed');
      },
      fetch: (url) async {
        if (url != officialCatalog) throw Exception('unavailable');
        return '[{"key":"one","name":"First","version":"1.0.1","fileName":"one.js"},'
            '{"key":"two","name":"Second","version":"1.2.0","fileName":"two.js","description":"Manga"}]';
      },
    );
    await tester.pumpWidget(frame(page, Brightness.light));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'MANGA');
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    final add = find.text('Add'.tl);
    final origin = tester.getTopLeft(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(add).dx, greaterThan(origin.dx));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(add), origin);
    expect(
      selected?.url,
      Uri.parse(officialCatalog).resolve('two.js').toString(),
    );
    await tester.tap(find.text('Community'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Retry'.tl), findsOneWidget);
    expect(appdata.settings['comicSourceListUrl'], officialCatalog);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('source controls stay usable at 320 dp in $brightness', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(frame(const ComicSourcePage(), brightness));
      await tester.pumpAndSettle();
      expect(find.text('Comic Source list'.tl), findsOneWidget);
      expect(find.text('Venera Original'.tl).hitTestable(), findsOneWidget);
      expect(find.text('Community'.tl).hitTestable(), findsOneWidget);
      expect(find.text('Use a config file'.tl), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings can switch panes in $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 760);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(frame(const SettingsPage(), brightness));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appearance'.tl).first);
      await tester.pumpAndSettle();
      expect(find.text('Theme Mode'.tl), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long titles and narrow covers retain tap and long press', (
    tester,
  ) async {
    const comic = Comic(
      'An especially long title for a narrow tile',
      '',
      'id',
      'Author',
      ['one', 'two', 'three'],
      'Long description|Publisher',
      'fixture',
      99,
      'EN',
    );
    var taps = 0;
    var holds = 0;
    for (final mode in ['brief', 'detailed']) {
      appdata.settings['comicDisplayMode'] = mode;
      await tester.pumpWidget(
        frame(
          Scaffold(
            body: Center(
              child: SizedBox(
                height: 132,
                width: mode == 'brief' ? 82 : 215,
                child: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.4),
                  ),
                  child: ComicTile(
                    comic: comic,
                    heroID: 7,
                    onTap: () => taps++,
                    onLongPressed: () => holds++,
                  ),
                ),
              ),
            ),
          ),
          Brightness.dark,
        ),
      );
      await tester.pump();
      expect(find.byType(Hero), findsOneWidget);
      await tester.tap(find.byType(ComicTile));
      await tester.longPress(find.byType(ComicTile));
      expect(tester.takeException(), isNull);
    }
    expect(taps, 2);
    expect(holds, 2);
  });
}
