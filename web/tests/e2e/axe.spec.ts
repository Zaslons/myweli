import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';

import { submitOtpLogin } from './_auth';
import { hermetic } from './_message';
import { keepSharedGallery } from './_gallery';
import { asUnaskedBrowser } from './_push';
import { stubDayKey } from './stub-clock.mjs';

/// B5 — §14's "the whole of §4–§8, on real pages" gate (WEB-SYSTEM §15 row 15).
///
/// axe-core over 15 real routes (public + consumer + pro, stub-seeded), plus
/// two STATEFUL scans — an open Modal and a visible Toast — because a dialog
/// that only exists after a click never appears in a route-level crawl.
///
/// Proof-red (branch base 479e092, MEASURED — scratchpad/axe-base.json):
/// **11 violations · 13 nodes · 5 rules · 8 of 12 routes red.**
/// - `region` (moderate) on 7 routes — the home hero (h1 + search, 5 nodes)
///   sat OUTSIDE <main>, and the AppInstallBanner was landmark-less chrome on
///   every consumer page. Nothing in the register knew either.
/// - `heading-order` on /recherche — the registered row-14 skip.
/// - `nested-interactive` (serious) on /recherche — maplibre stamps
///   role="button" on its marker wrapper AROUND our named pin button. NEW.
/// - `aria-prohibited-attr` (serious) on /beaute-divine — MapEmbed's
///   aria-label on a role-less div. NEW.
/// - `empty-table-header` on /pro/equipe — the actions column. NEW.
/// The row-21 radiogroup never fired at base because the stars live on
/// /mon-compte/[id] — which the first matrix DIDN'T visit. It does now
/// (13th route, the stub's appt2), so the fix is pinned, not assumed.
///
/// No rule exclusions. If one ever becomes unavoidable (third-party
/// internals), it gets a ds-ignore-style prose reason HERE, per finding —
/// fix first, exclude last.

/// A 1×1 transparent GIF — the smallest thing that actually DECODES.
///
/// Fulfilled rather than aborted: a fulfilled image stays "loaded", so layout,
/// paint and `naturalWidth` are unchanged and no `net::ERR_FAILED` reaches the
/// console. Aborting would change what axe sees on the pages that carry photos.
const PIXEL = Buffer.from(
  'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
  'base64',
);

test.beforeEach(async ({ page }) => {
  // Hermetic like every other map spec: live basemap traffic both stalls
  // networkidle on CI and makes the scanned DOM depend on CDN reachability.
  await page.route('**/basemaps.cartocdn.com/**', (r) => r.abort());

  /// **The server-side half, and it is the one that is easy to miss.**
  /// `next.config.mjs` allow-lists `cdn.stub` in `remotePatterns`, so every
  /// `next/image` with a stub photo emits a SAME-ORIGIN
  /// `/_next/image?url=https%3A%2F%2Fcdn.stub%2F…` and the **Next process**
  /// then calls `fetch('https://cdn.stub/…')` — with no `AbortSignal` and no
  /// timeout (`next/dist/server/image-optimizer.js:722`). The browser never
  /// requests `cdn.stub`, so a `page.route` on that host cannot intercept it,
  /// and the DNS failure burns wall-clock inside the server on libuv's
  /// 4-thread pool. Intercepting here means the request never reaches Next.
  await page.route('**/_next/image**', (r) =>
    r.fulfill({ status: 200, contentType: 'image/gif', body: PIXEL }),
  );

  /// The browser-side half — the raw `<img>` tags `next/image` never touches
  /// (`components/provider/ReviewList.tsx:62`, seeded in `stub-api.mjs`). These
  /// DO go direct, so this route is both necessary and sufficient for them.
  await page.route('**/cdn.stub/**', (r) =>
    r.fulfill({ status: 200, contentType: 'image/gif', body: PIXEL }),
  );
});

