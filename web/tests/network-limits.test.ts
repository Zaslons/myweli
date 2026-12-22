// @vitest-environment node
import { readFileSync } from 'node:fs';
import { createServer, type Server, type ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  API_READ_LIMIT_MS,
  API_REFRESH_LIMIT_MS,
  API_SAVE_LIMIT_MS,
  apiLimitMs,
  browserLimits,
  fetchWithin,
  KEYED_SAVE_LIMIT_MS,
  NoAnswerError,
  READ_LIMIT_MS,
  SAVE_LIMIT_MS,
  SILENCE_LIMIT_MS,
  UPLOAD_BYTES_PER_SECOND,
  uploadLimits,
  whole,
  withinOnly,
} from '../lib/network-limits';

/// docs/design/network-time-limits.md §3 and §14: the numbers, against the
/// app's and the API's own files, and the wait itself, against a real server
/// that misbehaves on purpose.

let server: Server | undefined;

/// A server that does [answer], its address, and how many clients hung up.
async function serve(answer: (res: ServerResponse) => void) {
  const seen = { asked: 0, hungUp: 0 };
  server = createServer((_req, res) => {
    seen.asked += 1;
    res.on('close', () => {
      if (!res.writableEnded) seen.hungUp += 1;
    });
    answer(res);
  });
  await new Promise<void>((r) => server!.listen(0, '127.0.0.1', r));
  return { url: `http://127.0.0.1:${(server.address() as AddressInfo).port}/`, seen };
}

afterEach(async () => {
  server?.closeAllConnections();
  await new Promise<void>((r) => (server ? server.close(() => r()) : r()));
  server = undefined;
});

const pause = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));

async function failure(work: Promise<unknown>): Promise<unknown> {
  return work.then(
    () => undefined,
    (e: unknown) => e,
  );
}

