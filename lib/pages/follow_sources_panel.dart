part of 'follow_updates_page.dart';

class FollowSourcesPanel extends StatefulWidget {
  const FollowSourcesPanel({super.key});

  @override
  State<FollowSourcesPanel> createState() => _FollowSourcesPanelState();
}

class _FollowSourcesPanelState extends State<FollowSourcesPanel> {
  bool get zh => App.locale.languageCode == 'zh';

  String title(FollowSource source) => zh ? source.zh : source.en;

  Future<void> _change(
    FollowSource source,
    bool enable, {
    bool sessionOnly = false,
  }) async {
    AppHaptics.select();
    if (enable) {
      final includeToken = sessionOnly || source == FollowSource.picacg;
      final what = includeToken
          ? zh
                ? '漫画 ID 和登录令牌'
                : 'comic IDs and the session token'
          : zh
          ? '漫画 ID'
          : 'comic IDs';
      final publicOnly =
          source == FollowSource.jm || source == FollowSource.ehentai;
      final publicId = source == FollowSource.ehentai
          ? (zh
                ? '公开画廊编号和识别码（仅支持公开画廊）'
                : 'public gallery IDs and hashes (public galleries only)')
          : (zh ? '公开作品编号' : 'public comic IDs');
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.cloud_sync_rounded),
          title: Text(
            zh ? '授权${title(source)}自动注册？' : 'Authorize ${title(source)}?',
          ),
          content: Text(
            publicOnly
                ? zh
                      ? '仅为追更，将所选文件夹内来自${title(source)}的$publicId同步到已配对的个人服务器。添加和移除作品会自动同步。不读取或发送登录令牌和 Cookie。可随时关闭。'
                      : 'Sync only $publicId from ${title(source)} in the selected folder to the paired server for updates. Additions and removals sync automatically. No account tokens or cookies are read or sent. You can revoke access anytime.'
                : zh
                ? '仅为追更，将所选文件夹内来自${title(source)}的$what同步到已配对的个人服务器。以后添加、移除和登录状态变化会自动同步。'
                      '${includeToken ? "令牌可以代表账号访问该源，不会上传账号密码。" : "不发送登录信息。"}可随时关闭。'
                : 'Sync $what from ${title(source)} to the paired server for updates. Changes sync automatically. '
                      '${includeToken ? "The token grants account access. Passwords stay on this device." : "No sign-in data is sent."} You can revoke access anytime.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'.tl),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(zh ? '允许' : 'Allow'),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
    }
    unawaited(
      setFollowSource(
        source,
        sessionOnly || enable,
        useSession: sessionOnly && enable,
      ),
    );
    setState(() {});
  }

  String _status(FollowSource source, bool enabled) {
    if (!enabled) return zh ? '仅本机提醒' : 'Device alerts only';
    if (ComicSource.find(source.key) == null) {
      return zh ? '未安装，已停止同步' : 'Not installed. Sync paused.';
    }
    final total = privateFollow.sourceCount(source.key);
    return switch (privateFollow.issues[source.key]) {
      SourceIssue.login => zh ? '请登录或重新登录此源' : 'Sign in again to resume',
      SourceIssue.failed =>
        zh ? '部分查询失败，服务器会重试' : 'Some checks failed. Retrying.',
      SourceIssue.invalid => zh ? '有无法识别的漫画 ID' : 'Some IDs were invalid',
      null when total == 0 =>
        zh ? '加入追更文件夹后自动注册' : 'Auto-register when added to the folder',
      null => zh ? '已注册 $total 部' : '$total registered',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      privateFollow.state,
      ComicSourceManager(),
      LocalFavoritesManager(),
    ]),
    builder: (context, _) {
      final allowed = enabledFollowSources;
      final sources = FollowSource.values.where(
        (s) => ComicSource.find(s.key) != null || allowed.contains(s.key),
      );
      final colors = context.colorScheme;
      return ExpansionTile(
        key: const PageStorageKey('follow-server-sources'),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.cloud_sync_rounded),
        title: Text(zh ? '自动注册漫画源' : 'Automatic registration'),
        subtitle: Text(
          zh
              ? '每个源只需授权一次，未支持的源保留本机提醒'
              : 'Authorize each source once. Others use device alerts.',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        children: [
          for (final source in sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Material(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    SwitchListTile(
                      title: Text(title(source)),
                      subtitle: Text(
                        _status(source, allowed.contains(source.key)),
                      ),
                      value: allowed.contains(source.key),
                      onChanged: (value) => _change(source, value),
                    ),
                    if (source == FollowSource.copy &&
                        allowed.contains(source.key))
                      SwitchListTile(
                        secondary: const Icon(Icons.key_rounded),
                        title: Text(zh ? '同步拷贝登录令牌' : 'Sync CopyManga session'),
                        subtitle: Text(
                          zh
                              ? '可选。优先查询公开页，登录后自动更新令牌'
                              : 'Optional. Public pages first. Renews on login.',
                        ),
                        value: allowCopySession,
                        onChanged: (value) =>
                            _change(source, value, sessionOnly: true),
                      ),
                  ],
                ),
              ),
            ),
          if (sources.isEmpty)
            Text(zh ? '未安装已支持的漫画源' : 'No supported sources installed'),
        ],
      );
    },
  );
}
