import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/network/images.dart';

class _Cache extends Fake implements CacheManager {
  _Cache(this.file);
  final File file;
  final deleted = <String>[];

  @override
  Future<File?> findCache(String key) async => file;

  @override
  Future<void> delete(String key) async => deleted.add(key);
}

class _Source extends Fake implements ComicSource {
  @override
  String get key => 'test';
  @override
  Map<String, dynamic> Function(String) get getThumbnailLoadingConfig =>
      (_) => throw StateError('fetch from source');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Cache cache;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('thumbnail-');
    cache = _Cache(File('${dir.path}/cover'));
    CacheManager.instance = cache;
    ComicSourceManager().add(_Source());
    addTearDown(() async {
      ComicSourceManager().remove('test');
      CacheManager.instance = null;
      await dir.delete(recursive: true);
    });
  });
  test('cached cover ends the stream without hitting the source', () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lX0AAAAASUVORK5CYII=',
    );
    await cache.file.writeAsBytes(png);
    final result = await ImageDownloader.loadThumbnail(
      'cover',
      'test',
      '42',
    ).single;
    expect(result.imageBytes, png);
    expect(cache.deleted, isEmpty);
  });
  test('a cached error page is evicted before the source runs', () async {
    await cache.file.writeAsString('<html>upstream unavailable</html>');
    await expectLater(
      ImageDownloader.loadThumbnail('cover', 'test', '42').first,
      throwsStateError,
    );
    expect(cache.deleted, ['cover@test@42']);
  });
}