/// Waits for the route to have rendered **its own page**, then scans.
///
/// **`networkidle` used to stand here, and it was wrong twice.**
///
/// 1. *It flakes.* `page.waitForLoadState('networkidle')` cannot settle while
///    the server is resolving an unreachable host, which is what
///    `/_next/image` did above. It took a 30s test budget with it, and the
///    stack blamed whichever route happened to be in flight.
///    `type-overflow.spec.ts:369-372` had already written this down — *"`next/
///    image` keeps the network busy past the 30s timeout"* — and solved it with
///    a per-route anchor. This file kept `networkidle` in three places anyway.
/// 2. *It hid a vacuity hole.* Waiting on the network says nothing about
///    **which** DOM arrived. Every one of these 19 routes was scanned with no
///    anchor at all, so a 404 — or an `ErrorState` — would have been scanned
///    instead, found no violations, and passed. B8 caught exactly that in the
///    overflow gate: a slug rename had left a route measuring the 404 page for
///    months, and the 404 page does not overflow either.
///
/// So the anchor is the fix for both: it is the render signal *and* the vacuity
/// guard, which is the shape `type-overflow.spec.ts` settled on.
///
/// [ready] is a **second stage** and is not decoration. Three of these routes
/// paint their `<h1>` from the first fetch and their content from a second one,
/// and `networkidle` was implicitly waiting for both. An anchor-only wait would
/// therefore *regress* coverage and race a DOM mutation under axe.
async function scan(
  page: import('@playwright/test').Page,
  where: string,
  anchor: string | RegExp,
  ready?: (p: import('@playwright/test').Page) => import('@playwright/test').Locator,
) {
  await expect(
    // `.first()`: /recherche carries a responsive heading twin (a visible h1
    // plus an `sr-only lg:hidden` one). One is enough to prove the DOM is right.
    page.getByRole('heading', { name: anchor }).first(),
    `${where} did not render its own page (wrong DOM — vacuous scan)`,
  ).toBeVisible();
  if (ready) await expect(ready(page)).toBeVisible();

  /// **`ErrorState` renders the page's own `<h1>`** (`ErrorState.tsx:32`), so
  /// the anchor above passes on a failed load. Its `role="alert"` is the only
  /// thing that distinguishes them.
  ///
  /// The `.filter(Boolean)` is load-bearing: Next ships an empty
  /// `<div id="__next-route-announcer__" role="alert">` on every page, and
  /// keying on the role alone reddens every route (B11 measured this).
  expect(
    (await page.getByRole('alert').allTextContents())
      .map((t) => t.trim())
      .filter(Boolean),
    `${where} rendered an error state — the axe scan below would be vacuous`,
  ).toEqual([]);

  await expectNoViolations(page, where);
}

async function expectNoViolations(
  page: import('@playwright/test').Page,
  where: string,
) {
  const results = await new AxeBuilder({ page }).analyze();
  const readable = results.violations.map((v) => ({
    rule: v.id,
    impact: v.impact,
    targets: v.nodes.slice(0, 5).map((n) => n.target.join(' ')),
  }));
  expect(readable, `${where}: axe violations`).toEqual([]);
}


/// Every anchor here is lifted from a spec that already proves it green —
/// `type-overflow.spec.ts`'s route tables and `landing.spec.ts:12` — rather
/// than invented for this file. The legal four come from `lib/legal.ts`'s `h1`
/// field, which is the single source those pages render from.
const PUBLIC_ROUTES: [url: string, anchor: string | RegExp][] = [
  ['/', /Réservez beauté/],
  ['/recherche?commune=Cocody', /Salons à Cocody/],
  // A **regex**, not the exact string: `pro.spec.ts` renames the shared stub
  // salon to « Beauté Divine Web » from another worker, and Playwright's
  // string `name:` is an exact match. `roles.spec.ts` already tolerates this
  // the same way.
  ['/beaute-divine', /Beauté Divine/],
  ['/beaute-divine/reserver', /Réserver chez/],
  ['/connexion', /Connexion|Se connecter|e-mail/i],
  ['/pro/connexion', 'Espace Pro'],
  // web-pro-access.md: the salons' page, and the Pro sign-up with its new
  // header and consent line.
  ['/professionnels', /logiciel de réservation des salons/],
  ['/page-qui-nexiste-pas', 'Page introuvable'],
  ['/pro/inscription', /Créer|compte/i],
  // The review's finds: an AREA taxonomy landing (its h1→h3 skip survived
  // the first matrix) — landing.spec's own stub route.
  ['/coiffure/abidjan/cocody', 'Coiffure à Cocody'],
  // L1 — the four legal documents. They also carry the site's FIRST <footer>,
  // so these runs are the first time axe sees that landmark at all.
  ['/politique-confidentialite', 'Politique de confidentialité'],
  ['/cgu', 'Conditions générales d’utilisation'],
  ['/mentions-legales', 'Mentions légales'],
  ['/suppression-compte', 'Supprimer votre compte'],
  // B0.19: the Pro deletion page Play links for salon accounts — the legal
  // shell with the Pro header, a CTA and three printed addresses.
  ['/pro/suppression-compte', 'Supprimer votre compte MyWeli Pro'],
];

