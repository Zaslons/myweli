// @vitest-environment node
import type { NextRequest } from 'next/server';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/// docs/design/salon-team-and-reviews.md §2.7 (A5w): `GET /api/avis`, the
/// same-origin route « Afficher plus d’avis » reads. It checks the salon id
/// (it goes into the API's path), forwards the page alone, fixes the size at
/// 10, passes a 404 through, and a lost body is 502, never a page of nothing.

const GET_ROUTE = (await import('../app/api/avis/route')).GET;

function req(query: string): NextRequest {
  const url = new URL(`https://myweli.com/api/avis?${query}`);
  return { nextUrl: url } as unknown as NextRequest;
}

let asked: string[];
let inits: (RequestInit | undefined)[];
function server(answer: () => Response) {
  asked = [];
  inits = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      asked.push(String(url));
      inits.push(init);
      return answer();
    }),
  );
}
const page = { items: [{ id: 'r11' }], page: 2, pageSize: 10, total: 25 };

beforeEach(() => server(() => new Response(JSON.stringify(page), { status: 200 })));
afterEach(() => vi.unstubAllGlobals());

describe('GET /api/avis', () => {
  it('reads the salon’s public list: the page, and the size the route fixes', async () => {
    const res = await GET_ROUTE(req('salon=provider_123&page=2&pageSize=500&sort=x'));
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual(page);
    expect(asked).toHaveLength(1);
    const u = new URL(asked[0]);
    expect(u.pathname.endsWith('/providers/provider_123/reviews')).toBe(true);
    expect(Object.fromEntries(u.searchParams)).toEqual({ page: '2', pageSize: '10' });
    expect(inits[0]?.cache).toBe('no-store');
    // No cookie, no header of the visitor's: a public read.
    expect(inits[0]?.headers).toBeUndefined();
  });

  it('a salon id that is not one is refused before any read', async () => {
    for (const bad of ['..', '../me/provider', 'a/b', '', 'x%2F..', 'é']) {
      const res = await GET_ROUTE(req(`salon=${encodeURIComponent(bad)}&page=2`));
      expect(res.status, bad).toBe(400);
    }
    expect(asked).toHaveLength(0);
  });

  it('a page that is not a number is page 1', async () => {
    for (const bad of ['0', '-2', 'abc', '2.5', '']) {
      server(() => new Response(JSON.stringify(page), { status: 200 }));
      await GET_ROUTE(req(`salon=p1&page=${bad}`));
      expect(new URL(asked[0]).searchParams.get('page'), bad).toBe('1');
    }
  });

  it('a salon no longer public: its 404, passed through', async () => {
    server(() => new Response(JSON.stringify({ error: 'not_found' }), { status: 404 }));
    const res = await GET_ROUTE(req('salon=p1&page=2'));
    expect(res.status).toBe(404);
    expect(await res.json()).toEqual({ error: 'not_found' });
  });

  it('a 200 whose body is lost is 502, never a page of nothing', async () => {
    server(() => new Response('<html>portail</html>', { status: 200 }));
    const res = await GET_ROUTE(req('salon=p1&page=2'));
    expect(res.status).toBe(502);
  });
});
