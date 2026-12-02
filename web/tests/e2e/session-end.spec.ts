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

  test(`${s.name}: a page of the same site but another origin cannot sign anyone out`, async ({
    page,
    context,
    request,
  }) => {
    await s.signIn(page);
    const token = await nameTheToken(context, s);
    // Another PORT of the same host is another origin of the same SITE: what a
    // page on another myweli.com host is to us. `SameSite=Lax` lets its POST
    // carry the cookies — read here, or the 403 could be for the wrong reason.
    const site = new URL(page.url()).origin;
    await page.goto(`${STUB}/__stub/piege?action=${encodeURIComponent(site + s.bff)}`);
    const asked = page.waitForRequest(`${site}${s.bff}`);
    const answered = page.waitForResponse(`${site}${s.bff}`);
    await page.getByRole('button', { name: 'Go' }).click();
    const headers = await (await asked).allHeaders();
    expect(headers['sec-fetch-site']).toBe('same-site');
    expect(headers.cookie).toContain(`${s.rt}=${token}`);
    expect((await answered).status()).toBe(403);

    expect((await jar(context))[s.rt]).toBe(token);
    const told = await (await request.get(`${STUB}/__stub/logouts`)).json();
    expect(told[s.api]).not.toContain(token);
  });

  test(`${s.name}: a session the server refuses leaves no cookie behind`, async ({
    page,
    context,
    request,
  }) => {
    await s.signIn(page);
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
    await s.signIn(page);
    const token = await nameTheToken(context, s);
    await request.post(`${STUB}/__stub/refresh`, { data: { token, status: 429 } });
    await context.clearCookies({ name: s.at });

    await page.goto(s.home);
    const retry = page.getByRole('button', { name: 'Réessayer' }).first();
    await expect(retry).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`${s.home}$`));
    expect((await jar(context))[s.rt]).toBe(token);

    await request.post(`${STUB}/__stub/refresh`, { data: { token, status: 200 } });
    await retry.click();
    await expect(retry).toBeHidden();
    await expect(page).toHaveURL(new RegExp(`${s.home}$`));
    expect((await jar(context))[s.at]).toBeTruthy();
  });
}
