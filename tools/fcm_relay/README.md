# Android 追更通知

## 在手机选择追更方式

进入「首页 → 追更」，选择收藏夹，在「追更方式」选择本机或自建服务器，开启「追更通知」并允许系统通知。开源版无需注册账号，也没有官方推送服务器。旧版已有私人 FCM 配对的手机沿用原配置和授权，无需重新扫码。

| 方式 | 谁检查漫画源 | 如何收到通知 |
| --- | --- | --- |
| 本机（默认） | 手机直接访问漫画源 | Android WorkManager 联网时约每 30 分钟检查一次，显示本机通知 |
| 自建 Docker（默认部署） | 服务器检查获授权的作品，其余作品由手机检查 | 手机通过 WorkManager 定期取回更新，无需 Firebase |
| 自建 FCM | 服务器检查获授权的作品 | 仅 FCM 版和已配置的私人版支持。手机和服务器使用同一 Firebase 项目，原有 systemd 服务可继续使用 |

WorkManager 仅在有追更收藏夹、已开启通知且系统允许通知时安排后台检查。普通进程退出后 Android 仍可执行任务。[后台任务由 Android 调度](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work)，网络、省电或厂商限制可能延迟执行。系统设置中强行停止应用后需重新打开。未启用后台提醒时，仍可手动检查，应用在前台也会按原有规则每天检查。首次检查只记录基准。依赖更新日期的漫画源无法区分同一天内多次更新。

在自己的服务器进入 `tools/fcm_relay`，将下方示例替换为手机能访问的主机地址。

```sh
./follow.sh up 192.168.1.20
```

手机点「自建服务器 → 扫码配对」，允许相机权限，扫描终端显示的二维码。也可粘贴终端输出的单行 JSON。核对地址后确认配对，再展开「自动注册漫画源」授权。新配对不继承旧设备或其他服务器的授权。两个公开版均支持默认拉取模式。FOSS 版不含 Firebase，扫描 FCM 专用码会提示改用拉取模式。

切回「本机」会停止上传并请求清空服务器订阅和会话，手机保留配对。离线时请等恢复网络后确认清除成功。扫码配对的服务器随后可在手机上点「忘记服务器」。如果服务器不可信或手机丢失，还需在服务器上撤销密钥。点「发送测试通知」可核对通知通道，测试不会改变未读状态。

## 私人服务器主动追更

适合单台已配对的 Android 手机。在「首页 → 追更 → 自动注册漫画源」为每个源授权一次。之后只要往所选追更文件夹里增删漫画，手机就会按来源自动注册或撤销。授权保存在本机，不参与 WebDAV 同步。旧版已配对的设备沿用哔咔授权，新增来源默认关闭。当前支持下列来源。

| 来源 | 同步内容 | 服务端检查方式 |
| --- | --- | --- |
| 哔咔 | 漫画 ID 和已登录的会话令牌 | 固定的漫画详情接口，比较更新时间戳 |
| 拷贝漫画 | 默认仅漫画 ID，单独授权后可同步登录令牌 | 优先读取公开作品页的最后更新日期。仅在缺少日期或需要登录时，才能用已授权令牌查询固定的官方接口 |
| 百合会 | 仅漫画 ID | 读取公开作品页的更新时间，不使用账号 Cookie |
| 禁漫天堂（JM） | 数字作品编号，去掉可选的 JM 前缀 | 通过访客详情接口检查最大章节编号和页数，不使用账号凭据 |
| E-Hentai | 公开画廊编号和作品识别码 | 检查原画廊的新版列表，以最新画廊编号判断更新，不使用账号 Cookie |

服务器每 30 分钟串行检查一次，五个来源合计最多 500 部。首次读取建立基准，后续发现新版时，Docker 版记录更新供手机同步，FCM 版按批次发送数量提醒。只有日期的来源无法区分同一天内多次更新。服务器不下载漫画图片，不运行第三方脚本，不接受客户端指定的任意网址。未支持的源继续由手机检查。

