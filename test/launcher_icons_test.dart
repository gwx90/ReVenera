import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/launcher_icons.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('venera/method_channel');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lX0AAAAASUVORK5CYII=',
  );
  late String selected;
  late bool withDragon;
  late bool unlocked;
  late int unlocks;
  late List<String> writes;
  late bool reject;

  setUpAll(AppTranslation.init);
  setUp(() {
    selected = 'write';
    withDragon = true;
    unlocked = true;
    unlocks = 0;
    reject = false;
    writes = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getLauncherIcons':
        case 'unlockDragonIcon':
          if (call.method == 'unlockDragonIcon') {
            unlocks++;
            if (!withDragon) throw PlatformException(code: 'launcher_icon');
            unlocked = true;
          }
          return {
            'hasDragon': withDragon,
            'selected': selected,
            'icons': {
              for (final id in [
                'write',
                'classic',
                if (withDragon && unlocked) 'dragon',
              ])
                id: {'image': png, 'mask': png},
            },
          };
        case 'setLauncherIcon':
          writes.add(call.arguments as String);
          if (reject) throw PlatformException(code: 'launcher_icon');
          return selected = writes.last;
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'reloading follows installed aliases and ignores stale choices',
    () async {
      final icons = LauncherIcons();
      addTearDown(icons.dispose);
      await icons.load();
      final dragon = icons.choices.last;
      await icons.select(icons.choices.first);
      await Future.wait([icons.select(dragon), icons.select(dragon)]);
      expect(writes, ['dragon']);
      final restarted = LauncherIcons();
      addTearDown(restarted.dispose);
      await restarted.load();
      expect(restarted.value!.id, 'dragon');
      withDragon = false;
      selected = 'classic';
      await restarted.load();
      await restarted.select(dragon);
      expect(restarted.choices.map((icon) => icon.id), ['write', 'classic']);
      expect(restarted.value!.id, 'classic');
      expect(writes, ['dragon']);
    },
  );

  testWidgets(
    'preview never writes, failed switches can be retried and reverted',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AppearanceSettings())),
      );
      expect(find.text('App icon'.tl), findsNothing);
      await launcherIcons.load();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('App icon'.tl));
      await tester.tap(find.text('App icon'.tl));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview themed icons'.tl));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      reject = true;
      await tester.tap(find.text('White Dragon'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Could not change the app icon.'.tl), findsOneWidget);
      expect(launcherIcons.value!.id, 'write');
      reject = false;
      await tester.tap(find.text('White Dragon'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Could not change the app icon.'.tl), findsNothing);
      expect(launcherIcons.value!.id, 'dragon');
      await tester.tap(find.text('Co-author'.tl));
      await tester.pumpAndSettle();
      expect(launcherIcons.value!.id, 'write');
      expect(writes, ['dragon', 'dragon', 'write']);
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> mountLogo(WidgetTester tester) async {
    await launcherIcons.load();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: HomeLogo())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapLogo(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.tap(find.byType(HomeLogo));
      await tester.pump(const Duration(milliseconds: 75));
    }
  }

  testWidgets(
    'only eight consecutive taps unlock, and the choice is optional',
    (tester) async {
      unlocked = false;
      await mountLogo(tester);
      expect(launcherIcons.choices.map((icon) => icon.id), [
        'write',
        'classic',
      ]);
      await tapLogo(tester, 7);
      expect(unlocks, 0);
      await tester.pump(const Duration(milliseconds: 1700));
      await tapLogo(tester, 1);
      expect(unlocks, 0);
      await tapLogo(tester, 7);
      await tester.pumpAndSettle();
      expect(unlocks, 1);
      expect(find.text('You found the White Dragon!'.tl), findsOneWidget);
      expect(find.text('Character design · ZipZipPipe'.tl), findsOneWidget);
      expect(find.text('Themed icon'.tl), findsOneWidget);
      expect(writes, isEmpty);
      await tester.tap(find.text('Not now'.tl));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(launcherIcons.value!.id, 'write');
      await launcherIcons.load();
      expect(launcherIcons.choices.map((icon) => icon.id), [
        'write',
        'classic',
        'dragon',
      ]);
      await tapLogo(tester, 8);
      await tester.pumpAndSettle();
      expect(unlocks, 1);
      await tester.tap(find.text('Use White Dragon'.tl));
      await tester.pumpAndSettle();
      expect(writes, ['dragon']);
      expect(launcherIcons.value!.id, 'dragon');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'installed dragon stays selected unless the user asks to switch back',
    (tester) async {
      selected = 'dragon';
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      addTearDown(tester.view.reset);
      await mountLogo(tester);
      await tapLogo(tester, 8);
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(unlocks, 0);
      final restore = find.text('Restore Co-author'.tl);
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(writes, ['write']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stripped builds never unlock or change the active classic icon',
    (tester) async {
      withDragon = false;
      selected = 'classic';
      await mountLogo(tester);
      await tapLogo(tester, 9);
      await tester.pumpAndSettle();
      expect(unlocks, 0);
      expect(writes, isEmpty);
      expect(find.byType(DragonCredit), findsNothing);
      expect(launcherIcons.hasDragon, isFalse);
      expect(launcherIcons.value!.id, 'classic');
    },
  );
}
