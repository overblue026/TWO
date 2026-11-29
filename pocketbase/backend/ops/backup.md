# 加密备份与恢复

本目录提供一个可选的备份方案：PocketBase 先生成一致性 ZIP，脚本用 GPG AES-256 对称加密并校验，再保留本地副本；配置 rclone 后，可将密文和 SHA-256 校验文件同步到私有 Cloudflare R2 桶。

备份可能包含账号、聊天、状态、AI 配置和附件。不要上传明文 ZIP，也不要把 R2 凭据或 GPG 口令提交到仓库。

## 默认布局

| 路径 | 用途 |
| --- | --- |
| `/opt/two-pocketbase` | PocketBase、Hook、迁移和 `ops/backup.sh` |
| `/var/lib/two-pocketbase` | PocketBase 数据目录 |
| `/var/backups/two-pocketbase/daily` | 已加密的本地备份 |
| `/etc/two-backup/trigger-key` | 触发内部备份接口的随机密钥 |
| `/etc/two-backup/gpg-passphrase` | GPG 对称加密口令 |
| `/etc/two-backup/rclone.conf` | 可选 R2 凭据，权限必须为 `0600` |
| `/etc/two-backup/backup.env` | 可选远端名称，例如 `TWO_BACKUP_REMOTE=two-r2:two-backups` |

路径均为示例。修改路径时同步检查 systemd 单元、PocketBase 服务和脚本。

## 1. 准备本地加密备份

在服务器上创建专用目录和随机凭据：

```shell
sudo install -d -m 0700 /etc/two-backup /var/backups/two-pocketbase/daily
openssl rand -hex 32 | sudo tee /etc/two-backup/trigger-key >/dev/null
openssl rand -base64 48 | sudo tee /etc/two-backup/gpg-passphrase >/dev/null
sudo chmod 0600 /etc/two-backup/trigger-key /etc/two-backup/gpg-passphrase
```

`two-pocketbase-backup.conf` 让 systemd 以 credential 方式向 PocketBase 提供触发密钥。将它作为 PocketBase 服务的 drop-in 安装，再安装备份 service 和 timer：

```shell
sudo install -d /etc/systemd/system/two-pocketbase.service.d
sudo install -m 0644 ops/two-pocketbase-backup.conf \
  /etc/systemd/system/two-pocketbase.service.d/backup.conf
sudo install -m 0644 ops/two-backup.service ops/two-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl restart two-pocketbase.service
sudo systemctl enable --now two-backup.timer
```

手动执行一次并检查日志：

```shell
sudo systemctl start two-backup.service
sudo journalctl -u two-backup.service -n 100 --no-pager
sudo find /var/backups/two-pocketbase/daily -maxdepth 2 -type f -print
```

成功日志应包含 `Local encrypted backup verified`。每个备份目录应包含同名 `.zip.gpg` 和 `.zip.gpg.sha256`。默认保留约 14 天本地目录。

## 2. 可选同步到 R2

在 Cloudflare 创建独立私有桶，并为这个桶创建最小权限的 S3 兼容凭据。不要复用其他项目的桶、Token 或加密口令。

安装 rclone 后，在服务器外先准备配置；示例中的值必须替换：

```ini
[two-r2]
type = s3
provider = Cloudflare
access_key_id = REPLACE_ME
secret_access_key = REPLACE_ME
endpoint = https://ACCOUNT_ID.r2.cloudflarestorage.com
acl = private
no_check_bucket = true
```

安装并限制权限：

```shell
sudo install -m 0600 /path/to/rclone.conf /etc/two-backup/rclone.conf
echo 'TWO_BACKUP_REMOTE=two-r2:two-backups' | sudo tee /etc/two-backup/backup.env >/dev/null
sudo chmod 0600 /etc/two-backup/backup.env
sudo systemctl start two-backup.service
sudo journalctl -u two-backup.service -n 100 --no-pager
```

成功日志还应包含 `R2 ciphertext and checksum verified`。脚本会把远端密文重新读回并比较哈希，避免只确认“上传命令未报错”。

## 3. 隔离恢复演练

不要直接覆盖正在运行的生产实例。恢复前先停止或隔离测试环境，并保留原数据目录快照。

1. 从本地或 R2 下载一对 `.zip.gpg` 与 `.sha256`。
2. 验证密文哈希。
3. 在临时目录解密。
4. 将 ZIP 恢复到一个全新的 PocketBase 数据目录。
5. 使用与备份时相同的 `TWO_SETTINGS_ENCRYPTION_KEY` 启动对应版本的 PocketBase。
6. 只在本机端口验证登录、空间、聊天、附件和设置；确认后再制定生产切换步骤。

示例：

```shell
sha256sum -c two-YYYYMMDDTHHMMSSZ.zip.gpg.sha256
gpg --batch --pinentry-mode loopback \
  --passphrase-file /etc/two-backup/gpg-passphrase \
  --output /tmp/two-restore.zip \
  --decrypt two-YYYYMMDDTHHMMSSZ.zip.gpg
```

PocketBase 备份 ZIP 的恢复方式以对应版本官方文档为准。恢复成功的标准不是“文件能解压”，而是隔离实例能启动、迁移完成并读取关键记录和附件。

## 运维检查

- 定期检查 `systemctl list-timers two-backup.timer` 和失败日志。
- 至少定期完成一次“从 R2 下载 → 校验 → 解密 → 隔离启动”的全流程演练。
- 将 R2 生命周期、服务器本地保留和合规删除策略分别记录；三者不会自动等价。
- 更换 R2 凭据时只改服务器文件，不修改仓库。
- 丢失 GPG 口令或 PocketBase 设置加密密钥会使部分备份不可恢复，应在独立安全位置保管。
