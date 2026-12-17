import 'package:material_ui/material_ui.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

import 'daily_recommendations.dart';
import 'local_comics_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  void _setThemeMode(String mode) {
    if (mode == appdata.settings['theme_mode']) return;
    appdata.settings['theme_mode'] = mode;
    appdata.saveData();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colorScheme.surfaceContainerLow,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.width > changePoint ? 24 : 12,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final inset = context.padding;
                final available = box.maxHeight - inset.vertical;
                final compact = available < 540;
                final gap = compact ? 6.0 : 10.0;
                final (stampSize, coverWidth) = switch (available) {
                  < 480 => (36.0, 40.0),
                  < 540 => (40.0, 52.0),
                  _ => (46.0, 64.0),
                };
                final spacing = gap * 2 + (compact ? 8 : 22);
                return ListenableBuilder(
                  listenable: Listenable.merge([
                    HistoryManager(),
                    appdata.settings,
                  ]),
                  builder: (context, _) {
                    final library = _LibraryShortcuts(
                      width: box.maxWidth,
                      stampSize: stampSize,
                      textSize: MediaQuery.textScalerOf(context).scale(14),
                    );
                    const topRows = 6 + SourceShortcut.height;
                    final latest = HistoryManager().latest;
                    final resume = latest == null
                        ? 0
                        : gap + 20 + coverWidth * _Latest.coverRatio;
                    final room =
                        available - topRows - library.height - spacing - resume;
                    return SmoothCustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.only(top: inset.top + 6),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const Expanded(child: _Sources()),
                                    const SizedBox(width: 8),
                                    HomeThemeButton(
                                      mode: appdata.settings['theme_mode'],
                                      onChanged: _setThemeMode,
                                    ),
                                  ],
                                ),
                                DailyRecommendations(
                                  height: room.clamp(104.0, 278.0),
                                  gap: gap,
                                ),
                                if (latest != null) ...[
                                  SizedBox(height: gap),
                                  _Latest(latest, coverWidth),
                                ],
                                SizedBox(height: gap),
                                library,
                              ],
                            ),
                          ),
                        ),
                        const _SyncDataWidget(),
                        SliverPadding(
                          padding: EdgeInsets.only(bottom: inset.bottom + 6),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryShortcuts extends StatelessWidget {
  const _LibraryShortcuts({
    required this.width,
    required this.stampSize,
    required this.textSize,
  });

  final double width;
  final double stampSize;
  final double textSize;

  // Keep labels legible when accessibility text or a split screen needs more
  // space. Reserve the actual strip height before sizing the daily carousel.
  int get columns {
    final minWidth = (textSize * 5).clamp(70.0, double.infinity);
    if (width >= minWidth * 4) return 4;
    return width >= minWidth * 2 ? 2 : 1;
  }

  // Badge space, artwork, then up to two lines of text with vertical padding.
  double get rowHeight => 28 + stampSize + 9 + (textSize * 1.25).ceil() * 2;
  double get height =>
      (LibraryEntry.values.length ~/ columns) * (rowHeight + 4) - 4;

  @override
  Widget build(BuildContext context) {
    final shortcuts = [
      LibraryShortcut(
        LibraryEntry.history,
        () => context.to(() => const HistoryPage()),
        count: HistoryManager().count(),
      ),
      ListenableBuilder(
        listenable: LocalManager(),
        builder: (context, _) => LibraryShortcut(
          LibraryEntry.local,
          () => context.to(() => const LocalComicsPage()),
          count: LocalManager().count,
        ),
      ),
      const FollowUpdatesWidget(),
      ListenableBuilder(
        listenable: ImageFavoriteManager(),
        builder: (context, _) => LibraryShortcut(
          LibraryEntry.images,
          () => context.to(() => const ImageFavoritesPage()),
          count: ImageFavoriteManager().imageCount,
        ),
      ),
    ];
    return Column(
      spacing: 4,
      children: [
        for (int i = 0; i < shortcuts.length; i += columns)
          SizedBox(
            height: rowHeight,
            child: RepaintBoundary(
              child: LibraryStrip(
                start: i,
                stampSize: stampSize,
                children: shortcuts.sublist(i, i + columns),
              ),
            ),
          ),
      ],
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources();

  @override
  Widget build(BuildContext context) {
    final manager = ComicSourceManager();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ListenableBuilder(
        listenable: manager.changes,
        builder: (context, _) => SourceShortcut(
          names: [for (final source in manager.all()) source.name],
          updates: manager.availableUpdates.length,
          onTap: () => context.to(() => const ComicSourcePage()),
        ),
      ),
    );
  }
}

class _Latest extends StatelessWidget {
  const _Latest(this.comic, this.coverWidth);

  static const coverRatio = 1.375;
  final double coverWidth;
  final History comic;

  @override
  Widget build(BuildContext context) {
    final heroID = Object.hash('latest', comic.sourceKey, comic.id);
    void openDetails() => context.to(
      () => ComicPage(
        id: comic.id,
        sourceKey: comic.sourceKey,
        title: comic.title,
        cover: comic.cover,
        heroID: heroID,
      ),
    );

    final cover = IgnorePointer(
      child: SimpleComicTile(comic: comic, heroID: heroID),
    );
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final colors = context.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: AppHaptics.withTap(openDetails),
                enableFeedback: false,
                splashFactory: NoSplash.splashFactory,
                highlightColor: MediaQuery.disableAnimationsOf(context)
                    ? null
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                child: PressFeedback(
                  transform: (_, press, details) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        _book(cover, colors, (rtl ? 1 : -1) * (1 - press)),
                        const SizedBox(width: 14),
                        Expanded(child: details),
                      ],
                    ),
                  ),
                  child: _details(context),
                ),
              ),
            ),
            _play(context),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  // Fold the page edges under the book on press. Leave the cover aligned
  // with its Hero destination and reuse the thumbnail throughout the motion.
  Widget _book(Widget cover, ColorScheme colors, double spread) {
    return SizedBox(
      width: coverWidth,
      height: coverWidth * coverRatio,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          for (final i in [2, 1])
            Transform.translate(
              offset: Offset(3 * i * spread, 0),
              child: Transform.rotate(
                angle: .065 * i * spread,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: i == 2 ? colors.primaryContainer : colors.primary,
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          cover,
        ],
      ),
    );
  }

  Widget _details(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.colorScheme;
    final position = [
      if (comic.group != null) 'Group @group'.tlParams({'group': comic.group!}),
      if (comic.ep > 0) 'Chapter @ep'.tlParams({'ep': comic.ep}),
      if (comic.page > 0) 'Page @page'.tlParams({'page': comic.page}),
    ].join(' · ');
    final pages = comic.maxPage ?? 0;
    final progress = comic.page > 0 && comic.page <= pages
        ? comic.page / pages
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          comic.title,
          maxLines: coverWidth < 64 ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.24,
          ),
        ),
        if (position.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            position,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.3,
            ),
          ),
        ],
        if (progress != null) ...[
          SizedBox(height: coverWidth < 52 ? 4 : 9),
          ReadingProgressWave(value: progress),
        ],
      ],
    );
  }

  Widget _play(BuildContext context) {
    void resume() => App.rootContext.to(
      () => ReaderWithLoading(
        id: comic.id,
        sourceKey: comic.sourceKey,
        initialEp: comic.ep,
        initialPage: comic.page,
      ),
    );

    final reduced = MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
      dimension: coverWidth < 52 ? 48 : 56,
      child: PressFeedback(
        transform: (_, press, icon) => Transform.scale(
          scale: 1 - .09 * press,
          child: IconButton.filled(
            tooltip: 'Continue reading'.tl,
            onPressed: AppHaptics.withTap(resume),
            style: IconButton.styleFrom(
              shape: StarBorder.polygon(
                sides: 3,
                rotation: 90,
                pointRounding: .68 + .3 * press,
              ),
              animationDuration: Duration.zero,
              splashFactory: NoSplash.splashFactory,
              highlightColor: reduced ? null : Colors.transparent,
              enableFeedback: false,
            ),
            icon: icon,
          ),
        ),
        child: const Icon(Icons.play_arrow_rounded, size: 30),
      ),
    );
  }
}