JM 和 E-Hentai 只支持访客能查询的作品。E-Hentai 仅从标准 `e-hentai.org/g/编号/识别码/` 地址提取作品标识，不同步 ExHentai 地址。原画廊消失、访问受限或新版未在原画廊列出时可能无法追踪。JM 同一章节只替换内容、页数未增加时可能无法识别。两者均不上传账号令牌、Cookie 或完整链接。

手机启动、恢复运行、登录状态或追更列表变化时，通过绑定证书的 HTTPS 连接更新安装 ID 和已授权的信息。服务器把这些数据保存在受目录及文件权限保护的 SQLite 文件中。会话令牌具有账号访问权限，需保护服务器和备份。服务器不需要账号密码。FCM 消息只携带事件类型、随机标识、数量和签名，不含漫画信息或登录令牌。

登录过期时只暂停对应来源并尝试发出提醒。打开应用让漫画源续期，必要时重新登录。关闭单个来源后，清除该源的会话及订阅。退出哔咔会取消哔咔的订阅，拷贝漫画登出后仅使用公开页。关闭追更通知或取消追更文件夹会请求清除设备、会话、列表和待发送事件。离线时需恢复联网并打开应用，让取消请求完成。卸载前请确认服务器已取消订阅。

### 单用户 Docker 快速启动（默认 poll）

在装有 Docker Engine 25+ 和 Compose v2.20.2+ 的主机上进入 `tools/fcm_relay/`。将示例地址换成手机能直连的服务器 IPv4 或 DNS 名称，不带协议、路径或端口。先限制防火墙访问范围，建议只对可信局域网或 VPN 开放。运行：

```sh
./follow.sh up 192.168.1.20
```

命令构建镜像、等待服务就绪，在当前终端显示二维码和可复制的单行 JSON。请使用支持该协议的客户端扫码或粘贴。二维码由容器内的 qrencode 本地生成，不上传。无需接入 ReVenera 官方服务、Firebase、Google Play 或其他推送中转。构建需下载基础镜像和软件包，运行时服务器仍需能访问所选漫画源。旧版仅接受 PEM 配对文件的客户端需升级。

- 默认发布所有主机接口的 TCP 8787 到容器 8787。要改端口，运行 `FOLLOW_PORT=9443 ./follow.sh up 192.168.1.20`，重新生成时也传入相同变量。不要使用会替换服务器证书的 TLS 终止代理。
- `./follow.sh pair 192.168.1.20` 仅重新出码，不重启服务。码有效期 300 秒，只可兑换一次，新码立即替换未使用的旧码。普通容器启动、重启不会出码。保护终端历史输出和剪贴板，勿分享截图。已兑换的设备继续使用原 Bearer，重新出码无法撤销它。
- 容器以 UID/GID 65532 运行，根文件系统只读。首次启动在专用卷 `follow-data` 的 `/data` 下生成自签证书（10 年）、私钥和随机授权密钥。订阅、令牌、更新记录和临时码摘要保存在卷中。限制 Docker 权限，保护备份。不要与旧 FCM 实例共用数据库或运行多个副本。
- 服务器每 30 分钟左右检查，首次建立基准。手机在下一次同步时获取更新，后台受限或离线会延迟，没有即时推送，`/v1/test` 返回 409。

**换手机前，请先在旧手机上切回本机模式，联网确认服务器已取消订阅，再生成新码配对。** Docker 的 poll 和 FCM 都只允许一台手机。首次同步后，即使列表为空，设备仍保持注册，直到服务器收到 `/v1/unsubscribe`。这期间兑换有效邀请码会返回 HTTP 409，不返回授权密钥，该码也随即失效。其他安装 ID 同步同样返回 409，空列表不会清除原手机的追更。

#### 可选的自建 FCM 推送

需要即时推送时，选择此模式。它直接使用自建 Firebase 项目的 FCM HTTP v1，手机需要支持 Google Play 服务。无需接入 ReVenera 的服务器。默认 poll 不加载以下目录，也不需要 Firebase。

