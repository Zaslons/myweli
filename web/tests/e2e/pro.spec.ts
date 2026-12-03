import { readFile } from 'node:fs/promises';

import { type Page, devices, expect, test } from '@playwright/test';

import { signInPro } from './_auth';
import { asGrantedBrowser, asUnaskedBrowser } from './_push';
import { PIXEL, serveStubImages } from './_pixel';
// A booking's day comes from the stub's clock, never a date in the file: the
// dialog refuses a past instant against the browser's clock (`isFutureIso`), so
// a fixed date fails these tests once it has passed. 2026-12-01 was one.
import { stubDayKey } from './stub-clock.mjs';


test('unauthenticated /pro redirects to /pro/connexion', async ({ page }) => {
  await page.goto('/pro');
  await expect(page).toHaveURL(/\/pro\/connexion/);
  await expect(
    page.getByRole('heading', { name: 'Espace Pro' }),
  ).toBeVisible();
});

test('provider login → Aujourd’hui shows today’s bookings', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();

  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await expect(
    page.getByRole('heading', { name: /Aujourd/ }),
  ).toBeVisible();
  // The enriched today booking row (service name mapped from the salon).
  await expect(page.getByText('Tresses')).toBeVisible();
});

test('Rendez-vous mirrors the app: Calendrier + Liste show today’s booking', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Rendez-vous' }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous/);
  await expect(
    page.getByRole('heading', { name: 'Rendez-vous' }),
  ).toBeVisible();

  // Journée is the default now → switch to Calendrier for this legacy check.
  await page.getByRole('button', { name: 'Calendrier' }).click();
  await expect(page.getByText('Tresses').first()).toBeVisible();

  // Liste → Aujourd'hui sub-tab also shows it.
  await page.getByRole('button', { name: 'Liste' }).click();
  await expect(page.getByText('Tresses').first()).toBeVisible();
});

test('pro detail: open a pending booking → Accepter → Confirmé', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  // Resend with cooldown (module 11), pro side.
  await expect(page.getByText(/Renvoyer le code \(\d+s\)/)).toBeVisible();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Rendez-vous' }).click();
  // The Journée grid opens a panel; the detail PAGE is reached from Liste.
  await page.getByRole('button', { name: 'Liste' }).click();
  await page.getByText('Koffi').first().click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\/pappt1/);
  await expect(
    page.getByRole('heading', { name: 'Détails du rendez-vous' }),
  ).toBeVisible();
  await expect(page.getByText('En attente')).toBeVisible();

  // The number its client gave, through the real BFF (decision 297 —
  // docs/design/client-phone-for-salon.md): it is on this answer alone, so the
  // page read the one booking and not the list.
  await expect(page.getByText('+225 07 00 00 01 01', { exact: true })).toBeVisible();
  await expect(page.getByText('Donné par le client, non vérifié')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Appeler' })).toHaveAttribute('href', 'tel:+2250700000101');

  await page.getByRole('button', { name: 'Accepter' }).click();
  await expect(page.getByText('Confirmé')).toBeVisible();
  await expect(page.getByText('+225 07 00 00 01 01', { exact: true })).toBeVisible();

  // « Reprogrammer » (parity 1.9): cross-day date + time. 10:00 is the
  // stub's taken slot → 409 copy; 11:00 succeeds and closes the editor.
  await page.getByRole('button', { name: 'Reprogrammer' }).click();
  const tomorrow = new Date(Date.now() + 86400000).toISOString().slice(0, 10);
  await page.getByLabel('Nouvelle date').fill(tomorrow);
  await page.getByLabel('Nouvelle heure').fill('10:00');
  await page.getByRole('button', { name: 'Confirmer', exact: true }).click();
  await expect(
    page.getByText('Créneau indisponible. Choisissez un autre horaire.'),
  ).toBeVisible();
  await page.getByLabel('Nouvelle heure').fill('11:00');
  await page.getByRole('button', { name: 'Confirmer', exact: true }).click();
  await expect(page.getByText('Nouvelle date et heure')).toBeHidden();

  // Parity 1.10: arrival from the detail page (same-day confirmed).
  await page.getByRole('button', { name: 'Client arrivé' }).click();
  await expect(page.getByText(/Arrivé à \d{2}:\d{2}/)).toBeVisible();
});

test('catalogue: list services + add one', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Catalogue' }).click();
  await expect(page).toHaveURL(/\/pro\/catalogue/);
  await expect(page.getByText('Tresses').first()).toBeVisible();

  await page.getByRole('button', { name: 'Ajouter un service' }).click();
  // Audit 3.1: the capability block (empty selection = toute l'équipe).
  await expect(page.getByText('Qui peut réaliser ce service ?')).toBeVisible();
  await expect(page.getByRole('checkbox', { name: /Awa/ })).toBeVisible();
  // Audit 3.2: the per-hair-length duration editor.
  await page
    .getByRole('checkbox', { name: 'Durée selon la longueur de cheveux' })
    .click();
  await page.getByLabel('Court (min)').fill('60');
  await page.getByLabel('Nom du service').fill('Coupe homme');
  await page.getByLabel('Prix — à partir de (FCFA)').fill('5000');
  await page.getByLabel('Durée (minutes)').fill('30');
  await page.getByRole('button', { name: 'Enregistrer' }).click();

  await expect(page.getByText('Coupe homme')).toBeVisible();
});

test('catalogue Employés: list fiches + add one', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Catalogue' }).click();
  // Team access R5a: the artists tab is now « Employés » (« Équipe » is the
  // separate members page).
  await page.getByRole('button', { name: 'Employés' }).click();
  await expect(page.getByText('Awa').first()).toBeVisible();

  await page.getByRole('button', { name: 'Ajouter un employé' }).click();
  await page.getByLabel('Nom').fill('Koffi');
  await page.getByLabel('Spécialisation (optionnel)').fill('Barbier');
  // Audit 3.5: the avatar upload (gallery pipeline). A picture that really
  // decodes — the photo is prepared in the browser before it is sent, and
  // fake bytes are now refused as unreadable (web-pro-upload-resize.md).
  await page.locator('input[aria-label="Photo de l’employé"]').setInputFiles({
    name: 'avatar.gif',
    mimeType: 'image/gif',
    buffer: PIXEL,
  });
  await expect(
    page.getByRole('button', { name: 'Changer la photo' }),
  ).toBeVisible();
  await page.getByRole('button', { name: 'Enregistrer' }).click();

  await expect(page.getByText('Koffi')).toBeVisible();
});

test('disponibilités: edit hours + save', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Disponibilités' }).click();
  await expect(page).toHaveURL(/\/pro\/disponibilites/);
  await expect(
    page.getByRole('heading', { name: 'Disponibilités' }),
  ).toBeVisible();

  // Monday is seeded open 09:00–18:00; change the end time then save.
  await page.getByLabel('Lundi fin').fill('17:00');

  // Audit 3.8: add a Monday lunch pause, saved in the same PUT.
  await expect(page.getByRole('heading', { name: 'Pauses' })).toBeVisible();
  await page
    .getByRole('checkbox', { name: 'Pause' })
    .first()
    .check();

  await page.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(page.getByText('Disponibilités enregistrées.')).toBeVisible();
});

