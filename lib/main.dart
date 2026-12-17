import 'dart:async';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/auth_page.dart';
import 'package:venera/pages/main_page.dart';
import 'package:venera/utils/io.dart';
import 'package:window_manager/window_manager.dart';
import 'components/components.dart';
import 'components/window_frame.dart';
import 'foundation/app.dart';
import 'foundation/appdata.dart';
import 'foundation/follow_worker.dart';
import 'headless.dart';
import 'init.dart';

@pragma('vm:entry-point')
void followWorkerMain() {
  startFollowWorker();
}

void main(List<String> args) {
  if (args.contains('--headless')) {
    runHeadlessMode(args);
    return;
  }
  if (runWebViewTitleBarWidget(args)) return;
  overrideIO(() {
    runZonedGuarded(() async {
      WidgetsFlutterBinding.ensureInitialized();
      await init();
      runApp(const MyApp());
      if (App.isDesktop) {
        await windowManager.ensureInitialized();
        windowManager.waitUntilReadyToShow().then((_) async {
          await windowManager.setTitleBarStyle(
            TitleBarStyle.hidden,
            windowButtonVisibility: App.isMacOS,
          );
          if (App.isLinux) {
            await windowManager.setBackgroundColor(Colors.transparent);
          }
          await windowManager.setMinimumSize(const Size(500, 600));
          var placement = await WindowPlacement.loadFromFile();
          if (App.isLinux) {
            await windowManager.show();
            await placement.applyToWindow();
          } else {
            await placement.applyToWindow();
            await windowManager.show();
          }

          WindowPlacement.loop();
        });
      }
    }, (error, stack) {
      Log.error("Unhandled Exception", error, stack);
    });
  });
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    App.registerForceRebuild(forceRebuild);
    appdata.settings.addListener(_onThemeChanged);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WidgetsBinding.instance.addObserver(this);
    _refreshPalette();
    checkUpdates();
  }

  SystemPalette? _palette;
  int _paletteRequest = 0;
  final _themes = <(Color, Brightness, ColorScheme?), ThemeData>{};
  ({String color, String mode}) get _selection =>
      (color: appdata.settings['color'], mode: appdata.settings['theme_mode']);
  late var _themeSelection = _selection;

  void _onThemeChanged() {
    final next = _selection;
    if (next != _themeSelection) setState(() => _themeSelection = next);
  }

  Future<void> _refreshPalette() async {
    final request = ++_paletteRequest;
    final palette = await loadSystemPalette();
    if (mounted && request == _paletteRequest && palette != _palette) {
      _themes.removeWhere((key, _) => key.$3 != null);
      setState(() => _palette = palette);
    }
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool isAuthPageActive = false;

  OverlayEntry? hideContentOverlay;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPalette();
    if (!App.isMobile || !appdata.settings['authorizationRequired']) {
      return;
    }
    if (state == AppLifecycleState.inactive && hideContentOverlay == null) {
      hideContentOverlay = OverlayEntry(
        builder: (context) {
          return Positioned.fill(
            child: Container(
              width: double.infinity,
              height: double.infinity,
              color: App.rootContext.colorScheme.surface,
            ),
          );
        },
      );
      Overlay.of(App.rootContext).insert(hideContentOverlay!);
    } else if (hideContentOverlay != null &&
        state == AppLifecycleState.resumed) {
      hideContentOverlay!.remove();
      hideContentOverlay = null;
    }
    if (state == AppLifecycleState.hidden &&
        !isAuthPageActive &&
        !IO.isSelectingFiles) {
      isAuthPageActive = true;
      App.rootContext.to(
        () => AuthPage(
          onSuccessfulAuth: () {
            App.rootContext.pop();
            isAuthPageActive = false;
          },
        ),
      );
    }
    super.didChangeAppLifecycleState(state);
  }

  void forceRebuild() {
    void rebuild(Element el) {
      el.markNeedsBuild();
      el.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    setState(() {});
  }

  ThemeData _activeTheme(BuildContext context) {
    // Only generate the palette currently on screen. A system brightness
    // change invalidates this build when the reader follows the system.
    final brightness = switch (_themeSelection.mode) {
      'light' => Brightness.light,
      'dark' => Brightness.dark,
      _ => MediaQuery.platformBrightnessOf(context),
    };
    final setting = _themeSelection.color;
    final system = setting == 'system' ? _palette : null;
    final primary = themeSeeds[setting] ?? themeSeeds['purple']!;
    final scheme = brightness == Brightness.dark ? system?.dark : system?.light;
    return _themes.putIfAbsent(
      (primary, brightness, scheme),
      () => readerTheme(
        brightness: brightness,
        primary: primary,
        systemScheme: scheme,
        useCjkFallbacks: App.isLinux || App.isWindows,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (appdata.settings['authorizationRequired']) {
      home = AuthPage(
        onSuccessfulAuth: () {
          App.rootContext.toReplacement(() => const MainPage());
        },
      );
    } else {
      home = const MainPage();
    }
    return MaterialApp(
      title: App.name,
      home: home,
      debugShowCheckedModeBanner: false,
      themeAnimationStyle: AnimationStyle.noAnimation,
      theme: _activeTheme(context),
      navigatorKey: App.rootNavigatorKey,
      color: Colors.transparent,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: () {
        var lang = appdata.settings['language'];
        if (lang == 'system') {
          return null;
        }
        return switch (lang) {
          'zh-CN' => const Locale('zh', 'CN'),
          'zh-TW' => const Locale('zh', 'TW'),
          'en-US' => const Locale('en'),
          _ => null
        };
      }(),
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('zh', 'TW'),
        Locale('en'),
      ],
      builder: (context, widget) {
        ErrorWidget.builder = (details) {
          Log.error("Unhandled Exception",
              "${details.exception}\n${details.stack}");
          return Material(
            child: Center(
              child: Text(details.exception.toString()),
            ),
          );
        };
        if (widget != null) {
          /// 如果无法检测到状态栏高度设定指定高度
          /// https://github.com/flutter/flutter/issues/161086
          var isPaddingCheckError =
              MediaQuery.of(context).viewPadding.top <= 0 ||
              MediaQuery.of(context).viewPadding.top > 200;

          if (isPaddingCheckError && Platform.isAndroid) {
            widget = MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  viewPadding: const EdgeInsets.only(
                    top: 15,
                    bottom: 15,
                  ),
                  padding: const EdgeInsets.only(
                    top: 15,
                    bottom: 15,
                  ),
                ),
                child: widget);
          }

          widget = OverlayWidget(widget);
          if (App.isDesktop) {
            widget = Shortcuts(
              shortcuts: {
                LogicalKeySet(LogicalKeyboardKey.escape): VoidCallbackIntent(
                  App.pop,
                ),
              },
              child: MouseBackDetector(
                onTapDown: App.pop,
                child: WindowFrame(widget),
              ),
            );
          }
          return _SystemUiProvider(Material(
            color: App.isLinux ? Colors.transparent : null,
            child: widget,
          ));
        }
        throw ('widget is null');
      },
    );
  }
}

class _SystemUiProvider extends StatelessWidget {
  const _SystemUiProvider(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    var brightness = Theme.of(context).brightness;
    SystemUiOverlayStyle systemUiStyle;
    if (brightness == Brightness.light) {
      systemUiStyle = SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      );
    } else {
      systemUiStyle = SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiStyle,
      child: child,
    );
  }
}
