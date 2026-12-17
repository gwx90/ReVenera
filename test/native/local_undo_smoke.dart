// Run with the native QuickJS setup used by removal_smoke.dart.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/utils/data_sync.dart';

class _Offline extends Fake implements DataSync {
  @override
  Future<Res<bool>> uploadData() async => const Res(true);
}

class _Downloading extends Fake implements DownloadTask {
  @override
  final String path;
  @override
  String get id => 'another-download';
  @override
  ComicType get comicType => ComicType.local;

  _Downloading(this.path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  final local = App.local;
  const type = ComicType.local;
  setUpAll(() async {
    sandbox = await Directory.systemTemp.createTemp('revenera-local-undo-');
    App.dataPath = App.cachePath = sandbox.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => sandbox.path,
        );
    await appdata.init();
    await App.favorites.init();
    await JsEngine().init();
    await ComicSourceManager().init();
    await App.history.init();
    await local.init();
    DataSync.instance = _Offline();
    expect(local.path, '${sandbox.path}/local');
  });
  tearDownAll(() async {
    local.dispose();
    App.history.close();
    App.favorites.close();
    JsEngine().dispose();
    await sandbox.delete(recursive: true);
  });

  Future<LocalComic> add(
    String id, {
    String? directory,
    List<String>? ids,
  }) async {
    final comic = LocalComic(
      id: id,
      title: 'Book $id',
      subtitle: 'Author',
      tags: ['tag'],
      directory: directory ?? id,
      chapters: ids == null
          ? null
          : ComicChapters.grouped({
              'Group': {for (final c in ids) c: 'Part $c'},
            }),
      cover: 'cover.jpg',
      comicType: type,
      downloadedChapters: [...?ids],
      createdAt: DateTime(2025),
    );
    await local.add(comic);
    return comic;
  }

  File page(LocalComic comic, [String? chapter]) {
    final subdir = chapter == null
        ? ''
        : '/${LocalManager.getChapterDirectoryName(chapter)}';
    return File('${comic.baseDir}$subdir/page.jpg')
      ..createSync(recursive: true);
  }

  test(
    'a batch restores one complete book and expires only its sibling',
    () async {
      final a = await add('a', ids: ['1', '2']);
      final b = await add('b', directory: '${local.path}/b');
      final kept = page(a, '1');
      final removed = page(b);
      App.history.addHistory(
        History.fromModel(model: a, ep: 2, page: 17, group: 1),
      );
      for (final folder in ['F1', 'F2']) {
        App.favorites.createFolder(folder);
        App.favorites.addComic(
          folder,
          FavoriteItem(
            id: a.id,
            name: a.title,
            coverPath: a.cover,
            author: a.subtitle,
            type: type,
            tags: a.tags,
          ),
        );
      }
      final actions = local.removeForUndo(
        [a, b],
        removeFiles: true,
        removeRelated: true,
      );
      expect(actions, hasLength(2));
      expect(local.find('a', type), isNull);
      expect(local.find('b', type), isNull);
      expect(App.history.find('a', type), isNull);
      expect(App.favorites.find('a', type), isEmpty);
      expect(kept.existsSync() && removed.existsSync(), isTrue);
      a.downloadedChapters.clear();
      actions.first.restore();
      actions.last.expire?.call();
      final restored = local.find('a', type)!;
      expect(restored.chapters!.toJson(), a.chapters!.toJson());
      expect(restored.downloadedChapters, ['1', '2']);
      expect(restored.createdAt, a.createdAt);
      expect(restored.tags, a.tags);
      expect(App.history.find('a', type)?.group, 1);
      expect(App.history.find('a', type)?.page, 17);
      expect(App.favorites.find('a', type), unorderedEquals(['F1', 'F2']));
      expect(kept.existsSync(), isTrue);
      expect(removed.existsSync(), isFalse);
      expect(local.find('b', type), isNull);
    },
  );

  test(
    'a shared cover survives the window and expires once for all folders',
    () async {
      final book = await add('multi');
      for (final folder in ['One', 'Two']) {
        App.favorites.createFolder(folder);
        App.favorites.addComic(
          folder,
          FavoriteItem(
            id: book.id,
            name: book.title,
            coverPath: book.cover,
            author: book.subtitle,
            type: type,
            tags: [],
          ),
        );
      }
      final cover = File('${sandbox.path}/favorite_cover/${'multi0'.hashCode}')
        ..createSync(recursive: true);
      final action = local
          .removeForUndo([book], removeFiles: false, removeRelated: true)
          .single;
      expect(cover.existsSync(), isTrue);
      action.expire?.call();
      for (var i = 0; i < 30 && cover.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await cover.exists(), isFalse);
    },
  );

  test(
    'active downloads protect reused paths even before registration',
    () async {
      final book = await add('download');
      final file = page(book);
      final action = local
          .removeForUndo([book], removeFiles: true, removeRelated: false)
          .single;
      local.downloadingTasks.add(_Downloading(book.baseDir));
      addTearDown(local.downloadingTasks.clear);
      action.expire?.call();
      expect(file.existsSync(), isTrue);
    },
  );

