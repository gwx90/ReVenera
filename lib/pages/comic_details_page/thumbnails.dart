part of 'comic_page.dart';

class _ComicThumbnails extends StatefulWidget {
  const _ComicThumbnails();

  @override
  State<_ComicThumbnails> createState() => _ComicThumbnailsState();
}

class _ComicThumbnailsState extends State<_ComicThumbnails> {
  late final state = context.findAncestorStateOfType<_ComicPageState>()!;
  late final List<String> thumbnails = [...?state.comic.thumbnails];
  bool initial = true;
  String? next;
  String? error;
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    loadNext();
  }

  Future<void> loadNext() async {
    final load = state.comicSource.loadComicThumbnail;
    if (load == null || isLoading || (!initial && next == null)) return;
    // The last visible tile can request a page during layout.
    isLoading = true;
    await Future<void>.value();
    if (!mounted) return;
    setState(() => error = null);
    final res = await load(state.comic.id, next);
    if (!mounted) return;
    setState(() {
      isLoading = false;
      if (res.success) {
        thumbnails.addAll(res.data);
        next = res.subData;
        initial = false;
      } else {
        error = res.errorMessage;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (thumbnails.isEmpty && !isLoading && error == null) {
      return const SliverToBoxAdapter();
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _SectionHeading('Preview'.tl, Icons.photo_library_outlined),
        ),
        SliverGrid.builder(
          itemCount: thumbnails.length,
          itemBuilder: (context, index) {
            if (index == thumbnails.length - 1 && error == null) {
              loadNext();
            }
            var url = thumbnails[index];
            ImagePart? part;
            if (url.contains('@')) {
              var params = url.split('@')[1].split('&');
              url = url.split('@')[0];
              double? x1, y1, x2, y2;
              try {
                for (var p in params) {
                  if (p.startsWith('x')) {
                    var r = p.split('=')[1];
                    x1 = double.parse(r.split('-')[0]);
                    x2 = double.parse(r.split('-')[1]);
                  }
                  if (p.startsWith('y')) {
                    var r = p.split('=')[1];
                    y1 = double.parse(r.split('-')[0]);
                    y2 = double.parse(r.split('-')[1]);
                  }
                }
              } catch (_) {
                // ignore
              }
              part = ImagePart(x1: x1, y1: y1, x2: x2, y2: y2);
            }
            return PressFeedback(
              child: Semantics(
                button: true,
                label: 'Page @page'.tlParams({'page': index + 1}),
                child: Material(
                  color: context.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ExcludeSemantics(
                        child: Column(
                          children: [
                            Expanded(
                              child: AnimatedImage(
                                image: CachedImageProvider(
                                  url,
                                  sourceKey: state.widget.sourceKey,
                                ),
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: double.infinity,
                                part: part,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                '${index + 1}',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: () => state.read(null, index + 1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 200,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .65,
          ),
        ),
        if (error != null)
          SliverToBoxAdapter(
            child: Column(
              children: [
                Text(error!),
                Button.outlined(onPressed: loadNext, child: Text('Retry'.tl)),
              ],
            ),
          )
        else if (isLoading)
          const SliverListLoadingIndicator(),
      ],
    );
  }
}
