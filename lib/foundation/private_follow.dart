part of 'follow_notifications.dart';

enum FollowSyncState {
  local,
  syncing,
  synced,
  unavailable,
  retrying,
  removing,
  removed,
}

/// Only these adapters have matching, fixed metadata endpoints on the server.
enum FollowSource {
  picacg('picacg', '哔咔', 'Picacg', r'^[a-fA-F0-9]{24}$'),
  copy('copy_manga', '拷贝漫画', 'CopyManga', r'^[a-zA-Z0-9_-]{1,150}$'),
  yamibo('baihehui', '百合会', 'Yamibo', r'^[0-9]{1,12}$'),
  jm('jm', '禁漫天堂', 'JM', r'^(?:[Jj][Mm])?([1-9][0-9]{0,11})$'),
  ehentai(
    'ehentai',
    'E-Hentai',
    'E-Hentai',
    r'^https?://e-hentai\.org/g/([1-9][0-9]{0,11}/[0-9a-fA-F]{10})/?$',
  );

  const FollowSource(this.key, this.zh, this.en, this.pattern);
  final String key, zh, en, pattern;
  bool get usesSession => this == picacg || this == copy;

  static final _patterns = {
    for (final source in values) source: RegExp(source.pattern),
  };

  String? normalize(String id) {
    final match = _patterns[this]!.firstMatch(id);
    if (match == null) return null;
    return switch (this) {
      jm || ehentai => match[1]!.toLowerCase(),
      picacg => id.toLowerCase(),
      _ => id,
    };
  }
}

enum SourceIssue { login, invalid, failed }

typedef FollowBook = (String, String);

class FollowSelection {
  FollowSelection._(this.folder);
  final String folder;
  final sources = <String, Map<String, Object>>{};
  final issues = <String, SourceIssue>{};
  final books = <FollowBook>{};
  final _originals = <FollowBook, String>{};

  // A token is read only after both local approval and an eligible book.
  // Passwords, cookies, titles, URLs and source scripts are never serialized.
  static FollowSelection? collect(
    String folder,
    Iterable<FollowBook> items,
    Set<String> allowed,
    Object? Function(String) session,
  ) {
    final result = FollowSelection._(folder);
    for (final source in FollowSource.values) {
      final key = source.key;
      if (!allowed.contains(key)) continue;
      final ids = <String>{};
      for (final (itemKey, id) in items) {
        if (itemKey != key) continue;
        final normalized = source.normalize(id);
        if (normalized == null) {
          result.issues[key] = SourceIssue.invalid;
          continue;
        }
        ids.add(normalized);
        result._originals.putIfAbsent((key, normalized), () => id);
        if (ids.length + result.books.length > 500) return null;
      }
      if (ids.isEmpty) continue;
      final token = source.usesSession ? session(key) ?? '' : '';
      final valid = source == FollowSource.picacg
          ? RegExp(r'^[a-zA-Z0-9._~-]{16,4096}$')
          : RegExp(r'^[A-Za-z0-9._~+/=-]{0,4096}$');
      if (token is! String || !valid.hasMatch(token)) {
        result.issues[key] = SourceIssue.login;
        continue;
      }
      result.sources[key] = {'ids': ids.toList()..sort(), 'token': token};
      result.books.addAll(ids.map((id) => (key, id)));
    }
    return result;
  }

  // Accept only confirmed revisions of works still in this authorized folder.
  Map<FollowBook, int> changes(Map response, {bool poll = false}) {
    final result = <FollowBook, int>{};
    final revisions = response['changes'];
    if (revisions is! Map) return result;
    for (final entry in _originals.entries) {
      final (source, id) = entry.key;
      if (!books.contains(entry.key)) continue;
      if (!poll && source != 'jm' && source != 'ehentai') continue;
      final markers = revisions[source];
      if (markers is! Map) continue;
      final seconds = markers[id];
      if (seconds is int && seconds >= 946684800 && seconds < 253402300800) {
        result[(source, entry.value)] = seconds;
      }
    }
    return result;
  }

  bool matches(FollowSelection other) =>
      folder == other.folder &&
      setEquals(books, other.books) &&
      mapEquals(issues, other.issues) &&
      sources.keys.every(
        (k) => sources[k]!['token'] == other.sources[k]?['token'],
      );

  Map<String, SourceIssue> verify(Map response) {
    final status = response['sources'];
    if (response['active'] != books.length || status is! Map) {
      throw const FormatException();
    }
    final problems = {...issues};
    for (final entry in sources.entries) {
      final info = status[entry.key];
      if (info is! Map ||
          info['active'] != (entry.value['ids'] as List).length ||
          info['expired'] is! bool ||
          info['failed'] is! int) {
        throw const FormatException();
      }
      if (info['expired'] == true) {
        problems[entry.key] = SourceIssue.login;
      } else if (info['failed'] != 0) {
        problems[entry.key] = SourceIssue.failed;
      }
    }
    return problems;
  }
}

/// One writer per device. A change during a POST is reconciled afterwards,
/// including an opt-out while registration or synchronization is in flight.
class PrivateFollowSync {
  PrivateFollowSync(
    this.notifications,
    this.folder,
    this.read, {
    this.onChanges,
  });
  final FutureOr<void> Function(String, Map<FollowBook, int>, bool poll)?
  onChanges;
  final FollowNotifications notifications;
  final String? Function() folder;
  final FollowSelection? Function(String) read;
  final state = ValueNotifier(FollowSyncState.local);
  FollowSelection? _active;
  DateTime? _confirmed;
  Timer? _timer;
  Future<void>? _running;
  bool _pending = false;
  bool _renew = false;
  bool _off = false;
  int _delay = 15;

