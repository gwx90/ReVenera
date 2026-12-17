import 'dart:convert';

import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/download.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/io.dart';

import 'app.dart';
import 'history.dart';
import 'undo_action.dart';

class LocalComic with HistoryMixin implements Comic {
  @override
  final String id;

  @override
  final String title;

  @override
  final String subtitle;

  @override
  final List<String> tags;

  /// The name of the directory where the comic is stored
  final String directory;

  /// key: chapter id, value: chapter title
  ///
  /// chapter id is the name of the directory in `LocalManager.path/$directory`
  final ComicChapters? chapters;

  bool get hasChapters => chapters != null;

  /// relative path to the cover image
  @override
  final String cover;

  final ComicType comicType;

  final List<String> downloadedChapters;

  final DateTime createdAt;

  const LocalComic({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tags,
    required this.directory,
    required this.chapters,
    required this.cover,
    required this.comicType,
    required this.downloadedChapters,
    required this.createdAt,
  });

  LocalComic.fromRow(Row row)
      : id = row[0] as String,
        title = row[1] as String,
        subtitle = row[2] as String,
        tags = List.from(jsonDecode(row[3] as String)),
        directory = row[4] as String,
        chapters = ComicChapters.fromJsonOrNull(jsonDecode(row[5] as String)),
        cover = row[6] as String,
        comicType = ComicType(row[7] as int),
        downloadedChapters = List.from(jsonDecode(row[8] as String)),
        createdAt = DateTime.fromMillisecondsSinceEpoch(row[9] as int);

  File get coverFile => File(FilePath.join(
        baseDir,
        cover,
      ));

  String get baseDir => LocalManager()._baseDir(directory);

  @override
  String get description => "";

  @override
  String get sourceKey =>
      comicType == ComicType.local ? "local" : comicType.sourceKey;

  @override
  Map<String, dynamic> toJson() {
    return {
      "title": title,
      "cover": cover,
      "id": id,
      "subTitle": subtitle,
      "tags": tags,
      "description": description,
      "sourceKey": sourceKey,
      "chapters": chapters?.toJson(),
    };
  }

  @override
  int? get maxPage => null;

  void read() {
    var history = HistoryManager().find(id, comicType);
    int? firstDownloadedChapter;
    int? firstDownloadedChapterGroup;
    if (downloadedChapters.isNotEmpty && chapters != null) {
      final chapters = this.chapters!;
      if (chapters.isGrouped) {
        for (int i=0; i<chapters.groupCount; i++) {
          var group = chapters.getGroupByIndex(i);
          var keys = group.keys.toList();
          for (int j=0; j<keys.length; j++) {
            var chapterId = keys[j];
            if (downloadedChapters.contains(chapterId)) {
              firstDownloadedChapter = j + 1;
              firstDownloadedChapterGroup = i + 1;
              break;
            }
          }
        }
      } else {
        var keys = chapters.allChapters.keys;
        for (int i = 0; i < keys.length; i++) {
          if (downloadedChapters.contains(keys.elementAt(i))) {
            firstDownloadedChapter = i + 1;
            break;
          }
        }
      }
    }
    App.rootContext.to(
      () => Reader(
        type: comicType,
        cid: id,
        name: title,
        chapters: chapters,
        initialChapter: history?.ep ?? firstDownloadedChapter,
        initialPage: history?.page,
        initialChapterGroup: history?.group ?? firstDownloadedChapterGroup,
        history: history ??
            History.fromModel(
              model: this,
              ep: 0,
              page: 0,
            ),
        author: subtitle,
        tags: tags,
      )
    );
  }

  @override
  HistoryType get historyType => comicType;

  @override
  String? get subTitle => subtitle;

  @override
  String? get language => null;

  @override
  String? get favoriteId => null;

  @override
  double? get stars => null;
}

class LocalManager with ChangeNotifier {
  static LocalManager? _instance;

  LocalManager._();

  factory LocalManager() {
    return _instance ??= LocalManager._();
  }

  late Database _db;

  // The actual row snapshots distinguish successive removals of the same ID.
  final _pending = <({LocalComic book, String? chapter})>{};

