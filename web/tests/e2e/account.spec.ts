import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';

/// The words of a deposit proof refused for good, from the table the server,
/// the app and the website's unit tests read too.
const DEPOSIT_REFUSALS = (
  JSON.parse(
    readFileSync(
      join(__dirname, '..', '..', '..', 'docs', 'design', 'fixtures', 'deposit-refusals.json'),
      'utf8',
    ),
  ) as { rows: { code: string; closes: boolean; text: string | null }[] }
).rows;

test('unauthenticated /mon-compte redirects to /connexion', async ({ page }) => {
  await page.goto('/mon-compte');
  await expect(page).toHaveURL(/\/connexion/);
  await expect(
    page.getByRole('heading', { name: 'Se connecter' }),
  ).toBeVisible();
});

test('login → see booking → open detail → cancel', async ({ page }) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  // Resend with cooldown (module 11) — counting down, disabled.
  await expect(page.getByText(/Renvoyer le code \(\d+s\)/)).toBeVisible();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();

  await expect(page).toHaveURL(/\/mon-compte/);
  await expect(
    page.getByRole('heading', { name: 'Mon compte' }),
  ).toBeVisible();

  // The enriched booking card → detail.
  await page.getByText('Beauté Divine').first().click();
  await expect(page).toHaveURL(/\/mon-compte\/appt1/);

  // Parity 1.6: contact the salon from the booking.
  await expect(page.getByRole('link', { name: 'Appeler' })).toHaveAttribute(
    'href',
    'tel:+2250700000000',
  );
  await expect(page.getByRole('link', { name: 'WhatsApp' })).toHaveAttribute(
    'href',
    'https://wa.me/2250700000000',
  );

  // P3 — the detail now mirrors the app: calendar, notes, spécialiste.
  await expect(
    page.getByRole('link', { name: 'Ajouter au calendrier (Google)' }),
  ).toHaveAttribute('href', /calendar\.google\.com/);
  await expect(page.getByRole('button', { name: 'Fichier .ics' })).toBeVisible();
  await expect(page.getByText('Cheveux fragiles')).toBeVisible();
  await expect(page.getByText('Spécialiste')).toBeVisible();
  await expect(page.locator('dd').getByText('Awa', { exact: true })).toBeVisible();

  // « Reporter » (parity 1.1): pick tomorrow's 14:00 then confirm.
  await page.getByRole('button', { name: 'Reporter', exact: true }).click();
  await page.getByRole('button', { name: '14:00' }).click();
  await page.getByRole('button', { name: 'Confirmer le report' }).click();
  await expect(page.getByText('Rendez-vous reporté ✓')).toBeVisible();

  await page.getByRole('button', { name: 'Annuler le rendez-vous' }).click();
  await page.getByRole('button', { name: /Confirmer l.annulation/ }).click();

  await expect(page.getByText('Annulé')).toBeVisible();
});

