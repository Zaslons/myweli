#!/usr/bin/env python3
"""Compare two salon purge fingerprints (B0.24, §6.6 steps 3 and 5).

    python3 -I tool/salon_purge_fingerprint_compare.py before.txt after.txt

Reads two outputs of `salon_purge_fingerprint.sql`, taken around ONE
maintenance run, and answers:

  PASS     nothing the purge reaches changed. Other salons' or tables'
           changes, if any, are listed as activity, with their newest
           created/updated time against the window;
  FAIL     something the purge reaches changed: a target salon's rows in any
           table, the target set itself, a written reason in MyWeli's log, or
           a kept Clients search text. While rehearsing this means a rehearsal
           COMMITTED something;
  INVALID  a read is not one: not read-only, the probe write not refused, a
           table left uncovered, or the read cut short.

Exit codes 0, 1, 2. Prints keys (md5 prefixes) and table names only.
`--expect-change` reverses the verdict for the purge's reach, for the local
control where a real purge must show.
"""
import sys


def parse(path):
    meta, guards, targets = {}, [], None
    a, s, g = {}, {}, {}
    with open(path, encoding='utf-8') as f:
        for raw in f:
            line = raw.rstrip('\n')
            if not line:
                continue
            p = line.split('|')
            kind = p[0]
            if kind == 'meta':
                meta[p[1]] = p[2]
            elif kind == 'guard':
                guards.append((p[1], p[2]))
            elif kind == 'A' and p[1] == 'targets':
                targets = tuple(k for k in p[2].split(',') if k)
            elif kind == 'A':
                a[p[1]] = (p[3], p[4])
            elif kind == 'S':
                s[(p[1], p[2])] = (p[3], p[4], p[5])
            elif kind == 'G':
                g[p[1]] = (p[3], p[4], p[5])
            else:
                raise SystemExit(f'INVALID: an unknown line kind {kind!r}')
    return meta, guards, targets, a, s, g


def invalid(name, meta, guards, targets):
    why = []
    if 'end' not in meta:
        why.append('no meta|end line: the read was cut short')
    if ('read_only', 'on') not in guards:
        why.append('not read-only')
    if ('probe', '25006') not in guards:
        why.append('the probe write was not refused with 25006')
    why += [f'table not covered: {v}' for k, v in guards if k == 'uncovered']
    if targets is None:
        why.append('no A|targets line')
    return [f'{name}: {w}' for w in why]


def main(argv):
    expect_change = '--expect-change' in argv
    args = [x for x in argv if not x.startswith('--')]
    if len(args) != 2:
        raise SystemExit(__doc__)
    b = parse(args[0])
    af = parse(args[1])
    bad = invalid('before', b[0], b[1], b[2]) + invalid('after', af[0], af[1], af[2])
    if bad:
        print('INVALID')
        for w in bad:
            print(' -', w)
        return 2

    (bm, _, bt, ba, bs, bg), (am, _, at, aa, as_, ag) = b, af
    window = (bm['now'], am['end'])
    targets = set(bt) | set(at)
    reach, activity = [], []

    if bt != at:
        reach.append(f'the target set changed: {len(bt)} → {len(at)} salons')
    for what in sorted(set(ba) | set(aa)):
        if ba.get(what) != aa.get(what):
            reach.append(f'A {what}: rows {ba.get(what, ("-",))[0]} → '
                         f'{aa.get(what, ("-",))[0]}, hash changed')
    for table, key in sorted(set(bs) | set(as_)):
        before, after = bs.get((table, key)), as_.get((table, key))
        if before == after:
            continue
        rows = f'rows {before[0] if before else 0} → {after[0] if after else 0}'
        if key in targets:
            reach.append(f'S {table} target {key}: {rows}')
        else:
            newest = after[2] if after else (before[2] if before else '')
            inside = bool(newest) and newest >= window[0]
            note = ('newest write inside the window' if inside else
                    'no timestamp inside the window explains it')
            activity.append(f'S {table} salon {key}: {rows} ({note})')
    for table in sorted(set(bg) | set(ag)):
        if bg.get(table) != ag.get(table):
            r0 = bg.get(table, ('0',))[0]
            r1 = ag.get(table, ('0',))[0]
            activity.append(f'G {table}: rows {r0} → {r1}')

    print(f'window {window[0]} → {window[1]}')
    print(f'targets: {len(at)} salon(s)')
    if expect_change:
        verdict = 'CHANGE SEEN' if reach else 'NO CHANGE SEEN'
        code = 0 if reach else 1
    else:
        verdict = 'FAIL' if reach else 'PASS'
        code = 1 if reach else 0
    print(verdict)
    for line in reach:
        print(' - reach:', line)
    for line in activity:
        print(' - activity:', line)
    if not reach and not activity:
        print(' - nothing changed at all')
    return code


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