// The route list above runs at the default desktop width, where the home page's
// directory is the open form. This is the phone's: the band, and a `<details>`
// (with its heading inside a `<summary>`) open.
test('the home page at phone width, a commune open, is axe-clean', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto('/');
  await page.locator('details', { hasText: 'Cocody' }).locator('summary').click();
  await scan(page, '/ at 375', /Réservez beauté/);
});

test('/professionnels and the 404 at phone width are axe-clean', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto('/professionnels');
  await scan(page, '/professionnels at 375', /logiciel de réservation des salons/);
  await page.goto('/page-qui-nexiste-pas');
  await scan(page, 'the 404 at 375', 'Page introuvable');
});

// docs/design/web-swiss-cards.md §8, §12. Every form a card can take: a photo, a failed
// one, a logo, the letter, an unnamed salon, the rating with its count. There is no tag
// filter above, so this is where `image-redundant-alt` gets its answer about a photo
// whose alt is the name beside it. If it fires, the alt becomes "" and §12's line changes.
test('/recherche with every kind of card is axe-clean', async ({ page }) => {
  await page.goto('/recherche?q=vitrine');
  await scan(page, '/recherche?q=vitrine', /Recherche : vitrine/);
});

// docs/design/consumer-search.md §3.3 (A4w): « Afficher plus de salons » under the rows,
// then its failure and « Réessayer » in its place.
test('/recherche with « Afficher plus », and with its failure, is axe-clean', async ({ page }) => {
  await page.goto('/recherche?q=nombreux');
  await expect(page.getByRole('button', { name: 'Afficher plus de salons' })).toBeVisible();
  await scan(page, '/recherche?q=nombreux', /Recherche : nombreux/);
  // The failure IS the state under test, so not `scan`, which refuses a page with an alert:
  // the rows are still there (the anchor), and the alert is the next page's only.
  await page.goto('/recherche?q=suite-echoue');
  await page.getByRole('button', { name: 'Afficher plus de salons' }).click();
  await expect(page.getByRole('button', { name: 'Réessayer' })).toBeVisible();
  await expect(page.getByRole('heading', { name: /Recherche : suite-echoue/ }).first()).toBeVisible();
  expect(
    (await page.getByRole('alert').allTextContents()).map((t) => t.trim()).filter(Boolean),
  ).toEqual(['Impossible d’afficher la suite.']);
  await expectNoViolations(page, '/recherche?q=suite-echoue (failed page)');
});

test('public routes are axe-clean', async ({ page }) => {
  for (const [url, anchor] of PUBLIC_ROUTES) {
    await page.goto(url);
    await scan(page, url, anchor);
  }
});

