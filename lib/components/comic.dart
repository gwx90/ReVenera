part of 'components.dart';

ImageProvider? _findImageProvider(Comic comic) {
  ImageProvider image;
  if (comic is LocalComic) {
    image = LocalComicImageProvider(comic);
  } else if (comic.sourceKey == 'local') {
    var localComic = LocalManager().find(comic.id, ComicType.local);
    if (localComic == null) {
      return null;
    }
    image = FileImage(localComic.coverFile);
  } else if (comic is History) {
    image = HistoryImageProvider(comic);
  } else if (comic.cover.trim().isEmpty && comic is! FavoriteItem) {
    return null;
  } else {
    image = CachedImageProvider(
      comic.cover,
      sourceKey: comic.sourceKey,
      cid: comic.id,
      fallbackToLocalCover: comic is FavoriteItem,
    );
  }
  return image;
}

class ComicTile extends StatelessWidget {
  const ComicTile({
    super.key,
    required this.comic,
    this.enableLongPressed = true,
    this.badge,
    this.menuOptions,
    this.onTap,
    this.onLongPressed,
    this.heroID,
  });

  final Comic comic;

  final bool enableLongPressed;

  final String? badge;

  final List<MenuEntry>? menuOptions;

  final VoidCallback? onTap;

  final VoidCallback? onLongPressed;

  final int? heroID;