test('abonnement shows trial status + revenue on the home', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  // G3: revenue card on the home (stub monthRevenue = 45 000) — « prévus »:
  // confirmed + completed (provider-dashboard-stats.md §12).
  await expect(page.getByText('Revenus prévus ce mois')).toBeVisible();

  // Abonnement view — the R5a offer picker (default = live trial).
  await page.getByRole('link', { name: 'Abonnement' }).click();
  await expect(page).toHaveURL(/\/pro\/abonnement/);
  await expect(
    page.getByRole('heading', { name: 'Mon abonnement' }),
  ).toBeVisible();
  await expect(page.getByText(/Essai gratuit/)).toBeVisible();
  // The three offer cards; the current tier is marked « Offre actuelle ».
  await expect(page.getByRole('heading', { name: 'Business' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Réseau' })).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Offre actuelle' }),
  ).toBeVisible();
});

test('profil: edit + save; acompte: enable + save', async ({ page }) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Profil', exact: true }).click();
  await expect(page).toHaveURL(/\/pro\/profil/);
  await page.getByLabel('Nom du salon').fill('Beauté Divine Web');
  // Multi-pays MP3: the commune is a locality PICKER (writes areaId; the
  // server derives commune/ville/fuseau/devise — T57).
  await expect(page.getByLabel('Ville')).toHaveValue('abidjan');
  await expect(page.getByLabel('Commune')).toHaveValue('cocody');
  await page.getByLabel('Commune').selectOption('marcory');
  await page.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(page.getByText('Profil enregistré.')).toBeVisible();

  // Into Acompte via the section link.
  await page.getByRole('link', { name: 'Acompte' }).click();
  await expect(page).toHaveURL(/\/pro\/acompte/);
  await page.getByText('Exiger un acompte').click();
  await page.getByRole('slider', { name: 'Pourcentage de l’acompte' }).fill('30');
  await page.getByRole('radio', { name: '48 h' }).check();
  await page.getByLabel('Opérateur Mobile Money').selectOption('wave');
  await page.getByLabel('Numéro Mobile Money').fill('+2250700000000');
  await page.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(page.getByText('Acompte enregistré.')).toBeVisible();
});

/// docs/design/acompte-off-parity.md D1 — the PUT replaces the whole policy
/// (the stub stores its body wholesale, as the server does). Deposits off
/// sent `null` / `0`: coming back to deposits found « — Choisir — » and 0,
/// and a client still owing a deposit lost the operator to pay with.
test('acompte: off, saved, reloaded, back on — the operator and the percentage are still there', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/acompte');
  const toggle = page.getByLabel('Exiger un acompte');
  const percent = page.getByRole('slider', { name: 'Pourcentage de l’acompte' });
  const operator = page.getByLabel('Opérateur Mobile Money');
  const save = page.getByRole('button', { name: 'Enregistrer' });
  const saved = page.getByText('Acompte enregistré.');

  // The stub keeps its state across tests: set the switch, never flip it.
  await toggle.check();
  await percent.fill('45');
  await operator.selectOption('orangeMoney');
  await page.getByLabel('Numéro Mobile Money').fill('+2250700000000');
  await save.click();
  await expect(saved).toBeVisible();

  await toggle.uncheck();
  await save.click();
  await expect(saved).toBeVisible();

  await page.reload();
  await expect(toggle).not.toBeChecked();
  await toggle.check();
  await expect(percent).toHaveValue('45');
  await expect(operator).toHaveValue('orangeMoney');
});

test('médias: manage photos (remove + save) + upload a new one', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.goto('/pro/medias');
  await expect(
    page.getByRole('heading', { name: 'Médias' }),
  ).toBeVisible();
  // Seeded with 3 photos → 3 images.
  await expect(page.locator('main img')).toHaveCount(3);

  // Upload a new one (stubbed sign + R2 PUT). A picture that really decodes:
  // it is prepared in the browser first (web-pro-upload-resize.md).
  await page
    .locator('input[type=file]')
    .first()
    .setInputFiles({
      name: 'photo.gif',
      mimeType: 'image/gif',
      buffer: PIXEL,
    });
  await expect(page.locator('main img')).toHaveCount(4);

  // A SECOND add in the same visit (upload-resave-stale-pending.md): the save
  // moves each new photo out of `pending/` and the page must keep the moved
  // address. Keeping its own re-sent a pending address whose object the API
  // had deleted — refused in production for every add after the first.
  // …and TWO in one pick (gallery-multi-select.md): one after another, each
  // saved as it lands, one summary.
  await page
    .locator('input[type=file]')
    .first()
    .setInputFiles([
      { name: 'photo2.gif', mimeType: 'image/gif', buffer: PIXEL },
      { name: 'photo3.gif', mimeType: 'image/gif', buffer: PIXEL },
    ]);
  await expect(page.locator('main img')).toHaveCount(6);
  await expect(page.getByRole('status').filter({ hasText: '2 photos ajoutées.' })).toBeVisible();
  const srcs = await page.locator('main img').evaluateAll((imgs) =>
    imgs.map((i) => i.getAttribute('src') ?? ''),
  );
  expect(srcs.filter((s) => s.includes('/pending/'))).toEqual([]);

  // Saved at once, as in the app (web-pro-medias-like-app.md): a reload
  // still has them.
  await page.reload();
  await expect(page.locator('main img')).toHaveCount(6);

  // Deleting asks, then can be taken back.
  await page.getByRole('button', { name: 'Supprimer' }).last().click();
  const dialog = page.getByRole('dialog', { name: 'Supprimer cette photo ?' });
  await dialog.getByRole('button', { name: 'Supprimer la photo' }).click();
  await expect(page.locator('main img')).toHaveCount(5);
  await page.getByRole('status').getByRole('button', { name: 'Annuler' }).click();
  await expect(page.locator('main img')).toHaveCount(6);
});

test('clients: list → search → card → note → tags (module clients C1b)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Clients' }).click();
  await expect(page).toHaveURL(/\/pro\/clients/);
  await expect(page.getByRole('heading', { name: 'Clients' })).toBeVisible();

  // Seeded base: Koffi (VIP, 2 no-shows, linked) + Aminata.
  await expect(page.getByText('Koffi')).toBeVisible();
  await expect(page.getByText('Aminata')).toBeVisible();
  await expect(page.getByText('2 absences').first()).toBeVisible();

  // Server-side search narrows the list.
  await page.getByLabel('Rechercher un client').fill('amin');
  await expect(page.getByText('Koffi')).toHaveCount(0);
  await expect(page.getByText('Aminata')).toBeVisible();
  await page.getByLabel('Rechercher un client').fill('');

  // The card: stats + note round-trip.
  await page.getByText('Koffi').click();
  await expect(page).toHaveURL(/\/pro\/clients\/sc1/);
  await expect(page.getByText('Visites', { exact: true })).toBeVisible();
  await expect(page.getByText('Dépensé')).toBeVisible();
  await expect(
    page.getByText('Visible uniquement par votre équipe.'),
  ).toBeVisible();
  await page.getByLabel('Ajouter une note').fill('Allergique à l’ammoniaque');
  await page.getByRole('button', { name: 'Ajouter', exact: true }).click();
  await expect(page.getByText('Allergique à l’ammoniaque')).toBeVisible();

  // Audit 4.1: mint a custom tag (the app's free-text field).
  await page.getByRole('button', { name: 'Modifier les tags' }).click();
  await page.getByLabel('Nouveau tag').fill('Mèches');
  await page.getByRole('button', { name: 'Ajouter le tag' }).click();
  await expect(page.getByText('Mèches')).toBeVisible();
});

