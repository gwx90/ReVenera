import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:venera/utils/io.dart';

import 'app.dart';
import 'appdata.dart';
import 'comic_source/comic_source.dart';
import 'recommendation_source.dart';

class DailySelection {
  final bool enabled;
  final Set<String> sources;
  final Set<String> tags;

  DailySelection({
    this.enabled = true,
    this.sources = const {},
    this.tags = const {},
  });

  factory DailySelection.current() {
    final data = appdata.settings['dailyRecommendations'];
    Set<String> strings(String key) {
      if (data is! Map || data[key] is! List) return {};
      return (data[key] as List)
          .whereType<String>()
          .map((v) => v.trim())
          .where((v) => v.isNotEmpty)
          .toSet();
    }

    return DailySelection(
      enabled: data is! Map || data['enabled'] != false,
      sources: strings('sources'),
      tags: strings('tags'),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'sources': sources.toList(),
    'tags': tags.toList(),
  };
}

/// Each request is limited to one source and one category or search term.
/// A tag never falls back to an unrelated discovery page.
class DailyFeed {
  DailyFeed({
    required DateTime date,
    required this.selection,
    required List<ComicSource> installed,
    required this.explore,
    required this.search,
    required this.language,
  }) : day = date.year * 10000 + date.month * 100 + date.day,
       sources = installed
           .where(
             (s) =>
                 selection.sources.isEmpty || selection.sources.contains(s.key),
           )
           .toList();

  factory DailyFeed.current(DateTime now) {
    final settings = appdata.settings;
    return DailyFeed(
      date: now,
      selection: DailySelection.current(),
      installed: ComicSource.all(),
      explore: List<String>.from(settings['explore_pages']),
      search: (settings['searchSources'] as List?)?.cast<String>().toSet(),
      language: settings['autoAddLanguageFilter'],
    );
  }

  final int day;
  final DailySelection selection;
  final List<ComicSource> sources;
  final List<String> explore;
  final Set<String>? search;
  final String language;

  late final String signature = jsonEncode([
    day,
    selection,
    explore,
    search?.toList(),
    language,
    for (final s in sources) [s.key, s.version, s.isLogged],
  ]);

  bool _searchable(ComicSource source) =>
      (search == null || search!.contains(source.key)) &&
      (source.searchPageData?.loadPage != null ||
          source.searchPageData?.loadNext != null);

  Iterable<(ComicSource, String?)> _requests() sync* {
    final random = Random(day);
    final pool = sources.toList()..shuffle(random);
    if (selection.tags.isEmpty) {
      for (final source in pool) {
        if (source.explorePages.any((p) => explore.contains(p.title))) {
          yield (source, null);
        }
      }
      return;
    }

    final labels = {
      for (final s in pool)
        s.key: recommendationCategories(
          s,
        ).map((c) => c.label.trim().toLowerCase()).toSet(),
    };
    final tags = selection.tags.toList()..shuffle(random);
    final alternatives = <(ComicSource, String)>[];
    for (final tag in tags) {
      final matches = pool.where(
        (s) => labels[s.key]!.contains(tag.toLowerCase()),
      );
      final candidates =
          (matches.isEmpty ? pool.where(_searchable) : matches).toList()
            ..shuffle(random);
      if (candidates.isEmpty) continue;
      yield (candidates.first, tag);
      alternatives.addAll(candidates.skip(1).map((s) => (s, tag)));
    }
    yield* alternatives;
  }

  // A replaced script may use the same source key and version. Only the
  // original instance can share its in-flight work with a remounted home.
  static final _pending =
      <(ComicSource, String?, String), Future<List<Comic>>>{};

  Future<List<Comic>> _sharedPage((ComicSource, String?) request) {
    final key = (request.$1, request.$2, signature);
    return _pending.putIfAbsent(
      key,
      () => _load(request).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  Future<List<Comic>> _load((ComicSource, String?) request) async {
    final (source, tag) = request;
    try {
      final page = await loadRecommendationPage(
        source,
        tag: tag,
        explorePages: explore,
        allowSearch: _searchable(source),
        language: language,
      ).timeout(const Duration(seconds: 7));
      final result = page
          .where(
            (c) =>
                c.sourceKey == source.key &&
                c.title.trim().isNotEmpty &&
                c.id.isNotEmpty,
          )
          .toList();
      return result..shuffle(Random(day));
    } catch (_) {
      // An offline or logged-out source must not hide the other results.
      return [];
    }
  }

  /// Limit concurrent source scripts. Show the first results promptly and
  /// append to the deck so a late response cannot move the current page.
  Stream<List<Comic>> fetch() async* {
    if (!selection.enabled || sources.isEmpty) return;
    final jobs = _requests().take(6).toList();
    final seen = <Comic>{};
    final titles = <String>{};
    final deck = <Comic>[];
    final overflow = <Comic>[];
    void add(Comic comic) {
      if (seen.add(comic) && titles.add(comic.title.trim().toLowerCase())) {
        deck.add(comic);
      }
    }

    for (var start = 0; start < jobs.length; start += 3) {
      final batch = jobs.skip(start).take(3);
      await for (final page in Stream.fromFutures(batch.map(_sharedPage))) {
        if (page.isEmpty) continue;
        page.take(4).forEach(add);
        overflow.addAll(page.skip(4));
        yield deck.toList();
      }
      if (deck.isNotEmpty) break;
    }
    for (final comic in overflow) {
      if (deck.length >= 24) break;
      add(comic);
    }
    if (deck.isNotEmpty) yield deck;
  }

  // Keep source results in the device cache, out of synced preferences.
  File get _file => File(FilePath.join(App.cachePath, 'daily-picks.json'));

  Future<List<Comic>> cached() async {
    try {
      final data = jsonDecode(await _file.readAsString());
      if (data['signature'] != signature) return [];
      return [
        for (final item in data['comics'])
          if (sources.any((s) => s.key == item['sourceKey']))
            Comic.fromJson(item, item['sourceKey']),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<Comic> comics) async {
    if (comics.isEmpty) return;
    try {
      await _file.writeAsString(
        jsonEncode({'signature': signature, 'comics': comics}),
      );
    } on FileSystemException {
      // Cache eviction or a full disk should not prevent reading.
    }
  }
}