describe('fetchWithin, against a real server', () => {
  it('never answered: given up at the limit, and the line is closed', async () => {
    const { url, seen } = await serve(() => {});
    const from = Date.now();
    const cause = await failure(fetchWithin(url, undefined, { start: 150, silence: 150 }));
    expect(cause).toBeInstanceOf(NoAnswerError);
    expect(String(cause)).not.toContain('127.0.0.1');
    expect(Date.now() - from).toBeGreaterThanOrEqual(140);
    expect(Date.now() - from).toBeLessThan(2000);
    await pause(50);
    expect(seen).toEqual({ asked: 1, hungUp: 1 });
  });

  it('a slow answer that keeps coming is whole, however long it takes', async () => {
    const { url } = await serve(async (res) => {
      res.writeHead(200, { 'content-type': 'application/json', 'x-kept': 'yes' });
      for (const piece of ['{"it', 'ems"', ':[1', ',2,', '3]', '}']) {
        res.write(piece);
        await pause(100);
      }
      res.end();
    });
    // 600 ms in all: twice the start limit and the silence limit.
    const res = await fetchWithin(url, undefined, { start: 300, silence: 300 });
    expect(res.headers.get('x-kept')).toBe('yes');
    expect(await res.json()).toEqual({ items: [1, 2, 3] });
  });

  it('started, then silent: the status stays, the body does not', async () => {
    const { url, seen } = await serve((res) => {
      res.writeHead(201, { 'content-type': 'application/json' });
      res.write('{"id":');
    });
    const res = await fetchWithin(url, undefined, { start: 2000, silence: 150 });
    // A save that answered 201 was done.
    expect([res.ok, res.status]).toEqual([true, 201]);
    expect(await res.text()).toBe('');
    await pause(50);
    expect(seen.hungUp).toBe(1);
  });

  it('its head alone, then silent: the same', async () => {
    const { url, seen } = await serve((res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.flushHeaders();
    });
    const from = Date.now();
    const res = await fetchWithin(url, undefined, { start: 2000, silence: 150 });
    expect(Date.now() - from).toBeLessThan(1500);
    expect([res.status, await res.text()]).toEqual([200, '']);
    await pause(50);
    expect(seen.hungUp).toBe(1);
  });

  it('started, then broken: the same', async () => {
    const { url } = await serve((res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.write('{"id":', () => res.destroy());
    });
    const res = await fetchWithin(url, undefined, { start: 2000, silence: 2000 });
    expect([res.status, await res.text()]).toEqual([200, '']);
  });

  it('without a silence limit, the start covers the whole answer', async () => {
    const { url } = await serve(async (res) => {
      res.writeHead(200);
      for (let i = 0; i < 20 && !res.destroyed; i++) {
        res.write('.');
        await pause(50);
      }
      res.end();
    });
    const from = Date.now();
    const res = await fetchWithin(url, undefined, { start: 200, silence: null });
    expect(await res.text()).toBe('');
    expect(Date.now() - from).toBeLessThan(700);
  });

  it('nobody there is its own error, not « no answer »', async () => {
    const { url } = await serve(() => {});
    server!.closeAllConnections();
    await new Promise<void>((r) => server!.close(() => r()));
    server = undefined;
    const cause = await failure(fetchWithin(url, undefined, { start: 2000, silence: 2000 }));
    expect(cause).toBeInstanceOf(TypeError);
  });

  it('a 204 with an empty body, as some browsers give one, stays a 204', async () => {
    // A `Response` refuses to be built with a 204 AND a body, even an empty one:
    // a deletion that was done would have read « Pas de connexion ».
    const empty = new Response(new Uint8Array(0)).body;
    vi.stubGlobal('fetch', async () => ({ status: 204, statusText: '', headers: new Headers(), body: empty }));
    try {
      const res = await fetchWithin('/x', { method: 'DELETE' }, { start: 2000, silence: 2000 });
      expect([res.ok, res.status, res.body]).toEqual([true, 204, null]);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it('an answer without a body goes through', async () => {
    const { url } = await serve((res) => res.writeHead(204).end());
    expect((await fetchWithin(url, undefined, { start: 2000, silence: 2000 })).status).toBe(204);
  });
});

describe('withinOnly, the public pages’ limit', () => {
  it('gives up on the body too', async () => {
    const { url } = await serve((res) => {
      res.writeHead(200);
      res.write('{');
    });
    expect(await failure(withinOnly(fetch(url).then(whole), 150))).toBeInstanceOf(NoAnswerError);
  });

  it('hands the answer, and the error, on as they came', async () => {
    const { url } = await serve((res) => res.end('{"a":1}'));
    expect(await (await withinOnly(fetch(url).then(whole), 2000)).json()).toEqual({ a: 1 });
    const own = new Error('mine');
    expect(await failure(withinOnly(Promise.reject(own), 2000))).toBe(own);
  });

  it('the generated client goes through it, with nothing that cancels', () => {
    const source = readFileSync(join(__dirname, '../lib/api/client.ts'), 'utf8').replace(/\/\/.*$/gm, '');
    expect(source).toMatch(/fetch: \(request: Request\) =>\s*withinOnly\(fetch\(request\)\.then\(whole\), API_READ_LIMIT_MS\)/);
    expect(source).not.toContain('signal');
  });
});

describe('which limit a browser request gets', () => {
  const read = { start: 15_000, silence: 15_000, maySave: false };
  const asks = { start: 30_000, silence: 15_000, maySave: false };
  const save = { start: 30_000, silence: 15_000, maySave: true };
  const keyed = { start: 15_000, silence: 15_000, maySave: true };
  const key = { 'Idempotency-Key': 'k-12345678' };

  it.each([
    ['GET', '/api/pro/appointments?page=2', undefined, read],
    [undefined, '/api/localities', undefined, read],
    ['HEAD', '/x', undefined, read],
    ['POST', '/api/pro/uploads/sign', undefined, read],
    ['POST', '/api/uploads/sign', undefined, read],
    ['POST', '/api/auth/request-otp', undefined, asks],
    ['POST', '/api/auth/verify', undefined, asks],
    ['POST', '/api/auth/google', undefined, asks],
    ['POST', '/api/pro/auth/apple', undefined, asks],
    ['POST', '/api/pro/auth/email/request', undefined, asks],
    ['POST', '/api/pro/auth/email/verify', undefined, asks],
    ['POST', '/api/pro/auth/logout', undefined, asks],
    ['POST', '/api/pro/salons/select', undefined, asks],
    // A sign-UP makes an account, and an invitation accepted is one membership.
    ['POST', '/api/pro/auth/register', undefined, save],
    ['POST', '/api/pro/auth/invitations/accept', undefined, save],
    ['POST', '/api/appointments/a1/cancel', undefined, save],
    ['PATCH', '/api/me', undefined, save],
    ['PUT', '/api/me/notification-preferences', undefined, save],
    ['DELETE', '/api/pro/account', undefined, save],
    ['POST', '/api/bookings', key, keyed],
    ['POST', '/api/pro/catalogue/services', new Headers(key), keyed],
  ])('%s %s', (method, url, headers, limits) => {
    expect(browserLimits(url, { method, headers })).toEqual(limits);
  });

  it('a photo gets a second more for each 40 KB', () => {
    expect(uploadLimits(0)).toEqual({ start: 30_000, silence: 15_000 });
    expect(uploadLimits(2 * 1024 * 1024).start).toBe(30_000 + 51_000);
  });

  it('our web server gives up on the same request first', () => {
    for (const [method, path, headers] of [
      ['GET', '/me', undefined],
      ['POST', '/uploads/sign', undefined],
      ['POST', '/providers/p1/services', key],
      ['POST', '/appointments/a1/cancel', undefined],
      ['DELETE', '/me', undefined],
    ] as const) {
      const init = { method, headers };
      expect(apiLimitMs(path, init), `${method} ${path}`).toBeLessThan(browserLimits(path, init).start);
    }
    expect(apiLimitMs('/me', { method: 'GET' })).toBe(12_000);
    expect(apiLimitMs('/providers/p1/services', { method: 'POST', headers: key })).toBe(12_000);
    expect(apiLimitMs('/appointments/a1/cancel', { method: 'POST' })).toBe(25_000);
  });
});

describe('the three projects’ numbers', () => {
  const root = join(__dirname, '../..');
  const durations = (file: string) =>
    Object.fromEntries(
      [
        ...readFileSync(join(root, file), 'utf8').matchAll(
          /^const (?:Duration )?(k\w+) = Duration\((seconds|milliseconds): (\d+)\);/gm,
        ),
      ].map(([, name, unit, n]) => [name, Number(n) * (unit === 'seconds' ? 1000 : 1)]),
    );
  const app = durations('mobile/lib/core/net/network_limits.dart');
  const api = durations('backend/lib/src/net/outside_limits.dart');

  it('the browser waits as the app does', () => {
    expect({
      read: READ_LIMIT_MS,
      keyed: KEYED_SAVE_LIMIT_MS,
      save: SAVE_LIMIT_MS,
      silence: SILENCE_LIMIT_MS,
    }).toEqual({
      read: app.kReadLimit,
      keyed: app.kKeyedSaveLimit,
      save: app.kSaveLimit,
      silence: app.kSilenceLimit,
    });
    const upload = readFileSync(join(root, 'mobile/lib/core/net/network_limits.dart'), 'utf8').match(
      /kUploadBytesPerSecond = (\d+) \* (\d+);/,
    )!;
    expect(UPLOAD_BYTES_PER_SECOND).toBe(Number(upload[1]) * Number(upload[2]));
  });

  it('whoever waits gives up last', () => {
    const outside = Object.entries(api);
    expect(outside.length).toBeGreaterThanOrEqual(6);
    for (const [name, ms] of outside) {
      expect(ms, `${name} (the API) before our web server`).toBeLessThan(API_READ_LIMIT_MS);
    }
    expect(API_READ_LIMIT_MS).toBeLessThan(READ_LIMIT_MS);
    expect(API_READ_LIMIT_MS).toBeLessThan(KEYED_SAVE_LIMIT_MS);
    expect(API_SAVE_LIMIT_MS).toBeLessThan(SAVE_LIMIT_MS);
  });

  it('two tries at a renewal end inside the API’s 30 s, and inside a read', () => {
    const grace = readFileSync(join(root, 'backend/lib/src/auth/auth_repository.dart'), 'utf8').match(
      /kRefreshReuseGrace = Duration\(seconds: (\d+)\)/,
    )!;
    expect(2 * API_REFRESH_LIMIT_MS).toBeLessThan(Number(grace[1]) * 1000);
    expect(2 * API_REFRESH_LIMIT_MS).toBeLessThan(API_READ_LIMIT_MS);
  });
});
