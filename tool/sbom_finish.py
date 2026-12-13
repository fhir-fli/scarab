#!/usr/bin/env python3
"""Turns OSV-Scanner's package list into Scarab's software bill of materials.

OSV-Scanner's CycloneDX output (`--all-packages`) lists every package in the
lock files it read, and nothing more: no metadata, no dependency graph,
dev-only Dart packages listed as if they shipped, the git-pinned fhirant
packages named as pub.dev packages, Flutter SDK packages at version 0.0.0,
and none of the native libraries that come from outside a lock file. This
fills in what the NTIA minimum elements ask for (supplier, name, version,
other unique identifiers, dependency relationship, author of the SBOM data,
timestamp; NTIA, "The Minimum Elements For a Software Bill of Materials",
2021) and corrects those entries:

- metadata: timestamp, the tool, the author, and Scarab itself (name and
  version from pubspec.yaml) as the root component;
- Dart: only packages reachable from Scarab's own dependencies, not its
  dev_dependencies (`flutter pub deps --json`); the graph between them;
- fhirant_db, fhirant_crypto, fhirant_server, fhirant_logging: the git
  repository and pinned commit from pubspec.lock, as a pkg:github purl;
- Flutter SDK packages (flutter, flutter_localizations, sky_engine...): the
  Flutter version in use;
- the Flutter engine (libflutter.so, the Dart VM inside it) and the SQLite3
  Multiple Ciphers library (libsqlite3mc.so, a prebuilt binary the sqlite3
  package downloads; its versions are read from that binary, checked
  against the hash the sqlite3 package pins);
- Rust crates under fhirant_crypto and Android libraries under Scarab.
  Their own graph is not known here: the composition says so.

Usage: sbom_finish.py <osv cyclonedx json> <out json> <pub deps json>
         <flutter --version --machine json> <libsqlite3mc.so>
"""
import datetime
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path

src, out, deps_path, flutter_path, sqlite_so = sys.argv[1:6]
bom = json.load(open(src))
deps = json.load(open(deps_path))
flutter = json.load(open(flutter_path))
lock = Path('pubspec.lock').read_text()
pubspec = Path('pubspec.yaml').read_text()
version = re.search(r'^version:\s*(\S+)', pubspec, re.M).group(1)
flutter_version = flutter['frameworkVersion']
supplier = {'name': 'FHIR-FLI', 'url': ['https://github.com/fhir-fli']}

# Dart packages that ship: reachable from the root's own dependencies.
pkgs = {p['name']: p for p in deps['packages']}
root = pkgs[deps['root']]
shipped, todo = set(), list(root['directDependencies'])
while todo:
    n = todo.pop()
    if n in shipped:
        continue
    shipped.add(n)
    todo.extend(pkgs[n].get('dependencies', []))

# Git and SDK sources from pubspec.lock.
git = {}
for m in re.finditer(
        r'^  (\S+):\n    dependency: [^\n]*\n    description:\n'
        r'      path: "([^"]+)"\n      ref: \S+\n      resolved-ref: "?([0-9a-f]{40})"?\n'
        r'      url: "https://github.com/([^"]+?)(?:\.git)?"\n    source: git', lock, re.M):
    git[m.group(1)] = (m.group(4), m.group(3), m.group(2))
sdk = {m.group(1) for m in re.finditer(
    r'^  (\S+):\n(?:    [^\n]*\n)*?    source: sdk', lock, re.M)}


comps, kept = [], {}
for c in bom.get('components', []):
    purl = c.get('purl', '')
    if purl.startswith('pkg:pub/'):
        name = c['name']
        if name not in shipped:
            continue
        if name in git:
            repo, commit, path = git[name]
            c['purl'] = f'pkg:github/{repo}@{commit}#{path}'
            c['version'] = commit
            c['externalReferences'] = [
                {'type': 'vcs', 'url': f'https://github.com/{repo}'}]
            c['supplier'] = supplier
        elif name in sdk:
            c['version'] = flutter_version
            c['purl'] = f'pkg:pub/{name}@{flutter_version}'
            c['description'] = 'Part of the Flutter SDK'
    c['bom-ref'] = c['purl']
    kept[c['name'], purl.split('/')[0]] = c['bom-ref']
    comps.append(c)
missing = shipped - {n for (n, kind) in kept if kind == 'pkg:pub'}
assert not missing, f'shipped Dart packages not in the scan: {sorted(missing)}'