class _SyncDataWidget extends StatefulWidget {
  const _SyncDataWidget();

  @override
  State<_SyncDataWidget> createState() => _SyncDataWidgetState();
}

class _SyncDataWidgetState extends State<_SyncDataWidget>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    DataSync().addListener(update);
    WidgetsBinding.instance.addObserver(this);
    lastCheck = DateTime.now();
  }

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    super.dispose();
    DataSync().removeListener(update);
    WidgetsBinding.instance.removeObserver(this);
  }

  late DateTime lastCheck;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      if (DateTime.now().difference(lastCheck) > const Duration(minutes: 10)) {
        lastCheck = DateTime.now();
        DataSync().downloadData();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = DataSync();
    final busy = sync.isUploading || sync.isDownloading;
    final colors = context.colorScheme;
    return SliverAnimatedPaintExtent(
      duration: const Duration(milliseconds: 200),
      child: SliverToBoxAdapter(
        child: !sync.isEnabled
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        busy ? 'Syncing Data'.tl : 'Sync Data'.tl,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: ExpressiveLoadingIndicator(size: 20),
                      )
                    else
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (sync.lastError != null)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                backgroundColor: colors.errorContainer,
                                foregroundColor: colors.onErrorContainer,
                              ),
                              icon: const Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                              ),
                              label: Text('Error'.tl),
                              onPressed: () => showDialogMessage(
                                App.rootContext,
                                'Error'.tl,
                                sync.lastError!,
                              ),
                            ),
                          IconButton(
                            tooltip: 'Upload'.tl,
                            icon: const Icon(Icons.cloud_upload_outlined),
                            onPressed: () => sync.uploadData(),
                          ),
                          IconButton(
                            tooltip: 'Download'.tl,
                            icon: const Icon(Icons.cloud_download_outlined),
                            onPressed: () => sync.downloadData(),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
