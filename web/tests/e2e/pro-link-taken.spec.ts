import { expect, test, type Page } from '@playwright/test';

/// B16.4c (docs/design/auth-store-twins.md §5.6, §8.5; decision 284) on the
/// built site: when the server refuses a Google or Apple sign-in with `409
/// social_link_taken`, /pro/connexion says « relié à un autre compte Google /
/// identifiant Apple », and the line is WHOLLY in view on a 320 × 568 phone at
/// doubled text — the layout the component test (jsdom, no layout) cannot see
/// — with no « Créer mon compte » link anywhere on the page.
///
/// The providers' SDKs are stood in for at the network: Apple's one script
/// (`lib/auth/apple.ts`) and Google's GSI client (`GoogleSignInButton`'s
/// `GSI_SRC`), each answering with a credential; the BFF's two routes answer
/// the refusal, as B16.4a's backend does.

const google =
  'Votre compte MyWeli Pro est relié à un autre compte Google. ' +
  'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
const apple =
  'Votre compte MyWeli Pro est relié à un autre identifiant Apple. ' +
  'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';

/// The two ways a phone doubles text (type-overflow.spec.ts's DOUBLED_TEXT).
const DOUBLED = [
  {
    name: 'Android-style doubled text',
    use: { isMobile: true, hasTouch: true, deviceScaleFactor: 2 },
    css: 'html { -webkit-text-size-adjust: 200% !important; text-size-adjust: 200% !important; }',
  },
  { name: 'the browser font at 200 %', use: {}, css: 'html { font-size: 32px; }' },
] as const;

const APPLE_STUB = `window.AppleID = { auth: {
  init() {},
  signIn: async () => ({ authorization: { id_token: 'e2e-apple', code: 'e2e-code' } }),
} };`;

const GSI_STUB = `window.google = { accounts: { id: {
  initialize(config) { window.__gsiCallback = config.callback; },
  renderButton(el) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = 'Google (stub)';
    b.onclick = () => window.__gsiCallback({ credential: 'e2e-google' });
    el.appendChild(b);
  },
  prompt() {},
  disableAutoSelect() {},
} } };`;

async function refuse(page: Page) {
  await page.route('**/appleid.cdn-apple.com/**', (route) =>
    route.fulfill({ contentType: 'application/javascript', body: APPLE_STUB }),
  );
  await page.route('**://accounts.google.com/gsi/client**', (route) =>
    route.fulfill({ contentType: 'application/javascript', body: GSI_STUB }),
  );
  for (const path of ['**/api/pro/auth/apple', '**/api/pro/auth/google']) {
    await page.route(path, (route) =>
      route.fulfill({
        status: 409,
        contentType: 'application/json',
        body: JSON.stringify({ error: 'social_link_taken' }),
      }),
    );
  }
}

/// The alert's box inside what the person sees (the visual viewport: with
/// Android-style doubled text the LAYOUT viewport grows past the screen).
async function wholyInView(page: Page, text: string) {
  return page.locator('p[role="alert"]').filter({ hasText: text }).evaluate((el) => {
    const r = el.getBoundingClientRect();
    const vv = window.visualViewport!;
    return {
      top: r.top,
      bottom: r.bottom,
      viewTop: vv.offsetTop,
      viewBottom: vv.offsetTop + vv.height,
    };
  });
}

for (const mode of DOUBLED) {
  test.describe(`/pro/connexion at 320 × 568, ${mode.name}`, () => {
    test.use({ viewport: { width: 320, height: 568 }, ...mode.use });

    test('Apple refused as linked elsewhere: the line, wholly in view, no sign-up link', async ({
      page,
    }) => {
      await refuse(page);
      await page.goto('/pro/connexion');
      await page.addStyleTag({ content: mode.css });
      await page.getByRole('button', { name: 'Continuer avec Apple' }).click();

      // The form's alert — Next's route announcer is a `role="alert"` too.
      await expect(page.locator('p[role="alert"]')).toHaveText(apple);
      const box = await wholyInView(page, apple);
      expect(box.top, `the top in view (${JSON.stringify(box)})`).toBeGreaterThanOrEqual(
        box.viewTop - 0.5,
      );
      expect(box.bottom, `the bottom in view (${JSON.stringify(box)})`).toBeLessThanOrEqual(
        box.viewBottom + 0.5,
      );
      await expect(page.getByRole('link', { name: 'Créer mon compte' })).toHaveCount(0);
      await expect(page.getByText('Connexion Apple impossible.')).toHaveCount(0);
    });

    test('Google refused as linked elsewhere: the line, wholly in view, no sign-up link', async ({
      page,
    }) => {
      await refuse(page);
      await page.goto('/pro/connexion');
      await page.addStyleTag({ content: mode.css });
      // The facade loads the client; the client's own button then signs in.
      await page.getByRole('button', { name: 'Continuer avec Google' }).click();
      await page.getByRole('button', { name: 'Google (stub)' }).click();

      // The form's alert — Next's route announcer is a `role="alert"` too.
      await expect(page.locator('p[role="alert"]')).toHaveText(google);
      const box = await wholyInView(page, google);
      expect(box.top, `the top in view (${JSON.stringify(box)})`).toBeGreaterThanOrEqual(
        box.viewTop - 0.5,
      );
      expect(box.bottom, `the bottom in view (${JSON.stringify(box)})`).toBeLessThanOrEqual(
        box.viewBottom + 0.5,
      );
      await expect(page.getByRole('link', { name: 'Créer mon compte' })).toHaveCount(0);
    });
  });
}
