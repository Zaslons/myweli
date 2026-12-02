// @vitest-environment node
import { NextRequest, type NextResponse } from 'next/server';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { GET as getDepositShot } from '../app/api/appointments/[id]/deposit-screenshot/route';
import { POST as logoutClient } from '../app/api/auth/logout/route';
import { GET as getMe } from '../app/api/me/route';
import { POST as logoutPro } from '../app/api/pro/auth/logout/route';
import { GET as getProMe } from '../app/api/pro/me/route';
import { POST as selectSalon } from '../app/api/pro/salons/select/route';
import { LOGOUT_TIMEOUT_MS } from '../lib/logout-bff';

/// docs/design/backend-session-end.md §3.7 / §6 / §15 — the website's half of
/// F3: « Se déconnecter » ends the session on the server before it clears the
/// cookies, a session the server ended leaves no cookie behind, and only this
/// site's own pages may sign anyone out. Only the API is faked: `fetch` is the
/// server, and what is read is the answer's own `Set-Cookie`.

const SITE = 'https://myweli.com';
const COOKIES =
  'myweli_web_at=c-at; myweli_web_rt=c-rt; ' +
  'myweli_pro_at=p-at; myweli_pro_rt=p-rt; myweli_pro_salon=s2';

function request(
  path: string,
  {
    method = 'GET',
    headers = {},
    cookie = COOKIES,
    body,
  }: {
    method?: string;
    headers?: Record<string, string>;
    cookie?: string;
    body?: unknown;
  } = {},
): NextRequest {
  return new NextRequest(`${SITE}${path}`, {
    method,
    headers: { host: 'myweli.com', ...(cookie ? { cookie } : {}), ...headers },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
}

/// The cookies an answer clears, and the ones it sets to a value.
function cookiesOf(res: NextResponse) {
  const all = res.cookies.getAll();
  const gone = (c: (typeof all)[number]) =>
    c.value === '' && new Date(c.expires ?? Number.NaN).getTime() === 0;
  return {
    cleared: all.filter(gone).map((c) => c.name).sort(),
    set: Object.fromEntries(all.filter((c) => !gone(c)).map((c) => [c.name, c.value])),
  };
}

type Answer = () => Response | Promise<Response>;
type Call = { url: string; init: RequestInit };

/// The server's answers, one per request, in order; any further call throws.
function server(...answers: Answer[]): Call[] {
  const calls: Call[] = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init: RequestInit = {}) => {
      calls.push({ url: String(url), init });
      const answer = answers[calls.length - 1];
      if (!answer) throw new Error(`unexpected call ${calls.length}: ${String(url)}`);
      return answer();
    }),
  );
  return calls;
}

const status = (s: number): Answer => () => new Response(null, { status: s });
const json = (s: number, body: unknown): Answer => () =>
  new Response(JSON.stringify(body), { status: s });

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

const CLIENT = {
  name: 'client',
  logout: logoutClient,
  page: '/api/auth/logout',
  api: '/auth/logout',
  refreshToken: 'c-rt',
  cookies: ['myweli_web_at', 'myweli_web_rt'],
  me: getMe,
  mePage: '/api/me',
  refresh: '/auth/refresh',
};
const PRO = {
  name: 'Pro',
  logout: logoutPro,
  page: '/api/pro/auth/logout',
  api: '/auth/provider/logout',
  refreshToken: 'p-rt',
  cookies: ['myweli_pro_at', 'myweli_pro_rt', 'myweli_pro_salon'],
  me: getProMe,
  mePage: '/api/pro/me',
  refresh: '/auth/provider/refresh',
};

const OWN = { 'sec-fetch-site': 'same-origin', origin: SITE };

