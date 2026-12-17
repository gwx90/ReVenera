import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a fresh install includes both independent catalog indexes', () async {
    expect(BuiltInCatalog.values.map((e) => e.url), [
      officialCatalog,
      communityCatalog,
    ]);
    expect(BuiltInCatalog.forUrl(officialMirror), BuiltInCatalog.original);
    expect(BuiltInCatalog.forUrl('https://example.org/index.json'), isNull);
    final shared = <SourceEntry>[];
    for (final catalog in BuiltInCatalog.values) {
      final raw = await rootBundle.loadString(catalog.asset);
      final entries = parseSourceCatalog(catalog.url, raw);
      expect(entries, isNotEmpty);
      expect(entries.length, (jsonDecode(raw) as List).length);
      expect(
        entries.every((entry) => Uri.parse(entry.url).scheme == 'https'),
        isTrue,
      );
      shared.add(entries.singleWhere((e) => e.key == 'copy_manga'));
    }
    expect(shared.first.url, contains('venera-app/venera-configs'));
    expect(shared.last.url, contains('Souitou-iop/venerax-configs-enhanced'));
  });

  const custom = 'https://example.org/sub/index.json?ref=stable';
  const item = {'key': 'one', 'name': 'Example', 'version': '1.2.3'};
  List<SourceEntry> parse(List<Object> items, [String base = custom]) =>
      parseSourceCatalog(base, jsonEncode(items));

  test(
    'resolves scripts relative to the loaded catalog, preserving pinned URLs',
    () {
      const pinned = 'https://cdn.example.org/library@v1/custom.js?v=3';
      final entries = parse([
        {...item, 'fileName': 'scripts/one.js'},
        {...item, 'key': 'two', 'filename': 'two.js'},
        {...item, 'key': 'three', 'url': pinned, 'fileName': 'old.js'},
      ]);
      expect(entries.map((e) => e.url), [
        'https://example.org/sub/scripts/one.js',
        'https://example.org/sub/two.js',
        pinned,
      ]);
      expect(sourceFileName(pinned), 'custom.js');
      expect(
        () => sourceFileName('https://example.org/foo/%2Ftmp%2Ffile.js'),
        throwsFormatException,
      );
    },
  );

  test(
    'invalid records cannot break a valid directory or supply non-web scripts',
    () {
      final valid = {...item, 'fileName': 'one.js'};
      expect(
        parse([
          {},
          'bad',
          {...valid, 'version': 'abc'},
          {...item, 'url': 'file:///other.js'},
          valid,
        ]).single.key,
        'one',
      );
      expect(() => parse([{}]), throwsFormatException);
      expect(() => parse([valid, valid]), throwsFormatException);
      expect(() => parseSourceCatalog(custom, '{}'), throwsFormatException);
      expect(parse([]), isEmpty);
    },
  );

  test('only plain default repository scripts can use the official mirror', () {
    final base = Uri.parse(officialCatalog).resolve('.');
    expect(
      officialScriptMirror('${base}one.js'),
      Uri.parse(officialMirror).resolve('one.js').toString(),
    );
    expect(officialScriptMirror('$base../one.js'), isNull);
    expect(officialScriptMirror('${base}one.js?rev=1'), isNull);
    expect(officialScriptMirror('https://example.org/one.js'), isNull);
    expect(
      () => parse([
        {...item, 'fileName': '//example.net/other.js'},
      ]),
      throwsFormatException,
    );
  });

  test('only the default repository uses its alternate mirror', () async {
    final calls = <String>[];
    Future<String> fetch(String url) async {
      calls.add(url);
      if (url == officialMirror) {
        return jsonEncode([
          {...item, 'fileName': 'one.js'},
        ]);
      }
      throw Exception('offline');
    }

    final entries = await loadSourceCatalog(officialCatalog, fetch);
    expect(calls, [officialCatalog, officialMirror]);
    expect(
      entries.single.url,
      Uri.parse(officialMirror).resolve('one.js').toString(),
    );
    calls.clear();
    await expectLater(loadSourceCatalog(custom, fetch), throwsException);
    expect(calls, [custom]);
  });

  test(
    'upstream version corrections never override other catalogs or later releases',
    () {
      final entry = {
        ...item,
        'key': 'lanraragi',
        'fileName': 'lanraragi.js',
        'version': '1.1.0',
      };
      expect(parse([entry], officialCatalog).single.version, '1.2.0');
      expect(parse([entry]).single.version, '1.1.0');
      expect(
        parse([
          {...entry, 'version': '1.3.1'},
        ], officialCatalog).single.version,
        '1.3.1',
      );
    },
  );
}
