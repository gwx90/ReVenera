import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/utils/translations.dart';

const _old = Comic('Old title', '', '1', null, null, '', 'test', null, null);
const _new = Comic('New title', '', '1', null, null, '', 'test', null, null);
const _other = Comic('Other', '', '2', null, null, '', 'test', null, null);

class _Source extends Fake implements ComicSource {
  _Source(ExplorePageData page) : explorePages = [page];

  @override
  final List<ExplorePageData> explorePages;
  @override
  String get key => 'test';
  @override
  bool get enableTagsTranslate => false;
  @override
  Map<String, Map<String, String>>? get translations => null;
}

Widget _explore(ExplorePageData page) {
  final source = _Source(page);
  ComicSourceManager().add(source);
  addTearDown(() => ComicSourceManager().remove(source.key));
  appdata.settings['explore_pages'] = [page.title];
  return MaterialApp(
    home: Material(
      child: NaviPane(
        observer: NaviObserver(),
        navigatorKey: GlobalKey<NavigatorState>(),
        paneItems: [
          PaneItemEntry(
            label: 'Home',
            icon: Icons.home,
            activeIcon: Icons.home,
          ),
          PaneItemEntry(
            label: 'Explore',
            icon: Icons.explore,
            activeIcon: Icons.explore,
          ),
        ],
        paneActions: [],
        pageBuilder: (_) => const ExplorePage(),
      ),
    ),
  );
}