1. 在独立的 Firebase 项目启用 FCM HTTP v1，为公开 FCM 版注册 Android 应用 `com.github.gwx90.revenera.fcm`，将对应的 Android 客户端配置 `google-services.json` 放到手机上。公开 FCM 版无需重新编译。已有私人构建继续沿用原包名和内置客户端配置。
2. 在该项目创建名为 `revenera-sender` 的专用服务账号，只授予 `cloudmessaging.messages.create`。服务端按 `revenera-sender@<项目ID>.iam.gserviceaccount.com` 推导账号。为它注册与本机 RSA 签名私钥对应的 X.509 公钥证书。签名私钥与自动生成的 HTTPS 私钥分开。
3. 在 Docker 主机的仓库外创建专用目录 `/etc/revenera-follow-fcm/`。目录和文件可设为 root 所有、组 65532，权限分别为 0750 和 0640，确保容器用户可读且其他普通用户不可读。目录只放以下文件，Compose 将其只读挂载到 `/run/follow-fcm`，不会自动创建缺失目录。

   | 文件 | 内容 |
   | --- | --- |
   | `project.json` | 仅含 `{"project":"your-firebase-project-id"}`，将占位值换成自建项目的 **Project ID**，不要填项目编号、应用 ID 或显示名称 |
   | `sender.pem` | 该服务账号对应的无口令 RSA 签名私钥，仅限服务器使用 |
   | `sources.json` | 可选，格式见下节。未配置时仍可检查公开来源 |

   不要放入服务账号 JSON、Android 配置文件或旧服务器配置。禁止将私钥和配置放入 Git、构建目录、镜像、二维码、手机、命令行参数或日志。不要把真实配置粘贴到终端。更新挂载文件后重启服务加载。

4. 在本目录运行：

   ```sh
   ./follow.sh up-fcm 192.168.1.20
   ```

   脚本使用独立 Compose 项目 `revenera-follow-fcm` 和卷 `fcm-data`。首次使用请确认项目名和卷名未被占用，切勿挂接生产卷或复制其他实例的数据。端口规则同上，若与 poll 同机运行请设置不同的 `FOLLOW_PORT`。配置缺失、私钥校验失败或卷已绑定另一项目时启动失败，不会切回 poll。启动时仅做本地检查，首次发送测试通知才能验证远端授权。

5. 在 FCM 版扫码并核对项目 ID，确认后用系统文件选择器打开对应的 `google-services.json`。请勿选择服务账号文件。应用检查包名、项目和客户端字段，只保存配对所需的字段，不上传配置文件。取消导入或配置不符时不会保存配对，原码已消耗，运行 `./follow.sh pair-fcm 192.168.1.20` 重新出码。若服务器选错项目，需为正确项目使用全新卷。同项目正常重启会保留证书、Bearer、安装 ID 和订阅。
6. 开启「追更通知」并授权需要的漫画源，点击「发送测试通知」。启用推送后手机会向 Google 注册，并向自己的服务器提供接收推送所需的安装标识。选择「忘记服务器」可清除手机为这次配对保存的客户端配置。

旧手机不再可信时须重置卷以撤销 Bearer。推送使用原有 FCM 签名协议，`/v1/test` 成功返回 202。

#### 漫画源参数

百合会、公开 E-Hentai 和拷贝漫画公开页无需额外参数。哔咔需要顶层 `api`、`signature` 和手机授权的登录令牌。JM 需要 `jm` 对象。拷贝漫画登录回退需要 `copy_manga` 对象及手机授权。字段含义见下方 systemd 配置表。只将所需的源参数写成一个 JSON 对象，不放账号、会话、FCM 或服务器密钥。缺少必要参数的查询会计入对应源的 `failed`。

FCM 模式从上述只读目录加载。poll 模式在构建目录外准备好文件后，可从标准输入写入卷并重启加载：

```sh
docker compose exec -T follow sh -c 'umask 077; python3 -m json.tool > /data/sources.tmp && mv /data/sources.tmp /data/sources.json' < /path/to/sources.json
docker compose restart follow
```

#### 配对与同步协议