test('clients: add-client modal — duplicate phone opens the existing card', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.goto('/pro/clients');
  await page.getByRole('button', { name: '+ Ajouter un client' }).click();
  const dialog = page.getByRole('dialog', { name: 'Ajouter un client' });
  await dialog.getByLabel('Nom').fill('Koffi Bis');
  // Exact: the shared PhoneField's country picker is labelled « Numéro de
  // téléphone pays », which a substring match on « Téléphone » also finds.
  await dialog
    .getByLabel('Téléphone', { exact: true })
    .fill('+2250700000001'); // Koffi's number
  await dialog.getByRole('button', { name: 'Ajouter' }).click();
  // Dedupe: straight to the existing card.
  await expect(page).toHaveURL(/\/pro\/clients\/sc1/);
});

test('rendez-vous detail shows the no-show badge + card link (C1b)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Rendez-vous' }).click();
  await page.getByRole('button', { name: 'Liste' }).click();
  await page.getByText('Koffi').first().click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\/pappt1/);
  await expect(page.getByText('2 absences')).toBeVisible();
  await page.getByRole('link', { name: 'Voir la fiche' }).click();
  await expect(page).toHaveURL(/\/pro\/clients\/sc1/);
});

test('journal grid: Journée is the default view; blocks + panel + arrive', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Rendez-vous' }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous/);

  // « Journée » is the default tab → the grid renders the artist column + block.
  await expect(page.getByText('Awa').first()).toBeVisible();
  await expect(page.getByText('Koffi').first()).toBeVisible();

  // Click a block → the side panel with the client mini-card + no-show badge.
  await page.getByRole('button', { name: /Koffi/ }).first().click();
  await expect(
    page.getByRole('heading', { name: 'Détails du rendez-vous' }),
  ).toBeVisible();
  await expect(page.getByText('2 absences').first()).toBeVisible();
  await expect(page.getByText('Voir la fiche')).toBeVisible();

  // pappt1 is pending in the stub → Accepter, then Client arrivé appears.
  //
  // Hold the journal refetch open first. `onChanged` closes the panel and
  // fires `loadJournal()` **without awaiting it**, so the grid keeps serving
  // the pre-action appointment for the length of that request. This test lost
  // exactly that race on main (run 30596760578) and timed out on « Client
  // arrivé »: the panel used to snapshot the appointment on open, so a block
  // reopened inside the window offered « Accepter » on an already-confirmed
  // appointment **for as long as it stayed open**, not just until the refetch
  // landed. Widening the window deliberately makes the repair the thing under
  // test on every run rather than once in a hundred — verified to fail against
  // the snapshot it replaced.
  await page.route('**/api/pro/journal**', async (route) => {
    await new Promise((r) => setTimeout(r, 1500));
    await route.continue();
  });
  await page.getByRole('button', { name: 'Accepter' }).click();
  // Reopen while the day is STILL in flight — this block is the stale one.
  await page.getByRole('button', { name: /Koffi/ }).first().click();
  // The refetch lands under the open panel and repaints it.
  await page
    .getByRole('button', { name: 'Client arrivé' })
    .click({ timeout: 10_000 });
  // No throw = the arrive round-trip succeeded (grid refetched).
  await expect(page.getByText('Awa').first()).toBeVisible();
});

test('journal panel: the deposit, its screenshot, « Voir le rendez-vous » (web-pro-journal-panel-deposit)', async ({
  page,
}) => {
  // The P1 of the 2026-10-19 audit: the panel offered « Accepter » on a
  // deposit-required request without the amount or the screenshot. pj2 is the
  // stub's pending request with a 5 000 FCFA deposit and a screenshot.
  await serveStubImages(page);
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: /Aminata/ }).click();

  const panel = page.getByRole('dialog', { name: 'Détails du rendez-vous' });
  await expect(panel.getByText('Acompte annoncé')).toBeVisible();
  await expect(
    panel.getByText(
      'Confirmez le rendez-vous une fois l’acompte reçu sur votre compte Mobile Money.',
    ),
  ).toBeVisible();
  // Accepting is right there, under the screenshot that decides it.
  await expect(panel.getByRole('button', { name: 'Accepter' })).toBeVisible();

  // Loaded by itself, through the BFF's signed URL — and actually DECODED
  // (an <img> that failed would have become « Capture indisponible »).
  const thumb = panel.getByRole('button', {
    name: 'Agrandir le justificatif d’acompte',
  });
  await expect(thumb).toBeVisible();
  await expect
    .poll(() =>
      thumb.locator('img').evaluate((i: HTMLImageElement) => i.naturalWidth),
    )
    .toBeGreaterThan(0);

  // Enlarged, ON TOP. The Lightbox renders inside the panel (no portal — the
  // Modal doctrine), so its ✕ and the panel's ✕ share the top-right corner,
  // and both are « Fermer ». The hit-test says which one a finger gets.
  await thumb.click();
  const box = page.getByRole('dialog', { name: 'Justificatif d’acompte' });
  await expect(box).toBeVisible();
  const boxClose = box.getByRole('button', { name: 'Fermer' });
  expect(
    await boxClose.evaluate((el) => {
      const r = el.getBoundingClientRect();
      const hit = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
      return !!hit && (el === hit || el.contains(hit));
    }),
    'the enlarged screenshot’s ✕ must be on top of the panel’s own ✕',
  ).toBe(true);

  // Escape closes the screenshot only; focus returns to the thumbnail.
  await page.keyboard.press('Escape');
  await expect(box).toBeHidden();
  await expect(panel).toBeVisible();
  await expect(thumb).toBeFocused();

  await expect(
    panel.getByRole('link', { name: 'Voir le rendez-vous' }),
  ).toHaveAttribute('href', '/pro/rendez-vous/pj2');
});

