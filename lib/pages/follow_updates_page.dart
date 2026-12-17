import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/follow_notifications.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';
import '../foundation/global_state.dart';
import 'package:venera/foundation/follow_updates.dart';

part 'follow_sources_panel.dart';
part 'follow_mode_picker.dart';

class FollowUpdatesWidget extends StatefulWidget {
  const FollowUpdatesWidget({super.key});

  @override
  State<FollowUpdatesWidget> createState() => _FollowUpdatesWidgetState();
}

class _FollowUpdatesWidgetState
    extends AutomaticGlobalState<FollowUpdatesWidget> {
  int _count = 0;

  String? get folder => appdata.settings["followUpdatesFolder"];

  void getCount() {
    if (folder == null) {
      _count = 0;
      return;
    }
    if (!LocalFavoritesManager().folderNames.contains(folder)) {
      _count = 0;
      appdata.settings["followUpdatesFolder"] = null;
      Future.microtask(() {
        appdata.saveData();
      });
    } else {
      _count = LocalFavoritesManager().countUpdates(folder!);
    }
  }

  void updateCount() {
    setState(() {
      getCount();
    });
  }

  @override
  void initState() {
    super.initState();
    getCount();
  }

  @override
  Widget build(BuildContext context) {
    return LibraryShortcut(
      LibraryEntry.updates,
      () => context.to(() => const FollowUpdatesPage()),
      count: _count,
    );
  }

  @override
  Object? get key => 'FollowUpdatesWidget';
}

class FollowUpdatesPage extends StatefulWidget {
  const FollowUpdatesPage({super.key});

  @override
  State<FollowUpdatesPage> createState() => _FollowUpdatesPageState();
}

class _FollowUpdatesPageState extends AutomaticGlobalState<FollowUpdatesPage> {
  String? get folder => appdata.settings["followUpdatesFolder"];

  var updatedComics = <FavoriteItemWithUpdateInfo>[];
  var allComics = <FavoriteItemWithUpdateInfo>[];

  /// Sort comics by update time in descending order with nulls at the end.
  void sortComics() {
    allComics.sort((a, b) {
      if (a.updateTime == null && b.updateTime == null) {
        return 0;
      } else if (a.updateTime == null) {
        return -1;
      } else if (b.updateTime == null) {
        return 1;
      }
      try {
        var aNums = a.updateTime!.split('-').map(int.parse).toList();
        var bNums = b.updateTime!.split('-').map(int.parse).toList();
        for (int i = 0; i < aNums.length; i++) {
          if (aNums[i] != bNums[i]) {
            return bNums[i] - aNums[i];
          }
        }
        return 0;
      } catch (_) {
        return 0;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (folder != null) {
      allComics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder!);
      sortComics();
      updatedComics = allComics.where((c) => c.hasNewUpdate).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: RemovalUndoButton(_removals),
      body: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(title: Text('Follow Updates'.tl)),
          _followCard(context),
          if (App.isAndroid)
            const SliverToBoxAdapter(child: _NotificationSetting()),
          if (folder != null) ...[
            const SliverPadding(padding: EdgeInsets.only(top: 8)),
            buildUpdatedComics(),
            buildAllComics(),
          ],
          _removals.bottomGap,
        ],
      ),
    );
  }