test('M8.3: rebook + review on a completed booking; favoris on /mon-compte', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  // Favoris section (seeded: p1 live, p4 suspended).
  await expect(page.getByRole('heading', { name: 'Favoris' })).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Retirer des favoris' }).first(),
  ).toBeVisible();

  // Decision C: a favourite whose salon STOPPED is marked, not dropped. The
  // stub 404s `p4` on the public route — hydrating client-side would have made
  // this row vanish, and with one favourite left the page would have said
  // « Aucun favori » to someone who had two.
  await expect(page.getByText('Salon Arrêté').first()).toBeVisible();
  await expect(
    page.getByText('Ce salon ne prend plus de rendez-vous sur MyWeli.').first(),
  ).toBeVisible();
  // …and its « Retirer des favoris » stays: the one action that still helps.
  await expect(
    page.getByRole('button', { name: 'Retirer des favoris' }),
  ).toHaveCount(2);

  // Completed booking (appt2): rebook + review.
  await page.goto('/mon-compte/appt2');
  await expect(page.getByText('Terminé')).toBeVisible();
  // K2: the rebook link carries the services prefill for the hub.
  await expect(
    page.getByRole('link', { name: 'Réserver à nouveau' }),
  ).toHaveAttribute('href', '/beaute-divine/reserver?services=s1&artist=a1');

  // Leave a review — with a photo (parity 2.13).
  await page.getByRole('radio', { name: '5 étoiles' }).click();
  await page
    .locator('input[type=file]')
    .setInputFiles({
      name: 'photo.jpg',
      mimeType: 'image/jpeg',
      buffer: Buffer.from('fake-jpeg-bytes'),
    });
  await expect(page.getByAltText('Pièce jointe 1')).toBeVisible();
  await page.getByRole('button', { name: 'Envoyer l’avis' }).click();
  await expect(page.getByText(/Merci pour votre avis/)).toBeVisible();

  // Signed-in « Signaler » on the public page (parity 2.14).
  await page.goto('/beaute-divine');
  await page.getByRole('button', { name: 'Signaler', exact: true }).click();
  await page.getByLabel('Raison du signalement').fill('Contenu déplacé');
  await page.getByRole('button', { name: 'Signaler', exact: true }).click();
  await expect(
    page.getByText('Merci. Notre équipe va examiner cet avis.'),
  ).toBeVisible();
});

test('M8.3: provider favorite toggle → /connexion when signed out', async ({
  page,
}) => {
  await page.goto('/beaute-divine');
  await page.getByRole('button', { name: 'Ajouter aux favoris' }).click();
  await expect(page).toHaveURL(/\/connexion/);
});

test('Confidentialité : export des données + suppression type-SUPPRIMER (11.1/11.2)', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  // Name edit (11.3).
  await page.getByRole('button', { name: 'Modifier le nom' }).click();
  await page.getByLabel('Nom').fill('Awa K.');
  await page.getByRole('button', { name: 'OK', exact: true }).click();
  await expect(page.getByText('Awa K.')).toBeVisible();

  // Export page (11.2): counts + download/copy actions.
  await page.getByRole('link', { name: 'Exporter mes données' }).click();
  await expect(page).toHaveURL(/\/mon-compte\/donnees/);
  await expect(
    page.getByRole('heading', { name: 'Mes données' }),
  ).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Télécharger (JSON)' }),
  ).toBeVisible();
  await page.getByRole('link', { name: '← Mon compte' }).click();

  // Deletion (11.1): gated on typing SUPPRIMER, then home + signed out.
  await page.getByRole('button', { name: 'Supprimer mon compte' }).click();
  const confirm = page.getByRole('button', { name: 'Supprimer définitivement' });
  await expect(confirm).toBeDisabled();
  await page.getByLabel('Confirmation de suppression').fill('SUPPRIMER');
  await confirm.click();
  await expect(page).toHaveURL(/\/$/);
});

test('notifications: center + Tout lire + préférence (parity 5.1/5.2)', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  // Entry point from the account page.
  await page.getByRole('link', { name: 'Notifications' }).click();
  await expect(page).toHaveURL(/\/mon-compte\/notifications/);

  // The unread item shows; « Tout lire » clears the unread state.
  await expect(page.getByText('Rendez-vous confirmé')).toBeVisible();
  await expect(page.getByText('Bienvenue sur MyWeli')).toBeVisible();
  await page.getByRole('button', { name: 'Tout lire' }).click();
  await expect(page.getByRole('button', { name: 'Tout lire' })).toBeHidden();

  // Préférences: toggle marketing off (optimistic, stub-persisted).
  const marketing = page.getByRole('switch', { name: 'Offres & promotions' });
  await expect(marketing).toHaveAttribute('aria-checked', 'true');
  await marketing.click();
  await expect(marketing).toHaveAttribute('aria-checked', 'false');
});

