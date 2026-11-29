# TWO

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
[![Flutter 3.41.9](https://img.shields.io/badge/Flutter-3.41.9-54C5F8.svg)](https://flutter.dev/)
[![PocketBase 0.42.2](https://img.shields.io/badge/PocketBase-0.42.2-B8DBE4.svg)](https://pocketbase.io/)

本项目由codex构建。

TWO 是一个为两个人设计的联系空间。双方可以共享限时状态、发送快捷关心、文字、语音和附件，也可以在当前空间内使用 AI 建议与独立 AI 对话。特别适合在校用不到手机的高中生。

同一套 Flutter 客户端覆盖 Android 手机、Wearos、iPhone 和 Web；服务端基于 PocketBase，并通过服务端 Hook 实现两人空间、消息幂等、附件保留、AI、通知和管理能力。

> 这是源码仓库，不提供可直接使用的公共账号、生产 API、签名密钥或服务密钥。克隆后需要自行部署 PocketBase，并在构建客户端时传入自己的 API 地址。

## 功能

- 邮箱或用户名登录，管理员创建账号，15 分钟单次邀请码绑定两人空间。
- 跨设备状态同步、状态有效期、四条服务器快捷发送文案。
- 文字、引用、Emoji 回应、撤回、已读位置与离线待发队列。
- 语音、任意格式附件、图片预览和用户选择路径保存。
- 附件与语音二进制默认保留七天，消息记录继续保留。
- Android 手机与 iPhone 的玻璃底栏和悬浮输入区；API 30 圆屏紧凑布局。
- AI 输入建议、持续对话、深度思考、联网搜索、按用户位置生成快捷文案。
- 应用内消息提醒与静默两分钟后的汇总邮件。
- 管理员用户管理、位置、快捷文案、AI 配置与用量、聊天导出和清空。

## 架构

```text
Android / Huawei Watch / iPhone / Web
                    │
                    │ HTTPS + PocketBase Realtime
                    ▼
             Nginx / TLS（可选）
                    │
                    ▼
       PocketBase 0.42.2 + JavaScript Hooks
          │          │             │
          │          │             ├─ 火山方舟 / 搜索服务（可选）
          │          ├─ SMTP（可选）
          └─ SQLite + 本地文件
                         └─ GPG + R2 异地备份（可选）
```

关键约束由服务端执行，而不是只依赖客户端隐藏入口：每个有效空间最多两人、每个用户最多一个有效空间、普通用户只能访问当前空间、消息 ID 幂等、管理接口再次校验管理员身份。

## 仓库结构

| 路径 | 内容 |
| --- | --- |
| `apps/flutter_app` | Android、手表、iPhone 和 Web 共用的 Flutter 客户端 |
| `pocketbase/backend/pb_migrations` | PocketBase 数据库迁移 |
| `pocketbase/backend/pb_hooks` | 鉴权、聊天、附件、AI、邮件、备份和定时任务 |
| `pocketbase/backend/pb_public` | 密码重置页面 |
| `pocketbase/backend/ops` | systemd、Nginx、加密备份模板 |
| `.github/workflows/two-ios.yml` | 手动检查并生成未签名 iPhone IPA |
| `CHANGELOG.md` | 平台版本、行为变化、验证结果和限制 |
| `docs/RELEASING.md` | Android 与 iOS 分平台发布流程 |

## 版本与兼容性

当前源码对应：

| 平台 | 版本 | 说明 |
| --- | --- | --- |
| Android / Web | `1.0.11+23` | 从 `apps/flutter_app/pubspec.yaml` 读取 |
| iOS | `1.0.12+24` | 工作流通过构建参数单独覆盖 |
| Android 最低版本 | API 24 | 手机与 Android 兼容手表共用 APK |
| 手表验证目标 | API 30 | Huawei Watch 3 圆屏布局 |
| iOS 最低版本 | iOS 15 | 真机安装需要有效签名 |

公开仓库不复制上游私有发布中的 APK、IPA 或签名材料。请从源码构建，并为自己的发行版使用独立包名、签名和版本号。

## 准备环境

- Flutter `3.41.9`，项目要求 Dart `^3.11.5`。
- PocketBase `0.42.2`。
- Python 3，仅聊天 ZIP 导出需要。
- Android：JDK 21 与 Android SDK。
- iOS：macOS、Xcode 和 CocoaPods。
- Web：任意 HTTPS 静态站点；通知需要浏览器权限和安全上下文。

先检查工具：

```shell
flutter --version
flutter doctor -v
python --version
```

## 本地启动后端

以下示例在 `pocketbase/backend` 目录运行。先从 PocketBase 官方下载 **0.42.2**，将可执行文件放在此目录或改用绝对路径。

1. 准备运行时变量。两个加密值应分别生成，且不要提交到 Git。`TWO_AI_ENCRYPTION_KEY` 必须是 32 个字符。

```powershell
$env:TWO_SETTINGS_ENCRYPTION_KEY = 'replace-with-a-random-settings-key'
$env:TWO_AI_ENCRYPTION_KEY = '0123456789abcdef0123456789abcdef' # 示例；生产环境必须更换
$env:TWO_WEB_URL = 'http://127.0.0.1:8190/'
```

2. 创建 PocketBase 超级管理员并启动。首次启动会自动执行迁移。

```powershell
./pocketbase.exe superuser create admin@example.com 'replace-this-password'
./pocketbase.exe serve `
  --http=127.0.0.1:8090 `
  --dir=./pb_data `
  --hooksDir=./pb_hooks `
  --migrationsDir=./pb_migrations `
  --publicDir=./pb_public `
  --encryptionEnv=TWO_SETTINGS_ENCRYPTION_KEY
```

3. 打开 `http://127.0.0.1:8090/_/`，使用超级管理员登录，在 `users` 集合创建普通账号。将需要管理权限的普通用户记录 ID 写入 `TWO_ADMIN_USER_ID`，然后重启 PocketBase。

```powershell
$env:TWO_ADMIN_USER_ID = 'users-record-id'
```

普通用户不能公开注册；账号由管理员创建。两个用户分别登录后，一方生成邀请码，另一方兑换即可建立空间。

### 可选服务

- **邮件**：在 PocketBase 设置中配置 SMTP。用户开启邮件提醒后，对方停止连续发送两分钟才汇总发送。
- **AI**：管理员在 TWO 的后台管理页填写火山方舟模型或推理接入点、API Key 和参数。Key 使用 `TWO_AI_ENCRYPTION_KEY` 加密保存。
- **联网搜索**：在同一管理页填写搜索服务 Key；服务端请求搜索接口，Key 不下发客户端。
- **天气**：快捷文案使用用户城市和 Open-Meteo；服务端不采集 GPS。
- **备份**：参考 [`pocketbase/backend/ops/backup.md`](pocketbase/backend/ops/backup.md) 配置本地 GPG 加密副本和私有 R2 桶。

生产部署模板见 [`pocketbase/backend/README.md`](pocketbase/backend/README.md)。示例域名、路径、端口和服务账号都应按你的环境修改。

## 启动客户端

公开源码的默认地址是保留域名 `https://api.two.example.invalid`，不会连接原项目的生产环境。启动或构建时必须显式指定你的 PocketBase 地址。

```powershell
cd apps/flutter_app
flutter pub get --enforce-lockfile
flutter run -d chrome --dart-define=TWO_API_URL=http://127.0.0.1:8090
```

Android 模拟器访问宿主机时通常使用 `http://10.0.2.2:8090`。真机和手表应使用局域网可达的 HTTPS 地址，或在调试阶段使用 ADB 端口转发。

### Web

```powershell
flutter build web --release --no-web-resources-cdn `
  --dart-define=TWO_API_URL=https://api.two.example.com
python tool/stage_web_fonts.py 'C:/path/to/flutter'
```

将 `build/web` 整体部署到 HTTPS 站点。若部署在子路径，额外传入 `--base-href /your-path/`。

### Android 手机与手表

```powershell
flutter build apk --release --no-pub `
  --target-platform android-arm,android-arm64 `
  --dart-define=TWO_API_URL=https://api.two.example.com
```

正式发行前配置 `android/key.properties` 和自己的 keystore。手机与手表使用同一 APK；圆屏布局由 Android 圆屏特征触发。不要公开 keystore、别名或密码。

### iPhone

iOS 只能在 macOS 上编译。可本地使用 Xcode，也可手动运行仓库中的 `TWO iPhone IPA` 工作流生成未签名 IPA；触发工作流时必须填写自己的 HTTPS `api_url`：

```shell
flutter build ios --release --no-codesign \
  --build-name=1.0.12 --build-number=24 \
  --dart-define=TWO_API_URL=https://api.two.example.com
```

未签名 IPA 仍需使用自己的 Apple 账户签名。免费签名有设备数、能力和有效期限制。本项目没有包含 APNs 推送密钥，iOS 后台刷新由系统调度，不能保证即时锁屏提醒。

### 分发 fork 前修改标识

当前 Android application ID、iOS Bundle ID 和后台刷新标识保留为上游的 `two.overblue.cn`，用于保持源码与既有版本对应。分发自己的 fork 前至少修改：

- `apps/flutter_app/android/app/build.gradle.kts`
- `apps/flutter_app/ios/Runner.xcodeproj/project.pbxproj`
- `apps/flutter_app/ios/Runner/Info.plist`
- `apps/flutter_app/ios/Runner/MessageRefresh.swift`
- `.github/workflows/two-ios.yml` 中的包名断言

同时更换应用名、图标、签名和隐私说明，避免与上游安装包冲突。

## 测试

客户端：

```powershell
cd apps/flutter_app
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

后端测试需要 PocketBase 0.42.2 可执行文件。每项测试使用临时数据库和示例账号，不会连接正式 SMTP：

```powershell
python pocketbase/backend/test_backend.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_v4.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_notifications.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_voice_management.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_upgrade_110.py C:/path/to/pocketbase.exe
```

当前公开快照验证时，基础集成和数据库升级测试在 PocketBase 0.42.2 Windows 二进制上通过；三个较长测试出现随机连接重置，并可在未修改的上游快照复现。提交后端改动时应在 Linux 隔离环境再次执行完整测试，不要用自动重试替代故障调查。

涉及消息、权限或迁移的修改应同时增加可复现测试。涉及手机玻璃效果、圆屏或键盘交互的修改，还应在对应真机上验收。

## 数据、安全与隐私

- 不要提交 `.env`、PocketBase `pb_data`、数据库、附件、备份、API Key、SMTP 密码、Apple 凭据或 Android 签名文件。
- AI、搜索和 SMTP 密钥只保存在服务端；客户端只能读取配置状态。
- Nginx 示例只暴露必要 API，PocketBase 管理后台应限制在本机或可信管理网络。
- 附件没有产品层面的格式和大小限制，生产服务器仍应按磁盘、带宽和反向代理能力设置合理配额。
- 聊天导出包含私密内容和仍有效的附件，应短期保存并限制下载令牌。
- 二进制附件到期清理不等于备份立即删除；备份保留和销毁策略由部署者负责。

安全问题请不要公开包含漏洞细节、令牌或用户数据的 Issue，按 [`SECURITY.md`](SECURITY.md) 使用 GitHub 私密漏洞报告。

## 已知限制

- iOS 未集成 APNs；后台刷新和本地提醒不保证即时。
- Huawei Watch 3 使用 Android 兼容 APK，并非 HarmonyOS 原生应用。
- 图片可预览；视频、音乐和其他附件仅发送、下载或交给系统应用处理。
- 旧版异常语音文件如果只上传了容器头，服务端无法恢复声音。
- AI、联网搜索、天气、SMTP 和 R2 均为可选外部服务，费用、配额与可用性由部署者承担。

## 参与贡献

请先阅读 [`CONTRIBUTING.md`](CONTRIBUTING.md)。每个功能或修复都要同步更新 `CHANGELOG.md` 的“未发布”部分，说明平台、行为、验证结果和限制。不要在同一个 PR 中顺手重构无关代码。

Android 和 iOS 分别发布，标签格式为 `android-v版本号` 与 `ios-v版本号`。构建安装包和创建 Release 是两个独立动作，详细规则见 [`docs/RELEASING.md`](docs/RELEASING.md)。

## 许可证

本项目以 [GNU Affero General Public License v3.0](LICENSE) 发布。修改后通过网络向用户提供服务时，也需要按 AGPL-3.0 提供对应源码。

依赖和内置数据可能使用各自许可证；例如 Emoji 目录的许可证见 [`pocketbase/backend/pb_hooks/emoji_catalog.LICENSE`](pocketbase/backend/pb_hooks/emoji_catalog.LICENSE)。TWO 名称、应用标识和图标不自动授予商标权；公开分发 fork 时请使用自己的品牌标识。