  /// path to the directory where all the comics are stored
  late String path;

  Directory get directory => Directory(path);

  String _baseDir(String name) => name.contains('/') || name.contains('\\')
      ? name
      : FilePath.join(path, name);

  void _checkNoMedia() {
    if (App.isAndroid) {
      var file = File(FilePath.join(path, '.nomedia'));
      if (!file.existsSync()) {
        file.createSync();
      }
    }
  }

  // return error message if failed
  Future<String?> setNewPath(String newPath) async {
    var newDir = Directory(newPath);
    if (!await newDir.exists()) {
      return "Directory does not exist";
    }
    if (!await newDir.list().isEmpty) {
      return "Directory is not empty";
    }
    try {
      await copyDirectoryIsolate(
        directory,
        newDir,
      );
      await File(FilePath.join(App.dataPath, 'local_path'))
          .writeAsString(newPath);
    } catch (e, s) {
      Log.error("IO", e, s);
      return e.toString();
    }
    await directory.deleteContents(recursive: true);
    path = newPath;
    _checkNoMedia();
    return null;
  }

  Future<String> findDefaultPath() async {
    if (App.isAndroid) {
      var external = await getExternalStorageDirectories();
      if (external != null && external.isNotEmpty) {
        return FilePath.join(external.first.path, 'local');
      } else {
        return FilePath.join(App.dataPath, 'local');
      }
    } else if (App.isIOS) {
      var oldPath = FilePath.join(App.dataPath, 'local');
      if (Directory(oldPath).existsSync() &&
          Directory(oldPath).listSync().isNotEmpty) {
        return oldPath;
      } else {
        var directory = await getApplicationDocumentsDirectory();
        return FilePath.join(directory.path, 'local');
      }
    } else {
      return FilePath.join(App.dataPath, 'local');
    }
  }

  Future<void> _checkPathValidation() async {
    var testFile = File(FilePath.join(path, 'venera_test'));
    try {
      testFile.createSync();
      testFile.deleteSync();
    } catch (e) {
      Log.error("IO",
          "Failed to create test file in local path: $e\nUsing default path instead.");
      path = await findDefaultPath();
    }
  }

  Future<void> init() async {
    _db = sqlite3.open(
      '${App.dataPath}/local.db',
    );
    _db.execute('''
      CREATE TABLE IF NOT EXISTS comics (
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL,
        tags TEXT NOT NULL,
        directory TEXT NOT NULL,
        chapters TEXT NOT NULL,
        cover TEXT NOT NULL,
        comic_type INTEGER NOT NULL,
        downloadedChapters TEXT NOT NULL,
        created_at INTEGER,
        PRIMARY KEY (id, comic_type)
      );
    ''');
    if (File(FilePath.join(App.dataPath, 'local_path')).existsSync()) {
      path = File(FilePath.join(App.dataPath, 'local_path')).readAsStringSync();
      if (!directory.existsSync()) {
        path = await findDefaultPath();
      }
    } else {
      path = await findDefaultPath();
    }
    try {
      if (!directory.existsSync()) {
        await directory.create();
      }
    } catch (e, s) {
      Log.error("IO", "Failed to create local folder: $e", s);
    }
    _checkPathValidation();
    _checkNoMedia();
    await ComicSourceManager().ensureInit();
    restoreDownloadingTasks();
  }

  String findValidId(ComicType type) {
    final res = _db.select(
      '''
      SELECT id FROM comics WHERE comic_type = ?
      ORDER BY CAST(id AS INTEGER) DESC
      LIMIT 1;
      ''',
      [type.value],
    );
    var next = res.isEmpty ? 1 : int.parse(res.first[0]) + 1;
    while (_pending.any((e) => e.book.comicType == type && e.book.id == '$next')) {
      next++;
    }
    return '$next';
  }