test('consumer account routes are axe-clean', async ({ page }) => {
  await page.goto('/connexion');
  await submitOtpLogin(page, 'client@example.com');
  await page.waitForURL(/mon-compte|\/$/);
  for (const [url, anchor, ready] of [
    // `/mon-compte`'s heading lands before the bookings do — the filter group
    // is `type-overflow.spec.ts`'s own second stage for this exact route.
    ['/mon-compte', 'Mon compte',
      (p: import('@playwright/test').Page) =>
        p.getByRole('group', { name: 'Filtrer mes rendez-vous' })],
    ['/mon-compte/notifications', 'Notifications'],
    // The booking detail page titles itself with the SALON, not the booking —
    // « Beauté Divine », level 1. Guessed wrong first; the failure's own
    // accessibility-tree dump is what corrected it.
    ['/mon-compte/appt2', /Beauté Divine/],
    // A2w: the detail's sections — the deposit form (appt9) and a stopped
    // salon with its place but no cover (appt5).
    ['/mon-compte/appt9', /Beauté Divine/],
    ['/mon-compte/appt5', /Salon Arrêté/],
  ] as [string, string | RegExp, ((p: import('@playwright/test').Page) => import('@playwright/test').Locator)?][]) {
    await page.goto(url);
    await scan(page, url, anchor, ready);
  }
});

// A1w (docs/design/web-account-bookings-truth.md §8): « Passés » is a tab, not a
// URL, so the route above never drew it — the summary's <dl>, the month h3s, the
// ink chips and the « Réserver à nouveau » links with their hidden salon name.
test('« Passés », signed in, is axe-clean (A1w)', async ({ page }) => {
  await page.goto('/connexion');
  await submitOtpLogin(page, 'client@example.com');
  await page.waitForURL(/mon-compte|\/$/);
  await page.goto('/mon-compte');
  await page.getByRole('button', { name: 'Passés', exact: true }).click();
  // Drawn, or the scan is about the wrong tab.
  await expect(page.getByRole('heading', { level: 3 }).first()).toBeVisible();
  await expect(page.getByText('Non confirmé').first()).toBeVisible();
  await scan(page, '/mon-compte « Passés »', 'Mon compte');
});

// The account's route above waits for the bookings, not the favourites, which load
// with them and now carry a photo, a heading and, for a stopped salon, no link.
test('the favourites, signed in, are axe-clean, a stopped salon among them', async ({ page }) => {
  await page.goto('/connexion');
  await submitOtpLogin(page, 'client@example.com');
  await page.waitForURL(/mon-compte|\/$/);
  await page.goto('/mon-compte');
  await expect(page.getByRole('heading', { level: 3, name: 'Salon Arrêté' })).toBeVisible();
  await scan(page, '/mon-compte favourites', 'Mon compte');
});

test('pro routes are axe-clean', async ({ page }) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  for (const [url, anchor] of [
    ['/pro', /Aujourd’hui/],
    ['/pro/rendez-vous', 'Rendez-vous'],
    // The salon's notification center (web-pro-notifications.md §6).
    ['/pro/notifications', 'Notifications'],
    ['/pro/equipe', 'Équipe'],
    ['/pro/clients', 'Clients'],
    // « Revenus » (docs/design/pro-revenue-analytics.md §12.3, R4): the
    // figures, the chart's one slider, the tables; a detail; the ledger.
    ['/pro/revenus', 'Revenus'],
    ['/pro/revenus/collaborateurs/a1', 'Awa'],
    ['/pro/revenus/rendez-vous', 'Rendez-vous'],
    // A booking's page, with its client's number (client-phone-for-salon.md).
    ['/pro/rendez-vous/pappt1', 'Détails du rendez-vous'],
    // The client CARD (docs/design/amounts-that-fit.md §8.5) — the page behind
    // every row of the list above, never scanned until now. Its `<h1>` is the
    // client's NAME, which only the loaded card renders: the error state
    // titles itself « Fiche client » and « Client introuvable. » has no
    // heading, so this anchor cannot pass on either. `sc1` is the stub's Koffi.
    ['/pro/clients/sc1', /Koffi/],
    // **Not the h1.** `/pro/apercu` renders three different `<main>`s — loading,
    // error and loaded (`SalonPreviewClient.tsx:46,:54,:69`) — and `pro.spec.ts`
    // renames the shared stub salon from another worker, so its heading is not
    // name-stable. The preview banner is an `<aside aria-label>` that exists
    // **only** in the loaded state, which is exactly the signal wanted.
    ['/pro/apercu', null],
  ] as [string, (string | RegExp) | null][]) {
    await page.goto(url);
    if (anchor === null) {
      await expect(
        page.getByRole('complementary', { name: 'Aperçu du salon' }),
        `${url} did not render its own page (wrong DOM — vacuous scan)`,
      ).toBeVisible();
      await expectNoViolations(page, url);
    } else {
      await scan(page, url, anchor);
    }
  }
});

