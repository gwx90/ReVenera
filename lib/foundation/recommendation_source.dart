import 'comic_source/comic_source.dart';

List<CategoryItem> recommendationCategories(ComicSource source) {
  final result = <CategoryItem>[];
  final search = source.searchPageData;
  final searchable = search?.loadPage != null || search?.loadNext != null;
  for (final part
      in source.categoryData?.categories ?? const <BaseCategoryPart>[]) {
    try {
      final items = part is RandomCategoryPart ? part.all : part.categories;
      for (final item in items) {
        final target = item.target;
        final attrs = target.attributes;
        if (target.sourceKey != source.key || item.label.trim().isEmpty) {
          continue;
        }
        final value = switch (target.page) {
          'category' when source.categoryComicsData != null =>
            attrs?['category'],
          'search' when searchable => attrs?['text'] ?? attrs?['keyword'],
          _ => null,
        };
        if (value is String && value.trim().isNotEmpty) result.add(item);
      }
    } catch (_) {
      // A dynamic block can fail independently of the remaining categories.
    }
  }
  return result;
}

Future<List<Comic>> loadRecommendationPage(
  ComicSource source, {
  String? tag,
  required List<String> explorePages,
  required bool allowSearch,
  required String language,
}) async {
  if (tag == null) return _explore(source, explorePages);
  final label = tag.trim().toLowerCase();
  if (label.isEmpty) return [];
  final target = recommendationCategories(source)
      .where((item) => item.label.trim().toLowerCase() == label)
      .firstOrNull
      ?.target;
  if (target == null && !allowSearch) return [];

  final attrs = target?.attributes;
  final options = List<String>.from(attrs?['options'] ?? []);
  if (target?.page == 'category') {
    final data = source.categoryComicsData!;
    final name = attrs!['category'] as String;
    final param = attrs['param'] as String?;
    final loader = data.optionsLoader;
    final groups = loader == null
        ? data.options
        : (await loader(name, param)).data;
    if (groups != null) {
      final visible = groups
          .where(
            (group) =>
                !group.notShowWhen.contains(name) &&
                (group.showWhen?.contains(name) ?? true),
          )
          .toList();
      options.length = options.length.clamp(0, visible.length);
      for (final group in visible.skip(options.length)) {
        options.add(group.options.keys.first);
      }
    }
    return (await data.load(name, param, options, 1)).data;
  }

  final search = source.searchPageData;
  if (search == null || (search.loadPage == null && search.loadNext == null)) {
    return [];
  }
  String query = attrs?['text'] ?? attrs?['keyword'] ?? tag;
  // Match SearchResultPage.checkAutoLanguage without recording search history.
  if (language != 'none' &&
      const ['nhentai', 'ehentai'].contains(source.key) &&
      !query.contains('language:')) {
    query = '$query language:$language';
  }
  final groups = search.searchOptions;
  if (groups != null && options.length != groups.length) {
    options
      ..clear()
      ..addAll(groups.map((group) => group.defaultValue));
  }
  return (await (search.loadPage?.call(query, 1, options) ??
          search.loadNext!(query, null, options)))
      .data;
}

Future<List<Comic>> _explore(ComicSource source, List<String> enabled) async {
  final pages = <String, ExplorePageData>{
    for (final page in source.explorePages)
      if (page.loadPage != null ||
          page.loadNext != null ||
          page.loadMultiPart != null ||
          page.loadMixed != null)
        page.title: page,
  };
  final candidates = enabled
      .toSet()
      .map((title) => pages[title])
      .nonNulls
      .take(2)
      .toList();
  for (final page in candidates) {
    try {
      final comics = await _firstPage(page);
      if (comics.isNotEmpty) return comics;
    } catch (_) {
      if (page == candidates.last) rethrow;
    }
  }
  return [];
}

Future<List<Comic>> _firstPage(ExplorePageData page) async {
  if (page.loadPage != null) return (await page.loadPage!(1)).data;
  if (page.loadNext != null) return (await page.loadNext!(null)).data;
  final parts = page.loadMultiPart != null
      ? (await page.loadMultiPart!()).data
      : (await page.loadMixed!(1)).data;
  return [
    for (final part in parts)
      if (part is ExplorePagePart) ...part.comics else ...part as List<Comic>,
  ];
}