/// docs/design/web-pro-agenda-url.md — the agenda's view and day live in the
/// address. What only a browser can prove: that Next's router follows
/// `history.replaceState`, that Back lands on the REPLACED entry (one day
/// later, not the day the page opened on), and that a reload reads it.
test('agenda in the address: a reload, Back and « ← Rendez-vous » keep the day (web-pro-agenda-url)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await expect(page.getByText('Awa').first()).toBeVisible();
  const today = await page.getByLabel('Date').inputValue();

  await page.getByRole('button', { name: 'Jour suivant' }).click();
  const day = await page.getByLabel('Date').inputValue();
  expect(day).not.toBe(today);
  await expect(page).toHaveURL(new RegExp(`/pro/rendez-vous\\?jour=${day}$`));

  // A reload reads it.
  await page.reload();
  await expect(page.getByLabel('Date')).toHaveValue(day);

  // To a booking and Back. pj2 is on every stub day; the stub has no page for
  // it, so it says « Rendez-vous introuvable. » — whose own
  // « ← Rendez-vous » must still carry the day.
  await page.getByRole('button', { name: /Aminata/ }).click();
  await page.getByRole('link', { name: 'Voir le rendez-vous' }).click();
  await expect(page).toHaveURL(new RegExp(`/pro/rendez-vous/pj2\\?jour=${day}$`));
  await expect(page.getByText('Rendez-vous introuvable.')).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(new RegExp(`/pro/rendez-vous\\?jour=${day}$`));
  await expect(page.getByLabel('Date')).toHaveValue(day);

  // The page's own way back.
  await page.getByRole('button', { name: /Aminata/ }).click();
  await page.getByRole('link', { name: 'Voir le rendez-vous' }).click();
  await page.getByRole('link', { name: '← Rendez-vous' }).click();
  await expect(page).toHaveURL(new RegExp(`/pro/rendez-vous\\?jour=${day}$`));
  await expect(page.getByLabel('Date')).toHaveValue(day);

  // Owner decision Q2: the menu's « Rendez-vous » is today's Journée — from a
  // dated address too (the same route, so nothing is remounted for free).
  await page.getByRole('link', { name: 'Rendez-vous', exact: true }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous$/);
  await expect(page.getByLabel('Date')).toHaveValue(today);
});

/// docs/design/web-pro-week-strip.md — the app's week strip on the Journée.
/// What only a browser proves: the strip is drawn under the date, a click on
/// one of its days reads that day's grid, and the address follows.
test('week strip: a day of the week is one click away (web-pro-week-strip)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  const week = page.getByRole('group', { name: /^Semaine du / });
  await expect(week).toBeVisible();
  const days = week.getByRole('button');
  await expect(days).toHaveCount(7);
  await expect(week.getByRole('button', { pressed: true })).toHaveAccessibleName(
    /, aujourd’hui$/,
  );

  // Another day of the same week than today — Monday, or Tuesday when today
  // IS Monday.
  const today = await page.getByLabel('Date').inputValue();
  const target = (await days.nth(0).getAttribute('aria-pressed')) === 'true' ? 1 : 0;
  await days.nth(target).click();
  await expect(days.nth(target)).toHaveAttribute('aria-pressed', 'true');
  const day = await page.getByLabel('Date').inputValue();
  expect(day).not.toBe(today);
  await expect(page).toHaveURL(new RegExp(`/pro/rendez-vous\\?jour=${day}$`));
  // The stub has bookings on every day: the grid is the new day's.
  await expect(page.getByText('Awa').first()).toBeVisible();
});

test('agenda in the address: the Liste’s tab survives a trip to a booking (web-pro-agenda-url)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: 'Liste' }).click();
  await page.getByRole('button', { name: 'Tous', exact: true }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\?vue=liste&filtre=tous$/);

  await page.getByText('Koffi').first().click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\/pappt1\?vue=liste&filtre=tous$/);
  await expect(
    page.getByRole('heading', { name: 'Détails du rendez-vous' }),
  ).toBeVisible();
  await page.getByRole('link', { name: '← Rendez-vous' }).click();

  await expect(page).toHaveURL(/\/pro\/rendez-vous\?vue=liste&filtre=tous$/);
  await expect(page.getByRole('button', { name: 'Liste' })).toHaveAttribute(
    'aria-pressed',
    'true',
  );
  await expect(
    page.getByRole('button', { name: 'Tous', exact: true }),
  ).toHaveAttribute('aria-pressed', 'true');
});

test('journal grid: quick-create from an empty cell books a client', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.goto('/pro/rendez-vous');
  await expect(page.getByText('Awa').first()).toBeVisible();

  // Click the column create-surface (bottom area, away from the 09:00 block).
  await page
    .getByRole('button', { name: /Créer un rendez-vous/ })
    .first()
    .click({ position: { x: 40, y: 300 } });
  await expect(
    page.getByRole('heading', { name: 'Nouveau rendez-vous' }),
  ).toBeVisible();

  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  // Multi-service (web-manual-booking.md): both prestations + a note.
  await dialog.getByRole('checkbox').first().check();
  await dialog.getByRole('checkbox').nth(1).check();
  await expect(dialog.getByText(/20\s?000/)).toBeVisible(); // running total
  await dialog
    .getByLabel('Rechercher ou nommer le client')
    .fill('Nouvelle Cliente');
  // A new client without a number is « Client sans numéro », as in the app
  // (web-manual-booking-walk-in.md).
  await dialog.getByRole('checkbox', { name: 'Client sans numéro' }).check();
  await dialog.getByLabel('Note').fill('Vient avec ses mèches');
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  // Back to the grid (dialog closed).
  await expect(
    page.getByRole('heading', { name: 'Nouveau rendez-vous' }),
  ).toHaveCount(0);
});

test('web pro registration: fields + email code → authenticated on /pro', async ({
  page,
}) => {
  await page.goto('/pro/inscription');
  await expect(
    page.getByRole('heading', { name: 'Créez votre compte professionnel' }),
  ).toBeVisible();

  await page.getByLabel('Nom de l’entreprise').fill('Salon Web Test');
  await page.getByLabel('Adresse', { exact: true }).fill('Rue des Jardins, Cocody');
  await page.locator('input[type=tel]').fill('+225 07 00 00 00 10');
  await page.getByLabel('Votre e-mail').fill('nouveau@salon.test');
  await page.getByRole('button', { name: 'Recevoir un code' }).click();
  await page.getByLabel('Code à 6 chiffres').fill('123456');
  // Exact: « S’inscrire avec Apple » is on the page too, and a role name
  // matches as a substring (web-pro-apple.md — its first CI run).
  await page.getByRole('button', { name: 'S’inscrire', exact: true }).click();

  // 201 → pro cookies → the dashboard.
  await expect(page).toHaveURL(/\/pro(\/)?$/);
  await expect(page.getByRole('heading', { name: /Aujourd/ })).toBeVisible();
});

test('journal: keyboard shortcuts \u2190/\u2192/T, guarded while typing (\u00a79 B7)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.goto('/pro/rendez-vous');
  const dateInput = page.getByLabel('Date');
  await expect(dateInput).not.toHaveValue('');
  const today = await dateInput.inputValue();
  const plus1 = new Date(Date.parse(`${today}T12:00:00Z`) + 86_400_000)
    .toISOString()
    .slice(0, 10);

  // \u2192 = jour suivant, T = retour \u00e0 aujourd'hui.
  await page.locator('body').click({ position: { x: 4, y: 4 } });
  await page.keyboard.press('ArrowRight');
  await expect(dateInput).toHaveValue(plus1);
  await page.keyboard.press('t');
  await expect(dateInput).toHaveValue(today);

  // The typing guard: with the date input FOCUSED, arrows edit the field,
  // they never navigate the journal (without the guard this would read +1).
  await dateInput.focus();
  await page.keyboard.press('ArrowRight');
  await expect(dateInput).toHaveValue(today);
});

