// Run with the same native test setup as source_update.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/catalog.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/daily_recommendations.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/daily_recommendations.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/main_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

import '../support/back_gesture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('revenera-home-');
    App.dataPath = dir.path;
    App.cachePath = dir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    await appdata.init();
    await App.favorites.init();
    await AppTranslation.init();
    appdata.settings['language'] = 'zh-CN';
    await JsEngine().init();
    await ComicSourceManager().init();
    await App.history.init();
    await App.local.init();
  });
  tearDownAll(() async {
    App.favorites.close();
    App.local.dispose();
    App.history.close();
    JsEngine().dispose();
    await dir.delete(recursive: true);
  });
  testWidgets('appearance saves theme mode, manual color and floating bar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (_, child) => WindowFrame(child!),
        theme: readerTheme(brightness: Brightness.dark, primary: Colors.blue),
        home: const Material(child: AppearanceSettings()),
      ),
    );
    DataSync();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    Future<void> choose(Finder target) async {
      await tester.runAsync(() async {
        await tester.tap(target);
        await appdata.saveData(false);
      });
      await tester.pumpAndSettle();
    }

    Map<String, dynamic> savedSettings() => jsonDecode(
      File('${dir.path}/appdata.json').readAsStringSync(),
    )['settings'];

    for (final mode in ['Dark', 'Light', 'System']) {
      await tester.runAsync(() => tester.tap(find.text('Theme Mode'.tl)));
      await tester.pumpAndSettle();
      await choose(find.text(mode.tl));
      expect(savedSettings()['theme_mode'], mode.toLowerCase());
    }

    expect(
      tester.getCenter(find.byTooltip('Purple'.tl)).dx,
      closeTo(tester.getCenter(find.byTooltip('Yellow'.tl)).dx, .1),
    );
    await tester.runAsync(() => tester.tap(find.byTooltip('Purple'.tl)));
    await tester.pump();
    expect(appdata.settings['color'], 'purple');
    await choose(find.byTooltip('Blue'.tl));
    final colors = savedSettings();
    expect(colors['color'], 'blue');
    expect(appdata.settings['color'], 'blue');
    await choose(find.text('Monet dynamic colors'.tl));
    expect(appdata.settings['color'], 'system');
    await choose(find.text('Monet dynamic colors'.tl));
    expect(appdata.settings['color'], 'blue');
    final besideBar = find.text('Search beside the floating bar'.tl);
    expect(besideBar, findsNothing);
    await choose(find.text('Floating bottom bar'.tl));
    final saved = savedSettings();
    expect(saved['floatingBar'], isTrue);
    expect(saved['color'], 'blue');
    expect(besideBar, findsOneWidget);
    await tester.ensureVisible(besideBar);
    await tester.pumpAndSettle();
    await choose(besideBar);
    expect(savedSettings()['floatingBarSearch'], isFalse);
    await choose(find.text('Floating bottom bar'.tl));
    expect(besideBar, findsNothing);
    await choose(find.text('Floating bottom bar'.tl));
    expect(savedSettings()['floatingBarSearch'], isFalse);
    await tester.ensureVisible(besideBar);
    await tester.pumpAndSettle();
    await choose(besideBar);
    expect(savedSettings()['floatingBarSearch'], isTrue);

    final haptics = find.text('Haptic feedback'.tl);
    await tester.ensureVisible(haptics);
    await tester.pumpAndSettle();
    await choose(haptics);
    expect(savedSettings()['hapticFeedback'], isFalse);
    await choose(haptics);
    expect(savedSettings()['hapticFeedback'], isTrue);
    await tester.ensureVisible(find.byTooltip('Blue'.tl));
    await tester.pumpAndSettle();

    var notifications = 0;
    void countChange() => notifications++;
    appdata.settings.addListener(countChange);
    try {
      await choose(find.byTooltip('Blue'.tl));
    } finally {
      appdata.settings.removeListener(countChange);
    }
    await choose(find.text('Floating bottom bar'.tl));
    await choose(find.text('Monet dynamic colors'.tl));
    expect(tester.takeException(), isNull);
    expect(
      (notifications: notifications, manualColor: colors['manualColor']),
      (notifications: 0, manualColor: 'blue'),
    );
  });
  testWidgets(
    'choosing a bundled catalog keeps an existing custom directory accessible',
    (tester) async {
      const custom = 'https://example.org/reader/index.json';
      appdata.settings['comicSourceListUrl'] = custom;
      addTearDown(() {
        appdata.settings['comicSourceListUrl'] = officialCatalog;
        appdata.settings['customComicSourceListUrl'] = '';
      });
      final theme = readerTheme(
        brightness: Brightness.light,
        primary: Colors.blue,
      );
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: ComicSourceList(
            initialCatalog: custom,
            fetch: (url) async {
              calls.add(url);
              return '[{"key":"one","name":"Online","version":"1.0.1","fileName":"one.js"}]';
            },
            onAdd: (_) async =>
                fail('Opening a catalog must not install anything'),
            onUpdate: (_) async =>
                fail('Opening a catalog must not update anything'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final saved = await tester.runAsync(() async {
        await tester.tap(find.text('Community'.tl));
        await Future<void>.delayed(Duration.zero);
        await appdata.saveData(false);
        return jsonDecode(
          File('${dir.path}/appdata.json').readAsStringSync(),
        )['settings'];
      });
      await tester.pumpAndSettle();
      expect(calls, [custom, communityCatalog]);
      expect(appdata.settings.activeCatalog, communityCatalog);
      expect(appdata.settings.customCatalog, custom);
      expect(saved['comicSourceListUrl'], communityCatalog);
      expect(saved['customComicSourceListUrl'], custom);
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const ComicSourcePage()),
      );
      await tester.pumpAndSettle();
      for (final label in ['Venera Original', 'Community', 'Custom catalog']) {
        expect(find.text(label.tl).hitTestable(), findsOneWidget);
      }
      expect(find.text('example.org'), findsOneWidget);
      expect(ComicSource.isEmpty, isTrue);
    },
  );

  testWidgets('Explore settings restores a hidden daily card and its filters', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    final previous = appdata.settings['dailyRecommendations'];
    addTearDown(() => appdata.settings['dailyRecommendations'] = previous);
    appdata.settings['dailyRecommendations'] = {
      'enabled': false,
      'tags': ['Gardens'],
    };
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (_, child) => WindowFrame(child!),
        theme: readerTheme(brightness: Brightness.light, primary: Colors.blue),
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore'.tl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily picks'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Gardens'), findsOneWidget);
    await tester.tap(find.text('Show on home'.tl));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Confirm'.tl));
      await appdata.saveData(false);
    });
    await tester.pumpAndSettle();
    expect(DailySelection.current().enabled, isTrue);
    expect(DailySelection.current().tags, {'Gardens'});
    expect(tester.takeException(), isNull);
  });

  test('image shortcut counts saved pages across chapters, including page duplicates only once', () {
    final manager = ImageFavoriteManager();
    final comic = ImageFavoritesComic(
      'picture-fixture',
      [
        for (final chapter in [1, 2])
          ImageFavoritesEp(
            '$chapter',
            chapter,
            [
              for (final page in [1, 2, 2])
                ImageFavorite(
                  page,
                  'example',
                  false,
                  '$chapter',
                  'picture-fixture',
                  chapter,
                  'library',
                  'Chapter',
                ),
            ],
            'Chapter',
            20,
          ),
      ],
      'Sample',
      'library',
      [],
      [],
      DateTime(2026),
      'Artist',
      {},
      '',
      40,
    );
    addTearDown(() {
      comic.imageFavoritesEp.clear();
      manager.addOrUpdateOrDelete(comic);
    });
    manager.addOrUpdateOrDelete(comic);
    expect(manager.imageCount, 4);
  });

  Future<void> openSampleLibrary(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 16);
    tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 16);
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    final settings = appdata.settings;
    final previous = {
      for (final key in [
        'floatingBar',
        'floatingBarSearch',
        'explore_pages',
        'searchSources',
        'dailyRecommendations',
        'blockedWords',
      ])
        key: settings[key],
    };
    final source = await tester.runAsync(
      () => ComicSourceParser().createAndParse('''
class Sample extends ComicSource {
  name = "Test library"
  key = "library"
  version = "1.0.0"
  url = "https://example.org/library.js"
  comic = {}
  explore = [{title: "Shelf", type: "multiPageComicList", load: () =>
    ({comics: [{id:"a",title:"Spring",cover:""}, {id:"b",title:"Summer",cover:""},
               {id:"c",title:"Hidden",cover:""}], maxPage:1})}]
  category = {title:"Test categories", parts:[{name:"Genre", type:"fixed",
    categories:["Nature","Science"],itemType:"search"}]}
  search = {enableTagsSuggestions: true, load: (query) => {
    if (query === "Broken") throw new Error("Test source offline")
    return {comics: query === "Empty" ? [] : [{id:query, title:"Result " + query, cover:""}], maxPage:1}
  }}
}
''', 'library.js'),
    );
    ComicSourceManager().add(source!);
    addTearDown(() {
      ComicSourceManager().remove('library');
      previous.forEach((key, value) => settings[key] = value);
    });
    settings['explore_pages'] = ['Shelf'];
    settings['searchSources'] = ['library'];
    settings['blockedWords'] = ['Hidden'];
    settings['floatingBar'] = true;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (_, child) => WindowFrame(OverlayWidget(child!)),
        theme: readerTheme(brightness: Brightness.dark, primary: Colors.blue),
        home: const Material(child: MainPage()),
      ),
    );
  }

  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      if (find.byType(ExpressiveLoadingIndicator).evaluate().isEmpty) break;
    }
    await tester.pumpAndSettle();
  }

  Future<void> submitQuery(WidgetTester tester, Finder button) async {
    // Search history is written to disk outside the fake test clock.
    await tester.runAsync(() async {
      await tester.tap(button);
      await tester.pump();
      await appdata.saveData(false).timeout(const Duration(seconds: 3));
    });
    await drain(tester);
  }

  testWidgets('home toggles the visible theme and can resume system mode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final settings = appdata.settings;
    final previous = {
      for (final key in ['theme_mode', 'color', 'manualColor'])
        key: settings[key],
    };
    addTearDown(() => previous.forEach((key, value) => settings[key] = value));
    settings['theme_mode'] = 'system';
    settings['color'] = 'system';
    settings['manualColor'] = 'blue';
    final light = readerTheme(
      brightness: Brightness.light,
      primary: Colors.blue,
    );
    final dark = readerTheme(brightness: Brightness.dark, primary: Colors.blue);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: settings,
        builder: (_, _) => MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (_, child) => WindowFrame(child!),
          theme: light,
          darkTheme: dark,
          themeMode: ThemeMode.values.byName(settings['theme_mode']),
          themeAnimationStyle: AnimationStyle.noAnimation,
          home: const Material(child: MainPage()),
        ),
      ),
    );
    DataSync();
    await tester.pump(const Duration(seconds: 1));
    await drain(tester);
    final toggle = find.byType(HomeThemeButton);
    Future<void> choose(Finder target, String mode) async {
      await tester.runAsync(() => tester.tap(target));
      await tester.pumpAndSettle();
      expect(settings['theme_mode'], mode);
      // The menu completes on the test clock, the file write on the real one.
      await drain(tester);
      final saved = jsonDecode(
        File('${dir.path}/appdata.json').readAsStringSync(),
      );
      expect(saved['settings']['theme_mode'], mode);
    }

    expect(find.byTooltip('Switch to light mode'.tl), findsOneWidget);
    await choose(toggle, 'light');
    expect(find.byTooltip('Switch to dark mode'.tl), findsOneWidget);
    await choose(toggle, 'dark');
    // The menu's result callback saves to disk in the zone where it opened.
    await tester.runAsync(() async {
      final hold = await tester.startGesture(tester.getCenter(toggle));
      await Future<void>.delayed(kLongPressTimeout + kPressTimeout);
      await hold.up();
    });
    await tester.pumpAndSettle();
    expect(find.text('Light'.tl), findsOneWidget);
    expect(find.text('Dark'.tl), findsOneWidget);
    await choose(find.text('Follow system'.tl), 'system');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(find.byTooltip('Switch to dark mode'.tl), findsOneWidget);
    expect(settings['color'], 'system');
    expect(settings['manualColor'], 'blue');
  });

  testWidgets('source balloon follows catalog updates and opens management', (
    tester,
  ) async {
    await openSampleLibrary(tester);
    await drain(tester);
    final shortcut = find.byType(SourceShortcut);
    final manager = ComicSourceManager();
    final names = find.descendant(
      of: shortcut,
      matching: find.text('Test library'),
    );
    expect(names, findsOneWidget);
    expect(tester.getSize(shortcut).width, lessThan(300));
    final bounds = tester.getRect(shortcut);
    await tester.tapAt(bounds.centerRight + const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ComicSourcePage), findsNothing);

    manager.updateAvailableUpdates(const [
      SourceEntry(
        key: 'library',
        name: 'Test library',
        version: '2.0.0',
        url: 'https://example.org/library.js',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('@c updates'.tlParams({'c': 1})), findsOneWidget);
    expect(names, findsNothing);
    manager.updateAvailableUpdates(const []);
    await tester.pumpAndSettle();
    expect(names, findsOneWidget);
    await tester.tapAt(bounds.centerLeft + const Offset(18, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ComicSourcePage), findsOneWidget);
  });

  testWidgets('Image Favorites stays opaque on normal and predictive back', (
    tester,
  ) async {
    await openSampleLibrary(tester);
    await drain(tester);
    final shortcut = find.text('Image Favorites'.tl);
    final page = find.byType(ImageFavoritesPage);

    // Sample the empty list on the route itself, before compositing over Home.
    Future<int?> backgroundAlpha() => tester.runAsync(() async {
      final image = await captureImage(tester.element(page));
      try {
        final pixels = (await image.toByteData())!;
        final center = (image.height ~/ 2) * image.width + image.width ~/ 2;
        return pixels.getUint8(center * 4 + 3);
      } finally {
        image.dispose();
      }
    });

    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    await drag(tester);
    expect(App.mainNavigatorKey!.currentState!.userGestureInProgress, isTrue);
    expect(await backgroundAlpha(), 255);
    await sendBack(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);

    await tester.tap(find.byTooltip('Back'.tl));
    await tester.pump();
    // FadeForwards freezes the outgoing route on the first frame. Sample
    // that frame before its live subtree stops painting.
    expect(await backgroundAlpha(), 255);
    await tester.pump(const Duration(milliseconds: 30));
    expect(
      find.ancestor(
        of: page,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SnapshotWidget && widget.controller.allowSnapshotting,
        ),
      ),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    expect(page, findsNothing);

    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    await drag(tester);
    await sendBack(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(shortcut.hitTestable(), findsOneWidget);
  });

  testWidgets(
    'floating search morphs, submits and restores the selected pick',
    (tester) async {
      final settings = appdata.settings;
      final history = List.of(appdata.searchHistory);
      addTearDown(() => appdata.searchHistory = history);
      await openSampleLibrary(tester);
      await drain(tester);
      await tester.tap(find.byTooltip('Next pick'.tl));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      final search = find.byTooltip('Search'.tl).hitTestable();
      final shell = find.byKey(const Key('floating-bar-surface'));
      final initial = tester.getRect(shell);
      final originalBar = find.byType(FloatingNavigation);
      final highlight = tester.getRect(
        find.byKey(const Key('floating-tab-indicator')),
      );
      OutlinedBorder? searchShape() => tester
          .widget<IconButton>(
            find.ancestor(of: search, matching: find.byType(IconButton)),
          )
          .style!
          .shape!
          .resolve({});
      final closedShape = searchShape();
      expect(closedShape, isA<StarBorder>());
      expect(tester.getSize(search), Size.square(highlight.height));
      expect(tester.getCenter(search).dy, highlight.center.dy);
      final homeLabel = tester.getRect(
        find.descendant(of: originalBar, matching: find.text('Home'.tl)),
      );
      expect(highlight.center.dy, initial.center.dy);
      expect(highlight.center.dx, closeTo(homeLabel.center.dx, .1));
      expect(
        highlight.left - initial.left,
        closeTo(highlight.top - initial.top, .1),
      );
      expect(highlight.bottom, greaterThan(homeLabel.bottom));
      // A rapid double tap should still require only one back gesture.
      final button = tester.getCenter(search);
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      expect(shell, findsOneWidget, reason: 'No gap on the first route frame');
      await tester.pump(const Duration(milliseconds: 110));
      final halfway = tester.getRect(shell);
      expect(halfway.width, greaterThan(initial.width));
      expect(searchShape(), isNot(closedShape));
      expect(searchShape(), isNot(isA<CircleBorder>()));
      await tester.pumpAndSettle();
      final expanded = tester.getRect(shell);
      expect(searchShape(), isA<CircleBorder>());
      expect(tester.getSize(search), const Size.square(48));
      expect(expanded.width, greaterThan(halfway.width));
      expect(expanded.left, initial.left);
      expect(expanded.center.dy, initial.center.dy);
      expect(find.byType(SliverSearchBar), findsNothing);
      final input = find.byType(TextField);
      expect(tester.getCenter(input).dy, closeTo(initial.center.dy, 1));
      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.text('Test library'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 286);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(shell).dy, lessThanOrEqualTo(792 - 286));
      await tester.enterText(input, 'Sample');
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await drag(tester);
      expect(
        tester.getSize(shell).width,
        inExclusiveRange(initial.width, expanded.width),
      );
      await sendBack(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(shell), expanded);
      expect(tester.widget<TextField>(input).controller!.text, 'Sample');
      await tester.tap(find.byIcon(Icons.clear_rounded));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pump();
      // Let the nested navigator start the reverse ticker.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        tester.getSize(shell).width,
        inExclusiveRange(initial.width, expanded.width),
      );
      for (var frame = 0; frame < 17; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(shell, findsOneWidget, reason: 'No gap at the end of pop');
      }
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsNothing);
      expect(tester.getRect(shell), initial);
      expect(searchShape(), closedShape);
      expect(find.text('2 / 2'), findsOneWidget);
      final sources = tester.getRect(find.byType(SourceShortcut));
      settings['floatingBarSearch'] = false;
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Search'.tl), findsOneWidget);
      expect(tester.getRect(find.byType(SourceShortcut)), sources);
      expect(originalBar, findsOneWidget);
      settings['floatingBarSearch'] = true;
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(appdata.searchHistory, history);
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.enterText(input, 'River');
      await submitQuery(tester, search);
      expect(find.text('Result River'), findsOneWidget);
      expect(appdata.searchHistory.first, 'River');
      expect(tester.getRect(shell), expanded);
      expect(find.byType(SliverSearchBar), findsNothing);
      expect(find.byType(AppSearchBar), findsNothing);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      final field = tester.element(input);
      await tester.tap(input);
      await tester.runAsync(TagsTranslation.readData);
      await tester.enterText(input, 'french');
      await tester.pumpAndSettle();
      final tag = find.text('french').hitTestable().first;
      expect(tester.getBottomLeft(tag).dy, lessThan(expanded.top));
      await tester.tap(tag);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'language:french ',
      );
      await tester.enterText(input, 'Forest');
      await submitQuery(tester, search);
      expect(tester.element(input), same(field));
      expect(find.text('Result Forest'), findsOneWidget);
      expect(find.text('Result River'), findsNothing);
      expect(appdata.searchHistory.first, 'Forest');
      expect(tester.getRect(shell), expanded);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      expect(find.text('Test library'), findsOneWidget);
      await tester.tap(find.text('Confirm'.tl));
      await tester.pumpAndSettle();
      for (final query in ['Broken', 'Empty', 'Sky']) {
        await tester.enterText(input, query);
        await submitQuery(tester, search);
        expect(tester.element(input), same(field));
        expect(tester.getRect(shell), expanded);
        if (query == 'Broken') {
          expect(find.text('Retry'.tl), findsOneWidget);
          tester.view.physicalSize = const Size(320, 640);
          await tester.tap(input);
          tester.view.viewInsets = const FakeViewPadding(bottom: 282);
          await tester.pumpAndSettle();
          expect(tester.getBottomLeft(shell).dy, lessThanOrEqualTo(640 - 282));
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          tester.view.physicalSize = const Size(360, 792);
          await tester.pumpAndSettle();
        }
      }
      expect(find.text('Result Sky'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'River');
      await drag(tester);
      await sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(shell), initial);
      expect(find.text('2 / 2'), findsOneWidget);

      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      await tester.tap(search);
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(shell), expanded);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(tester.getRect(shell), initial);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'aggregated results keep search at the bottom when drilling into a source',
    (tester) async {
      final history = List.of(appdata.searchHistory);
      addTearDown(() => appdata.searchHistory = history);
      await openSampleLibrary(tester);
      await drain(tester);
      final search = find.byTooltip('Search'.tl).hitTestable();
      final input = find.byType(TextField);
      await tester.tap(search);
      await tester.pumpAndSettle();
      final fieldY = tester.getCenter(input).dy;
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.enterText(input, 'River');
      await tester.tap(search);
      await drain(tester);
      expect(tester.getCenter(input).dy, fieldY);
      expect(find.text('Result River'), findsOneWidget);
      await tester.enterText(input, 'Forest');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await drain(tester);
      expect(find.text('Result Forest'), findsOneWidget);
      expect(find.text('Result River'), findsNothing);
      expect(tester.getCenter(input).dy, fieldY);
      await submitQuery(tester, find.text('Test library'));
      expect(find.byIcon(Icons.tune), findsOneWidget);
      expect(tester.getCenter(input).dy, fieldY);
      expect(tester.widget<TextField>(input).controller!.text, 'Forest');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Result Forest'), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsNothing);
    },
  );

  testWidgets('result search stays at the top when placement is disabled', (
    tester,
  ) async {
    final history = List.of(appdata.searchHistory);
    addTearDown(() => appdata.searchHistory = history);
    await openSampleLibrary(tester);
    await drain(tester);
    appdata.settings['floatingBarSearch'] = false;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search'.tl));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    await tester.enterText(input, 'Lake');
    await tester.runAsync(() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await appdata.saveData(false).timeout(const Duration(seconds: 3));
    });
    await drain(tester);
    expect(find.text('Result Lake'), findsOneWidget);
    expect(find.byType(SliverSearchBar), findsOneWidget);
    expect(tester.getCenter(input).dy, lessThan(120));
    expect(find.byType(FloatingSearchField), findsNothing);
  });

  testWidgets(
    'daily refresh bypasses cache, keeps the active pick on failure and cycles',
    (tester) async {
      await openSampleLibrary(tester);
      await drain(tester);
      final card = find.byType(DailyRecommendations);
      final refresh = find.descendant(
        of: card,
        matching: find.byTooltip('Refresh'.tl),
      );
      for (final button in [
        refresh,
        find.byTooltip('Previous pick'.tl),
        find.byTooltip('Next pick'.tl),
        find.byTooltip('Choose recommendations'.tl),
      ]) {
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      }
      final loading = find.descendant(
        of: card,
        matching: find.byType(ExpressiveLoadingIndicator),
      );
      String title() => tester
          .widget<Text>(
            find.textContaining(RegExp('Spring|Summer')).hitTestable(),
          )
          .data!;
      final feed = DailyFeed.current(DateTime.now());
      final original = await tester.runAsync(feed.cached);
      expect(original, isNotEmpty);
      final pages = ComicSource.find('library')!.explorePages;
      final shelf = pages.first;
      var calls = 0;
      final pending = Completer<Res<List<Comic>>>();
      pages[0] = ExplorePageData(
        shelf.title,
        shelf.type,
        (page) {
          calls++;
          return calls == 1 ? pending.future : shelf.loadPage!(page);
        },
        null,
        null,
        null,
      );

      await tester.tap(find.byTooltip('Next pick'.tl));
      await tester.pumpAndSettle();
      final active = title();
      await tester.tap(refresh);
      await tester.tap(refresh);
      await tester.pump();
      expect(calls, 1);
      expect(loading, findsOneWidget);
      expect(title(), active);
      expect(find.text('2 / 2'), findsOneWidget);
      pending.complete(const Res.error('offline'));
      await tester.pumpAndSettle();
      expect(loading, findsNothing);
      expect(title(), active);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(await tester.runAsync(feed.cached), original);
      expect(find.text('Could not refresh daily picks'.tl), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byTooltip('Next pick'.tl));
      await tester.pumpAndSettle();
      final first = title();
      expect(first, isNot(active));
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await tester.tap(refresh);
      await drain(tester);
      expect(calls, 2);
      expect(title(), active);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      final saved = await tester.runAsync(feed.cached);
      expect(saved!.where((c) => isBlocked(c) == null).map((c) => c.title), [
        active,
        first,
      ]);
      await tester.drag(card, const Offset(-230, 0));
      await tester.pumpAndSettle();
      expect(title(), first);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'swiping daily picks and saving tags works with a real source script',
    (tester) async {
      final settings = appdata.settings;
      await openSampleLibrary(tester);
      final history = List.of(appdata.searchHistory);
      await drain(tester);
      final card = find.byType(DailyRecommendations);
      expect(
        tester.getBottomLeft(find.text('Comic Source'.tl)).dy,
        lessThan(tester.getTopLeft(card).dy),
      );
      expect(find.text('1 / 2'), findsOneWidget);
      final carousel = find.descendant(
        of: card,
        matching: find.byType(CarouselView),
      );
      expect(carousel, findsOneWidget);
      expect(tester.widget<CarouselView>(carousel).itemSnapping, isTrue);
      final covers = find.descendant(of: carousel, matching: find.byType(Hero));
      expect(covers, findsNWidgets(2));
      final firstPoster = tester.getRect(covers.first);
      final nextPoster = tester.getRect(covers.last);
      expect(firstPoster.width, greaterThan(260));
      expect(nextPoster.width, inInclusiveRange(24, 49));
      expect(nextPoster.left - firstPoster.right, closeTo(8, .5));
      expect(nextPoster.height, firstPoster.height);
      expect(
        find.descendant(of: carousel, matching: find.byType(Text)),
        findsNWidgets(2),
      );
      await tester.tapAt(nextPoster.center);
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      final search = find.byTooltip('Search'.tl).hitTestable();
      expect(find.text('Search'.tl), findsNothing);
      expect(search, findsOneWidget);
      await tester.tap(find.byTooltip('Previous pick'.tl));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      await tester.drag(card, const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      // Cross the seam repeatedly in both directions. A two-book deck
      // never runs out of previews and does not repeat a hero tag.
      for (final direction in [-1, 1]) {
        for (var turn = 0; turn < 5; turn++) {
          await tester.drag(card, Offset(250.0 * direction, 0));
          await tester.pumpAndSettle();
          final expected = (turn + (direction < 0 ? 0 : 1)) % 2 + 1;
          expect(find.text('$expected / 2'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.tap(find.byTooltip('Next pick'.tl));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous pick'.tl));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Choose recommendations'.tl));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nature'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sky');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add'.tl));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNWidgets(2));
      await tester.runAsync(() async {
        await tester.tap(find.text('Confirm'.tl));
        await appdata.saveData(false);
      });
      await drain(tester);
      expect(DailySelection.current().tags, {'Nature', 'Sky'});
      expect(find.text('1 / 2'), findsOneWidget);
      String visibleTitle() => tester
          .widget<Text>(find.textContaining('Result ').hitTestable())
          .data!;
      final firstTitle = visibleTitle();
      await tester.drag(card, const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect({firstTitle, visibleTitle()}, {'Result Nature', 'Result Sky'});
      await tester.tap(
        find.descendant(of: card, matching: find.byTooltip('Refresh'.tl)),
      );
      await drain(tester);
      expect(DailySelection.current().tags, {'Nature', 'Sky'});
      expect(visibleTitle(), firstTitle);
      final type = ComicType.fromKey('library');
      await App.local.add(
        LocalComic(
          id: 'Sky',
          title: 'Result Sky',
          subtitle: '',
          tags: const [],
          directory: 'shelf',
          chapters: null,
          cover: 'cover.png',
          comicType: type,
          downloadedChapters: [],
          createdAt: DateTime(2026),
        ),
      );
      addTearDown(() => App.local.remove('Sky', type));
      await tester.pumpAndSettle();
      expect(find.text('Result Sky'), findsNothing);
      expect(find.text('Result Nature').hitTestable(), findsOneWidget);
      expect(covers, findsOneWidget);
      expect(find.byTooltip('Next pick'.tl), findsNothing);
      await tester.drag(card, const Offset(-210, 0));
      await tester.pumpAndSettle();
      expect(find.text('Result Nature').hitTestable(), findsOneWidget);
      App.history.addHistory(
        History.fromMap({
          'id': 'Nature',
          'type': type.value,
          'time': 1,
          'title': 'Past read',
          'subtitle': '',
          'cover': '',
          'ep': 1,
          'page': 2,
        }),
      );
      const longTitle = 'A title much too long to fit in one line on a phone';
      App.history.addHistory(
        History.fromMap({
          'id': 'latest',
          'type': 0,
          'time': 2,
          'title': longTitle,
          'subtitle': '',
          'cover': '',
          'ep': 2,
          'page': 4,
          'max_page': 10,
        }),
      );
      addTearDown(App.history.clearHistory);
      await tester.pumpAndSettle();
      expect(find.text('Result Nature'), findsNothing);
      expect(find.text('Past read'), findsNothing);
      expect(find.byTooltip('Retry'.tl), findsOneWidget);
      App.local.remove('Sky', type);
      await tester.pumpAndSettle();
      expect(find.text('Result Sky'), findsOneWidget);
      for (final size in [
        const Size(320, 670),
        const Size(320, 640),
        const Size(360, 792),
      ]) {
        tester.view.physicalSize = size;
        for (final floating in [false, true]) {
          settings['floatingBar'] = floating;
          await tester.pumpAndSettle();
          final last = find.ancestor(
            of: find.text('Image Favorites'.tl),
            matching: find.byType(LibraryShortcut),
          );
          final bar = find.byType(
            floating ? FloatingNavigation : NavigationBar,
          );
          expect(
            find.text('Search'.tl),
            floating ? findsNothing : findsOneWidget,
          );
          expect(search, floating ? findsOneWidget : findsNothing);
          final toggle = tester.getRect(find.byType(HomeThemeButton));
          final gear = tester.getRect(find.byTooltip('Settings'.tl));
          final sources = tester.getRect(find.byType(SourceShortcut));
          expect(toggle.center.dx, gear.center.dx);
          expect(toggle.center.dy, sources.center.dy);
          expect(toggle.left - sources.right, greaterThanOrEqualTo(8));
          expect(toggle.size, const Size.square(48));
          expect(
            tester.getBottomLeft(last).dy,
            lessThanOrEqualTo(tester.getTopLeft(bar).dy),
            reason: 'Screen $size, floating $floating',
          );
          expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
          final play = tester.getRect(find.byTooltip('Continue reading'.tl));
          expect(play.shortestSide, greaterThanOrEqualTo(48));
          expect(
            tester.getTopRight(find.text(longTitle)).dx,
            lessThan(play.left),
          );
          expect(find.text('Result Sky').hitTestable(), findsOneWidget);
        }
      }
      expect(appdata.searchHistory, history);
      final saved = jsonDecode(
        File('${dir.path}/appdata.json').readAsStringSync(),
      );
      expect(saved['settings']['dailyRecommendations']['tags'], [
        'Nature',
        'Sky',
      ]);
      await tester.tap(find.byTooltip('Choose recommendations'.tl));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'.tl));
      await tester.tap(find.byTooltip('Back'.tl));
      await tester.pumpAndSettle();
      expect(DailySelection.current().tags, {'Nature', 'Sky'});
      await tester.tap(find.byTooltip('Choose recommendations'.tl));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show on home'.tl));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Confirm'.tl));
        await appdata.saveData(false);
      });
      await drain(tester);
      expect(find.text('Daily picks'.tl), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('new readers can access sources and reselect empty Explore', (
    tester,
  ) async {
    // init.dart normally fills this list with installed search providers.
    final previousSources = appdata.settings['searchSources'];
    appdata.settings['searchSources'] = <String>[];
    addTearDown(() => appdata.settings['searchSources'] = previousSources);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (_, child) => WindowFrame(child!),
        theme: readerTheme(
          brightness: Brightness.light,
          primary: const Color(0xff6750a4),
        ),
        home: const Material(child: MainPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Import Comics'.tl), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    final search = find.text('Search'.tl);
    final sources = find.text('Comic Source'.tl);
    final action = tester.getRect(find.byType(HomeAction));
    final settings = tester.getRect(find.byTooltip('Settings'.tl));
    expect(action.width, lessThan(120));
    expect(action.center.dy, settings.center.dy);
    expect(action.right, lessThan(settings.left));
    final brand = find.descendant(
      of: find.byType(FittedBox),
      matching: find.text(App.name),
    );
    expect(action.left, greaterThan(tester.getTopRight(brand).dx));
    expect(
      tester.getBottomLeft(search).dy,
      lessThan(tester.getTopLeft(sources).dy),
    );
    expect(
      find.text('${'Venera Original'.tl} · ${'Community'.tl}'),
      findsOneWidget,
    );
    expect(find.byType(LibraryStrip), findsOneWidget);
    final bounds = <Rect>[];
    for (final label in [
      'History',
      'Local',
      'Follow Updates',
      'Image Favorites',
    ]) {
      final row = find.ancestor(
        of: find.text(label.tl),
        matching: find.byType(LibraryShortcut),
      );
      bounds.add(tester.getRect(row));
      expect(bounds.last.size, bounds.first.size);
      expect(bounds.last.top, bounds.first.top);
      expect(row.hitTestable(), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('0')), findsNothing);
    }
    for (var i = 1; i < bounds.length; i++) {
      expect(bounds[i - 1].right, bounds[i].left);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.byType(LibraryStrip), findsNWidgets(2));
    final entries = find.byType(LibraryShortcut);
    expect(
      tester.getTopLeft(entries.at(0)).dx,
      tester.getTopLeft(entries.at(2)).dx,
    );
    expect(
      tester.getBottomLeft(entries.at(1)).dy,
      lessThan(tester.getTopLeft(entries.at(3)).dy),
    );
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();
    expect(find.byType(LibraryStrip), findsOneWidget);
    await tester.tap(find.text('Local'.tl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import Comics'.tl));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final before = tester.getTopLeft(find.byType(Dialog));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Dialog)), isNot(before));
    expect(find.text('Single Comic'.tl), findsOneWidget);
    await tester.tap(find.text('An archive file'.tl));
    await tester.pumpAndSettle();
    expect(
      find.text('Select an archive file (cbz, zip, 7z, cb7)'.tl),
      findsOneWidget,
    );
    App.rootPop();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comic Source'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Comic Source list'.tl), findsOneWidget);
    expect(find.text('Venera Original'.tl).hitTestable(), findsOneWidget);
    expect(find.text('Community'.tl).hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Back'.tl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore'.tl));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_rounded).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Manage'.tl), findsOneWidget);
    final globalSearch = find.byTooltip('Search'.tl).hitTestable();
    expect(tester.getCenter(globalSearch).dy, lessThan(100));
    appdata.settings['floatingBar'] = true;
    await tester.pumpAndSettle();
    expect(globalSearch, findsOneWidget);
    expect(tester.getCenter(globalSearch).dy, greaterThan(700));
    appdata.settings['floatingBarSearch'] = false;
    await tester.pumpAndSettle();
    expect(find.byType(FloatingNavigation), findsOneWidget);
    expect(tester.getCenter(globalSearch).dy, lessThan(100));
    appdata.settings['floatingBarSearch'] = true;
    await tester.pumpAndSettle();
    expect(find.byTooltip('Settings'.tl).hitTestable(), findsOneWidget);
    await tester.tap(globalSearch);
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.textContaining('No Search Sources'.tl), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ExplorePage), findsOneWidget);
    expect(globalSearch, findsOneWidget);
    appdata.settings['floatingBar'] = false;
    await tester.pumpAndSettle();
    expect(tester.getCenter(globalSearch).dy, lessThan(100));
    await tester.tap(find.text('Home'.tl));
    await tester.pumpAndSettle();
    final older = History.fromMap({
      'id': 'older',
      'type': 0,
      'time': 1,
      'title': 'Older history',
      'subtitle': '',
      'cover': '',
      'page': 2,
      'ep': 1,
    });
    App.history.addHistory(older);
    await App.local.add(
      LocalComic(
        id: 'on-device',
        title: 'Local title',
        subtitle: '',
        tags: const [],
        directory: 'shelf',
        chapters: null,
        cover: 'cover.png',
        comicType: ComicType.local,
        downloadedChapters: [],
        createdAt: DateTime(2026),
      ),
    );
    App.history.addHistory(
      History.fromMap({
        'id': 'fixture',
        'type': 0,
        'time': DateTime.now().millisecondsSinceEpoch,
        'title': 'Test history',
        'subtitle': '',
        'cover': '',
        'page': 12,
        'ep': 3,
        'max_page': 30,
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Continue reading'.tl), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.text('Older history'), findsNothing);
    expect(find.text('Local title'), findsNothing);
    expect(
      find.descendant(of: entries.at(0), matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: entries.at(1), matching: find.text('1')),
      findsOneWidget,
    );
    expect(find.text('Import Comics'.tl), findsNothing);
    expect(
      tester.getBottomLeft(sources).dy,
      lessThan(tester.getTopLeft(find.text('Test history')).dy),
    );
    for (final floating in [true, false]) {
      appdata.settings['floatingBar'] = floating;
      await tester.pumpAndSettle();
      final last = tester.getBottomLeft(find.text('Image Favorites'.tl)).dy;
      final bar = find.byType(floating ? FloatingNavigation : NavigationBar);
      expect(last, lessThan(tester.getTopLeft(bar).dy));
      expect(find.text('Image Favorites'.tl).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('History'.tl));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SliverGridComics>(find.byType(SliverGridComics))
          .comics
          .length,
      2,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Import Comics'.tl), findsOneWidget);
    expect(
      tester
          .widget<SliverGridComics>(find.byType(SliverGridComics))
          .comics
          .single
          .id,
      'on-device',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Test history'), findsOneWidget);
    expect(tester.getSemantics(find.text('Test history')).value, '40%');
    await tester.tap(find.text('Test history'));
    await tester.pumpAndSettle();
    expect(tester.widget<ComicPage>(find.byType(ComicPage)).id, 'fixture');
    expect(find.byType(ReaderWithLoading), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 520);
    await tester.pumpAndSettle();
    expect(find.text('Test history'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Continue reading'.tl));
    await tester.tap(find.byTooltip('Continue reading'.tl));
    await tester.pumpAndSettle();
    final reader = tester.widget<ReaderWithLoading>(
      find.byType(ReaderWithLoading),
    );
    expect(reader.id, 'fixture');
    expect(reader.initialEp, 3);
    expect(reader.initialPage, 12);
    expect(tester.takeException(), isNull);
  });
}