二维码为紧凑 JSON `{"v":1,"endpoint":"https://host:8787","pin":"…","code":"…"}`。客户端先对同一 TLS 连接的叶证书 DER 计算 SHA-256，与 `pin`（64 位小写十六进制）严格比较，匹配后才发送 `POST /v2/pair`，不跟随重定向。后续请求也必须固定证书。所有请求均为 `application/json`，带 Content-Length。

- 配对请求仅含 `{"code":"…"}`，码为 32 字节安全随机数的 64 位小写十六进制。成功返回 HTTP 200。默认响应为 `{"secret":"…","transport":"poll"}`，自建 FCM 响应为 `{"secret":"…","transport":"fcm","project":"your-firebase-project-id"}`。secret 同为 64 位小写十六进制。错误、过期、重放返回 403，结构错误返回 400。仅 Docker 版开放配对接口。
- `POST /v2/sync` 使用 `Authorization: Bearer <secret>`。FCM 模式使用匹配项目的 22 字符 Firebase Installation ID。poll 模式由手机独立生成并持久化 16 字节安全随机数，以无填充 Base64URL 编码成 22 字符的 `registration`，不使用 FCM ID。示例请求为 `{"registration":"abcdefghijklmnopqrstuv","sources":{"baihehui":{"ids":["12"],"token":""}}}`。
- 保留 `active`、`sources`。poll 的 `changes` 按来源和 ID 返回最近检测到版本增长的 Unix 秒，例如 `{"baihehui":{"12":1700000000}}`。五个源都支持，重复同步由客户端按标记去重。过期时同时返回 `issues` 如 `{"picacg":"login"}` 和 `sources.picacg.expired=true`。没有变化或问题时对应对象为空。poll 不生成推送队列。

#### 撤销与清理

使用原 Bearer 调用 `POST /v1/unsubscribe`，请求体为 `{}`，清除订阅、会话和设备记录，授权密钥仍有效。下列命令默认针对 poll。管理 FCM 实例时，将 `docker compose` 替换为 `docker compose -p revenera-follow-fcm -f compose.yaml -f compose.fcm.yaml`，删除卷不会删除外部只读目录。停用 FCM 时还应撤销服务账号签名公钥并单独清理外部文件。`docker compose down` 保留数据。若手机丢失、密钥泄漏或要彻底撤销，在此目录运行 **`docker compose down -v` 会永久删除整个专用卷**，包括源参数、证书和追更基准。重新启动后需重新配置和配对。另行清理备份，必要时在漫画源撤销会话。

### 原有 systemd + FCM 部署与配对

1. 为下文指定的 Android 包名准备 Firebase 客户端配置，启用 FCM HTTP v1。创建专用服务账号 `revenera-sender`，仅授予 `cloudmessaging.messages.create`。在受控环境生成 RSA 签名密钥，将对应的 X.509 公钥证书注册到该服务账号。私钥只留在服务器。
2. 服务器需要 Python 3.10 以上、OpenSSL 和支持 `LoadCredential` 的 systemd。将 `private_server.py`、`checker.py`、`source_metadata.py` 和 `fcm_sender.py` 放在 root 拥有的 `/opt/revenera/`。选择独立、可访问的空闲 TCP 端口，不需要改动现有反向代理或转发规则。
3. 创建仅 root 可访问的 `/etc/revenera/`，文件权限设为 0600。放入签名私钥 `sender.pem`、具有服务器 IPv4 地址 SAN 的 TLS 证书 `https.crt` 及对应私钥 `https.pem`。在同一目录写入 `server.json`，各字段如下。

   | 字段 | 内容 |
   | --- | --- |
   | `project` | Firebase 项目 ID |
   | `port` | 独立 TCP 端口，整数 |
   | `secret` | 每台服务器单独生成的 32 字节安全随机数，编码为 64 位小写十六进制 |
   | `api` 和 `signature` | 与已安装哔咔源匹配的接口参数，不含任何用户凭据 |
   | `copy_manga` | 可选对象，包含与拷贝漫画源版本匹配的 `signature`（Base64）和 `umstring`，仅登录接口需要 |
   | `jm` | 使用 JM 访客接口时配置。对象的 `version`、`auth` 和 `data` 分别对应已安装漫画源的 `jmVersion`、`jmAuthKey` 和访客详情请求的 `kJmSecret`，与个人账号无关，仅保留在服务器配置中 |

