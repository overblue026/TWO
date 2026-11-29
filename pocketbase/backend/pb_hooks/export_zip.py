"""Package a bounded-memory, server-generated chat export staging directory."""
import json
import sys
import zipfile
from pathlib import Path

folder = Path(sys.argv[1]).resolve(strict=True)
with zipfile.ZipFile(folder / 'export.zip', 'w', zipfile.ZIP_DEFLATED, allowZip64=True) as archive:
    with archive.open('messages.json', 'w', force_zip64=True) as output:
        output.write(b'[')
        with (folder / 'messages.jsonl').open(encoding='utf-8') as source:
            for index, line in enumerate(source):
                data = json.loads(line)
                output.write(((',' if index else '') + json.dumps(data, ensure_ascii=False)).encode())
        output.write(b']')
    for path in sorted((folder / 'files').rglob('*')):
        if path.is_file():
            archive.write(path, path.relative_to(folder).as_posix())
