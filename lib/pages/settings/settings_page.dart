import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/components/theme_reveal.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/launcher_icons.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/data.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

import 'recommendation_settings.dart';

part 'reader.dart';
part 'explore_settings.dart';
part 'setting_components.dart';
part 'appearance.dart';
part 'app_icon.dart';
part 'local_favorites.dart';
part 'app.dart';
part 'about.dart';
part 'network.dart';
part 'debug.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int currentPage = -1;

  ColorScheme get colors => Theme.of(context).colorScheme;

  bool get enableTwoViews => context.width > 720;

  final categories = <String>[
    "Explore",
    "Reading",
    "Appearance",
    "Local Favorites",
    "APP",
    "Network",
    "About",
    "Debug",
  ];

  final icons = <IconData>[
    Icons.explore,
    Icons.book,
    Icons.color_lens,
    Icons.collections_bookmark_rounded,
    Icons.apps,
    Icons.public,
    Icons.info,
    Icons.bug_report,
  ];

  @override
  void initState() {
    currentPage = widget.initialPage;
    super.initState();
  }

  int get selectedPage => currentPage < 0 ? 0 : currentPage;

  @override
  Widget build(BuildContext context) {
    if (!enableTwoViews) return buildLeft();
    final page = selectedPage;
    return ThemeReveal(
      child: Material(
        color: colors.surfaceContainerLow,
        child: Row(
          children: [
            SizedBox(width: 280, child: buildLeft()),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  0,
                  context.padding.top + 8,
                  12,
                  12,
                ),
                child: Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(28),
                  clipBehavior: Clip.antiAlias,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Navigator(
                        key: ValueKey(page),
                        onGenerateRoute: (_) => MaterialPageRoute(
                          builder: (_) => _SettingsDetailPage(pageIndex: page),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildLeft() {
    return Material(
      color: colors.surfaceContainerLow,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back'.tl,
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: context.pop,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Settings'.tl,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: categories.length,
                itemBuilder: buildCategory,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildCategory(BuildContext context, int id) {
    final selected = enableTwoViews && id == selectedPage;
    final first = id == 0 || id == 4 || id == 6;
    final last = id == 3 || id == 5 || id == categories.length - 1;
    final foreground = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 14 : 3),
      child: Material(
        color: selected ? colors.primaryContainer : colors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(first ? 24 : 6),
          bottom: Radius.circular(last ? 24 : 6),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          selected: selected,
          selectedColor: foreground,
          minTileHeight: 64,
          leading: Icon(
            icons[id],
            color: selected ? foreground : colors.primary,
          ),
          title: Text(
            categories[id].tl,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: foreground),
          ),
          trailing: enableTwoViews
              ? null
              : const Icon(Icons.chevron_right_rounded),
          onTap: () {
            if (enableTwoViews) {
              setState(() => currentPage = id);
            } else {
              context.to(() {
                final detail = _SettingsDetailPage(pageIndex: id);
                return id == 2 ? ThemeReveal(child: detail) : detail;
              });
            }
          },
        ),
      ),
    );
  }
}

class _SettingsDetailPage extends StatelessWidget {
  const _SettingsDetailPage({required this.pageIndex});

  final int pageIndex;

  @override
  Widget build(BuildContext context) {
    return Material(child: _buildPage());
  }

  Widget _buildPage() {
    return switch (pageIndex) {
      0 => const ExploreSettings(),
      1 => const ReaderSettings(),
      2 => const AppearanceSettings(),
      3 => const LocalFavoritesSettings(),
      4 => const AppSettings(),
      5 => const NetworkSettings(),
      6 => const AboutSettings(),
      7 => const DebugPage(),
      _ => throw UnimplementedError(),
    };
  }
}
