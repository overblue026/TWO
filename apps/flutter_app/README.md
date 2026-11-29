# TWO Android、Huawei Watch 3 和 Web

正式入口为 `lib/main.dart`。公开源码默认连接保留域名 `https://api.two.example.invalid`，不会访问上游生产环境。运行或构建时必须在 Flutter 命令末尾加 `--dart-define=TWO_API_URL=你的接口地址`。

各端使用同一套账号。同一个邮箱账号可以同时在手机、手表和浏览器登录，进入同一个绑定空间。两个人各用自己的账号完成绑定。

Android 和 Web 版本号取自 `pubspec.yaml`，当前为 1.0.11 (23)。iPhone 工作流单独指定 1.0.12 (24)，语音修复已通过用户测试。各平台版本与修复记录见 [更新日志](../../CHANGELOG.md)。Android 手机可沿底栏拖动选中胶囊，松手进入对应页面。Android 和 iPhone 的聊天与 AI 输入区居中悬浮，开合键盘时单独移动。手表使用圆屏手势。

AI 建议有省略号时，长按可展开全文。轻点建议会填入草稿。使用键盘时可在建议获得焦点后按 `Shift+F10` 展开，按 `Esc` 关闭。

聊天与 AI 输入区域统一使用胶囊外形，AI 与录音按钮间保留 8dp。操作反馈改为顶部悬浮蓝色气泡，下方细条倒计时，结束后淡出；普通提示显示两秒，错误显示三秒。

`1.0.11 (23)` 可发送任意格式附件，不设产品层面的文件大小上限。附件以文件流上传并随待发队列重试。Android 点击「保存」后打开系统文件管理器选择保存位置，缺少系统文件管理器的手表使用内置路径选择器，可选择“下载”“文档”及子文件夹。选好位置后开始下载，写入完成才提示“已保存”。iPhone 使用系统文件保存窗口，Web 使用浏览器下载。手机与手表均可预览图片，双击放大、三连击还原、单击退出。

消息时间紧贴气泡下方显示，以客户端首次发送时间为准，离线补发及服务器确认后保持不变。历史旧消息只能沿用已有的服务器时间。邮件通知在对方停止发送满两分钟后，由下一轮每分钟任务汇总发送。

`1.0.10` 增加按住说话，松开发送，短于一秒不会进入待发。语音气泡轻点播放或暂停，长按仍可引用、回应和撤回，不提供保存按钮。录音中退后台或切页会取消本次录音。Android 手机和手表使用 M4A；iPhone 1.0.12 起使用 WAV，Web 不支持 M4A 时也使用 WAV。不设产品录音时长上限，实际仍受设备空间及浏览器资源限制。

在设置中查看实际版本号、设置登录用户名。用户名为 3–32 位字母、数字或下划线且至少含一个字母，大小写无关，原邮箱登录继续可用。

后台管理按聊天记录、快捷发送与候选库、AI、用户与位置、用量分类。聊天记录支持类型和文字筛选、导出 JSON 加有效附件的 ZIP。清空当前空间前应先导出，界面会再次要求输入“清空聊天”。清空会删除聊天、附件及相关 AI 上下文，保留账号与绑定，并阻止旧待发记录在重连后重新发送。

在线附件和语音从服务器接收后保留七天，到期立即停止下载，每十分钟清理二进制文件，保留文字记录、文件名及语音时长。已生成导出最多保留一小时，空间解绑、清空、隐藏或撤回会使相关旧导出失效。服务器备份沿用既有备份保留规则。

联网搜索和用户位置可在管理员的 AI 与用户分类页设置。

## Windows 构建