describe.each([CLIENT, PRO])('« Se déconnecter » — $name', (s) => {
  const ask = (headers: Record<string, string> = OWN, cookie = COOKIES) =>
    s.logout(request(s.page, { method: 'POST', headers, cookie }));

  it('sends this session’s refresh token to the API, then clears its cookies only', async () => {
    const calls = server(status(204));

    const res = await ask();

    expect(calls).toHaveLength(1);
    expect(new URL(calls[0].url).pathname).toBe(s.api);
    expect(calls[0].init.method).toBe('POST');
    expect(new Headers(calls[0].init.headers).get('content-type')).toBe('application/json');
    expect(JSON.parse(String(calls[0].init.body))).toEqual({ refreshToken: s.refreshToken });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true });
    expect(cookiesOf(res)).toEqual({ cleared: s.cookies, set: {} });
  });

  it('waits for the API before answering', async () => {
    let answer!: (r: Response) => void;
    server(() => new Promise<Response>((r) => (answer = r)));
    let done = false;
    const pending = ask().then((r) => {
      done = true;
      return r;
    });

    await new Promise((r) => setTimeout(r, 20));
    expect(done).toBe(false);

    answer(new Response(null, { status: 204 }));
    expect(cookiesOf(await pending).cleared).toEqual(s.cookies);
  });

  it.each<[string, Answer]>([
    ['a 429', status(429)],
    ['a 500', status(500)],
    ['a 404 (an API older than the route)', status(404)],
    [
      'no answer',
      () => {
        throw new TypeError('fetch failed');
      },
    ],
  ])('%s from the API: signed out here all the same', async (_label, answer) => {
    const calls = server(answer);

    const res = await ask();

    expect(calls).toHaveLength(1);
    expect(res.status).toBe(200);
    expect(cookiesOf(res).cleared).toEqual(s.cookies);
  });

  it('an API that never answers holds the sign-out five seconds, no more', async () => {
    vi.useFakeTimers();
    const calls: RequestInit[] = [];
    vi.stubGlobal(
      'fetch',
      vi.fn(
        (_url: string, init: RequestInit) =>
          new Promise<Response>((_ok, fail) => {
            calls.push(init);
            init.signal?.addEventListener('abort', () => fail(new Error('aborted')));
          }),
      ),
    );
    let done = false;
    const pending = ask().then((r) => {
      done = true;
      return r;
    });

    await vi.advanceTimersByTimeAsync(LOGOUT_TIMEOUT_MS - 1);
    expect(calls).toHaveLength(1);
    expect(done).toBe(false);
    await vi.advanceTimersByTimeAsync(1);

    expect(LOGOUT_TIMEOUT_MS).toBe(5000);
    expect(cookiesOf(await pending).cleared).toEqual(s.cookies);
  });

  it('no refresh cookie: nothing to end on the server, the rest is cleared', async () => {
    const calls = server();

    const res = await ask(OWN, 'myweli_web_at=c-at; myweli_pro_at=p-at');

    expect(calls).toHaveLength(0);
    expect(res.status).toBe(200);
    expect(cookiesOf(res).cleared).toEqual(s.cookies);
  });

  it.each<[string, Record<string, string>]>([
    ['another myweli.com host', { 'sec-fetch-site': 'same-site', origin: 'https://admin.myweli.com' }],
    ['another site', { 'sec-fetch-site': 'cross-site', origin: 'https://evil.example' }],
    ['another site, whatever Origin claims', { 'sec-fetch-site': 'cross-site', origin: SITE }],
    ['an old browser, another site', { origin: 'https://evil.example' }],
    ['an old browser, a host that only starts like ours', { origin: 'https://myweli.com.evil.example' }],
    ['an old browser, another port', { origin: 'https://myweli.com:8443' }],
    ['an old browser, a hidden origin', { origin: 'null' }],
  ])('asked by %s: 403, and the session is left alone', async (_label, headers) => {
    const calls = server(status(204));

    const res = await ask(headers);

    expect(res.status).toBe(403);
    expect(await res.json()).toEqual({ error: 'forbidden' });
    expect(calls).toHaveLength(0);
    expect(res.headers.getSetCookie()).toEqual([]);
  });

  it.each<[string, Record<string, string>]>([
    ['an old browser on our own page', { origin: SITE }],
    ['no browser at all', {}],
  ])('%s is served', async (_label, headers) => {
    const calls = server(status(204));

    const res = await ask(headers);

    expect(res.status).toBe(200);
    expect(calls).toHaveLength(1);
  });
});

