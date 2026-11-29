# TWO · PocketBase 后端

固定使用 PocketBase v0.42.2。`ops/` 中的生产模板默认将 systemd 实例绑定到 `127.0.0.1:18966`，应用和迁移放在 `/opt/two-pocketbase`，SQLite 状态放在 `/var/lib/two-pocketbase`；部署者可按自己的环境修改。测试始终使用独立临时数据目录。

## 客户端接口

使用 `POST /api/collections/users/auth-with-password` 登录，后续请求使用返回的 PocketBase 用户令牌。应用可用 `POST /api/collections/users/auth-refresh` 或自己的用户记录读取当前 `space`。所有普通账号由管理员预建。

| 请求 | 参数与结果 |
| --- | --- |
| `POST /api/two/invites` | 未绑定用户生成 15 分钟邀请码。重新生成会替换上一个 |
| `POST /api/two/invites/redeem` | `{code}`。发行者与兑换者均未绑定时创建空间，返回空间记录 |
| `POST /api/two/messages` | `{space, client_message_id, kind, body, reply_to?, sent_at?, chat_epoch?}`。`kind` 支持 `text`、`quick`、`reaction`、`attachment`、`voice`。新消息返回 201，重试返回已有记录和 200；附件和语音通过 multipart 的 `attachment` 字段上传单文件 |
| `POST /api/two/status` | `{space, emoji, body, hours}`。更新本人在当前空间的状态。有效期为 2、8、24 小时或 0（不过期） |
| `POST /api/two/quick-actions` | `{actions}`。保存本人账号的六项快捷互动，每项包含 `emoji`、`label` 和 `enabled`，返回 204 |
| `POST /api/two/spaces/close` | `{space}`。返回 204，双方立即失去旧空间和历史读取权限 |
| `GET/POST /api/two/preferences` | 查询自己的邮件偏好及 SMTP 可用状态；写入 `{email: boolean}`，不可设置其他用户 |
| `GET /api/two/notifications` | `space` 和可选 `since` 游标；返回当前空间新收到的可见消息与游标。首次不传游标只建立起点 |
| `GET/POST /api/two/profile` | 查询或设置自己的 `{username}`。用户名为 3 至 32 位 ASCII 字母、数字或下划线，至少一个字母，按小写保存并保证大小写无关的唯一性；邮箱登录继续可用 |
| `GET /api/two/admin/messages` | 当前管理员空间，支持 `type=all/text/voice/attachment`、`q` 和 `before`；`attachment` 仅含未过期且未撤回的附件。返回 `items/more/epoch/revision/stats` |
| `POST /api/two/admin/messages/export` | `{space, type?, q?}`。生成受保护的 `chat_exports` 文件记录，返回 201。ZIP 含 `messages.json` 和仍有效的文件；使用普通 PocketBase 文件令牌下载 |
| `POST /api/two/admin/messages/clear` | `{space, epoch, confirmation:"清空聊天"}`。再次确认后清空当前空间消息、二进制、回应、已读和 AI 上下文，保留账号及空间，返回新的 `epoch/revision` |

语音使用 `kind=voice`，额外传入整数 `voice_duration_ms >= 1000` 和 `voice_waveform`（1 至 64 个 0 到 1 的有限数值，multipart 中传 JSON 字符串）。仅接受 WAV 或 M4A，并检查文件前 12 字节的容器标记，不在服务器解码或转码。语音正文由服务器统一保存为 `[语音]`，供通知、AI 上下文及旧客户端读取。时长没有产品上限；数字仍须处于 JavaScript 安全整数范围。

`sent_at` 是客户端首次入队时间，缺省取服务器当前时间。接受 1970 年起的旧离线时间，拒绝超过服务器当前时间五分钟的未来值。排序、分页、已读与附件保留期继续使用服务器的 `created`。聊天响应新增 `epoch/reset`：请求的 `epoch` 与服务器不同时，忽略旧游标并返回新首屏。初始 `epoch=0` 兼容省略代次的旧客户端；空间清空后，缺少或错误代次的发送返回 409，防止旧离线队列重建已清空记录。

附件与语音二进制在服务器接收满七天时立即失去下载权限，每十分钟清理到期文件，保留消息及语音时长。历史响应以 `attachment_expired=true` 标记。后台 `stats` 统计当前空间有效附件的大小；旧文件无法读取大小时计入 `unknownAttachmentCount`，不会把未知大小当成零。导出 ZIP 最长保留一小时，且不会晚于其中最早到期文件的有效期；隐藏、撤回和清空会废除已有导出。

导出依赖 VPS 已安装的 Python 3，将 `pb_hooks/export_zip.py` 与其他 hooks 一起部署。文件复制与 ZIP 写入使用流和临时目录，避免把整个空间文件读入内存；导出期间需要足够的临时磁盘空间。生成时聊天发生变化会返回 409，请重新导出。

使用 PocketBase Records API 读取 `spaces`、`messages` 和 `statuses`。客户端订阅 `messages/*`、`statuses/*` 和 `users/<自己的用户 ID>`。自己的 `space` 变化时重新校验关系。旧空间保留在服务端，仅管理员可访问。断线重连后先刷新关系，再读取或重试发送。

## 测试与上线

```powershell
python pocketbase/backend/test_backend.py 'C:/path/to/pocketbase.exe'
python pocketbase/backend/test_v4.py 'C:/path/to/pocketbase.exe'
python pocketbase/backend/test_notifications.py 'C:/path/to/pocketbase.exe'
python pocketbase/backend/test_voice_management.py 'C:/path/to/pocketbase.exe'
python pocketbase/backend/test_upgrade_110.py 'C:/path/to/pocketbase.exe'
```

集成测试覆盖三个账号、并发兑换、重复发送、状态有效期、快捷互动配置、第三方 REST 和 SSE 隔离、解绑、新空间和备份恢复。

测试还覆盖 Emoji 校验、AI 历史顺序和思考/搜索请求、通知收件人隔离、邮件去重与撤回/解绑过滤。邮件测试使用本机临时 SMTP 接收器，不向真实邮箱发信。

## 生产部署模板

1. 下载 PocketBase v0.42.2，并将二进制、`pb_hooks`、`pb_migrations`、`pb_public` 与 `ops` 放到部署目录。
2. 复制 [`ops/backend.env.example`](ops/backend.env.example) 到仓库外的 root-only 文件，替换所有示例值。`TWO_AI_ENCRYPTION_KEY` 必须为 32 个字符。
3. 安装 [`ops/two-pocketbase.service`](ops/two-pocketbase.service)，确认用户、目录、端口及 `EnvironmentFile` 与实际环境一致。
4. 将 [`ops/two-api.nginx.conf`](ops/two-api.nginx.conf) 和 [`ops/two-web.nginx.conf`](ops/two-web.nginx.conf) 中的示例域名替换为自己的域名，再配置 TLS。
5. 只公开必要 API；PocketBase 管理后台应通过 SSH 转发或可信管理网络访问。
6. 创建普通用户，将管理员用户记录 ID 写入 `TWO_ADMIN_USER_ID`。SMTP、AI 和搜索配置按需启用。
7. 部署前运行全部后端测试，并从数据副本验证升级迁移。

Nginx API 示例保留 Realtime、流式附件上传和文件下载所需的超时与缓冲设置，并对其他路径返回 404。Web 示例从 `/var/www/two-web/site` 提供静态文件。路径和端口只是模板，不代表公共服务。

每日本地加密备份、可选 R2 同步及隔离恢复流程见 [备份说明](ops/backup.md)。凭据、GPG 口令、数据库和备份都不得提交到仓库。
