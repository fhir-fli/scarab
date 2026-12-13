#!/usr/bin/env python3
"""Fetches the SQLite library Scarab's Android build downloads, and checks it.

The sqlite3 package's build hook downloads a prebuilt libsqlite3mc.so from
its own GitHub release and checks it against a SHA-256 it pins
(lib/src/hook/asset_hashes.dart). This fetches the arm64 Android copy the
same way, so tool/sbom_finish.py can read its versions. Prints the path,
then the URL.

Usage: sqlite_binary.py <output dir>   (after `flutter pub get`)
"""
import hashlib
import json
import re
import sys
import urllib.request
from pathlib import Path
from urllib.parse import unquote, urlparse

out = Path(sys.argv[1])
config = json.load(open('.dart_tool/package_config.json'))
root = next(Path(unquote(urlparse(p['rootUri']).path))
            for p in config['packages'] if p['name'] == 'sqlite3')
hashes = (root / 'lib/src/hook/asset_hashes.dart').read_text()
tag = re.search(r"releaseTag = '([^']+)'", hashes).group(1)
name = 'libsqlite3mc.arm64.android.so'
want = re.search(re.escape(name) + r"': '([0-9a-f]{64})'", hashes).group(1)
url = f'https://github.com/simolus3/sqlite3.dart/releases/download/{tag}/{name}'
data = urllib.request.urlopen(url, timeout=60).read()
got = hashlib.sha256(data).hexdigest()
if got != want:
    sys.exit(f'{name} from {url}: SHA-256 {got} is not the pinned {want}')
(out / name).write_bytes(data)
print(out / name, flush=True)
print(url, flush=True)