  Widget _followCard(BuildContext context) {
    final colors = context.colorScheme;
    final configured = folder != null;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Material(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.vertical(
            top: const Radius.circular(28),
            bottom: Radius.circular(App.isAndroid ? 6 : 28),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      child: const Icon(Icons.folder_special_rounded),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        folder ?? 'Choose a folder to follow updates.'.tl,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.onPrimaryContainer,
                            ),
                      ),
                    ),
                  ],
                ),
                if (configured) ...[
                  const SizedBox(height: 12),
                  ValueListenableBuilder(
                    valueListenable: privateFollow.state,
                    builder: (context, state, _) => Text(
                      !App.isAndroid
                          ? 'The app will check for updates at most once a day.'
                                .tl
                          : App.locale.languageCode == 'zh'
                          ? '首次检查建立阅读基准，之后只提醒有更新的漫画。'
                          : 'The first check records a baseline. Only later updates trigger alerts.',
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: showSelector,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: Text(
                        (configured ? 'Change Folder' : 'Choose Folder').tl,
                      ),
                    ),
                    if (configured)
                      FilledButton.icon(
                        onPressed: checkNow,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text('Check Now'.tl),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final _removals = RemovalController();

  @override
  void dispose() {
    _removals.dispose();
    super.dispose();
  }

  Future<void> _removeFromUpdates(FavoriteItemWithUpdateInfo comic) async {
    final name = folder;
    if (name == null) return;
    final confirmed = await confirmRemoval(
      context,
      'Remove “@title” from the “@folder” favorites folder and stop following its updates?'
          .tlParams({'title': comic.title, 'folder': name}),
    );
    if (!confirmed || !mounted || folder != name) return;
    await _removals.remove([comic], () {
      final favorites = LocalFavoritesManager();
      if (folder != name) return;
      final change = favorites.removeForUndo(name, comic.id, comic.type);
      if (change == null) return;
      _removals.remember([change]);
      updateFollowUpdatesUI();
    });
  }

  Widget _comicGrid(List<FavoriteItemWithUpdateInfo> entries) {
    return SliverGridComics(
      comics: entries,
      removals: _removals,
      onRemove: (comic) =>
          _removeFromUpdates(comic as FavoriteItemWithUpdateInfo),
      menuBuilder: (comic) => [
        MenuEntry(
          icon: Icons.delete_outline_rounded,
          text: 'Remove'.tl,
          color: context.colorScheme.error,
          onClick: () =>
              _removeFromUpdates(comic as FavoriteItemWithUpdateInfo),
        ),
      ],
    );
  }

  Widget _heading(IconData icon, String title, int count, {Widget? action}) {
    final colors = context.colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 14, 6),
        child: Row(
          children: [
            Icon(icon, color: colors.primary, size: 22),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Badge.count(
              count: count,
              backgroundColor: colors.secondaryContainer,
              textColor: colors.onSecondaryContainer,
            ),
            if (action != null) ...[const Spacer(), action],
          ],
        ),
      ),
    );
  }

  Widget buildUpdatedComics() {
    final colors = context.colorScheme;
    return SliverMainAxisGroup(
      slivers: [
        _heading(
          Icons.auto_awesome_rounded,
          'Updates'.tl,
          updatedComics.length,
          action: updatedComics.isEmpty
              ? null
              : IconButton.filledTonal(
                  icon: const Icon(Icons.done_all_rounded),
                  tooltip: 'Mark all as read'.tl,
                  onPressed: () => showConfirmDialog(
                    context: App.rootContext,
                    title: 'Mark all as read'.tl,
                    content: 'Do you want to mark all as read?'.tl,
                    onConfirm: () {
                      for (final comic in updatedComics.toList()) {
                        LocalFavoritesManager().markAsRead(
                          comic.id,
                          comic.type,
                        );
                      }
                      updateFollowUpdatesUI();
                      appdata.saveData();
                    },
                  ),
                ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 16, 8),
            child: Text(
              (updatedComics.isEmpty
                      ? 'No updates found'
                      : 'The comic will be marked as no updates as soon as you read it.')
                  .tl,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ),
        if (updatedComics.isNotEmpty) _comicGrid(updatedComics),
      ],
    );
  }

  Widget buildAllComics() => SliverMainAxisGroup(
    slivers: [
      _heading(
        Icons.collections_bookmark_rounded,
        'All Comics'.tl,
        allComics.length,
      ),
      _comicGrid(allComics),
    ],
  );

  void showSelector() {
    var folders = LocalFavoritesManager().folderNames;
    if (folders.isEmpty) {
      context.showMessage(message: "No folders available".tl);
      return;
    }
    String? selectedFolder;
    showDialog(
      context: App.rootContext,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Choose Folder".tl,
              content: Column(
                children: [
                  ListTile(
                    title: Text("Folder".tl),
                    trailing: Select(
                      minWidth: 120,
                      current: selectedFolder,
                      values: folders,
                      onTap: (i) {
                        setState(() {
                          selectedFolder = folders[i];
                        });
                      },
                    ),
                  ),
                ],
              ),
              actions: [
                if (appdata.settings["followUpdatesFolder"] != null)
                  TextButton(
                    onPressed: () {
                      disable();
                      context.pop();
                    },
                    child: Text("Disable".tl),
                  ),
                FilledButton(
                  onPressed: selectedFolder == null
                      ? null
                      : () {
                          context.pop();
                          setFolder(selectedFolder!);
                        },
                  child: Text("Confirm".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void disable() {
    appdata.settings["followUpdatesFolder"] = null;
    appdata.saveData();
    updateFollowUpdatesUI();
  }

  void setFolder(String folder) async {
    FollowUpdatesService._cancelChecking?.call();
    LocalFavoritesManager().prepareTableForFollowUpdates(folder);

    var count = LocalFavoritesManager().count(folder);

    if (count > 0) {
      bool isCanceled = false;
      void onCancel() {
        isCanceled = true;
      }

      var loadingController = showLoadingDialog(
        App.rootContext,
        withProgress: true,
        cancelButtonText: "Cancel".tl,
        onCancel: onCancel,
        message: "Updating comics...".tl,
      );

      await for (var progress in updateFolder(folder, true, initialize: true)) {
        if (isCanceled) {
          return;
        }
        if (progress.total > 0) {
          loadingController.setProgress(progress.current / progress.total);
        }
      }

      loadingController.close();
    }

    if (!mounted) return;
    setState(() {
      appdata.settings["followUpdatesFolder"] = folder;
      updatedComics = [];
      allComics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
      sortComics();
    });
    appdata.saveData();
  }

  void checkNow() async {
    FollowUpdatesService._cancelChecking?.call();

    bool isCanceled = false;
    void onCancel() {
      isCanceled = true;
    }

    var loadingController = showLoadingDialog(
      App.rootContext,
      withProgress: true,
      cancelButtonText: "Cancel".tl,
      onCancel: onCancel,
      message: "Updating comics...".tl,
    );

    int updated = 0;
    if (App.isAndroid) await privateFollow.refresh();
    if (isCanceled || !mounted || folder == null) {
      loadingController.close();
      return;
    }

    await for (var progress in updateFolder(folder!, true)) {
      if (isCanceled) {
        return;
      }
      if (progress.total > 0) {
        loadingController.setProgress(progress.current / progress.total);
      }
      updated = progress.updated;
    }

    loadingController.close();

    if (updated > 0 && mounted) {
      GlobalState.findOrNull<_FollowUpdatesWidgetState>()?.updateCount();
      updateComics();
    }
  }

  void updateComics() {
    if (folder == null) {
      setState(() {
        allComics = [];
        updatedComics = [];
      });
      return;
    }
    setState(() {
      allComics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder!);
      sortComics();
      updatedComics = allComics.where((c) => c.hasNewUpdate).toList();
    });
  }

  @override
  Object? get key => 'FollowUpdatesPage';
}

/// Background service for checking updates
abstract class FollowUpdatesService {
  static bool _isChecking = false;

  static void Function()? _cancelChecking;

  static bool _isInitialized = false;

  static bool _remotePending = false;

  static bool? _hasFolder;

  static void schedule({bool force = false}) {
    final folder = appdata.settings['followUpdatesFolder'];
    final ready =
        folder is String && LocalFavoritesManager().existsFolder(folder);
    if (!force && _hasFolder == ready) return;
    _hasFolder = ready;
    unawaited(FollowNotifications.instance.schedule(ready));
  }

  static Future<bool> _scheduled() async {
    if (_isChecking) return false;
    _isChecking = true;
    try {
      return await runScheduledFollowCheck();
    } catch (_) {
      return false;
    } finally {
      _isChecking = false;
      updateFollowUpdatesUI();
      if (_remotePending) _check();
    }
  }

  static Future<void> resume() async {
    schedule(force: true);
    final sync = privateFollow.refresh();
    if (await FollowNotifications.instance.consumeRemote()) {
      privateFollow.remoteGeneration++;
      _remotePending = true;
      _check();
    } else {
      await sync;
      _check();
    }
  }

  static void _check() async {
    if (_isChecking) {
      return;
    }
    bool isCanceled = false;
    _cancelChecking = () {
      isCanceled = true;
    };

    _isChecking = true;

    int updated = 0;
    try {
      while (DataSync().isDownloading) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      final folder = appdata.settings['followUpdatesFolder'];
      final remote = _remotePending;
      _remotePending = false;
      if (folder == null || isCanceled) return;
      await for (var progress in updateFolder(folder, remote, remote: remote)) {
        if (isCanceled) {
          return;
        }
        updated = progress.updated;
      }
      // A source may have renewed its login while handling the push.
      if (remote) privateFollow.changed();
    } finally {
      _cancelChecking = null;
      _isChecking = false;
      if (_remotePending) _check();
      if (updated > 0) {
        updateFollowUpdatesUI();
      }
    }
  }

  /// Initialize the checker.
  static void initChecker() {
    if (_isInitialized) return;
    _isInitialized = true;
    if (App.isAndroid) {
      const MethodChannel('revenera/follow_worker').setMethodCallHandler((
        call,
      ) async {
        if (call.method == 'check') return _scheduled();
        throw MissingPluginException();
      });
      LocalFavoritesManager().addListener(schedule);
      appdata.settings.addListener(schedule);
      LocalFavoritesManager().addListener(privateFollow.changed);
      appdata.settings.addListener(privateFollow.changed);
      ComicSourceManager().addListener(followSourceChanged);
      DataSync().addListener(privateFollow.changed);
      AppLifecycleListener(onResume: resume);
      resume();
    } else {
      _check();
    }
    DataSync().addListener(updateFollowUpdatesUI);
    // A short interval will not affect the performance since every comic has a check time.
    Timer.periodic(const Duration(minutes: 10), (timer) {
      if (App.isAndroid) privateFollow.refresh();
      _check();
    });
  }
}

/// Update the UI of follow updates.
void updateFollowUpdatesUI() {
  GlobalState.findOrNull<_FollowUpdatesWidgetState>()?.updateCount();
  GlobalState.findOrNull<_FollowUpdatesPageState>()?.updateComics();
}

class _NotificationSetting extends StatefulWidget {
  const _NotificationSetting();

  @override
  State<_NotificationSetting> createState() => _NotificationSettingState();
}

class _NotificationSettingState extends State<_NotificationSetting>
    with WidgetsBindingObserver {
  final _notifications = FollowNotifications.instance;
  FollowNotificationState? _state;
  bool _busy = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    privateFollow.state.addListener(_syncChanged);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    privateFollow.state.removeListener(_syncChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _reload();
  }

  void _syncChanged() {
    if (_state?.removing == true &&
        privateFollow.state.value == FollowSyncState.local) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final status = await _notifications.status();
    if (mounted) setState(() => _state = status);
  }

  Future<void> _change(bool value) async {
    AppHaptics.select();
    setState(() => _busy = true);
    final enabled = await _notifications.setEnabled(value);
    FollowUpdatesService.schedule(force: true);
    unawaited(privateFollow.refresh(enabled: enabled));
    await _reload();
    if (!mounted) return;
    setState(() => _busy = false);
    if (value && !enabled) {
      context.showMessage(
        message: 'Allow notifications in Android settings.'.tl,
      );
    }
  }

  Future<void> _preview() async {
    setState(() => _testing = true);
    try {
      await _notifications.preview();
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _showFingerprint() async {
    final hash = await _notifications.fingerprint();
    if (!mounted) return;
    if (hash == null || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash)) {
      context.showMessage(
        message: 'FCM unavailable. Using device notifications.'.tl,
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('FCM device fingerprint'.tl),
        content: SelectableText(hash),
        actions: [
          TextButton(onPressed: () => context.pop(), child: Text('Close'.tl)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _state?.enabled == true;
    final fcm = _state?.configured == true;
    final colors = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 3, 12, 0),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(6),
          bottom: Radius.circular(28),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (_state != null)
              FollowModePicker(
                status: _state!,
                busy: _busy,
                onBusy: (value) => setState(() => _busy = value),
                onRefresh: _reload,
              ),
            SwitchListTile(
              secondary: Icon(
                enabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                color: colors.primary,
              ),
              title: Text('Update notifications'.tl),
              subtitle: ValueListenableBuilder(
                valueListenable: privateFollow.state,
                builder: (context, state, _) {
                  final zh = App.locale.languageCode == 'zh';
                  if (_state?.server != true &&
                      state != FollowSyncState.removing) {
                    return Text(
                      zh
                          ? '检测到更新后，在本机显示通知'
                          : 'Show local notifications for new updates',
                    );
                  }
                  if (!enabled) {
                    return Text(
                      zh ? '开启后自动检查并提醒' : 'Enable to check automatically',
                    );
                  }
                  return Text(switch (state) {
                    FollowSyncState.local =>
                      (fcm
                              ? 'FCM with device fallback'
                              : 'Device notifications')
                          .tl,
                    FollowSyncState.syncing =>
                      zh ? '正在同步追更列表' : 'Syncing subscriptions',
                    FollowSyncState.synced
                        when privateFollow.issues.isNotEmpty =>
                      zh
                          ? '部分漫画源使用本机提醒，请查看自动注册'
                          : 'Some sources use device alerts. Check registration below.',
                    FollowSyncState.synced when _state?.poll == true =>
                      zh
                          ? '已注册 ${privateFollow.bookCount} 部 · 由本机定期获取更新'
                          : '${privateFollow.bookCount} registered · This device fetches updates periodically',
                    FollowSyncState.synced =>
                      zh
                          ? '已自动注册 ${privateFollow.bookCount} 部 · 退出应用也可接收推送'
                          : '${privateFollow.bookCount} registered · Notifications even when closed',
                    FollowSyncState.unavailable =>
                      zh
                          ? '等待漫画源加载，或检查是否超过 500 部上限'
                          : 'Waiting for sources or over the 500-title limit',
                    FollowSyncState.retrying =>
                      zh
                          ? '服务器同步失败，正在重试。暂用本机提醒'
                          : 'Retrying sync. Using device alerts for now.',
                    FollowSyncState.removing =>
                      zh
                          ? '正在取消服务器订阅，失败后会重试'
                          : 'Removing subscriptions. Will retry if needed.',
                    FollowSyncState.removed =>
                      zh
                          ? '服务器没有订阅。选择漫画源后自动注册'
                          : 'No server subscriptions. Choose a source below.',
                  });
                },
              ),
              value: enabled,
              onChanged: _busy || _state == null ? null : _change,
            ),
            if (enabled && !_busy && _state?.server == true)
              ValueListenableBuilder(
                valueListenable: privateFollow.state,
                builder: (context, state, _) => state == FollowSyncState.local
                    ? const SizedBox.shrink()
                    : const FollowSourcesPanel(),
              ),
            if (enabled)
              ListTile(
                leading: const Icon(Icons.mark_chat_unread_rounded),
                title: Text('Send test notification'.tl),
                trailing: _testing
                    ? const ExpressiveLoadingIndicator(size: 22)
                    : const Icon(Icons.send_rounded),
                onTap: _busy || _testing ? null : _preview,
              ),
            if (enabled && fcm && _state?.poll != true)
              ListTile(
                leading: const Icon(Icons.phonelink_lock_rounded),
                title: Text('FCM device fingerprint'.tl),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _showFingerprint,
              ),
          ],
        ),
      ),
    );
  }
}