1. 在 PowerShell 进入 `apps/flutter_app`。使用 Flutter 3.41.9、JDK 21 和 Android SDK Platform 35、36。下方命令中的 JDK 路径按本机安装路径填写。
2. 为正式 APK 配置 `android/key.properties`。按 Flutter 文档填入 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`，Windows 的 `storeFile` 可用正斜杠。此文件由 Git 忽略。后续给已安装的 Android 更新须使用同一个签名密钥。 [Flutter Android 签名步骤](https://docs.flutter.dev/deployment/android#sign-the-app)
3. 在同一窗口运行以下命令。

```powershell
$env:JAVA_HOME = "$env:LOCALAPPDATA/Android/jdk/microsoft/jdk-21.0.13.0.2+1"
$env:GRADLE_OPTS = "-Dorg.gradle.java.home=$env:JAVA_HOME"
$env:TWO_API_URL = 'https://api.two.example.com'
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm,android-arm64 --dart-define=TWO_API_URL=$env:TWO_API_URL
flutter build web --release --no-web-resources-cdn --dart-define=TWO_API_URL=$env:TWO_API_URL
python tool/stage_web_fonts.py 'C:/path/to/flutter'
```

APK 位于 `build/app/outputs/flutter-apk/app-release.apk`，应用 ID 为 `two.overblue.cn`。Web 输出为 `build/web`，将其中的文件部署到 HTTPS 站点根目录。若部署到子路径，用 `--base-href /路径/` 重新构建。正式后端须加载对应版本的数据库迁移。

## Web 入口

在 Safari、Chrome 或 Edge 访问你部署的 HTTPS Web 地址。如果停在加载页，先点「重试」。仍失败时点「兼容模式」并记录页面提示及系统版本。Nginx 示例从 `/var/www/two-web/site` 提供网站根目录的构建。

## 管理与 AI

1. 用管理员账号登录手机或 Web，打开「后台管理」。在「快速发送」输入四行，每行写一个 Emoji、空格和一条文案，点「保存并下发」。点「从服务器同步」可取回共用的手动文案。「候选库」按同样的格式填写至少四条，点「保存候选库」。
2. 在「方舟模型或推理接入点」填写火山方舟控制台提供的模型 ID 或接入点 ID，在「替换 API Key」填密钥。点「保存 AI 配置」，再点「测试已保存配置」。看到「方舟连通」后，可以开启 AI 或设置自动更新间隔并再次保存。
3. 在聊天输入框左侧点 AI 图标，点选后可再编辑。状态编辑使用 Emoji 选择器，不再提供 AI 建议。「AI」页保留自己的对话；设置里的「清空 AI 对话」可重置。深入思考、联网搜索、通知和界面缩放的详细操作见 [0.6.0 操作与验收](../../docs/ui-0.6.0-check.md)。
4. 自动模式按账号发布四条快捷文案。「用户位置」弹窗可为每个账号选择城市，初始城市是云南文山。手表向下滑查看自己的状态与快速发送，长按状态卡编辑。从屏幕中间向左滑进入全量聊天，左边缘向右滑可关闭弹层或返回上一页。

## 在本机打开 Web

打开 PowerShell，将自己构建的 Web ZIP 解压到临时目录，然后在本机启动静态服务。下列命令使用已安装的 Python。

```powershell
$twoWeb = Join-Path $env:TEMP 'two-1.0-web'
Expand-Archive -LiteralPath 'C:/path/to/two-web.zip' -DestinationPath $twoWeb -Force
python -m http.server 8190 --bind 127.0.0.1 --directory $twoWeb
```

保持窗口打开，在电脑的 Chrome 或 Edge 访问 [http://127.0.0.1:8190](http://127.0.0.1:8190/)。用你们已预建的邮箱登录即可。验收完按 `Ctrl+C` 停止服务。

## 两台设备验收

1. 将 APK 发到 Android 手机，打开文件并按系统提示允许该文件来源安装。电脑浏览器打开上面的 Web 测试入口。两端先输入同一个已预建账号的邮箱和密码，确认显示相同的绑定状态。如果已绑定，可再确认能看到相同的聊天记录。
2. 保留手机上的账号，电脑点「退出登录」后，用另一位的账号登录。若尚未绑定，在一端点「生成邀请码」与「复制邀请码」。另一端将邀请码粘贴到「对方的邀请码」，点「确认绑定」。两端都应进入首页。
3. 在 Android 的首页点「我的状态 → 编辑」，设置一句状态并选择「2 小时」，在 Web 确认能看到状态与到期时间。分别从两端发文字，点首页一个快捷按钮。长按消息气泡，点「Emoji 回复」，选择常用 Emoji，或点末尾箭头展开全部 Emoji。
4. 保持 Android 聊天打开，关闭手机 Wi-Fi 和移动数据。输入一条独有的测试消息后点「发送」，等聊天里出现「待发送」。完全退出并重新打开应用。手机会显示「正在连接 TWO」。恢复联网后，应用会回到原来的空间，也可以点「重试连接」。在 Web 确认这条消息只出现一次。
5. 结束通用验收后再做解绑。在一端打开「设置 → 解除绑定」，仔细确认弹窗后继续。两端应回到邀请码页面。重新绑定应进入空白空间。

## Huawei Watch 3 验收

1. 手机和手表使用同一份 APK。手表开启 ADB 调试后，在 Windows PowerShell 运行以下命令。把 `WATCH_SERIAL` 换成设备列表里手表对应的序列号，并填写你自己的 SDK 与 APK 路径。

```powershell
$twoAdb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe"
$twoApk = 'C:/path/to/app-release.apk'
& $twoAdb devices -l
& $twoAdb -s WATCH_SERIAL install -r $twoApk
& $twoAdb -s WATCH_SERIAL shell am start -n two.overblue.cn/cn.overblue.two.two_probe.MainActivity
```

2. 在手表输入与你手机相同的账号，确认进入原来的空间。上下滑动，检查状态卡片、按钮和返回入口。
3. 断开手表与手机的蓝牙连接，关掉手机热点，让手表用自己的 Wi-Fi 或 eSIM。用另一位账号在 Web 更新状态，等待手表首页显示。手机、Web 与手表使用同一组快速发文案。手表首页向下滑，点「快速发送」，从 Web 确认收到。
4. 从 Web 发一条消息。在手表从屏幕中间向左滑进入聊天，确认能向前翻阅历史。长按消息，点「Emoji 回复」，从 Web 核对 Emoji 出现在原气泡下。也可点「写消息」打开系统键盘，输入文字发送。
5. 保持手表空间打开，关掉手表网络再发一条快捷互动。看到「待发送」后退出应用，恢复联网并重开，在 Web 核对只收到一次。最后让手表熄屏再唤醒，复查滚动与同步。

## Phase 0 归档

原手机与手表探针入口为 `lib/probe_main.dart`。已下线两轮探针的临时接口。若以后启动新的临时探针，用 `flutter build apk -t lib/probe_main.dart --target-platform android-arm,android-arm64 --dart-define-from-file 'C:/path/to/probe-config.json'` 构建。配置包含 `PROBE_URL` 和 `PROBE_TOKEN`，放在仓库外。历史步骤见 [Phase 0 真机验收](../../docs/phase0-device-check.md)。