test('web pro registration: duplicate identity shows provider_exists', async ({
  page,
}) => {
  await page.goto('/pro/inscription');
  await page.getByLabel('Nom de l’entreprise').fill('Salon Doublon');
  await page.getByLabel('Adresse', { exact: true }).fill('Rue des Jardins, Cocody');
  await page.locator('input[type=tel]').fill('+225 07 00 00 00 11');
  await page.getByLabel('Votre e-mail').fill('existe@salon.test');
  await page.getByRole('button', { name: 'Recevoir un code' }).click();
  await page.getByLabel('Code à 6 chiffres').fill('123456');
  // Exact: « S’inscrire avec Apple » is on the page too, and a role name
  // matches as a substring (web-pro-apple.md — its first CI run).
  await page.getByRole('button', { name: 'S’inscrire', exact: true }).click();
  await expect(
    page.getByText('Un compte existe déjà pour cette identité. Connectez-vous.'),
  ).toBeVisible();
});

test('pro connexion links to registration; consumer connexion says sign-up', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await expect(
    page.getByRole('link', { name: 'Créer mon compte' }),
  ).toBeVisible();
  await page.getByRole('link', { name: 'Créer mon compte' }).click();
  await expect(page).toHaveURL(/\/pro\/inscription/);

  await page.goto('/connexion');
  await expect(
    page.getByRole('heading', { name: 'Se connecter ou créer un compte' }),
  ).toBeVisible();
  await expect(
    page.getByText('Votre compte est créé automatiquement'),
  ).toBeVisible();
});

test('« + Nouveau rendez-vous » on /pro/rendez-vous books standalone (web-manual-booking.md)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: '+ Nouveau rendez-vous' }).click();

  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await dialog.getByRole('checkbox').first().check();
  // Standalone entry → the dialog owns date & time (future-only).
  await dialog.getByLabel('Date du rendez-vous').fill(stubDayKey(new Date(), 30));
  await dialog.getByLabel('Heure du rendez-vous').fill('11:00');
  await dialog
    .getByLabel('Rechercher ou nommer le client')
    .fill('Cliente Standalone');
  await dialog.getByLabel('Téléphone (pour retrouver ce client)').fill('+225 07 00 00 00 42');
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  await expect(page.getByText('Rendez-vous créé')).toBeVisible();
});

test('client card: « Nouveau rendez-vous » opens the dialog pre-picked (C1b deferral closed)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/clients/sc1');
  await expect(page.getByRole('heading', { name: /Koffi/ })).toBeVisible();
  await page.getByRole('button', { name: 'Nouveau rendez-vous' }).click();

  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await expect(dialog.getByText(/Koffi/)).toBeVisible(); // pre-picked client
  await dialog.getByRole('checkbox').first().check();
  await dialog.getByLabel('Date du rendez-vous').fill(stubDayKey(new Date(), 30));
  await dialog.getByLabel('Heure du rendez-vous').fill('15:00');
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  await expect(page.getByText('Rendez-vous créé')).toBeVisible();
});

