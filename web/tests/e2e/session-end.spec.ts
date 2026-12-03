import { type BrowserContext, expect, type Page, test } from '@playwright/test';
import { signInConsumer, signInPro } from './_auth';

/// F3 on the website (docs/design/backend-session-end.md §3.7, §15), in a real
/// browser — the one that decides which cookies go with a request, what
/// `Sec-Fetch-Site` says, and whether a `Set-Cookie` is obeyed.

const STUB = `http://127.0.0.1:${process.env.STUB_PORT ?? '8787'}`;

type Surface = {
  name: string;
  signIn: (page: Page) => Promise<void>;
  home: string;
  login: RegExp;
  bff: string;
  api: '/auth/logout' | '/auth/provider/logout';
  at: string;
  rt: string;
  /// On the page only once its own reads answered.
  loaded: string;
  /// What the page reads second, once its first read is in.
  second: string;
};

const CLIENT: Surface = {
  name: 'client',
  signIn: (page) => signInConsumer(page),
  home: '/mon-compte',
  login: /\/connexion/,
  bff: '/api/auth/logout',
  api: '/auth/logout',
  at: 'myweli_web_at',
  rt: 'myweli_web_rt',
  loaded: 'Beauté Divine',
  second: '/api/appointments',
};
const PRO: Surface = {
  name: 'Pro',
  signIn: (page) => signInPro(page),
  home: '/pro',
  login: /\/pro\/connexion/,
  bff: '/api/pro/auth/logout',
  api: '/auth/provider/logout',
  at: 'myweli_pro_at',
  rt: 'myweli_pro_rt',
  loaded: 'Demandes en attente',
  second: '/api/pro/appointments',
};

async function jar(context: BrowserContext): Promise<Record<string, string>> {
  return Object.fromEntries((await context.cookies()).map((c) => [c.name, c.value]));
}

/// The session's refresh cookie, with a token of this test's own in it: the
/// stub gives every sign-in the same one, and other specs sign out too.
async function nameTheToken(context: BrowserContext, s: Surface): Promise<string> {
  const cookie = (await context.cookies()).find((c) => c.name === s.rt);
  expect(cookie, `${s.rt} after the sign-in`).toBeDefined();
  const value = `e2e-${s.name}-${crypto.randomUUID()}`;
  await context.addCookies([{ ...cookie!, value }]);
  return value;
}

/// Signs in on a page of its own, and closes it.
///
/// `signIn` returns on the landing page's ADDRESS, and that page is still
/// reading. A test that then changes the session and opens the page it is about
/// would meet both: CI once recorded the landing page's second read, the very one
/// the busy test forbids. Recording only from the navigation on would not do: the
/// old page keeps asking until the new document takes its place.
async function signInAndLeave(context: BrowserContext, s: Surface): Promise<void> {
  const landing = await context.newPage();
  await s.signIn(landing);
  await landing.close();
}

for (const s of [CLIENT, PRO]) {
  test(`${s.name}: « Se déconnecter » ends the session on the server, then here`, async ({
    page,
    context,
    request,
  }) => {
    await s.signIn(page);
    const token = await nameTheToken(context, s);

    await page.getByRole('button', { name: 'Se déconnecter' }).first().click();
    await expect(page).not.toHaveURL(new RegExp(`${s.home}$`));

    const told = await (await request.get(`${STUB}/__stub/logouts`)).json();
    expect(told[s.api].filter((t: string) => t === token)).toHaveLength(1);
    const left = await jar(context);
    expect(left).not.toHaveProperty(s.at);
    expect(left).not.toHaveProperty(s.rt);

    await page.goto(s.home);
    await expect(page).toHaveURL(s.login);
  });

  // Another PORT of the same host is another origin of the same SITE: what a
  // page on another myweli.com host is to us. `SameSite=Lax` lets its POST carry
  // the cookies. `localhost` is another site: no cookie goes, but the form is a
  // top-level navigation, and its answer may clear them all the same.
  for (const trap of [
    { from: 'same-site', origin: STUB },
    { from: 'cross-site', origin: STUB.replace('127.0.0.1', 'localhost') },
  ]) {
    test(`${s.name}: a ${trap.from} page cannot sign anyone out`, async ({
      page,
      context,
      request,
    }) => {
      await s.signIn(page);
      const token = await nameTheToken(context, s);
      const target = new URL(page.url()).origin + s.bff;
      await page.goto(`${trap.origin}/__stub/piege?action=${encodeURIComponent(target)}`);
      const asked = page.waitForRequest(target);
      const answered = page.waitForResponse(target);
      await page.getByRole('button', { name: 'Go' }).click();
      const headers = await (await asked).allHeaders();
      expect(headers['sec-fetch-site']).toBe(trap.from);
      expect((headers.cookie ?? '').includes(`${s.rt}=${token}`)).toBe(trap.from === 'same-site');
      await answered;

      expect((await jar(context))[s.rt]).toBe(token);
      expect((await answered).status()).toBe(403);
      // Only the same-site request carried a token to send on.
      if (trap.from === 'same-site') {
        const told = await (await request.get(`${STUB}/__stub/logouts`)).json();
        expect(told[s.api]).not.toContain(token);
      }
    });
  }

  // A browser too old for `Sec-Fetch-Site`: Playwright's own client sends none,
  // and the server reads the real `Host` it was asked on.
  test(`${s.name}: without Sec-Fetch-Site, Origin decides`, async ({ request, baseURL }) => {
    const ask = async (origin: string) =>
      (await request.post(s.bff, { headers: { origin } })).status();
    expect(await ask(baseURL!)).toBe(200);
    expect(await ask('https://evil.example')).toBe(403);
    expect(await ask(STUB)).toBe(403); // our host, another port
  });

  test(`${s.name}: a session the server refuses leaves no cookie behind`, async ({
    page,
    context,
    request,
  }) => {
    await signInAndLeave(context, s);
    const token = await nameTheToken(context, s);
    await request.post(`${STUB}/__stub/refresh`, { data: { token, status: 401 } });
    await context.clearCookies({ name: s.at }); // fifteen minutes later

    await page.goto(s.home);

    await expect(page).toHaveURL(s.login);
    expect(await jar(context)).not.toHaveProperty(s.rt);
  });

  test(`${s.name}: a refresh the API is too busy for keeps the session`, async ({
    page,
    context,
    request,
  }) => {
    await signInAndLeave(context, s);
    const token = await nameTheToken(context, s);
    await request.post(`${STUB}/__stub/refresh`, { data: { token, status: 429 } });
    await context.clearCookies({ name: s.at });
    const asked: string[] = [];
    page.on('request', (r) => asked.push(new URL(r.url()).pathname));

    await page.goto(s.home);
    const retry = page.getByRole('button', { name: 'Réessayer' }).first();
    await expect(retry).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`${s.home}$`));
    expect((await jar(context))[s.rt]).toBe(token);
    // Each further read would ask the busy API for the session again.
    expect(asked).not.toContain(s.second);

    await request.post(`${STUB}/__stub/refresh`, { data: { token, status: 200 } });
    await retry.click();
    // Not « the button went »: the skeleton takes its place at once, before the
    // renewal answered.
    await expect(page.getByText(s.loaded).first()).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`${s.home}$`));
    expect((await jar(context))[s.at]).toBeTruthy();
    expect(asked).toContain(s.second);
  });
}