test('P3 extras: proof view, salon visits card, search hearts, support', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  // 15.2 — the support entry.
  //
  // It used to assert a `wa.me` href, which only ever passed because
  // playwright.config.ts sets a dummy NEXT_PUBLIC_MYWELI_WHATSAPP. No real
  // build sets that variable, so in production the row did not render at all —
  // the e2e was green on a configuration no user has ever had.
  await expect(
    page.getByRole('link', { name: 'Aide & Support' }),
  ).toHaveAttribute('href', '/support');

  // 1.3 — « Voir ma capture » on the pending booking with an attached proof.
  await page.goto('/mon-compte/appt3');
  await expect(
    page.getByRole('link', { name: 'Voir ma capture' }),
  ).toHaveAttribute(
    'href',
    '/api/appointments/appt3/deposit-screenshot?redirect=1',
  );

  // 2.7/2.8 — the personal section on the salon page.
  await page.goto('/beaute-divine');
  await expect(page.getByText('Vos rendez-vous ici')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Voir tout' })).toHaveAttribute(
    'href',
    '/mon-compte',
  );
  await expect(
    page.getByRole('link', { name: 'Donner votre avis' }),
  ).toHaveAttribute('href', '/mon-compte/appt2');

  // 2.15 — hearts on the /recherche cards (signed-in toggle).
  await page.route('**/basemaps.cartocdn.com/**', (r) => r.abort());
  await page.goto('/recherche?q=tresses');
  const heart = page.getByRole('button', {
    name: /Ajouter Beauté Divine aux favoris|Retirer Beauté Divine des favoris/,
  });
  await expect(heart).toBeVisible();
  // Two waits, both load-bearing, neither a timeout bump.
  //
  // FIRST: the heart is disabled until `/api/me/favorites` has answered.
  // Before that the card cannot know whether you are signed in — and clicking
  // during the window used to navigate a signed-in visitor to /connexion,
  // because `favIds === null` meant both "loading" and "anonymous". Waiting for
  // enabled is waiting for the component to know.
  await expect(heart).toBeEnabled();
  const before = await heart.getAttribute('aria-pressed');
  // SECOND: the toggle is NOT optimistic — `RechercheClient` only calls
  // `setFavIds` after the write resolves, which is the honest choice (it never
  // shows a state the server has not accepted). So the assertion has to wait
  // for the write, not for a re-render that has not been scheduled yet. Under
  // CI load that round-trip outran the default timeout, which is the whole of
  // the flake.
  const written = page.waitForResponse(
    (r) =>
      /\/api\/me\/favorites\//.test(r.url()) &&
      ['POST', 'DELETE'].includes(r.request().method()),
  );
  await heart.click();
  await written;
  await expect(heart).toHaveAttribute(
    'aria-pressed',
    before === 'true' ? 'false' : 'true',
  );
});

test('a signed-in visitor clicking a heart before favourites load is NOT sent to login', async ({
  page,
}) => {
  // The bug behind the flake, forced instead of raced.
  //
  // `favIds === null` meant BOTH "still asking" and "anonymous", and
  // `toggleFavorite` read it as the second — so clicking a heart during the
  // window between page load and `/api/me/favorites` answering navigated a
  // SIGNED-IN visitor to /connexion. Locally that window is a few milliseconds;
  // on a slow connection it is not, and in CI it was long enough to make
  // `P3 extras` fail.
  //
  // Holding the GET open makes the window arbitrarily wide, so this fails
  // deterministically without the fix rather than once in twenty runs.
  // Signed in the same way every other test in this file does.
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  await page.route('**/basemaps.cartocdn.com/**', (r) => r.abort());

  let release = () => {};
  const held = new Promise<void>((r) => {
    release = r;
  });
  await page.route('**/api/me/favorites', async (route) => {
    if (route.request().method() === 'GET') await held;
    await route.continue();
  });

  await page.goto('/recherche?q=tresses');
  const heart = page.getByRole('button', {
    name: /Ajouter Beauté Divine aux favoris|Retirer Beauté Divine des favoris/,
  });
  await expect(heart).toBeVisible();

  // While the answer is unknown the control must not look ready.
  await expect(heart, 'the heart is live while it cannot know who you are').toBeDisabled();

  // `RechercheClient.toggleFavorite` also returns early while `!favLoaded`.
  // NOT asserted here, deliberately: the browser dispatches no click on a
  // disabled button — not even `click({ force: true })` — so that guard is
  // unreachable through the DOM while `disabled` is in place, and a test for it
  // would pass no matter what the guard did. Removing `disabled` turns this
  // test red; removing the guard alone does not, and pretending otherwise
  // would be exactly the vacuous check this suite keeps deleting. The guard
  // stays as an invariant of the function for non-DOM callers.

  release();
  await expect(heart).toBeEnabled();

  const before = await heart.getAttribute('aria-pressed');
  const written = page.waitForResponse(
    (r) =>
      /\/api\/me\/favorites\//.test(r.url()) &&
      ['POST', 'DELETE'].includes(r.request().method()),
  );
  await heart.click();
  await written;

  await expect(page, 'a signed-in visitor was sent to the login page').not.toHaveURL(
    /\/connexion/,
  );
  await expect(heart).toHaveAttribute(
    'aria-pressed',
    before === 'true' ? 'false' : 'true',
  );
});

