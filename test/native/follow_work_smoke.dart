// Complete a WorkManager callback with a real local database and QuickJS source.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/follow_worker.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a cold local check waits for one batched alert and skips recent books',
    () async {
      const folder = 'Temporary';
      const channel = MethodChannel('revenera/follow_notifications');
      const worker = MethodChannel('revenera/follow_worker');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final dir = await Directory.systemTemp.createTemp('revenera-worker-');
      final calls = <Object>[];
      messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') {
          return {'enabled': true, 'allowed': true, 'server': false};
        }
        if (call.method == 'pairing') return null;
        if (call.method == 'show') {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          calls.add(('show', call.arguments['count']));
          return true;
        }
        calls.add(call.method);
        return null;
      });
      messenger.setMockMethodCallHandler(worker, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      });
      addTearDown(() async {
        for (final c in [channel, worker, paths]) {
          messenger.setMockMethodCallHandler(c, null);
        }
        JsEngine().dispose();
        SingleInstanceCookieJar.instance?.dispose();
        App.favorites.close();
        await dir.delete(recursive: true);
      });
      await runFollowWorker(
        initialize: () async {
          await App.init(followWorker: true);
          await App.data.init();
          await AppTranslation.init();
          await App.favorites.init();
          final sources = await Directory('${dir.path}/comic_source').create();
          await File('${sources.path}/sample.js').writeAsString('''
class Fixture extends ComicSource {
  name = "Local sample"
  key = "sample"
  version = "1.0.0"
  comic = {
    loadInfo: (id) => ({ title: id, cover: "", updateTime: "2026-04-02", tags: {} })
  }
}
''');
          await JsEngine().init();
          await ComicSourceManager().init();
          App.favorites.createFolder(folder);
          App.favorites.prepareTableForFollowUpdates(folder);
          App.data.settings['followUpdatesFolder'] = folder;
          for (final id in ['a', 'b', 'no-baseline']) {
            App.favorites.addComic(
              folder,
              FavoriteItem(
                id: id,
                name: id,
                coverPath: '',
                author: '',
                type: ComicType.fromKey('sample'),
                tags: [],
              ),
              null,
              id == 'no-baseline' ? null : '2026-4-1',
            );
          }
        },
      );
      expect(calls, [('show', 2), ('complete', true)]);
      expect(App.favorites.countUpdates(folder), 2);
      calls.clear();
      await runFollowWorker(initialize: () async {});
      expect(calls, [('complete', true)]);
      expect(await File('${dir.path}/appdata.json').exists(), isFalse);
    },
  );
}
