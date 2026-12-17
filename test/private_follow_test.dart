import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/follow_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/private_follow');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const a = 'abcdef0123456789abcdef01';
  const b = '123456789012345678901234';
  final pairing = {
    'endpoint': 'https://192.0.2.1:8443',
    'secret': 'b' * 64,
    'certPem': 'fake',
  };
  late FollowNotifications client;
  late PrivateFollowSync sync;
  late List<(String, Map<String, Object>)> posts;
  late List<String> methods;
  late List<(String, String)> items;
  late Map<String, dynamic>? data;
  late bool accepted;
  late bool paired;
  late String? fid;
  late Completer<bool>? gate;

  final allowed = <String>{};
  final expired = <String>{};
  final reads = <String>[];
  FollowSelection? selection(String name) {
    if (data == null) return null;
    return FollowSelection.collect(name, items, allowed, (key) {
      reads.add(key);
      return data![key == 'picacg' ? 'token' : key];
    });
  }

  Map source(Map body, [String key = 'picacg']) => body['sources'][key];

  setUp(() {
    allowed
      ..clear()
      ..add('picacg');
    expired.clear();
    reads.clear();
    methods = [];
    posts = [];
    accepted = paired = true;
    fid = 'device';
    gate = null;
    data = {
      'token': 'sample-session-token',
      'account': ['ignore'],
      'history': [1],
    };
    items = [('other', b), ('picacg', a)];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'pairing' => paired ? pairing : null,
        'status' => {'enabled': true, 'allowed': true, 'configured': true},
        'registration' => fid,
        'consumeRemote' || 'show' => true,
        _ => throw MissingPluginException(),
      };
    });
    client = FollowNotifications(
      channel: channel,
      relayUrl: 'https://example.invalid',
      post: (pair, path, body) async {
        posts.add((path, body));
        if (!accepted) return null;
        if (path != '/v2/sync') return {};
        if (gate != null && !await gate!.future) return null;
        final sources = body['sources'] as Map;
        final summary = <String, Object>{};
        var total = 0;
        for (final key in sources.keys) {
          final ids = sources[key]['ids'] as List;
          total += ids.length;
          summary[key] = {
            'active': ids.length,
            'expired': expired.contains(key),
            'failed': 0,
          };
        }
        return {'active': total, 'sources': summary};
      },
    );
    sync = PrivateFollowSync(client, () => 'selected', selection);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only exact IPv4 HTTPS bases and lowercase secrets', () {
    for (final endpoint in [
      'http://192.0.2.1:80',
      'https://example.invalid:443',
      'https://192.0.2.1:443/',
      'https://192.0.2.1:65536',
      'https://user@192.0.2.1:443',
    ]) {
      expect(
        () => FollowPair.parse({...pairing, 'endpoint': endpoint}),
        throwsFormatException,
      );
    }
    expect(
      () => FollowPair.parse({...pairing, 'secret': 'A' * 64}),
      throwsFormatException,
    );
  });

  testWidgets(
    'debounces adds and removals, excludes other data, guards unloaded source',
    (tester) async {
      await sync.refresh();
      expect(posts.single.$1, '/v2/sync');
      expect(posts.single.$2, {
        'registration': 'device',
        'sources': {
          'picacg': {
            'ids': [a],
            'token': 'sample-session-token',
          },
        },
      });
      expect(
        sync.localCount('selected', [
          ('picacg', a),
          ('picacg', b),
          ('other', a),
        ], false),
        2,
      );
      expect(
        sync.localCount('selected', [
          ('picacg', a),
          ('picacg', b),
          ('other', a),
        ], true),
        2,
      );
      items.add(('picacg', b));
      sync.changed();
      await tester.pump(const Duration(milliseconds: 400));
      sync.changed();
      await tester.pump(const Duration(milliseconds: 400));
      expect(posts, hasLength(1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(source(posts.last.$2)['ids'], [b, a]);
      await sync.refresh(renew: false);
      expect(posts, hasLength(2));
      items.clear();
      data = null;
      await sync.refresh();
      expect(posts, hasLength(2));
      expect(sync.state.value, FollowSyncState.unavailable);
      data = {};
      await sync.refresh();
      expect(posts.last.$1, '/v1/unsubscribe');
      expect(posts.last.$2, isEmpty);
    },
  );

  test('malformed IDs, missing tokens and total overflow are guarded', () {
    data = {};
    expect(selection('x')!.issues, {'picacg': SourceIssue.login});
    items = [('picacg', 'bad')];
    expect(selection('x')!.issues, {'picacg': SourceIssue.invalid});
    items = List.generate(
      501,
      (i) => ('picacg', i.toRadixString(16).padLeft(24, '0')),
    );
    expect(selection('x'), isNull);
  });

  test('automatic registration is scoped to authorized metadata', () async {
    items.addAll([
      ('copy_manga', '123'),
      ('baihehui', '123'),
      ('copy_manga', '123'),
      ('unknown', '123'),
    ]);
    data!['copy_manga'] = 'private-copy-token';
    data!['baihehui'] = 'never';
    await sync.refresh();
    expect(reads.toSet(), {'picacg'});
    reads.clear();
    allowed.addAll(['copy_manga', 'baihehui', 'unknown']);
    await sync.refresh(renew: false);
    expect(reads.toSet(), {'picacg', 'copy_manga'});
    expect(posts.last.$2['sources'], {
      'picacg': {
        'ids': [a],
        'token': 'sample-session-token',
      },
      'copy_manga': {
        'ids': ['123'],
        'token': 'private-copy-token',
      },
      'baihehui': {
        'ids': ['123'],
        'token': '',
      },
    });
    expect(sync.bookCount, 3);
    data!['copy_manga'] = 'new-token';
    await sync.refresh(renew: false);
    expect(source(posts.last.$2, 'copy_manga')['token'], 'new-token');
    data!.remove('copy_manga');
    await sync.refresh(renew: false);
    expect(source(posts.last.$2, 'copy_manga')['token'], '');
    allowed.remove('copy_manga');
    await sync.refresh(renew: false);
    expect(
      (posts.last.$2['sources'] as Map).keys,
      unorderedEquals(['picacg', 'baihehui']),
    );
    expect(sync.localCount('selected', items, true), 4);
  });

  const gallery = 'https://e-hentai.org/g/42/012345ABCD/';
  const alternate = 'http://e-hentai.org/g/42/012345abcd';
  const aliases = [
    ('jm', '42'),
    ('jm', 'jM42'),
    ('jm', 'JM42'),
    ('ehentai', gallery),
    ('ehentai', alternate),
  ];

  test(
    'public identifiers require per-source consent and never read sessions',
    () async {
      items = [...aliases];
      expect(selection('selected')!.sources, isEmpty);
      await sync.refresh();
      expect(methods, isNot(contains('registration')));
      allowed.add('jm');
      await sync.refresh(renew: false);
      expect(posts.last.$2['sources'], {
        'jm': {
          'ids': ['42'],
          'token': '',
        },
      });
      allowed.add('ehentai');
      await sync.refresh(renew: false);
      expect(posts.last.$2['sources'], {
        'jm': {
          'ids': ['42'],
          'token': '',
        },
        'ehentai': {
          'ids': ['42/012345abcd'],
          'token': '',
        },
      });
      expect(items, aliases);
      expect(sync.bookCount, 2);
      for (final book in aliases) {
        expect(sync.covers('selected', book), isTrue);
        expect(sync.covers('other', book), isFalse);
      }
      expect(sync.covers('selected', ('ehentai', '42/012345abcd')), isFalse);
      final count = posts.length;
      items = [('jm', 'Jm42'), ('ehentai', alternate)];
      await sync.refresh(renew: false);
      expect(posts, hasLength(count));
      allowed.remove('jm');
      await sync.refresh(renew: false);
      expect((posts.last.$2['sources'] as Map).keys, ['ehentai']);
      expect(sync.localCount('selected', aliases, true), 1);
      allowed.remove('ehentai');
      await sync.refresh(renew: false);
      expect(posts.last.$1, '/v1/unsubscribe');
      expect(sync.localCount('selected', aliases, true), 2);
      expect(reads, isEmpty);
    },
  );

  test(
    'server changes map only approved registered works back to local IDs',
    () {
      allowed.addAll(['jm', 'ehentai']);
      items = [('jm', 'JM42'), ('ehentai', gallery), ('picacg', a)];
      final current = selection('selected')!;
      expect(current.changes({}), isEmpty);
      final reply = {
        'changes': {
          'jm': {'42': 1704067200, '77': 1704067201},
          'ehentai': {'42/012345abcd': 1704067202},
          'picacg': {a: 1704067203},
        },
      };
      expect(current.changes(reply), {
        ('jm', 'JM42'): 1704067200,
        ('ehentai', gallery): 1704067202,
      });
      allowed.remove('ehentai');
      expect(selection('selected')!.changes(reply), {
        ('jm', 'JM42'): 1704067200,
      });
    },
  );

  test(
    'cold start matches aliases and preserves other source counts',
    () async {
      allowed.addAll(['jm', 'ehentai']);
      items = [('jm', '42'), ('ehentai', gallery)];
      await sync.refresh();
      final cold = PrivateFollowSync(client, () => 'selected', selection);
      final updates = [...aliases, ('other', a), ('other', a)];
      expect(cold.localCount('selected', updates, false), 4);
      expect(cold.localCount('selected', updates, true), 2);
      expect(reads, isEmpty);
    },
  );

  test(
    'rejects malformed IDs and non-public URLs before registration',
    () async {
      allowed.addAll(['jm', 'ehentai']);
      items = [
        for (final id in [
          '',
          '0',
          'JM0',
          '01',
          'jm01',
          'JM',
          '+42',
          ' 42',
          '42\n',
          '1234567890123',
          '42/1',
        ])
          ('jm', id),
        for (final url in [
          '42/012345abcd',
          'https://exhentai.org/g/42/012345abcd/',
          'https://e-hentai.org.example/g/42/012345abcd/',
          'https://user@e-hentai.org/g/42/012345abcd/',
          'https://e-hentai.org:443/g/42/012345abcd/',
          'https://e-hentai.org/g/../g/42/012345abcd/',
          '${gallery}extra',
          '$gallery?x=1',
          '$gallery#id',
          '$gallery%2f',
          for (final id in ['0', '042', '1234567890123', '%34%32'])
            'https://e-hentai.org/g/$id/012345abcd/',
          for (final hash in ['012345abc', '012345abcde', '012345abcg'])
            'https://e-hentai.org/g/42/$hash/',
        ])
          ('ehentai', url),
      ];
      await sync.refresh();
      expect(methods, isNot(contains('registration')));
      expect(posts.single.$1, '/v1/unsubscribe');
      expect(sync.issues, {
        'jm': SourceIssue.invalid,
        'ehentai': SourceIssue.invalid,
      });
      items.addAll([('jm', 'jm123456789012'), ('ehentai', gallery)]);
      await sync.refresh();
      expect(sync.bookCount, 2);
      expect(sync.covers('selected', ('jm', '123456789012')), isTrue);
      expect(sync.covers('selected', ('ehentai', alternate)), isTrue);
      expect(sync.localCount('selected', items, true), items.length - 2);
      expect(reads, isEmpty);
    },
  );

  test(
    'expired and malformed sources do not block healthy subscriptions',
    () async {
      allowed.addAll(['copy_manga', 'baihehui']);
      expired.add('picacg');
      items.addAll([('copy_manga', '../bad'), ('baihehui', '123')]);
      await sync.refresh();
      expect(sync.covers('selected', ('baihehui', '123')), isTrue);
      expect(sync.issues, {
        'picacg': SourceIssue.login,
        'copy_manga': SourceIssue.invalid,
      });
      expect(sync.localCount('selected', items, false), 3);
      expect(sync.localCount('selected', items, true), 3);
      data!.remove('token');
      await sync.refresh(renew: false);
      expect((posts.last.$2['sources'] as Map).keys, ['baihehui']);
    },
  );

  testWidgets(
    'opt out is the last write even during sync, without a registration',
    (tester) async {
      gate = Completer<bool>();
      final first = sync.refresh();
      await tester.pump();
      fid = null;
      final off = sync.refresh(enabled: false);
      gate!.complete(true);
      await Future.wait([first, off]);
      expect(posts.map((e) => e.$1), ['/v2/sync', '/v1/unsubscribe']);
      expect(posts.last.$2, isEmpty);
      expect(methods.where((m) => m == 'registration'), hasLength(1));
      expect(sync.covers('selected', ('picacg', a)), isFalse);
    },
  );

  testWidgets('failed renewal restores alerts and retries latest snapshot', (
    tester,
  ) async {
    await sync.refresh();
    accepted = false;
    await sync.refresh();
    expect(sync.localCount('selected', [('picacg', a)], false), 1);
    accepted = true;
    fid = 'renewed-session-token';
    await tester.pump(const Duration(seconds: 15));
    expect(posts.last.$2['registration'], 'renewed-session-token');
    expect(sync.covers('selected', ('picacg', a)), isTrue);
  });

  test(
    'paired preview bypasses relay and falls back locally on rejection',
    () async {
      expect(await client.consumeRemote(), isTrue);
      await client.preview();
      expect(posts.single.$1, '/v1/test');
      expect(posts.single.$2, isEmpty);
      expect(methods, isNot(contains('show')));
      accepted = false;
      await client.preview();
      expect(methods.last, 'show');
      expect(methods, isNot(contains('prepare')));
      paired = false;
      await sync.refresh();
      expect(posts, hasLength(2));
    },
  );

  testWidgets('failed unsubscribe retries without fetching a registration', (
    tester,
  ) async {
    accepted = false;
    await sync.refresh(enabled: false);
    expect(sync.state.value, FollowSyncState.removing);
    accepted = true;
    await tester.pump(const Duration(seconds: 15));
    expect(posts.map((p) => p.$1), ['/v1/unsubscribe', '/v1/unsubscribe']);
    expect(methods, isNot(contains('registration')));
    expect(sync.state.value, FollowSyncState.removed);
  });

  testWidgets('logout revokes even if registration is offline, login resyncs', (
    tester,
  ) async {
    var signedIn = true;
    sync = PrivateFollowSync(
      client,
      () => signedIn ? 'selected' : null,
      selection,
    );
    await sync.refresh();
    signedIn = false;
    fid = null;
    sync.changed();
    await tester.pump(const Duration(milliseconds: 601));
    expect(posts.last.$1, '/v1/unsubscribe');
    expect(posts.last.$2, isEmpty);
    expect(sync.covers('selected', ('picacg', a)), isFalse);
    signedIn = true;
    fid = 'renewed-session-token';
    data = {'token': 'renewed-session-token'};
    sync.changed();
    await tester.pump(const Duration(milliseconds: 601));
    expect(posts.last.$1, '/v2/sync');
    expect(source(posts.last.$2)['token'], 'renewed-session-token');
    expect(sync.covers('selected', ('picacg', a)), isTrue);
  });

  testWidgets('a list edit during registration replaces the pending payload', (
    tester,
  ) async {
    final registration = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pairing') return pairing;
      if (call.method == 'status') return {'enabled': true};
      return registration.future;
    });
    final pending = sync.refresh();
    await tester.pump();
    items = [('picacg', b)];
    sync.changed();
    registration.complete('device');
    await pending;
    await tester.pump(const Duration(seconds: 1));
    expect(source(posts.single.$2)['ids'], [b]);
  });
}