  Future<void> add(LocalComic comic, [String? id]) async {
    final key = id ?? comic.id;
    final old = find(key, comic.comicType);
    final downloaded = [...comic.downloadedChapters, ...?old?.downloadedChapters];
    _writeComic(comic, key, downloaded);
    // A re-import can itself be removed before the older timer fires. A
    // database check at expiry alone would then miss the new owner.
    if (_pending.isNotEmpty) {
      final addedPath = _resolvedPath(comic.baseDir);
      _pending.removeWhere((entry) {
        final book = entry.book;
        if (book.id == key && book.comicType == comic.comicType) {
          return old == null || !_sameImport(book, comic) ||
              downloaded.contains(entry.chapter);
        }
        return _overlaps(addedPath, _resolvedPath(book.baseDir));
      });
    }
    notifyListeners();
  }

  void _writeComic(LocalComic comic, String id, List<String> downloaded) {
    _db.execute(
      'INSERT OR REPLACE INTO comics VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
      [
        id,
        comic.title,
        comic.subtitle,
        jsonEncode(comic.tags),
        comic.directory,
        jsonEncode(comic.chapters),
        comic.cover,
        comic.comicType.value,
        jsonEncode(downloaded),
        comic.createdAt.millisecondsSinceEpoch,
      ],
    );
  }

  void remove(String id, ComicType comicType) async {
    _db.execute(
      'DELETE FROM comics WHERE id = ? AND comic_type = ?;',
      [id, comicType.value],
    );
    notifyListeners();
  }

  void removeComic(LocalComic comic) {
    remove(comic.id, comic.comicType);
    notifyListeners();
  }

