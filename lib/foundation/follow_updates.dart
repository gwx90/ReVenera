import 'dart:async';
import 'dart:convert';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/follow_notifications.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/channel.dart';

// Device-local preferences are intentionally excluded from WebDAV exports.
// Existing paired v1 devices were authorized for Picacg only.
String _consentKey(String field) {
  final id = FollowNotifications.instance.installation;
  return id == null ? field : '$field.$id';
}

Set<String> get enabledFollowSources {
  final stored = appdata.implicitData[_consentKey('privateFollowSources')];
  if (stored == null && FollowNotifications.instance.installation == null) {
    return {'picacg'};
  }
  if (stored is! List) return {};
  return stored.whereType<String>().toSet();
}

bool get allowCopySession =>
    appdata.implicitData[_consentKey('privateFollowCopySession')] == true;

Future<void> setFollowSource(
  FollowSource source,
  bool allowed, {
  bool useSession = false,
}) async {
  final next = enabledFollowSources;
  if (allowed) {
    next.add(source.key);
  } else {
    next.remove(source.key);
  }
  appdata.implicitData[_consentKey('privateFollowSources')] = next.toList()
    ..sort();
  if (source == FollowSource.copy) {
    appdata.implicitData[_consentKey('privateFollowCopySession')] =
        allowed && useSession;
  }
  appdata.writeImplicitData();
  await privateFollow.refresh();
}

// A reload temporarily empties the source list. Only a settled removal
// should discard the server's baseline for a previously installed source.
Set<String> _installedSources = ComicSource.all().map((s) => s.key).toSet();

void followSourceChanged() {
  _installedSources = ComicSource.all().map((s) => s.key).toSet();
  privateFollow.changed();
}

final privateFollow = PrivateFollowSync(
  FollowNotifications.instance,
  () => appdata.settings['followUpdatesFolder'],
  (folder) {
    final favorites = LocalFavoritesManager();
    if (DataSync().isDownloading || !favorites.existsFolder(folder)) {
      return null;
    }
    // A partial cold-start source load must not erase a valid server subscription.
    if (App.isFollowWorker &&
        enabledFollowSources.difference(_installedSources).isNotEmpty) {
      return null;
    }
    final allowed = enabledFollowSources.intersection(_installedSources);
    for (final key in allowed) {
      final source = ComicSource.find(key);
      if (source == null || ComicSource.fromIntKey(key.hashCode) != source) {
        return null;
      }
    }
    return FollowSelection.collect(
      folder,
      favorites
          .getFolderComics(folder)
          .map((item) => (item.sourceKey, item.id)),
      allowed,
      (key) {
        if (key == FollowSource.copy.key && !allowCopySession) return null;
        final source = ComicSource.find(key);
        return source?.isLogged == true ? source!.data['token'] : null;
      },
    );
  },
  onChanges: (folder, changes, poll) async {
    final count = LocalFavoritesManager().applyRemoteUpdates(folder, changes);
    // A legacy FCM push was already displayed by Android.
    if (poll && count > 0) await FollowNotifications.instance.notify(count);
  },
);

class ComicUpdateResult {
  final bool updated;
  final String? errorMessage;

  ComicUpdateResult(this.updated, this.errorMessage);
}

Future<ComicUpdateResult> updateComic(
  FavoriteItemWithUpdateInfo c,
  String folder, {
  bool initialize = false,
}) async {
  int retries = 3;
  while (true) {
    try {
      var comicSource = c.type.comicSource;
      if (comicSource == null) {
        return ComicUpdateResult(false, "Comic source not found");
      }
      var newInfo = (await comicSource.loadComicInfo!(c.id)).data;

      var newTags = <String>[];
      for (var entry in newInfo.tags.entries) {
        const shouldIgnore = ['author', 'artist', 'time'];
        var namespace = entry.key;
        if (shouldIgnore.contains(namespace.toLowerCase())) {
          continue;
        }
        for (var tag in entry.value) {
          newTags.add("$namespace:$tag");
        }
      }

      var item = FavoriteItem(
        id: c.id,
        name: newInfo.title,
        coverPath: newInfo.cover,
        author:
            newInfo.subTitle ?? newInfo.tags['author']?.firstOrNull ?? c.author,
        type: c.type,
        tags: newTags,
      );

      LocalFavoritesManager().updateInfo(folder, item, false);

      var updated = false;
      var updateTime = newInfo.findUpdateTime();
      if (updateTime != null && updateTime != c.updateTime) {
        updated = LocalFavoritesManager().updateUpdateTime(
          folder,
          c.id,
          c.type,
          updateTime,
          markUpdated: !initialize && c.updateTime != null,
        );
      } else {
        LocalFavoritesManager().updateCheckTime(folder, c.id, c.type);
      }
      return ComicUpdateResult(updated, null);
    } catch (e, s) {
      Log.error("Check Updates", e, s);
      await Future.delayed(const Duration(seconds: 2));
      retries--;
      if (retries == 0) {
        return ComicUpdateResult(false, e.toString());
      }
    }
  }
}

class UpdateProgress {
  final int total;
  final int current;
  final int errors;
  final int updated;
  final FavoriteItemWithUpdateInfo? comic;
  final String? errorMessage;

