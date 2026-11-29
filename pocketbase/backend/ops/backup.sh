#!/usr/bin/env bash
set -euo pipefail
umask 077

config=/etc/two-backup
destination=/var/backups/two-pocketbase/daily
run="two-$(date -u +%Y%m%dT%H%M%SZ)"
archive="$run.zip.gpg"
raw="/var/lib/two-pocketbase/backups/$run.zip"
stage=$(mktemp -d "$destination/.stage.XXXXXXXX")
trap 'rm -f -- "$raw"; rm -rf -- "$stage"' EXIT
mkdir "$stage/gnupg" "$stage/$run"

python3 - "$run.zip" "$config/trigger-key" <<'PY'
import json
import sys
from pathlib import Path
from urllib.request import ProxyHandler, Request, build_opener

name, key_file = sys.argv[1:]
request = Request(
    "http://127.0.0.1:18966/internal/two-backup",
    data=json.dumps({"name": name}).encode(),
    headers={
        "Content-Type": "application/json",
        "X-Two-Backup-Key": Path(key_file).read_text().strip(),
    },
    method="POST",
)
with build_opener(ProxyHandler({})).open(request, timeout=1200) as response:
    if response.status != 204:
        raise SystemExit(f"Unexpected backup response: {response.status}")
PY

test -s "$raw"
gpg_args=(--homedir "$stage/gnupg" --batch --pinentry-mode loopback
    --no-symkey-cache --passphrase-file "$config/gpg-passphrase")
gpg "${gpg_args[@]}" --symmetric --cipher-algo AES256 --output "$stage/$run/$archive" "$raw"
raw_hash=$(sha256sum "$raw" | cut -d ' ' -f 1)
decrypted_hash=$(gpg "${gpg_args[@]}" --decrypt "$stage/$run/$archive" | sha256sum | cut -d ' ' -f 1)
test "$raw_hash" = "$decrypted_hash"
rm -f -- "$raw"
(
    cd "$stage/$run"
    sha256sum "$archive" > "$archive.sha256"
)
mv -T -- "$stage/$run" "$destination/$run"
echo "Local encrypted backup verified: $run/$archive"

if [ -f "$config/rclone.conf" ]; then
    remote=${TWO_BACKUP_REMOTE:-two-r2:two-backups}
    rclone=(rclone --config "$config/rclone.conf")
    "${rclone[@]}" copy "$destination" "$remote" \
        --include '/two-*/two-*.zip.gpg' --include '/two-*/two-*.zip.gpg.sha256'
    encrypted_hash=$(cut -d ' ' -f 1 "$destination/$run/$archive.sha256")
    remote_hash=$("${rclone[@]}" cat "$remote/$run/$archive" | sha256sum | cut -d ' ' -f 1)
    test "$encrypted_hash" = "$remote_hash"
    "${rclone[@]}" cat "$remote/$run/$archive.sha256" | cmp - "$destination/$run/$archive.sha256"
    echo "R2 ciphertext and checksum verified: $run/$archive"
else
    echo "R2 synchronization awaits TWO bucket credentials"
fi

find "$destination" -mindepth 1 -maxdepth 1 -type d \
    -name 'two-????????T??????Z' -mtime +13 -exec rm -rf -- {} +
