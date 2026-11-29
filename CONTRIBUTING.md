# 参与贡献

感谢你改进 TWO。这个项目同时包含客户端、PocketBase Hook、迁移和部署模板，提交前请先确认改动落在哪一层。

## 开始之前

1. 从 `main` 创建短分支。
2. 不要提交生产账号、用户数据、数据库、附件、服务密钥、签名文件或备份。
3. 功能或修复必须同时写入 `CHANGELOG.md` 的“未发布”部分，注明平台、行为、验证结果和已知限制。
4. 只修改本次目标所需代码；无关重构请单独提交。

## 本地检查

Flutter 客户端：

```powershell
cd apps/flutter_app
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

后端测试需要 PocketBase 0.42.2：

```powershell
python pocketbase/backend/test_backend.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_v4.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_notifications.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_voice_management.py C:/path/to/pocketbase.exe
python pocketbase/backend/test_upgrade_110.py C:/path/to/pocketbase.exe
```

修改迁移时，应同时验证空数据库安装和已有数据库升级。修改圆屏、玻璃控件、键盘或录音交互时，请在对应真机记录验证结果；模拟器通过不能替代所有真机结论。

## Pull Request

PR 描述至少包含：

- 问题与预期行为；
- 采用的最小实现和必要权衡；
- 受影响平台；
- 执行过的命令和结果；
- 尚未验证的设备或外部服务；
- UI 改动的截图或录屏（如适用）。

请不要在 PR、Issue、日志或截图中包含真实聊天、邮箱、Token、服务器地址、签名信息或第三方密钥。

## 发布

维护者按 `docs/RELEASING.md` 分别管理 Android 和 iOS。代码合并、测试通过与用户验收都不自动代表允许构建或发布；安装包构建和 GitHub Release 需要分别确认。
