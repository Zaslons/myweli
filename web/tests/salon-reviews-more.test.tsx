import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ReviewList } from '../components/provider/ReviewList';
import type { Review, ReviewSummary } from '../lib/api/providers';

/// The salon page's « Avis » (docs/design/salon-team-and-reviews.md §2.7, A5w):
/// the whole salon's bars, « avec … » and « Réservation vérifiée » on each
/// review, and « Afficher plus d’avis » in place, through `/api/avis`.

const r = (i: number, extra: Partial<Review> = {}): Review => ({
  id: `r${i}`,
  providerId: 'p1',
  userId: `u${i}`,
  userName: `Cliente ${i}`,
  rating: 5,
  text: `Avis ${i}`,
  createdAt: '2026-06-01T10:00:00.000Z',
  ...extra,
});
const ten = Array.from({ length: 10 }, (_, i) => r(i));
const summary: ReviewSummary = {
  average: 4.3,
  count: 25,
  distribution: { '5': 15, '4': 5, '3': 0, '2': 5, '1': 0 },
};

let asked: string[];
function api(pages: Record<number, Response | (() => Response)>) {
  asked = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      asked.push(String(url));
      const page = Number(new URL(String(url), 'https://myweli.com').searchParams.get('page'));
      const a = pages[page];
      return typeof a === 'function' ? a() : a;
    }),
  );
}
const ok = (items: Review[], total = 25) =>
  new Response(JSON.stringify({ items, page: 2, pageSize: 10, total }), { status: 200 });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

function list(props: Partial<Parameters<typeof ReviewList>[0]> = {}) {
  return render(
    <ReviewList
      reviews={ten}
      rating={4.3}
      reviewCount={25}
      slug="beaute-divine"
      providerId="p1"
      summary={summary}
      {...props}
    />,
  );
}

