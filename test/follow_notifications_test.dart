import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/follow_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/follow_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const url = 'https://example.invalid/v1/updates';
  late Map<String, bool> status;
  late List<MethodCall> calls;
  late List<String> events;
  String? registration;
  late (String, String) sentTo;
  late bool accepted;
  late bool fail;

  FollowNotifications create([String relay = url]) => FollowNotifications(
    channel: channel,
    relayUrl: relay,
    send: (endpoint, id, event) async {
      sentTo = (endpoint.toString(), id);
      events.add(event);
      if (fail) throw const SocketException('offline');
      return accepted;
    },
  );

  setUp(() {
    status = {'enabled': true, 'allowed': true, 'configured': true};
    calls = [];
    events = [];
    registration = 'device';
    accepted = false;
    fail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'status':
          return status;
        case 'setEnabled':
          return status['enabled'] = call.arguments == true;
        case 'prepare':
          return registration;
        case 'show':
          return true;
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'disabled, no permission or zero updates never register or send',
    () async {
      final client = create();
      await client.notify(0);
      expect(calls, isEmpty);
      await client.setEnabled(false);
      await client.notify(3);
      await client.setEnabled(true);
      status['allowed'] = false;
      await client.notify(1);
      expect(calls.map((c) => c.method), [
        'setEnabled',
        'status',
        'setEnabled',
        'status',
      ]);
      expect(events, isEmpty);
    },
  );

  test('missing or unsafe relay configuration always stays local', () async {
    for (final relay in [
      '',
      'http://example.invalid',
      'https://name@example.invalid/',
      'https://example.invalid/?secret',
      'https://example.invalid/#test',
      url,
    ]) {
      status['configured'] = relay != url;
      calls.clear();
      await create(relay).notify(2);
      expect(calls.map((c) => c.method), ['status', 'show']);
      expect((calls.last.arguments as Map)['count'], 2);
      expect(events, isEmpty);
    }
  });

  test(
    'registration failure, network failure and a rejected relay fall back',
    () async {
      final client = create();
      registration = null;
      await client.notify(1);
      expect(calls.last.method, 'show');
      expect(events, isEmpty);
      registration = 'test';
      for (final offline in [true, false]) {
        fail = offline;
        calls.clear();
        await client.notify(4);
        expect(calls.map((c) => c.method), ['status', 'prepare', 'show']);
        expect(calls.last.arguments, {'count': 4, 'eventId': events.last});
      }
      expect(events.toSet(), hasLength(2));
    },
  );

  testWidgets('acceptance waits for delivery then checks the same event once', (
    tester,
  ) async {
    accepted = true;
    final pending = create().notify(8);
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(calls.map((c) => c.method), ['status', 'prepare']);
    await tester.pump(const Duration(seconds: 1));
    await pending;
    expect(sentTo, (url, registration));
    expect(events.single, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(calls.last.method, 'show');
    expect(calls.last.arguments, calls[1].arguments);
    expect(calls.last.arguments, {'eventId': events.single, 'count': 8});
  });

  test('only a deliberate preview shows a test notification', () async {
    final client = create('');
    await client.notify(0);
    expect(calls, isEmpty);
    await client.preview();
    expect(calls.last.method, 'show');
    expect(calls.last.arguments['count'], 0);
    expect(events, isEmpty);
  });

  test('unavailable channel is silent and cannot open a page', () async {
    messenger.setMockMethodCallHandler(channel, null);
    final client = create();
    await client.notify(3);
    expect(await client.takeOpen(), isFalse);
    expect(events, isEmpty);
  });
}