/// A1w (docs/design/web-account-bookings-truth.md §2.1–§2.6): « Mes rendez-vous »
/// follows the app's rule. The stub's consumer list holds, besides the
/// TOMORROW bookings, appt6 (pending, yesterday), appt7 (noShow) and appt8
/// (completed), both 35 days back; appt2 is completed and dated tomorrow.
///
/// **Month headings are never asserted by their words**: they depend on the
/// day the suite runs. Only their count, level and order are read.
test('A1w: the three tabs follow the client rule; « Passés » as in the app', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  // §2.6: the page's headings, in order — h1 in the shell, then the bookings'
  // h2 before « Favoris » and « Confidentialité ». Page-level, since the h1
  // lives outside the client component.
  const bookingsHeading = page.getByRole('heading', { level: 2, name: 'Mes rendez-vous' });
  await expect(bookingsHeading).toBeVisible();
  const tabs = page.getByRole('group', { name: 'Filtrer mes rendez-vous' });
  const section = page.locator('section').filter({ has: bookingsHeading });

  // « À venir »: no past booking waits here any more.
  await expect(section.getByRole('listitem').first()).toBeVisible();
  for (const id of ['appt6', 'appt7', 'appt8', 'appt2']) {
    await expect(section.locator(`a[href="/mon-compte/${id}"]`)).toHaveCount(0);
  }
  await expect(section.getByText('Non confirmé')).toHaveCount(0);

  // « Passés »: the summary, the months, the chips, the rebook.
  await tabs.getByRole('button', { name: 'Passés', exact: true }).click();
  const terms = section.getByRole('term');
  await expect(terms).toHaveText(['visites', 'dépensés']);
  // appt2 + appt8: two « Terminé », 30 000 — not the four past bookings.
  await expect(section.getByRole('definition')).toHaveText(['2', /^30\s000 FCFA$/]);
  const months = section.getByRole('heading', { level: 3 });
  expect(await months.count()).toBeGreaterThanOrEqual(2);
  // Newest first: appt2 (tomorrow), appt6 (yesterday), appt7 (35 days back,
  // 10:00), appt8 (35 days back, 09:00).
  const hrefs = await section
    .getByRole('listitem')
    .locator('a[href^="/mon-compte/"]')
    .evaluateAll((as) => as.map((a) => a.getAttribute('href')));
  expect(hrefs).toEqual([
    '/mon-compte/appt2',
    '/mon-compte/appt6',
    '/mon-compte/appt7',
    '/mon-compte/appt8',
  ]);
  const item = (id: string) =>
    section.getByRole('listitem').filter({ has: page.locator(`a[href="/mon-compte/${id}"]`) });
  await expect(item('appt6').getByText('Non confirmé')).toBeVisible();
  await expect(item('appt7').getByText('Absent')).toBeVisible();
  await expect(item('appt8').getByText('Terminé')).toBeVisible();
  const rebook = section.getByRole('link', { name: 'Réserver à nouveau chez Beauté Divine' });
  await expect(rebook).toHaveCount(4);
  await expect(item('appt6').getByRole('link', { name: /^Réserver à nouveau/ })).toHaveAttribute(
    'href',
    '/beaute-divine/reserver?services=s1&artist=a1',
  );

  // « Annulés »: the absence is not here (decision 165).
  await tabs.getByRole('button', { name: 'Annulés', exact: true }).click();
  await expect(section.locator('a[href="/mon-compte/appt7"]')).toHaveCount(0);
  await expect(section.getByText('Absent')).toHaveCount(0);

  // The whole page's heading order (§2.6), read on « Passés ».
  await tabs.getByRole('button', { name: 'Passés', exact: true }).click();
  await expect(months.first()).toBeVisible();
  const order = await page
    .locator('h1, h2, h3')
    .evaluateAll((hs) => hs.map((h) => `${h.tagName}:${h.textContent?.trim()}`));
  const levels = order.map((o) => o.slice(0, 2));
  expect(order[0]).toBe('H1:Mon compte');
  expect(order[1]).toBe('H2:Mes rendez-vous');
  // Every month is an h3 under « Mes rendez-vous », before « Favoris ».
  const favoris = order.indexOf('H2:Favoris');
  expect(favoris).toBeGreaterThan(2);
  expect(levels.slice(2, 2 + (await months.count()))).toEqual(
    Array(await months.count()).fill('H3'),
  );
  expect(order).toContain('H2:Confidentialité');
  // No level is ever skipped going down.
  for (let i = 1; i < levels.length; i++) {
    expect(Number(levels[i][1]) - Number(levels[i - 1][1]), order.join(' | ')).toBeLessThanOrEqual(1);
  }

  // The rebook leads to the salon's booking page with the prefill (K2).
  await item('appt6').getByRole('link', { name: /^Réserver à nouveau/ }).click();
  await expect(page).toHaveURL(/\/beaute-divine\/reserver\?services=s1&artist=a1$/);
});