  void _onTap() {
    if (onTap != null) {
      onTap!();
      return;
    }
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(
        id: comic.id,
        sourceKey: comic.sourceKey,
        cover: comic.cover,
        title: comic.title,
        heroID: heroID,
      ),
    );
  }

  void _onLongPressed(context) {
    if (onLongPressed != null) {
      onLongPressed!();
      return;
    }
    onLongPress(context);
  }

  void onLongPress(BuildContext context) {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details, BuildContext context) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    showMenuX(
      App.rootContext,
      location,
      [
        MenuEntry(
          icon: Icons.chrome_reader_mode_outlined,
          text: 'Details'.tl,
          onClick: () {
            App.mainNavigatorKey?.currentContext?.to(
              () => ComicPage(
                id: comic.id,
                sourceKey: comic.sourceKey,
                cover: comic.cover,
                title: comic.title,
              ),
            );
          },
        ),
        MenuEntry(
          icon: Icons.copy,
          text: 'Copy Title'.tl,
          onClick: () {
            Clipboard.setData(ClipboardData(text: comic.title));
            App.rootContext.showMessage(message: 'Title copied'.tl);
          },
        ),
        MenuEntry(
          icon: Icons.stars_outlined,
          text: 'Add to favorites'.tl,
          onClick: () {
            addFavorite([comic]);
          },
        ),
        MenuEntry(
          icon: Icons.block,
          text: 'Block'.tl,
          onClick: () => block(context),
        ),
        ...?menuOptions,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final detailed = appdata.settings['comicDisplayMode'] == 'detailed';
    final type = ComicType.fromKey(comic.sourceKey);
    final favorite =
        appdata.settings['showFavoriteStatusOnTile'] &&
        LocalFavoritesManager().isExist(comic.id, type);
    final history = appdata.settings['showHistoryStatusOnTile']
        ? HistoryManager().find(comic.id, type)
        : null;
    final colors = context.colorScheme;
    final title = comic.title.replaceAll('\n', '').trim();
    final cover = _buildCover(context, detailed, favorite, history);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: _onTap,
      enableFeedback: !enableLongPressed,
      onLongPress: enableLongPressed
          ? AppHaptics.withLongPress(() => _onLongPressed(context))
          : null,
      onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: detailed ? 8 : 4,
          vertical: 4,
        ),
        child: Ink(
          decoration: BoxDecoration(
            color: detailed ? colors.surfaceContainerLow : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: detailed
              ? Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 12, 6),
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final gap = math.min(12.0, bounds.maxWidth * .05);
                      return Row(
                        children: [
                          SizedBox(
                            width: math.min(
                              bounds.maxHeight * .68,
                              bounds.maxWidth * .4,
                            ),
                            child: cover,
                          ),
                          SizedBox(width: gap),
                          Expanded(
                            child: _ComicDescription(
                              title: comic.maxPage == null
                                  ? title
                                  : "[${comic.maxPage}P] $title",
                              subtitle: comic.subtitle ?? '',
                              description: comic.description,
                              badge: badge ?? comic.language,
                              tags: comic.tags,
                              enableTranslate:
                                  ComicSource.find(
                                    comic.sourceKey,
                                  )?.enableTagsTranslate ??
                                  false,
                              rating: comic.stars,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                )
              : LayoutBuilder(
                  builder: (context, bounds) {
                    return Column(
                      children: [
                        Expanded(child: cover),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: bounds.maxHeight * .4,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(3, 5, 3, 1),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurface,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildCover(
    BuildContext context,
    bool detailed,
    bool favorite,
    History? history,
  ) {
    final colors = context.colorScheme;
    final image = _comicThumbnail(context, comic, heroID, detailed ? 15 : 18);
    final page = history == null ? null : math.max(1, history.page);
    final total = history?.maxPage;
    final subtitle = comic.subtitle?.replaceAll('\n', '').trim() ?? '';
    final lines = detailed
        ? const <String>[]
        : (comic.description.trim().isEmpty
                  ? subtitle
                  : comic.description.replaceAll('|', '\n'))
              .split('\n')
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .take(3)
              .toList();
    if (!favorite && page == null && lines.isEmpty) return image;

    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 90;
        final inset = compact ? 3.0 : 6.0;
        final fontSize = compact ? 10.0 : 11.0;
        final lineHeight =
            MediaQuery.textScalerOf(context).scale(fontSize) * 1.25 + 6;
        final stacked = favorite && page != null && bounds.maxWidth < 80;
        final statusHeight = stacked
            ? 47
            : favorite || page != null
            ? 22
            : 0;
        final available = bounds.maxHeight - inset * 2 - statusHeight;
        final count = math.max(
          0,
          (math.min(available, bounds.maxHeight * .4) / lineHeight).floor(),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            image,
            if (favorite || page != null)
              PositionedDirectional(
                start: inset,
                end: inset,
                top: inset,
                bottom: inset,
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Flex(
                    direction: stacked ? Axis.vertical : Axis.horizontal,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (favorite)
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.tertiary,
                          ),
                          child: Icon(
                            Icons.bookmark_rounded,
                            size: 15,
                            color: colors.onTertiary,
                            semanticLabel: 'Favorites'.tl,
                          ),
                        ),
                      if (favorite && page != null)
                        const SizedBox(width: 3, height: 3),
                      if (page != null)
                        Flexible(
                          child: Container(
                            height: 22,
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 4 : 6,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: page == total
                                  ? Icon(
                                      Icons.done_rounded,
                                      size: 16,
                                      color: colors.onPrimary,
                                      semanticLabel: '$page/$total',
                                    )
                                  : Text(
                                      total == null ? '$page' : '$page/$total',
                                      textDirection: TextDirection.ltr,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: colors.onPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (lines.isNotEmpty && count > 0)
              PositionedDirectional(
                start: inset,
                end: inset,
                bottom: inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final line in lines.take(count))
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.inverseSurface.withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontSize: fontSize,
                                height: 1.25,
                                color: colors.onInverseSurface,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  List<String> _splitText(String text) {
    // split text by comma, brackets
    var words = <String>[];
    var buffer = StringBuffer();
    var inBracket = false;
    String? prevBracket;
    for (var i = 0; i < text.length; i++) {
      var c = text[i];
      if (c == '[' || c == '(') {
        if (inBracket) {
          buffer.write(c);
        } else {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = true;
          prevBracket = c;
        }
      } else if (c == ']' || c == ')') {
        if (prevBracket == '[' && c == ']' || prevBracket == '(' && c == ')') {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = false;
        } else {
          buffer.write(c);
        }
      } else if (c == ',') {
        if (inBracket) {
          buffer.write(c);
        } else {
          words.add(buffer.toString().trim());
          buffer.clear();
        }
      } else {
        buffer.write(c);
      }
    }
    if (buffer.isNotEmpty) {
      words.add(buffer.toString().trim());
    }
    words.removeWhere((element) => element == "");
    words = words.toSet().toList();
    return words;
  }

  void block(BuildContext comicTileContext) {
    showDialog(
      context: App.rootContext,
      builder: (context) {
        var words = <String>[];
        var all = <String>[];
        all.addAll(_splitText(comic.title));
        if (comic.subtitle != null && comic.subtitle != "") {
          all.add(comic.subtitle!);
        }
        all.addAll(comic.tags ?? []);
        return StatefulBuilder(builder: (context, setState) {
          return ContentDialog(
            title: 'Block'.tl,
            content: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(400, context.height - 136),
              ),
              child: SingleChildScrollView(
                child: Wrap(
                  runSpacing: 8,
                  spacing: 8,
                  children: [
                    for (var word in all)
                      OptionChip(
                        text: (comic.tags?.contains(word) ?? false)
                            ? word.translateTagIfNeed
                            : word,
                        isSelected: words.contains(word),
                        onTap: () {
                          setState(() {
                            if (!words.contains(word)) {
                              words.add(word);
                            } else {
                              words.remove(word);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ).paddingHorizontal(16),
            ),
            actions: [
              Button.filled(
                onPressed: () {
                  context.pop();
                  for (var word in words) {
                    appdata.settings['blockedWords'].add(word);
                  }
                  appdata.saveData();
                  context.showMessage(message: 'Blocked'.tl);
                  comicTileContext
                      .findAncestorStateOfType<_SliverGridComicsState>()!
                      .update();
                },
                child: Text('Block'.tl),
              ),
            ],
          );
        });
      },
    );
  }
}

Widget _comicThumbnail(
  BuildContext context,
  Comic comic,
  int? heroID,
  double radius,
) {
  final image = _findImageProvider(comic);
  final thumbnail = Container(
    width: double.infinity,
    height: double.infinity,
    decoration: BoxDecoration(
      color: context.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(radius),
    ),
    clipBehavior: Clip.antiAlias,
    child: image == null
        ? Icon(
            Icons.image_outlined,
            color: context.colorScheme.onSurfaceVariant,
          )
        : AnimatedImage(
            image: image,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
  );
  return heroID == null
      ? thumbnail
      : Hero(tag: "cover$heroID", child: thumbnail);
}

class _ComicDescription extends StatelessWidget {
  const _ComicDescription({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.enableTranslate,
    this.badge,
    this.tags,
    this.rating,
  });

  final String title;
  final String subtitle;
  final String description;
  final String? badge;
  final List<String>? tags;
  final bool enableTranslate;
  final double? rating;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final text = Theme.of(context).textTheme;
    final labels =
        tags
            ?.where((tag) => tag.removeAllBlank.isNotEmpty)
            .map((tag) => tag.replaceAll('\n', ' '))
            .toList() ??
        const <String>[];
    final translate = App.locale.languageCode == 'zh' && enableTranslate;
    final language = badge?.trim() ?? '';
    final scaler = MediaQuery.textScalerOf(context);

    Widget chip(String label, Color background, Color foreground) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.labelSmall?.copyWith(
            color: foreground,
            fontSize: 11,
            height: 1.25,
          ),
        ),
      );
    }

    Widget buildTags(BuildContext context, BoxConstraints space) {
      final rowHeight = (scaler.scale(11) * 1.25 + 6).ceilToDouble();
      final rows = space.maxHeight ~/ (rowHeight + 4);
      if (rows == 0 || labels.isEmpty) return const SizedBox.shrink();
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          height: rows * (rowHeight + 4) - 4,
          width: double.infinity,
          child: Wrap(
            clipBehavior: Clip.hardEdge,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final label in labels)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: space.maxWidth < 140
                        ? space.maxWidth
                        : space.maxWidth * .6,
                    minHeight: rowHeight,
                    maxHeight: rowHeight,
                  ),
                  child: chip(
                    translate
                        ? TagsTranslation.translateTag(label)
                        : label.split(':').last,
                    label == 'Unavailable'
                        ? colors.errorContainer
                        : colors.secondaryContainer,
                    label == 'Unavailable'
                        ? colors.onErrorContainer
                        : colors.onSecondaryContainer,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    Widget buildFooter(BoxConstraints remaining, bool compact) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (rating != null && remaining.maxHeight >= 16)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StarRating(value: rating!, size: 16),
                  ),
                if (description.isNotEmpty)
                  Flexible(
                    child: Text(
                      description,
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                      maxLines:
                          compact ||
                              (rating != null && remaining.maxHeight < 50)
                          ? 1
                          : labels.isEmpty
                          ? 3
                          : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
          if (language.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: remaining.maxWidth * .42),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: chip(
                  "${language[0].toUpperCase()}${language.substring(1).toLowerCase()}",
                  colors.tertiaryContainer,
                  colors.onTertiaryContainer,
                ),
              ),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight < scaler.scale(15) * 7;
        final showSubtitle =
            subtitle.trim().isNotEmpty &&
            bounds.maxHeight >= scaler.scale(15) * 5;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .5),
              child: Text(
                title,
                style: text.titleSmall?.copyWith(
                  fontSize: compact ? 14 : 15,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (showSubtitle)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, remaining) {
                  return Column(
                    children: [
                      Expanded(child: LayoutBuilder(builder: buildTags)),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: remaining.maxHeight,
                        ),
                        child: buildFooter(remaining, compact),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class SliverGridComics extends StatefulWidget {
  const SliverGridComics(
      {super.key,
      required this.comics,
      this.onLastItemBuild,
      this.badgeBuilder,
      this.menuBuilder,
      this.onTap,
      this.onLongPressed,
      this.removals,
      this.onRemove,
      this.selections});

  final List<Comic> comics;
  final RemovalController? removals;
  final Future<void> Function(Comic)? onRemove;

  final Map<Comic, bool>? selections;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  @override
  State<SliverGridComics> createState() => _SliverGridComicsState();
}

class _SliverGridComicsState extends State<SliverGridComics> {
  List<Comic> comics = [];
  List<int> heroIDs = [];

  static int _nextHeroID = 0;

  void generateHeroID() {
    heroIDs.clear();
    for (var i = 0; i < comics.length; i++) {
      heroIDs.add(_nextHeroID++);
    }
  }

  @override
  void didUpdateWidget(covariant SliverGridComics oldWidget) {
    if (!comics.isEqualTo(widget.comics)) {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
      generateHeroID();
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    for (var comic in widget.comics) {
      if (isBlocked(comic) == null) {
        comics.add(comic);
      }
    }
    generateHeroID();
    HistoryManager().addListener(update);
    super.initState();
  }

  @override
  void dispose() {
    HistoryManager().removeListener(update);
    super.dispose();
  }

  void update() {
    setState(() {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SliverGridComics(
      comics: comics,
      heroIDs: heroIDs,
      selection: widget.selections,
      removals: widget.removals,
      onRemove: widget.onRemove,
      onLastItemBuild: widget.onLastItemBuild,
      badgeBuilder: widget.badgeBuilder,
      menuBuilder: widget.menuBuilder,
      onTap: widget.onTap,
      onLongPressed: widget.onLongPressed,
    );
  }
}

class _SliverGridComics extends StatelessWidget {
  const _SliverGridComics({
    required this.comics,
    required this.heroIDs,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.removals,
    this.onRemove,
    this.selection,
  });

  final List<Comic> comics;
  final RemovalController? removals;
  final Future<void> Function(Comic)? onRemove;

  final List<int> heroIDs;

  final Map<Comic, bool>? selection;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  @override
  Widget build(BuildContext context) {
    final delegate = SliverGridDelegateWithComics();
    if (removals == null) {
      return SliverGrid(
        delegate: SliverChildBuilderDelegate(_tile, childCount: comics.length),
        gridDelegate: delegate,
      );
    }
    return _ReflowGrid(
      gridDelegate: delegate,
      keys: [for (final item in comics) ValueKey((item.sourceKey, item.id))],
      itemBuilder: _tile,
    );
  }

  Widget _tile(BuildContext context, int index) {
    if (index == comics.length - 1) {
      onLastItemBuild?.call();
    }
    final item = comics[index];
    final heroID = heroIDs[index];
    final selected = selection?[item] ?? false;
    Widget tile = ComicTile(
      comic: item,
      badge: badgeBuilder?.call(item),
      menuOptions: menuBuilder?.call(item),
      onTap: onTap != null ? () => onTap!(item, heroID) : null,
      onLongPressed: onLongPressed != null
          ? () => onLongPressed!(item, heroID)
          : null,
      heroID: heroID,
    );
    if (selection != null) {
      final colors = context.colorScheme;
      tile = Semantics(
        key: ValueKey((item.sourceKey, item.id)),
        selected: selected,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : Colors.transparent,
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
              width: 2,
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          margin: const EdgeInsets.all(2),
          child: tile,
        ),
      );
    }
    if (removals == null) return tile;
    return RemovableItem(
      controller: removals!,
      item: item,
      onRemove: onRemove == null ? null : () => onRemove!(item),
      child: tile,
    );
  }
}

/// return the first blocked keyword, or null if not blocked
String? isBlocked(Comic item) {
  for (var word in appdata.settings['blockedWords']) {
    if (item.title.contains(word)) {
      return word;
    }
    if (item.subtitle?.contains(word) ?? false) {
      return word;
    }
    if (item.description.contains(word)) {
      return word;
    }
    for (var tag in item.tags ?? <String>[]) {
      if (tag == word) {
        return word;
      }
      if (tag.contains(':')) {
        tag = tag.split(':')[1];
        if (tag == word) {
          return word;
        }
      }
    }
  }
  return null;
}

class ComicList extends StatefulWidget {
  const ComicList({
    super.key,
    this.loadPage,
    this.loadNext,
    this.leadingSliver,
    this.trailingSliver,
    this.errorLeading,
    this.menuBuilder,
    this.controller,
    this.refreshHandlerCallback,
    this.enablePageStorage = false,
  });

  final Future<Res<List<Comic>>> Function(int page)? loadPage;

  final Future<Res<List<Comic>>> Function(String? next)? loadNext;

  final Widget? leadingSliver;

  final Widget? trailingSliver;

  final Widget? errorLeading;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final ScrollController? controller;

  final void Function(VoidCallback c)? refreshHandlerCallback;

  final bool enablePageStorage;

  @override
  State<ComicList> createState() => ComicListState();
}

class ComicListState extends State<ComicList> {
  int? _maxPage;

  final Map<int, List<Comic>> _data = {};

  int _page = 1;

  String? _error;

  final _indicatorKey = GlobalKey<RefreshIndicatorState>();
  Future<void>? _refreshing;
  bool _loading = false;
  int _generation = 0;

  String? _nextUrl;

  late bool enablePageStorage = widget.enablePageStorage;

  Map<String, dynamic> get state => {
        'maxPage': _maxPage,
        'data': _data,
        'page': _page,
        'error': _error,
        'nextUrl': _nextUrl,
      };

  void restoreState(Map<String, dynamic>? state) {
    if (state == null || !enablePageStorage) {
      return;
    }
    _maxPage = state['maxPage'];
    _data.clear();
    _data.addAll(state['data']);
    _page = state['page'];
    _error = state['error'];
    _nextUrl = state['nextUrl'];
  }

  void storeState() {
    if (enablePageStorage) {
      PageStorage.of(context).writeState(context, state);
    }
  }

  void refresh() {
    final indicator = _indicatorKey.currentState;
    if (indicator != null) {
      indicator.show();
    } else if (_error != null) {
      setState(() => _error = null);
    }
  }

  Future<void> _refresh() => _refreshing ??=
      _loadPage(1, refresh: true).whenComplete(() => _refreshing = null);

  @override
  void initState() {
    super.initState();
    if (enablePageStorage) {
      restoreState(PageStorage.of(context).readState(context));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.refreshHandlerCallback?.call(refresh);
  }

  void remove(Comic c) {
    if (_data[_page] == null || !_data[_page]!.remove(c)) {
      for (var page in _data.values) {
        if (page.remove(c)) {
          break;
        }
      }
    }
    setState(() {});
  }

  void _selectPage(int page) {
    if (_refreshing != null) return;
    setState(() {
      _error = null;
      _page = page;
    });
  }

  Widget _buildPageSelector() {
    return Row(
      children: [
        FilledButton(
          onPressed: _page > 1 ? () => _selectPage(_page - 1) : null,
          child: Text("Back".tl),
        ).fixWidth(84),
        Expanded(
          child: Center(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  if (_refreshing != null) return;
                  String value = '';
                  showDialog(
                    context: App.rootContext,
                    builder: (context) {
                      return ContentDialog(
                        title: "Jump to page".tl,
                        content: TextField(
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: "Page".tl,
                          ),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          onChanged: (v) {
                            value = v;
                          },
                        ).paddingHorizontal(16),
                        actions: [
                          Button.filled(
                            onPressed: () {
                              Navigator.of(context).pop();
                              var page = int.tryParse(value);
                              if (page == null) {
                                context.showMessage(message: "Invalid page".tl);
                              } else {
                                if (page > 0 &&
                                    (_maxPage == null || page <= _maxPage!)) {
                                  _selectPage(page);
                                } else {
                                  context.showMessage(
                                      message: "Invalid page".tl);
                                }
                              }
                            },
                            child: Text("Jump".tl),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text("Page $_page / ${_maxPage ?? '?'}"),
                ),
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: _page < (_maxPage ?? (_page + 1))
              ? () => _selectPage(_page + 1)
              : null,
          child: Text("Next".tl),
        ).fixWidth(84),
      ],
    ).paddingVertical(8).paddingHorizontal(16);
  }

  Widget _buildSliverPageSelector() {
    return SliverToBoxAdapter(
      child: _buildPageSelector(),
    );
  }

  Future<Res<List<Comic>>> _fetch(int page, String? cursor) async {
    if (widget.loadPage != null) return widget.loadPage!(page);
    if (widget.loadNext != null) return widget.loadNext!(cursor);
    return const Res.error("loadPage and loadNext can't be null at the same time");
  }

  Future<void> _loadPage(int page, {bool refresh = false}) async {
    if (!refresh) {
      if (_loading || _refreshing != null || _data.containsKey(page)) return;
      _loading = true;
    }
    final generation = _generation;
    final paged = widget.loadPage != null;
    try {
      // Cursor sources may need several requests for a jump to a later page.
      var index = paged ? page : (refresh ? 1 : _data.length + 1);
      while (index <= page) {
        final result = await _fetch(index, refresh ? null : _nextUrl);
        if (!mounted || generation != _generation) return;
        if (result.error) throw result.errorMessage!;
        final comics = result.data;
        final next = paged ? null : result.subData as String?;

        if (refresh) {
          // Only a successful refresh invalidates an in-flight next page.
          _generation++;
          _loading = false;
          _data.clear();
          _page = 1;
          _maxPage = null;
          _error = null;
        }
        _data[index] = comics;
        _nextUrl = next;
        if (paged) {
          if (comics.isEmpty) {
            _maxPage ??= index;
          } else if (result.subData is int) {
            _maxPage = result.subData;
          }
        } else if (next == null) {
          _maxPage = index;
          if (_page > index) _page = index;
          break;
        }
        index++;
      }
    } catch (e) {
      if (!mounted || generation != _generation) return;
      if (refresh) {
        context.showMessage(message: e.toString());
      } else {
        _error = e.toString();
      }
    } finally {
      if (mounted && (refresh || generation == _generation)) {
        if (!refresh) _loading = false;
        storeState();
        setState(() {});
      }
    }
  }

  Widget _buildContent({required List<Widget> slivers}) {
    return ExpressiveRefreshIndicator(
      indicatorKey: _indicatorKey,
      onRefresh: _refresh,
      child: SmoothCustomScrollView(
        key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
        controller: widget.controller,
        alwaysScrollable: true,
        slivers: slivers,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicListDisplayMode'];
    return type == 'paging' ? buildPagingMode() : buildContinuousMode();
  }

  Widget buildPagingMode() {
    if (_error != null) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[_page] == null) {
      _loadPage(_page);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(
            child: Center(
              child: ExpressiveLoadingIndicator(),
            ),
          ),
        ],
      );
    }
    return _buildContent(
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        if (_maxPage != 1) _buildSliverPageSelector(),
        SliverGridComics(
          key: ObjectKey(_data[_page]),
          comics: _data[_page] ?? const [],
          menuBuilder: widget.menuBuilder,
        ),
        if (_data[_page]!.length > 6 && _maxPage != 1)
          _buildSliverPageSelector(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }

  Widget buildContinuousMode() {
    if (_error != null && _data.isEmpty) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[1] == null) {
      _loadPage(1);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(
            child: Center(
              child: ExpressiveLoadingIndicator(),
            ),
          ),
        ],
      );
    }
    return _buildContent(
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        SliverGridComics(
          key: ObjectKey(_data[1]),
          comics: _data.values.expand((element) => element).toList(),
          menuBuilder: widget.menuBuilder,
          onLastItemBuild: () {
            if (_error == null && (_maxPage == null || _data.length < _maxPage!)) {
              _loadPage(_data.length + 1);
            }
          },
        ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.error_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, maxLines: 3)),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _error = null;
                      });
                    },
                    child: Text("Retry".tl),
                  ),
                ),
              ],
            ).paddingHorizontal(16).paddingVertical(8),
          )
        else if (_maxPage == null || _data.length < _maxPage!)
          const SliverListLoadingIndicator(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }
}

class StarRating extends StatelessWidget {
  const StarRating({
    super.key,
    required this.value,
    this.onTap,
    this.size = 20,
  });

  final double value; // 0-5

  final VoidCallback? onTap;

  final double size;

  @override
  Widget build(BuildContext context) {
    var interval = size * 0.1;
    var value = this.value;
    if (value.isNaN) {
      value = 0;
    }
    var child = SizedBox(
      height: size,
      width: size * 5 + interval * 4,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++)
            _Star(
              value: (value - i).clamp(0.0, 1.0),
              size: size,
            ).paddingRight(i == 4 ? 0 : interval),
        ],
      ),
    );
    return onTap == null
        ? child
        : GestureDetector(
            onTap: AppHaptics.withTap(onTap),
            child: child,
          );
  }
}

class _Star extends StatelessWidget {
  const _Star({required this.value, required this.size});

  final double value; // 0-1

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Icon(
            Icons.star_outline,
            size: size,
            color: context.colorScheme.secondary,
          ),
          ClipRect(
            clipper: _StarClipper(value),
            child: Icon(
              Icons.star,
              size: size,
              color: context.colorScheme.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StarClipper extends CustomClipper<Rect> {
  final double value;

  _StarClipper(this.value);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * value, size.height);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) {
    return oldClipper is! _StarClipper || oldClipper.value != value;
  }
}

/// The source uses one point per half star. Zero means no selection yet.
class RatingWidget extends StatelessWidget {
  const RatingWidget({
    super.key,
    required this.value,
    required this.onRatingUpdate,
  });

  final int value;
  final ValueChanged<int>? onRatingUpdate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final enabled = onRatingUpdate != null;
    String describe(int points) =>
        points == 0 ? 'Not rated'.tl : '${points / 2} / 5';
    void select(Offset position, BuildContext target) {
      final width = target.size!.width;
      final x = Directionality.of(target) == TextDirection.rtl
          ? width - position.dx
          : position.dx;
      final next = (x * 10 / width).ceil().clamp(1, 10);
      if (next != value) onRatingUpdate?.call(next);
    }

    return Semantics(
      label: 'Rating'.tl,
      value: describe(value),
      enabled: enabled,
      increasedValue: enabled && value < 10 ? describe(value + 1) : null,
      decreasedValue: enabled && value > 1 ? describe(value - 1) : null,
      onIncrease: enabled && value < 10
          ? () => onRatingUpdate!(value + 1)
          : null,
      onDecrease: enabled && value > 1
          ? () => onRatingUpdate!(value - 1)
          : null,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 240,
            height: 48,
            child: Builder(
              builder: (target) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: enabled
                    ? (event) => select(event.localPosition, target)
                    : null,
                onHorizontalDragStart: enabled
                    ? (event) => select(event.localPosition, target)
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (event) => select(event.localPosition, target)
                    : null,
                child: Row(
                  children: List.generate(5, (index) {
                    final fill = (value - 2 * index).clamp(0, 2);
                    return Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            switch (fill) {
                              0 => Icons.star_outline_rounded,
                              1 => Icons.star_half_rounded,
                              _ => Icons.star_rounded,
                            },
                            key: ValueKey(fill),
                            size: 40,
                            color: fill == 0 ? colors.outline : colors.primary,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(describe(value), style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

class CommentActions extends StatefulWidget {
  const CommentActions({
    super.key,
    required this.comment,
    required this.source,
    required this.comicId,
    required this.subId,
    required this.onReply,
  });

  final Comment comment;
  final ComicSource source;
  final String comicId;
  final String? subId;
  final VoidCallback onReply;

  @override
  State<CommentActions> createState() => _CommentActionsState();
}

class _CommentActionsState extends State<CommentActions> {
  late bool liked = widget.comment.isLiked ?? false;
  late int likes = widget.comment.score ?? 0;
  bool liking = false;
  int voting = 0;

  Future<void> like() async {
    if (liking) return;
    setState(() => liking = true);
    final result = await widget.source.likeCommentFunc!(
      widget.comicId,
      widget.subId,
      widget.comment.id!,
      !liked,
    );
    if (!mounted) return;
    if (result.success) {
      liked = !liked;
      likes += liked ? 1 : -1;
    } else {
      context.showMessage(message: result.errorMessage ?? 'Error'.tl);
    }
    setState(() => liking = false);
  }

  Future<void> vote(int direction) async {
    if (voting != 0) return;
    setState(() => voting = direction);
    final comment = widget.comment;
    final cancel = comment.voteStatus == direction;
    final result = await widget.source.voteCommentFunc!(
      widget.comicId,
      widget.subId,
      comment.id!,
      direction == 1,
      cancel,
    );
    if (!mounted) return;
    if (result.success) {
      comment.voteStatus = cancel ? 0 : direction;
      comment.score = result.data ?? comment.score;
    } else {
      context.showMessage(message: result.errorMessage ?? 'Error'.tl);
    }
    setState(() => voting = 0);
  }

  @override
  Widget build(BuildContext context) {
    final comment = widget.comment;
    final colors = context.colorScheme;
    final actions =
        <
          ({
            String label,
            IconData icon,
            int? count,
            bool? selected,
            bool busy,
            VoidCallback? tap,
          })
        >[
          if (comment.score != null && widget.source.voteCommentFunc != null)
            for (final direction in [1, -1])
              (
                label: direction == 1 ? 'Upvote'.tl : 'Downvote'.tl,
                icon: direction == 1
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                count: direction == 1 ? comment.score : null,
                selected: comment.voteStatus == direction,
                busy: voting == direction,
                tap: voting == 0 ? () => vote(direction) : null,
              ),
          if (comment.score != null && widget.source.likeCommentFunc != null)
            (
              label: 'Like'.tl,
              icon: liked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              count: likes,
              selected: liked,
              busy: liking,
              tap: liking ? null : like,
            ),
          if (comment.replyCount != null)
            (
              label: 'Replies'.tl,
              icon: Icons.reply_rounded,
              count: comment.replyCount,
              selected: null,
              busy: false,
              tap: widget.onReply,
            ),
        ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 2,
        runSpacing: 4,
        children: [
          for (final (index, action) in actions.indexed)
            Semantics(
              selected: action.selected,
              child: Tooltip(
                message: action.label,
                child: FilledButton.tonal(
                  onPressed: action.tap,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    visualDensity: VisualDensity.standard,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    backgroundColor: action.selected == true
                        ? colors.primary
                        : colors.surfaceContainerHigh,
                    foregroundColor: action.selected == true
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                    animationDuration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadiusDirectional.horizontal(
                        start: Radius.circular(
                          index == 0 || action.selected == true ? 24 : 6,
                        ),
                        end: Radius.circular(
                          index == actions.length - 1 || action.selected == true
                              ? 24
                              : 6,
                        ),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (action.busy)
                        const ExpressiveLoadingIndicator(size: 20)
                      else
                        Icon(action.icon, size: 20),
                      if (action.count != null) ...[
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            action.count.toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SimpleComicTile extends StatelessWidget {
  const SimpleComicTile({
    super.key,
    required this.comic,
    this.onTap,
    this.withTitle = false,
    this.heroID,
  });

  final Comic comic;

  final void Function()? onTap;

  final bool withTitle;

  final int? heroID;

  @override
  Widget build(BuildContext context) {
    Widget child = AnimatedTapRegion(
      borderRadius: 16,
      onTap:
          onTap ??
          () {
            context.to(
              () => ComicPage(
                id: comic.id,
                sourceKey: comic.sourceKey,
                cover: comic.cover,
                title: comic.title,
                heroID: heroID,
              ),
            );
          },
      child: SizedBox(
        width: 98,
        height: 136,
        child: _comicThumbnail(context, comic, heroID, 16),
      ),
    );

    if (withTitle) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 4),
          SizedBox(
            width: 92,
            child: Center(
              child: Text(
                comic.title.replaceAll('\n', ''),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: context.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }

    return child;
  }
}
