import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/daily_recommendations.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/utils/translations.dart';

import 'comic_details_page/comic_page.dart';
import 'comic_source_page.dart';
import 'settings/recommendation_settings.dart';

class DailyRecommendations extends StatefulWidget {
  const DailyRecommendations({
    super.key,
    required this.height,
    required this.gap,
  });
  final double height;
  final double gap;

  @override
  State<DailyRecommendations> createState() => _DailyRecommendationsState();
}

class _DailyRecommendationsState extends State<DailyRecommendations>
    with WidgetsBindingObserver {
  final _settings = Listenable.merge([appdata.settings, ComicSourceManager()]);
  final _library = Listenable.merge([App.history, App.local]);
  Timer? _tomorrow;
  DailyFeed? _feed;
  List<Comic> _results = [];
  List<Comic> _visible = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_refresh);
    _library.addListener(_filter);
    _refresh();
  }

  @override
  void dispose() {
    _tomorrow?.cancel();
    _settings.removeListener(_refresh);
    _library.removeListener(_filter);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  bool _eligible(Comic comic) {
    final type = ComicType.fromKey(comic.sourceKey);
    return isBlocked(comic) == null &&
        App.history.find(comic.id, type) == null &&
        !App.local.contains(comic.id, type);
  }

  void _filter() {
    setState(() => _visible = _results.where(_eligible).take(10).toList());
  }

  Future<void> _refresh({bool manual = false, Comic? current}) async {
    if (manual && _loading) return;
    final now = DateTime.now();
    _tomorrow?.cancel();
    _tomorrow = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      _refresh,
    );
    final feed = DailyFeed.current(now);
    final sameScripts =
        _feed == null || listEquals(feed.sources, _feed?.sources);
    final sameFeed = sameScripts && feed.signature == _feed?.signature;
    if (!manual && sameFeed) {
      _filter();
      return;
    }
    // Keep the carousel key and position until a usable replacement arrives.
    final replacing = sameFeed && current != null;
    if (!replacing) {
      _feed = feed;
      _results = [];
    }
    final active = _feed;
    _loading = feed.selection.enabled && feed.sources.isNotEmpty;
    _filter();
    if (!_loading) return;
    if (!manual && sameScripts) {
      final cached = await feed.cached();
      if (!mounted || _feed != feed) return;
      if (cached.isNotEmpty) {
        _results = cached;
        _loading = false;
        _filter();
        return;
      }
    }
    List<Comic> fresh = const [];
    await for (final page in feed.fetch()) {
      if (!mounted || _feed != active) return;
      if (replacing) {
        fresh = page;
      } else {
        _results = page;
        _filter();
      }
    }
    if (!mounted || _feed != active) return;
    if (replacing) {
      if (!fresh.any(_eligible)) {
        setState(() => _loading = false);
        context.showMessage(message: 'Could not refresh daily picks'.tl);
        return;
      }
      // The daily shuffle is stable. Prefer unseen picks, then cycle past
      // the current title when the source returned the same small deck.
      final unseen = fresh.indexWhere(
        (comic) => !_visible.contains(comic) && _eligible(comic),
      );
      final start = unseen < 0 ? fresh.indexOf(current) + 1 : unseen;
      _feed = feed;
      _results = [...fresh.skip(start), ...fresh.take(start)];
      _filter();
    }
    await feed.save(_results);
    if (mounted && _feed == feed) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_feed!.selection.enabled) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: widget.gap),
      child: SizedBox(
        height: ComicSource.isEmpty
            ? widget.height.clamp(104.0, 120.0)
            : widget.height,
        child: _PicksCard(
          key: ValueKey((_feed, _visible.firstOrNull, _visible.length > 1)),
          comics: _visible,
          loading: _loading,
          refresh: (current) => _refresh(manual: true, current: current),
        ),
      ),
    );
  }
}

class _PicksCard extends StatefulWidget {
  const _PicksCard({
    super.key,
    required this.comics,
    required this.loading,
    required this.refresh,
  });
  final List<Comic> comics;
  final bool loading;
  final ValueChanged<Comic?> refresh;

  @override
  State<_PicksCard> createState() => _PicksCardState();
}

