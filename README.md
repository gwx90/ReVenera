<p align="center">
  <img src="doc/images/revenera.svg" width="96" height="96" alt="ReVenera 合写图标">
</p>
<h1 align="center">ReVenera</h1>

<p align="center">支持离线阅读与自动追更的开源漫画阅读器</p>
<p align="center">
  <a href="https://github.com/gwx90/ReVenera/releases/latest"><strong>下载公开版</strong></a>
  · <a href="#android-版本和数据迁移">选择版本</a>
  · <a href="#漫画源">漫画源</a>
  · <a href="tools/fcm_relay/README.md">自建追更</a>
</p>

<p align="center">
  <a href="doc/images/home.png"><img src="doc/images/home.png" width="30%" alt="首页的每日推荐、继续阅读和悬浮底栏"></a>&nbsp;
  <a href="doc/images/details.png"><img src="doc/images/details.png" width="30%" alt="深色模式下的漫画详情、阅读入口和章节列表"></a>&nbsp;
  <a href="doc/images/appearance.png"><img src="doc/images/appearance.png" width="30%" alt="外观设置中的莫奈取色、应用图标和悬浮底栏"></a>
</p>
<p align="center"><sub>演示数据 · 点击截图查看大图</sub></p>

ReVenera 是基于 [Venera](https://github.com/venera-app/venera) 的独立维护分支，遵循 [GPL v3](LICENSE)。支持本地漫画、JavaScript 漫画源、下载、收藏、阅读历史及 WebDAV 同步。

界面采用 Material 3 Expressive 风格，下拉菜单和悬浮底栏的交互参考了 [InstallerX-Revived](https://github.com/wxxsfxyzm/InstallerX-Revived)。

## 首页与阅读

默认布局中，首页的搜索按钮在应用名和设置之间，窄屏或大字号下只显示放大镜。宽屏设备可从侧栏搜索。「继续阅读」用波浪线显示当前章节的阅读进度。点封面或书名查看详情，点播放按钮回到上次读到的章节和页码。完整阅读记录在「历史」中，导入文件请进入「本地 → 导入漫画」。

「每日推荐」会露出下一本的封面。左右滑动或轻点窄边可以循环换书，点大图查看详情。只有一本时显示整张卡片。点右上角的筛选按钮，或进入「设置 → 发现 → 每日推荐」，可以指定漫画源、多选标签、输入自定义标签或关闭推荐。未选标签时，应用会请求已启用的发现页。选了标签后，应用优先读取对应分类，自定义标签会发送给选定范围内已启用搜索的漫画源。推荐结果按天缓存在本机，不写入搜索历史。点刷新按钮可重新请求推荐，优先显示当前卡片组之外的作品。刷新失败时保留原有推荐。

「历史」「本地」「追更」「图片收藏」支持左右滑动移除。删除图标会随手指移动逐渐放大，划过卡片宽度的 40% 时会有一次触感反馈。移除后，其余卡片自动补位。每条记录有独立的 15 秒撤销时间。连续移除时，右下角倒计时按钮会标出可恢复的数量，每点一次恢复最近的一条。离开页面后撤销入口关闭。本地漫画默认保留磁盘文件、收藏和历史，勾选删除文件后会等到撤销时间结束，再清理能确认归属且未被复用的本地目录。取消追更会从当前追更收藏夹移除这本漫画，其他收藏夹不受影响。图片收藏中滑动标题可移除整组，滑动缩略图可浏览，多选可移除指定图片。整组移除时一次恢复整组，多选移除时逐张恢复。

漫画详情页会按漫画源支持的功能显示阅读、收藏、下载等操作。读过的漫画会显示进度和上次阅读位置，可直接继续阅读或从头开始。

## 追更通知

Android 用户可在「首页 → 追更」选择收藏夹，打开「追更通知」并允许系统通知。首次检查建立基准，后续发现更新时汇总提醒。可随时在「追更方式」中切换。

- **本机**是新安装的默认方式。WorkManager 约每 30 分钟在联网时检查一次，应用进程退出后仍可调度，省电限制可能推迟检查。无需 Firebase 或自己的服务器。设备直接访问所选漫画源，不向追更服务器同步订阅或账号。
- **自建服务器**支持 [Docker 一键部署和扫码配对](tools/fcm_relay/README.md)。默认由服务器检查，手机定期取回结果并显示本机通知。也可使用与客户端匹配的私人 Firebase 项目发送 FCM 推送。每个漫画源独立授权，项目不提供公共推送服务。

## 外观与交互

「发现」和漫画列表支持下拉刷新，加载过程中保留当前内容。短暂等待采用主题色形变动画，已知大小的图片显示实际加载进度。轮播和刷新交互参考了 [Zhihu Hyperion](https://github.com/eltavine/Zhihu-Hyperion)，封面缓存校验和请求去重参考了 [Venera Prime](https://github.com/venera-app/venera-prime)。

轻点首页「漫画源」右侧的太阳或月亮，可以切换浅色和深色模式。长按按钮可选择「跟随系统」。这两种操作与「设置 → 外观」中的主题模式同步，保留当前配色。

- **莫奈取色**在 Android 12 及以上使用系统壁纸配色。点选色块可改用固定颜色，关闭莫奈取色时会恢复上次手选的颜色。
- **触感反馈**在 Android 和 iOS 上默认开启，可在「设置 → 外观」中关闭。点按按钮时轻震一次，长按漫画源预览、漫画封面等控件时先轻后重，两次相隔约 90 毫秒。切换选项或松开滑杆时会有一次更轻的反馈。
- **悬浮底栏**默认关闭。开启后，在窄屏上轻点标签或左右拖动底栏即可切页。选中底色会包住图标和文字。选中动效和页面转场参考了 [PixelPlayer](https://github.com/PixelPlayerHQ/PixelPlayer)。宽屏仍显示侧栏。
- **在底栏旁显示搜索**仅在开启悬浮底栏后可见，默认开启。点右侧的花形搜索按钮，底栏会原位展开为搜索框。单源和聚合搜索的结果页都保留底部输入框，改词后点放大镜或用键盘提交即可重搜。单源结果页还可以点筛选图标切换漫画源。退出搜索时底栏收回，保留原来的标签页和每日推荐位置。单独关闭此选项可保留悬浮底栏，并将搜索按钮移回顶栏。

阅读进度条和设置中的滑杆参考了 [Zhihu Hyperion 的阅读设置](https://github.com/eltavine/Zhihu-Hyperion/blob/1c43582346e4a110ec20ddccfdab24c32e213509/shared/src/commonMain/kotlin/com/github/zly2006/zhihu/ui/subscreens/AppearanceSettingsScreen.kt#L690-L749)，用圆点标出档位，竖线标出当前位置。阅读进度条会随翻页方向反转。

在支持预测性返回的 Android 14 及以上设备上，使用系统返回手势时可以预览上一页。滑回屏幕边缘可取消返回。

## 漫画源

从首页进入「漫画源」，直接选择「Venera 原版」或「社区增强」，搜索需要的漫画源并点「添加」。两个目录都随应用提供，离线也能浏览随包清单。打开目录时应用会尝试联网刷新，下载脚本需要网络。

- [Venera 原版](https://github.com/venera-app/venera-configs)是首次使用时选中的目录。CDN 访问失败时会尝试同仓库的 GitHub Raw 地址。
- [社区增强](https://github.com/Souitou-iop/venerax-configs-enhanced)由 Souitou-iop 维护。两个目录中同名的源可能有不同版本和下载地址。
- 也可以在「仓库地址」中输入自定义 `index.json`，或从「添加漫画源」导入本地 JS 文件或脚本地址。成功读取后，应用会记住当前目录用于检查更新，切换到内置目录后仍可使用上次的自定义目录。
- 浏览目录和检查更新只读取清单。安装或更新时应用会执行脚本，请先确认自己信任发布者。切换目录不会自动替换已安装的脚本。

[漫画源格式与开发](doc/comic_source.md) · [无界面命令](doc/headless_doc.md)

## Android 版本和数据迁移

公开版提供两个独立安装包，都默认通过 WorkManager 在本机追更，也支持扫码配对自建 Docker 服务并定期拉取更新。

| 版本 | Android 应用 ID | 如何选择 |
| --- | --- | --- |
| **ReVenera FOSS** | `com.github.gwx90.revenera.foss` | 不含 Firebase 和 Google Play 服务 SDK。应用更新交给分发商店，启动时跳过应用及漫画源更新检查。仍可手动刷新漫画源、联网阅读和追更。 |
| **ReVenera FCM** | `com.github.gwx90.revenera.fcm` | 额外支持通过自建服务器和自己的 Firebase 项目推送。未预置项目或公共推送服务器，默认关闭 FCM 自动注册。 |

需要即时推送时，安装 FCM 版，在自己的 Firebase 项目中登记上表的 FCM 包名，按[自建 FCM 推送说明](tools/fcm_relay/README.md#可选的自建-fcm-推送)部署。在手机上扫码、核对项目并导入该 Android 应用的 `google-services.json`，无需自行编译。私钥只能存放在服务器上。

在「设置 → 外观 → 应用图标」中可以切换「合写」和「经典 V」。切换后，应用会同步更新桌面入口和最近任务的图标。Android 12 及以上从桌面冷启动时，启动页也会跟随选择。主题配色由桌面启动器控制，部分系统的最近任务和「应用详情」仍使用安装包的默认图标。

<details>
<summary>白龙娘彩蛋与图标署名</summary>

在首页左上角连续轻点 ReVenera 标志 8 次，即可解锁「白龙娘」。选「先不换」会保留当前图标，之后可在「设置 → 外观 → 应用图标」里切换。解锁和图标选择只保存在本机。

白龙娘的角色原设来自 [ZipZipPipe《龙娘三视图》](https://www.bilibili.com/opus/1238613841710940181)。ReVenera 图标经 AI 辅助改绘。原作者允许非商业用途。[彩色与单色图标](android/app/src/dragonIcons/res/drawable-xxxhdpi) 仅供非商业使用，单独标注，与程序代码的 GPLv3 许可分开。两个公开版的默认安装包都含有这两张图，即使没有解锁彩蛋也是如此。

</details>

FOSS、FCM 和已停止构建的旧私人版拥有独立的包名、数据目录和通知权限。更换版本时，请先保留原应用和备份。

1. 从原应用「设置 → 应用」导出数据。备份中可能含登录会话，请加密保管，另行保存本地漫画和下载目录。
2. 在目标版本配对服务器之前导入，核对历史、收藏和追更文件夹。代理、访问验证、WebDAV 和图标需要单独确认。
3. 原有推送配对、来源授权和 Firebase 安装 ID 不随普通备份迁移。按[推送说明](tools/fcm_relay/README.md)为新安装配对，仅授权所需来源。确认通知送达后再处理旧应用。

## GitHub Actions 构建

打开 [Actions → Build Android APKs](https://github.com/gwx90/ReVenera/actions/workflows/android.yml)，点 **Run workflow**，选择 `master` 分支。手动构建的安装包从该次运行的 **Artifacts** 下载，手动签名也不会发布 Release。

| 选项 | 用法 |
| --- | --- |
| 构建版本 | `both` 同时构建 FOSS 和 FCM，也可单选 `foss` 或 `fcm`。 |
| 排除白龙娘 | 勾选后移除非商业图标和解锁入口，产物名称带 `-no-dragon`。 |
| 申请正式签名 | 勾选后先编译。维护者核对提交和未签名包后，在 **Review deployments** 中批准 `android-signing`，独立任务才会签名。 |

`master` 收到应用代码、资源、依赖或 Android 构建配置的更新时，自动构建两版。每版有通用、ARM64、ARMv7 和 x86_64 四个 APK，压缩包内附 `SHA256SUMS`。`unsigned-*` 保留 7 天，无法直接安装。需要覆盖正式版时，请下载 `signed-*`（保留 14 天），选择与已安装版本相同的版本类型、架构及相同或更高的版本号。

编译任务无需密钥或 Firebase 配置。正式签名任务仅使用受保护环境里的公开版签名库和口令，校验证书与历史发行版一致。Fork 可以直接构建未签名包，使用自己的发行证书时应独立配置环境保护、签名库和证书指纹。

### 发布 Android 正式版

1. 在同一次推送中提高 `pubspec.yaml` 的版本号和构建号（格式为 `X.Y.Z+N`），同步更新 `lib/foundation/app.dart` 的版本号。可以在 `doc/releases/X.Y.Z.md` 用中文写本次更新内容，下载链接和校验文件由工作流补上。
2. 公开仓库 `master` 上的常规推送会比较推送前后的版本号。版本号未升高时只构建。检测到新版后，两版都构建成功才会请求审批。请在 **Review deployments** 核对提交、版本、测试结果和安装包，批准 `android-signing` 即同意签名并公开发布。
3. 通过签名和完整性校验后，工作流给本次构建的提交创建 `vX.Y.Z` 标签，发布 8 个正式 APK 和 `SHA256SUMS`。请勿预先创建标签或同名草稿。若已有同版本或更高版本，发布任务会停止。遇到上传中断，请先检查标签和草稿，避免重复发布。

## 本地构建

使用 Flutter 3.50.1（Dart 3.14）和 [rustup](https://rustup.rs/)。Rust 版本及交叉编译目标见 [rust-toolchain.toml](rust-toolchain.toml)。如同时安装了多套 Rust，请确保 rustup 的工具目录在 PATH 中排在其他 Rust 发行版之前。

Android 构建使用 **JDK 25**、Android SDK 36 和 Flutter 指定的 NDK 28.2.13676358。Gradle 守护进程和应用编译工具链均使用 JDK 25，Java 与 Kotlin 的字节码目标保持为 17。项目从本地查找 JDK，不指定发行商。

先用 `flutter doctor -v` 检查 Flutter 选用的 Java 路径。直接运行 Gradle 时，请将 `JAVA_HOME` 指向完整的 JDK 25。若 macOS 上的 Android Studio 自带 JDK 25，可在当前终端运行以下命令。

```sh
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
(cd android && ./gradlew --version)
```

确认环境后，在项目根目录构建。

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
python3 tools/build_android.py
```

脚本使用 Python 3 和 Android SDK Build Tools，依次构建并核验两个公开版。每版在 `build/public/<版本类型>/<版本号>/` 下生成 ARM64、ARMv7、x86_64 和通用 APK。只构建一版时使用 `python3 tools/build_android.py foss` 或 `python3 tools/build_android.py fcm`。两版均忽略工作区的私人 Firebase 项目和私人图标。

没有签名配置时输出未签名的 Release 包。Flutter 可能在编译产物中保留本机构建路径。在 macOS 或 Linux 上本地发行时，建议从个人主目录之外的干净副本构建。脚本会检查签名发行包的原生库中是否包含个人主目录路径。对外发布前配置自己的签名和 `android/key.properties`，运行 `python3 tools/build_android.py both --require-signed` 拒绝未签名包和默认调试签名。不要提交密钥。

需要完全排除非商业素材时，请使用 `python3 tools/build_android.py foss --no-dragon`。该选项同样支持 `fcm` 和 `both`，结果单独存放在 `build/public-no-dragon/`。这种构建只提供「合写」和「经典 V」，不包含白龙娘图标或解锁入口，可以在移除 `android/app/src/dragonIcons` 的源码树中构建。

直接用 Flutter 构建不含非商业素材和 Firebase 依赖的 FOSS 版时，可运行以下命令。此配置也无需 `android/app/src/fcm`。

```sh
ORG_GRADLE_PROJECT_reveneraEdition=foss ORG_GRADLE_PROJECT_reveneraDragonIcon=false flutter build apk --release --no-pub
```

直接调用 Flutter 默认构建 FOSS。构建 FCM 版可指定 `ORG_GRADLE_PROJECT_reveneraEdition=fcm`。两种构建都不会读取工作区内的 `google-services.json`。旧参数 `ORG_GRADLE_PROJECT_reveneraNoFirebase=true` 仍可强制使用 FOSS。

调试包使用 Android 本地调试签名。在 Flutter 测试进程能加载 flutter_qjs 原生库的机器上，还可以运行以下集成测试。

```sh
flutter test --no-pub test/native/home_smoke.dart test/native/source_update.dart
```

## 致谢

感谢 [Venera 上游项目及贡献者](https://github.com/venera-app/venera)、漫画源作者，以及提供中文标签翻译的 [EhTagTranslation](https://github.com/EhTagTranslation/Database)。