  int remoteGeneration = 0;
  Map<String, SourceIssue> issues = const {};
  int get bookCount => _active?.books.length ?? 0;
  int sourceCount(String key) =>
      _active?.books.where((book) => book.$1 == key).length ?? 0;

  // Favorites keep their original IDs. Only these two sources have aliases.
  static final _aliases = {
    for (final source in [FollowSource.jm, FollowSource.ehentai])
      source.key: source,
  };

  FollowBook? _identity(FollowBook book) {
    final source = _aliases[book.$1];
    if (source == null) return book;
    final id = source.normalize(book.$2);
    return id == null ? null : (book.$1, id);
  }

  bool _registered(FollowSelection? selection, FollowBook book) {
    if (selection?.books.contains(book) != true) return false;
    final issue = issues[book.$1];
    // A rejected alias does not invalidate other registered public works.
    return issue == null ||
        (issue == SourceIssue.invalid && _aliases.containsKey(book.$1));
  }

  int localCount(String name, Iterable<FollowBook> updates, bool remote) {
    final selected = remote && notifications._paired ? read(name) : null;
    final seen = <FollowBook>{};
    return updates.where((book) {
      final identity = _identity(book);
      if (identity == null) return true;
      if (_aliases.containsKey(book.$1) && !seen.add(identity)) return false;
      // A remote notification can arrive before the first sync completes.
      return !_covers(name, identity) && !_registered(selected, identity);
    }).length;
  }

  bool covers(String name, FollowBook book) {
    final identity = _identity(book);
    return identity != null && _covers(name, identity);
  }

  bool _covers(String name, FollowBook identity) =>
      _active?.folder == name &&
      _registered(_active, identity) &&
      DateTime.now().difference(_confirmed!) < const Duration(hours: 1);

  void changed() {
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 600),
      () => refresh(renew: false),
    );
  }

  Future<void> refresh({bool renew = true, bool? enabled}) {
    if (enabled != null) _off = !enabled;
    if (_off) _active = null;
    _timer?.cancel();
    _pending = true;
    _renew |= renew;
    return _running ??= _drain().whenComplete(() => _running = null);
  }

  Future<void> _drain() async {
    while (_pending) {
      _pending = false;
      final renew = _renew;
      _renew = false;
      var removing = _off;
      try {
        final n = notifications;
        final raw = await n._pairing();
        n._paired = raw != null;
        n._installation = null;
        if (raw == null) {
          _active = null;
          issues = const {};
          state.value = FollowSyncState.local;
          continue;
        }
        final pair = FollowPair.parse(raw);
        if (raw['paused'] == 'true') {
          removing = true;
          _active = null;
          issues = const {};
          state.value = FollowSyncState.removing;
          if (await n.post(pair, '/v1/unsubscribe', {}) == null ||
              await n._call<bool>('removed') != true) {
            throw const HttpException('unsubscribe');
          }
          state.value = FollowSyncState.local;
          continue;
        }
        n._installation = pair.installation;
        final status = _off ? null : await n._call<Map>('status');
        if (!_off && status?['enabled'] is! bool) throw const FormatException();
        final name = folder();
        removing = _off || status?['enabled'] == false || name == null;
        final current = removing ? null : read(name);
        if (!removing && current == null) {
          _active = null;
          state.value = FollowSyncState.unavailable;
          _retry();
          continue;
        }
        if (current == null || current.sources.isEmpty) {
          removing = true;
          _active = null;
          issues = current?.issues ?? const {};
          if (state.value == FollowSyncState.removed) continue;
          state.value = FollowSyncState.removing;
          if (await n.post(pair, '/v1/unsubscribe', {}) == null) {
            throw const HttpException('unsubscribe');
          }
          state.value = FollowSyncState.removed;
        } else {
          if (!renew && _active?.matches(current) == true) {
            state.value = FollowSyncState.synced;
            continue;
          }
          state.value = FollowSyncState.syncing;
          final id = pair.registration ?? await n._call<String>('registration');
          if (_pending || _off || folder() != name) {
            _pending = true;
            _renew |= renew;
            continue;
          }
          // Registration may have waited for FCM while consent, a session
          // or the selection changed. Never POST the old snapshot.
          final selection = read(current.folder);
          if (selection == null || !current.matches(selection)) {
            _pending = true;
            continue;
          }
          if (id == null || id.isEmpty) {
            throw const HttpException('registration');
          }
          final response = await n.post(pair, '/v2/sync', {
            'registration': id,
            'sources': selection.sources,
          });
          if (response == null) throw const HttpException('sync');
          if (_off || _pending || folder() != name) {
            _pending = true;
            continue;
          }
          issues = selection.verify(response);
          if (response['changes'] != null && onChanges != null) {
            final latest = read(selection.folder);
            if (latest == null || !selection.matches(latest)) {
              _pending = true;
              _renew = true;
              continue;
            }
            final changes = latest.changes(response, poll: pair.poll);
            if (changes.isNotEmpty) {
              await onChanges!(latest.folder, changes, pair.poll);
            }
          }
          _active = selection;
          _confirmed = DateTime.now();
          state.value = FollowSyncState.synced;
        }
        _delay = 15;
      } catch (_) {
        _active = null;
        state.value = removing
            ? FollowSyncState.removing
            : FollowSyncState.retrying;
        _retry();
      }
    }
  }

  void _retry() {
    if (_pending || _timer?.isActive == true) return;
    _timer = Timer(Duration(seconds: _delay), refresh);
    _delay = min(600, _delay * 2);
  }
}