Future<void> _pumpRefresh(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

Future<void> _dragList(WidgetTester tester, Offset offset) async {
  final target = find.byType(ExpressiveRefreshIndicator);
  // Desktop scroll views need a frame to switch from mouse to touch physics.
  // Cancel the initial contact so it cannot open a comic.
  final touch = await tester.startGesture(tester.getCenter(target));
  await touch.cancel();
  await tester.pump();
  await tester.drag(target, offset);
}

Future<void> _pull(WidgetTester tester) async {
  await _dragList(tester, const Offset(0, 350));
  await _pumpRefresh(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    appdata.settings['language'] = 'en-US';
    appdata.settings['showFavoriteStatusOnTile'] = false;
  });
  setUp(() => appdata.settings['comicListDisplayMode'] = 'paging');

  testWidgets('section titles wrap without shrinking View more', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    const title = 'A long section title that needs more than one line';
    await tester.pumpWidget(
      _explore(
        ExplorePageData(
          'parts',
          ExplorePageType.singlePageWithMultiPart,
          null,
          null,
          () async => const Res([
            ExplorePagePart(title, [], PageJumpTarget('test', 'search', null)),
          ]),
          null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.widgetWithText(TextButton, 'View more'.tl);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    expect(
      tester.getTopLeft(action).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text(title)).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final kind in ['page', 'cursor', 'mixed', 'parts']) {
    testWidgets(
      'Explore $kind shares one refresh between short pulls and the FAB',
      (tester) async {
        final first = Completer<Comic>();
        final pull = Completer<Comic>();
        final fab = Completer<Comic>();
        final requests = <Object?>[];
        Future<Comic> load(Object? position) {
          requests.add(position);
          return [first, pull, fab][requests.length - 1].future;
        }

        final page = ExplorePageData(
          kind,
          switch (kind) {
            'mixed' => ExplorePageType.mixed,
            'parts' => ExplorePageType.singlePageWithMultiPart,
            _ => ExplorePageType.multiPageComicList,
          },
          kind == 'page' ? (p) async => Res([await load(p)], subData: 1) : null,
          kind == 'cursor' ? (next) async => Res([await load(next)]) : null,
          kind == 'parts'
              ? () async => Res([
                  ExplorePagePart('Section', [await load(null)], null),
                ])
              : null,
          kind == 'mixed'
              ? (p) async => Res(<Object>[
                  [await load(p)],
                  const ExplorePagePart('Section', [], null),
                ], subData: requests.length == 1 ? 2 : 1)
              : null,
        );
        await tester.pumpWidget(_explore(page));
        await tester.pump();
        final button = find.byTooltip('Refresh'.tl);
        expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
        expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
        await tester.tap(button);
        await _pumpRefresh(tester);
        expect(requests, hasLength(1));
        first.complete(_old);
        await _pumpRefresh(tester);
        expect(find.text(_old.title), findsOneWidget);
        expect(find.byType(ExpressiveLoadingIndicator), findsNothing);

        await _pull(tester);
        expect(requests, hasLength(2));
        expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
        final indicator = tester.state<RefreshIndicatorState>(
          find.byType(RefreshIndicator),
        );
        var finished = false;
        indicator.show().then((_) => finished = true);
        await tester.tap(button);
        await _pumpRefresh(tester);
        expect(requests, hasLength(2));
        expect(find.text(_old.title), findsOneWidget);
        expect(finished, isFalse);

        pull.completeError(StateError('offline'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
        expect(finished, isTrue);
        expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
        expect(find.text(_old.title), findsOneWidget);
        expect(find.byType(NetworkError), findsNothing);

        await tester.tap(button);
        await tester.tap(button);
        await _pumpRefresh(tester);
        expect(find.text(_old.title), findsOneWidget);
        expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
        expect(
          requests,
          List.filled(3, kind == 'page' || kind == 'mixed' ? 1 : null),
        );
        finished = false;
        indicator.show().then((_) => finished = true);
        await _pumpRefresh(tester);
        expect(finished, isFalse);
        fab.complete(_new);
        await tester.pumpAndSettle();
        expect(finished, isTrue);
        expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
        expect(find.text(_new.title), findsOneWidget);
        expect(find.text(_old.title), findsNothing);
        expect(requests, hasLength(3));
      },
    );
  }

  testWidgets(
    'failed paging refresh retains the current page and cached pages',
    (tester) async {
      final requests = <int>[];
      final refresh = Completer<Res<List<Comic>>>();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ComicList(
              loadPage: (page) async {
                requests.add(page);
                if (requests.length == 3) return refresh.future;
                return Res([page == 1 ? _old : _other], subData: 2);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'.tl));
      await tester.pumpAndSettle();
      await _pull(tester);
      await tester.tap(find.text('Back'.tl));
      await tester.pump();
      expect(find.text(_other.title), findsOneWidget);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      refresh.complete(const Res.error('offline'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(_other.title), findsOneWidget);
      await tester.tap(find.text('Back'.tl));
      await tester.pumpAndSettle();
      expect(find.text(_old.title), findsOneWidget);
      expect(requests, [1, 2, 1]);
    },
  );

  testWidgets(
    'continuous refresh replaces the cursor and ignores a late next page',
    (tester) async {
      appdata.settings['comicListDisplayMode'] = 'continuous';
      final requests = <String?>[];
      final next = Completer<Res<List<Comic>>>();
      final refresh = Completer<Res<List<Comic>>>();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ComicList(
              loadNext: (cursor) async {
                requests.add(cursor);
                if (requests.length == 1) {
                  return const Res([_old], subData: 'old');
                }
                if (cursor == 'old') return next.future;
                if (cursor == null) return refresh.future;
                return const Res([_other]);
              },
            ),
          ),
        ),
      );
      await _pumpRefresh(tester);
      await _pull(tester);
      expect(requests, [null, 'old', null]);
      expect(find.text(_old.title), findsOneWidget);
      refresh.complete(const Res([_new], subData: 'fresh'));
      await tester.pumpAndSettle();
      next.complete(const Res.error('stale failure'));
      await tester.pumpAndSettle();
      expect(requests, [null, 'old', null, 'fresh']);
      expect(find.text(_new.title), findsOneWidget);
      expect(find.text(_other.title), findsOneWidget);
      expect(find.textContaining('stale failure'), findsNothing);
    },
  );

  testWidgets('a failed refresh does not restart an in-flight next page', (
    tester,
  ) async {
    appdata.settings['comicListDisplayMode'] = 'continuous';
    final requests = <int>[];
    final next = Completer<Res<List<Comic>>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ComicList(
            loadPage: (page) async {
              requests.add(page);
              if (page == 2) return next.future;
              if (requests.length == 1) return const Res([_old], subData: 2);
              return const Res.error('offline');
            },
          ),
        ),
      ),
    );
    await _pumpRefresh(tester);
    await _pull(tester);
    await tester.pump(const Duration(seconds: 3));
    next.complete(const Res([_other], subData: 2));
    await tester.pumpAndSettle();
    expect(requests, [1, 2, 1]);
    expect(find.text(_old.title), findsOneWidget);
    expect(find.text(_other.title), findsOneWidget);
  });

  for (final succeeds in [false, true]) {
    testWidgets(
      'mixed accepts a pending next page only if refresh fails (success=$succeeds)',
      (tester) async {
        final next = Completer<Res<List<Object>>>();
        final requests = <int>[];
        final page = ExplorePageData(
          'Sections',
          ExplorePageType.mixed,
          null,
          null,
          null,
          (p) async {
            requests.add(p);
            if (p == 2) return next.future;
            if (requests.length == 1) {
              return const Res([
                [_old],
              ], subData: 2);
            }
            if (!succeeds) return const Res.error('offline');
            return const Res([
              [_new],
            ], subData: 1);
          },
        );
        await tester.pumpWidget(_explore(page));
        await _pumpRefresh(tester);
        await _dragList(tester, const Offset(0, -180));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(ListLoadingIndicator), findsOneWidget);
        await _pull(tester);
        await tester.pump(const Duration(seconds: 3));
        next.complete(
          const Res([
            [_other],
          ], subData: 2),
        );
        await _pumpRefresh(tester);
        expect(requests, [1, 2, 1]);
        expect(find.text(succeeds ? _new.title : _old.title), findsOneWidget);
        expect(
          find.text(_other.title),
          succeeds ? findsNothing : findsOneWidget,
        );
        expect(find.byType(ListLoadingIndicator), findsNothing);
      },
    );
  }

  testWidgets(
    'remount restores completed data and ignores a disposed refresh',
    (tester) async {
      final bucket = PageStorageBucket();
      final refresh = Completer<Res<List<Comic>>>();
      var count = 0;
      Widget host(bool visible) => MaterialApp(
        home: PageStorage(
          bucket: bucket,
          child: Material(
            child: visible
                ? ComicList(
                    key: const PageStorageKey('list'),
                    enablePageStorage: true,
                    loadPage: (_) async {
                      if (++count == 1) return const Res([_old], subData: 1);
                      return refresh.future;
                    },
                  )
                : null,
          ),
        ),
      );
      await tester.pumpWidget(host(true));
      await tester.pumpAndSettle();
      await _pull(tester);
      await tester.pumpWidget(host(false));
      await tester.pumpWidget(host(true));
      refresh.complete(const Res([_new], subData: 1));
      await tester.pumpAndSettle();
      expect(count, 2);
      expect(find.text(_old.title), findsOneWidget);
      expect(find.text(_new.title), findsNothing);
    },
  );
}