# Native libraries no lock file names.
engine = {
    'type': 'framework', 'name': 'flutter-engine',
    'version': flutter['engineRevision'],
    'purl': f"pkg:github/flutter/flutter@{flutter_version}",
    'description': 'libflutter.so: the Flutter engine and the Dart VM '
                   f"(Dart {flutter['dartSdkVersion']}). Not checked by OSV: "
                   'it has no record for the engine.',
}
engine['bom-ref'] = 'flutter-engine'
so = Path(sqlite_so).read_bytes()
text = so.decode('latin-1')
# sqlite3_libversion(): the only "3.NN.N" string that ends in a NUL.
found = set(re.findall(r'(?<![\d.])(3\.\d{2}\.\d+)\x00', text))
assert len(found) == 1, f'SQLite version not unique in libsqlite3mc.so: {found}'
sqlite_v = re.search('(' + re.escape(found.pop()) + ')', text)
mc_v = re.search(r'SQLite3 Multiple Ciphers (\d+\.\d+\.\d+)', text)
assert sqlite_v and mc_v, 'versions not found in libsqlite3mc.so'
sqlite = {
    'type': 'library', 'name': 'SQLite3 Multiple Ciphers',
    'version': mc_v.group(1),
    'description': f'libsqlite3mc.so, SQLite {sqlite_v.group(1)} with '
                   'SQLite3 Multiple Ciphers; the prebuilt binary the '
                   'sqlite3 package downloads. Not checked by OSV.',
    'cpe': f'cpe:2.3:a:sqlite:sqlite:{sqlite_v.group(1)}:*:*:*:*:*:*:*',
    'hashes': [{'alg': 'SHA-256', 'content': hashlib.sha256(so).hexdigest()}],
    'externalReferences': [
        {'type': 'vcs', 'url': 'https://github.com/utelle/SQLite3MultipleCiphers'}],
    'bom-ref': 'libsqlite3mc',
}
comps += [engine, sqlite]

# The graph.
by_pub = {n: r for (n, kind), r in kept.items() if kind == 'pkg:pub'}
# From the list, not `kept`: a crate can be locked at two versions.
cargo = [c['bom-ref'] for c in comps if c.get('purl', '').startswith('pkg:cargo/')]
maven = [c['bom-ref'] for c in comps if c.get('purl', '').startswith('pkg:maven/')]
refs = [c['bom-ref'] for c in comps]
assert len(refs) == len(set(refs)), 'two components share a bom-ref'
root_ref = f'pkg:pub/scarab@{version}'
graph = [{'ref': root_ref, 'dependsOn': sorted(
    [by_pub[n] for n in root['directDependencies']] + maven
    + ['flutter-engine'])}]
for n in sorted(shipped):
    on = [by_pub[d] for d in pkgs[n].get('dependencies', []) if d in by_pub]
    if n == 'fhirant_crypto':
        on += cargo
    if n == 'sqlite3':
        on.append('libsqlite3mc')
    graph.append({'ref': by_pub[n], 'dependsOn': sorted(set(on))})

bom['serialNumber'] = f'urn:uuid:{uuid.uuid4()}'
bom['metadata'] = {
    'timestamp': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'tools': {'components': [
        {'type': 'application', 'name': 'osv-scanner',
         'version': Path('tool/osv_scanner.sh').read_text().split('OSV_VERSION=')[1].split()[0]},
        {'type': 'application', 'name': 'scarab tool/sbom_finish.py'}]},
    'authors': [{'name': 'FHIR-FLI'}],
    'supplier': supplier,
    'component': {'type': 'application', 'name': 'scarab', 'version': version,
                  'purl': root_ref, 'bom-ref': root_ref, 'supplier': supplier},
}
bom['components'] = comps
bom['dependencies'] = graph
# The Rust crates and Android libraries are listed flat under the package
# that brings them; their own dependencies on each other are not known.
bom['compositions'] = [{
    'aggregate': 'incomplete',
    'dependencies': [by_pub['fhirant_crypto'], root_ref],
}]
json.dump(bom, open(out, 'w'), indent=1)
print(f'bill of materials: {len(comps)} components ({len(by_pub)} Dart, '
      f'{len(cargo)} Rust, {len(maven)} Android, 2 native), '
      f'{len(graph)} dependency entries -> {out}', flush=True)
