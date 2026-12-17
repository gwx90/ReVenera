part of 'comic_page.dart';

class _ComicChapters extends StatefulWidget {
  const _ComicChapters({
    required this.chapters,
    required this.history,
    required this.onRead,
  });

  final ComicChapters chapters;
  final History? history;
  final ValueChanged<int> onRead;

  @override
  State<_ComicChapters> createState() => _ComicChaptersState();
}

class _ComicChaptersState extends State<_ComicChapters>
    with SingleTickerProviderStateMixin {
  bool reverse = appdata.settings['reverseChapterOrder'] ?? false;
  bool showAll = false;
  int group = 0;
  TabController? tabs;

  @override
  void initState() {
    super.initState();
    final count = widget.chapters.groupCount;
    if (count > 0) {
      group = ((widget.history?.group ?? 1) - 1).clamp(0, count - 1);
      tabs = TabController(length: count, initialIndex: group, vsync: this)
        ..addListener(_selectGroup);
    }
  }

  void _selectGroup() {
    if (group != tabs!.index) setState(() => group = tabs!.index);
  }

  @override
  void dispose() {
    tabs?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chapters = widget.chapters;
    final history = widget.history;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final titles =
        (chapters.isGrouped
                ? chapters.getGroupByIndex(group).values
                : chapters.titles)
            .toList(growable: false);
    // Reader takes a one-based absolute chapter, even when a group is shown.
    final offset = chapters.groups
        .take(group)
        .fold<int>(0, (sum, name) => sum + chapters.getGroup(name).length);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _SectionHeading(
            'Chapters'.tl,
            Icons.format_list_numbered_rounded,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${titles.length}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(width: 8),
                PressFeedback(
                  child: IconButton.filledTonal(
                    tooltip: 'Order'.tl,
                    isSelected: reverse,
                    icon: const Icon(Icons.vertical_align_bottom_rounded),
                    selectedIcon: const Icon(Icons.vertical_align_top_rounded),
                    onPressed: () => setState(() => reverse = !reverse),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (chapters.isGrouped)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppTabBar(
                controller: tabs,
                withUnderLine: false,
                tabs: [for (final name in chapters.groups) Tab(text: name)],
              ),
            ),
          ),
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final columns = math.max(
              1,
              constraints.crossAxisExtent ~/ (142 * scale),
            );
            final count = showAll
                ? titles.length
                : math.min(titles.length, columns * 8);
            return SliverMainAxisGroup(
              slivers: [
                SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    mainAxisExtent: math.max(52, 38 * scale + 14),
                  ),
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final i = reverse ? titles.length - index - 1 : index;
                    final chapter = offset + i + 1;
                    final visited =
                        history != null &&
                        (history.readEpisode.contains('$chapter') ||
                            (chapters.isGrouped &&
                                history.readEpisode.contains(
                                  '${group + 1}-${i + 1}',
                                )));
                    final current =
                        history != null &&
                        (chapters.isGrouped && history.group != null
                            ? history.group == group + 1 && history.ep == i + 1
                            : history.ep == chapter);
                    return _ChapterTile(
                      title: titles[i],
                      current: current,
                      visited: visited,
                      onPressed: () => widget.onRead(chapter),
                    );
                  },
                ),
                if (count < titles.length)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: PressFeedback(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: Text(
                            '${"Show all".tl} (${titles.length})',
                            textAlign: TextAlign.center,
                          ),
                          onPressed: () => setState(() => showAll = true),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({
    required this.title,
    required this.current,
    required this.visited,
    required this.onPressed,
  });
  final String title;
  final bool current;
  final bool visited;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final ink = current
        ? colors.onPrimaryContainer
        : visited
        ? colors.onSurfaceVariant
        : colors.onSurface;
    return Semantics(
      button: true,
      selected: current,
      child: PressFeedback(
        child: Tooltip(
          message: title,
          excludeFromSemantics: true,
          child: Material(
            color: current
                ? colors.primaryContainer
                : visited
                ? colors.surfaceContainerLow
                : colors.surfaceContainer,
            borderRadius: BorderRadius.circular(current ? 26 : 16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (current || visited) ...[
                      Icon(
                        current ? Icons.menu_book_rounded : Icons.check_rounded,
                        size: 18,
                        color: ink,
                        semanticLabel: current ? 'Reading'.tl : 'Read'.tl,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          height: 1.25,
                          color: ink,
                          fontWeight: current
                              ? FontWeight.w700
                              : visited
                              ? FontWeight.w400
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
