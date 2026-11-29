'use client';

import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import type { Artist, Provider } from '../../lib/api/providers';
import { artistDoesAnyService } from '../../lib/booking/state';
import { Button, buttonClasses } from '../Button';
import { Rating } from '../Rating';

/// Up to this many people are all shown; from one more, the first
/// [TEAM_SHOWN_BEFORE_MORE] and « Voir toute l’équipe (N) »: no button that
/// hides one (docs/design/salon-team-and-reviews.md §2.2, §2.7).
export const TEAM_SHOWN_WHOLE = 6;
export const TEAM_SHOWN_BEFORE_MORE = 5;

/// « Équipe » on the salon page (A5w; the app's `SalonTeamSection`): who works
/// there, each person leading to the booking with them chosen
/// (`/{slug}/reserver?artist=…`, the funnel's own prefill).
///
/// - **Photo or initial,** name, specialty, and their rating only from one
///   review: at 0 a « Nouveau » would call a ten-year stylist new.
/// - **« Réserver »** is a link whose accessible name says who it books with
///   (WCAG 2.4.4: a list of links all reading « Réserver » cannot be told
///   apart).
/// - **No link** for a person who does no active service (their booking would
///   open a funnel where nothing can be ticked), nor in the owner's « Aperçu »,
///   where booking is off.
/// - **Seven or more:** five, then « Voir toute l’équipe (N) »; it opens the
///   rest in place and the focus goes to the sixth person.
export function TeamSection({
  provider,
  slug,
  preview = false,
}: {
  provider: Provider;
  slug: string;
  preview?: boolean;
}) {
  const artists = provider.artists ?? [];
  const [expanded, setExpanded] = useState(false);
  const firstRevealed = useRef<HTMLLIElement>(null);
  const moved = useRef(false);

  useEffect(() => {
    if (expanded && moved.current) {
      moved.current = false;
      firstRevealed.current?.focus();
    }
  }, [expanded]);

  if (artists.length === 0) return null;
  const folds = artists.length > TEAM_SHOWN_WHOLE && !expanded;
  const shown = folds ? artists.slice(0, TEAM_SHOWN_BEFORE_MORE) : artists;

  return (
    <section className="px-m py-l">
      <h2 className="text-titleLarge font-semibold text-textPrimary">Équipe</h2>
      <ul className="mt-m divide-y divide-divider">
        {shown.map((a, i) => (
          <li
            key={a.id}
            ref={i === TEAM_SHOWN_BEFORE_MORE ? firstRevealed : undefined}
            tabIndex={i === TEAM_SHOWN_BEFORE_MORE ? -1 : undefined}
            className="flex flex-wrap items-center gap-m py-s"
          >
            <TeamMember
              artist={a}
              href={
                preview || !artistDoesAnyService(provider, a.id)
                  ? null
                  : `/${slug}/reserver?${new URLSearchParams({ artist: a.id })}`
              }
            />
          </li>
        ))}
      </ul>
      {folds ? (
        <Button
          variant="secondary"
          className="mt-s w-full"
          onClick={() => {
            moved.current = true;
            setExpanded(true);
          }}
        >
          Voir toute l’équipe ({artists.length})
        </Button>
      ) : null}
    </section>
  );
}

function TeamMember({ artist, href }: { artist: Artist; href: string | null }) {
  const reviews = artist.reviewCount ?? 0;
  const initial = artist.name.trim().slice(0, 1).toUpperCase() || '?';
  return (
    <>
      {artist.imageUrl ? (
        // User content (the salon's upload) — a plain img, as review photos.
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={artist.imageUrl}
          alt=""
          className="h-12 w-12 shrink-0 rounded-pill object-cover"
          loading="lazy"
        />
      ) : (
        <span
          aria-hidden="true"
          className="flex h-12 w-12 shrink-0 items-center justify-center rounded-pill bg-surface font-medium text-textSecondary"
        >
          {initial}
        </span>
      )}
      <span className="min-w-0 flex-1">
        <span className="block font-medium text-textPrimary">{artist.name}</span>
        {artist.specialization ? (
          <span className="block text-bodyMedium text-textSecondary">
            {artist.specialization}
          </span>
        ) : null}
        {reviews > 0 ? (
          <span className="block text-bodyMedium text-textSecondary">
            <Rating value={artist.rating ?? 0} count={reviews} />
          </span>
        ) : null}
      </span>
      {href ? (
        <Link href={href} className={`${buttonClasses('text')} shrink-0`}>
          Réserver<span className="sr-only"> avec {artist.name}</span>
        </Link>
      ) : null}
    </>
  );
}
