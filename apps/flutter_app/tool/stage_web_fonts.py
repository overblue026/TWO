"""Stage Flutter's on-demand Chinese and emoji font assets in build/web."""

import re
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.request import urlopen


def main():
    engine = Path(sys.argv[1]) / "bin/cache/flutter_web_sdk/lib/_engine/engine"
    target = Path(__file__).resolve().parents[1] / "build/web/fonts"
    if not (target.parent / "version.json").is_file():
        raise SystemExit("Build the Flutter Web bundle first.")
    fonts = (engine / "font_fallback_data.dart").read_text(encoding="utf-8")
    skia = (engine / "canvaskit/fonts.dart").read_text(encoding="utf-8")
    paths = set(re.findall(
        r"'((?:notosanssc|notocoloremoji|notoemoji|notosanssymbols2?)/[A-Za-z0-9_./-]+\.woff2)'",
        fonts,
    ))
    paths.update(re.findall(r"(roboto/v\d+/[A-Za-z0-9_-]+\.woff2)", skia))
    assert any(path.startswith("roboto/") for path in paths) and len(paths) > 50

    urls = {path: "https://fonts.gstatic.com/s/" + path for path in paths}
    urls.update({
        "Roboto-LICENSE.txt": "https://raw.githubusercontent.com/googlefonts/roboto/main/LICENSE",
        "Noto-Sans-SC-LICENSE.txt": "https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssc/OFL.txt",
        "Noto-Color-Emoji-LICENSE.txt": "https://raw.githubusercontent.com/google/fonts/main/ofl/notocoloremoji/OFL.txt",
        "Noto-Emoji-LICENSE.txt": "https://raw.githubusercontent.com/google/fonts/main/ofl/notoemoji/OFL.txt",
        "Noto-Sans-Symbols-LICENSE.txt": "https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssymbols/OFL.txt",
        "Noto-Sans-Symbols-2-LICENSE.txt": "https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssymbols2/OFL.txt",
    })

    def download(relative):
        path = target / relative
        for attempt in range(3):
            try:
                with urlopen(urls[relative], timeout=15) as response:
                    data = response.read()
                if relative in paths and not data.startswith(b"wOF2"):
                    raise ValueError(f"Unexpected font data: {relative}")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
                return
            except (OSError, ValueError):
                if attempt == 2:
                    raise

    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(download, sorted(urls)))
    print(f"Staged {len(paths)} fonts in {target}")


if __name__ == "__main__":
    main()
