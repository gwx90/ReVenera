import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/follow_worker.dart';
import 'package:venera/utils/data_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const notifications = MethodChannel('revenera/follow_notifications');
  const worker = MethodChannel('revenera/follow_worker');
  late Map<String, bool> status;
  late List<Object?> events;

  setUp(() {
    status = {'enabled': true, 'allowed': true};
    events = [];
    messenger.setMockMethodCallHandler(notifications, (call) async {
      events.add(call.method);
      return status;
    });
    messenger.setMockMethodCallHandler(worker, (call) async {
      events.add((call.method, call.arguments));
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(notifications, null);
    messenger.setMockMethodCallHandler(worker, null);
  });

  Future<void> initialize() async => events.add('init');

  for (final key in ['enabled', 'allowed']) {
    test('skips startup when $key is false', () async {
      status[key] = false;
      await runFollowWorker(
        initialize: initialize,
        check: () async {
          events.add('check');
          return false;
        },
      );
      expect(events, ['status', ('complete', true)]);
    });
  }

  for (final result in [true, false]) {
    test('returns $result once after checking', () async {
      await runFollowWorker(
        initialize: initialize,
        check: () async {
          events.add('check');
          return result;
        },
      );
      expect(events, ['status', 'init', 'check', ('complete', result)]);
    });
  }

  test('startup failure skips check', () async {
    await runFollowWorker(
      initialize: () async => throw StateError('private'),
      check: () async => true,
    );
    expect(events, ['status', ('complete', false)]);
  });

  test('awaits completion and never retries a failed reply', () async {
    final reply = Completer<void>();
    final sent = Completer<void>();
    messenger.setMockMethodCallHandler(worker, (call) async {
      events.add((call.method, call.arguments));
      sent.complete();
      await reply.future;
      throw PlatformException(code: 'stopped');
    });
    final task = runFollowWorker(
      initialize: initialize,
      check: () async => throw StateError('private'),
    ).then((_) => events.add('done'));
    await sent.future;
    await Future<void>.delayed(Duration.zero);
    expect(events, ['status', 'init', ('complete', false)]);
    reply.complete();
    await task;
    expect(events, ['status', 'init', ('complete', false), 'done']);
  });

  test('detached error wins over a late successful check', () async {
    final lateResult = Completer<bool>();
    await runFollowWorker(
      initialize: initialize,
      check: () {
        scheduleMicrotask(() => throw StateError('private'));
        return lateResult.future;
      },
    );
    lateResult.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['status', 'init', ('complete', false)]);
  });

  test('worker never repairs, rewrites or syncs foreground settings', () async {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final dir = await Directory.systemTemp.createTemp('follow-worker-');
    messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(paths, null);
      await dir.delete(recursive: true);
    });
    await App.init(followWorker: true);
    expect(App.dataPath, dir.path);
    final config = File('${dir.path}/appdata.json');
    final implicit = File('${dir.path}/implicitData.json');
    await config.writeAsString('{');
    await expectLater(App.data.init(), throwsFormatException);
    expect(await config.readAsString(), '{');

    const original = '{"settings":{"webdav":["offline"]},"searchHistory":[]}';
    await config.writeAsString(original);
    await implicit.writeAsString('{');
    await expectLater(App.data.init(), throwsFormatException);
    expect(await implicit.readAsString(), '{');

    const preferences = '{"webdavAutoSync":true}';
    await implicit.writeAsString(preferences);
    await App.data.init();
    final sync = DataSync();
    expect(sync.isEnabled, isFalse);
    expect((await sync.uploadData()).success, isTrue);
    expect((await sync.downloadData()).success, isTrue);
    expect(App.data.settings['webdav'], ['offline']);
    expect(App.data.implicitData['webdavAutoSync'], isTrue);
    App.data.implicitData.clear();
    App.data.writeImplicitData();
    await App.data.saveData();
    expect(await config.readAsString(), original);
    expect(await implicit.readAsString(), preferences);
  });
}
