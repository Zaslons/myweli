'use client';

import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import { ratingFr } from '../Rating';
import { Button, buttonClasses } from '../Button';
import type { TeamRow } from '../../lib/provider/team';

/// Up to this many people are all shown; from one more, the first
/// [TEAM_SHOWN_BEFORE_MORE] and « Voir toute l’équipe (N) »: no button that
/// hides one (docs/design/salon-team-and-reviews.md §2.2, §2.7).
export const TEAM_SHOWN_WHOLE = 6;
export const TEAM_SHOWN_BEFORE_MORE = 5;

/// « Équipe » on the salon page (A5w; the app's `SalonTeamSection`): who works
/// there, each person leading to the booking with them chosen
/// (`/{slug}/reserver?artist=…`, the funnel's own prefill).
///
/// The rows are worked out on the server (`teamRows`, lib/provider/team.ts):
/// this client component only folds them.
///
/// - **Photo or initial** — and the initial when a photo fails; name,
///   specialty, and their rating only from one review: at 0 a « Nouveau »
///   would call a ten-year stylist new.
/// - **Nothing is clipped.** The app cuts a long name after two lines (§2.8);
///   here the name and specialty wrap and the row grows. In the « Aperçu », and
///   on a row without a link, the visible text is their only copy, so an
///   ellipsis would lose it (WEB-SYSTEM §9, WCAG 1.4.10).
/// - **« Réserver »** is a link whose accessible name says who it books with,
///   their specialty and rating (§2.10; WCAG 2.4.4: a list of links all
///   reading « Réserver » cannot be told apart).
/// - **No link** for a person who does no active service, nor in the owner's
///   « Aperçu ».
/// - **Seven or more:** five, then « Voir toute l’équipe (N) »; it opens the
///   rest in place and the focus goes to the sixth person.
export function TeamSection({ rows }: { rows: TeamRow[] }) {
  const [expanded, setExpanded] = useState(false);
  const firstRevealed = useRef<HTMLLIElement>(null);
  const moved = useRef(false);

  useEffect(() => {
    if (expanded && moved.current) {
      moved.current = false;
      firstRevealed.current?.focus();
    }
  }, [expanded]);

  if (rows.length === 0) return null;
  const folds = rows.length > TEAM_SHOWN_WHOLE && !expanded;
  const shown = folds ? rows.slice(0, TEAM_SHOWN_BEFORE_MORE) : rows;

  return (
    <section className="px-m py-l">
      <h2 className="text-titleLarge font-semibold text-textPrimary">Équipe</h2>
      <ul className="mt-m divide-y divide-divider">
        {shown.map((row, i) => (
          <li
            key={row.id}
            ref={i === TEAM_SHOWN_BEFORE_MORE ? firstRevealed : undefined}
            tabIndex={i === TEAM_SHOWN_BEFORE_MORE ? -1 : undefined}
            className="flex flex-wrap items-center gap-m py-s"
          >
            <TeamMember row={row} />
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
          Voir toute l’équipe ({rows.length})
        </Button>
      ) : null}
    </section>
  );
}

/// « 4,8 sur 5, 13 avis » — spoken, beside the visible « ★ 4,8 (13 avis) ».
function ratingWords(row: TeamRow): string | null {
  return row.reviewCount > 0
    ? `note ${ratingFr(row.rating)} sur 5, ${row.reviewCount} avis`
    : null;
}

function TeamMember({ row }: { row: TeamRow }) {
  // A photo that fails falls back to the initial (§2.2, §2.8).
  const [broken, setBroken] = useState(false);
  const initial = row.name.trim().slice(0, 1).toUpperCase() || '?';
  const spoken = [row.specialization, ratingWords(row)].filter(Boolean).join(', ');
  return (
    <>
      {row.imageUrl && !broken ? (
        // User content (the salon's upload) — a plain img, as review photos.
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={row.imageUrl}
          alt=""
          className="h-12 w-12 shrink-0 rounded-pill object-cover"
          loading="lazy"
          onError={() => setBroken(true)}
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
        <span className="block break-words font-medium text-textPrimary">
          {row.name}
        </span>
        {row.specialization ? (
          <span className="block break-words text-bodyMedium text-textSecondary">
            {row.specialization}
          </span>
        ) : null}
        {row.reviewCount > 0 ? (
          <span className="block text-bodyMedium text-textSecondary">
            <span className="sr-only">Note </span>
            <span aria-hidden="true">★</span> {ratingFr(row.rating)} ({row.reviewCount}{' '}
            avis)
          </span>
        ) : null}
      </span>
      {row.href ? (
        <Link href={row.href} className={`${buttonClasses('text')} shrink-0`}>
          Réserver
          <span className="sr-only">
            {' '}
            avec {row.name}
            {spoken ? `, ${spoken}` : ''}
          </span>
        </Link>
      ) : null}
    </>
  );
}
