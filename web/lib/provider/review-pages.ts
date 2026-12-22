import { send } from '../api/network';
import type { Review } from '../api/providers';

/// Reviews per « Afficher plus d’avis » page on a salon's page — the same ten
/// the salon read embeds, so page 2 is the 11th onward
/// (docs/design/salon-team-and-reviews.md §2.7).
export const AVIS_PAGE_SIZE = 10;

/// What one more page answered (the browser side of `/api/avis`).
export type MoreReviews =
  | { kind: 'page'; items: Review[]; total: number }
  | { kind: 'gone' }
  | { kind: 'failed' };

/// Asks `/api/avis` for [page] of [salonId]'s reviews. Never throws: no
/// answer, a refusal, or a body that does not read is `failed`; a 404 is
/// `gone` (the salon is no longer public).
export async function fetchMoreReviews(
  salonId: string,
  page: number,
): Promise<MoreReviews> {
  try {
    const r = await send(
      `/api/avis?${new URLSearchParams({ salon: salonId, page: String(page) })}`,
    );
    if (r.status === 404) return { kind: 'gone' };
    if (!r.ok) return { kind: 'failed' };
    const body = (await r.json()) as { items?: unknown; total?: unknown };
    if (!Array.isArray(body.items) || typeof body.total !== 'number') {
      return { kind: 'failed' };
    }
    return { kind: 'page', items: body.items as Review[], total: body.total };
  } catch {
    return { kind: 'failed' };
  }
}

/// [shown] then [more], each review once — a review written between two
/// reads pushes the list down by one (§2.8).
export function appendReviews(shown: Review[], more: Review[]): Review[] {
  const seen = new Set(shown.map((r) => r.id));
  return [...shown, ...more.filter((r) => !seen.has(r.id) && seen.add(r.id))];
}
