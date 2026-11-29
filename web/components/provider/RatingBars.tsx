import type { ReviewStats } from '../../lib/pro/reviews';

/// The 5 → 1 split of a salon's reviews — MyWeli Pro's « Avis » card and the
/// salon page's « Avis » draw the same bars (docs/design/salon-team-and-
/// reviews.md §2.7; the app's `ReviewSummaryCard`). Taken out of `AvisClient`
/// as it was: 14 rem beside the average, else a line of its own.
///
/// **14 rem, not `min-w-56`:** `min-w-56` was 448 px at a 32 px root, and the
/// page scrolled sideways (web-report-rows-doubled-text.md §3.3). No `min-w-0`
/// needed: a flex item's automatic minimum is the smaller of its width and its
/// content's, about 128 px here. Not `flex-1`: its 0 % basis would never send
/// the list to its own line.
export function RatingBars({ stats }: { stats: ReviewStats }) {
  return (
    <dl className="w-56 grow">
      {stats.distribution.map((d) => (
        <div key={d.rating} className="flex items-center gap-s py-xs">
          {/* Read once, as « 5 étoiles, 12 avis » (§2.9): the bar carries
              both, by its name and its value text; the « 5 ★ » and the count
              drawn beside it are not read again (the build's review #7). */}
          <dt
            aria-hidden="true"
            className="w-8 shrink-0 text-bodyMedium text-textSecondary"
          >
            {d.rating} ★
          </dt>
          <dd className="flex flex-1 items-center gap-s">
            <div
              className="h-2 flex-1 overflow-hidden rounded-pill bg-surface"
              role="progressbar"
              aria-label={`${d.rating} étoiles`}
              aria-valuenow={d.count}
              aria-valuetext={`${d.count} avis`}
              aria-valuemin={0}
              aria-valuemax={stats.count}
            >
              <div
                className="h-full rounded-pill bg-primary"
                style={{ width: `${d.pct}%` }}
              />
            </div>
            <span
              aria-hidden="true"
              className="w-6 shrink-0 text-right text-bodyMedium text-textSecondary"
            >
              {d.count}
            </span>
          </dd>
        </div>
      ))}
    </dl>
  );
}
