part of 'follow_updates_page.dart';

class FollowModePicker extends StatelessWidget {
  const FollowModePicker({
    super.key,
    required this.status,
    required this.busy,
    required this.onBusy,
    required this.onRefresh,
  });

  final FollowNotificationState status;
  final bool busy;
  final ValueChanged<bool> onBusy;
  final Future<void> Function() onRefresh;

  bool get zh => App.locale.languageCode == 'zh';
  FollowNotifications get _notifications => FollowNotifications.instance;

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String text,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'.tl),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<bool?> _pair(BuildContext context) async {
    String manual = '';
    final input = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.qr_code_scanner_rounded),
        title: Text(zh ? '配对自建服务器' : 'Pair a self-hosted server'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                zh ? '在自己的服务器上运行 Docker 部署脚本，扫描终端显示的二维码。配对码 5 分钟内有效，只能用一次。' : 'Run the Docker setup script on your own server. Scan the single-use code in the terminal within 5 minutes.',
              ),
              if (App.androidEdition == 'foss') ...[
                const SizedBox(height: 12),
                Text(zh
                    ? 'FOSS 版仅支持 Docker 默认的定期拉取模式，请使用 up 生成配对码。'
                    : 'FOSS supports polling only. Generate your code with the default Docker up command.'),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, 'scan'),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: Text(zh ? '扫码配对' : 'Scan QR code'),
              ),
              const SizedBox(height: 16),
              TextField(
                enableSuggestions: false,
                autocorrect: false,
                obscureText: true,
                enableIMEPersonalizedLearning: false,
                maxLength: 1024,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: zh ? '或粘贴配对 JSON' : 'Or paste pairing JSON',
                  counterText: '',
                ),
                onChanged: (value) => manual = value,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'.tl),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'manual'),
            child: Text(zh ? '使用配对码' : 'Use code'),
          ),
        ],
      ),
    );
    if (input == null || !context.mounted) return null;
    final raw = input == 'scan'
        ? await _notifications.scanServer()
        : manual.trim();
    if (raw == null || !context.mounted) return null;
    final invite = FollowInvite.parse(raw);
    final address = invite.endpoint.toString();
    if (!await _confirm(
      context,
      zh ? '确认服务器地址' : 'Confirm the server',
      zh
          ? '$address\n\n仅连接自己控制的服务器。配对后所有漫画源默认关闭，请在「自动注册漫画源」中分别授权。'
          : '$address\n\nOnly connect to a server you control. All sources start off. Authorize them separately in Automatic registration.',
      zh ? '确认配对' : 'Pair',
    )) {
      return null;
    }
    if (App.androidEdition != 'fcm') return _notifications.savePair(invite);
    bool canceled = false;
    final paired = await _notifications.savePair(
      invite,
      confirmClient: (project) async {
        if (!context.mounted) return false;
        final accept = await _confirm(
          context,
          zh ? '配对自建 FCM' : 'Pair self-hosted FCM',
          zh
              ? '请确认这是你的 Firebase 项目 $project。为 com.github.gwx90.revenera.fcm 选择对应的 google-services.json。配置仅保存在本机，开启推送后将向 Google 注册设备。请勿选择服务账号私钥。'
              : 'Verify your Firebase project $project. Choose its google-services.json for com.github.gwx90.revenera.fcm. Configuration stays on this device. Enabling push registers this installation with Google. Never select a service account key.',
          zh ? '选择配置文件' : 'Choose config',
        );
        canceled = !accept;
        return accept;
      },
    );
    return canceled ? null : paired;
  }

  Future<void> _select(
    BuildContext context, {
    required bool server,
    bool forget = false,
  }) async {
    AppHaptics.select();
    onBusy(true);
    try {
      bool? changed;
      if (server && status.incompatible) throw const FollowProjectMismatch();
      if (forget) {
        if (!await _confirm(
          context,
          zh ? '忘记服务器？' : 'Forget this server?',
          zh ? '将移除手机上的配对信息。下次使用需要重新扫码授权。' : 'Remove this pairing from the device. You will need to scan and authorize sources again.',
          zh ? '忘记' : 'Forget',
        )) {
          return;
        }
        changed = await _notifications.forgetPair();
      } else if (server && !status.paired) {
        changed = await _pair(context);
      } else {
        if (!server &&
            !await _confirm(
              context,
              zh ? '切换到本机追更？' : 'Switch to this device?',
              zh ? '停止同步，请求服务器清除订阅和会话。手机保留配对和授权，下次切回时可恢复。' : 'Stop syncing and request deletion of subscriptions and sessions. Pairing and permissions stay on this device.',
              zh ? '切换到本机' : 'Use this device',
            )) {
          return;
        }
        changed = await _notifications.useServer(server);
      }
      if (changed == null) return;
      if (!changed) throw const FormatException();
      FollowUpdatesService.schedule(force: true);
      await privateFollow.refresh();
      if (context.mounted) await onRefresh();
    } on FollowPairInUse {
      if (context.mounted) {
        context.showMessage(
          message: zh ? '服务器已有订阅。请先在原设备切回本机追更，确认退订后重新生成配对码。' : 'This server has subscriptions. Switch the previous device to local checks before generating a fresh code.',
        );
      }
    } on FollowProjectMismatch {
      if (context.mounted) {
        context.showMessage(
          message: switch (App.androidEdition) {
            'foss' => zh
                ? 'FOSS 版不含 FCM。请使用 Docker 默认拉取模式重新生成配对码。'
                : 'FOSS does not include FCM. Generate a new code in Docker polling mode.',
            'fcm' => zh
                ? '未导入匹配的 Android 客户端配置。请核对包名和项目，重新生成配对码。'
                : 'No matching Android client was imported. Check the package and project, then generate a new code.',
            _ => zh
                ? '该服务器使用不同的 Firebase 项目。请用对应的自建客户端，或将 Docker 切回默认模式再生成配对码。'
                : 'This server needs a matching Firebase build. Use the matching client or generate a new code in Docker’s default mode.',
          },
        );
      }
    } catch (_) {
      if (context.mounted) {
        context.showMessage(
          message: zh ? '操作未完成，请检查服务器地址、证书和网络，或重新生成配对码。' : 'Check the address, certificate and connection, or generate a new code.',
        );
      }
    } finally {
      if (context.mounted) onBusy(false);
    }
  }

  Widget _option(BuildContext context, {required bool server}) {
    final selected = status.server == server;
    final colors = context.colorScheme;
    const outer = Radius.circular(28);
    const inner = Radius.circular(6);
    return Expanded(
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          backgroundColor: selected
              ? colors.primary
              : colors.surfaceContainerHigh,
          foregroundColor: selected ? colors.onPrimary : colors.onSurface,
          animationDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadiusDirectional.horizontal(
              start: selected || !server ? outer : inner,
              end: selected || server ? outer : inner,
            ),
          ),
        ),
        onPressed: busy
            ? null
            : selected
            ? () {}
            : () => _select(context, server: server),
        child: Semantics(
          selected: selected,
          inMutuallyExclusiveGroup: true,
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Icon(
                selected
                    ? Icons.check_rounded
                    : !server
                    ? Icons.phone_android_rounded
                    : status.paired
                    ? Icons.dns_rounded
                    : Icons.qr_code_scanner_rounded,
                size: 20,
              ),
              Text(
                server
                    ? (zh ? '自建服务器' : 'Self-hosted')
                    : (zh ? '本机' : 'Device'),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final description = status.incompatible
        ? zh
              ? '已保留私人配对。此安装包与原 Firebase 项目不匹配，暂用本机检查。'
              : 'Pairing preserved. Using device checks until a matching Firebase build is installed.'
        : !status.server
        ? zh
              ? '开启通知后，Android 约每 30 分钟联网检查一次。省电模式可能延迟提醒。'
              : 'With alerts on, Android checks online about every 30 minutes. Battery restrictions may delay checks.'
        : status.poll
        ? zh
              ? '服务器定期检查已授权的漫画。手机约每 30 分钟取回结果，不需要 Firebase。'
              : 'Your server checks authorized titles. The phone fetches results about every 30 minutes without Firebase.'
        : zh
        ? '使用已配对的私人 FCM 服务推送更新。'
        : 'Updates arrive through your paired private FCM service.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  zh ? '追更方式' : 'Update method',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (busy) const ExpressiveLoadingIndicator(size: 20),
            ],
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _option(context, server: false),
                const SizedBox(width: 2),
                _option(context, server: true),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          if (status.paired && status.endpoint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                status.endpoint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: colors.primary),
              ),
            ),
          if (status.removing)
            Text(zh ? '等待服务器确认已清除订阅' : 'Waiting for server to confirm removal')
          else if (status.scanned && !status.server && !status.incompatible)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: busy
                    ? null
                    : () => _select(context, server: false, forget: true),
                child: Text(zh ? '忘记服务器' : 'Forget server'),
              ),
            ),
        ],
      ),
    );
  }
}