describe('the salon page’s « Avis » (A5w)', () => {
  it('the whole salon’s count and bars, from the summary', () => {
    list();
    expect(screen.getByRole('heading', { name: 'Avis (25)' })).toBeTruthy();
    const bars = screen.getAllByRole('progressbar');
    expect(bars).toHaveLength(5);
    expect(screen.getByRole('progressbar', { name: '2 étoiles' }).getAttribute('aria-valuenow')).toBe('5');
    // Read once, « 2 étoiles, 5 avis »: the bar says both; what is drawn beside
    // it is hidden (§2.9; the build's review #7).
    const two = screen.getByRole('progressbar', { name: '2 étoiles' });
    expect(two.getAttribute('aria-valuetext')).toBe('5 avis');
    // The bar's own row (`flex-1` is another class: this is the row's div).
    const row = two.closest('div.flex')!;
    expect(row.querySelector('dt')!.textContent).toBe('2 ★');
    expect(row.querySelector('dt')!.getAttribute('aria-hidden')).toBe('true');
    expect(two.nextElementSibling?.getAttribute('aria-hidden')).toBe('true');
  });

  it('no summary (a server before A5-api): no bars, the salon’s own figures', () => {
    list({ summary: null, reviewCount: 12 });
    expect(screen.queryAllByRole('progressbar')).toHaveLength(0);
    expect(screen.getByRole('heading', { name: 'Avis (12)' })).toBeTruthy();
  });

  it('each review says who did it and that it follows a real booking', () => {
    list({
      reviews: [
        r(1, { artistName: 'Awa', verified: true }),
        r(2, { artistName: null, verified: false }),
      ],
    });
    const items = screen.getAllByRole('listitem');
    expect(within(items[0]).getByText('avec Awa')).toBeTruthy();
    expect(within(items[0]).getByText('Réservation vérifiée')).toBeTruthy();
    expect(within(items[1]).queryByText(/^avec /)).toBeNull();
    expect(within(items[1]).queryByText('Réservation vérifiée')).toBeNull();
  });

  it('« Afficher plus d’avis » appends the next ten, de-duplicated, says so, and moves the focus', async () => {
    // r9 again: a review written between the two reads pushed the list down.
    api({ 2: ok([r(9), ...Array.from({ length: 10 }, (_, i) => r(10 + i))]) });
    list();
    const button = screen.getByRole('button', { name: 'Afficher plus d’avis' });
    button.focus();
    await act(async () => {
      fireEvent.click(button);
    });
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(20));
    expect(new URL(asked[0], 'https://myweli.com').pathname).toBe('/api/avis');
    expect(Object.fromEntries(new URL(asked[0], 'https://myweli.com').searchParams)).toEqual({
      salon: 'p1',
      page: '2',
    });
    expect(screen.getByRole('status').textContent).toBe('10 avis de plus, 20 sur 25');
    // The element itself — `body`'s text contains every review too.
    await waitFor(() =>
      expect(document.activeElement).toBe(
        screen.getByText('Cliente 10').closest('li'),
      ),
    );
  });

  it('the last page takes the button away', async () => {
    api({
      2: ok(Array.from({ length: 10 }, (_, i) => r(10 + i))),
      3: ok(Array.from({ length: 5 }, (_, i) => r(20 + i))),
    });
    list();
    for (let i = 0; i < 2; i++) {
      await act(async () => {
        fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
      });
      await waitFor(() => expect(asked).toHaveLength(i + 1));
    }
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(25));
    expect(screen.queryByRole('button', { name: 'Afficher plus d’avis' })).toBeNull();
  });

  it('a page that fails: its line and « Réessayer »; the reviews stay', async () => {
    let fail = true;
    api({
      2: () =>
        fail
          ? new Response('{}', { status: 500 })
          : ok(Array.from({ length: 10 }, (_, i) => r(10 + i))),
    });
    list();
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
    });
    await waitFor(() => expect(screen.getByRole('alert').textContent).toBe('Impossible d’afficher la suite.'));
    expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(10);
    // On « Réessayer », from the page (the e2e proves a browser drops it there).
    await waitFor(() =>
      expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Réessayer' })),
    );
    fail = false;
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Réessayer' }));
    });
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(20));
    expect(screen.queryByRole('alert')).toBeNull();
  });

  it('the salon gone (404): its sentence, no « Réessayer »', async () => {
    api({ 2: new Response('{"error":"not_found"}', { status: 404 }) });
    list();
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
    });
    // Shown, and said by the region that was already there (WEB-SYSTEM §7).
    await waitFor(() =>
      expect(screen.getByRole('status').textContent).toBe(
        'Ce salon n’est plus disponible sur MyWeli.',
      ),
    );
    const gone = screen.getByText('Ce salon n’est plus disponible sur MyWeli.', {
      selector: 'p:not([role=status])',
    });
    await waitFor(() => expect(document.activeElement).toBe(gone));
    expect(screen.queryByRole('button', { name: /Réessayer|Afficher plus/ })).toBeNull();
  });

  it('a read that embeds none starts at page 1, not 2 (the build’s review #1)', async () => {
    api({ 1: ok(ten) });
    list({ reviews: [] });
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
    });
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(10));
    expect(new URL(asked[0], 'https://myweli.com').searchParams.get('page')).toBe('1');
    expect(screen.getByText('Cliente 0')).toBeTruthy();
  });

  it('a short page is the last, whatever an older count says (the build’s review #1)', async () => {
    // The summary says 28 (three reviews written in the ISR window); the list
    // holds 25.
    api({
      2: ok(Array.from({ length: 10 }, (_, i) => r(10 + i)), 28),
      3: ok(Array.from({ length: 5 }, (_, i) => r(20 + i)), 28),
    });
    list({ summary: { ...summary, count: 28 } });
    for (let i = 0; i < 2; i++) {
      await act(async () => {
        fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
      });
      await waitFor(() => expect(asked).toHaveLength(i + 1));
    }
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(25));
    expect(screen.queryByRole('button', { name: 'Afficher plus d’avis' })).toBeNull();
  });

  it('a page of repeats: « Aucun avis de plus », the focus on the button (review #2)', async () => {
    api({ 2: ok(ten) });
    list();
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
    });
    await waitFor(() =>
      expect(screen.getByRole('status').textContent).toBe('Aucun avis de plus, 10 sur 25'),
    );
    expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(10);
    await waitFor(() =>
      expect(document.activeElement).toBe(
        screen.getByRole('button', { name: 'Afficher plus d’avis' }),
      ),
    );
  });

  it('the heading follows the newest total (§2.8; the build’s review #6)', async () => {
    api({ 2: ok(Array.from({ length: 10 }, (_, i) => r(10 + i)), 26) });
    list();
    expect(screen.getByRole('heading', { name: 'Avis (25)' })).toBeTruthy();
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Afficher plus d’avis' }));
    });
    await waitFor(() => expect(screen.getByRole('heading', { name: 'Avis (26)' })).toBeTruthy());
    expect(screen.getByRole('status').textContent).toBe('10 avis de plus, 20 sur 26');
  });

  it('a focus moved during the load stays where the person put it (A4w’s rule; review #2)', async () => {
    let release: (r: Response) => void = () => {};
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise<Response>((done) => (release = done))),
    );
    list();
    const button = screen.getByRole('button', { name: 'Afficher plus d’avis' });
    button.focus();
    await act(async () => {
      fireEvent.click(button);
    });
    const elsewhere = screen.getByText('Cliente 3').closest('li')!;
    elsewhere.focus();
    await act(async () => {
      release(ok(Array.from({ length: 10 }, (_, i) => r(10 + i))));
    });
    await waitFor(() => expect(screen.getAllByText(/^Avis \d+$/)).toHaveLength(20));
    expect(document.activeElement).toBe(elsewhere);
  });

  it('everything already shown, or the owner’s « Aperçu »: no button', () => {
    list({ reviewCount: 10, summary: { ...summary, count: 10 } });
    expect(screen.queryByRole('button', { name: 'Afficher plus d’avis' })).toBeNull();
    cleanup();
    list({ preview: true });
    expect(screen.queryByRole('button', { name: 'Afficher plus d’avis' })).toBeNull();
  });
});
