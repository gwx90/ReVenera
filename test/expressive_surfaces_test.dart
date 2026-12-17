import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/js_ui.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/download.dart';
import 'package:venera/pages/downloading_page.dart';
import 'package:venera/utils/translations.dart';

class _Callback extends JSInvokable {
  int calls = 0;
  final pending = Completer<void>();

  @override
  dynamic invoke(List args, [dynamic thisVal]) {
    calls++;
    if (calls == 1) return pending.future;
    if (calls == 2) throw StateError('retry');
    return null;
  }

  @override
  void destroy() {}
}

class _Task extends Fake with ChangeNotifier implements DownloadTask {
  @override
  bool isPaused = false;
  @override
  bool get isError => false;
  @override
  int get speed => 200000;
  @override
  String? get cover => null;
  @override
  String get title => 'Moonrise Station with a long name';
  @override
  String get message => 'Downloading a long chapter from the selected source';
  @override
  double get progress => 0.75;
  @override
  void pause() {
    isPaused = true;
    notifyListeners();
  }

  @override
  void resume() {
    isPaused = false;
    notifyListeners();
  }
}

Widget _host(
  Widget child, {
  double scale = 1,
  bool reduced = false,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  theme: readerTheme(brightness: brightness, primary: Colors.teal),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      disableAnimations: reduced,
    ),
    child: Directionality(textDirection: direction, child: child!),
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('compact targets own their edges inside a tappable row', (
    tester,
  ) async {
    var outer = 0;
    var inner = 0;
    void activate() => inner++;
    await tester.pumpWidget(
      _host(
        GestureDetector(
          onTap: () => outer++,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Button.icon(
                icon: const Icon(Icons.help),
                tooltip: 'Help',
                size: 18,
                onPressed: activate,
              ),
              Button.filled(
                height: 36,
                onPressed: activate,
                child: const Text('Save'),
              ),
              OptionChip(text: 'All', isSelected: false, onTap: activate),
              TabActionButton(
                icon: const Icon(Icons.add),
                text: 'Add',
                onPressed: activate,
              ),
            ],
          ),
        ),
        reduced: true,
      ),
    );
    for (final control in [
      find.byTooltip('Help'),
      find.byType(Button),
      find.byType(OptionChip),
      find.byType(TabActionButton),
    ]) {
      final rect = tester.getRect(control);
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.width, greaterThanOrEqualTo(48));
      await tester.tapAt(rect.topCenter + const Offset(0, 1));
      await tester.pumpAndSettle();
    }
    expect(inner, 4);
    expect(outer, 0);
  });

  testWidgets('dialog scrolls only the body with layout-dependent content', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        ContentDialog(
          title: 'Pinned',
          content: LayoutBuilder(
            builder: (_, bounds) => const Column(
              children: [Text('Start'), SizedBox(height: 800), Text('End')],
            ),
          ),
          actions: [Button.text(onPressed: () {}, child: const Text('Done'))],
        ),
      ),
    );
    final title = tester.getRect(find.text('Pinned'));
    final action = tester.getRect(find.text('Done'));
    await tester.ensureVisible(find.text('End'));
    await tester.pumpAndSettle();
    expect(find.text('End').hitTestable(), findsOneWidget);
    expect(tester.getRect(find.text('Pinned')), title);
    expect(tester.getRect(find.text('Done')), action);
    expect(find.text('Done').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'JS danger action ignores repeats and recovers from both failures',
    (tester) async {
      final callback = _Callback();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          theme: ThemeData(
            colorScheme: const ColorScheme.light(
              onPrimary: Colors.white,
              onError: Colors.yellow,
            ),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(),
        ),
      );
      final dialog = JsUiApi().handleUIMessage({
        'function': 'showDialog',
        'title': 'Test',
        'content': 'Body',
        'actions': [
          {'style': 'danger', 'text': 'Remove', 'callback': callback},
        ],
      });
      await tester.pumpAndSettle();
      final control = find.byType(Button);
      await tester.tap(control);
      await tester.pumpAndSettle();
      final indicator = tester.widget<ExpressiveLoadingIndicator>(
        find.byType(ExpressiveLoadingIndicator),
      );
      expect(
        indicator.color,
        Theme.of(tester.element(control)).colorScheme.onError,
      );
      await tester.tap(control);
      expect(callback.calls, 1);
      callback.pending.completeError(StateError('failure'));
      await tester.pumpAndSettle();
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(callback.calls, 2);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(callback.calls, 3);
      expect(find.byType(ContentDialog), findsNothing);
      await dialog;
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'download cards grow and preserve pause and resume at large type',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final task = _Task();
      LocalManager().downloadingTasks.add(task);
      addTearDown(() => LocalManager().downloadingTasks.remove(task));
      await tester.pumpWidget(_host(const DownloadingPage(), scale: 2));
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .75,
      );
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pumpAndSettle();
      expect(task.isPaused, isTrue);
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pumpAndSettle();
      expect(task.isPaused, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow flyouts wrap and scroll to the last action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(300, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var cleared = false;
    await tester.pumpWidget(
      _host(
        FlyoutContent(
          title: 'Clear history',
          content: const Text('Only remove entries that have not been saved?'),
          actions: [
            Button.outlined(
              onPressed: () {},
              child: const Text('Clear unfavorited'),
            ),
            Button.filled(
              onPressed: () => cleared = true,
              child: const Text('Clear all'),
            ),
          ],
        ),
        scale: 2,
      ),
    );
    await tester.ensureVisible(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    expect(cleared, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long dialog titles and actions wrap and stay reachable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(300, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const title = 'Manage downloaded chapters';
    bool? result;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<bool>(
                context: context,
                builder: (context) => ContentDialog(
                  title: title,
                  content: const SizedBox(height: 240),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Keep everything'),
                    ),
                    Button.filled(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Confirm choice'),
                    ),
                  ],
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
        scale: 2,
        reduced: true,
        brightness: Brightness.dark,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text(title)).height, greaterThan(56));
    expect(tester.getSemantics(find.text(title)), isSemantics(isHeader: true));
    expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
    final confirm = find.text('Confirm choice');
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(confirm).dy,
      greaterThan(tester.getBottomLeft(find.text('Keep everything')).dy),
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('a titleless filter dialog supports switching tabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const ContentDialog(
          content: DefaultTabController(
            length: 2,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTabBar(
                  tabs: [
                    Tab(text: 'Sort'),
                    Tab(text: 'Filter'),
                  ],
                ),
                TabViewBody(children: [Text('Newest'), Text('Unread')]),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.text('Newest'), findsOneWidget);
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Unread'), findsOneWidget);
  });

  testWidgets(
    'reduced motion lets a loading dialog resize and close by controller',
    (tester) async {
      late LoadingDialogController dialog;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => dialog = showLoadingDialog(
                context,
                message: 'Import',
                withProgress: true,
              ),
              child: const Text('Start'),
            ),
          ),
          reduced: true,
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      dialog.setProgress(.65);
      dialog.setMessage('Reading files\nChecking existing folders');
      await tester.pumpAndSettle();
      expect(find.textContaining('Checking existing folders'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .65,
      );
      expect(
        find.descendant(
          of: find.byType(ContentDialog),
          matching: find.byType(AnimatedSize),
        ),
        findsNothing,
      );
      dialog.close();
      await tester.pumpAndSettle();
      expect(find.byType(ContentDialog), findsNothing);
    },
  );

  testWidgets(
    'a compact button preserves its anchor, busy size and tap count',
    (tester) async {
      final calls = <Offset>[];
      var presses = 0;
      Widget button(bool busy) => _host(
        Button.filled(
          isLoading: busy,
          onPressed: () => presses++,
          onPressedAt: calls.add,
          child: const Text('Import selected files'),
        ),
        reduced: true,
      );
      await tester.pumpWidget(button(false));
      final control = find.byType(Button);
      final resting = tester.getRect(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(calls, [resting.topLeft]);
      await tester.pumpWidget(button(true));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getRect(control), resting);
      expect(
        tester
            .widget<ExpressiveLoadingIndicator>(
              find.byType(ExpressiveLoadingIndicator),
            )
            .color,
        Theme.of(tester.element(control)).colorScheme.onPrimary,
      );
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(presses, 1);
      expect(calls, hasLength(1));
      await tester.pumpWidget(button(false));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(presses, 2);
    },
  );

  testWidgets(
    'chip selection is explicit and leaves wrapping neighbors in place',
    (tester) async {
      var selected = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 240,
              child: Wrap(
                spacing: 8,
                children: [
                  OptionChip(
                    text: 'All',
                    isSelected: selected,
                    onTap: () => setState(() => selected = !selected),
                  ),
                  OptionChip(text: 'Other', isSelected: false, onTap: () {}),
                  FilterChipFixedWidth(
                    label: const Text('A longer translated choice'),
                    selected: selected,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
          direction: TextDirection.rtl,
          scale: 1.8,
          reduced: true,
        ),
      );
      await tester.pumpAndSettle();
      final neighbor = tester.getRect(find.text('Other'));
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Other')), neighbor);
      expect(
        tester.getSemantics(find.text('All')),
        isSemantics(isSelected: true),
      );
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      expect(
        tester.getCenter(find.byIcon(Icons.check_rounded).first).dx,
        greaterThan(tester.getCenter(find.text('All')).dx),
      );
    },
  );

  testWidgets('source taps paint only the moving tab indicator', (
    tester,
  ) async {
    final tapped = TabController(length: 3, vsync: tester);
    final reference = TabController(length: 3, vsync: tester);
    addTearDown(tapped.dispose);
    addTearDown(reference.dispose);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            for (final controller in [tapped, reference])
              RepaintBoundary(
                child: AppTabBar(
                  controller: controller,
                  tabs: const [
                    Tab(text: 'A'),
                    Tab(text: 'B'),
                    Tab(text: 'C'),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    final bars = find.byType(AppTabBar);
    // Compare a real tap to the same controller motion without pointer ink.
    // Redirect the indicator before its first animation has finished.
    for (final index in [1, 2, 0]) {
      await tester.tap(find.byType(Tab).at(index));
      reference.animateTo(index);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tapped.indexIsChanging, isTrue);
      final frame = await tester.runAsync(
        () => captureImage(tester.element(bars.last)),
      );
      addTearDown(frame!.dispose);
      await expectLater(bars.first, matchesReferenceImage(frame));
    }
    await tester.pumpAndSettle();
    expect(tapped.index, 0);
  });

  testWidgets(
    'tab changes reveal the active tab in RTL and keep Add separate',
    (tester) async {
      final controller = TabController(
        length: 5,
        initialIndex: 4,
        vsync: tester,
      );
      addTearDown(controller.dispose);
      var added = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 280,
            child: AppTabBar(
              controller: controller,
              tabs: List.generate(5, (i) => Tab(text: 'Tab $i')),
              actionButton: TabActionButton(
                icon: const Icon(Icons.add),
                text: 'Add',
                onPressed: () => added++,
              ),
            ),
          ),
          direction: TextDirection.rtl,
          scale: 2.5,
          reduced: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tab 4').hitTestable(), findsOneWidget);
      expect(tester.getSize(find.byType(AppTabBar)).height, greaterThan(48));
      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      expect(added, 1);
      expect(controller.index, 4);
      controller.index = 0;
      await tester.pumpAndSettle();
      expect(find.text('Tab 0').hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Tab 0')),
        isSemantics(isSelected: true),
      );
    },
  );

  testWidgets(
    'a replaced tab controller owns both labels and the visible body',
    (tester) async {
      final first = TabController(length: 2, vsync: tester);
      final next = TabController(length: 3, vsync: tester);
      addTearDown(first.dispose);
      addTearDown(next.dispose);
      Widget host(TabController controller) => _host(
        Column(
          children: [
            AppTabBar(
              controller: controller,
              tabs: List.generate(
                controller.length,
                (i) => Tab(text: 'Tab $i'),
              ),
            ),
            TabViewBody(
              controller: controller,
              children: List.generate(
                controller.length,
                (i) => Text('Page $i'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(host(first));
      await tester.pumpWidget(host(next));
      next.animateTo(2);
      await tester.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
      first.index = 1;
      await tester.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Tab 2')),
        isSemantics(isSelected: true),
      );
    },
  );

  testWidgets('swiping the page restores the selected tab after remount', (
    tester,
  ) async {
    final storage = PageStorageBucket();
    Widget tabs() => _host(
      PageStorage(
        bucket: storage,
        child: const DefaultTabController(
          length: 2,
          child: Column(
            children: [
              AppTabBar(
                key: PageStorageKey('sources'),
                tabs: [
                  Tab(text: 'Local'),
                  Tab(text: 'Remote'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [Text('Downloaded'), Text('Online')],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(tabs());
    await tester.fling(find.byType(TabBarView), const Offset(-650, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Online').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(tabs());
    await tester.pumpAndSettle();
    expect(find.text('Online').hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Remote')),
      isSemantics(isSelected: true),
    );
  });

  testWidgets(
    'search keeps focus, clear, submit and programmatic edits distinct',
    (tester) async {
      final input = find.byType(TextField);
      final changes = <String>[];
      final submissions = <String>[];
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final controller = SearchBarController(
        currentText: 'Initial',
        onSearch: submissions.add,
      );
      await tester.pumpWidget(
        _host(
          CustomScrollView(
            slivers: [
              SliverSearchBar(
                controller: controller,
                onChanged: changes.add,
                focusNode: focus,
                action: const Icon(Icons.tune),
              ),
            ],
          ),
          scale: 2.5,
          brightness: Brightness.dark,
        ),
      );
      expect(controller.text, 'Initial');
      focus.requestFocus();
      await tester.pump();
      controller.text = 'Suggested';
      await tester.pump();
      expect(changes, isEmpty);
      expect(
        tester.widget<TextField>(input).controller!.selection.extentOffset,
        9,
      );
      await tester.tap(find.byTooltip('Clear'.tl));
      await tester.pumpAndSettle();
      expect(changes, ['']);
      expect(focus.hasFocus, isTrue);
      await tester.enterText(input, 'Query');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(changes, ['', 'Query']);
      expect(submissions, ['Query']);
      expect(find.byIcon(Icons.tune), findsOneWidget);

      await tester.pumpWidget(_host(AppSearchBar(controller: controller)));
      controller.setText('Standalone');
      await tester.pump();
      expect(find.text('Standalone'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.setText('Detached');
    },
  );

  testWidgets('action trigger dismisses cleanly and mixed icons align', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(
        MenuButton(
          entries: [
            MenuEntry(text: 'Details', icon: Icons.info, onClick: () {}),
            MenuEntry(text: 'Edit', onClick: () => calls++),
          ],
        ),
        reduced: true,
      ),
    );
    final trigger = find.byType(MenuButton);
    final target = tester.getRect(trigger);
    expect(target.size, const Size.square(48));
    await tester.tapAt(target.topCenter + const Offset(0, 1));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Details')).dx,
      tester.getTopLeft(find.text('Edit')).dx,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('reduced motion skips menu and tab animations, taps pulse once', (
    tester,
  ) async {
    final pulses = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') pulses.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final initial = appdata.settings['hapticFeedback'];
    addTearDown(() => appdata.settings['hapticFeedback'] = initial);
    appdata.settings['hapticFeedback'] = true;
    final controller = TabController(length: 2, vsync: tester);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            AppTabBar(
              controller: controller,
              tabs: const [
                Tab(text: 'One'),
                Tab(text: 'Two'),
              ],
            ),
            Button.normal(onPressed: () {}, child: const Text('Run')),
            Button.icon(icon: const Icon(Icons.help), onPressed: () {}),
            OptionChip(text: 'Chip', isSelected: false, onTap: () {}),
            Select(current: 'A', values: const ['A', 'B'], onTap: (_) {}),
          ],
        ),
        reduced: true,
      ),
    );
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(controller.animation!.value, 1);
    await tester.tap(find.byIcon(Icons.help));
    await tester.pump();
    for (final label in ['Run', 'Chip', 'A', 'B']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).duration,
      Duration.zero,
    );
    const tap = 'HapticFeedbackType.lightImpact';
    const selection = 'HapticFeedbackType.selectionClick';
    expect(pulses, [selection, tap, tap, selection, tap, selection]);
  });
}