4. 将本目录的 `revenera-follow.service` 安装到 `/etc/systemd/system/`。运行 `systemctl daemon-reload` 和 `systemctl enable --now revenera-follow.service`。服务使用独立动态用户和 `/var/lib/revenera-follow/`，CPU 配额为单核的 20%，内存上限为 144 MiB。
5. 使用匹配的 `android/app/google-services.json` 构建并安装应用。通过受信任的本地通道将 JSON 配对文件放入应用私有的 `no_backup/revenera_push.json`，字段为 `endpoint`（形如 `https://192.0.2.1:8787`，无尾斜线）、`certPem`（完整的 TLS 公共证书 PEM）和 `secret`（与服务器相同）。可调试版本可通过已授权的 USB ADB 和 `run-as` 从标准输入写入。不要将配对文件放入 APK、应用导出、公共目录或 Git。该文件不会随应用数据自动备份，卸载或清除数据后需重新配对。
6. 打开应用，选择追更文件夹并开启通知。展开「自动注册漫画源」，授权需要在服务器上检查的来源。待追更页显示同步成功后可发送测试通知。Android 需支持 Google Play 服务并允许追更通知。[从系统设置强行停止应用后通常需重新打开](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages)。

以后覆盖安装需沿用相同包名、签名和不低于原安装包的版本号。例如已安装的个人 arm64 测试版版本号为 1634 时，可以用 `flutter build apk --profile --target-platform android-arm64 --build-number=1634` 构建，用 `adb install -r` 覆盖安装并保留配对。请勿分发个人测试包。

### 自动注册协议与升级

手机通过 `POST /v2/sync` 发送当前完整订阅。请求包含安装 ID `registration` 和按来源标识分组的 `sources`。每个条目只有 `ids` 和 `token`，公开查询时令牌为空字符串。缺省的来源解除订阅。服务端按来源和漫画 ID 联合去重，每个来源独立管理登录失效、限流与重试。响应的 `sources` 分别报告注册数量、登录过期状态和失败数。

在 FCM 模式下，对于 `jm` 和 `ehentai`，服务端仅在版本变化后通过配对连接的同步响应返回 `changes`，按来源和作品标识记录最近发现更新的 Unix 秒数。手机据此在追更页标记对应作品，即使原作的上传日期不变也能辨认更新。已读后再次同步相同标记不会重复提醒。FCM 消息和状态接口不包含这些标识。

升级时先更新服务端，再覆盖安装手机端。旧数据库首次启动时在事务中迁移并保留追更基准。旧客户端的 `/v1/sync` 只声明哔咔的完整订阅，使用旧客户端同步会清除其他来源。不要将同一个配对文件分发给多台设备。

### 验证与维护

- 用 `systemctl status revenera-follow.service` 核对进程。定期检查 TLS 证书和签名公钥的有效期，轮换 TLS 证书后同步更换手机配对文件，重启该服务即可。服务端状态库为 `/var/lib/revenera-follow/follow.sqlite3`。
- 诊断接口仅接受有 `Content-Length` 的 JSON POST。客户端须验证配对证书并携带 `Authorization: Bearer <secret>`。勿在命令行参数或日志中写入密钥。给 `/v1/status` 发送空对象，核对 `registered`、`active`、`initialized`、`lastCheck`、`nextCheck`、`expired`、`failed` 和 `pending`，时间为 Unix 秒。
- 发送失败的事件保存在 SQLite 中，5 分钟后重试，手机按事件标识去重。查询失败一般等 5 分钟，遇到限流等 30 分钟。出现 401 时需同步新会话。
- 在设备上回到桌面，确认应用没有进程且包没有被强行停止，再给 `/v1/test` 发送空对象。HTTP 202 表示 FCM 已受理，还要在手机通知栏核对「测试成功 · FCM 推送」。仅此测试会使用数量 0 的追更预览消息，不修改真实追更基准。
- 如需停用，先在手机关闭通知并确认服务器 `registered=false`。也可向 `/v1/unsubscribe` 发送空对象清空订阅。用 `systemctl disable --now revenera-follow.service` 单独停用服务，并在永久下线时撤销该服务账号的签名密钥。

