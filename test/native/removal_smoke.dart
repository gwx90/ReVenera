// These interaction tests use only a temporary database and library.
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/follow_updates.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

class _Offline extends Fake implements DataSync {
  @override
  Future<Res<bool>> uploadData() async => const Res(true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('revenera-removal-');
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
    DataSync.instance = _Offline();
  });
  tearDownAll(() async {
    App.favorites.close();
    App.local.dispose();
    App.history.close();
    JsEngine().dispose();
    await dir.delete(recursive: true);
  });
  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(372, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (_, child) => WindowFrame(child!),
        theme: readerTheme(brightness: Brightness.dark, primary: Colors.blue),
        home: Material(child: page),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var step = 0; step < 7; step++) {
      await tester.pump(const Duration(milliseconds: 110));
    }
  }

  History history(String name) => History.fromMap({
    'id': name,
    'type': 0,
    'time': 42,
    'title': name,
    'subtitle': '',
    'cover': '',
    'page': 12,
    'ep': 3,
  });

  for (final mode in ['brief', 'detailed']) {
    testWidgets('remaining $mode cards travel into the gap without jumping', (
      tester,
    ) async {
      final oldMode = appdata.settings['comicDisplayMode'];
      appdata.settings['comicDisplayMode'] = mode;
      App.history.clearHistory();
      addTearDown(() {
        appdata.settings['comicDisplayMode'] = oldMode;
        App.history.clearHistory();
      });
      final entries = [
        for (final id in ['A', 'B', 'C', 'D']) history(id),
      ];
      for (final book in entries) {
        App.history.addHistory(book);
      }
      await show(tester, const HistoryPage());
      final cards = find.byType(ComicTile);
      final index = mode == 'brief' ? 2 : 1;
      final target = tester.getCenter(cards.at(index - 1));
      final item = tester.widget<ComicTile>(cards.at(index)).comic.id;
      final retained = find.byWidgetPredicate(
        (w) => w is ComicTile && w.comic.id == item,
      );
      final start = tester.getCenter(retained);
      expect(start.dy, greaterThan(target.dy));
      await tester.drag(cards.first, const Offset(-280, 0));
      for (var i = 0; i < 20 && App.history.count() == 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump();
      expect(App.history.count(), 3);
      expect((tester.getCenter(retained) - start).distance, lessThan(6));
      await tester.pump(const Duration(milliseconds: 110));
      final mid = tester.getCenter(retained);
      expect(mid.dy, inExclusiveRange(target.dy, start.dy));
      if (mode == 'brief') {
        expect(mid.dx, inExclusiveRange(start.dx, target.dx));
      }
      await settle(tester);
      expect(tester.getCenter(retained), target);
    });
  }

  testWidgets('history swipe removes one record and undo restores progress', (
    tester,
  ) async {
    App.history.addHistory(history('First'));
    App.history.addHistory(history('Second'));
    await show(tester, const HistoryPage());
    await tester.drag(find.text('First'), const Offset(-285, 0));
    await settle(tester);
    expect(App.history.find('First', ComicType.local), isNull);
    expect(App.history.find('Second', ComicType.local), isNotNull);
    final undo = find.byTooltip('Undo'.tl);
    expect(find.text('Undo'.tl), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byIcon(Icons.undo_rounded), findsOneWidget);
    expect(tester.getCenter(undo).dx, greaterThan(280));
    expect(tester.getCenter(undo).dy, greaterThan(820));
    expect(find.text('15'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('10'), findsOneWidget);
    await tester.tap(undo);
    await settle(tester);
    expect(App.history.find('First', ComicType.local)?.page, 12);
    expect(find.text('First'), findsOneWidget);
  });

  testWidgets(
    'successive swipes undo one at a time without extending prior deadlines',
    (tester) async {
      App.history.clearHistory();
      for (final title in ['One', 'Two', 'Three']) {
        App.history.addHistory(history(title));
      }
      await show(tester, const HistoryPage());
      await tester.drag(find.text('One'), const Offset(260, 0));
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.drag(find.text('Two'), const Offset(-260, 0));
      await settle(tester);
      expect(find.byType(Badge), findsOneWidget);
      expect(App.history.count(), 1);
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(App.history.find('Two', ComicType.local)?.page, 12);
      expect(App.history.find('One', ComicType.local), isNull);
      expect(find.text('15'), findsNothing);
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(App.history.count(), 3);
      expect(find.byTooltip('Undo'.tl), findsNothing);
    },
  );

  testWidgets('the latest undo starts a fresh 15 second window and expires', (
    tester,
  ) async {
    App.history.clearHistory();
    App.history.addHistory(history('Alpha'));
    App.history.addHistory(history('Beta'));
    await show(tester, const HistoryPage());
    await tester.drag(find.text('Alpha'), const Offset(260, 0));
    await settle(tester);
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('4'), findsOneWidget);
    await tester.drag(find.text('Beta'), const Offset(-260, 0));
    await settle(tester);
    expect(find.text('15'), findsOneWidget);
    await tester.pump(const Duration(seconds: 14));
    expect(find.text('1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.byTooltip('Undo'.tl), findsNothing);
    expect(App.history.count(), 0);
  });

  testWidgets(
    'local swipe needs confirmation and preserves files and history by default',
    (tester) async {
      App.history.addHistory(history('Shelf'));
      final book = LocalComic(
        id: 'Shelf',
        title: 'Shelf',
        subtitle: '',
        tags: const [],
        directory: 'fixture',
        chapters: null,
        cover: 'cover.png',
        comicType: ComicType.local,
        downloadedChapters: [],
        createdAt: DateTime(2026),
      );
      await App.local.add(book);
      final file = File('${App.local.path}/fixture/page.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('keep');
      await show(tester, const LocalComicsPage());
      await tester.drag(find.text('Shelf'), const Offset(290, 0));
      await settle(tester);
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((e) => e.value == false),
        isTrue,
      );
      await tester.tap(find.byIcon(Icons.close).last);
      await settle(tester);
      expect(App.local.contains('Shelf', ComicType.local), isTrue);
      await tester.drag(find.text('Shelf'), const Offset(-290, 0));
      await settle(tester);
      await tester.tap(find.text('Confirm'.tl));
      await settle(tester);
      expect(App.local.contains('Shelf', ComicType.local), isFalse);
      expect(App.history.find('Shelf', ComicType.local), isNotNull);
      expect(file.readAsStringSync(), 'keep');
      expect(find.text('Shelf'), findsNothing);
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(App.local.contains('Shelf', ComicType.local), isTrue);
      expect(find.text('Shelf'), findsOneWidget);
      expect(file.readAsStringSync(), 'keep');
    },
  );

  testWidgets(
    'removing the duplicate in Updates touches only the followed folder',
    (tester) async {
      final favorites = App.favorites;
      for (final name in ['Following', 'Keep']) {
        favorites.createFolder(name);
        favorites.addComic(
          name,
          FavoriteItem(
            id: '41',
            name: 'Tracked',
            coverPath: '',
            author: '',
            type: ComicType.local,
            tags: [],
          ),
        );
      }
      appdata.settings['followUpdatesFolder'] = 'Following';
      favorites.prepareTableForFollowUpdates('Following');
      favorites.updateUpdateTime(
        'Following',
        '41',
        ComicType.local,
        '2026-01-01',
      );
      final sharedCover = File('${dir.path}/favorite_cover/${'410'.hashCode}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(File('assets/app_icon.png').readAsBytesSync());
      await show(tester, const FollowUpdatesPage());
      expect(find.text('Tracked'), findsNWidgets(2));
      await tester.drag(find.text('Tracked').first, const Offset(280, 0));
      await settle(tester);
      await tester.tap(find.text('Cancel'.tl));
      await settle(tester);
      expect(find.text('Tracked'), findsNWidgets(2));
      await tester.drag(find.text('Tracked').last, const Offset(-280, 0));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'.tl));
      await settle(tester);
      expect(find.text('Tracked'), findsNothing);
      expect(favorites.find('41', ComicType.local), ['Keep']);
      expect(favorites.getUpdates('Following'), isEmpty);
      expect(favorites.count('Following'), 0);
      await tester.runAsync(
        () async => expect(await sharedCover.exists(), isTrue),
      );
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(
        favorites.find('41', ComicType.local),
        unorderedEquals(['Following', 'Keep']),
      );
      expect(favorites.count('Following'), 1);
      expect(favorites.getUpdates('Following').single.updateTime, '2026-01-01');
      expect(find.text('Tracked'), findsNWidgets(2));
      expect(
        favorites.updateUpdateTime(
          'Following',
          '41',
          ComicType.local,
          '2026-01-01',
        ),
        isFalse,
      );
      expect(
        favorites.updateUpdateTime(
          'Following',
          '41',
          ComicType.local,
          '2026-01-02',
        ),
        isTrue,
      );
      expect(
        favorites.updateUpdateTime(
          'Following',
          '41',
          ComicType.local,
          '2026-01-02',
        ),
        isFalse,
      );
    },
  );

  testWidgets('source authorization separates public IDs from account access', (
    tester,
  ) async {
    const channel = MethodChannel('revenera/follow_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> flushSettings() async {
      // Device-local options are saved to the real temporary directory.
      final file = File('${App.dataPath}/implicitData.json');
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        final persisted = await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 4));
          return await file.exists() &&
              await file.readAsString() == jsonEncode(appdata.implicitData);
        });
        if (persisted == true) return;
      }
      fail('Source preferences were not persisted');
    }

    await tester.runAsync(() async {
      for (final key in ['copy_manga', 'baihehui', 'jm', 'ehentai']) {
        final source = await ComicSourceParser().createAndParse('''
class TestSource extends ComicSource {
  name = "$key"
  key = "$key"
  version = "1.0.0"
  comic = {loadInfo: (id) => ({title: id, cover: "", tags: {}})}
}
''', '$key.js');
        ComicSourceManager().add(source);
      }
    });
    await show(
      tester,
      const SingleChildScrollView(child: FollowSourcesPanel()),
    );
    await tester.tap(find.byType(ExpansionTile));
    await settle(tester);
    expect(find.byType(SwitchListTile), findsNWidgets(5));
    expect(enabledFollowSources, {'picacg'});
    await tester.tap(find.byType(SwitchListTile).at(1));
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ),
    );
    await settle(tester);
    expect(enabledFollowSources, {'picacg'});
    Future<void> allow(int index, {String? disclosure}) async {
      final tile = find.byType(SwitchListTile).at(index);
      await tester.ensureVisible(tile);
      await settle(tester);
      await tester.tap(tile);
      await settle(tester);
      if (disclosure != null) {
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        final message = (dialog.content! as Text).data!;
        expect(message, contains(disclosure));
        expect(
          message,
          contains(
            App.locale.languageCode == 'zh'
                ? '不读取或发送登录令牌和 Cookie'
                : 'No account tokens or cookies are read or sent',
          ),
        );
      }
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await settle(tester);
    }

    await allow(1);
    await flushSettings();
    expect(enabledFollowSources, {'picacg', 'copy_manga'});
    expect(allowCopySession, isFalse);
    expect(find.byType(SwitchListTile), findsNWidgets(6));
    await allow(2);
    await flushSettings();
    expect(allowCopySession, isTrue);
    await tester.tap(find.byType(SwitchListTile).at(1));
    await settle(tester);
    await flushSettings();
    expect(allowCopySession, isFalse);
    expect(enabledFollowSources, {'picacg'});
    await allow(2);
    await flushSettings();
    expect(enabledFollowSources, {'picacg', 'baihehui'});
    final zh = App.locale.languageCode == 'zh';
    await allow(3, disclosure: zh ? '公开作品编号' : 'public comic IDs');
    await flushSettings();
    expect(enabledFollowSources, {'picacg', 'baihehui', 'jm'});
    await allow(
      4,
      disclosure: zh
          ? '公开画廊编号和识别码（仅支持公开画廊）'
          : 'public gallery IDs and hashes (public galleries only)',
    );
    await flushSettings();
    expect(enabledFollowSources, {'picacg', 'baihehui', 'jm', 'ehentai'});
    await tester.tap(find.byType(SwitchListTile).at(4));
    await settle(tester);
    await flushSettings();
    expect(enabledFollowSources, {'picacg', 'baihehui', 'jm'});
    await tester.pumpWidget(const SizedBox.shrink());
    appdata.implicitData.remove('privateFollowSources');
    appdata.implicitData.remove('privateFollowCopySession');
    ComicSourceManager().remove('copy_manga');
    ComicSourceManager().remove('baihehui');
    ComicSourceManager().remove('jm');
    ComicSourceManager().remove('ehentai');
  });

  test('remote-only updates stay read until a newer marker arrives', () {
    const folder = 'Revision checks';
    final db = App.favorites;
    db.createFolder(folder);
    db.prepareTableForFollowUpdates(folder);
    final type = ComicType.fromKey('jm');
    db.addComic(
      folder,
      FavoriteItem(
        id: 'jm42',
        name: 'Fixture',
        coverPath: '',
        author: '',
        type: type,
        tags: [],
      ),
    );
    appdata.settings['followUpdatesFolder'] = folder;
    void mark(int seconds) =>
        db.applyRemoteUpdates(folder, {('jm', 'jm42'): seconds});
    mark(1704067200);
    expect(db.countUpdates(folder), 1);
    db.markAsRead('jm42', type);
    mark(1704067200);
    mark(1704067199);
    expect(db.countUpdates(folder), 0);
    mark(1704067201);
    expect(db.countUpdates(folder), 1);
    db.markAsRead('jm42', type);
    appdata.settings['followUpdatesFolder'] = null;
    mark(1704067202);
    expect(db.countUpdates(folder), 0);
  });

  test(
    'update checks establish a baseline, batch alerts and ignore stale results',
    () async {
      const folder = 'Checks';
      final source = await ComicSourceParser().createAndParse('''
class CheckSource extends ComicSource {
  name = "Offline"
  key = "checks"
  version = "1.0.0"
  date = "2026-01-09"
  comic = {
    loadInfo: (id) => ({ title: id, cover: "", updateTime: this.date, tags: {} })
  }
}
''', 'checks.js');
      ComicSourceManager().add(source);
      App.favorites.createFolder(folder);
      appdata.settings['followUpdatesFolder'] = folder;
      for (final id in ['a', 'b']) {
        App.favorites.addComic(
          folder,
          FavoriteItem(
            id: id,
            name: id,
            coverPath: '',
            author: '',
            type: ComicType.fromKey('checks'),
            tags: [],
          ),
        );
      }
      App.favorites.prepareTableForFollowUpdates(folder);
      final notifications = <int>[];
      Future<UpdateProgress> check({
        bool baseline = false,
        bool manual = true,
      }) => updateFolder(
        folder,
        manual,
        initialize: baseline,
        onUpdates: (n) async {
          notifications.add(n);
        },
      ).last;
      final initial = await check(baseline: true);
      expect(initial.errors, 0);
      expect(initial.updated, 0);
      expect(App.favorites.getUpdates(folder), isEmpty);
      expect(notifications, isEmpty);
      JsEngine().runCode('ComicSource.sources.checks.date = "2026-10-01"');
      expect((await check(manual: false)).updated, 0);
      expect((await check()).updated, 2);
      expect((await check()).updated, 0);
      JsEngine().runCode('ComicSource.sources.checks.date = "2026-9-30"');
      expect((await check()).updated, 0);
      expect(
        App.favorites.getUpdates(folder).map((e) => e.updateTime),
        everyElement('2026-10-1'),
      );
      expect(notifications, [2]);
      appdata.settings['followUpdatesFolder'] = null;
      JsEngine().runCode('ComicSource.sources.checks.date = "2026-12-15"');
      await check();
      expect(notifications, [2]);
    },
  );

  testWidgets(
    'the gallery scrolls, swiping the title removes only its saved pictures',
    (tester) async {
      final manager = ImageFavoriteManager();
      for (final name in ['Gallery', 'Other']) {
        manager.addOrUpdateOrDelete(
          ImageFavoritesComic(
            name,
            [
              ImageFavoritesEp(
                '1',
                1,
                [
                  for (final page in [1, 2, 3, 4, 5])
                    ImageFavorite(
                      page,
                      'sample$page',
                      false,
                      '1',
                      name,
                      1,
                      'library',
                      'Chapter',
                    ),
                ],
                'Chapter',
                20,
              ),
            ],
            name,
            'library',
            [],
            [],
            DateTime(2026),
            'Artist',
            {},
            '',
            20,
          ),
        );
      }
      await tester.runAsync(() async {
        final sample = await File('assets/app_icon.png').readAsBytes();
        for (final book in manager.getAll()) {
          for (final image in book.images) {
            await ImageFavoritesProvider(image).writeToCache(sample);
          }
        }
      });
      final removed = ImageFavoritesProvider(
        manager.find('Gallery', 'library')!.images.first,
      );
      final kept = ImageFavoritesProvider(
        manager.find('Other', 'library')!.images.first,
      );
      await show(tester, const ImageFavoritesPage());
      await tester.drag(find.byType(ListView).first, const Offset(-286, 0));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(manager.imageCount, 10);
      await tester.drag(find.text('Gallery'), const Offset(-288, 0));
      await settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'.tl));
      await settle(tester);
      expect(manager.imageCount, 5);
      expect(find.text('Gallery'), findsNothing);
      expect(find.text('Other'), findsOneWidget);
      expect(manager.find('Other', 'library')?.images.length, 5);
      await tester.runAsync(() async {
        expect(await removed.readFromCache(), isNotNull);
      });
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(manager.imageCount, 10);
      expect(find.text('Gallery'), findsOneWidget);
      await tester.drag(find.text('Gallery'), const Offset(288, 0));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'.tl));
      await settle(tester);
      await tester.pump(const Duration(seconds: 16));
      await settle(tester);
      expect(find.byTooltip('Undo'.tl), findsNothing);
      await tester.runAsync(() async {
        expect(await removed.readFromCache(), isNull);
        expect(await kept.readFromCache(), isNotNull);
      });
      await tester.tap(find.byIcon(Icons.checklist));
      await settle(tester);
      await tester.tap(find.text('2').first);
      await settle(tester);
      await tester.tap(find.text('3').first);
      await settle(tester);
      await tester.tap(find.byType(MenuButton));
      await settle(tester);
      await tester.tap(find.text('Delete'.tl));
      await settle(tester);
      List<int> saved() =>
          manager.find('Other', 'library')!.images.map((i) => i.page).toList();
      expect(saved(), [1, 4, 5]);
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(saved(), [1, 3, 4, 5]);
      await tester.tap(find.byTooltip('Undo'.tl));
      await settle(tester);
      expect(saved(), [1, 2, 3, 4, 5]);
      expect(find.byTooltip('Undo'.tl), findsNothing);
    },
  );
}
