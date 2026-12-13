#!/usr/bin/env python3
"""Turns OSV-Scanner's package list into Scarab's software bill of materials.

OSV-Scanner's CycloneDX output (`--all-packages`) lists every package in the
lock files it read, and nothing more: no metadata, no dependency graph,
packages that do not ship (dev-only Dart packages, Rust crates for other
platforms) listed as if they did, git-pinned packages named as pub.dev
packages, Flutter SDK packages at version 0.0.0, and none of the native
libraries that come from outside a lock file. This fills in what the NTIA
minimum elements ask for (supplier, name, version, other unique
identifiers, dependency relationship, author of the SBOM data, timestamp;
NTIA, "The Minimum Elements For a Software Bill of Materials", 2021) and
corrects those entries:

- metadata: timestamp, the tool, the author, and Scarab itself (name and
  version from pubspec.yaml) as the root component;
- Dart: only packages reachable from Scarab's own dependencies, not its
  dev_dependencies (`flutter pub deps --json`), with the graph between them;
- git packages (fhirant's, cicada): the repository and pinned commit from
  pubspec.lock, as a pkg:github purl; every git entry must be found;
- Flutter SDK packages: the Flutter version in use;
- Rust: only crates linked into fhirant_crypto on Android (`cargo metadata
  --filter-platform` for the three Android targets; normal dependencies,
  not build-dependencies or proc-macro crates), with their graph;
- Android libraries: the graph Gradle prints for releaseRuntimeClasspath
  (tool/android_release_lock.sh's gradle.log); a Flutter plugin's
  libraries hang from that plugin's Dart package;
- the Flutter engine (libflutter.so, the Dart VM inside it) and the SQLite3
  Multiple Ciphers library (libsqlite3mc.so, a prebuilt binary the sqlite3
  package downloads, its versions read from that binary). The APK carries
  each for arm64-v8a, armeabi-v7a and x86_64; packaging strips symbols, so
  the hash given is of the release download, not of the copy in the APK.

Usage: sbom_finish.py <osv cyclonedx json> <out json> <pub deps json>
         <flutter --version --machine json> <libsqlite3mc.so> <sqlite url>
         <cargo metadata json> <gradle dependencies log>
"""
import datetime
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path

import yaml

(src, out, deps_path, flutter_path, sqlite_so, sqlite_url, cargo_path,
 gradle_log) = sys.argv[1:9]
bom = json.load(open(src))
deps = json.load(open(deps_path))
flutter = json.load(open(flutter_path))
cargo = json.load(open(cargo_path))
lock = yaml.safe_load(Path('pubspec.lock').read_text())['packages']
pubspec = yaml.safe_load(Path('pubspec.yaml').read_text())
version = str(pubspec['version'])
flutter_version = flutter['frameworkVersion']
supplier = {'name': 'FHIR-FLI', 'url': ['https://github.com/fhir-fli']}
root_ref = f'pkg:pub/scarab@{version}'

# Dart packages that ship: reachable from the root's own dependencies.
pkgs = {p['name']: p for p in deps['packages']}
root = pkgs[deps['root']]
shipped, todo = set(), list(root['directDependencies'])
while todo:
    n = todo.pop()
    if n not in shipped:
        shipped.add(n)
        todo.extend(pkgs[n].get('dependencies', []))

# Rust crates that ship: normal dependencies of fhirant_crypto, resolved
# for the Android targets.
nodes = {n['id']: n for n in cargo['resolve']['nodes']}
cpkg = {p['id']: p for p in cargo['packages']}
crate_root = next(i for i, p in cpkg.items() if p['name'] == 'fhirant_crypto')
crates, todo, crate_edges = set(), [crate_root], {}
while todo:
    i = todo.pop()
    if i in crates:
        continue
    crates.add(i)
    # Normal dependencies only (build-dependencies are "not available to
    # the package itself", Cargo book), and not proc-macro crates: they run
    # in the compiler and are not linked into libfhirant_crypto.so.
    on = [d['pkg'] for d in nodes[i]['deps']
          if any(k['kind'] is None for k in d['dep_kinds'])
          and not any('proc-macro' in t['kind'] for t in cpkg[d['pkg']]['targets'])]
    crate_edges[i] = on
    todo.extend(on)