test('client card: a guest’s number is edited, its history follows; a duplicate is refused; a linked card is read-only (phone-leftovers §8)', async ({
  page,
}) => {
  // Numbers of its own: the stub is shared by every spec of the run, and
  // Koffi's (+2250700000001) is the one this test must collide with.
  const eight = () => String(Math.floor(Math.random() * 1e8)).padStart(8, '0');
  const first = `+22507${eight()}`;
  const second = `+22505${eight()}`;
  const grouped = (e164: string) =>
    `+225 ${e164.slice(4).match(/../g)!.join(' ')}`;

  await signInPro(page);
  await page.goto('/pro/clients');
  await page.getByRole('button', { name: '+ Ajouter un client' }).click();
  const add = page.getByRole('dialog', { name: 'Ajouter un client' });
  await add.getByLabel('Nom').fill('Cliente Numéro');
  await add.getByLabel('Téléphone', { exact: true }).fill(first);
  await add.getByRole('button', { name: 'Ajouter' }).click();
  await expect(page).toHaveURL(/\/pro\/clients\/sc\d+$/);
  await expect(page.getByRole('heading', { name: 'Cliente Numéro' })).toBeVisible();
  await expect(page.getByText('Aucune visite enregistrée.')).toBeVisible();

  // A manual booking on the first number: the guest's history.
  await page.getByRole('button', { name: 'Nouveau rendez-vous' }).click();
  const booking = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await booking.getByRole('checkbox').first().check();
  await booking.getByLabel('Date du rendez-vous').fill('2099-01-15');
  await booking.getByLabel('Heure du rendez-vous').fill('16:00');
  await booking.getByRole('button', { name: 'Créer', exact: true }).click();
  await expect(page.getByText('Rendez-vous créé')).toBeVisible();
  await expect(page.getByText('Aucune visite enregistrée.')).toHaveCount(0);

  // Koffi's number: refused, named, and the way to his card.
  await page.getByRole('button', { name: 'Modifier le numéro' }).click();
  const edit = page.getByRole('dialog', { name: 'Modifier le numéro' });
  const phone = edit.getByLabel('Numéro de téléphone', { exact: true });
  await phone.fill('+2250700000001');
  await edit.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(edit.getByText('Ce numéro est déjà sur la fiche de Koffi.')).toBeVisible();
  await expect(edit.getByRole('link', { name: 'Ouvrir la fiche' })).toHaveAttribute(
    'href',
    '/pro/clients/sc1',
  );

  // A free number: saved, said, and the booking is still this card's.
  await phone.fill(second);
  await edit.getByRole('button', { name: 'Enregistrer' }).click();
  await expect(page.getByText('Numéro mis à jour')).toBeVisible();
  await expect(edit).toHaveCount(0);
  await expect(page.getByText(grouped(second))).toBeVisible();
  // Not on the screen the save left: the post-save reload shows the new
  // number BEFORE it reads the visits, so the old list (the booking on the
  // first number) is still there and would pass any check here. A full read
  // renders the card only once its visits have arrived — the history that
  // shows then is the one on the NEW number.
  await page.reload();
  await expect(page.getByText(grouped(second))).toBeVisible();
  // The booking made above, by its row: its date and its status.
  const visit = page
    .getByRole('listitem')
    .filter({ hasText: '15 janvier 2099 à 16:00' });
  await expect(visit).toHaveCount(1);
  await expect(visit.getByText('Confirmé')).toBeVisible();
  await expect(page.getByText('Aucune visite enregistrée.')).toHaveCount(0);

  // Koffi's card is linked to an account: its number is the account's.
  await page.goto('/pro/clients/sc1');
  await expect(page.getByRole('heading', { name: /Koffi/ })).toBeVisible();
  await expect(page.getByText('Numéro du compte client')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Modifier le numéro' })).toHaveCount(0);
});

test('« Avis » shows the summary + review cards (web-pro-reviews.md)', async ({
  page,
}) => {
  await signInPro(page);
  await page.getByRole('link', { name: 'Avis' }).click();
  await expect(page).toHaveURL(/\/pro\/avis/);

  // Summary card: average of the stubbed 5★ + 4★ reviews.
  await expect(page.getByText('★ 4,5')).toBeVisible();
  await expect(page.getByText('2 avis')).toBeVisible();

  // Cards: author, text, visit context, photo review.
  await expect(page.getByText('Service impeccable.')).toBeVisible();
  await expect(page.getByText(/avec Awa/)).toBeVisible();
  await expect(page.getByText('Mariam')).toBeVisible();
  await expect(page.getByAltText('Photo de l’avis')).toBeVisible();

  // B6.6 (App Store 1.2): the owner reports a review, through the real BFF
  // (docs/design/backend-integrity-batch6.md §2.6).
  // Scoped to one card: every review has its own « Signaler ».
  const review = page.getByRole('listitem').filter({ hasText: 'Service impeccable.' });
  await review.getByRole('button', { name: 'Signaler' }).click();
  await review.getByLabel('Raison du signalement').fill('Insultes');
  // The toggle gave way to the form: the one « Signaler » left sends it.
  await review.getByRole('button', { name: 'Signaler' }).click();
  await expect(review.getByText('Merci. Notre équipe va examiner cet avis.')).toBeVisible();
});

test('« Vérification » : upload des documents KYC → soumission (web-pro-kyc.md)', async ({
  page,
}) => {
  await signInPro(page);
  await page.route('**/basemaps.cartocdn.com/**', (r) => r.abort());
  await page.goto('/pro/profil');
  await page.getByRole('link', { name: /Vérification/ }).click();
  await expect(page).toHaveURL(/\/pro\/verification/);
  await expect(page.getByText('Vérification en attente')).toBeVisible();

  // businessType 'other' → the RCCM is optional; ID + selfie required.
  await expect(
    page.getByText('Registre de commerce (RCCM) (optionnel)'),
  ).toBeVisible();
  const submit = page.getByRole('button', {
    name: 'Soumettre pour vérification',
  });
  await expect(submit).toBeDisabled();

  // Add the two required documents (hidden inputs → direct storage POST).
  await page
    .getByLabel('Pièce d’identité (CNI / passeport)', { exact: true })
    .setInputFiles({
      name: 'cni.jpg',
      mimeType: 'image/jpeg',
      buffer: Buffer.from('id-bytes'),
    });
  await expect(page.getByText('Fourni · cni.jpg')).toBeVisible();
  await page.getByLabel('Photo du visage', { exact: true }).setInputFiles({
    name: 'visage.jpg',
    mimeType: 'image/jpeg',
    buffer: Buffer.from('selfie-bytes'),
  });
  await expect(page.getByText('Fourni · visage.jpg')).toBeVisible();

  await submit.click();
  await expect(
    page.getByText('Documents soumis pour vérification'),
  ).toBeVisible();
});

test('go-live: le brouillon complet demande sa mise en ligne (pro-salon-lifecycle B2, B0.18)', async ({
  page,
  request,
}) => {
  // B0.18: p1 asks, the stub answers 202, p1 waits — then goes back to
  // « never asked » for the next run's specs (web-salon-validation.md §7).
  await signInPro(page);

  // The draft banner + checklist, everything done (complete stub salon).
  await expect(
    page.getByText('Votre salon n’est pas encore en ligne'),
  ).toBeVisible();
  // The gate (≥3) is what matters, not the exact count — earlier tests in this
  // file add and remove services and photos on the shared stub salon.
  //
  // And it has to assert the gate is **met**, not that the row rendered (B10's
  // lesson). Since web-pro-golive-signup-like-app.md the rows carry the app's
  // labels, without a count: a met step is one with no « Compléter ».
  for (const label of ['Services (3 minimum)', 'Photos (3 minimum)']) {
    const row = page.getByRole('listitem').filter({ hasText: label });
    await expect(row).toBeVisible();
    await expect(row.getByRole('link', { name: 'Compléter' })).toHaveCount(0);
  }
  // The app's progress line and its bar.
  await expect(page.getByRole('progressbar', { name: /étapes? sur \d+ terminées?/ })).toBeVisible();

  // B4: the pre-publish preview — the consumer page, booking disabled.
  await page.getByRole('link', { name: 'Aperçu de ma page' }).click();
  await expect(page).toHaveURL(/\/pro\/apercu/);
  await expect(
    page.getByText(/Aperçu — votre salon n’est pas encore en ligne/),
  ).toBeVisible();
  await expect(
    page.getByRole('heading', { level: 1, name: /Beauté Divine/ }),
  ).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Réserver' }).first(),
  ).toBeDisabled();
  // Every « Réserver » on the preview, not only the first: the hero's stayed a live link
  // here while the panel's and the bar's were disabled (web-swiss-salon.md §1.4). A query
  // for buttons could not see it, and nothing that books may be a link on a draft.
  await expect(page.locator('main a[href$="/reserver"]')).toHaveCount(0);
  await page.getByRole('link', { name: '← Tableau de bord' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  // B0.18: a REQUEST — the salon waits for MyWeli (202), it is not live.
  const btn = page.getByRole('button', { name: 'Demander la mise en ligne' });
  await expect(btn).toBeEnabled();
  try {
    await btn.click();
    await expect(
      page.getByText('Demande envoyée. Nous vous préviendrons de la décision.'),
    ).toBeVisible();
    await expect(page.getByText('En cours de validation').first()).toBeVisible();
    await expect(page.getByText(/^Demande envoyée le \d{1,2} \S+ \d{4}$/)).toBeVisible();
    await expect(page.getByText(/Votre salon est en ligne/)).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Demander la mise en ligne' })).toHaveCount(0);
    // « Mes salons » re-read after the request: p1's line says it too.
    await page.getByRole('button', { name: 'Changer de salon' }).click();
    await expect(
      page.getByRole('button', { name: /Beauté Divine/ }).filter({ hasText: 'En cours de validation' }),
    ).toBeVisible();
  } finally {
    const stubPort = process.env.STUB_PORT ?? '8787';
    await request.post(`http://127.0.0.1:${stubPort}/__stub/validation`, {
      data: { salonId: 'p1', action: 'reset' },
    });
  }
});

/// « Revenus » (docs/design/pro-revenue-analytics.md §5, §13.3, R4): the
/// owner opens it, steps the period with the keyboard, opens a collaborateur,
/// then the bookings behind the figure, then one booking — and Back returns
/// through each, on the same period.
test('revenus: period ← →, a collaborateur, the ledger, a booking, and Back keeps the period', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  // `exact`: the Accueil's money cards open « Revenus » too, and their names
  // carry the word (« … Revenus prévus ce mois »).
  await page.getByRole('link', { name: 'Revenus', exact: true }).click();
  await expect(page).toHaveURL(/\/pro\/revenus$/);
  const month = page.getByRole('heading', { level: 2 }).first();
  await expect(month).toHaveText(/^[A-ZÉ][a-zéû]+ \d{4}$/);
  const current = await month.textContent();
  // The stub's two completed bookings: 35 000 + 15 000.
  await expect(page.getByText(/^Réalisé : 50\s000 FCFA/)).toBeAttached();

  // ← steps back a month (the address says it), → returns. The steps are
  // computed from the server's answer (§3.5): until it lands, the arrows
  // wait — as the buttons do, disabled.
  const next = page.getByRole('button', { name: 'Période suivante' });
  await expect(next).toBeEnabled();
  await page.locator('body').press('ArrowLeft');
  await expect(page).toHaveURL(/\?date=\d{4}-\d{2}-01$/);
  await expect(month).not.toHaveText(current ?? '');
  await expect(next).toBeEnabled();
  await page.locator('body').press('ArrowRight');
  await expect(page).toHaveURL(/\/pro\/revenus\?date=/);
  await expect(month).toHaveText(current ?? '');
  await expect(next).toBeEnabled();

  // A collaborateur's detail.
  await page.getByRole('link', { name: 'Ouvrir le détail : Awa' }).click();
  await expect(page).toHaveURL(/\/pro\/revenus\/collaborateurs\/a1\?/);
  await expect(page.getByRole('heading', { level: 1, name: 'Awa' })).toBeVisible();
  await expect(page.getByText(/^Réalisé : 35\s000 FCFA/)).toBeAttached();

  // The bookings behind it, then one of them.
  await page.getByRole('link', { name: 'Voir tout (1)' }).click();
  await expect(page).toHaveURL(/\/pro\/revenus\/rendez-vous\?.*collaborateur=a1/);
  await expect(page.getByRole('heading', { level: 1, name: 'Rendez-vous' })).toBeVisible();
  await page.getByRole('link', { name: /^Ouvrir le rendez-vous du / }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\/pappt1\?salon=p1/);

  // Back, Back: the collaborateur, on the period it was opened on.
  await page.goBack();
  await expect(page.getByRole('heading', { level: 1, name: 'Rendez-vous' })).toBeVisible();
  await page.goBack();
  await expect(page.getByRole('heading', { level: 1, name: 'Awa' })).toBeVisible();
  await expect(page.getByRole('heading', { level: 2 }).first()).toHaveText(current ?? '');
});

// LAST test in the file: it ends the pro session (stateless stub login —
// other files are unaffected).
test('compte: export buttons + type-SUPPRIMER deletion (audit 11.5)', async ({
  page,
}) => {
  await page.goto('/pro/connexion');
  await page.locator('input[type=email]').fill('salon@example.com');
  await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
  await page.locator('input[type=text]').fill('123456');
  await page.getByRole('button', { name: 'Se connecter' }).click();
  await expect(page).toHaveURL(/\/pro(\/)?$/);

  await page.getByRole('link', { name: 'Profil', exact: true }).click();
  await expect(page).toHaveURL(/\/pro\/profil/);

  // The export half (AUTH-005).
  await expect(
    page.getByRole('button', { name: 'Exporter (JSON)' }),
  ).toBeVisible();
  await expect(page.getByRole('button', { name: 'Copier' })).toBeVisible();

  // …and it makes a file, through the real BFF routes: every section read,
  // the client file walked (docs/design/web-pro-export-completeness.md).
  const downloading = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Exporter (JSON)' }).click();
  const file = await downloading;
  expect(file.suggestedFilename()).toBe('myweli-salon-donnees.json');
  const doc = JSON.parse(await readFile(await file.path(), 'utf8'));
  expect(doc.appointments.length).toBeGreaterThan(0);
  expect(doc.clients.map((c: { name: string }) => c.name)).toContain('Koffi');
  expect(doc.earnings).not.toBeNull();
  await expect(page.getByText(/Export interrompu/)).toHaveCount(0);

  // The deletion half (AUTH-004): gated on the typed confirmation.
  await page.getByRole('button', { name: 'Supprimer mon compte' }).click();
  const confirm = page.getByRole('button', {
    name: 'Supprimer définitivement',
  });
  await expect(confirm).toBeDisabled();
  await page.getByLabel('Confirmation de suppression').fill('SUPPRIMER');
  await expect(confirm).toBeEnabled();
  await confirm.click();
  await expect(page).toHaveURL(/\/pro\/connexion/);
});

/// docs/design/salon-email-alerts.md §4 — the switch through the real BFF:
/// a click writes, a reload reads the server's answer back. Put back on at
/// the end: the stub's preferences are shared by every test.
test('« Alertes par e-mail »: off, still off after a reload, back on (salon-email-alerts)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/notifications');
  const sw = page.getByRole('switch', { name: 'Alertes par e-mail' });
  await expect(sw).toHaveAttribute('aria-checked', 'true');
  await expect(
    page.getByText(/nous vous écrivons à salon@example\.com/),
  ).toBeVisible();
  await sw.click();
  await expect(sw).toHaveAttribute('aria-checked', 'false');
  await page.reload();
  await expect(sw).toHaveAttribute('aria-checked', 'false');
  await sw.click();
  await expect(sw).toHaveAttribute('aria-checked', 'true');
  await page.reload();
  await expect(sw).toHaveAttribute('aria-checked', 'true');
});

