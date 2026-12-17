import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
  late String alternate;
  late List<String> writes;
  late bool reject;

  setUpAll(AppTranslation.init);
  setUp(() {
    selected = 'write';
    alternate = 'dragon';
    reject = false;
    writes = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getLauncherIcons':
          return {
            'selected': selected,
            'icons': {
              for (final id in ['write', alternate])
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
      alternate = selected = 'classic';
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
}