  test(
    'opt-outs keep files and history and undo respects newer reads',
    () async {
      final book = await add('opt-out');
      final file = page(book);
      App.history.addHistory(History.fromModel(model: book, ep: 1, page: 1));
      local
          .removeForUndo([book], removeFiles: false, removeRelated: false)
          .single
          .expire
          ?.call();
      expect(file.existsSync(), isTrue);
      expect(App.history.find(book.id, type)?.page, 1);
      await local.add(book);
      final action = local
          .removeForUndo([book], removeFiles: false, removeRelated: true)
          .single;
      App.history.addHistory(History.fromModel(model: book, ep: 1, page: 9));
      action.restore();
      expect(App.history.find(book.id, type)?.page, 9);
    },
  );

  test(
    'undo and expiry protect a replacement ID and reused directory',
    () async {
      final a = await add('old');
      final b = await add('other');
      final shared = page(b);
      final actions = local.removeForUndo(
        [a, b],
        removeFiles: true,
        removeRelated: false,
      );
      await add(a.id, directory: 'new');
      await add('reuse', directory: b.baseDir);
      actions.first.restore();
      actions.last.expire?.call();
      expect(local.find(a.id, type)?.directory, 'new');
      expect(shared.existsSync(), isTrue);
    },
  );

  test(
    'an earlier expiry cannot consume a newer removal of the same folder',
    () async {
      final book = await add('first-import');
      final file = page(book);
      final first = local
          .removeForUndo([book], removeFiles: true, removeRelated: false)
          .single;
      final newer = await add('second-import', directory: book.baseDir);
      final second = local
          .removeForUndo([newer], removeFiles: false, removeRelated: false)
          .single;
      first.expire?.call();
      second.restore();
      expect(file.existsSync(), isTrue);
      expect(local.find(newer.id, type)?.directory, book.baseDir);
    },
  );

  test(
    'a new import cannot receive the previous book’s removed chapters',
    () async {
      final book = await add('same', ids: ['1', '2']);
      final file = page(book, '2');
      final actions = local.removeChaptersForUndo(book, ['1', '2']);
      await add('same', ids: ['new']);
      actions.first.restore();
      actions.last.expire?.call();
      expect(local.find(book.id, type)?.downloadedChapters, ['new']);
      expect(file.existsSync(), isTrue);
    },
  );

  test(
    'chapters undo independently in selection order, including the last one',
    () async {
      final book = await add('parts', ids: ['1', '2', '3:4']);
      final kept = page(book, '1');
      final removed = page(book, '3:4');
      final actions = local.removeChaptersForUndo(book, [
        '3:4',
        '1',
        '1',
        'missing',
        '2',
      ]);
      expect(actions, hasLength(3));
      expect(local.find(book.id, type), isNull);
      expect(removed.existsSync(), isTrue);
      actions.last.restore();
      expect(local.find(book.id, type)?.downloadedChapters, ['2']);
      actions[1].restore();
      actions.first.expire?.call();
      final current = local.find(book.id, type)!;
      expect(current.downloadedChapters, ['1', '2']);
      expect(current.chapters!.toJson(), book.chapters!.toJson());
      expect(kept.existsSync(), isTrue);
      expect(removed.existsSync(), isFalse);
      expect(book.downloadedChapters, ['1', '2', '3:4']);
    },
  );

  test(
    'partial removal preserves re-downloaded and aliased chapter paths',
    () async {
      final book = await add('partial', ids: ['a/b', 'a_b', 'c']);
      final alias = page(book, 'a_b');
      final fresh = page(book, 'c');
      final actions = local.removeChaptersForUndo(book, ['a/b', 'c']);
      expect(local.find(book.id, type)?.downloadedChapters, ['a_b']);
      await add(book.id, ids: ['c']);
      for (final action in actions) {
        action.expire?.call();
      }
      expect(alias.existsSync(), isTrue);
      expect(fresh.existsSync(), isTrue);
    },
  );

  test(
    'external, traversing, and symlinked paths never grant ownership',
    () async {
      final external = await add(
        'external',
        directory: '${sandbox.path}/outside',
        ids: ['x'],
      );
      final outside = page(external, 'x');
      local.removeChaptersForUndo(external, ['x']).single.expire?.call();
      expect(outside.existsSync(), isTrue);
      await local.add(external);
      final parent = await add('parent', directory: '..');
      final link = await add('link', ids: ['x']);
      await Link(link.baseDir).create(external.baseDir);
      local.removeChaptersForUndo(link, ['x']).single.expire?.call();
      await local.add(link);
      final dot = await add('dot', ids: ['..']);
      final sentinel = page(dot);
      local.removeChaptersForUndo(dot, ['..']).single.expire?.call();
      for (final action in local.removeForUndo(
        [external, parent, link],
        removeFiles: true,
        removeRelated: false,
      )) {
        action.expire?.call();
      }
      expect(sentinel.existsSync(), isTrue);
      expect(Link(link.baseDir).existsSync(), isTrue);
      expect(outside.existsSync(), isTrue);
    },
  );
}
