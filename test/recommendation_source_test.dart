import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/daily_recommendations.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/recommendation_source.dart';
import 'package:venera/foundation/res.dart';

class _Source extends Fake implements ComicSource {
  _Source({
    this.key = 'fake',
    this.explorePages = const [],
    this.searchPageData,
    this.categoryComicsData,
    List<BaseCategoryPart> parts = const [],
  }) : categoryData = CategoryData(
         title: '',
         categories: parts,
         enableRankingPage: false,
         key: key,
       );

  @override
  final String key;
  @override
  String get version => '1.0.0';
  @override
  bool get isLogged => false;
  @override
  final List<ExplorePageData> explorePages;
  @override
  final SearchPageData? searchPageData;
  @override
  final CategoryComicsData? categoryComicsData;
  @override
  final CategoryData categoryData;
}

class _Dynamic extends Fake implements JSAutoFreeFunction {
  _Dynamic(this.value);
  final Object value;
  @override
  dynamic call(List<dynamic> args) => value;
}

const a = Comic('A', '', '1', null, null, '', 'fake', null, null);
const b = Comic('B', '', '2', null, null, '', 'fake', null, null);
const part = ExplorePagePart('', [b], null);
const list = ExplorePageType.multiPageComicList;
const category = CategoryItem(
  'Art',
  PageJumpTarget('fake', 'category', {
    'category': 'native',
    'param': 'id',
    'options': ['custom'],
  }),
);
const keyword = CategoryItem(
  'Cat',
  PageJumpTarget('fake', 'search', {
    'keyword': 'tag:cat',
    'options': ['explicit'],
  }),
);

Future<List<Comic>> load(
  ComicSource source, {
  String? tag,
  List<String> pages = const ['one'],
  bool allow = false,
}) => loadRecommendationPage(
  source,
  tag: tag,
  explorePages: pages,
  allowSearch: allow,
  language: 'chinese',
);

LinkedHashMap<String, String> _options(String key) =>
    LinkedHashMap<String, String>()..[key] = '';

