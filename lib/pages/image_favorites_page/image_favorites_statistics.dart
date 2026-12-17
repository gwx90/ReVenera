part of 'image_favorites_page.dart';

class _ImageFavoritesStatistics extends StatefulWidget {
  const _ImageFavoritesStatistics();

  @override
  State<_ImageFavoritesStatistics> createState() =>
      _ImageFavoritesStatisticsState();
}

class _ImageFavoritesStatisticsState extends State<_ImageFavoritesStatistics> {
  final statistics = ImageFavoriteManager.computeImageFavorites();
  int displayType = 0;

  @override
  Widget build(BuildContext context) {
    final labels = ['Tags'.tl, 'Authors'.tl, 'Comics'.tl];
    return ContentDialog(
      title: 'Statistics'.tl,
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: FutureBuilder<ImageFavoritesComputed>(
          future: statistics,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Center(child: Text('Error'.tl));
            final data = snapshot.data;
            if (data == null) {
              return const Center(child: ExpressiveLoadingIndicator());
            }
            final entries = switch (displayType) {
              0 => data.tags,
              1 => data.authors,
              _ => data.comics,
            };
            final maxCount = entries.firstOrNull?.count ?? 0;
            return Column(
              children: [
                Text("${'Image Favorites'.tl} · ${data.count}"),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (i, label) in labels.indexed)
                      ChoiceChip(
                        label: Text(label),
                        selected: displayType == i,
                        onSelected: (_) => setState(() => displayType = i),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (entries.isEmpty) Text('No search results found'.tl),
                for (final entry in entries)
                  _ChartLine(
                    text: entry.text,
                    count: entry.count,
                    maxCount: maxCount,
                    enableTranslation: displayType != 2,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ChartLine extends StatelessWidget {
  const _ChartLine({
    required this.text,
    required this.count,
    required this.maxCount,
    required this.enableTranslation,
  });

  final String text;

  final int count;

  final int maxCount;

  final bool enableTranslation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    var label = text;
    if (enableTranslation && App.locale.countryCode == 'CN') {
      label = label.translateTagsToCN;
    }
    if (enableTranslation && label.contains(':')) {
      label = label.split(':').last;
    }
    return InkWell(
      onTap: () => Navigator.pop(context, text),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: TweenAnimationBuilder<double>(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                tween: Tween(
                  begin: 0.0,
                  end: maxCount > 0 ? count / maxCount : 0.0,
                ),
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  color: colors.tertiary,
                  backgroundColor: colors.tertiaryContainer,
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text('$count', style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}
