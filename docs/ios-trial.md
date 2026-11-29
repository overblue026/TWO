# TWO iPhone 签名与安装

使用 GitHub Actions 生成 iPhone 真机 IPA，再通过 Windows 上的 AltStore Classic 签名安装。TWO 仍用原邮箱和密码登录。`1.0.3` 起，iPhone 可在系统安排的后台刷新中检查新消息并发出本地通知，邮件通知也可继续开启。

当前源码中的 iOS 构建版本为 **1.0.12 (24)**，适用 iOS 15.0 或以上的 iPhone。公开仓库不附带上游安装包；请使用自己的构建、包名和签名。Android 和 Web 源码版本为 1.0.11 (23)。

iOS 1.0.11 曾出现语音有实时波形、最终上传文件却只有 M4A 文件头的情况。1.0.12 改为 WAV 录音，并拦截异常短的文件；用户已于 2026-11-29 确认测试成功，旧消息中缺失的音频无法恢复。

## 语音回归步骤

1. 覆盖安装后，在 iPhone 录制 3–5 秒包含说话内容的新语音并发送。
2. 分别在 iPhone、Android、Web 点击同一条语音，检查是否听到完整内容、时长是否接近实际录制时长。
3. 再录一条新语音，确认重复操作也正常；断网录音后恢复网络，检查补发的语音能播放且只出现一次。
4. 如有异常，记录具体消息、设备与报错。WAV 单声道 16kHz 约占 1.9 MB/分钟。

## 构建和下载

1. 使用 GitHub 登录私有构建仓库。运行前在「Settings → Billing and licensing」确认 Actions 还有包含额度，且不会产生超额费用。
2. 打开「Actions → TWO iPhone IPA → Run workflow」手动构建；运行成功后从「Artifacts」下载 ZIP 并解压。Actions 附件有保留期限，不应作为长期发布地址。
3. 将 IPA 与同名校验文件放在 Windows 的同一目录。打开 PowerShell，用实际目录替换下面的路径。

```powershell
Set-Location "$env:USERPROFILE\Downloads\TWO-iPhone-unsigned"
$expected = (Get-Content -LiteralPath .\TWO-iPhone-unsigned.ipa.sha256 -Raw).Trim().Split(' ')[0]
$actual = (Get-FileHash -LiteralPath .\TWO-iPhone-unsigned.ipa -Algorithm SHA256).Hash
if ($actual -ine $expected) { throw 'SHA-256 不一致，请重新下载。' }
'SHA-256 一致，可以继续安装。'
```

## Windows 签名安装

1. 在 Apple Developer 网站登录现有 Apple 账户，接受免费协议，并确认双重认证可用。[Apple Developer](https://developer.apple.com/account/)
2. 打开 AltStore Classic 的 Windows 指南，用其中的 Apple 下载链接安装 iTunes 和 iCloud。下载 AltServer for Windows，解压后运行 `Setup.exe`。在 Windows 开始菜单搜索 AltServer，右键选「以管理员身份运行」，防火墙询问时允许访问专用网络。[AltStore Windows 指南](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)
3. 用数据线连接 iPhone，解锁并点「信任这台电脑」。打开 iTunes，登录 Apple 账户，在设备摘要页勾选「通过 Wi-Fi 与此 iPhone 同步」并应用。点击 Windows 任务栏通知区的 AltServer 图标，选「Install AltStore → 你的 iPhone」，在本机 AltServer 窗口输入 Apple 账户及验证信息。
4. 在 iPhone 的「设置 → 通用 → VPN 与设备管理」信任相应的开发者。iOS 16 或以上按提示在「设置 → 隐私与安全性 → 开发者模式」开启、重启并确认。[Apple 开发者模式说明](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
5. 将校验通过的 IPA 保存到 iPhone 的「文件」App，例如在 Windows 把文件复制到 iCloud Drive，再在 iPhone 的「文件 → 浏览 → iCloud Drive」找到它。保持 AltServer 运行，让手机与电脑连接同一网络或保持数据线连接。在 iPhone 上打开「AltStore → My Apps」，点「＋」，选择 `TWO-iPhone-unsigned.ipa`。安装完成后从主屏幕打开 TWO。
6. 签名到期前保持电脑 AltServer 运行，在 AltStore「My Apps」点「Refresh All」。免费签名约 7 天到期。后续用同一个 Apple 账户签名更新。[AltStore 刷新说明](https://faq.altstore.io/altstore-classic/your-altstore)

## 验证新版的键盘和通知

1. 用原 Apple 账户在 AltStore 导入新版 IPA，覆盖已有 TWO。分别打开「聊天」和「AI」，点输入框后下拖消息列表收起键盘。输入框应一次回到停靠位置，底栏独立淡入。iOS 26 或以上使用系统液态玻璃底栏。
2. 打开「TWO → 设置 → 消息通知」，允许 iOS 通知权限，再点「测试通知」确认能看到横幅。若之前拒绝过权限，到 iPhone「设置 → 通知 → TWO」打开「允许通知」。
3. 在 iPhone「设置 → 通用 → 后台 App 刷新」开启该功能并确认 TWO 可刷新。切回主屏幕后锁屏，并用另一账号发送一条消息。等系统安排刷新后检查本地通知。iOS 决定刷新时机，强制退出 TWO 可能让刷新停到下次打开应用。此测试和前一步的横幅测试分别记录结果。[Apple 后台 App 刷新说明](https://support.apple.com/en-gb/118408)

## 真机验收

- 登录已绑定的 TWO 账号，关掉并重新打开应用。确认仍进入原空间，图标和中文界面正常，键盘弹出时可以写消息和发送。
- 在 iPhone 与另一位绑定账号的 Android 或 Web 之间互发两条独有消息，确认两端各看到一份。
- 在 iPhone 断网时发一条测试消息，看到「待发送」后退出并重开，再恢复联网。确认队列仍在，另一端只收到一次。
- 用 AltStore 刷新或覆盖更新，检查应用还能启动且登录状态保留。若失败，记录 iPhone 型号、iOS 版本、报错原文及失败步骤。
