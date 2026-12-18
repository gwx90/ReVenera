part of 'comic_page.dart';

class _ComicInfo extends StatelessWidget {
  const _ComicInfo(this.comic, this.source, this.onTapTag);

  final ComicDetails comic;
  final ComicSource source;
  final void Function(String tag, String namespace) onTapTag;

  String _formatTime(String time) {
    final stamp = int.tryParse(time);
    if (stamp != null) {
      final ms = stamp > 1000000000000 ? stamp : stamp * 1000;
      if (ms.abs() <= 8640000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(
          ms,
        ).toString().substring(0, 19);
      }
    }
    if (time.contains('T') || time.contains('Z')) {
      final date = DateTime.tryParse(time);
      if (date != null) return date.toString().substring(0, 19);
    }
    return time;
  }

  @override
  Widget build(BuildContext context) {
    final translate =
        App.locale.languageCode == 'zh' && source.enableTagsTranslate;
    final colors = context.colorScheme;
    final type = Theme.of(context).textTheme;
    final fields = [
      if (comic.uploader != null) ('Uploader'.tl, comic.uploader!),
      if (comic.uploadTime != null)
        ('Upload Time'.tl, _formatTime(comic.uploadTime!)),
      if (comic.updateTime != null)
        ('Update Time'.tl, _formatTime(comic.updateTime!)),
      if (comic.maxPage != null) ('Pages'.tl, comic.maxPage.toString()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeading('Information'.tl, Icons.info_outline_rounded),
        for (final entry in comic.tags.entries)
          if (entry.value.isNotEmpty) ...[
            if (entry.key.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  entry.key.ts(source.key),
                  style: type.labelLarge?.copyWith(color: colors.primary),
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in entry.value)
                  _TagChip(
                    label: translate
                        ? TagsTranslation.translationTagWithNamespace(
                            tag,
                            entry.key.toLowerCase(),
                          )
                        : tag,
                    onView: source.handleClickTagEvent == null
                        ? null
                        : () => onTapTag(tag, entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        if (fields.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: colors.surfaceContainerLow,
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (final (label, value) in fields)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 14,
                    runSpacing: 2,
                    children: [
                      Text(
                        label,
                        style: type.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Text(value, style: type.titleSmall),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.onView});

  final String label;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    void copy() {
      Clipboard.setData(ClipboardData(text: label));
      context.showMessage(message: 'Copied'.tl);
    }

    return PressFeedback(
      child: Material(
        borderRadius: BorderRadius.circular(16),
        color: context.colorScheme.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onView,
          enableFeedback: false,
          onLongPress: AppHaptics.withLongPress(copy),
          onSecondaryTapDown: (details) {
            showMenuX(context, details.globalPosition, [
              if (onView != null)
                MenuEntry(
                  icon: Icons.visibility_rounded,
                  text: 'View'.tl,
                  onClick: onView!,
                ),
              MenuEntry(
                icon: Icons.copy_rounded,
                text: 'Copy'.tl,
                onClick: copy,
              ),
            ]);
          },
          child: Semantics(
            button: onView != null,
            onLongPressHint: 'Copy'.tl,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
