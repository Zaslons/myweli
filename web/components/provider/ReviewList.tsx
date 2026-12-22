'use client';

import { useEffect, useRef, useState } from 'react';
import { Chip } from '../Chip';
import { Rating } from '../Rating';
import { writeFailureMessage } from '../../lib/api/network';
import { focusOnMount } from '../../lib/focusOnMount';
import type { Review, ReviewSummary } from '../../lib/api/providers';
import { statsFromSummary } from '../../lib/pro/reviews';
import {
  AVIS_PAGE_SIZE,
  appendReviews,
  fetchMoreReviews,
} from '../../lib/provider/review-pages';
import { RatingBars } from './RatingBars';
import { reportReview } from '../../lib/account/review-photos';
import { formatDateFr } from '../../lib/format';
import { Button } from '../Button';
import { Lightbox } from '../Lightbox';

/// Public review list (parity 2.13/2.14): photo thumbnails + a fullscreen
/// lightbox, and the consumer « Signaler » action (FR-REV-005 — anonymous
/// visitors get a login prompt; the endpoint is idempotent per reporter).
///
/// **Every review, not the ten the salon read embeds** (A5w, docs/design/
/// salon-team-and-reviews.md §2.7): « Afficher plus d’avis » reads the next
/// ten through `/api/avis`, in place — on a computer the booking panel stays
/// beside the reviews. The WHOLE salon's split (A5-api's `summary`) draws the
/// bars when the page has it. Each review says who did it (« avec … ») and
/// that it follows a real booking, as the app does (FR-REV-002/003).
export function ReviewList({
  reviews,
  rating,
  reviewCount,
  slug,
  tz,
  providerId,
  summary = null,
  preview = false,
}: {
  reviews: Review[];
  rating: number;
  reviewCount: number;
  slug: string;
  /// The salon's timezone (multi-pays MP3) — review dates in SALON time.
  tz?: string | null;
  /// For « Afficher plus d’avis »; absent, the list is what was embedded.
  providerId?: string;
  /// The whole salon's card, read with the page; null = no bars.
  summary?: ReviewSummary | null;
  /// The owner's « Aperçu »: no « Afficher plus » (a draft salon's public list
  /// is a 404).
  preview?: boolean;
}) {
  const [lightbox, setLightbox] = useState<string | null>(null);
  const [shown, setShown] = useState<Review[]>(reviews);
  const [total, setTotal] = useState<number>(summary?.count ?? reviewCount);
  // The page after what is already shown: the embedded ten are page 1 at size
  // 10 (A5-api's order ends on the id), and a read that embeds none — the
  // owner's « Aperçu » of a live salon — starts at page 1. The build's review
  // #1: a fixed page 2 skipped the first ten there.
  const [nextPage, setNextPage] = useState(
    Math.floor(reviews.length / AVIS_PAGE_SIZE) + 1,
  );
  // A page shorter than a page is the last one, whatever `total` says: a
  // count newer than the list (the ISR window, two caches) would otherwise
  // keep the button for good (the build's review #1).
  const [done, setDone] = useState(false);
  const [more, setMore] = useState<'idle' | 'loading' | 'failed' | 'gone'>(
    'idle',
  );
  const [status, setStatus] = useState('');
  // Where the focus lands after a read, and a counter so the same target
  // twice still lands (the build's review #2).
  const [landing, setLanding] = useState<{
    n: number;
    to: 'new' | 'button' | 'gone' | null;
    id?: string;
  }>({ n: 0, to: null });
  const moreButton = useRef<HTMLButtonElement>(null);
  const goneLine = useRef<HTMLParagraphElement>(null);
  const items = useRef(new Map<string, HTMLLIElement>());

  // After a read the keyboard continues where it makes sense — the first new
  // review, the button (« Réessayer », or nothing new), the salon-gone
  // sentence — but only if the person
  // has not moved the focus meanwhile: it is on the button, or on the page
  // because the busy button let it go (A4w's rule, RechercheClient.tsx).
  useEffect(() => {
    if (landing.to == null) return;
    const target =
      landing.to === 'new'
        ? (items.current.get(landing.id ?? '') ?? null)
        : landing.to === 'button'
          ? moreButton.current
          : goneLine.current;
    const active = document.activeElement;
    if (
      target &&
      (!active || active === document.body || active === moreButton.current)
    ) {
      target.focus();
    }
  }, [landing]);

  async function loadMore() {
    if (!providerId || more === 'loading') return;
    setMore('loading');
    const r = await fetchMoreReviews(providerId, nextPage);
    if (r.kind === 'gone') {
      setMore('gone');
      // The live region exists already, so this is heard (WEB-SYSTEM §7).
      setStatus('Ce salon n’est plus disponible sur MyWeli.');
      setLanding((l) => ({ n: l.n + 1, to: 'gone' }));
      return;
    }
    if (r.kind === 'failed') {
      setMore('failed');
      setLanding((l) => ({ n: l.n + 1, to: 'button' }));
      return;
    }
    const merged = appendReviews(shown, r.items);
    const added = merged.length - shown.length;
    setShown(merged);
    setTotal(r.total);
    setNextPage((n) => n + 1);
    if (r.items.length < AVIS_PAGE_SIZE) setDone(true);
    setMore('idle');
    setStatus(
      added > 0
        ? `${added} avis de plus, ${merged.length} sur ${r.total}`
        : `Aucun avis de plus, ${merged.length} sur ${r.total}`,
    );
    // Nothing new (a page of repeats): back on the button, if it is still
    // there, rather than on the page the busy button let it go to.
    setLanding((l) =>
      added > 0
        ? { n: l.n + 1, to: 'new', id: merged[shown.length].id }
        : { n: l.n + 1, to: 'button' },
    );
  }

  // The newest figure wins (§2.8): the heading follows the list's `total`.
  const count = total;
  if (count === 0 && shown.length === 0) return null;
  const hasMore =
    !preview && providerId != null && !done && shown.length < total;
  return (
    <section className="px-m py-l">
      <h2 className="text-titleLarge font-semibold text-textPrimary">
        Avis ({count})
      </h2>
      <p className="mt-xs text-bodyMedium text-textSecondary">
        <Rating value={summary?.average ?? rating} suffix="sur 5" />
      </p>
      {summary ? (
        <div className="mt-s flex">
          <RatingBars stats={statsFromSummary(summary)} />
        </div>
      ) : null}
      <ul className="mt-m space-y-m">
        {shown.map((r) => (
          <li
            key={r.id}
            ref={(el) => {
              if (el) items.current.set(r.id, el);
              else items.current.delete(r.id);
            }}
            tabIndex={-1}
            className="rounded-lg bg-secondary p-m"
          >
            <div className="flex flex-wrap items-center justify-between gap-s">
              <span className="flex flex-wrap items-center gap-s">
                <span className="font-medium text-textPrimary">{r.userName}</span>
                {r.verified ? (
                  <Chip variant="tinted" tint="success">
                    Réservation vérifiée
                  </Chip>
                ) : null}
              </span>
              <span className="text-bodyMedium text-textTertiary"><span aria-hidden="true">★</span> {r.rating}</span>
            </div>
            {r.artistName ? (
              <p className="mt-xs text-bodyMedium text-textTertiary">
                avec {r.artistName}
              </p>
            ) : null}
            {r.text ? (
              <p className="mt-xs max-w-content text-bodyLarge text-textSecondary">{r.text}</p>
            ) : null}
            {r.photoUrls && r.photoUrls.length > 0 ? (
              <div className="mt-s flex gap-s overflow-x-auto">
                {r.photoUrls.map((url) => (
                  <button
                    key={url}
                    type="button"
                    onClick={() => setLightbox(url)}
                    aria-label="Agrandir la photo"
                    className="shrink-0"
                  >
                    {/* User content — plain img (no domain allowlist). */}
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img
                      src={url}
                      alt="Pièce jointe de l’avis"
                      className="h-16 w-16 rounded-lg object-cover"
                      loading="lazy"
                    />
                  </button>
                ))}
              </div>
            ) : null}
            {/* Wraps, so an open « Signaler » form that cannot sit beside the
                date takes a line of its own, at the right (`ml-auto` below),
                rather than squeezing the date or widening the page
                (docs/design/web-report-rows-doubled-text.md §3.2). */}
            <div className="mt-xs flex flex-wrap items-center justify-between gap-x-m gap-y-xs">
              <p className="text-bodySmall text-textTertiary">
                {formatDateFr(r.createdAt, tz ?? undefined)}
              </p>
              <ReportAction reviewId={r.id} slug={slug} />
            </div>
          </li>
        ))}
      </ul>

      {/* Present before its text, so the first « … de plus » is read (A4w). */}
      <p role="status" aria-live="polite" className="sr-only">
        {status}
      </p>
      {more === 'gone' ? (
        <p
          ref={goneLine}
          tabIndex={-1}
          className="mt-m text-bodyMedium text-textSecondary"
        >
          Ce salon n’est plus disponible sur MyWeli.
        </p>
      ) : hasMore ? (
        <div className="mt-m">
          {more === 'failed' ? (
            <p role="alert" className="mb-s text-bodyMedium text-error">
              Impossible d’afficher la suite.
            </p>
          ) : null}
          <Button
            ref={moreButton}
            variant="secondary"
            className="w-full"
            isLoading={more === 'loading'}
            onClick={loadMore}
          >
            {more === 'failed' ? 'Réessayer' : 'Afficher plus d’avis'}
          </Button>
        </div>
      ) : null}

      {lightbox ? (
        <Lightbox
          url={lightbox}
          label="Photo de l’avis"
          onClose={() => setLightbox(null)}
        />
      ) : null}
    </section>
  );
}

