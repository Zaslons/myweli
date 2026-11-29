import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import {
  TaxonomyLandingView,
  taxonomyMetadata,
} from '../../components/landing/TaxonomyLandingView';
import {
  ProviderView,
  providerMetadata,
} from '../../components/provider/ProviderView';
import { countryName, getLocalityTree } from '../../lib/api/localities';
import {
  getProviderBySlug,
  getPublicReviewSummary,
} from '../../lib/api/providers';
import { parseFlatLanding } from '../../lib/landing';
import { parseFlatServiceLanding } from '../../lib/service-landing';
import { staticSalonSlugs } from '../../lib/salon-fallback';
import { resolveTaxonomyRoot, taxonomyRootSlugs } from '../../lib/taxonomy';


// **300, not 3600, since PR1d.** Decision C closes the API to a salon that is
// `draft` or `suspended`, but an already-generated page keeps serving from the
// ISR cache until its window expires — T51's promise defeated by a stale file.
// Five minutes bounds it; on-demand revalidation on the four write sites is its
// own slice. Note the asymmetry: `[slug]/reserver` is `force-dynamic`, so the
// FUNNEL closes instantly and only the marketing page lags.
//
// It also bounded a defect nobody had written down: `getProviderBySlug`
// collapsed 5xx and network failures into `null` too, so a 30-second backend
// blip cached a 404 for a LIVE salon for the whole window (§9). Since B9.11
// only a real 404 is `null`; any other failure throws and Next keeps the last
// good page (`lib/api/public-read.ts`, hygiene-batch9.md §2.10).
export const revalidate = 300;
// **false, and that is the 404 fix.** An unknown slug then never enters this
// route, so Next serves the prerendered 404 — 311 characters of real HTML —
// instead of the 44-character `__next_error__` shell a request-time
// `notFound()` produces. Measured; see served-html.spec.ts for what was ruled
// out.
//
// It also means a salon that becomes public after the last build is not in
// this route until the next one. The backend fires a Vercel deploy hook on
// every transition that changes the public set (backend-web-rebuild-hook.md
// §2), and the build takes minutes: measured 2026-11-25, still 404 2 min 42 s
// after the hook, 200 at 4 min 46 s, while search already listed the salon.
// `middleware.ts` serves such a salon live in the meantime, at this same
// address (web-salon-page-live-fallback.md). Until 2026-08-25 this comment
// credited "admin KYC approval", which fires nothing and never did: KYC does
// not change the listable set.
export const dynamicParams = false;

/// Single-segment space (multi-pays MP3): taxonomy ROOT (/coiffure, /tresses
/// — safe first: the backend reserves these slugs, no salon can own one) →
/// provider → LEGACY flat landing (coiffure-cocody) permanently redirected
/// (308 ≡ 301 for SEO) to its nested home → 404. Prebuilds provider slugs +
/// the 18 roots; others render on demand.
///
/// **The salons come from the prebuild's one read, not from the API here**
/// (`staticSalonSlugs`, web-salon-page-live-fallback.md §3.1): `middleware.ts`
/// passes a slug in that same list without asking the API, so the page and the
/// middleware must hold one list. Two reads seconds apart could disagree, and
/// a salon the middleware believes built but the page did not build would get
/// the old 404 with no fallback.
export async function generateStaticParams() {
  return [...new Set([...staticSalonSlugs(), ...taxonomyRootSlugs()])].map(
    (slug) => ({ slug }),
  );
}


export async function generateMetadata({
  params,
}: {
  params: { slug: string };
}): Promise<Metadata> {
  const root = resolveTaxonomyRoot(params.slug);
  if (root) {
    return taxonomyMetadata({ level: 'root', root, tree: await getLocalityTree() });
  }
  const provider = await getProviderBySlug(params.slug);
  if (provider) {
    const tree = await getLocalityTree();
    return providerMetadata(
      provider,
      params.slug,
      countryName(tree, provider.countryCode),
    );
  }
  return { title: 'Page introuvable' };
}

export default async function SlugPage({
  params,
}: {
  params: { slug: string };
}) {
  const root = resolveTaxonomyRoot(params.slug);
  if (root) {
    const tree = await getLocalityTree();
    return <TaxonomyLandingView level="root" root={root} tree={tree} />;
  }

  const provider = await getProviderBySlug(params.slug);
  if (provider) {
    const [tree, reviewSummary] = await Promise.all([
      getLocalityTree(),
      // Fails open: no summary is no bars, never a page that cannot build.
      getPublicReviewSummary(provider.id),
    ]);
    return (
      <ProviderView
        provider={provider}
        slug={params.slug}
        countryName={countryName(tree, provider.countryCode)}
        reviewSummary={reviewSummary}
      />
    );
  }

  // Unreachable with the params closed — an unlisted slug never gets here, and
  // the legacy flat landings now 308 from `next.config.mjs` before routing.
  // Kept as a belt-and-braces refusal rather than a silent fallthrough.
  notFound();
}