def crate_purl(i):
    p = cpkg[i]
    return f"pkg:cargo/{p['name']}@{p['version']}"


ship_crates = {crate_purl(i) for i in crates if i != crate_root}

comps, by_pub, seen_git = [], {}, set()
for c in bom.get('components', []):
    purl = c.get('purl', '')
    if purl.startswith('pkg:pub/'):
        name = c['name']
        if name not in shipped:
            continue
        entry = lock[name]
        if entry['source'] == 'git':
            d = entry['description']
            m = re.fullmatch(r'https://github\.com/([^/]+)/([^/]+?)(?:\.git)?', d['url'])
            assert m, f'{name}: git url not on github: {d["url"]}'
            repo = f'{m.group(1).lower()}/{m.group(2).lower()}'
            sub = '' if d['path'] in ('.', '') else f"#{d['path']}"
            c['purl'] = f"pkg:github/{repo}@{d['resolved-ref']}{sub}"
            c['version'] = d['resolved-ref']
            c['externalReferences'] = [{'type': 'vcs', 'url': d['url']}]
            seen_git.add(name)
        elif entry['source'] == 'sdk':
            c['version'] = flutter_version
            c['purl'] = f'pkg:pub/{name}@{flutter_version}'
            c['description'] = 'Part of the Flutter SDK'
        by_pub[name] = c['purl']
    elif purl.startswith('pkg:cargo/'):
        if purl not in ship_crates:
            continue
    c['bom-ref'] = c['purl']
    comps.append(c)
git_shipped = {n for n in shipped if lock[n]['source'] == 'git'}
assert seen_git == git_shipped, f'git packages not rewritten: {git_shipped - seen_git}'
assert set(by_pub) == shipped, f'shipped Dart packages not in the scan: {shipped - set(by_pub)}'
have = {c['bom-ref'] for c in comps}
assert ship_crates <= have, f'crates not in the scan: {ship_crates - have}'

# Android: Gradle's tree for releaseRuntimeClasspath.
maven = {c['bom-ref']: c for c in comps if c['bom-ref'].startswith('pkg:maven/')}
maven_by_ga = {}
for r in maven:
    ga, _, v = r[len('pkg:maven/'):].rpartition('@')
    maven_by_ga[ga.replace('/', ':')] = r
log = Path(gradle_log).read_text().splitlines()
start = next(i for i, l in enumerate(log) if l.startswith('releaseRuntimeClasspath'))
android_edges, stack = {}, [(-1, root_ref)]
for line in log[start + 1:]:
    if not line.strip():
        break
    m = re.match(r'^((?:[| ]    )*)[+\\]--- (.*)$', line)
    if not m:
        continue
    depth = len(m.group(1)) // 5
    # Gradle's legend: "(c) - A dependency constraint, not a dependency";
    # "(n) - Not resolved". Neither is an edge, and neither has children.
    if re.search(r' \((?:c|n)\)$', m.group(2)):
        continue
    text = re.sub(r' \(\*\)$', '', m.group(2))
    if text.startswith('project :'):
        name = text[len('project :'):].split()[0]
        ref = by_pub.get(name, f'gradle-project:{name}')
    else:
        parts = text.split(' -> ')
        g, a, *_ = parts[0].split(':')
        ref = maven_by_ga.get(f'{g}:{a}')
        assert ref, f'not in the lock: {text}'
    while stack and stack[-1][0] >= depth:
        stack.pop()
    android_edges.setdefault(stack[-1][1], set()).add(ref)
    stack.append((depth, ref))
