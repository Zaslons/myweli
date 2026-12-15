#!/usr/bin/env python3
"""Check a build's Dart obfuscation map and pair it with each debug file.

    python3 -I tool/dart_symbol_map.py --map MAP --artifact AAB_OR_IPA \\
        --sentry-cli PATH DEBUG_FILE...

`--obfuscate` renames Dart classes, and Sentry titles an issue with the
exception's type: build 956's PlatformException reached Sentry as « eK »
(docs/design/store-build-sentry.md). Sentry reads the names back with the
map that `--save-obfuscation-map` writes, uploaded once per debug file with
`sentry-cli dart-symbol-map upload <map> <debug file>`. tool/release_build.sh
runs this after the build and prints those uploads; nothing here reaches the
network or needs a token.

Refuses (exit 1, the reason on stderr) unless:

  1. the map is a JSON array of strings, of even and non-zero length, and
     starts with `[` (a leading space or byte-order mark is refused, never
     guessed at);
  2. the artifact, a zip, holds no entry named like the map and no entry
     byte-identical to it. The map holds the original names, the key to the
     obfuscation. Only exact names and exact copies are refused: every AAB
     holds R8's `.../com.android.tools.build.obfuscation/proguard.map`, so a
     match on the word would refuse every real build. A map embedded INSIDE
     another file is not seen;
  3. every debug file exists and holds exactly one debug ID, read by
     `sentry-cli debug-files check --json` (a local parse, no request), and
     no two share one.

Then writes one copy of the map per debug file, `<map folder>/<debug id>.json`,
starting with the pair ["SENTRY_DEBUG_ID_MARKER", "<debug id>"], and prints
`<debug id>\\t<debug file>` per pair. The server dedupes maps by checksum: a
second identical map gets « ok » back and stays filed under the FIRST debug
ID (sentry-dart-plugin#401). Each marked copy differs, so none can be moved.
Sentry's own Dart plugin adds the same pair; a debug ID never matches a Dart
name, so the pair translates nothing.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import zipfile

MARKER = 'SENTRY_DEBUG_ID_MARKER'

# A Sentry debug ID: a UUID, with an optional age appendix. It becomes a file
# name, so nothing else is accepted from the tool's output, matched whole
# (fullmatch: `$` alone lets a trailing newline through).
_DEBUG_ID = re.compile(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(-[0-9a-f]+)?$'
)


class Refused(Exception):
    """The build must not ship as it is."""


def read_map(path):
    """Return (bytes, list of names) for a valid map, or raise Refused."""
    try:
        with open(path, 'rb') as f:
            raw = f.read()
    except OSError as e:
        raise Refused(f'no obfuscation map at {path} ({e.strerror}): the build '
                      'did not write one') from None
    if not raw.startswith(b'['):
        raise Refused(f'{path} does not start with "[": not a map')
    try:
        names = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, ValueError) as e:
        raise Refused(f'{path} is not valid JSON ({e})') from None
    if not isinstance(names, list) or not all(isinstance(n, str) for n in names):
        raise Refused(f'{path} is not a JSON array of strings')
    if not names:
        raise Refused(f'{path} is empty: it would name nothing')
    if len(names) % 2:
        raise Refused(f'{path} has {len(names)} entries: a map is pairs')
    return raw, names


def check_artifact(artifact, map_path, raw):
    """Raise Refused if the artifact carries the map, by name or by bytes."""
    name = os.path.basename(map_path).casefold()
    try:
        with zipfile.ZipFile(artifact) as z:
            for info in z.infolist():
                if info.is_dir():
                    continue
                if info.filename.rsplit('/', 1)[-1].casefold() == name:
                    raise Refused(f'{artifact} carries the map as {info.filename}')
                if info.file_size == len(raw) and z.read(info) == raw:
                    raise Refused(f'{artifact} carries a copy of the map as '
                                  f'{info.filename}')
    except (OSError, zipfile.BadZipFile) as e:
        raise Refused(f'cannot read {artifact} as a zip ({e})') from None


def debug_id(cli, path):
    """The one debug ID of a debug file, read by sentry-cli, or raise Refused."""
    if not os.path.isfile(path):
        raise Refused(f'no debug file at {path}')
    env = dict(os.environ, SENTRY_DISABLE_UPDATE_CHECK='true')
    try:
        r = subprocess.run([cli, 'debug-files', 'check', '--json', path],
                           capture_output=True, text=True, env=env)
    except OSError as e:
        raise Refused(f'cannot run {cli} ({e.strerror})') from None
    if r.returncode != 0:
        raise Refused(f'sentry-cli could not read {path}: {r.stderr.strip()}')
    try:
        variants = json.loads(r.stdout).get('variants') or []
    except (ValueError, AttributeError):
        raise Refused(f'sentry-cli answered something else than JSON for {path}') from None
    ids = [v.get('debug_id') for v in variants if isinstance(v, dict) and v.get('debug_id')]
    if len(ids) != 1:
        raise Refused(f'{path} holds {len(ids)} debug IDs: a map pairs with exactly one')
    if not _DEBUG_ID.fullmatch(ids[0]):
        raise Refused(f'{path}: "{ids[0]}" is not a debug ID')
    return ids[0]


def pair(map_path, artifact, cli, debug_files):
    """Run every check, write the marked copies, return [(debug id, file)]."""
    raw, names = read_map(map_path)
    check_artifact(artifact, map_path, raw)
    if not debug_files:
        raise Refused('no debug file to pair the map with')
    pairs = [(debug_id(cli, f), f) for f in debug_files]
    seen = {}
    for i, f in pairs:
        if i in seen:
            raise Refused(f'{seen[i]} and {f} share the debug ID {i}')
        seen[i] = f
    folder = os.path.dirname(os.path.abspath(map_path))
    for i, _ in pairs:
        with open(os.path.join(folder, f'{i}.json'), 'w', encoding='utf-8') as f:
            json.dump([MARKER, i] + names, f, ensure_ascii=False, separators=(',', ':'))
    return pairs


def main(argv):
    p = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    p.add_argument('--map', required=True)
    p.add_argument('--artifact', required=True)
    p.add_argument('--sentry-cli', required=True)
    p.add_argument('debug_files', nargs='*')
    a = p.parse_args(argv)
    try:
        pairs = pair(a.map, a.artifact, a.sentry_cli, a.debug_files)
    except Refused as e:
        print(f'REFUSED: {e}', file=sys.stderr)
        return 1
    for i, f in pairs:
        print(f'{i}\t{f}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