/// A1w §2.7: the detail reads the client rule too.
test('A1w: a past booking nobody confirmed reads « Non confirmé » on its detail', async ({
  page,
}) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  await page.goto('/mon-compte/appt6');
  await expect(page.getByRole('heading', { level: 1, name: 'Beauté Divine' })).toBeVisible();
  await expect(page.getByText('Non confirmé')).toBeVisible();
  await expect(page.getByText('En attente')).toHaveCount(0);
  // Decision 183: past, at a live salon → « Réserver à nouveau ».
  await expect(page.getByRole('link', { name: 'Réserver à nouveau' })).toHaveAttribute(
    'href',
    '/beaute-divine/reserver?services=s1&artist=a1',
  );
  // Past: no « Reporter ».
  await expect(page.getByRole('button', { name: 'Reporter', exact: true })).toHaveCount(0);
});

/// A2w (docs/design/appointment-detail-complete.md §2.2–§2.8): the website's
/// detail, section by section, as the app's. appt1 is confirmed at p1
/// (TOMORROW), appt9 is pending with a deposit still to send, appt3 pending
/// with a proof, appt5 at a salon that stopped.
test('A2w: the detail, section by section', async ({ page }) => {
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  await page.goto('/mon-compte/appt1');
  await expect(page.getByRole('heading', { level: 1, name: 'Beauté Divine' })).toBeVisible();
  // h1 then one h2 per section, in the app's order (Notes: the stub's note).
  const headings = await page
    .locator('main h1, main h2')
    .evaluateAll((hs) => hs.map((h) => `${h.tagName}:${h.textContent?.trim()}`));
  expect(headings).toEqual([
    'H1:Beauté Divine',
    'H2:Le rendez-vous',
    'H2:Prestations',
    'H2:Le salon',
    'H2:Paiement',
    'H2:Notes',
  ]);
  const salon = page.locator('section').filter({
    has: page.getByRole('heading', { level: 2, name: 'Le salon' }),
  });
  await expect(salon.getByRole('link', { name: 'Itinéraire' })).toHaveAttribute(
    'href',
    'https://www.google.com/maps/dir/?api=1&destination=5.35,-3.99',
  );
  await expect(salon.getByRole('link', { name: 'Voir le salon' })).toHaveAttribute(
    'href',
    '/beaute-divine',
  );
  // The cover, decorative, in the salon cover's 3:2 frame.
  await expect(page.locator('main img').first()).toHaveAttribute('alt', '');

  // A deposit still to send: the proof form, and « Reporter » steps back.
  await page.goto('/mon-compte/appt9');
  const pay = page.locator('section').filter({
    has: page.getByRole('heading', { level: 2, name: 'Paiement' }),
  });
  await expect(pay.getByText('Acompte à envoyer')).toBeVisible();
  await expect(pay.getByRole('button', { name: 'Envoyer la preuve' })).toBeVisible();
  await expect(pay.getByText('Solde à régler au salon')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Reporter', exact: true })).not.toHaveClass(
    /bg-primary/,
  );

  // A proof sent, not yet confirmed: no form, « Voir ma capture ».
  await page.goto('/mon-compte/appt3');
  await expect(page.getByText('Acompte — en attente de confirmation')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Voir ma capture' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Envoyer la preuve' })).toHaveCount(0);

  // A stopped salon: no cover (the server sends none, and the page withholds
  // one too), no page to open; the way there stays.
  await page.goto('/mon-compte/appt5');
  await expect(page.getByRole('heading', { level: 1, name: 'Salon Arrêté' })).toBeVisible();
  await expect(page.locator('main img')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Voir le salon' })).toHaveCount(0);
});

