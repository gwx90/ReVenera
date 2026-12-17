import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/catalog.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/pages/webview.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

extension on BuiltInCatalog {
  String get title => switch (this) {
    BuiltInCatalog.original => 'Venera Original'.tl,
    BuiltInCatalog.community => 'Community'.tl,
  };
}

Future<String> _getText(String url) async {
  final result = await AppDio().get<String>(
    url,
    options: Options(
      responseType: ResponseType.plain,
      headers: {'cache-time': 'no'},
    ),
  );
  if (result.statusCode != 200 || result.data == null) {
    throw const FormatException('Empty response');
  }
  return result.data!;
}

Future<String> _downloadScript(String url) async {
  sourceFileName(url);
  try {
    return await _getText(url);
  } on DioException {
    final mirror = officialScriptMirror(url);
    if (mirror == null) rethrow;
    return _getText(mirror);
  }
}

class ComicSourcePage extends StatelessWidget {
  const ComicSourcePage({super.key});

  static Future<void> update(
    ComicSource source, {
    SourceEntry? entry,
    bool showLoading = true,
  }) async {
    final controller = showLoading
        ? showLoadingDialog(App.rootContext, barrierDismissible: false)
        : null;
    try {
      final js = await _downloadScript(entry?.url ?? source.url);
      if (controller?.closed == true) return;
      controller?.close();
      await ComicSourceManager().replace(source, js, entry);
      if (showLoading) App.forceRebuild();
    } catch (e) {
      if (!showLoading) rethrow;
      if (controller?.closed == true && e is DioException) return;
      App.rootContext.showMessage(message: e.toString());
    } finally {
      controller?.close();
    }
  }

  static Future<int> checkComicSourceUpdate() async {
    if (ComicSource.isEmpty) return 0;
    try {
      final url = appdata.settings.activeCatalog;
      final entries = await loadSourceCatalog(url, _getText);
      if (url != appdata.settings.activeCatalog) return -1;
      final manager = ComicSourceManager();
      manager.updateAvailableUpdates(entries);
      return manager.availableUpdates.length;
    } catch (e) {
      Log.error('Check comic sources', e.toString());
      return -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: const _Body());
  }
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  var url = "";
  bool choosingFile = false;

  void updateUI() {
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    ComicSourceManager().changes.addListener(updateUI);
  }