test('an OPEN dialog is axe-clean (the stateful scan a crawl never sees)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/clients');
  await page.getByRole('button', { name: 'Ajouter un client' }).click();
  await expect(page.getByRole('dialog')).toBeVisible();
  await expectNoViolations(page, '/pro/clients + add-client Modal');
});

test('« Alertes par e-mail » is axe-clean (salon-email-alerts)', async ({ page }) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/notifications');
  // The section loads after the heading: scanned only once it is drawn.
  await expect(page.getByRole('switch', { name: 'Alertes par e-mail' })).toBeVisible();
  await expectNoViolations(page, '/pro/notifications + « Alertes par e-mail »');
});

test('the browser notifications band and row are axe-clean (web-pro-browser-push)', async ({
  page,
}) => {
  await asUnaskedBrowser(page);
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await expect(page.getByRole('heading', { name: 'Activer les notifications' })).toBeVisible();
  await expectNoViolations(page, '/pro + the notifications band');
  await page.goto('/pro/notifications');
  await expect(page.getByRole('switch', { name: 'Notifications du navigateur' })).toBeVisible();
  await expectNoViolations(page, '/pro/notifications + « Notifications du navigateur »');
});

test('/pro/acompte — the slider, the example, the delay choices — is axe-clean (web-pro-deposit-app-rules)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/acompte');
  await expect(page.getByRole('radiogroup', { name: 'Politique d’annulation' })).toBeVisible();
  await expectNoViolations(page, '/pro/acompte');
});

/// docs/design/web-pro-journal-panel-deposit.md — the « Journée » panel
/// exists only after a click on a block, so /pro/rendez-vous in the route
/// matrix above has never scanned it. pj2 is the stub's pending request with a
/// deposit and a screenshot: the fullest panel there is (mini-card, the
/// acompte line, the guidance, the thumbnail button, the link, the actions).
/// Then the screenshot enlarged — a Modal INSIDE a non-modal dialog.
test('the OPEN journal panel with its deposit screenshot is axe-clean', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: /Aminata/ }).click();
  const panel = page.getByRole('dialog', { name: 'Détails du rendez-vous' });
  // The vacuity guard: the screenshot LOADED (not the failure sentence, not
  // the skeleton) — otherwise this scans a panel without the thing it is for.
  const thumb = panel.getByRole('button', {
    name: 'Agrandir le justificatif d’acompte',
  });
  await expect(thumb).toBeVisible();
  await expectNoViolations(page, '/pro/rendez-vous + journal panel (acompte)');

  await thumb.click();
  await expect(
    page.getByRole('dialog', { name: 'Justificatif d’acompte' }),
  ).toBeVisible();
  await expectNoViolations(page, '/pro/rendez-vous + enlarged deposit screenshot');
});

test('the « Semaine » tab is axe-clean (web-pro-week-view)', async ({ page }) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/rendez-vous?vue=semaine');
  await expect(page.getByRole('table', { name: /^Semaine du / })).toBeVisible();
  await expect(page.getByRole('button', { name: /— Sans artiste, Lun \d+ à 15:30$/ })).toBeVisible();
  await expectNoViolations(page, '/pro/rendez-vous?vue=semaine');
});

test('the OPEN « Jours bloqués » dialog is axe-clean — calendar and confirmation', async ({
  page,
}) => {
  // web-pro-availability-ranges.md §6: forty-odd toggle buttons, a live
  // summary, and a second step inside the same dialog.
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/disponibilites');
  await page.getByRole('button', { name: 'Gérer les dates bloquées' }).click();
  const dialog = page.getByRole('dialog', { name: 'Jours bloqués' });
  await expect(dialog).toBeVisible();
  await expectNoViolations(page, '/pro/disponibilites + Jours bloqués (calendar)');
  // A day that is always selectable: the last cell of the month shown — or,
  // on the month's last day, today itself.
  await dialog.locator('button[aria-pressed]:not([disabled])').last().click();
  await dialog.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(dialog.getByText(/Bloquer cette date \?/)).toBeVisible();
  await expectNoViolations(page, '/pro/disponibilites + Jours bloqués (confirmation)');
});

