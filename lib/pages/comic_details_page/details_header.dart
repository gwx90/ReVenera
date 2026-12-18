part of 'comic_page.dart';

extension _DetailsHeader on _ComicPageState {
  // Keep the same hero (and its image stream) mounted while the source loads.
  Widget _buildHeader(ComicDetails? details) {
    final colors = context.colorScheme;
    final title = details?.title ?? widget.title;
    final subtitle = details?.subTitle;
    final type = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= changePoint - 32;
              final stacked = box.maxWidth < 246 * scale;
              final coverWidth = stacked
                  ? math.min(132.0, box.maxWidth)
                  : (box.maxWidth * .35).clamp(92.0, wide ? 172.0 : 142.0);
              final poster = _poster(coverWidth, details != null);
              final text = Column(
                crossAxisAlignment: stacked
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Semantics(
                      header: true,
                      child: SelectionArea(
                        child: Text(
                          title,
                          textAlign: stacked
                              ? TextAlign.center
                              : TextAlign.start,
                          style: (wide ? type.headlineMedium : type.titleLarge)
                              ?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w800,
                                height: 1.18,
                              ),
                        ),
                      ),
                    )
                  else
                    const _SkeletonLine(width: 168, height: 24),
                  if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SelectionArea(
                      child: Text(
                        subtitle,
                        textAlign: stacked ? TextAlign.center : TextAlign.start,
                        style: type.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  if (details == null) ...[
                    const SizedBox(height: 10),
                    const _SkeletonLine(width: 100, height: 16),
                  ] else if (details.stars != null)
                    _rating(details.stars!)
                  else if ((details.chapters?.length ?? 0) > 0 ||
                      (details.maxPage ?? 0) > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        (details.chapters?.length ?? 0) > 0
                            ? '${"Chapters".tl} · ${details.chapters!.length}'
                            : '${"Pages".tl} · ${details.maxPage}',
                        style: type.labelLarge?.copyWith(color: colors.primary),
                      ),
                    ),
                ],
              );
              final spacing = wide ? 26.0 : 18.0;
              final available = box.maxWidth - coverWidth - spacing;
              final besideCover =
                  !stacked &&
                  (wide || (history == null && available >= 178 * scale));
              final controls = Padding(
                padding: EdgeInsets.only(top: besideCover ? 10 : 18),
                child: _readingControls(
                  details,
                  width: besideCover ? available : box.maxWidth,
                  besideCover: besideCover,
                ),
              );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: poster),
                    const SizedBox(height: 16),
                    text,
                    controls,
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      poster,
                      SizedBox(width: spacing),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [text, if (besideCover) controls],
                        ),
                      ),
                    ],
                  ),
                  if (!besideCover) controls,
                ],
              );
            },
          ),
        ),
        if (details == null)
          Row(
            spacing: 4,
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Container(
                    height: 64,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: _actionShape(first: i == 0, last: i == 3),
                    ),
                  ),
                ),
            ],
          )
        else
          _secondaryActions(),
      ],
    );
  }

  Widget _poster(double width, bool loaded) {
    final url = _coverUrl;
    final colors = context.colorScheme;
    final hasImage = url != null && url.trim().isNotEmpty;
    final interactive = loaded && hasImage;
    final corners = BorderRadius.circular(16);
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Icon(
        Icons.auto_stories_rounded,
        size: width * .42,
        color: colors.onPrimaryContainer,
      ),
    );
    return SizedBox(
      width: width,
      height: width / .72,
      child: PressFeedback(
        scale: interactive ? .966 : 1,
        child: Semantics(
          label: 'Cover'.tl,
          image: true,
          button: interactive,
          onLongPressHint: interactive ? 'Save Image'.tl : null,
          child: Hero(
            tag: 'cover${widget.heroID}',
            child: Material(
              borderRadius: corners,
              color: colors.surfaceContainerHigh,
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasImage)
                    Image(
                      image: CachedImageProvider(
                        url,
                        sourceKey: widget.sourceKey,
                        cid: widget.id,
                      ),
                      excludeFromSemantics: true,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -.18),
                      frameBuilder: (_, image, frame, _) =>
                          frame == null ? fallback : image,
                      errorBuilder: (_, _, _) => fallback,
                    )
                  else
                    fallback,
                  if (interactive)
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => _viewCover(context),
                        enableFeedback: false,
                        onLongPress: AppHaptics.withLongPress(
                          () => _saveCover(context),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rating(double value) {
    final canRate = comicSource.isLogged && comicSource.starRatingFunc != null;
    final score = value.toStringAsFixed(2);
    final rating = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StarRating(value: value, size: 18),
            Text(score, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
    if (!canRate) return rating;
    return PressFeedback(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: starRating,
          borderRadius: BorderRadius.circular(16),
          child: Semantics(button: true, label: 'Rating'.tl, child: rating),
        ),
      ),
    );
  }

  Widget _readingControls(
    ComicDetails? details, {
    required double width,
    required bool besideCover,
  }) {
    final saved = history;
    final resume =
        saved != null &&
        (saved.ep > 1 || saved.page > 1 || (saved.group ?? 1) > 1);
    final primary = _ReadingButton(
      icon: resume ? Icons.play_arrow_rounded : Icons.auto_stories_rounded,
      text: resume ? 'Continue'.tl : 'Read'.tl,
      onPressed: details == null ? null : (resume ? continueRead : read),
      primary: true,
    );
    final extras = [
      if (resume)
        _ReadingButton(
          icon: Icons.restart_alt_rounded,
          text: 'Start over'.tl,
          onPressed: details == null ? null : read,
        ),
      _ReadingButton(
        icon: isDownloaded
            ? Icons.download_done_rounded
            : Icons.download_rounded,
        text: 'Download'.tl,
        onPressed: details == null ? null : download,
      ),
    ];
    // Keep the secondary keys square. At large type the primary action
    // takes its own line, with the secondary pair together below it.
    const gap = 10.0;
    final scale = _ReadingButton.scaleOf(context);
    final side = math.min(width, 64 * scale);
    final remaining = width - extras.length * (side + gap);
    final wrap = remaining < 104 * scale;
    final primaryWidth = math.min(224 * scale, wrap ? width : remaining);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved != null && details != null)
          _ReadingPosition(saved, details.chapters),
        Wrap(
          spacing: gap,
          runSpacing: gap,
          alignment: besideCover ? WrapAlignment.start : WrapAlignment.center,
          children: [
            SizedBox(width: primaryWidth, height: side, child: primary),
            for (final button in extras)
              SizedBox.square(dimension: side, child: button),
          ],
        ),
      ],
    );
  }

  Widget _secondaryActions() {
    final favorite = isFavorite || isAddToLocalFav;
    final actions = [
      _DetailAction(
        text: 'Favorite'.tl,
        icon: favorite ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
        selected: favorite,
        onPressed: openFavPanel,
        onLongPress: quickFavorite,
      ),
      if (comic.isLiked != null && comicSource.likeOrUnlikeComic != null)
        _DetailAction(
          text: isLiked ? 'Liked'.tl : 'Like'.tl,
          count: comic.likesCount == null
              ? null
              : comic.likesCount! + (isLiked ? 1 : 0),
          icon: isLiked
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          selected: isLiked,
          onPressed: isLiking ? null : likeOrUnlike,
        ),
      if (comicSource.commentsLoader != null)
        _DetailAction(
          text: 'Comments'.tl,
          count: comic.commentCount,
          icon: Icons.chat_bubble_outline_rounded,
          onPressed: showComments,
        ),
      _DetailAction(
        text: 'Share'.tl,
        icon: Icons.share_rounded,
        onPressed: share,
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final available =
            box.maxWidth * 13 / MediaQuery.textScalerOf(context).scale(13);
        final columns = available >= 70 * actions.length ? actions.length : 2;
        return Column(
          spacing: 4,
          children: [
            for (var start = 0; start < actions.length; start += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    for (
                      var i = start;
                      i < math.min(actions.length, start + columns);
                      i++
                    )
                      Expanded(
                        child: actions[i].buildButton(
                          context,
                          first: i == start,
                          last:
                              i + 1 == start + columns ||
                              i + 1 == actions.length,
                          horizontal: available >= columns * 138,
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
}

class _ReadingButton extends StatelessWidget {
  const _ReadingButton({
    required this.icon,
    required this.text,
    required this.onPressed,
    this.primary = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onPressed;
  final bool primary;

  static double scaleOf(BuildContext context) =>
      math.max(1, MediaQuery.textScalerOf(context).scale(12) / 12);

  RoundedRectangleBorder _shape(double press, double scale) {
    final round = Radius.circular((32 - 14 * press) * scale);
    final fold = Radius.circular((9 + 9 * press) * scale);
    return RoundedRectangleBorder(
      borderRadius: primary
          ? BorderRadiusDirectional.only(
              topStart: round,
              bottomEnd: round,
              topEnd: fold,
              bottomStart: fold,
            )
          : BorderRadius.circular((19 + 10 * press) * scale),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final type = Theme.of(context).textTheme;
    final scale = scaleOf(context);
    if (onPressed == null) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          shape: _shape(0, scale),
          color: primary
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
        ),
        child: primary
            ? const Center(child: ExpressiveLoadingIndicator(size: 30))
            : null,
      );
    }
    final reduced = MediaQuery.disableAnimationsOf(context);
    final symbol = Icon(
      icon,
      key: ValueKey(icon),
      size: (primary ? 26 : 23) * math.min(1.4, scale),
    );
    final action = AppHaptics.withTap(onPressed);
    final style =
        FilledButton.styleFrom(
          backgroundColor: primary ? colors.primary : colors.primaryContainer,
          foregroundColor: primary
              ? colors.onPrimary
              : colors.onPrimaryContainer,
          padding: EdgeInsets.symmetric(horizontal: primary ? 10 : 4),
          textStyle: primary
              ? type.titleMedium?.copyWith(fontWeight: FontWeight.w700)
              : type.labelMedium?.copyWith(letterSpacing: 0, height: 1.2),
          animationDuration: Duration.zero,
          splashFactory: NoSplash.splashFactory,
          enableFeedback: false,
        ).copyWith(
          overlayColor: reduced
              ? null
              : const WidgetStateProperty.fromMap({
                  WidgetState.pressed: Colors.transparent,
                }),
        );
    return PressFeedback(
      transform: (_, press, label) {
        return Transform.scale(
          scale: 1 - (primary ? .035 : .07) * press,
          child: FilledButton(
            onPressed: action,
            style: style.copyWith(
              shape: WidgetStatePropertyAll(_shape(press, scale)),
            ),
            child: primary
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      symbol,
                      const SizedBox(width: 7),
                      Flexible(child: label),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 3,
                    children: [
                      icon == Icons.restart_alt_rounded
                          ? Transform.rotate(angle: -press * .95, child: symbol)
                          : Transform.translate(
                              offset: Offset(0, press * 2),
                              child: AnimatedSwitcher(
                                duration: reduced
                                    ? Duration.zero
                                    : const Duration(milliseconds: 260),
                                switchInCurve: Curves.easeOutBack,
                                transitionBuilder: (child, animation) =>
                                    ScaleTransition(
                                      scale: animation,
                                      child: child,
                                    ),
                                child: symbol,
                              ),
                            ),
                      label,
                    ],
                  ),
          ),
        );
      },
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1)),
    );
  }
}

BorderRadiusDirectional _actionShape({
  required bool first,
  required bool last,
}) => BorderRadiusDirectional.horizontal(
  start: Radius.circular(first ? 24 : 7),
  end: Radius.circular(last ? 24 : 7),
);

class _DetailAction {
  const _DetailAction({
    required this.text,
    required this.icon,
    required this.onPressed,
    this.count,
    this.selected,
    this.onLongPress,
  });

  final String text;
  final IconData icon;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final int? count;
  final bool? selected;

  Widget buildButton(
    BuildContext context, {
    required bool first,
    required bool last,
    required bool horizontal,
  }) {
    final colors = context.colorScheme;
    final active = selected == true;
    final foreground = active ? colors.onSecondaryContainer : colors.onSurface;
    final symbol = onPressed == null
        ? const ExpressiveLoadingIndicator(size: 22)
        : Icon(icon, color: active ? foreground : colors.primary, size: 22);
    final label = Text(
      count?.toString() ?? text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontSize: 13, color: foreground),
    );
    final button = PressFeedback(
      child: Semantics(
        selected: selected,
        button: true,
        label: count == null ? null : text,
        child: Material(
          color: active ? colors.secondaryContainer : colors.surfaceContainer,
          borderRadius: _actionShape(
            first: first || active,
            last: last || active,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            enableFeedback: onLongPress == null,
            onLongPress: AppHaptics.withLongPress(onLongPress),
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: horizontal ? 14 : 10,
                horizontal: 4,
              ),
              child: horizontal
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        symbol,
                        const SizedBox(width: 8),
                        Flexible(child: label),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [symbol, const SizedBox(height: 4), label],
                    ),
            ),
          ),
        ),
      ),
    );
    return count == null
        ? button
        : Tooltip(message: text, excludeFromSemantics: true, child: button);
  }
}

class _ReadingPosition extends StatelessWidget {
  const _ReadingPosition(this.history, this.chapters);

  final History history;
  final ComicChapters? chapters;

  String get _position {
    final entries = chapters;
    final group = history.group;
    final ep = history.ep;
    final page = history.page;
    final grouped =
        entries != null &&
        entries.isGrouped &&
        group != null &&
        group > 0 &&
        group <= entries.groupCount;
    return [
      'Last Reading'.tl,
      if (grouped) entries.groups.elementAt(group - 1),
      if (entries != null && ep > 0)
        (grouped ? entries.getGroupByIndex(group - 1).values : entries.titles)
                .elementAtOrNull(ep - 1) ??
            'Chapter @ep'.tlParams({'ep': ep}),
      if (page > 0) 'Page @page'.tlParams({'page': page}),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final pages = history.maxPage ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _position,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ],
          ),
          if (history.page > 0 && history.page <= pages) ...[
            const SizedBox(height: 8),
            ReadingProgressWave(value: history.page / pages),
          ],
        ],
      ),
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colorScheme.onSurface.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(28),
      ),
    );
  }
}
