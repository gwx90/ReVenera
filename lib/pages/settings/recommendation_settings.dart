import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/daily_recommendations.dart';
import 'package:venera/foundation/recommendation_source.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

class RecommendationSettings extends StatefulWidget {
  const RecommendationSettings({super.key});

  @override
  State<RecommendationSettings> createState() => _RecommendationSettingsState();
}

class _RecommendationSettingsState extends State<RecommendationSettings> {
  final draft = DailySelection.current();
  late bool enabled = draft.enabled;
  final input = TextEditingController();
  late final categories = {
    for (final source in ComicSource.all())
      source: recommendationCategories(
        source,
      ).map((item) => item.label.trim()).toSet(),
  };
  int limit = 32;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _save() {
    appdata.settings['dailyRecommendations'] = DailySelection(
      enabled: enabled,
      sources: draft.sources,
      tags: draft.tags,
    ).toJson();
    appdata.saveData();
    App.rootPop();
  }

  void _add(String value) {
    final tag = value.trim();
    if (tag.isEmpty) return;
    setState(() {
      if (!draft.tags.any((t) => t.toLowerCase() == tag.toLowerCase())) {
        draft.tags.add(tag);
      }
      input.clear();
      limit = 32;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = input.text.trim().toLowerCase();
    final sources = draft.sources;
    final tags = draft.tags;
    final choices = categories.entries
        .where((entry) => sources.isEmpty || sources.contains(entry.key.key))
        .expand((entry) => entry.value)
        .where(
          (tag) =>
              !tags.contains(tag) &&
              (query.isEmpty ||
                  tag.toLowerCase().contains(query) ||
                  tag.translateTagIfNeed.toLowerCase().contains(query)),
        )
        .toSet()
        .take(limit + 1)
        .toList();
    return PopUpWidgetScaffold(
      title: 'Daily picks'.tl,
      tailing: [FilledButton(onPressed: _save, child: Text('Confirm'.tl))],
      body: ListView(
        padding: EdgeInsets.fromLTRB(18, 8, 18, 24 + context.padding.bottom),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          SwitchListTile(
            title: Text('Show on home'.tl),
            secondary: const Icon(Icons.auto_awesome_rounded),
            value: enabled,
            onChanged: (v) {
              AppHaptics.select();
              setState(() => enabled = v);
            },
            tileColor: theme.colorScheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          if (categories.isNotEmpty || sources.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Comic Source'.tl, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: Text('All'.tl),
                  selected: sources.isEmpty,
                  onSelected: (_) => setState(sources.clear),
                ),
                for (final key in {
                  ...categories.keys.map((s) => s.key),
                  ...sources,
                })
                  FilterChip(
                    label: Text(ComicSource.find(key)?.name ?? key),
                    selected: sources.contains(key),
                    onSelected: (v) => setState(
                      () => v ? sources.add(key) : sources.remove(key),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text('Tags'.tl, style: theme.textTheme.titleMedium),
              ),
              TextButton(
                onPressed: tags.isEmpty ? null : () => setState(tags.clear),
                child: Text('Reset'.tl),
              ),
            ],
          ),
          Text(
            'Pick any tags to match. Leave them empty to use enabled Explore pages.'
                .tl,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final tag in tags)
                    InputChip(
                      selected: true,
                      label: Text(tag.translateTagIfNeed),
                      onDeleted: () => setState(() => tags.remove(tag)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: input,
            decoration: InputDecoration(
              hintText: 'Find or add a tag'.tl,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                tooltip: 'Add'.tl,
                onPressed: query.isEmpty ? null : () => _add(input.text),
                icon: const Icon(Icons.add_rounded),
              ),
              filled: true,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(28)),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() => limit = 32),
            onSubmitted: _add,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final tag in choices.take(limit))
                FilterChip(
                  label: Text(tag.translateTagIfNeed),
                  onSelected: (_) => _add(tag),
                ),
            ],
          ),
          if (choices.length > limit)
            TextButton(
              onPressed: () => setState(() => limit += 32),
              child: Text('More tags'.tl),
            ),
        ],
      ),
    );
  }
}