describe.each([CLIENT, PRO])('a session that cannot be renewed — $name', (s) => {
  const ask = () => s.me(request(s.mePage));

  it('refused (401): `session_expired`, and its cookies go — the other session’s stay', async () => {
    const calls = server(status(401), json(401, { error: 'refresh_invalid' }));

    const res = await ask();

    expect(calls.map((c) => new URL(c.url).pathname)[1]).toBe(s.refresh);
    expect(calls).toHaveLength(2);
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({ error: 'session_expired' });
    expect(cookiesOf(res)).toEqual({ cleared: s.cookies, set: {} });
  });

  it.each<[string, Answer]>([
    ['a 429', json(429, { error: 'rate_limited' })],
    ['a 500', status(500)],
    ['a 503', status(503)],
    ['a 200 cut off', () => new Response('{"accessToken":"n', { status: 200 })],
    ['a 200 without its tokens', json(200, { accessToken: 'na' })],
    [
      'no answer',
      () => {
        throw new TypeError('fetch failed');
      },
    ],
  ])('%s is not a refusal: a 502 to retry, and the cookies stay', async (_label, answer) => {
    const calls = server(status(401), answer);

    const res = await ask();

    expect(calls).toHaveLength(2); // the call itself is not sent again
    expect(res.status).toBe(502);
    expect(await res.json()).toEqual({ error: 'bad_gateway' });
    expect(res.headers.getSetCookie()).toEqual([]);
  });

  it('a 401 with no refresh cookie is the API’s own answer, and clears nothing', async () => {
    server(json(401, { error: 'unauthorized' }));

    const res = await s.me(
      request(s.mePage, { cookie: 'myweli_web_at=c-at; myweli_pro_at=p-at' }),
    );

    expect(res.status).toBe(401);
    expect(res.headers.getSetCookie()).toEqual([]);
  });
});

describe('the routes that do more than pass the answer on', () => {
  const rotated = json(200, { accessToken: 'na', refreshToken: 'nr' });
  const pick = () =>
    selectSalon(request('/api/pro/salons/select', { method: 'POST', body: { salonId: 's3' } }));

  it('the salon switch: a refused refresh clears the Pro session, and keeps no salon', async () => {
    server(status(401), status(401));

    const res = await pick();

    expect(res.status).toBe(401);
    expect(cookiesOf(res)).toEqual({ cleared: PRO.cookies, set: {} });
  });

  it('the salon switch: renewed and accepted → the new tokens and the salon', async () => {
    server(status(401), rotated, json(200, { provider: { id: 's3' } }));

    const res = await pick();

    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ provider: { id: 's3' } });
    expect(cookiesOf(res)).toEqual({
      cleared: [],
      set: { myweli_pro_at: 'na', myweli_pro_rt: 'nr', myweli_pro_salon: 's3' },
    });
  });

  it('the salon switch: renewed and refused → the new tokens, the salon untouched', async () => {
    server(status(401), rotated, json(403, { error: 'forbidden' }));

    const res = await pick();

    expect(res.status).toBe(403);
    expect(cookiesOf(res)).toEqual({
      cleared: [],
      set: { myweli_pro_at: 'na', myweli_pro_rt: 'nr' },
    });
  });

  const shot = () =>
    getDepositShot(request('/api/appointments/a1/deposit-screenshot?redirect=1'), {
      params: { id: 'a1' },
    });

  it('the deposit photo’s redirect carries the renewed tokens', async () => {
    // Dropped, they left the browser holding a spent refresh token: its next
    // use, past the thirty seconds of grace, ended the session.
    server(status(401), rotated, json(200, { url: 'https://cdn.example/shot.jpg' }));

    const res = await shot();

    expect(res.status).toBe(307);
    expect(res.headers.get('location')).toBe('https://cdn.example/shot.jpg');
    expect(cookiesOf(res).set).toEqual({ myweli_web_at: 'na', myweli_web_rt: 'nr' });
  });
});
