import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';

/// A5w (docs/design/salon-team-and-reviews.md §2.7): the salon page's « Équipe »
/// with « Réserver », the whole salon's bars, « Afficher plus d’avis » in place,
/// and the funnel that dims what a chosen specialist does not do. The stub's
/// `equipe-et-avis` has seven people and 25 reviews (stub-api.mjs, TEAM_SALON).
///
/// Serial: `POST /__stub/avis` switches a stub-wide mode for this salon's list.

const STUB = `http://127.0.0.1:${process.env.STUB_PORT ?? 8787}`;
const PAGE = '/equipe-et-avis';

test.describe.configure({ mode: 'serial' });

test.afterEach(async ({ request }) => {
  await request.post(`${STUB}/__stub/avis`, { data: { mode: 'ok' } });
});

test('« Équipe » after « Services »: five, then all seven, the focus on the sixth', async ({ page }) => {
  await page.goto(PAGE);
  const team = page.locator('section', { has: page.getByRole('heading', { name: 'Équipe' }) });
  await expect(team.getByRole('listitem')).toHaveCount(5);
  // After « Services » in the page's order.
  const order = await page.locator('h2').allTextContents();
  expect(order.indexOf('Équipe')).toBe(order.findIndex((t) => /^Prestations|^Services/.test(t)) + 1);
  await team.getByRole('button', { name: 'Voir toute l’équipe (7)' }).click();
  await expect(team.getByRole('listitem')).toHaveCount(7);
  await expect(team.getByRole('listitem').nth(5)).toBeFocused();
  // Grace does no service: no « Réserver » for her.
  await expect(team.getByRole('link', { name: 'Réserver avec Grace' })).toHaveCount(0);
});

test('« Réserver avec Binta » opens the funnel with her: what she does not do is dimmed', async ({ page }) => {
  await page.goto(PAGE);
  await page.getByRole('link', { name: 'Réserver avec Binta' }).click();
  await expect(page).toHaveURL(/\/equipe-et-avis\/reserver\?artist=a2$/);
  await expect(page.getByText('Pas avec Binta')).toBeVisible();
  await expect(page.getByRole('checkbox', { name: /^Soin visage/ })).toBeDisabled();
  await expect(page.getByRole('checkbox', { name: /^Tresses/ })).toBeEnabled();
});

test('the whole salon’s bars, then « Afficher plus d’avis » twice, to the last review', async ({ page }) => {
  await page.goto(PAGE);
  const avis = page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(25\)$/ }) });
  await expect(avis.getByRole('progressbar')).toHaveCount(5);
  await expect(avis.getByRole('listitem')).toHaveCount(10);
  await expect(avis.getByText('avec Awa').first()).toBeVisible();
  await expect(avis.getByText('Réservation vérifiée').first()).toBeVisible();
  const more = avis.getByRole('button', { name: 'Afficher plus d’avis' });
  await more.click();
  await expect(avis.getByRole('listitem')).toHaveCount(20);
  await expect(avis.getByRole('status')).toHaveText('10 avis de plus, 20 sur 25');
  await expect(avis.getByRole('listitem').nth(10)).toBeFocused();
  await more.click();
  await expect(avis.getByRole('listitem')).toHaveCount(25);
  await expect(more).toHaveCount(0);
});

test('a later page that fails: « Impossible d’afficher la suite. », and « Réessayer » works', async ({ page, request }) => {
  await page.goto(PAGE);
  await request.post(`${STUB}/__stub/avis`, { data: { mode: 'fail' } });
  const avis = page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(25\)$/ }) });
  await avis.getByRole('button', { name: 'Afficher plus d’avis' }).click();
  await expect(avis.getByRole('alert')).toHaveText('Impossible d’afficher la suite.');
  await expect(avis.getByRole('listitem')).toHaveCount(10);
  // The busy button let the focus go; it lands back on « Réessayer » — only a
  // browser drops it, so only this suite can see it (the build's review #2).
  await expect(avis.getByRole('button', { name: 'Réessayer' })).toBeFocused();
  await request.post(`${STUB}/__stub/avis`, { data: { mode: 'ok' } });
  await avis.getByRole('button', { name: 'Réessayer' }).click();
  await expect(avis.getByRole('listitem')).toHaveCount(20);
});

test('the salon gone while its page was open: its sentence, no retry', async ({ page, request }) => {
  await page.goto(PAGE);
  await request.post(`${STUB}/__stub/avis`, { data: { mode: 'gone' } });
  const avis = page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(25\)$/ }) });
  await avis.getByRole('button', { name: 'Afficher plus d’avis' }).click();
  // Said by the status region, and shown as a line that takes the focus.
  await expect(avis.getByRole('status')).toHaveText('Ce salon n’est plus disponible sur MyWeli.');
  const gone = avis.locator('p:not([role=status])', { hasText: 'Ce salon n’est plus disponible sur MyWeli.' });
  await expect(gone).toBeVisible();
  await expect(gone).toBeFocused();
  await expect(avis.getByRole('button', { name: /Afficher plus|Réessayer/ })).toHaveCount(0);
});

test('a page that brings nothing new: said, and the focus back on the button', async ({ page, request }) => {
  await page.goto(PAGE);
  await request.post(`${STUB}/__stub/avis`, { data: { mode: 'repeat' } });
  const avis = page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(25\)$/ }) });
  const more = avis.getByRole('button', { name: 'Afficher plus d’avis' });
  await more.click();
  await expect(avis.getByRole('status')).toHaveText('Aucun avis de plus, 10 sur 25');
  await expect(avis.getByRole('listitem')).toHaveCount(10);
  await expect(more).toBeFocused();
});

test('axe: the page with the team unfolded and a page of reviews more', async ({ page }) => {
  await page.goto(PAGE);
  await page.getByRole('button', { name: 'Voir toute l’équipe (7)' }).click();
  await page.getByRole('button', { name: 'Afficher plus d’avis' }).click();
  const avis = page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(25\)$/ }) });
  await expect(avis.getByRole('listitem')).toHaveCount(20);
  const results = await new AxeBuilder({ page }).analyze();
  expect(results.violations.map((v) => `${v.id}: ${v.nodes.length}`)).toEqual([]);
});
