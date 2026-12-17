part of 'settings_page.dart';

class AboutSettings extends StatefulWidget {
  const AboutSettings({super.key});

  @override
  State<AboutSettings> createState() => _AboutSettingsState();
}

class _AboutSettingsState extends State<AboutSettings> {
  bool isCheckingUpdate = false;

  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("About".tl)),
        SizedBox(
          height: 112,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(136),
              ),
              clipBehavior: Clip.antiAlias,
              child: ValueListenableBuilder(
                valueListenable: launcherIcons,
                builder: (_, icon, _) => icon == null
                    ? Image.asset('assets/app_icon.png')
                    : Image.memory(icon.image, gaplessPlayback: true),
              ),
            ),
          ),
        ).paddingTop(16).toSliver(),
        Column(
          children: [
            const SizedBox(height: 8),
            Text(
              [
                App.name,
                if (App.androidEdition case 'foss' || 'fcm')
                  App.androidEdition!.toUpperCase(),
                App.version,
              ].join('  '),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text("ReVenera is a free and open-source app for comic reading.".tl),
            const SizedBox(height: 8),
          ],
        ).toSliver(),
        if (App.androidEdition != 'foss') ...[
          ListTile(
            title: Text("Check for updates".tl),
            trailing: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: isCheckingUpdate
                  ? null
                  : () {
                      setState(() {
                        isCheckingUpdate = true;
                      });
                      checkUpdateUi().then((value) {
                        if (!mounted) return;
                        setState(() {
                          isCheckingUpdate = false;
                        });
                      });
                    },
              child: isCheckingUpdate
                  ? const ExpressiveLoadingIndicator(size: 20)
                  : Text("Check".tl),
            ),
          ).toSliver(),
          _SwitchSetting(
            title: "Check for updates on startup".tl,
            settingKey: "checkUpdateOnStart",
          ).toSliver(),
        ],
        ListTile(
          title: const Text("GitHub · ReVenera"),
          trailing: const Icon(Icons.open_in_new),
          onTap: () {
            launchUrlString(App.repository);
          },
        ).toSliver(),
        ListTile(
          title: const Text("GitHub · Venera"),
          trailing: const Icon(Icons.open_in_new),
          onTap: () {
            launchUrlString("https://github.com/venera-app/venera");
          },
        ).toSliver(),
      ],
    );
  }
}

Future<bool> checkUpdate() async {
  final res = await AppDio().get(
    'https://api.github.com/repos/gwx90/ReVenera/releases/latest',
    options: Options(validateStatus: (status) => status == 200 || status == 404),
  );
  if (res.statusCode == 404) return false;
  final tag = res.data['tag_name'] as String;
  final version = tag.replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
  return compareSemVer(version, App.version);
}

Future<void> checkUpdateUi([bool showMessageIfNoUpdate = true, bool delay = false]) async {
  try {
    var value = await checkUpdate();
    if (value) {
      if (delay) {
        await Future.delayed(const Duration(seconds: 2));
      }
      showDialog(
          context: App.rootContext,
          builder: (context) {
            return ContentDialog(
              title: "New version available".tl,
              content: Text(
                      "A new version is available. Do you want to update now?"
                          .tl)
                  .paddingHorizontal(16),
              actions: [
                Button.text(
                  onPressed: () {
                    Navigator.pop(context);
                    launchUrlString(
                        "${App.repository}/releases");
                  },
                  child: Text("Update".tl),
                ),
              ],
            );
          });
    } else if (showMessageIfNoUpdate) {
      App.rootContext.showMessage(message: "No new version available".tl);
    }
  } catch (e, s) {
    Log.error("Check Update", e.toString(), s);
    if (showMessageIfNoUpdate) {
      App.rootContext.showMessage(message: 'Network error'.tl);
    }
  }
}