void main() {
  test(
    'enabled order skips foreign and unusable tabs, retries once on error',
    () async {
      final calls = <Object?>[];
      final source = _Source(
        explorePages: [
          ExplorePageData(
            'two',
            list,
            null,
            (next) async {
              calls.add(next);
              return const Res([a]);
            },
            null,
            null,
          ),
          ExplorePageData(
            'one',
            list,
            (page) async {
              calls.add(page);
              return const Res.error('offline');
            },
            null,
            null,
            null,
          ),
          ExplorePageData(
            'skip',
            ExplorePageType.override,
            null,
            null,
            null,
            null,
          ),
        ],
      );
      expect(await load(source, pages: ['other', 'skip', 'one', 'two']), [a]);
      expect(calls, [1, null]);
      await expectLater(load(source), throwsA(isA<Exception>()));
      expect(await load(source, pages: []), isEmpty);
    },
  );

  test('empty pages stop after two distinct tabs', () async {
    final calls = <String>[];
    final source = _Source(
      explorePages: [
        for (final name in ['one', 'two', 'three'])
          ExplorePageData(
            name,
            list,
            (_) async {
              calls.add(name);
              return const Res(<Comic>[]);
            },
            null,
            null,
            null,
          ),
      ],
    );
    expect(await load(source, pages: ['one', 'one', 'two', 'three']), isEmpty);
    expect(calls, ['one', 'two']);
  });

  test('multipart and mixed preserve order and duplicates', () async {
    final source = _Source(
      explorePages: [
        ExplorePageData(
          'one',
          ExplorePageType.singlePageWithMultiPart,
          null,
          null,
          () async => const Res([part, part]),
          null,
        ),
        ExplorePageData('mixed', ExplorePageType.mixed, null, null, null, (
          page,
        ) async {
          expect(page, 1);
          return const Res([
            [a],
            part,
            [a],
          ]);
        }),
      ],
    );
    expect(await load(source), [b, b]);
    expect(await load(source, pages: ['mixed']), [a, b, a]);
  });

  test(
    'all random entries, isolated dynamic failure and supported targets only',
    () {
      final parts = [
        const FixedCategoryPart('', [
          category,
          CategoryItem('bad', PageJumpTarget('fake', 'other', null)),
        ]),
        DynamicCategoryPart('', _Dynamic('bad'), 'fake'),
        RandomCategoryPart('', [
          keyword,
          CategoryItem('Dog', PageJumpTarget.parse('fake', 'search:dog')),
        ], 1),
        DynamicCategoryPart(
          '',
          _Dynamic([
            {'label': 'Bird', 'target': 'search:bird'},
          ]),
          'fake',
        ),
      ];
      expect(recommendationCategories(_Source(parts: parts)), isEmpty);
      final source = _Source(
        parts: parts,
        searchPageData: SearchPageData(
          null,
          (_, _, _) async => const Res([a]),
          null,
        ),
      );
      expect(recommendationCategories(source).map((e) => e.label), [
        'Cat',
        'Dog',
        'Bird',
      ]);
    },
  );

  for (final dynamicOptions in [false, true]) {
    test(
      'category params, conditions and partial options, dynamic=$dynamicOptions',
      () async {
        final groups = [
          CategoryComicsOptions('', _options('hidden'), ['native'], ['native']),
          CategoryComicsOptions('', _options('first'), [], null),
          CategoryComicsOptions('', _options('other'), [], ['other']),
          CategoryComicsOptions('', _options('default'), [], ['native']),
        ];
        final source = _Source(
          parts: const [
            FixedCategoryPart('', [category]),
          ],
          categoryComicsData: CategoryComicsData(
            options: dynamicOptions ? null : groups,
            optionsLoader: dynamicOptions
                ? (name, param) async {
                    expect([name, param], ['native', 'id']);
                    return Res(groups);
                  }
                : null,
            load: (name, param, options, page) async {
              expect(
                [name, param, options, page],
                [
                  'native',
                  'id',
                  ['custom', 'default'],
                  1,
                ],
              );
              return const Res([a]);
            },
          ),
        );
        expect(await load(source, tag: 'ART'), [a]);
      },
    );
  }

  test(
    'native search uses target options, unmatched search requires permission',
    () async {
      final calls = <Object>[];
      final source = _Source(
        parts: const [
          FixedCategoryPart('', [keyword]),
        ],
        searchPageData: SearchPageData(
          [SearchOptions(_options('first'), '', '', 'default')],
          (query, page, options) async {
            calls.add([query, page, options]);
            return const Res([b, a]);
          },
          null,
        ),
      );
      expect(await load(source, tag: 'cat'), [b, a]);
      expect(await load(source, tag: 'other'), isEmpty);
      expect(await load(source, tag: 'Other', allow: true), [b, a]);
      expect(calls, [
        [
          'tag:cat',
          1,
          ['explicit'],
        ],
        [
          'Other',
          1,
          ['default'],
        ],
      ]);
    },
  );

  test(
    'cursor search applies language once and propagates failure without explore',
    () async {
      final calls = <Object?>[];
      final source = _Source(
        key: 'ehentai',
        explorePages: [
          ExplorePageData(
            'one',
            list,
            (_) async => const Res([a]),
            null,
            null,
            null,
          ),
        ],
        searchPageData: SearchPageData(null, null, (
          query,
          next,
          options,
        ) async {
          calls.add([query, next]);
          return const Res.error('failed');
        }),
      );
      for (final tag in ['art', 'art language:english']) {
        await expectLater(
          load(source, tag: tag, allow: true),
          throwsA(isA<Exception>()),
        );
      }
      expect(calls, [
        ['art language:chinese', null],
        ['art language:english', null],
      ]);
      expect(await load(source, tag: 'art'), isEmpty);
    },
  );
  group('daily deck', () {
    DailyFeed feed(
      List<ComicSource> installed, {
      int day = 12,
      Set<String> sources = const {},
      Set<String> tags = const {},
      Set<String>? search,
      bool enabled = true,
      List<String> explore = const ['one'],
    }) => DailyFeed(
      date: DateTime(2026, 12, day),
      selection: DailySelection(enabled: enabled, sources: sources, tags: tags),
      installed: installed,
      explore: explore,
      search: search,
      language: 'none',
    );
    test(
      'overlapping daily requests share work only for the same source instance',
      () async {
        int calls = 0;
        final gate = Completer<Res<List<Comic>>>();
        _Source source() => _Source(
          explorePages: [
            ExplorePageData(
              'one',
              list,
              (_) {
                calls++;
                return gate.future;
              },
              null,
              null,
              null,
            ),
          ],
        );
        final original = source();
        final requests = [
          feed([original]).fetch().last,
          feed([original]).fetch().last,
          feed([source()]).fetch().last,
        ];
        await Future<void>.delayed(Duration.zero);
        gate.complete(const Res([a]));
        await Future.wait(requests);
        expect(calls, 2);
        await feed([original]).fetch().last;
        expect(calls, 3);
      },
    );

    test(
      'only enabled sources run, a failed source does not discard the other results',
      () async {
        final calls = <String>[];
        _Source source(String key, List<Comic>? results) => _Source(
          key: key,
          explorePages: [
            ExplorePageData(
              'one',
              list,
              (_) async {
                calls.add(key);
                if (results == null) throw Exception('offline');
                return Res(results);
              },
              null,
              null,
              null,
            ),
          ],
        );
        final pool = [
          source('unselected', null),
          source('offline', null),
          source('fake', [
            a,
            b,
            b,
            const Comic(' A ', '', '3', null, null, '', 'fake', null, null),
          ]),
        ];
        final picks = await feed(
          pool,
          sources: {'fake', 'offline'},
        ).fetch().last;
        expect(picks.map((c) => c.title.trim()), unorderedEquals(['A', 'B']));
        expect(calls, unorderedEquals(['fake', 'offline']));
        calls.clear();
        for (final f in [
          feed(pool, enabled: false),
          feed(pool, explore: []),
          feed(pool, sources: {'missing'}),
        ]) {
          expect(await f.fetch().isEmpty, isTrue);
        }
        expect(calls, isEmpty);
      },
    );

    test(
      'native matches take priority, custom terms respect the search allowlist',
      () async {
        final queries = <String>[];
        _Source source(String key, bool native) => _Source(
          key: key,
          parts: native
              ? [
                  const FixedCategoryPart('genre', [keyword]),
                ]
              : [],
          searchPageData: SearchPageData(null, (q, _, _) async {
            queries.add('$key/$q');
            return Res([Comic(q, '', q, null, null, '', key, null, null)]);
          }, null),
        );
        final pool = [source('fake', true), source('other', false)];
        final cards = await feed(
          pool,
          tags: {'Cat', 'Cloud'},
          search: {'other'},
        ).fetch().last;
        expect(queries, unorderedEquals(['fake/tag:cat', 'other/Cloud']));
        expect(cards.length, 2);
        queries.clear();
        expect(
          await feed(pool, tags: {'Flower'}, search: {}).fetch().isEmpty,
          isTrue,
        );
        expect(queries, isEmpty);
      },
    );

    test(
      'a stable daily shuffle is cached until the local date or scope changes',
      () async {
        final root = await Directory.systemTemp.createTemp('picks-cache-');
        App.cachePath = root.path;
        addTearDown(() => root.delete(recursive: true));
        final comics = List.generate(
          15,
          (i) => Comic(
            'No.$i',
            '',
            '$i',
            'artist',
            ['blue'],
            '',
            'fake',
            null,
            null,
          ),
        );
        final pool = [
          _Source(
            explorePages: [
              ExplorePageData(
                'one',
                list,
                (_) async => Res(comics),
                null,
                null,
                null,
              ),
            ],
          ),
        ];
        final current = feed(pool);
        final picks = await current.fetch().last;
        expect(await feed(pool).fetch().last, picks);
        expect(await feed(pool, day: 13).fetch().last, isNot(picks));
        await current.save(picks);
        expect(await feed(pool).cached(), picks);
        expect(await feed(pool, day: 13).cached(), isEmpty);
        expect(await feed(pool, tags: {'Art'}).cached(), isEmpty);
        expect(await feed(pool, explore: []).cached(), isEmpty);
        expect(await feed([]).cached(), isEmpty);
        await File('${root.path}/daily-picks.json').writeAsString('{');
        expect(await feed(pool).cached(), isEmpty);
      },
    );
  });
}