  List<LocalComic> getComics(LocalSortType sortType) {
    var res = _db.select('''
      SELECT * FROM comics
      ORDER BY
        ${sortType.value == 'name' ? 'title' : 'created_at'}
        ${sortType.value == 'time_asc' ? 'ASC' : 'DESC'}
      ;
    ''');
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  LocalComic? find(String id, ComicType comicType) {
    final res = _db.select(
      'SELECT * FROM comics WHERE id = ? AND comic_type = ?;',
      [id, comicType.value],
    );
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  @override
  void dispose() {
    super.dispose();
    _db.dispose();
  }

  bool contains(String id, ComicType type) => _db.select(
    'SELECT 1 FROM comics WHERE id = ? AND comic_type = ? LIMIT 1',
    [id, type.value],
  ).isNotEmpty;

  int get count {
    final res = _db.select('''
      SELECT COUNT(*) FROM comics;
    ''');
    return res.first[0] as int;
  }

  LocalComic? findByName(String name) {
    final res = _db.select('''
      SELECT * FROM comics
      WHERE title = ? OR directory = ?;
    ''', [name, name]);
    if (res.isEmpty) {
      return null;
    }
    return LocalComic.fromRow(res.first);
  }

  List<LocalComic> search(String keyword) {
    final res = _db.select('''
      SELECT * FROM comics
      WHERE title LIKE ? OR tags LIKE ? OR subtitle LIKE ?
      ORDER BY created_at DESC;
    ''', ['%$keyword%', '%$keyword%', '%$keyword%']);
    return res.map((row) => LocalComic.fromRow(row)).toList();
  }

  Future<List<String>> getImages(String id, ComicType type, Object ep) async {
    if (ep is! String && ep is! int) {
      throw "Invalid ep";
    }
    var comic = find(id, type) ?? (throw "Comic Not Found");
    var directory = Directory(comic.baseDir);
    if (comic.hasChapters) {
      var cid =
          ep is int ? comic.chapters!.ids.elementAt(ep - 1) : (ep as String);
      cid = getChapterDirectoryName(cid);
      directory = Directory(FilePath.join(directory.path, cid));
    }
    var files = <File>[];
    await for (var entity in directory.list()) {
      if (entity is File) {
        // Do not exclude comic.cover, since it may be the first page of the chapter.
        // A file with name starting with 'cover.' is not a comic page.
        if (entity.name.startsWith('cover.')) {
          continue;
        }
        //Hidden file in some file system
        if (entity.name.startsWith('.')) {
          continue;
        }
        files.add(entity);
      }
    }
    files.sort((a, b) {
      var ai = int.tryParse(a.name.split('.').first);
      var bi = int.tryParse(b.name.split('.').first);
      if (ai != null && bi != null) {
        return ai.compareTo(bi);
      }
      return a.name.compareTo(b.name);
    });
    return files.map((e) => "file://${e.path}").toList();
  }

  bool isDownloaded(String id, ComicType type,
      [int? ep, ComicChapters? chapters]) {
    var comic = find(id, type);
    if (comic == null) return false;
    if (comic.chapters == null || ep == null) return true;
    if (chapters != null) {
      if (comic.chapters?.length != chapters.length) {
        // update
        add(LocalComic(
          id: comic.id,
          title: comic.title,
          subtitle: comic.subtitle,
          tags: comic.tags,
          directory: comic.directory,
          chapters: chapters,
          cover: comic.cover,
          comicType: comic.comicType,
          downloadedChapters: comic.downloadedChapters,
          createdAt: comic.createdAt,
        ));
      }
    }
    return comic.downloadedChapters
        .contains((chapters ?? comic.chapters)!.ids.elementAtOrNull(ep - 1));
  }

  List<DownloadTask> downloadingTasks = [];

  bool isDownloading(String id, ComicType type) {
    return downloadingTasks
        .any((element) => element.id == id && element.comicType == type);
  }

  Future<Directory> findValidDirectory(
      String id, ComicType type, String name) async {
    var comic = find(id, type);
    if (comic != null) {
      return Directory(FilePath.join(path, comic.directory));
    }
    const comicDirectoryMaxLength = 80;
    if (name.length > comicDirectoryMaxLength) {
      name = name.substring(0, comicDirectoryMaxLength);
    }
    var dir = findValidDirectoryName(path, name);
    return Directory(FilePath.join(path, dir)).create().then((value) => value);
  }

  void completeTask(DownloadTask task) {
    add(task.toLocalComic());
    downloadingTasks.remove(task);
    notifyListeners();
    saveCurrentDownloadingTasks();
    downloadingTasks.firstOrNull?.resume();
  }

  void removeTask(DownloadTask task) {
    downloadingTasks.remove(task);
    notifyListeners();
    saveCurrentDownloadingTasks();
  }

  void moveToFirst(DownloadTask task) {
    if (downloadingTasks.first != task) {
      var shouldResume = !downloadingTasks.first.isPaused;
      downloadingTasks.first.pause();
      downloadingTasks.remove(task);
      downloadingTasks.insert(0, task);
      notifyListeners();
      saveCurrentDownloadingTasks();
      if (shouldResume) {
        downloadingTasks.first.resume();
      }
    }
  }

  Future<void> saveCurrentDownloadingTasks() async {
    var tasks = downloadingTasks.map((e) => e.toJson()).toList();
    await File(FilePath.join(App.dataPath, 'downloading_tasks.json'))
        .writeAsString(jsonEncode(tasks));
  }

  void restoreDownloadingTasks() {
    var file = File(FilePath.join(App.dataPath, 'downloading_tasks.json'));
    if (file.existsSync()) {
      try {
        var tasks = jsonDecode(file.readAsStringSync());
        for (var e in tasks) {
          var task = DownloadTask.fromJson(e);
          if (task != null) {
            downloadingTasks.add(task);
          }
        }
      } catch (e) {
        file.delete();
        Log.error("LocalManager", "Failed to restore downloading tasks: $e");
      }
    }
  }

  void addTask(DownloadTask task) {
    downloadingTasks.add(task);
    notifyListeners();
    saveCurrentDownloadingTasks();
    downloadingTasks.first.resume();
  }

  // IDs can be reassigned between opening the dialog and confirming removal.
  bool _sameImport(LocalComic a, LocalComic b) =>
      a.directory == b.directory &&
      a.createdAt.millisecondsSinceEpoch == b.createdAt.millisecondsSinceEpoch;

  UndoAction _undo(LocalComic book, void Function() restore,
      {String? chapter, void Function()? expire}) {
    final entry = (book: book, chapter: chapter);
    _pending.add(entry);
    return UndoAction(() {
      if (_pending.remove(entry)) restore();
    }, expire: () {
      if (_pending.remove(entry)) expire?.call();
    });
  }

  List<UndoAction> removeForUndo(
    List<LocalComic> comics, {
    required bool removeFiles,
    required bool removeRelated,
  }) {
    final removed = <ComicID, LocalComic>{};
    for (final selected in comics) {
      final current = find(selected.id, selected.comicType);
      if (current != null && _sameImport(current, selected)) {
        removed[ComicID(current.comicType, current.id)] = current;
      }
    }
    if (removed.isEmpty) return [];
    final cleanup = {
      if (removeFiles)
        for (final entry in removed.entries)
          entry.key: _fileCleanup(entry.value),
    };
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (final key in removed.keys) {
        _db.execute(
          'DELETE FROM comics WHERE id = ? AND comic_type = ?;',
          [key.id, key.type.value],
        );
      }
      _db.execute('COMMIT;');
    } catch (e, s) {
      _db.execute('ROLLBACK;');
      Log.error("LocalManager", "Failed to batch delete comics: $e", s);
      return [];
    }

    final history = <ComicID, History>{};
    if (removeRelated) {
      for (final item in App.history.getAll()) {
        final key = ComicID(item.type, item.id);
        if (removed.containsKey(key)) history[key] = item;
      }
      App.history.batchDeleteHistories(history.keys.toList());
    }
    final actions = <UndoAction>[];
    for (final entry in removed.entries) {
      final key = entry.key;
      final book = entry.value;
      final progress = history[key];
      final favorites = <UndoAction>[
        if (removeRelated)
          for (final folder in App.favorites.find(key.id, key.type))
            ?App.favorites.removeForUndo(folder, key.id, key.type),
      ];
      final deleteFiles = cleanup[key];
      actions.add(_undo(book, () {
        if (contains(key.id, key.type)) return;
        _writeComic(book, key.id, book.downloadedChapters);
        if (progress != null) App.history.restoreIfAbsent(progress);
        for (final favorite in favorites) {
          favorite.restore();
        }
        notifyListeners();
      }, expire: () {
        if (contains(key.id, key.type)) return;
        deleteFiles?.call();
        // Every folder's expiry deletes the same shared cover.
        favorites.lastOrNull?.expire?.call();
      }));
    }
    notifyListeners();
    return actions;
  }

  List<UndoAction> removeChaptersForUndo(LocalComic comic, List<String> chapters) {
    final book = find(comic.id, comic.comicType);
    if (book == null || !_sameImport(book, comic) || !book.hasChapters) return [];
    final downloaded = book.downloadedChapters.toSet();
    final removed = chapters.where(downloaded.contains).toSet();
    if (removed.isEmpty) return [];
    final remaining = book.downloadedChapters.where((id) => !removed.contains(id)).toList();
    if (remaining.isEmpty) {
      _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;',
          [book.id, book.comicType.value]);
    } else {
      _writeComic(book, book.id, remaining);
    }
    final actions = <UndoAction>[];
    for (final chapter in removed) {
      actions.add(_undo(book, () {
        final current = find(book.id, book.comicType);
        if (current == null ? remaining.isNotEmpty : !_sameImport(current, book)) return;
        final ids = current?.downloadedChapters.toSet() ?? <String>{};
        if (!ids.add(chapter)) return;
        // Merge just this chapter, retaining downloads made after removal.
        final restored = [...book.downloadedChapters.where(ids.remove), ...ids];
        _writeComic(current ?? book, book.id, restored);
        notifyListeners();
      }, chapter: chapter, expire: _fileCleanup(book, chapter)));
    }
    notifyListeners();
    return actions;
  }