/// « Signaler » — inline optional-reason form; 401 → login prompt.
function ReportAction({ reviewId, slug }: { reviewId: string; slug: string }) {
  const [open, setOpen] = useState(false);
  const [reason, setReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [state, setState] = useState<'idle' | 'done' | 'auth'>('idle');
  const [error, setError] = useState<string | null>(null);

  async function send() {
    setBusy(true);
    const r = await reportReview(reviewId, reason);
    setBusy(false);
    if (r.ok) {
      setState('done');
      setOpen(false);
      return;
    }
    if (r.status === 401) {
      setState('auth');
      return;
    }
    setError(writeFailureMessage(r.status, 'Le signalement a échoué. Réessayez.'));
  }

  if (state === 'done') {
    return (
      <p ref={focusOnMount} tabIndex={-1} className="text-bodySmall text-textSecondary">
        Merci. Notre équipe va examiner cet avis.
      </p>
    );
  }

  return (
    <div className="ml-auto text-right">
      {!open ? (
        <button
          type="button"
          onClick={() => setOpen(true)}
          className="-my-sm inline-flex min-h-12 items-center text-bodySmall text-textTertiary underline"
        >
          Signaler
        </button>
      ) : (
        <div className="mt-xs w-full rounded-lg bg-surface p-s text-left">
          <input
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            maxLength={500}
            placeholder="Raison (optionnel)"
            aria-label="Raison du signalement"
            className="min-h-12 w-full rounded-control border border-primary bg-secondary px-s py-xs text-bodyLarge text-textPrimary focus:border-borderFocus focus:ring-1 focus:ring-borderFocus"
          />
          {/* Wraps (WEB-SYSTEM §9 rule 1): two buttons wider than the row
              go one under the other, at the right. */}
          <div className="mt-s flex flex-wrap justify-end gap-s">
            <Button variant="secondary" onClick={() => setOpen(false)}>
              Annuler
            </Button>
            <Button disabled={busy} onClick={send}>
              Signaler
            </Button>
          </div>
        </div>
      )}
      {state === 'auth' ? (
        <p role="alert" className="mt-xs text-bodySmall text-textSecondary">
          <a href={`/connexion?returnTo=/${slug}`} className="underline">
            Connectez-vous
          </a>{' '}
          pour signaler cet avis.
        </p>
      ) : error ? (
        <p role="alert" className="mt-xs text-bodySmall text-error">
          {error}
        </p>
      ) : null}
    </div>
  );
}
