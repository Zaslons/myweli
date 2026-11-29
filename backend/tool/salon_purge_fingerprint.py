#!/usr/bin/env python3
"""Take one salon purge fingerprint (B0.24, §6.6 steps 3 and 5). READ-ONLY.

    python3 -I tool/salon_purge_fingerprint.py production OUT.txt
    python3 -I tool/salon_purge_fingerprint.py local OUT.txt postgres://…/db

`production` starts the Cloud SQL Auth Proxy on 127.0.0.1:15433 with the
operator's gcloud login, reads DATABASE_URL at the version
infra/gcp/service.yaml pins (in memory, never printed or written), runs
`salon_purge_fingerprint.sql` in a session that cannot write
(`default_transaction_read_only=on`, then `BEGIN READ ONLY`, then a refused
probe write), writes its output to OUT.txt and stops the proxy.

Every production read is the owner's yes. Compare two reads with
`salon_purge_fingerprint_compare.py`. The output holds hashes, counts,
timestamps and salon keys (md5 prefixes) only.
"""
import os
import socket
import subprocess
import sys
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
SQL = os.path.join(HERE, 'salon_purge_fingerprint.sql')
INSTANCE = 'myweli:europe-west9:myweli-db'
PORT = 15433
SECRET, VERSION = 'DATABASE_URL', '1'  # infra/gcp/service.yaml pins version 1


def port_busy(port):
    with socket.socket() as s:
        s.settimeout(1)
        return s.connect_ex(('127.0.0.1', port)) == 0


def production_env():
    out = subprocess.run(
        ['gcloud', 'secrets', 'versions', 'access', VERSION,
         f'--secret={SECRET}', '--project=myweli'],
        capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(f'STOP: {SECRET} v{VERSION} unreadable (gcloud exit {out.returncode})')
    u = urllib.parse.urlsplit(out.stdout.strip())
    if u.scheme not in ('postgres', 'postgresql') or not u.path.strip('/'):
        sys.exit(f'STOP: {SECRET} has an unexpected shape')
    return dict(PGHOST='127.0.0.1', PGPORT=str(PORT),
                PGUSER=urllib.parse.unquote(u.username or ''),
                PGPASSWORD=urllib.parse.unquote(u.password or ''),
                PGDATABASE=u.path.strip('/'),
                PGSSLMODE='disable')  # the proxy carries TLS to Cloud SQL


def local_env(url):
    u = urllib.parse.urlsplit(url)
    if u.hostname not in ('localhost', '127.0.0.1'):
        sys.exit('STOP: `local` takes a localhost URL only')
    return dict(PGHOST=u.hostname, PGPORT=str(u.port or 5432),
                PGUSER=urllib.parse.unquote(u.username or ''),
                PGPASSWORD=urllib.parse.unquote(u.password or ''),
                PGDATABASE=u.path.strip('/'), PGSSLMODE='disable')


def run(pg, out_path):
    env = {k: v for k, v in os.environ.items() if not k.startswith('PG')}
    env.update(pg)
    env['PGOPTIONS'] = '-c default_transaction_read_only=on'
    env['PGCONNECT_TIMEOUT'] = '15'
    r = subprocess.run(['psql', '-X', '-q', '-f', SQL],
                       capture_output=True, text=True, env=env)
    with open(out_path, 'w', encoding='utf-8') as f:
        f.write(r.stdout)
    # The probe's refusal is the one expected error; anything else is shown.
    errs = [l for l in r.stderr.splitlines()
            if 'cannot execute UPDATE in a read-only transaction' not in l]
    for l in errs[:5]:
        print('psql:', l[:300])
    lines = r.stdout.splitlines()
    print(f'psql exit {r.returncode}; {len(lines)} lines written to {out_path}')
    for l in lines:
        if l.startswith(('meta|', 'guard|')):
            print(' ', l)
    targets = next((l for l in lines if l.startswith('A|targets|')), '')
    print(f'  targets: {len([k for k in targets[10:].split(",") if k])} salon(s)')
    return r.returncode


def main(argv):
    if len(argv) < 2 or argv[0] not in ('production', 'local'):
        sys.exit(__doc__)
    mode, out_path = argv[0], argv[1]
    if mode == 'local':
        return run(local_env(argv[2]), out_path)
    if port_busy(PORT):
        sys.exit(f'STOP: 127.0.0.1:{PORT} is already in use; not touching it')
    proxy = subprocess.Popen(
        ['cloud-sql-proxy', '--gcloud-auth', '--address', '127.0.0.1',
         '--port', str(PORT), INSTANCE],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    try:
        for _ in range(60):
            if port_busy(PORT) or proxy.poll() is not None:
                break
            time.sleep(0.5)
        if proxy.poll() is not None or not port_busy(PORT):
            err = (proxy.stderr.read() if proxy.poll() is not None else '')[:300]
            sys.exit(f'STOP: the proxy did not start. {err}')
        return run(production_env(), out_path)
    finally:
        proxy.terminate()
        try:
            proxy.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proxy.kill()


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
