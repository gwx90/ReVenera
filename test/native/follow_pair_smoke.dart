// Runs only against a disposable loopback server, using fake source revisions.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/follow_notifications.dart';

void main() {
  test(
    'Dart pins the Docker service before redeeming, syncing and revoking',
    () async {
      final process = await Process.start('python3', [
        '-B',
        '-u',
        '-c',
        r'''
import sys, tempfile, threading
from pathlib import Path
from checker import Checker, INTERVAL
from docker_poll import identity, invite, Pairing
from private_server import PrivateServer
with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    context, secret = identity(root)
    now = 1704067200
    checker = Checker(':memory:', None, None, clock=lambda: now,
                      other_fetch=lambda *args: now)
    with PrivateServer(0, context, checker, secret, pairing=Pairing(root), host='127.0.0.1') as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        print(invite(root, *server.server_address))
        for line in sys.stdin:
            if line.strip() in ('invite', 'fcm'):
                if line.strip() == 'fcm':
                    server.project = 'sample-reader'
                print(invite(root, *server.server_address))
                continue
            checker.poll()
            now += INTERVAL
            print('ok')
        server.shutdown()
    checker.db.close()
''',
      ], workingDirectory: 'tools/fcm_relay');
      final output = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      addTearDown(() async {
        await process.stdin.close();
        await output.cancel();
        await process.exitCode.timeout(
          const Duration(seconds: 4),
          onTimeout: () {
            process.kill();
            return -1;
          },
        );
      });
      expect(await output.moveNext(), isTrue);
      final raw = output.current;
      final corrupt = jsonEncode({...jsonDecode(raw) as Map, 'pin': '0' * 64});
      await expectLater(
        FollowInvite.parse(corrupt).redeem(),
        throwsA(isA<HandshakeException>()),
      );
      final invite = FollowInvite.parse(raw);
      final saved = await invite.redeem();
      expect(saved.containsKey('code'), isFalse);
      expect(saved['transport'], 'poll');
      await expectLater(invite.redeem(), throwsFormatException);
      final pair = FollowPair.parse({...saved, 'registration': 'd' * 22});
      final selection = FollowSelection.collect(
        'test',
        [('baihehui', '42')],
        {'baihehui'},
        (_) => fail('No session needed'),
      )!;
      Future<Map> sync() async => (await FollowPair.post(pair, '/v2/sync', {
        'registration': pair.registration!,
        'sources': selection.sources,
      }))!;
      expect((await sync())['changes'], isEmpty);
      process.stdin.writeln('invite');
      expect(await output.moveNext(), isTrue);
      await expectLater(
        FollowInvite.parse(output.current).redeem(),
        throwsA(isA<FollowPairInUse>()),
      );
      for (var i = 0; i < 2; i++) {
        process.stdin.writeln('poll');
        expect(await output.moveNext(), isTrue);
        expect(output.current, 'ok');
      }
      final response = await sync();
      expect(selection.verify(response), isEmpty);
      expect(selection.changes(response, poll: true).keys, [
        ('baihehui', '42'),
      ]);
      expect(await FollowPair.post(pair, '/v1/unsubscribe', {}), isNotNull);
      expect((await FollowPair.post(pair, '/v1/status', {}))?['active'], 0);
      process.stdin.writeln('fcm');
      expect(await output.moveNext(), isTrue);
      final fcm = await FollowInvite.parse(output.current).redeem();
      expect(fcm['project'], 'sample-reader');
      expect(fcm['transport'], 'fcm');
    },
  );
}