/// docs/design/web-pro-browser-push.md — the salon's browser notifications,
/// owner decisions 2026-10-20 (like the app; computers only). A headless
/// browser has no push service to subscribe to, so the e2e build names its
/// token (NEXT_PUBLIC_E2E_PUSH_TOKEN); everything else is real — the
/// browser's permission, the service worker's registration, the BFF, the
/// stub's `/me/devices`.
test.describe('browser notifications (web-pro-browser-push)', () => {
  const BAND = 'Activer les notifications';
  const ROW = 'Notifications du navigateur';
  const devicesCall = (method: 'POST' | 'DELETE') => (r: import('@playwright/test').Request) =>
    r.url().endsWith('/api/pro/devices') && r.method() === method;

  test('the band: « Plus tard », and never again on this browser', async ({ page }) => {
    await asUnaskedBrowser(page);
    await signInPro(page);
    await expect(page.getByRole('heading', { name: BAND })).toBeVisible();
    await page.getByRole('button', { name: 'Plus tard' }).click();
    await expect(page.getByRole('heading', { name: BAND })).toBeHidden();
    await page.reload();
    await expect(page.getByRole('heading', { name: 'Aujourd’hui' })).toBeVisible();
    await expect(page.getByRole('heading', { name: BAND })).toBeHidden();
  });

  test('« Activer »: the worker registers at /pro/, this browser’s token reaches the server, the confirmation', async ({
    page,
    context,
  }) => {
    await asUnaskedBrowser(page);
    await signInPro(page);
    await expect(page.getByRole('heading', { name: BAND })).toBeVisible();
    // The browser's own dialog cannot be clicked in a test: it answers yes.
    await context.grantPermissions(['notifications']);
    const posted = page.waitForRequest(devicesCall('POST'));
    await page.getByRole('button', { name: 'Activer' }).click();
    const req = await posted;
    expect(req.postDataJSON()).toEqual({ token: 'e2e-push-token' });
    expect((await req.response())?.status()).toBe(200);
    await expect(page.getByText('Notifications activées sur cet ordinateur.')).toBeVisible();
    const scope = await page.evaluate(
      async () => (await navigator.serviceWorker.getRegistration('/pro/'))?.scope ?? null,
    );
    expect(scope).toMatch(/\/pro\/$/);
  });

  test('the row: on, still on after a reload (re-registered), off, still off', async ({
    page,
    context,
  }) => {
    await asUnaskedBrowser(page);
    await signInPro(page);
    await page.goto('/pro/notifications');
    const sw = page.getByRole('switch', { name: ROW });
    await expect(sw).toHaveAttribute('aria-checked', 'false');
    await context.grantPermissions(['notifications']);
    const posted = page.waitForRequest(devicesCall('POST'));
    await sw.click();
    await posted;
    await expect(sw).toHaveAttribute('aria-checked', 'true');
    // A sign-in on a permitted browser registers again, without a question.
    const again = page.waitForRequest(devicesCall('POST'));
    await page.reload();
    await again;
    await expect(sw).toHaveAttribute('aria-checked', 'true');
    const deleted = page.waitForRequest(devicesCall('DELETE'));
    await sw.click();
    expect((await deleted).postDataJSON()).toEqual({ token: 'e2e-push-token' });
    await expect(sw).toHaveAttribute('aria-checked', 'false');
    await page.reload();
    await expect(sw).toHaveAttribute('aria-checked', 'false');
  });

  test('sign-out: this browser is unregistered BEFORE the session goes', async ({
    page,
    context,
  }) => {
    // A browser that already said yes: the sign-in registers it by itself.
    await asGrantedBrowser(page, context);
    const registered = page.waitForRequest(devicesCall('POST'));
    await signInPro(page);
    await registered;
    const order: string[] = [];
    page.on('request', (r) => {
      if (devicesCall('DELETE')(r)) order.push('unregister');
      if (r.url().endsWith('/api/pro/auth/logout')) order.push('logout');
    });
    await page.getByRole('button', { name: 'Se déconnecter' }).first().click();
    await expect(page).toHaveURL(/\/pro\/connexion/);
    expect(order).toEqual(['unregister', 'logout']);
  });

  test('a phone: no band, and the row says the app does it (Q3)', async ({ browser }) => {
    // A real phone's emulation, not only its user agent: Chromium then also
    // says `navigator.userAgentData.mobile` — overriding the string alone left
    // it `false`, and the page rightly saw a computer.
    const phone = await browser.newContext({
      ...devices['Pixel 7'],
      baseURL: test.info().project.use.baseURL,
      timezoneId: 'UTC',
    });
    const page = await phone.newPage();
    await asUnaskedBrowser(page);
    try {
      await signInPro(page);
      await expect(page.getByRole('heading', { name: 'Aujourd’hui' })).toBeVisible();
      await expect(page.getByRole('heading', { name: BAND })).toBeHidden();
      await page.goto('/pro/notifications');
      await expect(
        page.getByText('Sur téléphone, les notifications passent par l’app MyWeli Pro.'),
      ).toBeVisible();
      await expect(page.getByRole('switch', { name: ROW })).toHaveCount(0);
    } finally {
      await phone.close();
    }
  });
});

