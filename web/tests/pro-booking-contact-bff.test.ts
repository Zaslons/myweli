// @vitest-environment node
import { NextRequest } from 'next/server';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { GET } from '../app/api/pro/appointments/[id]/route';

/// The Pro BFF's read of ONE booking (decision 297 —
/// docs/design/client-phone-for-salon.md §3.1). A client's number is on it.
/// Only the API is faked here: `fetch` is the server.

const BOOKING = {
  id: 'a1',
  providerId: 'p1',
  clientContact: { phone: '+2250700000101', verified: false },
};

function api(status: number, body: unknown) {
  const sent: { url: string; method: string; auth: string | null }[] = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      sent.push({
        url: String(url),
        method: init?.method ?? 'GET',
        auth: new Headers(init?.headers).get('authorization'),
      });
      return new Response(JSON.stringify(body), { status });
    }),
  );
  return sent;
}

const read = (id: string, cookie = 'myweli_pro_at=access; myweli_pro_rt=refresh') =>
  GET(new NextRequest(`http://localhost/api/pro/appointments/${id}`, { headers: { cookie } }), {
    params: { id },
  });

afterEach(() => vi.unstubAllGlobals());

describe('GET /api/pro/appointments/[id]', () => {
  it('asks the API for that booking with the Pro session, and no cache keeps it', async () => {
    const sent = api(200, BOOKING);
    const res = await read('a1');
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual(BOOKING);
    expect(res.headers.get('cache-control')).toBe('private, no-store');
    expect(sent).toHaveLength(1);
    expect(new URL(sent[0].url, 'http://api').pathname).toBe('/appointments/a1');
    expect(sent[0].method).toBe('GET');
    expect(sent[0].auth).toBe('Bearer access');
  });

  it('says which salon is open, so another one’s booking is refused and no number is sent for it', async () => {
    const sent = api(403, { error: 'forbidden' });
    await read('a1', 'myweli_pro_at=access; myweli_pro_rt=refresh; myweli_pro_salon=p2');
    expect(new URL(sent[0].url, 'http://api').searchParams.get('salonId')).toBe('p2');
  });

  it('an id cannot leave its place in the path', async () => {
    const sent = api(404, { error: 'not_found' });
    await read('../me/provider');
    expect(new URL(sent[0].url, 'http://api').pathname).toBe('/appointments/..%2Fme%2Fprovider');
  });

  it('a refusal keeps its status, so the page can tell it apart', async () => {
    api(403, { error: 'forbidden' });
    const res = await read('a1');
    expect(res.status).toBe(403);
    expect(await res.json()).toEqual({ error: 'forbidden' });
  });

  it('no Pro session: 401, and the API is not asked', async () => {
    const sent = api(200, BOOKING);
    expect((await read('a1', 'myweli_web_at=client; myweli_web_rt=r')).status).toBe(401);
    expect(sent).toHaveLength(0);
  });
});