/// B12.15 (docs/design/deposit-proof-late-or-not-due.md §3.3): a proof the
/// server refuses for good, in a real browser and through the site's own
/// server — the unit tests fake the network at the page, so nothing else
/// shows that the refusal's status and code reach the page as the API sent
/// them. appt11 and appt12 are appt9's twins (stub-api.mjs): pending, a
/// deposit to send, TOMORROW by any clock, served unchanged after the refusal.
for (const [id, code, onTheTime] of [
  ['appt11', 'appointment_passed', true],
  ['appt12', 'invalid_state', false],
] as const) {
  test(`B12.15: a proof refused for good (${code}) — the sentence takes the form’s place and stays`, async ({
    page,
  }) => {
    const row = DEPOSIT_REFUSALS.find((r) => r.code === code);
    expect(row?.closes, 'the shared table names this code as one that closes').toBe(true);

    await page.goto('/connexion');
    await page.locator('input[type=email]').fill('awa@example.com');
    await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
    await page.locator('input[type=text]').fill('123456');
    await page.getByRole('button', { name: 'Se connecter' }).click();
    await expect(page).toHaveURL(/\/mon-compte/);

    await page.goto(`/mon-compte/${id}`);
    const pay = page.locator('section').filter({
      has: page.getByRole('heading', { level: 2, name: 'Paiement' }),
    });
    const send = page.getByRole('button', { name: 'Envoyer la preuve' });
    const move = page.getByRole('button', { name: 'Reporter', exact: true });
    // The control: before the refusal the page offers the payment, the form
    // and the move.
    const wave = page.getByRole('link', { name: /Payer avec Wave/ });
    await expect(pay.getByText('Acompte à envoyer')).toBeVisible();
    await expect(wave).toBeVisible();
    await expect(send).toBeVisible();
    await expect(move).toBeVisible();

    const refused = page.waitForResponse(
      (r) => r.url().endsWith(`/api/appointments/${id}/deposit`) && r.request().method() === 'POST',
    );
    // Armed now, the page's first read being over: the next one is the read
    // behind the refusal.
    const readAgain = page.waitForResponse(
      (r) => r.url().endsWith(`/api/appointments/${id}`) && r.request().method() === 'GET',
    );
    await page.setInputFiles('input[type=file]', {
      name: 'preuve.jpg',
      mimeType: 'image/jpeg',
      buffer: Buffer.from('fake-image-bytes'),
    });
    await send.click();
    // The site's own server passes the API's answer on as it came.
    const answer = await refused;
    expect(answer.status()).toBe(409);
    expect(await answer.json()).toEqual({ error: code });
    // The page reads the booking again behind the refusal.
    expect((await readAgain).status()).toBe(200);

    // The sentence where the form stood, with the focus on it…
    const sentence = pay.getByText(row!.text!, { exact: true });
    await expect(sentence).toBeVisible();
    await expect(sentence.locator('xpath=..')).toBeFocused();
    // …and nothing left to pay or send with.
    await expect(send).toHaveCount(0);
    await expect(page.locator('input[type=file]')).toHaveCount(0);
    await expect(wave).toHaveCount(0);
    await expect(page.getByText(/Vérifiez l’image/)).toHaveCount(0);
    // The page stands under it, rebuilt by that read.
    await expect(page.getByRole('heading', { level: 1, name: 'Beauté Divine' })).toBeVisible();

    if (onTheTime) {
      // The server's word on the time: the whole page follows it, though the
      // booking is tomorrow by this browser's clock.
      await expect(pay.getByText('Acompte à envoyer')).toHaveCount(0);
      await expect(pay.getByText('Aucun justificatif envoyé')).toBeVisible();
      await expect(move).toHaveCount(0);
    } else {
      // Not a word on the time: a booking ahead keeps its move.
      await expect(move).toBeVisible();
    }

    // The closed state, as a screen reader and a low-vision reader meet it.
    const { violations } = await new AxeBuilder({ page }).analyze();
    expect(violations.map((v) => `${v.id}: ${v.nodes.length}`)).toEqual([]);

    // On a narrow phone at twice the text size, the sentence wraps: its box
    // stays inside the screen, and the page does not scroll sideways.
    await page.setViewportSize({ width: 320, height: 640 });
    await page.evaluate(() => {
      document.documentElement.style.fontSize = '200%';
    });
    await expect(sentence).toBeVisible();
    const box = await sentence.boundingBox();
    expect(box, 'the sentence has no box').not.toBeNull();
    expect(box!.x, 'the sentence starts off the screen').toBeGreaterThanOrEqual(0);
    expect(box!.x + box!.width, 'the sentence runs off the screen').toBeLessThanOrEqual(320);
    const spill = await page.evaluate(() => {
      const d = document.documentElement;
      return d.scrollWidth - d.clientWidth;
    });
    expect(spill, 'the page scrolls sideways').toBeLessThanOrEqual(0);
  });
}

