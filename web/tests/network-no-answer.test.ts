// @vitest-environment node
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { NextRequest } from 'next/server';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { GET as availability } from '../app/api/availability/route';
import { POST as emailCode } from '../app/api/auth/email/request/route';
import { POST as verify } from '../app/api/auth/verify/route';
import { POST as decline } from '../app/api/pro/auth/invitations/decline/route';
import { POST as google } from '../app/api/auth/google/route';
import {
  MAYBE_SAVED_MESSAGE,
  NO_CONNECTION_MESSAGE,
  send,
  sendIdempotent,
  writeFailureMessage,
} from '../lib/api/network';
import { callApi } from '../lib/bff';
import { callApiPro } from '../lib/bff-pro';

/// docs/design/network-time-limits.md §3, §4 and §14 — what the browser and our
/// web server say once a limit is reached. The clock is frozen: 12 to 30 s pass
/// at once. The wait itself is `network-limits.test.ts`'s, on a real server.

type Answer = 'never' | 'broken' | { status: number; body?: unknown } | { half: number };

/// Answers in order (the last repeats); « never » hangs until it is cancelled,
/// as `fetch` does.
function api(...answers: Answer[]) {
  const calls: { url: string; at: number; init?: RequestInit }[] = [];
  const cancelled: number[] = [];
  const from = Date.now();
  vi.stubGlobal('fetch', (url: string, init?: RequestInit) => {
    const a = answers[Math.min(calls.length, answers.length - 1)];
    calls.push({ url: String(url), at: Date.now() - from, init });
    if (a === 'broken') return Promise.reject(new TypeError('fetch failed'));
    if (a !== 'never' && 'status' in a) {
      return Promise.resolve(new Response(JSON.stringify(a.body ?? {}), { status: a.status }));
    }
    const cut = (fail: (e: Error) => void) =>
      init?.signal?.addEventListener('abort', () => {
        cancelled.push(Date.now() - from);
        fail(new DOMException('aborted', 'AbortError'));
      });
    if (a === 'never') return new Promise<Response>((_, reject) => cut(reject));
    const body = new ReadableStream<Uint8Array>({
      start(c) {
        c.enqueue(new TextEncoder().encode('{"id":'));
        cut((e) => c.error(e));
      },
    });
    return Promise.resolve(new Response(body, { status: a.half }));
  });
  return { calls, cancelled };
}

/// [work]'s answer and the time it took, with the clock run by hand.
async function timed<T>(work: Promise<T>): Promise<{ value: T; ms: number }> {
  const from = Date.now();
  let value: T | undefined;
  let done = false;
  let ms = 0;
  void work.then((v) => {
    value = v;
    done = true;
    ms = Date.now() - from;
  });
  for (let i = 0; i < 140 && !done; i++) await vi.advanceTimersByTimeAsync(500);
  expect(done, 'still waiting after 70 s').toBe(true);
  return { value: value as T, ms };
}

