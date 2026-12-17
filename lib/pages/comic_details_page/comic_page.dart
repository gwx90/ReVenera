import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

import 'dart:math' as math;

part 'details_header.dart';

part 'information.dart';

part 'comments_page.dart';

part 'chapters.dart';

part 'thumbnails.dart';

part 'favorite.dart';

part 'comments_preview.dart';

part 'actions.dart';

part 'cover_viewer.dart';

class ComicPage extends StatefulWidget {
  const ComicPage({
    super.key,
    required this.id,
    required this.sourceKey,
    this.cover,
    this.title,
    this.heroID,
  });

  final String id;

  final String sourceKey;

  final String? cover;

  final String? title;

  final int? heroID;

  @override
  State<ComicPage> createState() => _ComicPageState();
}

class _ComicPageState extends LoadingState<ComicPage, ComicDetails>
    with _ComicPageActions {
  @override
  History? history;

  bool showAppbarTitle = false;

  final scrollController = ScrollController();

  bool isDownloaded = false;

  bool showFAB = false;

  @override
  void onReadEnd() {
    history ??= HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    update();
  }

  @override
  Widget buildLoading() => _buildPage(null);

  @override
  Widget buildError() {
    final isDownloaded = LocalManager().isDownloaded(
      widget.id,
      ComicType.fromKey(widget.sourceKey),
    );
    Widget? action;
    if (isDownloaded) {
      action = FilledButton.tonal(
        child: Text("Read".tl),
        onPressed: () {
          final localComic = LocalManager().find(
            widget.id,
            ComicType.fromKey(widget.sourceKey),
          );
          if (localComic == null) {
            context.showMessage(message: "Local comic not found".tl);
            return;
          }
          localComic.read();
        },
      );
    }
    return NetworkError(message: error!, retry: retry, action: action);
  }

  @override
  void initState() {
    LocalManager().addListener(_refreshDownload);
    scrollController.addListener(onScroll);
    super.initState();
  }

  @override
  void dispose() {
    LocalManager().removeListener(_refreshDownload);
    scrollController.dispose();
    super.dispose();
  }

  @override
  void update() {
    if (mounted) setState(() {});
  }

  @override
  ComicDetails get comic => data!;

  void onScroll() {
    final offset = scrollController.position.extentBefore;
    if (showFAB == (offset > 320) && showAppbarTitle == (offset > 116)) return;
    setState(() {
      showFAB = offset > 320;
      showAppbarTitle = offset > 116;
    });
  }

  void _scrollToTop() {
    if (MediaQuery.disableAnimationsOf(context)) {
      scrollController.jumpTo(0);
    } else {
      scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  var isFirst = true;

  @override
  Widget buildContent(BuildContext context, ComicDetails data) =>
      _buildPage(data);

  Widget _buildPage(ComicDetails? details) {
    final title = details?.title ?? widget.title;
    final source = ComicSource.find(widget.sourceKey)?.name;
    final compact = showAppbarTitle && title != null;
    return Scaffold(
      floatingActionButton: showFAB
          ? FloatingActionButton(
              tooltip: 'Scroll to top'.tl,
              onPressed: _scrollToTop,
              child: const Icon(Icons.arrow_upward_rounded),
            )
          : null,
      body: SafeArea(
        top: false,
        bottom: false,
        child: SmoothCustomScrollView(
          controller: scrollController,
          slivers: [
            SliverAppbar(
              leading: Navigator.canPop(context)
                  ? PressFeedback(
                      child: IconButton(
                        tooltip: 'Back'.tl,
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    )
                  : const SizedBox(width: 48),
              title: Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: Row(
                    key: ValueKey(compact),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!compact && source != null) ...[
                        Icon(
                          Icons.local_library_rounded,
                          color: context.colorScheme.primary,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          compact ? title : source ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                if (details != null)
                  PressFeedback(
                    child: IconButton(
                      tooltip: 'more'.tl,
                      onPressed: showMoreActions,
                      icon: const Icon(Icons.more_horiz_rounded),
                    ),
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
              sliver: SliverCrossAxisConstrained(
                maxCrossAxisExtent: 960,
                child: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(child: _buildHeader(details)),
                    if (details != null) ..._sections(details),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _sections(ComicDetails details) sync* {
    if (details.description?.trim().isNotEmpty == true) {
      yield SliverLazyToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionHeading('Description'.tl, Icons.notes_rounded),
            SelectionArea(
              child: Text(
                details.description!,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final chapters = details.chapters;
    if (chapters != null && chapters.length > 0) {
      yield _ComicChapters(chapters: chapters, history: history, onRead: read);
    }
    if (details.tags.values.any((tags) => tags.isNotEmpty) ||
        details.uploader != null ||
        details.uploadTime != null ||
        details.updateTime != null ||
        details.maxPage != null) {
      yield SliverLazyToBoxAdapter(
        child: _ComicInfo(details, comicSource, onTapTag),
      );
    }
    if (details.comments?.isNotEmpty == true) {
      yield _CommentsPart(
        comments: details.comments!,
        showMore: comicSource.commentsLoader == null ? null : showComments,
      );
    }
    if (details.thumbnails?.isNotEmpty == true ||
        comicSource.loadComicThumbnail != null) {
      yield const _ComicThumbnails();
    }
    if (details.recommend?.isNotEmpty == true) {
      yield SliverToBoxAdapter(
        child: _SectionHeading(
          'Related'.tl,
          Icons.collections_bookmark_rounded,
        ),
      );
      yield SliverGridComics(comics: details.recommend!);
    }
  }

  @override
  Future<Res<ComicDetails>> loadData() async {
    if (widget.sourceKey == 'local') {
      var localComic = LocalManager().find(widget.id, ComicType.local);
      if (localComic == null) {
        return const Res.error('Local comic not found');
      }
      var history = HistoryManager().find(widget.id, ComicType.local);
      if (isFirst) {
        Future.microtask(() {
          App.rootContext.to(() {
            return Reader(
              type: ComicType.local,
              cid: widget.id,
              name: localComic.title,
              chapters: localComic.chapters,
              initialPage: history?.page,
              initialChapter: history?.ep,
              initialChapterGroup: history?.group,
              history:
                  history ??
                  History.fromModel(model: localComic, ep: 0, page: 0),
              author: localComic.subTitle ?? '',
              tags: localComic.tags,
            );
          });
          App.mainNavigatorKey!.currentContext!.pop();
        });
        isFirst = false;
      }
      await Future.delayed(const Duration(milliseconds: 200));
      return const Res.error('Local comic');
    }
    var comicSource = ComicSource.find(widget.sourceKey);
    if (comicSource == null) {
      return const Res.error('Comic source not found');
    }
    isAddToLocalFav = LocalFavoritesManager().isExist(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    history = HistoryManager().find(
      widget.id,
      ComicType(widget.sourceKey.hashCode),
    );
    return comicSource.loadComicInfo!(widget.id);
  }

  @override
  Future<void> onDataLoaded() async {
    isLiked = comic.isLiked ?? false;
    isFavorite = comic.isFavorite ?? false;
    // For sources with multi-folder favorites, prefer querying folders to get accurate favorite status
    // Some sources may not set isFavorite reliably when multi-folder is enabled
    if (comicSource.favoriteData?.loadFolders != null && comicSource.isLogged) {
      var res = await comicSource.favoriteData!.loadFolders!(comic.id);
      if (!res.error) {
        if (res.subData is List) {
          var list = List<String>.from(res.subData);
          isFavorite = list.isNotEmpty;
          update();
        }
      }
    }
    _refreshDownload();
  }

  void _refreshDownload() {
    if (!mounted || data == null) return;
    final local = LocalManager().find(comic.id, comic.comicType);
    final chapters = comic.chapters;
    final complete =
        local != null &&
        (chapters == null ||
            chapters.ids.every(local.downloadedChapters.toSet().contains));
    if (complete != isDownloaded) setState(() => isDownloaded = complete);
  }

  String? get _coverUrl {
    final initial = widget.cover;
    return initial != null && initial.trim().isNotEmpty ? initial : data?.cover;
  }

  void _viewCover(BuildContext context) {
    final imageProvider = CachedImageProvider(
      _coverUrl!,
      sourceKey: comic.sourceKey,
      cid: comic.id,
    );

    context.to(
      () => _CoverViewer(
        imageProvider: imageProvider,
        title: comic.title,
        heroTag: "cover${widget.heroID}",
      ),
    );
  }

  void _saveCover(BuildContext context) async {
    try {
      final imageProvider = CachedImageProvider(
        _coverUrl!,
        sourceKey: comic.sourceKey,
        cid: comic.id,
      );

      final imageStream = imageProvider.resolve(const ImageConfiguration());
      final completer = Completer<Uint8List>();

      imageStream.addListener(
        ImageStreamListener((ImageInfo info, bool _) async {
          final byteData = await info.image.toByteData(
            format: ImageByteFormat.png,
          );
          if (byteData != null) {
            completer.complete(byteData.buffer.asUint8List());
          }
        }),
      );

      final data = await completer.future;
      final fileType = detectFileType(data);
      await saveFile(filename: "cover${fileType.ext}", data: data);
    } catch (e) {
      if (context.mounted) {
        context.showMessage(message: "Error".tl);
      }
    }
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title, this.icon, {this.trailing});

  final String title;
  final IconData icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: context.colorScheme.primary, size: 24),
              const SizedBox(width: 10),
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontSize: 20),
                  ),
                ),
              ),
            ],
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _SelectDownloadChapter extends StatefulWidget {
  const _SelectDownloadChapter(this.eps, this.finishSelect, this.downloadedEps);

  final List<String> eps;
  final void Function(List<int>) finishSelect;
  final List<int> downloadedEps;

  @override
  State<_SelectDownloadChapter> createState() => _SelectDownloadChapterState();
}

class _SelectDownloadChapterState extends State<_SelectDownloadChapter> {
  final List<int> selected = [];

  void _finish(List<int> chapters) {
    widget.finishSelect(chapters);
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(
        title: Text("Download".tl),
        backgroundColor: context.colorScheme.surfaceContainerLow,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: widget.eps.length,
              itemBuilder: (context, i) {
                return CheckboxListTile(
                  title: Text(widget.eps[i]),
                  value:
                      selected.contains(i) || widget.downloadedEps.contains(i),
                  onChanged: widget.downloadedEps.contains(i)
                      ? null
                      : (v) {
                          AppHaptics.select();
                          setState(() {
                            if (selected.contains(i)) {
                              selected.remove(i);
                            } else {
                              selected.add(i);
                            }
                          });
                        },
                );
              },
            ),
          ),
          Container(
            color: context.colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              overflowSpacing: 6,
              children: [
                PressFeedback(
                  child: FilledButton.tonal(
                    onPressed: () => _finish([
                      for (var i = 0; i < widget.eps.length; i++)
                        if (!widget.downloadedEps.contains(i)) i,
                    ]),
                    child: Text('Download All'.tl, textAlign: TextAlign.center),
                  ),
                ),
                PressFeedback(
                  child: FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => _finish(selected),
                    child: Text(
                      'Download Selected'.tl,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: MediaQuery.of(context).padding.bottom),
        ],
      ),
    );
  }
}
