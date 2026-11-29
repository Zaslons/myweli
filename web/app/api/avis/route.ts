import { type NextRequest, NextResponse } from 'next/server';
import { lostBodyIsBadGateway } from '../../../lib/bff';
import { SALON_ID_PATTERN } from '../../../lib/pro/notifications';
import { AVIS_PAGE_SIZE } from '../../../lib/provider/review-pages';
import { apiBase } from '../../../lib/server-api';

/// BFF: one more page of a salon's reviews for « Afficher plus d’avis » on its
/// page (docs/design/salon-team-and-reviews.md §2.7, A5w) — a same-origin
/// proxy of the public `GET /providers/{id}/reviews`, because the browser never
/// calls the API host (lib/api/client.ts). Named after what it serves:
/// `app/api/providers` must not exist (`no-public-provider-read.test.ts`).
///
/// - **The salon id goes into the API's path,** so it is checked first
///   (`SALON_ID_PATTERN`): `..` survives `encodeURIComponent`, and `fetch`
///   would normalise `/providers/../…` into another route. 400 otherwise.
/// - **It forwards the page and nothing else,** and fixes the page size itself
///   at 10: page 2 starts at the 11th review, after the ten the salon read
///   embeds, in the same order (A5-api).
/// - **A 404 passes through** (the salon stopped being public, Decision C):
///   the page says so instead of offering « Réessayer » forever.
/// - **A lost 2xx body is 502,** never a 200 `{}` that reads as no reviews
///   (docs/design/export-unreadable-200.md §7), as `/api/recherche` does.
/// - It sends no cookie.
export async function GET(req: NextRequest) {
  const src = req.nextUrl.searchParams;
  const salon = src.get('salon') ?? '';
  if (!SALON_ID_PATTERN.test(salon)) {
    return NextResponse.json({ error: 'invalid_input' }, { status: 400 });
  }
  const raw = src.get('page') ?? '';
  const page = /^[1-9][0-9]{0,3}$/.test(raw) ? raw : '1';
  const qs = new URLSearchParams({ page, pageSize: String(AVIS_PAGE_SIZE) });

  const r = await fetch(`${apiBase}/providers/${salon}/reviews?${qs.toString()}`, {
    cache: 'no-store',
  });
  const body: unknown = await r.json().catch(() => undefined);
  if (body === undefined) {
    if (lostBodyIsBadGateway(r, {})) {
      return NextResponse.json({ error: 'bad_gateway' }, { status: 502 });
    }
    return NextResponse.json({}, { status: r.status });
  }
  return NextResponse.json(body, { status: r.status });
}
