// Run explicitly with the same native flutter_qjs setup as home_smoke.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/daily_recommendations.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

const _title = 'Moonrise Station';
const _preview = String.fromEnvironment('DETAILS_PREVIEW_DIR');

class _Offline extends Fake implements DataSync {
  @override
  void onDataChanged() {}
}

// Render actual elevation in optional previews instead of test shadow outlines.
class _PreviewBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

void main() {
  if (_preview.isNotEmpty) _PreviewBinding();
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String cover;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('revenera-details-');
    App.dataPath = dir.path;
    App.cachePath = dir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_memory_info'),
          (_) async => null,
        );
    DataSync.instance = _Offline();
    await appdata.init();
    await App.favorites.init();
    await AppTranslation.init();
    await JsEngine().init();
    await ComicSourceManager().init();
    await App.history.init();
    await App.local.init();
    App.mainNavigatorKey = App.rootNavigatorKey;
    appdata.settings['explore_pages'] = ['Shelf'];
    appdata.settings['language'] = 'en-US';
    // Reader.onRead expects a folder name even in a fresh database.
    appdata.settings['followUpdatesFolder'] = null;
    if (_preview.isNotEmpty) await _loadPreviewFonts();
    cover = await _coverFixture(dir);
    final source = await ComicSourceParser().createAndParse('''
class Station extends ComicSource {
  name = "Paper Moon"
  key = "station"
  version = "1.0.0"
  explore = [{title: "Shelf", type: "multiPageComicList", load: () =>
    ({comics: [{id:"book", title:"$_title", cover:"$cover"}], maxPage:1})}]
  comic = {
    loadInfo: () => this.hold
        ? new Promise(resolve => { this.finish = () => resolve(this.details) })
        : this.details,
    loadEp: () => { throw new Error("No network in this fixture") },
    loadComments: () => ({comments:[], maxPage:1}),
    starRating: (id, rating) => { this.rating = rating },
    likeComment: () => 1,
    voteComment: (id, sub, comment, up, cancel) => cancel ? 0 : (up ? 1 : -1),
    likeComic: (id, liked) => { this.liked = !liked },
    onClickTag: (ns, name) => { this.tag = ns + "/" + name }
  }
}
''', 'station.js');
    ComicSourceManager().add(source);
  });
  tearDownAll(() async {
    App.mainNavigatorKey = null;
    App.favorites.close();
    App.local.dispose();
    App.history.close();
    JsEngine().dispose();
    await dir.delete(recursive: true);
  });

  Map<String, dynamic> book() => {
    'title': _title,
    'subtitle': 'Mira Lin',
    'cover': cover,
    'description': 'At dusk, a train pulls into an abandoned station. Its only passenger has a ticket dated tomorrow.',
    'stars': 4.5,
    'isLiked': false,
    'likesCount': 145,
    'commentCount': 36,
    'tags': {
      'Genre': ['Mystery', 'Fantasy', 'Adventure'],
      'Artist': ['Mira Lin'],
    },
    'chapters': {for (var i = 1; i <= 22; i++) 'ep$i': 'Chapter $i'},
    'updateTime': '2026-04-25T12:00:00Z',
    'comments': [
      {
        'userName': 'Rowan',
        'content': 'I love the quiet landscapes.',
        'time': 'Yesterday',
      },
      {'userName': 'Iris', 'content': 'What a great ending.'},
    ],
    'thumbnails': [cover, cover],
    'recommend': [
      {'id': 'other', 'cover': cover, 'title': 'Firefly Express'},
    ],
  };

  Future<void> open(
    WidgetTester tester,
    Map<String, dynamic> details, {
    bool daily = false,
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.light,
    double scale = 1,
    bool reducedMotion = false,
    String sourceKey = 'station',
  }) async {
    JsEngine().runCode('void (ComicSource.sources.station.hold = $daily)');
    JsEngine().runCode(
      'void (ComicSource.sources.station.details = ${jsonEncode(details)})',
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    var theme = readerTheme(
      brightness: brightness,
      primary: themeSeeds['purple']!,
    );
    if (_preview.isNotEmpty) {
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'BookPreview'),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reducedMotion,
          ),
          child: WindowFrame(child!),
        ),
        theme: theme,
        home: Material(
          child: daily
              ? const Column(
                  children: [DailyRecommendations(height: 260, gap: 36)],
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
    if (daily) {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.text(_title).evaluate().isNotEmpty &&
            find.byType(ExpressiveLoadingIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text(_title));
    } else {
      App.rootContext.to(
        () => ComicPage(
          id: 'book',
          sourceKey: sourceKey,
          title: details['title'],
          cover: details['cover'],
        ),
      );
    }
    await tester.pump();
    if (daily) {
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(find.text('Read'.tl), findsNothing);
      await _capture(tester, 'loading');
      JsEngine().runCode('ComicSource.sources.station.finish()');
      for (var i = 0; i < 30 && find.text('Read'.tl).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }
    await tester.pumpAndSettle();
    expect(find.byType(ComicPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  // The reader is the boundary of these tests. Leave pages offline and
  // inspect the actual route arguments without writing any new history.
  Future<Reader> enterReader(WidgetTester tester, Finder control) async {
    Log.isMuted = true;
    try {
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return tester.widget<Reader>(find.byType(Reader));
    } finally {
      Log.isMuted = false;
    }
  }

  Finder control(String name) => find.widgetWithText(FilledButton, name.tl);

  BorderRadius corners(WidgetTester tester, Finder target) {
    final button = tester.widget<FilledButton>(target);
    final shape = button.style!.shape!.resolve({}) as RoundedRectangleBorder;
    return shape.borderRadius.resolve(
      Directionality.of(tester.element(target)),
    );
  }

  void expectReadingControls(WidgetTester tester, {required bool resume}) {
    final primary = control(resume ? 'Continue' : 'Read');
    final download = control('Download');
    final keySize = tester.getSize(download);
    expect(keySize.width, keySize.height);
    expect(keySize.width, greaterThanOrEqualTo(48));
    final page = corners(tester, primary);
    expect(page.topLeft, page.bottomRight);
    expect(page.topLeft, isNot(page.topRight));
    final tile = corners(tester, download);
    expect(tile.topLeft, tile.topRight);
    expect(tile.topLeft.x, lessThan(keySize.width / 2));
    if (resume) {
      final restart = control('Start over');
      expect(tester.getSize(restart), keySize);
      expect(corners(tester, restart), tile);
      expect(tester.getCenter(restart).dy, tester.getCenter(download).dy);
    } else {
      expect(control('Start over'), findsNothing);
    }
  }

  testWidgets('half stars display and submit the same source score', (
    tester,
  ) async {
    final source = ComicSource.find('station')!;
    source.data['account'] = true;
    addTearDown(() => source.data.remove('account'));
    await open(tester, book(), size: const Size(320, 680));
    await tester.tap(find.byType(StarRating).first);
    await tester.pumpAndSettle();
    final submit = control('Submit');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(find.text('Not rated'.tl), findsOneWidget);
    final rect = tester.getRect(find.byType(RatingWidget));
    await tester.tapAt(rect.topLeft + Offset(rect.width * .65, 24));
    await tester.pumpAndSettle();
    expect(find.text('3.5 / 5'), findsOneWidget);
    expect(find.byIcon(Icons.star_half_rounded), findsWidgets);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(JsEngine().runCode('ComicSource.sources.station.rating'), 7);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('comment actions wrap, vote, like and reply at large type', (
    tester,
  ) async {
    final comment = Comment.fromJson({
      'id': 'a',
      'userName': 'A',
      'content': 'B',
      'score': 0,
      'replyCount': 123456,
    });
    var replied = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 150,
                child: CommentActions(
                  comment: comment,
                  source: ComicSource.find('station')!,
                  comicId: 'book',
                  subId: 'ep',
                  onReply: () => replied = true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (final button in find.byType(FilledButton).evaluate()) {
      expect(button.size!.shortestSide, greaterThanOrEqualTo(48));
    }
    for (final label in ['Upvote', 'Downvote', 'Downvote', 'Like', 'Replies']) {
      await tester.tap(find.byTooltip(label.tl));
      await tester.pumpAndSettle();
      if (label == 'Upvote') expect(comment.voteStatus, 1);
    }
    expect(comment.voteStatus, 0);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(replied, isTrue);
  });

  testWidgets('a Daily Pick keeps its hero and reaches the source actions', (
    tester,
  ) async {
    await open(tester, book(), daily: true);
    final route = tester.widget<ComicPage>(find.byType(ComicPage));
    expect(route.heroID, isNotNull);
    expect(
      find.byWidgetPredicate(
        (w) => w is Hero && w.tag == 'cover${route.heroID}',
      ),
      findsOneWidget,
    );
    expect(find.text('Read'.tl).hitTestable(), findsOneWidget);
    expect(find.text('Favorite'.tl).hitTestable(), findsOneWidget);
    expectReadingControls(tester, resume: false);
    expect(
      find.ancestor(
        of: find.bySemanticsLabel('Cover'.tl),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient != null,
        ),
      ),
      findsNothing,
    );
    await _capture(tester, 'light');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.text('145'));
    await tester.pumpAndSettle();
    expect(JsEngine().runCode('ComicSource.sources.station.liked'), true);
    expect(find.text('146'), findsOneWidget);
    await tester.tap(find.text('Download'.tl));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final reader = await enterReader(tester, find.text('Read'.tl));
    expect(reader.cid, 'book');
    expect(reader.initialChapter, isNull);
  });

  testWidgets('group order preserves the absolute chapter passed to Reader', (
    tester,
  ) async {
    final details = book()
      ..['chapters'] = {
        'Part I': {'a': 'Departure', 'b': 'Rain'},
        'Part II': {'c': 'The bridge', 'd': 'Summer'},
      };
    await open(tester, details, size: const Size(800, 1000));
    await _capture(tester, 'wide');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    expect(
      tester.widget<AppTabBar>(find.byType(AppTabBar)).controller!.length,
      2,
    );
    await tester.tap(find.text('Part II'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Order'.tl));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Summer')).dx,
      lessThan(tester.getCenter(find.text('The bridge')).dx),
    );
    final reader = await enterReader(tester, find.text('Summer'));
    expect(reader.initialChapter, 4);
  });

  testWidgets(
    'dark mode resumes in the right group, including its first page',
    (tester) async {
      final details = book()
        ..['chapters'] = {
          'Part I': {'a': 'Dawn', 'b': 'A letter'},
          'Part II': {'c': 'Beyond the sea', 'd': 'Night train'},
        };
      final history = History.fromModel(
        model: ComicDetails.fromJson({
          ...details,
          'sourceKey': 'station',
          'comicId': 'book',
        }),
        ep: 1,
        group: 2,
        page: 1,
        readChapters: {'1-1', '1-2'},
      )..maxPage = 16;
      App.history.addHistory(history);
      addTearDown(App.history.clearHistory);
      await open(tester, details, brightness: Brightness.dark);
      expect(find.text('Continue'.tl).hitTestable(), findsOneWidget);
      expect(find.textContaining('Part II · Beyond the sea'), findsOneWidget);
      expect(
        tester
            .widget<ReadingProgressWave>(find.byType(ReadingProgressWave))
            .value,
        1 / 16,
      );
      expect(find.text('Start over'.tl).hitTestable(), findsOneWidget);
      expectReadingControls(tester, resume: true);
      await _capture(tester, 'dark');
      final restart = control('Start over');
      final original = corners(tester, restart);
      final finger = await tester.startGesture(tester.getCenter(restart));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(corners(tester, restart), isNot(original));
      expect(corners(tester, control('Download')), original);
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(corners(tester, restart), original);
      expect(find.byType(Reader), findsNothing);
      final reader = await enterReader(tester, find.text('Continue'.tl));
      expect(reader.initialPage, 1);
      expect(reader.initialChapter, 1);
      expect(reader.initialChapterGroup, 2);
    },
  );

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    final scrollable = find
        .descendant(
          of: find.byType(SmoothCustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(finder, 260, scrollable: scrollable);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(finder), alignment: .32);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('flat history, order, expansion and restart on a narrow phone', (
    tester,
  ) async {
    final details = book();
    final history = History.fromModel(
      model: ComicDetails.fromJson({
        ...details,
        'sourceKey': 'station',
        'comicId': 'book',
      }),
      ep: 3,
      page: 7,
      readChapters: {'1', '2', '3'},
    )..maxPage = 18;
    App.history.addHistory(history);
    addTearDown(App.history.clearHistory);
    await open(tester, details, size: const Size(320, 680));
    await _capture(tester, 'compact');
    expect(find.text('Continue'.tl).hitTestable(), findsOneWidget);
    expectReadingControls(tester, resume: true);
    await reveal(tester, find.text('Chapter 1'));
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Order'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 22'), findsOneWidget);
    final expand = find.textContaining('Show all'.tl);
    await reveal(tester, expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(expand, findsNothing);
    await reveal(tester, find.text('Chapter 1'));
    expect(
      tester.getSize(find.byType(FloatingActionButton)),
      const Size.square(56),
    );
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final reader = await enterReader(tester, find.text('Start over'.tl));
    expect(reader.initialChapter, isNull);
    expect(reader.initialPage, isNull);
  });

  testWidgets(
    'large Chinese controls wrap as a pair and respect reduced motion',
    (tester) async {
      appdata.settings['language'] = 'zh-CN';
      addTearDown(() => appdata.settings['language'] = 'en-US');
      final details = book();
      App.history.addHistory(
        History.fromModel(
          model: ComicDetails.fromJson({
            ...details,
            'sourceKey': 'station',
            'comicId': 'book',
          }),
          ep: 2,
          page: 7,
        ),
      );
      addTearDown(App.history.clearHistory);
      await open(
        tester,
        details,
        size: const Size(320, 800),
        scale: 2,
        reducedMotion: true,
      );
      final restart = control('Start over');
      await reveal(tester, restart);
      expectReadingControls(tester, resume: true);
      expect(find.text('从头开始').hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(control('Continue')).dy,
        lessThan(tester.getTopLeft(restart).dy),
      );
      final original = corners(tester, restart);
      final finger = await tester.startGesture(tester.getCenter(restart));
      await tester.pump(const Duration(milliseconds: 120));
      expect(corners(tester, restart), original);
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(Reader), findsNothing);
    },
  );

  testWidgets(
    'tags pass raw source data, preview and related content stay usable',
    (tester) async {
      await open(tester, book());
      await reveal(tester, find.text('Mystery'));
      await _capture(tester, 'tags');
      final tagButton = find.ancestor(
        of: find.text('Mystery'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(tagButton).height, greaterThanOrEqualTo(48));
      await tester.tap(find.text('Mystery'));
      await tester.pumpAndSettle();
      expect(
        JsEngine().runCode('ComicSource.sources.station.tag'),
        'Genre/Mystery',
      );
      expect(find.text('2026-04-25 12:00:00'), findsOneWidget);
      await reveal(tester, find.text('Rowan'));
      await tester.tap(find.byIcon(Icons.chevron_right_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('Iris').hitTestable(), findsOneWidget);
      await tester.tap(find.text('View more'.tl));
      await tester.pumpAndSettle();
      expect(find.byType(CommentsPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Related'.tl));
      expect(
        tester
            .widget<SliverGridComics>(find.byType(SliverGridComics))
            .comics
            .single
            .id,
        'other',
      );
      await _capture(tester, 'related');
      final reader = await enterReader(tester, find.bySemanticsLabel('Page 2'));
      expect(reader.initialPage, 2);
    },
  );

  testWidgets(
    'large text, long labels and reduced motion fit at 320 logical pixels',
    (tester) async {
      final details = book()
        ..['title'] = 'Moonrise Station and the Last Train to the Sea'
        ..['subtitle'] = 'Mira Lin and the Astronomy Club'
        ..['tags'] = {
          'An exceptionally long namespace': [
            'AnExtremelyLongUnbrokenTagNameThatMustWrap',
          ],
        }
        ..['commentCount'] = 1200001
        ..['comments'] = [
          {
            'userName': 'A very long account name',
            'content': 'A lovely scene.',
            'time': 'One week ago',
          },
          {'userName': 'Another reader', 'content': 'Agreed.'},
        ];
      await open(
        tester,
        details,
        size: const Size(320, 600),
        scale: 2,
        reducedMotion: true,
      );
      for (final target in [
        find.text('Read'.tl),
        find.text('Favorite'.tl),
        find.text('Chapter 1'),
        find.text('AnExtremelyLongUnbrokenTagNameThatMustWrap'),
        find.text('A very long account name'),
        find.text('Related'.tl),
      ]) {
        await reveal(tester, target);
        final rect = tester.getRect(target);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      }
      expect(
        tester.getSize(find.byType(FloatingActionButton)),
        const Size.square(56),
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
    },
  );

  testWidgets(
    'cover, quick favorite and overflow keep their distinct actions',
    (tester) async {
      App.favorites.createFolder('Bookmarks');
      appdata.settings['quickFavorite'] = 'Bookmarks';
      addTearDown(() => appdata.settings['quickFavorite'] = null);
      await open(tester, book(), size: const Size(320, 680));
      await _capture(tester, 'compact-new');
      await tester.tap(find.bySemanticsLabel('Cover'.tl));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.save_alt), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorite'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Bookmarks').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Favorite'.tl));
      await tester.pumpAndSettle();
      final source = ComicSource.find('station')!;
      expect(
        App.favorites.find('book', ComicType(source.intKey)),
        contains('Bookmarks'),
      );
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
      await tester.tap(find.byTooltip('more'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Copy Title'.tl), findsOneWidget);
      expect(find.text('Copy URL'.tl), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'the chapter selector keeps both download options reachable at large type',
    (tester) async {
      await open(tester, book(), size: const Size(320, 640), scale: 2);
      await reveal(tester, find.text('Download'.tl));
      await tester.tap(find.text('Download'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Download All'.tl).hitTestable(), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile).first);
      await tester.pumpAndSettle();
      expect(find.text('Download Selected'.tl).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a minimal source only exposes supported controls in Chinese', (
    tester,
  ) async {
    appdata.settings['language'] = 'zh-CN';
    addTearDown(() => appdata.settings['language'] = 'en-US');
    final source = await tester.runAsync(
      () => ComicSourceParser().createAndParse('''
class Minimal extends ComicSource {
  name = "Minimal"
  key = "minimal"
  version = "1.0.0"
  comic = {loadInfo: () => ({
    title: "Sky", cover: "", tags: {}, isLiked: false, likesCount: 42, stars: 4,
    comments: [{userName:"Mira",content:"Wonderful!"}], updateTime:"Tuesday"
  })}
}
''', 'minimal.js'),
    );
    ComicSourceManager().add(source!);
    addTearDown(() => ComicSourceManager().remove(source.key));
    await open(
      tester,
      {'title': 'Sky', 'cover': ''},
      sourceKey: 'minimal',
      size: const Size(320, 670),
    );
    expect(find.text('阅读').hitTestable(), findsOneWidget);
    expect(find.text('收藏').hitTestable(), findsOneWidget);
    expect(find.text('分享').hitTestable(), findsOneWidget);
    expect(find.text('42'), findsNothing);
    expect(find.text('Tuesday'), findsOneWidget);
    expect(find.text('4.00'), findsOneWidget);
    expect(find.text('View more'.tl), findsNothing);
    expect(find.byType(StarRating), findsOneWidget);
    expect(find.byType(AppTabBar), findsNothing);
  });
}

// An original, local portrait so both the daily card and the detail route
// exercise the real file-backed image provider without a network or goldens.
Future<String> _coverFixture(Directory dir) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  const rect = Rect.fromLTWH(0, 0, 180, 250);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xff201956),
          Color(0xff9658bc),
          Color(0xffff966c),
          Color(0xffffca86),
        ],
        stops: [0, .4, .65, .9],
      ).createShader(rect),
  );
  final light = Paint()..color = const Color(0xffffebb8);
  for (var i = 1; i < 40; i++) {
    canvas.drawCircle(
      Offset((i * 53 % 173).toDouble(), (i * i % 107).toDouble()),
      i % 5 == 0 ? 1.2 : .55,
      light,
    );
  }
  canvas.drawCircle(const Offset(108, 90), 44, light);
  for (var i = 0; i < 3; i++) {
    final ridge = Path()..moveTo(0, 250);
    for (var x = -1; x < 12; x++) {
      ridge.lineTo(
        x * 18,
        95 + 24.0 * i + 11 * (x * i + x * x) % 29 + (5 - (5 - x).abs()) * 7,
      );
    }
    canvas.drawPath(
      ridge..lineTo(180, 250),
      Paint()
        ..color = const [
          Color(0xffac5193),
          Color(0xff633b83),
          Color(0xff39245f),
        ][i],
    );
  }
  final ink = Paint()..color = const Color(0xff190e39);
  canvas.drawRect(const Rect.fromLTWH(0, 197, 180, 7), ink);
  for (var x = 14.0; x < 180; x += 44) {
    canvas.drawRect(Rect.fromLTWH(x, 204, 6, 46), ink);
  }
  for (var x = 42.0; x < 180; x += 47) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 181, 46, 16),
        const Radius.circular(4),
      ),
      ink,
    );
    for (var i = 0; i < 5; i++) {
      canvas.drawRect(Rect.fromLTWH(x + i * 8 + 4, 185, 5, 6), light);
    }
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(360, 500);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return (await File('${dir.path}/station.png')
          .writeAsBytes(data!.buffer.asUint8List()))
      .uri
      .toString();
}

Future<void> _loadPreviewFonts() async {
  final fonts = Directory(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  );
  final loader = FontLoader('BookPreview');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    loader.addFont(
      File('${fonts.path}/Roboto-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  }
  await loader.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_preview.isEmpty) return;
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(() async {
    final image = await captureImage(tester.element(find.byType(ComicPage)));
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_preview/$name.png').writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