class _PicksCardState extends State<_PicksCard> {
  // The hero and the narrow preview trade width as you drag.
  static const _weights = [22, 3];
  static const _fraction = 22 / 25;
  static const _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(28)),
  );
  // Start in the middle of a small lazy window. Positions refer to
  // presentation slots, while the counter and taps refer to real comics.
  static const _middle = 20;
  late final _controller = CarouselController(initialItem: _slot);
  late int _slot = widget.comics.length > 1 ? _middle : 0;
  int _origin = _middle;
  int _bookAt(int slot) => (slot - _origin) % widget.comics.length;
  int get _index => _bookAt(_slot);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_trackSelection);
  }

  @override
  void didUpdateWidget(_PicksCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A slower source may append more results after a backwards swipe.
    if (widget.comics.length > 1 &&
        oldWidget.comics.length != widget.comics.length) {
      final active =
          oldWidget.comics[(_slot - _origin) % oldWidget.comics.length];
      final index = widget.comics.indexOf(active);
      _origin = _slot - (index < 0 ? 0 : index);
    }
  }

  double get _stride => _controller.position.viewportDimension * _fraction;

  void _trackSelection() {
    if (!_controller.hasClients || widget.comics.length < 2 || _stride <= 0) {
      return;
    }
    final slot = (_controller.offset / _stride).round();
    if (slot != _slot) setState(() => _slot = slot);
  }

  bool _settled(ScrollEndNotification event) {
    if (event.depth == 0 &&
        widget.comics.length > 1 &&
        (_slot - _middle).abs() >= widget.comics.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_controller.hasClients ||
            _controller.position.isScrollingNotifier.value) {
          return;
        }
        // Rebase by complete turns only, never during a drag or fling.
        final offset = (_slot - _middle).remainder(widget.comics.length);
        final target = _middle + offset;
        if (_slot != target) _controller.jumpTo(_stride * target);
      });
    }
    return false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int slot) {
    if (!_controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(slot * _stride);
    } else {
      _controller.animateToItem(
        slot,
        duration: const Duration(milliseconds: 310),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _open(int slot) {
    if (slot != _slot) {
      _go(slot);
      return;
    }
    final comic = widget.comics[_bookAt(slot)];
    context.to(
      () => ComicPage(
        id: comic.id,
        sourceKey: comic.sourceKey,
        title: comic.title,
        cover: comic.cover,
        heroID: _hero(comic, slot),
      ),
    );
  }

  int _hero(Comic comic, int slot) => Object.hash('daily', comic, slot);

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final count = widget.comics.length;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final arrows =
            box.maxWidth >= 328 &&
            MediaQuery.textScalerOf(context).scale(16) < 21;
        return Column(
          children: [
            SizedBox(
              height: 48,
              child: IconButtonTheme(
                data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(48),
                  ),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Daily picks'.tl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (count > 1) ...[
                      if (arrows)
                        IconButton(
                          onPressed: () => _go(_slot - 1),
                          tooltip: 'Previous pick'.tl,
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            size: 20,
                          ),
                        ),
                      Text(
                        '${_index + 1} / $count',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (arrows)
                        IconButton(
                          onPressed: () => _go(_slot + 1),
                          tooltip: 'Next pick'.tl,
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                          ),
                        ),
                    ],
                    if (count > 0)
                      IconButton(
                        tooltip: 'Refresh'.tl,
                        onPressed: widget.loading
                            ? null
                            : () => widget.refresh(widget.comics[_index]),
                        icon: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: widget.loading
                              ? const ExpressiveLoadingIndicator(size: 21)
                              : const Icon(Icons.refresh_rounded, size: 21),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Choose recommendations'.tl,
                      icon: const Icon(Icons.tune_rounded, size: 21),
                      onPressed: () => showPopUpWidget(
                        App.rootContext,
                        const RecommendationSettings(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: count == 0
                  ? Material(
                      color: colors.surfaceContainerHigh,
                      clipBehavior: Clip.antiAlias,
                      shape: _shape,
                      child: _empty(context),
                    )
                  : NotificationListener<ScrollEndNotification>(
                      onNotification: _settled,
                      child: CarouselView.weightedBuilder(
                        controller: _controller,
                        enableSplash: false,
                        itemSnapping: true,
                        flexWeights: count == 1 ? const [1] : _weights,
                        itemCount: count == 1 ? 1 : _middle * 2 + 1,
                        itemBuilder: (context, slot) {
                          final comic = widget.comics[_bookAt(slot)];
                          return Padding(
                            padding: count == 1
                                ? EdgeInsets.zero
                                : const EdgeInsets.symmetric(horizontal: 4),
                            child: Material(
                              shape: _shape,
                              color: colors.surfaceContainerHigh,
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => _open(slot),
                                child: _Poster(
                                  comic,
                                  _hero(comic, slot),
                                  count == 1
                                      ? box.maxWidth
                                      : box.maxWidth * _fraction - 8,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _empty(BuildContext context) {
    if (widget.loading) {
      return const Center(child: ExpressiveLoadingIndicator());
    }
    final add = ComicSource.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              add
                  ? 'Add a comic source for daily picks'.tl
                  : 'No picks yet. Try other tags or sources.'.tl,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton.filledTonal(
            tooltip: add ? 'Add comic source'.tl : 'Retry'.tl,
            onPressed: add
                ? () => context.to(() => const ComicSourcePage())
                : () => widget.refresh(null),
            icon: Icon(add ? Icons.add_rounded : Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster(this.comic, this.hero, this.fullWidth);
  final Comic comic;
  final int hero;
  final double fullWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final fraction = (box.maxWidth / fullWidth).clamp(0.0, 1.0);
        final reduced = MediaQuery.disableAnimationsOf(context);
        final opacity = reduced
            ? (fraction > .55 ? 1.0 : 0.0)
            : Curves.easeOutCubic.transform(
                ((fraction - .55) / .45).clamp(0.0, 1.0),
              );
        return Stack(
          fit: StackFit.expand,
          children: [
            Hero(
              tag: 'cover$hero',
              child: ClipRect(
                child: OverflowBox(
                  minWidth: fullWidth,
                  maxWidth: fullWidth,
                  alignment: AlignmentDirectional(reduced ? 0 : -.18, 0),
                  child: _cover(context),
                ),
              ),
            ),
            if (opacity > 0)
              ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.bottomStart,
                  minWidth: fullWidth,
                  maxWidth: fullWidth,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - opacity)),
                      child: _caption(context, box.maxHeight),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _cover(BuildContext context) {
    final colors = context.colorScheme;
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Align(
        alignment: const Alignment(.74, -.55),
        child: Icon(
          Icons.auto_stories_rounded,
          size: 54,
          color: colors.onPrimaryContainer.withValues(alpha: .32),
        ),
      ),
    );
    if (comic.cover.trim().isEmpty) return fallback;
    return Image(
      image: CachedImageProvider(
        comic.cover,
        sourceKey: comic.sourceKey,
        cid: comic.id,
      ),
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      // Keep the upper third of a portrait cover visible above the title.
      alignment: const Alignment(0, -.18),
      excludeFromSemantics: true,
      frameBuilder: (context, image, frame, cached) {
        if (cached || MediaQuery.disableAnimationsOf(context)) {
          return frame == null ? fallback : image;
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: frame == null ? fallback : image,
        );
      },
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _caption(BuildContext context, double height) {
    final text = Theme.of(context).textTheme;
    final author = comic.subtitle?.trim();
    final source = ComicSource.find(comic.sourceKey)?.name ?? comic.sourceKey;
    final available = height * 16 / MediaQuery.textScalerOf(context).scale(16);
    final compact = available < 100;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Color(0x19000000),
            Color(0xb8000000),
            Color(0xef000000),
          ],
          stops: [0, .23, .68, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, compact ? 8 : 13),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: Text(
                comic.title.replaceAll('\n', ' '),
                maxLines: available < 128 ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  color: Colors.white,
                  height: 1.25,
                  fontSize: compact ? 16 : 18,
                  fontWeight: FontWeight.w700,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 6)],
                ),
              ),
            ),
            if (available >= 64) ...[
              const SizedBox(height: 4),
              Text(
                author == null || author.isEmpty || author == source
                    ? source
                    : '$author  ·  $source',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium?.copyWith(
                  color: Colors.white.withValues(alpha: .9),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