## 可选的 Cloud Run 转发服务

适用于个人设备或小范围分发。拥有 Firebase 项目后，按下列顺序配置。

1. 在 Firebase 为 `com.github.gwx90.revenera` 注册 Android 应用，下载匹配的客户端配置放到 `android/app/google-services.json`。该文件已加入 Git 忽略列表。不要使用服务账号密钥代替客户端文件。
2. 启用 Firebase Cloud Messaging API。为 Cloud Run 创建专用服务账号，在目标项目仅授予它发送权限 `cloudmessaging.messages.create`。服务使用 [Cloud Run 运行身份](https://docs.cloud.google.com/run/docs/securing/service-identity)从元数据服务获取短期访问令牌。无需向应用、容器或仓库写入私钥。
3. 在本目录构建并部署 `Dockerfile` 到 Cloud Run。设置环境变量 `GOOGLE_CLOUD_PROJECT` 为 Firebase 项目 ID，初始 `REVENERA_FCM_DEVICES` 留空。只暴露 HTTPS 入口，客户端请求无需 Google 登录，服务按设备指纹筛选。空名单拒绝所有发送。建议限制实例数和入口请求速率，不记录请求体。部署可能产生云服务费用。
4. 在仓库根目录构建 Android 应用，替换下面的示例域名。地址不得包含账号、查询参数或重定向。

   ```sh
   flutter build apk --dart-define=REVENERA_FCM_RELAY=https://example.invalid/v1/updates
   ```

5. 在手机开启「追更通知」，点「FCM 设备指纹」，复制 64 位十六进制字符串。将它写入 Cloud Run 的 `REVENERA_FCM_DEVICES` 环境变量，再部署新修订版。多台设备用英文逗号分隔。重装、清除数据或安装 ID 轮换后需要重新核对指纹，移除旧指纹。未配对或没有 Google Play 服务时仍可使用本机提醒。

客户端使用 [Firebase 安装 ID](https://firebase.google.com/docs/cloud-messaging/migrate/tokens-to-fids) 注册。发送端只接受 `POST /v1/updates` 的两个字段 `registration`（安装 ID）和 `eventId`（随机事件标识），核对安装 ID 的 SHA-256 指纹后调用 [FCM HTTP v1](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages)。设备指纹用于限定目标设备，不能代替用户身份认证。此服务不支持任意通知文案或任意收件人，不适合作为开放的多租户推送服务。

FCM 负载只含事件标识。手机从本机读取待提醒的数量，拒绝未知、已展示的事件和带通知文案的消息。发送端返回 HTTP 202 表示 FCM 受理。请求失败立即回退，受理后 12 秒仍未收到时由运行中的客户端尝试本机提醒。通知权限被拒绝或开关关闭后，两个通道都会停止展示。

## 验证

在仓库根目录运行以下命令。发送端测试使用本地 HTTP 和模拟的 Google 接口，无需网络或密钥。

```sh
python3 -B -m unittest discover -s tools/fcm_relay
flutter test test/follow_notifications_test.dart
flutter test test/private_follow_test.dart test/follow_mode_test.dart test/follow_worker_test.dart
flutter test test/native/follow_pair_smoke.dart test/native/follow_work_smoke.dart
flutter test test/native/removal_smoke.dart
```

联调 Cloud Run 转发服务时先在测试源建立日期基准，再把日期往后调并执行检查。检查服务是否返回 202，以及手机是否只收到一条且能打开追更页。暂时移除该设备指纹后重复测试，预期服务返回 403，手机仍收到一条本机通知。请使用测试数据，避免改动日常收藏。
