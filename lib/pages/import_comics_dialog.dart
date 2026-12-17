import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/translations.dart';

void showImportComicsDialog() {
  final context = App.rootContext;
  showGeneralDialog<void>(
    barrierDismissible: false,
    context: context,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300),
    pageBuilder: (_, _, _) => const SafeArea(child: _ImportComicsWidget()),
    transitionBuilder: (context, animation, _, child) =>
        expressiveEntrance(context, animation, child),
  );
}

class _ImportComicsWidget extends StatefulWidget {
  const _ImportComicsWidget();

  @override
  State<_ImportComicsWidget> createState() => _ImportComicsWidgetState();
}

class _ImportComicsWidgetState extends State<_ImportComicsWidget> {
  int type = 0;

  bool loading = false;

  var key = GlobalKey();

  var height = 200.0;

  var folders = LocalFavoritesManager().folderNames;

  String? selectedFolder;

  bool copyToLocalFolder = true;

  @override
  void dispose() {
    loading = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String info = [
      "Select a directory which contains the comic files.".tl,
      "Select a directory which contains the comic directories.".tl,
      "Select an archive file (cbz, zip, 7z, cb7)".tl,
      "Select a directory which contains multiple archive files.".tl,
      "Select an EhViewer database and a download folder.".tl,
      "Scan the current local path and restore the local database.".tl,
    ][type];
    List<String> importMethods = [
      "Single Comic".tl,
      "Multiple Comics".tl,
      "An archive file".tl,
      "Multiple archive files".tl,
      "EhViewer downloads".tl,
      "Restore local downloads".tl,
    ];
    final colors = context.colorScheme;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return ContentDialog(
      dismissible: !loading,
      title: "Import Comics".tl,
      content: loading
          ? SizedBox(
              width: 600,
              height: height,
              child: const Center(child: ExpressiveLoadingIndicator()),
            )
          : RadioGroup<int>(
              groupValue: type,
              onChanged: (value) {
                if (value == null || value == type) return;
                AppHaptics.select();
                setState(() {
                  type = value;
                  if (type == 5) {
                    selectedFolder = null;
                  }
                });
              },
              child: Column(
                key: key,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(width: 600),
                  for (final (i, label) in importMethods.indexed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
                      child: Material(
                        animationDuration: motion,
                        clipBehavior: Clip.antiAlias,
                        color: i == type
                            ? colors.secondaryContainer
                            : colors.surfaceContainer,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(i == type || i == 0 ? 20 : 5),
                          bottom: Radius.circular(
                            i == type || i == importMethods.length - 1 ? 20 : 5,
                          ),
                        ),
                        child: RadioListTile<int>(
                          title: Text(label),
                          value: i,
                          selected: type == i,
                          activeColor: colors.onSecondaryContainer,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                        ),
                      ),
                    ),
                  if (type != 4 && type != 5 && folders.isNotEmpty)
                    ListTile(
                      title: Text("Add to favorites".tl),
                      trailing: Select(
                        current: selectedFolder,
                        values: folders,
                        minWidth: 112,
                        onTap: (v) {
                          setState(() {
                            selectedFolder = folders[v];
                          });
                        },
                      ),
                    ).paddingHorizontal(8),
                  if (!App.isIOS &&
                      !App.isMacOS &&
                      type != 2 &&
                      type != 3 &&
                      type != 5)
                    CheckboxListTile(
                      enabled: true,
                      title: Text("Copy to app local path".tl),
                      value: copyToLocalFolder,
                      onChanged: (v) {
                        AppHaptics.select();
                        setState(() {
                          copyToLocalFolder = !copyToLocalFolder;
                        });
                      },
                    ).paddingHorizontal(8),
                  const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: motion,
                    child: Text(info, key: ValueKey(type)),
                  ).paddingHorizontal(24),
                ],
              ),
            ),
      actions: [
        Button.text(
          child: Row(
            children: [
              Icon(
                Icons.help_outline,
                size: 18,
                color: context.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text("help".tl),
            ],
          ),
          onPressed: () {
            launchUrlString(
              "${App.repository}/blob/master/doc/import_comic.md",
            );
          },
        ).fixWidth(90).paddingRight(8),
        Button.filled(
          isLoading: loading,
          onPressed: selectAndImport,
          child: Text("Select".tl),
        ),
      ],
    );
  }

  void selectAndImport() async {
    height = key.currentContext!.size!.height;

    setState(() {
      loading = true;
    });
    var importer = ImportComic(
      selectedFolder: selectedFolder,
      copyToLocal: copyToLocalFolder,
    );
    var result = switch (type) {
      0 => await importer.directory(true),
      1 => await importer.directory(false),
      2 => await importer.cbz(),
      3 => await importer.multipleCbz(),
      4 => await importer.ehViewer(),
      5 => await importer.localDownloads(),
      int() => true,
    };
    if (!mounted) return;
    if (result) {
      context.pop();
    } else {
      setState(() {
        loading = false;
      });
    }
  }
}