  UpdateProgress(
    this.total,
    this.current,
    this.errors,
    this.updated, [
    this.comic,
    this.errorMessage,
  ]);
}

Future<void> updateFolderBase(
  String folder,
  StreamController<UpdateProgress> stream,
  bool ignoreCheckTime,
  bool initialize,
  Future<void> Function(int)? onUpdates,
  bool remote,
  bool scheduled,
) async {
  var comics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
  int total = comics.length;
  int current = 0;
  int errors = 0;
  int updated = 0;
  final updatedBooks = <FollowBook>[];
  final marker = privateFollow.remoteGeneration;

  stream.add(UpdateProgress(total, current, errors, updated));

  var comicsToUpdate = <FavoriteItemWithUpdateInfo>[];

  for (var comic in comics) {
    if (!ignoreCheckTime) {
      // Leave registered titles to Docker. Local-only titles still get checked.
      if (FollowNotifications.instance.installation != null &&
          privateFollow.covers(folder, (comic.sourceKey, comic.id))) {
        continue;
      }
      var lastCheckTime = comic.lastCheckTime;
      if (lastCheckTime != null &&
          DateTime.now().difference(lastCheckTime) <
              (scheduled
                  ? const Duration(minutes: 25)
                  : const Duration(days: 1))) {
        current++;
        stream.add(UpdateProgress(total, current, errors, updated));
        continue;
      }
    }
    comicsToUpdate.add(comic);
  }

  total = comicsToUpdate.length;
  current = 0;
  stream.add(UpdateProgress(total, current, errors, updated));

  var channel = Channel<FavoriteItemWithUpdateInfo>(10);

  // Producer
  () async {
    var c = 0;
    for (var comic in comicsToUpdate) {
      await channel.push(comic);
      c++;
      // Throttle
      if (c % 5 == 0) {
        var delay = c % 100 + 1;
        if (delay > 10) {
          delay = 10;
        }
        await Future.delayed(Duration(seconds: delay));
      }
    }
    channel.close();
  }();

  // Consumers
  var updateFutures = <Future>[];
  for (var i = 0; i < 5; i++) {
    var f = () async {
      while (true) {
        var comic = await channel.pop();
        if (comic == null) {
          break;
        }
        var result = await updateComic(comic, folder, initialize: initialize);
        current++;
        if (result.updated) {
          updated++;
          updatedBooks.add((comic.sourceKey, comic.id));
        }
        if (result.errorMessage != null) {
          errors++;
        }
        stream.add(
          UpdateProgress(
            total,
            current,
            errors,
            updated,
            comic,
            result.errorMessage,
          ),
        );
      }
    }();
    updateFutures.add(f);
  }

  await Future.wait(updateFutures);

  if (updated > 0) {
    LocalFavoritesManager().notifyChanges();
    if (onUpdates != null &&
        stream.hasListener &&
        appdata.settings['followUpdatesFolder'] == folder) {
      final count = App.isAndroid
          ? privateFollow.localCount(
              folder,
              updatedBooks,
              remote || marker != privateFollow.remoteGeneration,
            )
          : updated;
      if (count > 0) await onUpdates(count);
    }
  }

  stream.close();
}

Stream<UpdateProgress> updateFolder(
  String folder,
  bool ignoreCheckTime, {
  bool initialize = false,
  Future<void> Function(int)? onUpdates,
  bool remote = false,
  bool scheduled = false,
}) {
  var stream = StreamController<UpdateProgress>();
  updateFolderBase(
    folder,
    stream,
    ignoreCheckTime,
    initialize,
    onUpdates ?? (App.isAndroid ? FollowNotifications.instance.notify : null),
    remote,
    scheduled,
  ).catchError((Object error, StackTrace stack) {
    if (!stream.isClosed) {
      stream.addError(error, stack);
      stream.close();
    }
  });
  return stream.stream;
}

/// Used both by a cold headless engine and by the live app's WorkManager channel.
Future<bool> runScheduledFollowCheck() async {
  final notifications = FollowNotifications.instance;
  final status = await notifications.status();
  if (!status.enabled || !status.allowed || (status.server && !status.poll)) {
    return true;
  }
  if (DataSync().isDownloading) return false;
  final folder = appdata.settings['followUpdatesFolder'];
  if (folder is! String || !LocalFavoritesManager().existsFolder(folder)) {
    return true;
  }
  await privateFollow.refresh();
  if (appdata.settings['followUpdatesFolder'] != folder ||
      DataSync().isDownloading) {
    return false;
  }
  final progress = await updateFolder(
    folder,
    false,
    scheduled: true,
    onUpdates: notifications.notify,
  ).last;
  return privateFollow.state.value != FollowSyncState.retrying &&
      privateFollow.state.value != FollowSyncState.removing &&
      (progress.total == 0 || progress.errors < progress.total);
}

Future<String> getUpdatedComicsAsJson(String folder) async {
  var comics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
  var updatedComics = comics.where((c) => c.hasNewUpdate).toList();
  var jsonList = updatedComics
      .map(
        (c) => {
          'id': c.id,
          'name': c.name,
          'coverUrl': c.coverPath,
          'author': c.author,
          'type': c.type.sourceKey,
          'updateTime': c.updateTime,
          'tags': c.tags,
        },
      )
      .toList();
  return jsonEncode(jsonList);
}