  // Copied imports can have absolute paths. Only direct, real children of
  // the managed library (and their own chapter folders) are ours to remove.
  (String, DateTime)? _ownedDirectory(LocalComic book, String? chapterDir) {
    if (!p.isAbsolute(path) || !p.equals(p.dirname(book.baseDir), path) ||
        p.split(book.baseDir).contains('..')) {
      return null;
    }
    try {
      var parent = directory.resolveSymbolicLinksSync();
      for (final child in [
        p.normalize(book.baseDir),
        if (chapterDir != null) p.join(book.baseDir, chapterDir),
      ]) {
        if (FileSystemEntity.typeSync(child, followLinks: false) !=
            FileSystemEntityType.directory) {
          return null;
        }
        final resolved = Directory(child).resolveSymbolicLinksSync();
        if (p.equals(parent, resolved) || !p.equals(parent, p.dirname(resolved))) {
          return null;
        }
        parent = resolved;
      }
      return (parent, FileStat.statSync(parent).changed);
    } on FileSystemException {
      return null;
    }
  }

  String _resolvedPath(String value) {
    if (p.isAbsolute(value)) {
      try {
        return Directory(value).resolveSymbolicLinksSync().toLowerCase();
      } on FileSystemException {
        // The directory may not exist yet.
      }
    }
    return p.normalize(value).toLowerCase();
  }

