import type { Provider } from '../api/providers';
import { artistDoesAnyService } from '../booking/state';

/// One person of « Équipe », as the salon page's client component receives it
/// (docs/design/salon-team-and-reviews.md §2.2, §2.7). Worked out on the
/// SERVER, in `ProviderView`: handing the whole `Provider` to a client
/// component put every service, description, hour, photo and embedded review
/// into each salon page's RSC payload a second time, and the booking rules
/// into its JavaScript (the build's review #4).
export type TeamRow = {
  id: string;
  name: string;
  specialization: string | null;
  /// An https photo, or null: `asset:` seeds and the CSP's `img-src` leave
  /// nothing else drawable (as `ProviderCard`'s `httpsOrNull`).
  imageUrl: string | null;
  rating: number;
  reviewCount: number;
  /// The funnel with this person chosen, or null: in the owner's « Aperçu »,
  /// or for a person who does no active service.
  href: string | null;
};

export function teamRows(p: Provider, slug: string, preview: boolean): TeamRow[] {
  return (p.artists ?? []).map((a) => ({
    id: a.id,
    name: a.name,
    specialization: a.specialization?.trim() || null,
    imageUrl: a.imageUrl && a.imageUrl.startsWith('https://') ? a.imageUrl : null,
    rating: a.rating ?? 0,
    reviewCount: a.reviewCount ?? 0,
    href:
      preview || !artistDoesAnyService(p, a.id)
        ? null
        : `/${slug}/reserver?${new URLSearchParams({ artist: a.id })}`,
  }));
}
