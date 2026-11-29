# 历史文档说明

本文为 Phase 0 临时探针的历史验收记录，接口已下线。当前版本请使用 [仓库首页](../README.md) 的安装包和操作指南。

# Phase 0 真机验收

第一轮 Supabase APK 已通过真机验收，用户回传的编号与服务端一致，为 `9be8177a-fc9c-4fae-be9e-0dd737a91018`。

第二轮 PocketBase APK 也已通过。用户回传的首次发送编号为 `2de716f2-fe56-4eac-a465-ff0f4c4f75d1`，恢复联网后发送的编号为 `02d3baa5-944e-4a18-b1c5-91b562eeb671`，后者与 VPS 最后一条记录一致。

## 安装与测试

1. 用你已验证过的方式将两台设备分别接到 ADB。对照 `artifacts/two-phase0-pocketbase.apk.sha256` 确认手机和手表拿到的是同一个文件。在仓库根目录运行以下命令，把 `SERIAL` 替换成对应设备的 ADB 序列号。

   ```powershell
   $adb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe"
   $apk = (Resolve-Path 'artifacts/two-phase0-pocketbase.apk').Path
   Get-FileHash -Algorithm SHA256 -LiteralPath $apk
   & $adb devices -l
   & $adb -s SERIAL shell getprop ro.build.version.sdk
   & $adb -s SERIAL shell getprop ro.product.cpu.abilist
   & $adb -s SERIAL shell pm list features | Select-String 'android.hardware.type.watch'
   & $adb -s SERIAL install -r $apk
   & $adb -s SERIAL shell am start -n cn.overblue.two.two_probe/.MainActivity
   ```

2. 手机应显示「手机布局」及「读取测试消息」，手表应显示「手表布局」及「发送测试消息」。在手表上检查标题、按钮和滚动，熄屏后唤醒再操作一次。记录两台设备显示的 API、ABI 和手表截图。
3. 手机上先点「读取测试消息」。首次应显示「还没有测试消息」。让手表通过自身 Wi-Fi 或 eSIM 联网，断开手机蓝牙连接，并且停用手机热点。手表点「发送测试消息」，看到「已发送」后记下编号。手机再点「读取测试消息」，应显示「已读取」和相同编号。等待响应时不要重复点击。
4. 手表临时断网后点发送，确认应用显示连接错误或超时，恢复自身网络后再点发送并由手机读回。记录错误提示和恢复后的编号。

如果启动、布局或网络有异常，在对应设备上用下面的命令收集日志，只回传与 TWO 有关的行：

```powershell
& $adb -s SERIAL logcat -d -s flutter AndroidRuntime |
  Select-String 'TWO|cn.overblue.two.two_probe|FATAL EXCEPTION' -Context 0,3
```

## 验收记录

| 检查项 | 当前记录 |
| --- | --- |
| Android 工具链 | `flutter doctor -v` 确认 SDK 36、Build Tools 36.0.0 和许可证就绪 |
| Flutter 静态检查和组件测试 | 通过。覆盖手机、圆屏标记和手表特征三种返回，以及小圆屏按钮边界 |
| Release APK | 已构建，Android Debug 测试签名通过验证。最低 API 24，包含 `armeabi-v7a` 和 `arm64-v8a` 的 Flutter 引擎及应用代码 |
| Supabase 开发接口 | HTTPS 实测通过空读、写入和读回同一编号。缺失、未知和过期令牌返回 401，其他方法返回 405 |
| 数据库权限 | RLS 已开启，匿名和已登录客户端均无表级读取权限 |
| 第一轮 Android 手机和 Huawei Watch 3 | 用户确认通过，Supabase 服务端记录与回传编号一致 |
| PocketBase 探针 | v0.42.2 本地通过令牌及 SQLite 重启持久化测试。VPS 公网 HTTPS 通过空读、写入、读回同一编号和无效令牌拒绝 |
| VPS 资源与现有站点 | 同时运行时 PocketBase 服务占用约 16 MiB，VPS 可用内存 1,257 MiB，磁盘剩余约 13 GiB。wjx_page 的源站和公网 `/api/health` 均返回正常 |
| 第二轮 Android 手机和 Huawei Watch 3 | 用户确认独立联网收发及断网恢复通过。VPS 保留的最后一个编号与恢复联网后的回传一致 |
| 清理 | 已移除 VPS 临时服务、路由、令牌和数据库。已删除 Supabase Edge Function 和临时表。两轮探针均返回 404，wjx_page 公网健康检查返回 200 |

Flutter Engine 以及 Watch 3 的 OEM 设备标记以真机为准。原型只用 Flutter、Android 原生通道和 Dart HTTPS 客户端，应用运行时无需 Google Play Services。

验收时，VPS 上的临时 PocketBase 实例只绑定 `127.0.0.1:18965`，Nginx 在现有 HTTPS 域名下只代理 `/api/two/watch-probe`。验收 APK 留作记录，内置的两个端点均已下线。
