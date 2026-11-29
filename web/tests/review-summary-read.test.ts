import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/// The salon page's server read of its rating split (docs/design/salon-team-
/// and-reviews.md §2.7, A5w): unlike every other public read
/// (public-reads-strict.test.ts) it FAILS OPEN — a missing summary or a
/// failed read is no bars, never a page that cannot build. A production
/// posture is set, where `unreadable()` would throw.

const GET = vi.fn();
vi.mock('../lib/api/client', () => ({ api: { GET } }));

const { getPublicReviewSummary } = await import('../lib/api/providers');

const saved = process.env.VERCEL_ENV;
beforeEach(() => {
  process.env.VERCEL_ENV = 'production';
  GET.mockReset();
});
afterEach(() => {
  if (saved === undefined) delete process.env.VERCEL_ENV;
  else process.env.VERCEL_ENV = saved;
});

const summary = {
  average: 4.2,
  count: 25,
  distribution: { '5': 15, '4': 5, '3': 0, '2': 5, '1': 0 },
};

describe('getPublicReviewSummary (A5w)', () => {
  it('reads the public list for one review, for its summary', async () => {
    GET.mockResolvedValue({
      data: { items: [], page: 1, pageSize: 1, total: 25, summary },
      response: new Response(null, { status: 200 }),
    });
    expect(await getPublicReviewSummary('p1')).toEqual(summary);
    expect(GET).toHaveBeenCalledWith('/providers/{id}/reviews', {
      params: { path: { id: 'p1' }, query: { page: 1, pageSize: 1 } },
    });
  });

  it('a server before A5-api (no summary): null, no bars', async () => {
    GET.mockResolvedValue({
      data: { items: [], page: 1, pageSize: 1, total: 25 },
      response: new Response(null, { status: 200 }),
    });
    expect(await getPublicReviewSummary('p1')).toBeNull();
  });

  it('a summary without its split: null, or the page would throw drawing the bars', async () => {
    GET.mockResolvedValue({
      data: { items: [], page: 1, pageSize: 1, total: 25, summary: { average: 4.2, count: 25 } },
      response: new Response(null, { status: 200 }),
    });
    expect(await getPublicReviewSummary('p1')).toBeNull();
  });

  it('a refusal, a 404 or no answer: null, never a throw (fails open)', async () => {
    GET.mockResolvedValue({
      error: { error: 'not_found' },
      response: new Response(null, { status: 404 }),
    });
    expect(await getPublicReviewSummary('p1')).toBeNull();
    GET.mockRejectedValue(new TypeError('fetch failed'));
    await expect(getPublicReviewSummary('p1')).resolves.toBeNull();
  });
});