test('Médias — the delete question, then the undo toast — axe-clean (web-pro-medias-like-app)', async ({
  page,
}) => {
  // The screens only: the saves are answered here, never by the shared stub.
  await keepSharedGallery(page);
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/medias');
  await page.getByRole('button', { name: 'Supprimer' }).last().click();
  const dialog = page.getByRole('dialog', { name: 'Supprimer cette photo ?' });
  await expect(dialog).toBeVisible();
  await expectNoViolations(page, '/pro/medias + delete question');
  await dialog.getByRole('button', { name: 'Supprimer la photo' }).click();
  const undo = page.getByRole('status').getByRole('button', { name: 'Annuler' });
  await expect(undo).toBeVisible();
  await expectNoViolations(page, '/pro/medias + undo toast');
  await undo.click();
});

/// Decision 100: the favourite's message moves out of a floating control's way, and the move is
/// written on the live region's own style, so the region and what it announces do not change
/// (web-swiss-salon.md §2.3). The scan above reads a toast that is never measured; this one reads
/// the message moved aside, under the one salon of `?q=tresses`, where « Carte » rests level with
/// its home.
test('a MOVED toast is axe-clean, and still in its live region (decision 100)', async ({ page }) => {
  await hermetic(page);
  await page.setViewportSize({ width: 390, height: 844 });
  await page.route('**/api/me/favorites**', (r) =>
    r.request().method() === 'GET'
      ? r.fulfill({ status: 200, contentType: 'application/json', body: '{"favorites":[]}' })
      : r.fulfill({ status: 204 }),
  );
  await page.goto('/recherche?q=tresses');
  const heart = page.getByRole('button', { name: 'Ajouter Beauté Divine aux favoris' });
  await expect(heart).toBeEnabled();
  await heart.click();
  const region = page.getByRole('status').filter({ hasText: 'Ajouté aux favoris' });
  await expect(region).toBeVisible();
  await expect(region).toHaveAttribute('aria-live', 'polite');
  const offCentre = async () => {
    const b = (await region.locator('div').first().boundingBox())!;
    return Math.abs(b.x + b.width / 2 - 195);
  };
  await expect.poll(offCentre, { message: 'the message did not move, so this proves nothing' }).toBeGreaterThan(1);
  await expectNoViolations(page, '/recherche + moved toast');
  // The scan is only proof if the moved message survived it.
  await expect(region).toBeVisible();
  expect(await offCentre(), 'the message went back before the scan ended').toBeGreaterThan(1);
});

test('a VISIBLE toast is axe-clean', async ({ page }) => {
  await page.goto('/pro/connexion');
  await submitOtpLogin(page, 'salon@example.com');
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await page.goto('/pro/rendez-vous');
  // The SUCCESS toast (« Rendez-vous créé ») — the review moved in-dialog
  // errors INSIDE the aria-modal subtree, so the toast path is a completed
  // creation (deterministic against the stub; pro.spec's own recipe).
  await page.getByRole('button', { name: '+ Nouveau rendez-vous' }).click();
  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await dialog.getByRole('checkbox').first().check();
  await dialog.getByLabel('Rechercher ou nommer le client').fill('Cliente Axe');
  await dialog.getByRole('checkbox', { name: 'Client sans numéro' }).check();
  // The stub's clock, never a date: the dialog refuses a past instant, and
  // without the success toast this scan has nothing to look at.
  await dialog.getByLabel('Date du rendez-vous').fill(stubDayKey(new Date(), 30));
  await dialog.getByLabel('Heure du rendez-vous').fill('09:00');
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  const toast = page.getByRole('status').filter({ hasText: /./ });
  await expect(toast).toBeVisible();
  await expectNoViolations(page, '/pro/rendez-vous + toast');
  // The scan is only proof if the toast SURVIVED it (success auto-dismisses
  // at 3 s — an expired pill would make this scan silently vacuous).
  await expect(toast).toBeVisible();
});