/// docs/design/web-pro-week-view.md — the « Semaine » tab at desktop width
/// (Playwright's default viewport): seven days, the stub's two bookings each
/// day, the week in the address (a reload keeps it), the Journée's panel,
/// click-to-create.
test('« Semaine »: the week, its address, the panel and click-to-create (web-pro-week-view)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: 'Semaine', exact: true }).click();
  const week = page.getByRole('table', { name: /^Semaine du / });
  await expect(week).toBeVisible();
  await expect(week.getByRole('columnheader')).toHaveCount(7);
  // Each block names its artist (the stub's have none), its day and its time.
  // pj2 (15:30), the one no spec moves: workers share this stub, and pj1
  // may be cancelled — hidden here — by the time this runs.
  await expect(week.getByRole('button', { name: /— Sans artiste, Lun \d+ à 15:30$/ })).toBeVisible();

  const thisWeek = await week.getAttribute('aria-label');
  await page.getByRole('button', { name: 'Semaine suivante' }).click();
  await expect(page).toHaveURL(/\/pro\/rendez-vous\?vue=semaine&jour=\d{4}-\d{2}-\d{2}$/);
  await expect(page.getByRole('table', { name: thisWeek! })).toHaveCount(0);
  await expect(week).toBeVisible();
  const label = await week.getAttribute('aria-label');
  await page.reload();
  await expect(page.getByRole('table', { name: label! })).toBeVisible();

  await week.getByRole('button', { name: /— Sans artiste, Mer \d+ à 15:30$/ }).click();
  const panel = page.getByRole('dialog', { name: 'Détails du rendez-vous' });
  await expect(panel).toBeVisible();
  // The Journée's panel is non-modal: it closes with its own ✕.
  await panel.getByRole('button', { name: 'Fermer' }).click();
  await expect(panel).toBeHidden();

  await week.getByRole('button', { name: /^Créer un rendez-vous — Mar \d+$/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await expect(dialog).toBeVisible();
  await dialog.getByRole('button', { name: 'Annuler' }).click();
  await expect(dialog).toBeHidden();
});

/// docs/design/web-manual-booking-walk-in.md — a walk-in nobody knows: no
/// name, no number, « Client sans numéro ». And a name alone is told, under
/// the field, that the number is missing — as in the app.
test('manual booking: a walk-in with no name and no number (web-manual-booking-walk-in)', async ({
  page,
}) => {
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await page.getByRole('button', { name: '+ Nouveau rendez-vous' }).click();
  const dialog = page.getByRole('dialog', { name: 'Nouveau rendez-vous' });
  await dialog.getByRole('checkbox').first().check();
  await dialog.getByLabel('Date du rendez-vous').fill(stubDayKey(new Date(), 31));
  await dialog.getByLabel('Heure du rendez-vous').fill('11:00');
  await dialog.getByLabel('Rechercher ou nommer le client').fill('Awa');
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  await expect(dialog.getByText('Saisissez un numéro de téléphone.')).toBeVisible();
  await dialog.getByLabel('Rechercher ou nommer le client').fill('');
  await dialog.getByRole('checkbox', { name: 'Client sans numéro' }).check();
  await expect(dialog.getByText('Saisissez un numéro de téléphone.')).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Créer', exact: true }).click();
  await expect(page.getByText('Rendez-vous créé')).toBeVisible();
});

test('a booking accepted in the Journée reads « Confirmé » in « Liste » — no reload (web-pro-truthful-failure.md §2.2)', async ({
  page,
}) => {
  // B4.2: « Calendrier » and « Liste » drew the list read at load, so a
  // change made in the Journée stayed invisible there until a reload. This
  // identity's one booking (« Mariam ») is in both its Journée and its list
  // (stub-api.mjs, FRESH_LISTS_EMAIL); each login re-arms it « En attente ».
  await signInPro(page, 'listes.fraiches@salon.test');
  await page.goto('/pro/rendez-vous?vue=liste&filtre=en-attente');
  await expect(page.getByRole('link', { name: /Mariam/ })).toContainText('En attente');

  await page.getByRole('button', { name: 'Journée' }).click();
  await page.getByRole('button', { name: /^Mariam/ }).click();
  const panel = page.getByRole('dialog', { name: 'Détails du rendez-vous' });
  await panel.getByRole('button', { name: 'Accepter' }).click();
  await expect(panel).toBeHidden();
  await expect(page.getByRole('button', { name: /^Mariam, Confirmé/ })).toBeVisible();

  // The same page life — no reload: « En attente » is empty now, and « Tous »
  // says what the Journée did.
  await page.getByRole('button', { name: 'Liste' }).click();
  await expect(page.getByText('Aucun rendez-vous', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Tous' }).click();
  await expect(page.getByRole('link', { name: /Mariam/ })).toContainText('Confirmé');
});
