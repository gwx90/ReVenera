// Run explicitly with flutter test test/native/source_update.dart on a host
// where the flutter_qjs native library is available to the Flutter tester.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/catalog.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/js_engine.dart';

String script(String version, {String key = 'fixture'}) =>
    '''
class Fixture extends ComicSource {
  name = "Test source"
  comic = {}
  key = "$key"
  version = "$version"
  url = "https://example.org/source.js"
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a failed replacement preserves the installed script and its data',
    () async {
      final dir = await Directory.systemTemp.createTemp('revenera-test-');
      App.dataPath = dir.path;
      addTearDown(() async {
        JsEngine().dispose();
        await dir.delete(recursive: true);
      });
      await JsEngine().init();
      final manager = ComicSourceManager();
      await manager.init();
      final original = script('1.0.0');
      final source = await ComicSourceParser().createAndParse(
        original,
        'fixture.js',
      );
      manager.add(source);
      JsEngine().runCode('ComicSource.sources.fixture.session = 42');
      final data = File('${dir.path}/comic_source/fixture.data');
      await data.writeAsString('{"settings":{"example":1}}');
      const entry = SourceEntry(
        name: 'Test source',
        key: 'fixture',
        version: '1.2.0',
        url: 'https://example.org/source.js',
      );
      var dataChanges = 0;
      manager.addListener(() => dataChanges++);
      manager.updateAvailableUpdates([entry]);
      expect(
        dataChanges,
        0,
        reason: 'A catalog check must not trigger data sync',
      );
      final file = File(source.filePath);
      for (final broken in [
        '<html>',
        script('1.0.1'),
        script('2.0.0', key: 'other'),
      ]) {
        await expectLater(
          manager.replace(manager.find('fixture')!, broken, entry),
          throwsA(isA<ComicSourceParseException>()),
        );
        expect(await file.readAsString(), original);
        expect(manager.find('fixture')?.version, '1.0.0');
        expect(manager.find('other'), isNull);
        expect(manager.availableUpdates['fixture'], entry);
        expect(
          JsEngine().runCode('ComicSource.sources.fixture.version'),
          '1.0.0',
        );
      }
      // Failure after JS registration must also restore the old runtime.
      final invalid = script(
        '1.2.0',
      ).replaceFirst('comic = {}', 'comic = {idMatch: "["}');
      await expectLater(
        manager.replace(manager.find('fixture')!, invalid, entry),
        throwsA(anything),
      );
      expect(
        JsEngine().runCode('ComicSource.sources.fixture.version'),
        '1.0.0',
      );
      expect(await file.readAsString(), original);
      expect(manager.find('fixture'), same(source));
      expect(JsEngine().runCode('ComicSource.sources.fixture.session'), 42);
      expect(dataChanges, 0);
      await manager.replace(manager.find('fixture')!, script('1.2.0'), entry);
      expect(dataChanges, 1);
      expect(manager.availableUpdates, isEmpty);
      expect(manager.find('fixture')?.data['settings']['example'], 1);
      expect(await file.readAsString(), script('1.2.0'));
      expect(await File('${file.path}.tmp').exists(), isFalse);
      await manager.reload();
      expect(manager.find('fixture')?.version, '1.2.0');
      expect(
        JsEngine().runCode('ComicSource.sources.fixture.version'),
        '1.2.0',
      );
    },
  );
}
