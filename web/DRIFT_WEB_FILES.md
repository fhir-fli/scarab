# drift web files

`sqlite3.wasm` and `drift_worker.js` are the web store's SQLite and the
worker that hosts it (fhirant_db `openUnencryptedWebStore`). Both come
from one drift release, the one matching the drift in `pubspec.lock`:
"You should download compatible versions of `sqlite3.wasm` and
`drift_worker.js` from the same drift release"
(drift.simonbinder.eu/platforms/web, read 2026-12-04).

| File | Release | SHA-256 |
|---|---|---|
| `sqlite3.wasm` | drift-2.35.4 | `e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9` |
| `drift_worker.js` | drift-2.35.4 | `48c950cd8e3bc3cddb34816c860e228be8832bef07a297c27e9907c057ff8162` |

Fetched with `gh release download drift-2.35.4 -R simolus3/drift -p
sqlite3.wasm -p drift_worker.js`. When drift moves in `pubspec.lock`,
fetch both again from the new release and update this table.

`sqlite3.wasm` is plain SQLite: the web store is NOT encrypted, and the
app opens it only in a build for fake data
(`--dart-define=SCARAB_WEB_DEMO=true`).