test('a booking at a salon that stopped keeps working, and says why', async ({
  page,
}) => {
  // The case the whole slice exists for. `p4` is suspended and the stub 404s
  // it on the PUBLIC route — exactly what Decision C will do — so everything
  // asserted here is served by the authenticated read that owns the
  // relationship.
  await page.goto('/connexion');
  await page.locator('input[type=email]').fill('awa@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/mon-compte/);

  await page.goto('/mon-compte/appt5');

  // The salon's identity survives the public route closing.
  await expect(
    page.getByRole('heading', { name: 'Salon Arrêté' }),
  ).toBeVisible();
  await expect(
    page.getByText('Ce salon ne prend plus de rendez-vous sur MyWeli.'),
  ).toBeVisible();

  // Withheld: the move the server would refuse, and the link that would 404.
  await expect(page.getByRole('button', { name: 'Reporter' })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Voir le salon' })).toHaveCount(
    0,
  );

  // Kept: cancelling (never trap a client in a booking) and the contact
  // details (this is when they need the salon most). Both used to VANISH here,
  // with the app blaming the phone number for a salon-state problem.
  await expect(
    page.getByRole('button', { name: 'Annuler le rendez-vous' }),
  ).toBeVisible();
  await expect(page.getByRole('link', { name: 'Appeler' })).toHaveAttribute(
    'href',
    'tel:+2250700000000',
  );
});