  bool _overlaps(String a, String b) =>
      p.equals(a, b) || p.isWithin(a, b) || p.isWithin(b, a);

  bool _inUse(LocalComic book, String target) {
    if (isDownloading(book.id, book.comicType) ||
        downloadingTasks.any((task) =>
            task.path != null && _overlaps(target, _resolvedPath(task.path!)))) {
      return true;
    }
    return _db.select(
      'SELECT directory FROM comics WHERE id != ? OR comic_type != ?',
      [book.id, book.comicType.value],
    ).any((row) => _overlaps(target, _resolvedPath(_baseDir(row[0] as String))));
  }

  void Function()? _fileCleanup(LocalComic book, [String? chapter]) {
    final name = chapter == null ? null : getChapterDirectoryName(chapter);
    bool sharesFolder(String id) =>
        getChapterDirectoryName(id).toLowerCase() == name?.toLowerCase();
    if (name != null && book.downloadedChapters.any((id) => id != chapter && sharesFolder(id))) {
      return null;
    }
    final original = _ownedDirectory(book, name);
    if (original == null || _inUse(book, original.$1.toLowerCase())) return null;
    return () {
      final current = find(book.id, book.comicType);
      if (current != null && (name == null || !_sameImport(current, book) ||
          current.downloadedChapters.any(sharesFolder))) {
        return;
      }
      try {
        if (_ownedDirectory(book, name) != original ||
            _inUse(book, original.$1.toLowerCase())) {
          return;
        }
        // Detach synchronously. Async recursive deletion must never reach a
        // new download or import that subsequently uses the original path.
        final trash = directory.createTempSync('.removed-');
        try {
          Directory(original.$1).renameSync(p.join(trash.path, 'contents'));
        } finally {
          trash.deleteIgnoreError(recursive: true);
        }
      } on FileSystemException catch (e, s) {
        Log.error('LocalManager', e, s);
      }
    };
  }

  void deleteComic(LocalComic c, [bool removeFileOnDisk = true]) {
    batchDeleteComics([c], removeFileOnDisk, c.comicType == ComicType.local);
  }

  void deleteComicChapters(LocalComic c, List<String> chapters) {
    for (final action in removeChaptersForUndo(c, chapters)) {
      action.expire?.call();
    }
  }

  void batchDeleteComics(List<LocalComic> comics, [bool removeFileOnDisk = true, bool removeFavoriteAndHistory = true]) {
    for (final action in removeForUndo(comics,
        removeFiles: removeFileOnDisk, removeRelated: removeFavoriteAndHistory)) {
      action.expire?.call();
    }
  }

  static String getChapterDirectoryName(String name) {
    var builder = StringBuffer();
    for (var i = 0; i < name.length; i++) {
      var char = name[i];
      if (char == '/' || char == '\\' || char == ':' || char == '*' ||
          char == '?'
          || char == '"' || char == '<' || char == '>' || char == '|') {
        builder.write('_');
      } else {
        builder.write(char);
      }
    }
    return builder.toString();
  }
}

enum LocalSortType {
  name("name"),
  timeAsc("time_asc"),
  timeDesc("time_desc");

  final String value;

  const LocalSortType(this.value);

  static LocalSortType fromString(String value) {
    for (var type in values) {
      if (type.value == value) {
        return type;
      }
    }
    return name;
  }
}