  @override
  void dispose() {
    super.dispose();
    ComicSourceManager().changes.removeListener(updateUI);
  }

  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text('Comic Source'.tl), style: AppbarStyle.shadow),
        buildCard(context),
        if (!ComicSource.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: _CheckUpdatesButton(),
              ),
            ),
          ),
        for (var source in ComicSource.all())
          _SliverComicSource(
            key: ValueKey(source.key),
            source: source,
            edit: edit,
            update: update,
            delete: delete,
          ),
        SliverPadding(padding: EdgeInsets.only(bottom: context.padding.bottom)),
      ],
    );
  }

  void delete(ComicSource source) {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete comic source '@n' ?".tlParams({"n": source.name}),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        var file = File(source.filePath);
        file.delete();
        ComicSourceManager().remove(source.key);
        _validatePages();
        App.forceRebuild();
      },
    );
  }

  void edit(ComicSource source) async {
    if (App.isDesktop) {
      try {
        await Process.run("code", [source.filePath], runInShell: true);
        await showDialog(
          context: App.rootContext,
          builder: (context) => AlertDialog(
            title: const Text("Reload Configs"),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("cancel"),
              ),
              TextButton(
                onPressed: () async {
                  await ComicSourceManager().reload();
                  App.forceRebuild();
                },
                child: const Text("continue"),
              ),
            ],
          ),
        );
        return;
      } catch (e) {
        //
      }
    }
    context.to(
      () => _EditFilePage(source.filePath, () async {
        await ComicSourceManager().reload();
        setState(() {});
      }),
    );
  }

  Future<void> update(ComicSource source) async {
    final entry = ComicSourceManager().availableUpdates[source.key];
    if (entry != null && entry.url != source.url) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Update'.tl),
          content: Text(
            '${entry.name}  ${source.version} → ${entry.version}\n\n${entry.url}',
          ),
          actions: [
            TextButton(
              onPressed: () => context.pop(false),
              child: Text('Cancel'.tl),
            ),
            FilledButton(
              onPressed: () => context.pop(true),
              child: Text('Update'.tl),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await ComicSourcePage.update(source, entry: entry);
  }

  void openCatalog(String address) {
    showPopUpWidget(
      context,
      ComicSourceList(
        initialCatalog: address,
        onAdd: (entry) => handleAddSource(entry.url, entry: entry),
        onUpdate: update,
      ),
    );
  }

  Widget catalogRow(BuiltInCatalog? catalog, String address, bool selected) {
    final colors = context.colorScheme;
    final ink = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: PressFeedback(
        child: Material(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            selected: selected,
            selectedColor: ink,
            textColor: ink,
            leading: Icon(switch (catalog) {
              BuiltInCatalog.original => Icons.library_books_rounded,
              BuiltInCatalog.community => Icons.groups_rounded,
              null => Icons.link_rounded,
            }, color: selected ? ink : colors.primary),
            title: Text(catalog?.title ?? 'Custom catalog'.tl),
            subtitle: Text(
              catalog?.owner ?? (Uri.tryParse(address)?.host ?? ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.chevron_right_rounded,
              color: selected ? ink : colors.onSurfaceVariant,
            ),
            onTap: () => openCatalog(address),
          ),
        ),
      ),
    );
  }

  Widget buildCard(BuildContext context) {
    final colors = context.colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Comic Source list'.tl,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Help'.tl,
                      icon: const Icon(Icons.help_outline_rounded),
                      onPressed: help,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ListenableBuilder(
                  listenable: appdata.settings,
                  builder: (context, _) {
                    final selected = BuiltInCatalog.forUrl(
                      appdata.settings.activeCatalog,
                    );
                    final custom = appdata.settings.customCatalog;
                    return Column(
                      children: [
                        for (final catalog in BuiltInCatalog.values)
                          catalogRow(catalog, catalog.url, catalog == selected),
                        if (custom != null)
                          catalogRow(null, custom, selected == null),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Add comic source'.tl,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    PressFeedback(
                      scale: .94,
                      child: FilledButton.tonalIcon(
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          child: choosingFile
                              ? const ExpressiveLoadingIndicator(size: 18)
                              : const Icon(Icons.file_open_outlined),
                        ),
                        label: Text('Use a config file'.tl),
                        onPressed: choosingFile ? null : _selectFile,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    hintText: 'https://…/source.js',
                    prefixIcon: const Icon(Icons.link_rounded),
                    suffixIcon: PressFeedback(
                      scale: .88,
                      child: IconButton(
                        tooltip: 'Add'.tl,
                        onPressed: () => handleAddSource(url),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ),
                  ),
                  onChanged: (value) => url = value,
                  onSubmitted: handleAddSource,
                ),
                const SizedBox(height: 10),
                Text(
                  'Only install scripts from sources you trust.'.tl,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectFile() async {
    if (choosingFile) return;
    setState(() => choosingFile = true);
    try {
      final file = await selectFile(ext: ["js"]);
      if (file == null || !mounted) return;
      var fileName = file.name;
      var bytes = await file.readAsBytes();
      var content = utf8.decode(bytes);
      if (mounted) await addSource(content, fileName);
    } catch (e, s) {
      App.rootContext.showMessage(message: e.toString());
      Log.error("Add comic source", "$e\n$s");
    } finally {
      if (mounted) setState(() => choosingFile = false);
    }
  }

  void help() {
    launchUrlString("${App.repository}/blob/master/doc/comic_source.md");
  }

  Future<void> handleAddSource(String url, {SourceEntry? entry}) async {
    url = url.trim();
    if (url.isEmpty) return;
    final controller = showLoadingDialog(
      App.rootContext,
      barrierDismissible: false,
    );
    try {
      final fileName = sourceFileName(url);
      final js = await _downloadScript(url);
      if (controller.closed || !mounted) return;
      controller.close();
      await addSource(js, fileName, entry: entry);
    } catch (e, s) {
      if (controller.closed && e is DioException) return;
      App.rootContext.showMessage(message: e.toString());
      Log.error('Add comic source', '$e\n$s');
    } finally {
      controller.close();
    }
  }

  Future<void> addSource(
    String js,
    String fileName, {
    SourceEntry? entry,
  }) async {
    final source = await ComicSourceParser().createAndParse(
      js,
      fileName,
      entry: entry,
    );
    ComicSourceManager().add(source);
    _addAllPagesWithComicSource(source);
    App.forceRebuild();
  }
}

class ComicSourceList extends StatefulWidget {
  const ComicSourceList({
    super.key,
    required this.onAdd,
    required this.onUpdate,
    this.initialCatalog,
    this.fetch = _getText,
  });

  final String? initialCatalog;
  final Future<String> Function(String url) fetch;

  final Future<void> Function(ComicSource) onUpdate;

  final Future<void> Function(SourceEntry) onAdd;

  @override
  State<ComicSourceList> createState() => _ComicSourceListState();
}

class _ComicSourceListState extends State<ComicSourceList> {
  late final controller = TextEditingController(
    text: widget.initialCatalog ?? appdata.settings.activeCatalog,
  );
  final search = TextEditingController();
  List<SourceEntry>? entries;
  String? error;
  int request = 0;

  Future<void> showBundled(BuiltInCatalog catalog, int id) async {
    try {
      final json = await rootBundle.loadString(catalog.asset);
      if (!mounted || id != request || entries != null) return;
      final list = parseSourceCatalog(catalog.url, json);
      setState(() => entries = list);
    } catch (e) {
      Log.error('Bundled catalog', e.toString());
    }
  }

  Future<void> load([String? preset]) async {
    if (preset != null) controller.text = preset;
    final address = controller.text.trim();
    final id = ++request;
    setState(() {
      entries = null;
      error = null;
    });
    final catalog = BuiltInCatalog.forUrl(address);
    if (catalog != null) unawaited(showBundled(catalog, id));
    try {
      final items = await loadSourceCatalog(address, widget.fetch);
      if (!mounted || id != request) return;
      if (address != appdata.settings.activeCatalog) {
        appdata.settings.selectCatalog(address);
        appdata.saveData();
      }
      ComicSourceManager().updateAvailableUpdates(items);
      setState(() => entries = items);
    } catch (e) {
      if (!mounted || id != request) return;
      setState(() {
        error = e is FormatException
            ? 'Invalid source list'.tl
            : 'Network error'.tl;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final updates = ComicSourceManager().availableUpdates;
    final query = search.text.trim().toLowerCase();
    final items = entries
        ?.where(
          (e) => '${e.name} ${e.key} ${e.description ?? ''}'
              .toLowerCase()
              .contains(query),
        )
        .toList();
    final current = controller.text.trim();
    return PopUpWidgetScaffold(
      title: 'Comic Source list'.tl,
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: 1 + (items == null || items.isEmpty ? 1 : items.length),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final catalog in BuiltInCatalog.values)
                      ChoiceChip(
                        label: Text(catalog.title),
                        selected: BuiltInCatalog.forUrl(current) == catalog,
                        onSelected: (_) => load(catalog.url),
                      ),
                    IconButton(
                      tooltip: 'Help'.tl,
                      onPressed: () => launchUrlString(
                        '${App.repository}/blob/master/doc/comic_source.md',
                      ),
                      icon: const Icon(Icons.help_outline_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Repo URL'.tl,
                    hintText: 'https://…/index.json',
                    suffixIcon: ExpressiveRefreshButton(onPressed: load),
                  ),
                  onChanged: (_) => setState(() {
                    request++;
                    entries = [];
                    error = null;
                  }),
                  onSubmitted: (_) => load(),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  child: Text(
                    'Only install scripts from sources you trust.'.tl,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
                TextField(
                  controller: search,
                  decoration: InputDecoration(
                    hintText: 'Search'.tl,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixText: items == null ? null : '${items.length}',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                if (error != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          entries == null
                              ? error!
                              : 'Showing the bundled catalog. Connect to install sources.'
                                    .tl,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(onPressed: load, child: Text('Retry'.tl)),
                    ],
                  ),
              ],
            );
          }
          if (items == null) {
            if (error != null) return const SizedBox.shrink();
            return const Center(child: ExpressiveLoadingIndicator());
          }
          if (items.isEmpty) {
            if (current != appdata.settings.activeCatalog && entries!.isEmpty) {
              return Center(
                child: FilledButton(onPressed: load, child: Text('Refresh'.tl)),
              );
            }
            return Center(child: Text('No search results found'.tl));
          }
          final item = items[index - 1];
          final installed = ComicSource.find(item.key);
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              child: ListTile(
                title: Text(
                  item.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  [
                    item.version,
                    if (item.description != null) item.description!,
                  ].join('\n'),
                ),
                trailing:
                    installed != null && updates[item.key]?.url != item.url
                    ? Icon(Icons.check_circle_rounded, color: colors.primary)
                    : PressFeedback(
                        scale: .94,
                        child: FilledButton.tonal(
                          onPressed: () async {
                            if (installed == null) {
                              await widget.onAdd(item);
                            } else {
                              await widget.onUpdate(installed);
                            }
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            installed == null ? 'Add'.tl : 'Update'.tl,
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

void _validatePages() {
  List explorePages = appdata.settings['explore_pages'];
  List categoryPages = appdata.settings['categories'];
  List networkFavorites = appdata.settings['favorites'];

  var totalExplorePages = ComicSource.all()
      .map((e) => e.explorePages.map((e) => e.title))
      .expand((element) => element)
      .toList();
  var totalCategoryPages = ComicSource.all()
      .map((e) => e.categoryData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();
  var totalNetworkFavorites = ComicSource.all()
      .map((e) => e.favoriteData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();

  for (var page in List.from(explorePages)) {
    if (!totalExplorePages.contains(page)) {
      explorePages.remove(page);
    }
  }
  for (var page in List.from(categoryPages)) {
    if (!totalCategoryPages.contains(page)) {
      categoryPages.remove(page);
    }
  }
  for (var page in List.from(networkFavorites)) {
    if (!totalNetworkFavorites.contains(page)) {
      networkFavorites.remove(page);
    }
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();

  appdata.saveData();
}

void _addAllPagesWithComicSource(ComicSource source) {
  var explorePages = appdata.settings['explore_pages'];
  var categoryPages = appdata.settings['categories'];
  var networkFavorites = appdata.settings['favorites'];
  var searchPages = appdata.settings['searchSources'];

  if (source.explorePages.isNotEmpty) {
    for (var page in source.explorePages) {
      if (!explorePages.contains(page.title)) {
        explorePages.add(page.title);
      }
    }
  }
  if (source.categoryData != null &&
      !categoryPages.contains(source.categoryData!.key)) {
    categoryPages.add(source.categoryData!.key);
  }
  if (source.favoriteData != null &&
      !networkFavorites.contains(source.favoriteData!.key)) {
    networkFavorites.add(source.favoriteData!.key);
  }
  if (source.searchPageData != null && !searchPages.contains(source.key)) {
    searchPages.add(source.key);
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();
  appdata.settings['searchSources'] = searchPages.toSet().toList();

  appdata.saveData();
}

class _EditFilePage extends StatefulWidget {
  const _EditFilePage(this.path, this.onExit);

  final String path;

  final void Function() onExit;

  @override
  State<_EditFilePage> createState() => __EditFilePageState();
}

class __EditFilePageState extends State<_EditFilePage> {
  var current = '';

  @override
  void initState() {
    super.initState();
    current = File(widget.path).readAsStringSync();
  }

  @override
  void dispose() {
    File(widget.path).writeAsStringSync(current);
    widget.onExit();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Edit".tl)),
      body: Column(
        children: [
          Container(height: 0.6, color: context.colorScheme.outlineVariant),
          Expanded(
            child: CodeEditor(
              initialValue: current,
              onChanged: (value) => current = value,
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckUpdatesButton extends StatefulWidget {
  const _CheckUpdatesButton();

  @override
  State<_CheckUpdatesButton> createState() => _CheckUpdatesButtonState();
}

class _CheckUpdatesButtonState extends State<_CheckUpdatesButton> {
  bool isLoading = false;

  void check() async {
    setState(() {
      isLoading = true;
    });
    final count = await ComicSourcePage.checkComicSourceUpdate();
    if (!mounted) return;
    if (count == -1) {
      context.showMessage(message: "Network error".tl);
    } else if (count == 0) {
      context.showMessage(message: "No updates".tl);
    } else {
      showUpdateDialog();
    }
    setState(() {
      isLoading = false;
    });
  }

  void showUpdateDialog() async {
    final updates = ComicSourceManager().availableUpdates;
    final text = updates.values
        .map((entry) {
          final previous = ComicSource.find(entry.key)!;
          final origin = entry.url == previous.url ? '' : '\n${entry.url}';
          return '${previous.name}  ${previous.version} → ${entry.version}$origin';
        })
        .join('\n\n');
    bool doUpdate = false;
    await showDialog(
      context: App.rootContext,
      builder: (context) {
        return ContentDialog(
          title: "Updates".tl,
          content: Text(text).paddingHorizontal(16),
          actions: [
            FilledButton(
              onPressed: () {
                doUpdate = true;
                context.pop();
              },
              child: Text("Update".tl),
            ),
          ],
        );
      },
    );
    if (doUpdate && mounted) {
      var loadingController = showLoadingDialog(
        context,
        message: "Updating".tl,
        withProgress: true,
      );
      var current = 0;
      final failures = <String>[];
      for (final entry in updates.values) {
        if (loadingController.closed) break;
        final source = ComicSource.find(entry.key);
        if (source == null) continue;
        try {
          await ComicSourcePage.update(
            source,
            entry: entry,
            showLoading: false,
          );
        } catch (e) {
          failures.add('${source.name} · $e');
        }
        loadingController.setProgress(++current / updates.length);
      }
      loadingController.close();
      App.forceRebuild();
      if (failures.isNotEmpty && mounted) {
        showDialogMessage(context, 'Error'.tl, failures.join('\n'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PressFeedback(
      scale: .94,
      child: FilledButton.tonalIcon(
        icon: isLoading
            ? const ExpressiveLoadingIndicator(size: 18)
            : const Icon(Icons.update),
        label: Text("Check updates".tl),
        onPressed: isLoading ? null : check,
      ),
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click";

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    var result = func([]);
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } finally {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: isLoading ? null : onClick,
        child: isLoading
            ? const ExpressiveLoadingIndicator(size: 20)
            : Text(buttonText.ts(widget.sourceKey)),
      ),
    );
  }
}

class _SliverComicSource extends StatefulWidget {
  const _SliverComicSource({
    super.key,
    required this.source,
    required this.edit,
    required this.update,
    required this.delete,
  });

  final ComicSource source;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  @override
  State<_SliverComicSource> createState() => _SliverComicSourceState();
}

class _SliverComicSourceState extends State<_SliverComicSource> {
  ComicSource get source => widget.source;

  @override
  Widget build(BuildContext context) {
    final update = ComicSourceManager().availableUpdates[source.key];
    final colors = context.colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                title: Text(
                  source.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  update == null
                      ? source.version
                      : '${source.version} → ${update.version}',
                  style: TextStyle(
                    color: update == null
                        ? colors.onSurfaceVariant
                        : colors.primary,
                  ),
                ),
                trailing: _actions(update != null),
              ),
              ...buildSourceSettings(),
              ..._buildAccount(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actions(bool hasUpdate) {
    final updateButton = IconButton.filledTonal(
      tooltip: 'Update'.tl,
      onPressed: () => widget.update(source),
      icon: Icon(hasUpdate ? Icons.downloading_rounded : Icons.update_rounded),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact)
              IconButton(
                tooltip: 'Edit'.tl,
                onPressed: () => widget.edit(source),
                icon: const Icon(Icons.edit_note_rounded),
              ),
            if (!compact || hasUpdate) updateButton,
            if (compact)
              PopupMenuButton<VoidCallback>(
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (!hasUpdate)
                    PopupMenuItem(
                      value: () => widget.update(source),
                      child: Text('Update'.tl),
                    ),
                  PopupMenuItem(
                    value: () => widget.edit(source),
                    child: Text('Edit'.tl),
                  ),
                  PopupMenuItem(
                    value: () => widget.delete(source),
                    child: Text('Delete'.tl),
                  ),
                ],
              )
            else
              IconButton(
                tooltip: 'Delete'.tl,
                onPressed: () => widget.delete(source),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
          ],
        );
      },
    );
  }

  Iterable<Widget> buildSourceSettings() sync* {
    // Try to get dynamic settings first (for getters), fall back to cached settings
    var settingsMap = source.getSettingsDynamic() ?? source.settings;

    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }
    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        if (type == "select") {
          var current = source.data['settings'][key];
          if (current == null) {
            var d = item.value['default'];
            for (var option in item.value['options']) {
              if (option['value'] == d) {
                current = option['text'] ?? option['value'];
                break;
              }
            }
          } else {
            current =
                item.value['options'].firstWhere(
                  (e) => e['value'] == current,
                )['text'] ??
                current;
          }
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Select(
              current: (current as String).ts(source.key),
              values: (item.value['options'] as List)
                  .map<String>(
                    (e) => ((e['text'] ?? e['value']) as String).ts(source.key),
                  )
                  .toList(),
              onTap: (i) {
                source.data['settings'][key] =
                    item.value['options'][i]['value'];
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "switch") {
          var current = source.data['settings'][key] ?? item.value['default'];
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Switch(
              value: current,
              onChanged: (v) {
                AppHaptics.select();
                source.data['settings'][key] = v;
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "input") {
          var current =
              source.data['settings'][key] ?? item.value['default'] ?? '';
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            subtitle: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () {
                showInputDialog(
                  context: context,
                  title: (item.value['title'] as String).ts(source.key),
                  initialValue: current,
                  inputValidator: item.value['validator'] == null
                      ? null
                      : RegExp(item.value['validator']),
                  onConfirm: (value) {
                    source.data['settings'][key] = value;
                    source.saveData();
                    setState(() {});
                    return null;
                  },
                );
              },
            ),
          );
        } else if (type == "callback") {
          yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield ListTile(
        title: Text("Log in".tl),
        trailing: const Icon(Icons.arrow_right),
        onTap: () async {
          await context.to(
            () => _LoginPage(config: source.account!, source: source),
          );
          source.saveData();
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield ListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield ListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            var res = await source.account!.login!(account[0], account[1]);
            if (res.error) {
              context.showMessage(message: res.errorMessage!);
            } else {
              context.showMessage(message: "Success".tl);
            }
            setState(() {
              _reLogin[source.key] = false;
            });
          },
          trailing: loading
              ? const ExpressiveLoadingIndicator(size: 24)
              : const Icon(Icons.refresh_rounded),
        );
      }
      yield ListTile(
        title: Text("Log out".tl),
        onTap: () {
          source.data["account"] = null;
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: const Icon(Icons.logout),
      );
    }
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({required this.config, required this.source});

  final AccountConfig config;

  final ComicSource source;

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  String username = "";
  String password = "";
  bool loading = false;

  final Map<String, String> _cookies = {};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const Appbar(title: Text('')),
      body: Center(
        child: Container(
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 400),
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Login".tl, style: const TextStyle(fontSize: 24)),
                const SizedBox(height: 32),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Username".tl,
                      border: const OutlineInputBorder(),
                    ),
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      username = s;
                    },
                    autofillHints: const [AutofillHints.username],
                  ).paddingBottom(16),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Password".tl,
                      border: const OutlineInputBorder(),
                    ),
                    obscureText: true,
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      password = s;
                    },
                    onSubmitted: (s) => login(),
                    autofillHints: const [AutofillHints.password],
                  ).paddingBottom(16),
                for (var field in widget.config.cookieFields ?? <String>[])
                  TextField(
                    decoration: InputDecoration(
                      labelText: field,
                      border: const OutlineInputBorder(),
                    ),
                    obscureText: true,
                    enabled: widget.config.validateCookies != null,
                    onChanged: (s) {
                      _cookies[field] = s;
                    },
                  ).paddingBottom(16),
                if (widget.config.login == null &&
                    widget.config.cookieFields == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline),
                      const SizedBox(width: 8),
                      Text("Login with password is disabled".tl),
                    ],
                  )
                else
                  FilledButton(
                    onPressed: loading ? null : login,
                    child: loading
                        ? const ExpressiveLoadingIndicator(size: 20)
                        : Text("Continue".tl),
                  ),
                const SizedBox(height: 24),
                if (widget.config.loginWebsite != null)
                  TextButton(
                    onPressed: () {
                      if (App.isLinux) {
                        loginWithWebview2();
                      } else {
                        loginWithWebview();
                      }
                    },
                    child: Text("Login with webview".tl),
                  ),
                const SizedBox(height: 8),
                if (widget.config.registerWebsite != null)
                  TextButton(
                    onPressed: () =>
                        launchUrlString(widget.config.registerWebsite!),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.link),
                        const SizedBox(width: 8),
                        Text("Create Account".tl),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void login() {
    if (widget.config.login != null) {
      if (username.isEmpty || password.isEmpty) {
        showToast(
          message: "Cannot be empty".tl,
          icon: const Icon(Icons.error_outline),
          context: context,
        );
        return;
      }
      setState(() {
        loading = true;
      });
      widget.config.login!(username, password).then((value) {
        if (value.error) {
          context.showMessage(message: value.errorMessage!);
          setState(() {
            loading = false;
          });
        } else {
          if (mounted) {
            context.pop();
          }
        }
      });
    } else if (widget.config.validateCookies != null) {
      setState(() {
        loading = true;
      });
      var cookies = widget.config.cookieFields!
          .map((e) => _cookies[e] ?? '')
          .toList();
      widget.config.validateCookies!(cookies).then((value) {
        if (value) {
          widget.source.data['account'] = 'ok';
          widget.source.saveData();
          context.pop();
        } else {
          context.showMessage(message: "Invalid cookies".tl);
          setState(() {
            loading = false;
          });
        }
      });
    }
  }

  void loginWithWebview() async {
    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void validate(InAppWebViewController c) async {
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookies = (await c.getCookies(url)) ?? [];
        var localStorageItems = await c.webStorage.localStorage.getItems();
        var mappedLocalStorage = <String, dynamic>{};
        for (var item in localStorageItems) {
          if (item.key != null) {
            mappedLocalStorage[item.key!] = item.value;
          }
        }
        widget.source.data['_localStorage'] = mappedLocalStorage;
        await widget.source.saveData();
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        App.mainNavigatorKey?.currentContext?.pop();
      }
    }

    await context.to(
      () => AppWebview(
        initialUrl: widget.config.loginWebsite!,
        onNavigation: (u, c) {
          url = u;
          validate(c);
          return false;
        },
        onTitleChange: (t, c) {
          title = t;
          validate(c);
        },
      ),
    );
    if (success) {
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }
  }

  // for linux
  void loginWithWebview2() async {
    if (!await DesktopWebview.isAvailable()) {
      context.showMessage(message: "Webview is not available".tl);
    }

    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void onClose() {
      if (success) {
        widget.source.data['account'] = 'ok';
        widget.source.saveData();
        context.pop();
      }
    }

    void validate(DesktopWebview webview) async {
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookiesMap = await webview.getCookies(url);
        var cookies = <io.Cookie>[];
        cookiesMap.forEach((key, value) {
          cookies.add(io.Cookie(key, value));
        });
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        var localStorageJson = await webview.evaluateJavascript(
          "JSON.stringify(window.localStorage);",
        );
        var localStorage = <String, dynamic>{};
        try {
          var decoded = jsonDecode(localStorageJson ?? '');
          if (decoded is Map<String, dynamic>) {
            localStorage = decoded;
          }
        } catch (e) {
          Log.error("ComicSourcePage", "Failed to parse localStorage JSON\n$e");
        }
        widget.source.data['_localStorage'] = localStorage;
        await widget.source.saveData();
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        webview.close();
        onClose();
      }
    }

    var webview = DesktopWebview(
      initialUrl: widget.config.loginWebsite!,
      onTitleChange: (t, webview) {
        title = t;
        validate(webview);
      },
      onNavigation: (u, webview) {
        url = u;
        validate(webview);
      },
      onClose: onClose,
    );

    webview.open();
  }
}