beforeEach(() => vi.useFakeTimers());
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe('the browser', () => {
  it('a read: status 0 after 15 s', async () => {
    const { cancelled } = api('never');
    const { value, ms } = await timed(send('/api/me'));
    expect([value.status, ms]).toEqual([0, 15_000]);
    expect(cancelled).toEqual([15_000]);
  });

  it('a save: 504 after 30 s, « peut-être enregistré »', async () => {
    api('never');
    const { value, ms } = await timed(send('/api/appointments/a1/cancel', { method: 'POST' }));
    expect([value.status, ms]).toEqual([504, 30_000]);
    expect(await value.json()).toEqual({ error: 'no_answer' });
    expect(writeFailureMessage(504, 'x')).toBe(MAYBE_SAVED_MESSAGE);
  });

  it('a save that could not connect stays « Pas de connexion »', async () => {
    api('broken');
    const { value, ms } = await timed(send('/api/appointments/a1/cancel', { method: 'POST' }));
    expect([value.status, ms]).toEqual([0, 0]);
    expect(writeFailureMessage(0, 'x')).toBe(NO_CONNECTION_MESSAGE);
    expect(writeFailureMessage(500, 'x')).toBe('x');
  });

  it('a sign-in: status 0 after 30 s — there is nothing to go and check', async () => {
    api('never');
    const { value, ms } = await timed(send('/api/auth/verify', { method: 'POST' }));
    expect([value.status, ms]).toEqual([0, 30_000]);
  });

  it('our web server’s 504: kept for a save, status 0 for the rest', async () => {
    api({ status: 504, body: { error: 'no_answer' } });
    const status = async (url: string, method: string) => (await send(url, { method })).status;
    expect(await status('/api/me', 'PATCH')).toBe(504);
    expect(await status('/api/me', 'GET')).toBe(0);
    expect(await status('/api/pro/uploads/sign', 'POST')).toBe(0);
    expect(await status('/api/pro/auth/google', 'POST')).toBe(0);
  });

  it('a save under a key: twice 15 s, one key, and never « peut-être »', async () => {
    const { calls } = api('never');
    const { value, ms } = await timed(
      sendIdempotent('/api/bookings', { method: 'POST' }, 'key-00000001', { complete: () => true }),
    );
    expect([value, ms]).toEqual([{ status: 0 }, 30_000]);
    expect(calls.map((c) => new Headers(c.init?.headers).get('Idempotency-Key'))).toEqual([
      'key-00000001',
      'key-00000001',
    ]);
  });

  it('a save that answered 201 and lost its body was done', async () => {
    api({ half: 201 });
    const { value, ms } = await timed(send('/api/pro/salons', { method: 'POST' }));
    expect([value.ok, value.status, ms]).toEqual([true, 201, 15_000]);
  });

  it('« peut-être enregistré » is said of the limit alone', () => {
    const said = (status: number) => writeFailureMessage(status, 'Refusé.');
    expect([0, 504].map(said)).toEqual([NO_CONNECTION_MESSAGE, MAYBE_SAVED_MESSAGE]);
    for (const status of [400, 401, 403, 404, 409, 422, 429, 500, 502, 503]) {
      expect(said(status), String(status)).toBe('Refusé.');
    }
  });

  it('the sentence is the app’s, word for word', () => {
    const dart = readFileSync(
      join(__dirname, '../../mobile/lib/core/constants/failure_messages.dart'),
      'utf8',
    );
    const words = dart.match(/const kMaybeSavedMessage =\s*((?:'[^']*'\s*)+);/)![1];
    expect(MAYBE_SAVED_MESSAGE).toBe([...words.matchAll(/'([^']*)'/g)].map((m) => m[1]).join(''));
  });
});

const COOKIE = {
  consumer: 'myweli_web_at=at; myweli_web_rt=rt',
  pro: 'myweli_pro_at=at; myweli_pro_rt=rt',
};

describe.each([
  ['callApi', callApi, COOKIE.consumer],
  ['callApiPro', callApiPro, COOKIE.pro],
] as const)('our web server, %s', (_name, call, cookie) => {
  const ask = (init: RequestInit, path = '/x') =>
    timed(call(new NextRequest('http://localhost/api/x', { headers: { cookie } }), path, init));
  const RENEWED = { status: 200, body: { accessToken: 'at2', refreshToken: 'rt2' } };

  it('a read: 502 after 12 s', async () => {
    api('never');
    const { value, ms } = await ask({ method: 'GET' });
    expect([value, ms]).toEqual([
      { status: 502, body: { error: 'bad_gateway' }, tokens: undefined },
      12_000,
    ]);
  });

  it('a save: 504 after 25 s; under a key, after 12', async () => {
    api('never');
    const body = { error: 'no_answer' };
    expect(await ask({ method: 'DELETE' })).toEqual({
      value: { status: 504, body, tokens: undefined },
      ms: 25_000,
    });
    expect(
      await ask({ method: 'POST', headers: { 'Idempotency-Key': 'key-00000001' } }),
    ).toEqual({ value: { status: 504, body, tokens: undefined }, ms: 12_000 });
  });

  it('a save whose connection broke stays a 502', async () => {
    api('broken');
    expect((await ask({ method: 'POST' })).value.status).toBe(502);
  });

  it('a read answered by halves: 502 after 12 s, never an empty 200', async () => {
    api({ half: 200 });
    const { value, ms } = await ask({ method: 'GET' });
    expect([value.status, ms]).toEqual([502, 12_000]);
  });

  it('a renewal whose answer is lost is asked again, with the same token', async () => {
    const { calls } = api({ status: 401 }, 'never', RENEWED, { status: 200, body: { id: 'm' } });
    const { value, ms } = await ask({ method: 'GET' });
    expect(value).toEqual({ status: 200, body: { id: 'm' }, tokens: { at: 'at2', rt: 'rt2' } });
    expect(ms).toBe(5_000);
    expect(calls[1].init?.body).toBe(calls[2].init?.body);
  });

  it('a renewal whose line broke is a lost answer too', async () => {
    const { calls } = api({ status: 401 }, 'broken', RENEWED, { status: 200, body: { id: 'm' } });
    const { value } = await ask({ method: 'GET' });
    expect(value).toEqual({ status: 200, body: { id: 'm' }, tokens: { at: 'at2', rt: 'rt2' } });
    expect(calls).toHaveLength(4);

    // Twice: nothing says the session is over.
    const again = api({ status: 401 }, 'broken');
    const lost = await ask({ method: 'POST' });
    expect(lost.value).toMatchObject({ status: 502, body: { error: 'bad_gateway' } });
    expect(lost.value).not.toHaveProperty('sessionEnded');
    expect(again.calls).toHaveLength(3);
  });

  it('lost twice: the session stays, and nothing else is asked', async () => {
    const { calls } = api({ status: 401 }, 'never');
    const { value, ms } = await ask({ method: 'GET' });
    expect([value.status, value.body, ms]).toEqual([500, { error: 'session_unavailable' }, 10_000]);
    expect(value).not.toHaveProperty('sessionEnded');
    expect(calls).toHaveLength(3);
  });

  it('one time for all its calls, and the new tokens are kept', async () => {
    api({ status: 401 }, 'never', RENEWED, 'never');
    const { value, ms } = await ask({ method: 'GET' });
    expect([value.status, value.tokens, ms]).toEqual([502, { at: 'at2', rt: 'rt2' }, 12_000]);
  });
});

describe('our web server, the routes without a session', () => {
  const post = (body: unknown) =>
    new NextRequest('http://localhost/api/x', { method: 'POST', body: JSON.stringify(body) });

  it.each([
    ['a code by e-mail', () => emailCode(post({ email: 'awa@example.ci' }))],
    ['the code typed', () => verify(post({ phoneNumber: '+2250700000000', code: '123456', email: 'awa@example.ci' }))],
    ['Google', () => google(post({ idToken: 'x' }))],
    ['an invitation declined', () => decline(post({ invitationId: 'i1', idToken: 'x', provider: 'google' }))],
  ])('%s: an error after 25 s, never a crash', async (_label, run) => {
    const { calls } = api('never');
    const { value, ms } = await timed(run());
    expect(calls).toHaveLength(1);
    expect([value.status, ms]).toEqual([504, 25_000]);
  });

  it('the slots: 502 after 12 s', async () => {
    api('never');
    const { value, ms } = await timed(
      availability(
        new NextRequest(
          'http://localhost/api/availability?providerId=p1&date=2026-12-24&serviceIds=s1&durationMinutes=30',
        ),
      ),
    );
    expect([value.status, ms]).toEqual([502, 12_000]);
  });
});

describe('one door', () => {
  const root = join(__dirname, '..');
  const files = ['app', 'lib', 'components']
    .flatMap((d) =>
      (readdirSync(join(root, d), { recursive: true }) as string[]).map((f) => join(d, f)),
    )
    .concat('middleware.ts', 'instrumentation.ts', 'instrumentation-client.ts')
    .filter((f) => /\.tsx?$/.test(f) && f !== 'lib/api/schema.ts')
    .flatMap((f) => {
      try {
        return [{ f, src: readFileSync(join(root, f), 'utf8').replace(/^\s*(\/\/|\*|\/\*).*$/gm, '') }];
      } catch {
        return [];
      }
    });

  it('no file calls `fetch` without a limit', () => {
    expect(files.length).toBeGreaterThan(300);
    const direct = files
      .filter(({ src }) => /(?<![\w.])(?:globalThis\.|window\.)?fetch\(/.test(src.replace(/async fetch\(/g, '')))
      .map(({ f }) => f)
      .sort();
    // The helper itself; the public pages, raced by `withinOnly`; the sign-out,
    // which gives up on its own after 5 s (`LOGOUT_TIMEOUT_MS`).
    expect(direct).toEqual(['lib/api/client.ts', 'lib/logout-bff.ts', 'lib/network-limits.ts']);
  });

  it('every screen that saves says the shared sentence', () => {
    // The wrappers that save without a key, read from their own files.
    const saves = new Set<string>();
    for (const { f, src } of files) {
      if (!/^lib\/(api\/(pro|account)|booking\/deposit)\.ts$/.test(f)) continue;
      for (const [, name, body] of src.matchAll(
        /export (?:async )?function (\w+)\(([\s\S]*?)\n\}/g,
      )) {
        if (/method: '(POST|PUT|PATCH|DELETE)'|'(POST|PUT|PATCH|DELETE)'[,)\n]/.test(body)) saves.add(name);
      }
    }
    expect(saves.size).toBeGreaterThan(40);
    // Nothing to say to the person: a sign-in has its own table
    // (`otp-failure.ts`), a sign-out its own outcome, a change of salon is the
    // caller's `LoadFailure`, a photo's right to be sent is the upload's.
    for (const name of [
      'logout',
      'logoutPro',
      'selectSalon',
      'requestOtp',
      'verifyOtp',
      'requestEmailOtpPro',
      'verifyEmailOtpPro',
      'loginProWithGoogle',
      'loginProWithApple',
      'registerPro',
      'registerProDevice',
      'unregisterProDevice',
      'uploadDepositProof',
    ]) {
      saves.delete(name);
    }
    const silent = files
      .filter(({ f }) => f.startsWith('components/'))
      .filter(({ src }) => [...saves].some((s) => new RegExp(`\\b${s}\\(`).test(src)))
      .filter(({ src }) => !/writeFailureMessage\(|salonRefusalMessage\(/.test(src))
      .map(({ f }) => f);
    expect(silent).toEqual([]);
  });
});