unknown = {r for on in android_edges.values() for r in on if r.startswith('gradle-project:')}
assert not unknown, f'Gradle projects that are not Dart packages: {unknown}'
reached = {r for on in android_edges.values() for r in on}
assert set(maven) <= reached, f'Android libraries missing from the tree: {set(maven) - reached}'

# Native libraries no lock file names.
so = Path(sqlite_so).read_bytes()
text = so.decode('latin-1')
# sqlite3_libversion(): the only "3.NN.N" string that ends in a NUL.
found = set(re.findall(r'(?<![\d.])(3\.\d{2}\.\d+)\x00', text))
assert len(found) == 1, f'SQLite version not unique in libsqlite3mc.so: {found}'
sqlite_version = found.pop()
mc = re.findall(r'SQLite3 Multiple Ciphers (\d+\.\d+\.\d+)', text)
assert len(set(mc)) == 1, f'SQLite3 Multiple Ciphers version not unique: {mc}'
abis = 'arm64-v8a, armeabi-v7a and x86_64'
comps += [
    {'type': 'framework', 'name': 'flutter-engine',
     'version': flutter['engineRevision'],
     'purl': f'pkg:github/flutter/flutter@{flutter_version}',
     'description': f"libflutter.so for {abis}: the Flutter engine and the "
                    f"Dart VM (Dart {flutter['dartSdkVersion']}). Not checked "
                    'by OSV: it has no record for the engine.',
     'bom-ref': 'flutter-engine'},
    {'type': 'library', 'name': 'SQLite3 Multiple Ciphers', 'version': mc[0],
     'description': f'libsqlite3mc.so for {abis}: SQLite {sqlite_version} '
                    f'with SQLite3 Multiple Ciphers {mc[0]}, the prebuilt '
                    'binary the sqlite3 package downloads. Not checked by OSV.',
     'cpe': f'cpe:2.3:a:sqlite:sqlite:{sqlite_version}:*:*:*:*:*:*:*',
     'externalReferences': [
         {'type': 'distribution', 'url': sqlite_url,
          'comment': 'arm64 Android copy as downloaded; the APK copy has '
                     'its symbols stripped, so its hash differs',
          'hashes': [{'alg': 'SHA-256',
                      'content': hashlib.sha256(so).hexdigest()}]},
         {'type': 'vcs', 'url': 'https://github.com/utelle/SQLite3MultipleCiphers'}],
     'bom-ref': 'libsqlite3mc'},
]

# The graph.
graph = {root_ref: {by_pub[n] for n in root['directDependencies']}
         | android_edges.get(root_ref, set()) | {'flutter-engine'}}
for n in shipped:
    on = {by_pub[d] for d in pkgs[n].get('dependencies', []) if d in by_pub}
    on |= android_edges.get(by_pub[n], set())
    if n == 'fhirant_crypto':
        on |= {crate_purl(i) for i in crate_edges[crate_root]}
    if n == 'sqlite3':
        on.add('libsqlite3mc')
    graph[by_pub[n]] = on
for i in crates - {crate_root}:
    graph[crate_purl(i)] = {crate_purl(d) for d in crate_edges[i]}
for r in maven:
    graph[r] = android_edges.get(r, set())
refs = [c['bom-ref'] for c in comps]
assert len(refs) == len(set(refs)), 'two components share a bom-ref'
targets = {t for on in graph.values() for t in on}
assert targets <= set(refs), f'graph names unknown components: {targets - set(refs)}'
assert set(refs) <= targets, f'components nothing depends on: {set(refs) - targets}'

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
bom['dependencies'] = [{'ref': r, 'dependsOn': sorted(on)} for r, on in sorted(graph.items())]
json.dump(bom, open(out, 'w'), indent=1)
print(f'bill of materials: {len(comps)} components ({len(by_pub)} Dart, '
      f'{len(ship_crates)} Rust, {len(maven)} Android, 2 native), '
      f'{len(graph)} dependency entries -> {out}', flush=True)
