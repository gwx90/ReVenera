import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart' show OverlayWidget, showToast;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/follow_notifications.dart';
import 'package:venera/foundation/follow_updates.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/utils/translations.dart';

class _TestInvite extends Fake implements FollowInvite {
  _TestInvite([this.transport = 'fcm']);
  final String transport;

  @override
  Future<Map<String, String>> redeem() async => {
    if (transport == 'fcm') 'project': 'sample-reader',
    'transport': transport,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('revenera/follow_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final notifications = FollowNotifications.instance;
  final invite = {
    'v': 1,
    'endpoint': 'https://reader.example:8787',
    'pin': 'a' * 64,
    'code': 'b' * 64,
  };
  final docker = {
    'endpoint': invite['endpoint'],
    'pin': invite['pin'],
    'secret': 'c' * 64,
    'registration': 'd' * 22,
    'transport': 'poll',
  };

  late Map? pair;
  late List<String> calls;
  late Map<String, Object> state;
  late bool allowImport;
  setUp(() {
    allowImport = false;
    calls = [];
    pair = null;
    state = {'enabled': true, 'allowed': true};
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'status' => state,
        'pairing' => pair,
        'importFcmPair' => allowImport,
        'removed' || 'show' || 'serverMode' || 'savePair' => true,
        'scanServer' => jsonEncode(invite),
        'registration' => 'real-firebase-id',
        _ => throw MissingPluginException(),
      };
    });
  });

  tearDown(() async {
    pair = null;
    await privateFollow.refresh();
    appdata.implicitData.clear();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'rejects insecure or ambiguous QR addresses, extra fields and bad tokens',
    () {
      expect(
        FollowInvite.parse(jsonEncode(invite)).endpoint.host,
        'reader.example',
      );
      for (final raw in [
        for (final endpoint in [
          'http://reader.example:8787',
          'https://name@reader.example:443',
          'https://reader.example:1/pair',
          'https://reader.example:80?token',
          'https://reader.example:123#fragment',
          'https://reader.example:65536',
          'https://reader.example:0',
          'https://reader..example:1',
          'https://999.9.9.9:1',
        ])
          {...invite, 'endpoint': endpoint},
        {...invite, 'v': 2},
        {...invite, 'pin': 'A' * 64},
        {...invite, 'code': 'f' * 63},
        {...invite, 'token': 'unexpected'},
      ]) {
        expect(
          () => FollowInvite.parse(jsonEncode(raw)),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'no server by default, existing installations cannot be overwritten',
    () async {
      final local = await notifications.status();
      expect(local.server || local.paired || local.poll, isFalse);
      await privateFollow.refresh();
      await notifications.preview();
      expect(calls, isNot(contains('registration')));
      expect(calls.last, 'show');
      state.addAll({'server': true, 'paired': true});
      expect(
        await notifications.savePair(FollowInvite.parse(jsonEncode(invite))),
        isFalse,
      );
      expect(calls, isNot(contains('savePair')));
    },
  );

  test(
    'project mismatch stops before saving or requesting an FCM ID',
    () async {
      await expectLater(
        notifications.savePair(_TestInvite()),
        throwsA(isA<FollowProjectMismatch>()),
      );
      expect(calls, ['status', 'matchesProject']);
    },
  );

  test('a declined client import never saves a pair or registers', () async {
    final saved = await notifications.savePair(
      _TestInvite(),
      confirmClient: (project) async {
        expect(project, 'sample-reader');
        return false;
      },
    );
    expect(saved, isFalse);
    expect(calls, ['status']);
  });

  test('public FCM pairs only after a matching import', () async {
    Future<bool> save() => notifications.savePair(
      _TestInvite(),
      confirmClient: (_) async => true,
    );
    await expectLater(save(), throwsA(isA<FollowProjectMismatch>()));
    expect(calls, ['status', 'importFcmPair']);
    calls.clear();
    allowImport = true;
    expect(await save(), isTrue);
    expect(calls, ['status', 'importFcmPair']);
  });

  test('poll pairing skips client import in both editions', () async {
    final saved = await notifications.savePair(
      _TestInvite('poll'),
      confirmClient: (_) async => fail('Polling must not need Firebase'),
    );
    expect(saved, isTrue);
    expect(calls, ['status', 'savePair']);
  });

  testWidgets('pairing errors clear the navigation bar and keyboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OverlayWidget(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showToast(context: context, message: 'Pairing error'),
              child: const Text('Pair'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pair'));
    await tester.pump();
    final message = find.text('Pairing error');
    expect(tester.getBottomLeft(message).dy, lessThan(752));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(tester.getBottomLeft(message).dy, lessThan(500));
    await tester.pump(const Duration(seconds: 3));
    expect(message, findsNothing);
  });

  test('a scheduled check never polls a private FCM pairing', () async {
    state.addAll({'server': true, 'paired': true, 'poll': false});
    expect(await runScheduledFollowCheck(), isTrue);
    expect(calls, ['status']);
  });

  test(
    'a new QR pair never inherits legacy or previous server permissions',
    () async {
      appdata.implicitData.addAll({
        'privateFollowSources': ['picacg', 'copy_manga'],
        'privateFollowCopySession': true,
      });
      final sync = PrivateFollowSync(
        notifications,
        () => 'not-ready',
        (_) => null,
      );
      pair = docker;
      await sync.refresh();
      expect(enabledFollowSources, isEmpty);
      expect(allowCopySession, isFalse);
      appdata.implicitData['privateFollowSources.${docker['registration']}'] = [
        'jm',
      ];
      expect(enabledFollowSources, {'jm'});
      pair = {...docker, 'registration': 'e' * 22};
      await sync.refresh();
      expect(enabledFollowSources, isEmpty);
      pair = null;
      await sync.refresh();
      expect(enabledFollowSources, {'picacg', 'copy_manga'});
      expect(allowCopySession, isTrue);
    },
  );

  test('poll sends the random local ID, applies only authorized revisions, then revokes once', () async {
    pair = docker;
    final posts = <String>[];
    final changes = <FollowBook, int>{};
    final client = FollowNotifications(
      channel: channel,
      post: (link, path, body) async {
        posts.add(path);
        if (path != '/v2/sync') return {};
        expect(body['registration'], docker['registration']);
        return {
          'active': 1,
          'sources': {
            'baihehui': {'active': 1, 'expired': false, 'failed': 0},
          },
          'changes': {
            'baihehui': {'42': 1704067200, '11': 1704067200},
          },
        };
      },
    );
    final sync = PrivateFollowSync(
      client,
      () => 'folder',
      (name) => FollowSelection.collect(
        name,
        [('baihehui', '42')],
        {'baihehui'},
        (_) => null,
      ),
      onChanges: (name, result, poll) {
        expect(poll, isTrue);
        changes.addAll(result);
      },
    );
    await sync.refresh();
    await client.preview();
    expect(changes, {('baihehui', '42'): 1704067200});
    expect(sync.localCount('folder', [('baihehui', '42')], false), 0);
    expect(calls, isNot(contains('registration')));
    expect(calls.last, 'show');
    pair = {...docker, 'paused': 'true'};
    await sync.refresh();
    expect(calls.last, 'removed');
    expect(sync.state.value, FollowSyncState.local);
    expect(sync.localCount('folder', [('baihehui', '42')], false), 1);
    pair = null;
    await sync.refresh();
    expect(posts, ['/v2/sync', '/v1/unsubscribe']);
  });

  test(
    'FCM QR uses Firebase registration but isolates consent by pairing',
    () async {
      pair = {...docker, 'transport': 'fcm', 'project': 'sample-reader'};
      final posts = <Object?>[];
      final client = FollowNotifications(
        channel: channel,
        post: (link, path, body) async {
          posts.add(body['registration']);
          return {
            'active': 1,
            'sources': {
              'jm': {'active': 1, 'expired': false, 'failed': 0},
            },
          };
        },
      );
      final sync = PrivateFollowSync(
        client,
        () => 'folder',
        (name) =>
            FollowSelection.collect(name, [('jm', '42')], {'jm'}, (_) => null),
      );
      await sync.refresh();
      expect(client.installation, docker['registration']);
      expect(posts, ['real-firebase-id']);
      expect(sync.state.value, FollowSyncState.synced);
    },
  );

  testWidgets('mode group keeps selection and touch targets at large text', (
    tester,
  ) async {
    appdata.settings['language'] = 'en-US';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    for (final server in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: FollowModePicker(
                  status: (
                    enabled: true,
                    allowed: true,
                    configured: true,
                    paired: true,
                    scanned: true,
                    incompatible: false,
                    server: server,
                    poll: true,
                    removing: false,
                    endpoint: '',
                  ),
                  busy: false,
                  onBusy: (_) =>
                      fail('Selecting the current mode must be a no-op'),
                  onRefresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final current = find.widgetWithText(
        FilledButton,
        server ? 'Self-hosted' : 'Device',
      );
      expect(tester.getSize(current).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSemantics(current),
        isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true),
      );
      await tester.tap(current);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('scan and paste show the address before sending anything', (
    tester,
  ) async {
    appdata.settings['language'] = 'zh-CN';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.runAsync(AppTranslation.init);
    final status = await notifications.status();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FollowModePicker(
              status: status,
              busy: false,
              onBusy: (_) {},
              onRefresh: () async {},
            ),
          ),
        ),
      ),
    );
    for (final scan in [true, false]) {
      await tester.tap(find.text('自建服务器'));
      await tester.pumpAndSettle();
      if (scan) {
        await tester.tap(find.text('扫码配对'));
      } else {
        await tester.enterText(find.byType(TextField), jsonEncode(invite));
        await tester.tap(find.text('使用配对码'));
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('reader.example:8787'), findsOneWidget);
      expect(find.textContaining('b' * 64), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpAndSettle();
    }
    expect(calls.where((method) => method == 'scanServer'), hasLength(1));
    expect(calls, isNot(contains('savePair')));
    expect(calls, isNot(contains('serverMode')));
  });
}
