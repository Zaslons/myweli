import { expect, test, type Page } from '@playwright/test';

import { signInConsumer, signInPro } from './_auth';
import { asUnaskedBrowser } from './_push';
import { serveStubImages } from './_pixel';
import { priceRange } from '../../lib/format';

/// B2b — the type scale must not overflow anything (WEB-SYSTEM §3).
///
/// Why this file exists: B2b deliberately makes text wider (it mirrors the app's
/// `letterSpacing`, which the web never had) and grows 51 headings to 22px. French
/// copy is long and at 375px there is nowhere for it to go. The unit suite asserts
/// roles and text, never geometry; there is no screenshot harness on web.
///
/// **BE HONEST ABOUT WHAT THIS CATCHES.** I mutation-tested it: cranking
/// `bodyMedium`'s tracking from 0.25px to **6px** does NOT make it fail — because
/// text *wraps*. A wider string takes more lines; it does not overflow. So this
/// cannot see tracking, and that is the finding, not a gap: extra tracking reflows,
/// and reflow is not a bug.
///
/// What it does catch is the class of bug that *is* a bug — an element wide enough
/// to push the page sideways (a `nowrap` heading, a fixed-width chrome element that
/// stopped fitting). That is a real failure mode for the 18→22px sidebar wordmark
/// and the hero, so the guard is worth its seconds.
///
/// The journal test below is the one that bites hardest: it asserts an exact
/// computed line-height, and it goes red the moment `leading-tight` stops winning.

test.use({ viewport: { width: 375, height: 812 } });

/// B9 — a route this file measures. `auth` and `setup` are what turned the
/// authed pages from hand-written exceptions into matrix entries.
///
/// **The exceptions are why the gate was blind.** Before B9 this file had
/// `PUBLIC_ROUTES` plus two bespoke `test()`s that each re-implemented the
/// login. One of them stood on `/pro/rendez-vous` — the page carrying the first
/// of five tab strips — and asserted a computed `line-height` and nothing else.
/// Both registers recorded the reason as "it runs `PUBLIC_ROUTES` only"; the
/// truth was worse, because the gate was already there.
type Route = {
  name: string;
  url: string;
  /// The vacuity guard AND the "page rendered" signal — see the loop below.
  anchor: string | RegExp;
  /// Overrides the heading lookup when the heading is NOT proof the content
  /// rendered. `/mon-compte` is the case that forced this: its `<h1>Mon
  /// compte</h1>` lives in the SERVER page shell (`app/mon-compte/page.tsx:13`),
  /// outside `AccountClient` — which returns `SkeletonRows` while loading and
  /// `ErrorState` on failure. The heading survives both, so anchoring on it
  /// would let this subject scan a page with no tabs on it and report clean.
  /// That is the exact vacuity this file's own header memorialises about the
  /// 404 page, and the adversarial review caught B9 reintroducing it.
  ready?: (page: Page) => ReturnType<Page['getByRole']>;
  auth?: 'pro' | 'consumer';
  /// Reaches state the URL cannot. Strip #2 lives behind a « Liste » click:
  /// `RendezVousClient`'s default view is `journal`, so a test that merely
  /// loads the page never renders the tabs it is there to measure.
  setup?: (page: Page) => Promise<void>;
  /// Before the sign-in's first navigation — init scripts
  /// (`asUnaskedBrowser`, docs/design/web-pro-browser-push.md).
  init?: (page: Page) => Promise<void>;
  /// What the five generic checks cannot see on this route, asserted before
  /// them. They find what spills, what is cut off and what is truncated — never
  /// how many lines a string took, and never how far apart two controls ended
  /// up — because a layout that wraps is, to them, a layout that succeeded. A
  /// route whose risk is one of those two measures it here.
  measure?: (page: Page) => Promise<void>;
};

const PUBLIC_ROUTES: [name: string, url: string, anchor: string | RegExp][] = [
  ['the marketing home — all 15 of the h2s that grew 20 → 22px live here', '/', /Réservez beauté/],
  ['discovery', '/recherche?commune=Cocody', /Salons à Cocody/],
  // web-swiss-cards.md §8: every form a card can take, in a row. A long name wraps now,
  // so there is no declared loss left to protect this matrix from.
  ['discovery with every kind of card', '/recherche?q=vitrine', /Recherche : vitrine/],
  ['a root landing — the ruled index of cities', '/coiffure', /Coiffure en Côte d.Ivoire/],
  ['an area landing — one tile, chips and crumbs', '/coiffure/abidjan/cocody', 'Coiffure à Cocody'],
  ['an area landing with every kind of tile', '/coiffure/abidjan/marcory', 'Coiffure à Marcory'],
  // B8 caught this route VACUOUS: the stub's salon is `beaute-divine` and the
  // canonical path is `/{slug}` — `/salon/salon-excellence` had been scanning
  // the 404 page (which also doesn't overflow) since the slug scheme changed.
  ['a salon page — the h1 that went 30 → 28px', '/beaute-divine', 'Beauté Divine'],
  // B8: the auth prompt copy reads at 16 and the e-mail field types at 16 —
  // the first route where both of B8's growths meet a 375px viewport.
  ['the consumer connexion — B8 copy + a 16px field', '/connexion', /Connexion|Se connecter|e-mail/i],
  // L1: the document a store reviewer actually opens, and the only one whose
  // prose is long enough to find a wrapping bug. The anchor is the vacuity
  // guard this file's own header demands — a wrong URL scans the 404 page,
  // which also does not overflow.
  ['the account-deletion page — the one a reviewer opens on a phone', '/suppression-compte', /Supprimer votre compte/i],
  // B0.19: the Pro deletion page Play links for salon accounts — a CTA inside a
  // numbered step, three printed addresses. Its doubled-text run is below.
  ['the Pro account-deletion page — Play’s link for salon accounts', '/pro/suppression-compte', 'Supprimer votre compte MyWeli Pro'],
  // web-pro-access.md §4: the salons' page — the longest h1 on the public
  // site, two buttons side by side, six benefit cards.
  ['the not-found page', '/page-qui-nexiste-pas', 'Page introuvable'],
  ['the salons page — MyWeli Pro pour les salons', '/professionnels', /logiciel de réservation des salons/],
  // web-pro-access.md P4 — the Pro sign-up now has a header, and the consent.
  ['the pro sign-up — header + consent', '/pro/inscription', /Créer|compte/i],
  // B11: **this row runs before every authed row for a reason.** `signInPro`
  // drives this exact UI, so if the pro login breaks at 320 the authed half
  // fails at sign-in and every failure is misattributed to the page under test.
  // Measured here, first, where the failure names itself.
  ['the pro connexion — every authed row is standing on it', '/pro/connexion', 'Espace Pro'],
  // B11: the booking funnel — the product's most important consumer flow, and
  // this gate had never rendered it at any width. `axe.spec.ts` has scanned it
  // since B5; there was no reason but oversight for the overflow matrix not to.
  ['the booking funnel — the flow the whole product exists for', '/beaute-divine/reserver', /Réserver chez/],
];

/// **Text cut off the bottom of its own box** (B11 — 1.4.10's "without loss of
/// information" clause, the vertical half).
///
/// The predicate is `overflow-y: hidden|clip` **and** `scrollHeight >
/// clientHeight`, and the exclusions are the whole design:
///
/// - **`visible` is not a loss.** On the web an element with visible overflow
///   paints its excess *outside* the box. That can overlap, which is ugly, but
///   nothing is destroyed and the user can still read it. This is the one place
///   the web genuinely differs from mobile's twin
///   (`mobile/test/a11y/_a11y.dart:551`), where a Flutter box clips silently —
///   porting that predicate literally would have fired on every long page in
///   the product.
/// - **`auto`/`scroll` is not a loss either** — the content is reachable.
/// - **No text, no finding.** An `overflow-hidden` frame around an image is a
///   deliberate crop, and there are eleven of them; firing on those would bury
///   the one case that matters.
///
/// The warning behind all three is mobile's, and it was earned: *"a gate that
/// is red on correct behaviour gets deleted, and takes the true positives with
/// it."*
async function verticalClipping(page: import('@playwright/test').Page) {
  return page.evaluate(() => {
    const bad: string[] = [];
    for (const el of Array.from(document.querySelectorAll<HTMLElement>('*'))) {
      if (!el.textContent?.trim()) continue;
      if (el.scrollHeight <= el.clientHeight + 1) continue; // cheap first
      // **The visually-hidden pattern is not a clip.** `sr-only` is a 1px box
      // with `overflow: hidden` around real text — that is how a skip link
      // reaches a screen reader without being seen, and it matched this
      // predicate on every single route (24 of 1). Keyed on the geometry rather
      // than the class name, because the pattern is universal and any
      // hand-rolled copy of it is equally correct.
      if (el.clientHeight <= 1 && el.clientWidth <= 1) continue;
      const o = getComputedStyle(el).overflowY;
      if (o !== 'hidden' && o !== 'clip') continue;
      bad.push(
        `<${el.tagName.toLowerCase()} class="${el.className}"> ` +
          `"${el.textContent.trim().slice(0, 40)}" ` +
          `needs ${el.scrollHeight} of ${el.clientHeight}`,
      );
    }
    return bad;
  });
}

/// **Text that is actually being truncated right now** (B11 — 1.4.10's "without
/// loss of information" clause, the horizontal half).
///
/// This is the hole `overflowingText` leaves open by design: it *skips*
/// `textOverflow: ellipsis` (`:95`), on the reasonable ground that an element
/// declaring truncation is not overflowing by accident. But a declared
/// truncation still removes information from the page, and 1.4.10 does not care
/// whether the removal was intentional.
///
/// **Two conditions, never one.** The class alone proves nothing: `truncate` on
/// a label whose content is short is correct and inert. The finding is
/// `textOverflow: ellipsis` **and** `scrollWidth > clientWidth` — text that is
/// being cut *at this viewport, with this data, right now*. Borrowed from
/// mobile's `expectNoLegibilityCrush` (`_a11y.dart:399`), which requires both
/// real truncation and being flexed: *"the question is not 'is this label
/// narrow' but 'did this label spend an ellipsis on a squeeze it did not
/// choose'."*
///
/// **What it cannot do:** decide whether the clipped string is the only copy of
/// that information. No machine can. That judgement is made once per site, by a
/// human, and written down as `// clip-ok:` — enforced by
/// `tests/tokens.theme-pin.test.ts`, which is the other half of this gate.
///
/// It is also blind to data it never sees: a name that fits with the stub's
/// « Awa » and clips with a real user's is invisible here. Named, not solved.
async function truncationLosses(page: import('@playwright/test').Page) {
  return page.evaluate(() => {
    const bad: string[] = [];
    for (const el of Array.from(document.querySelectorAll<HTMLElement>('*'))) {
      if (!el.textContent?.trim()) continue;
      if (el.scrollWidth <= el.clientWidth + 1) continue; // cheap first
      if (getComputedStyle(el).textOverflow !== 'ellipsis') continue;
      bad.push(
        `<${el.tagName.toLowerCase()} class="${el.className}"> ` +
          `"${el.textContent.trim().slice(0, 40)}" ` +
          `cut at ${el.clientWidth} of ${el.scrollWidth}`,
      );
    }
    return bad;
  });
}

/// B11 — the reflow matrix (WCAG 1.4.10; WEB-SYSTEM §9 — Text scale & reflow).
///
/// **320 is the number the standard names**, and it is 55px narrower than
/// anything this suite had ever rendered. It is below every breakpoint
/// (`sm: 640px`), so it renders the *same* mobile-first layout as 375 with less
/// room — there is no new layout here, only an existing one under pressure.
///
/// The third entry is **deliberately beyond the SC**, and the distinction is
/// worth stating rather than blurring: 1.4.10 asks for 256 CSS px of height for
/// *horizontally* scrolling content, and these pages scroll vertically, so the
/// clause does not bind them. A short viewport is still where sticky and fixed
/// chrome fails, and it costs one array entry to find out.
const VIEWPORTS = [
  { name: '375×812', size: { width: 375, height: 812 } },
  { name: '320×512', size: { width: 320, height: 512 } },
  { name: '320×256', size: { width: 320, height: 256 } },
] as const;

/// The document must not scroll sideways. This is the blunt, honest check: if any
/// string got wide enough to push the layout, the body reports it here.
///
/// **B11 made it name the culprit.** It used to return a bare boolean, and its
/// two siblings both return a list of offenders — so the one assertion most
/// likely to fire on a new viewport was the one that said only *"the page
/// scrolls sideways"* about a document with several hundred elements. That is a
/// gate you cannot act on without re-deriving its finding by hand, which is how
/// a red run starts costing more than it saves.
///
/// It reports the elements that **start** the overflow: those whose own right
/// edge is past the viewport while their parent's is not. With `overflow:
/// visible` a parent's box does not stretch around a too-wide child, so the
/// child is the origin and the parent is innocent — walking down to the
/// outermost *overflowing* node would name the page shell every time.
///
/// The element walk only runs once the cheap document-level check has already
/// failed, so the cost is paid on failures and never on green runs — the
/// performance constraint `overflowingFlexRows` documents below is real.
async function horizontalOverflow(page: import('@playwright/test').Page) {
  return page.evaluate(() => {
    const d = document.documentElement;
    // +1 for sub-pixel rounding; we are hunting real overflow, not 0.5px.
    const limit = d.clientWidth;
    if (d.scrollWidth <= limit + 1) return [] as string[];

    const past = (el: Element) => el.getBoundingClientRect().right > limit + 1;

    /// Inside a scroll/clip container, a wide box is **contained** — it is the
    /// declared 2D exception, not a document overflow. `getBoundingClientRect`
    /// reports the full untruncated box either way, so without this the journal
    /// grid (`min-w-fit`, 56 + 168 per artist) reads as a page-level failure on
    /// every pro route while the page it sits on is perfectly fine. Same opt-out
    /// the other two helpers grant, applied to ancestors instead of self.
    const contained = (el: Element) => {
      for (let p = el.parentElement; p; p = p.parentElement) {
        if (getComputedStyle(p).overflowX !== 'visible') return true;
      }
      return false;
    };

    const bad: string[] = [];
    for (const el of Array.from(document.querySelectorAll<HTMLElement>('*'))) {
      const r = el.getBoundingClientRect();
      if (r.width === 0 || !past(el)) continue;
      if (contained(el)) continue;
      if (el.parentElement && past(el.parentElement)) continue; // ancestor owns it
      bad.push(
        `<${el.tagName.toLowerCase()} class="${el.className}"> ` +
          `right ${Math.round(r.right)} > ${limit} (width ${Math.round(r.width)})`,
      );
    }
    // A document can be wider than its elements (a stray margin, a transform).
    // Say so rather than returning [] on a page that demonstrably scrolls.
    if (bad.length === 0) {
      bad.push(`the document is ${d.scrollWidth} wide in a ${limit} viewport, but no single element is past the edge`);
    }
    return bad;
  });
}

/// Any element whose own text spills horizontally out of its box. Skips the
/// legitimately-scrollable (the journal grid, the roster table, chip strips) by
/// honouring `overflow-x`.
async function overflowingText(page: import('@playwright/test').Page) {
  return page.evaluate(() => {
    const bad: string[] = [];
    for (const el of Array.from(document.querySelectorAll<HTMLElement>('h1,h2,h3,p,span,button,a,label'))) {
      if (!el.textContent?.trim()) continue;
      const s = getComputedStyle(el);
      if (s.overflowX !== 'visible') continue; // it is meant to scroll/clip
      if (s.textOverflow === 'ellipsis') continue; // it is meant to truncate
      if (el.scrollWidth > el.clientWidth + 1) {
        bad.push(`<${el.tagName.toLowerCase()}> "${el.textContent.trim().slice(0, 40)}" ${el.scrollWidth}>${el.clientWidth}`);
      }
    }
    return bad;
  });
}

/// A **non-wrapping flex row whose items do not fit it** (B9).
///
/// The third defect class this file measures, and neither of the other two can
/// see it:
///
/// - `overflowingText` walks text elements, and a flex item's `min-width`
///   computes to `auto` — so each `<button>` in a tab strip is sized exactly to
///   its own text and has `scrollWidth === clientWidth`. It spills its PARENT,
///   never itself.
/// - `noHorizontalScroll` sees it only once the spill reaches the viewport. A
///   strip inside a capped or padded column can overrun its container by 40px
///   and never move the document.
///
/// So the assertion is the one that matches the mechanism: sum the in-flow
/// children of a `nowrap` flex container and compare with the container.
/// Absolutely-positioned children are out of flow and excluded — including them
/// is what made a blanket `div` sweep false-positive on five public routes.
/// Anything that declares `overflow-x` is opted out, exactly as above: a row
/// that says it scrolls is not a row that broke.
///
/// **What it does NOT see**, named so a green run is not over-read (the
/// adversarial review's list):
/// - `need` sums ELEMENT children, so a bare text node — which becomes an
///   anonymous flex item with real width — is not counted. It under-reports.
/// - `inline-flex` passes the display filter but shrink-wraps its content, so
///   that half is inert unless a parent constrains it.
/// - `visibility: hidden` children still count; only `display: none` is skipped.
/// - It measures USED widths, so a row whose children legitimately shrink
///   (`min-w-0`, `truncate`) reads clean even when the text inside is clipped —
///   and `overflowingText` only walks text elements, so a clipped `<div>` or
///   `<li>` is invisible to both.
async function overflowingFlexRows(page: import('@playwright/test').Page) {
  return page.evaluate(() => {
    const bad: string[] = [];
    // `childElementCount >= 2` FIRST, and it is not a micro-optimisation: a
    // `getComputedStyle` on every node of a pro page is expensive enough to
    // push sibling spec files past the 30s timeout, which showed up as two
    // unrelated tests flaking on two consecutive runs. A row needs two items
    // to be a strip, so the cheap DOM property is also the correct filter.
    const candidates = Array.from(
      document.querySelectorAll<HTMLElement>('*'),
    ).filter((el) => el.childElementCount >= 2);
    for (const el of candidates) {
      const s = getComputedStyle(el);
      if (s.display !== 'flex' && s.display !== 'inline-flex') continue;
      if (s.flexWrap !== 'nowrap') continue; // it is allowed to wrap
      if (s.overflowX !== 'visible') continue; // it is meant to scroll/clip
      if (s.flexDirection !== 'row' && s.flexDirection !== 'row-reverse') continue;

      let need = 0;
      let items = 0;
      for (const child of Array.from(el.children) as HTMLElement[]) {
        const cs = getComputedStyle(child);
        if (cs.position === 'absolute' || cs.position === 'fixed') continue;
        if (cs.display === 'none') continue;
        // LAYOUT width, not painted width, for a transformed child: a
        // transform is paint-only and cannot make a flex row overflow, but
        // `getBoundingClientRect` measures the transformed box. The phone
        // field's country arrow is a 5px square turned 45° — 6.8px on screen,
        // 1px into an 8px padding, nothing clipped — and it read as « 2 items
        // need 40 of 38 » the first time /pro/inscription joined this matrix
        // (web-pro-access.md §11). An untransformed child keeps its exact
        // fractional rect.
        const width =
          cs.transform !== 'none' && child instanceof HTMLElement
            ? child.offsetWidth
            : child.getBoundingClientRect().width;
        const ml = parseFloat(cs.marginLeft) || 0;
        const mr = parseFloat(cs.marginRight) || 0;
        need += width + ml + mr;
        items += 1;
      }
      if (items < 2) continue; // a one-item row cannot be a strip
      const gap = (parseFloat(s.columnGap) || 0) * (items - 1);
      const pad = (parseFloat(s.paddingLeft) || 0) + (parseFloat(s.paddingRight) || 0);
      const have = el.clientWidth - pad;
      // A row that is not laid out cannot overflow. Extending this check to the
      // public routes surfaced `<div class="mt-m flex gap-s"> 2 items need 8 of
      // 0` on the salon page — a collapsed container whose children are both
      // 0-wide, so `need` was nothing but the gap. Reporting that would be the
      // start of teaching people to ignore this helper.
      if (have <= 0) continue;
      if (need + gap > have + 1) {
        bad.push(
          `<${el.tagName.toLowerCase()} class="${el.className}"> ` +
            `${items} items need ${Math.round(need + gap)} of ${Math.round(have)}`,
        );
      }
    }
    return bad;
  });
}

type Box = { left: number; top: number; right: number; bottom: number };

/// How far apart two boxes are: the widest clear band between them on either
/// axis. Negative when they overlap.
function apart(a: Box, b: Box): number {
  return Math.max(
    a.left - b.right,
    b.left - a.right,
    a.top - b.bottom,
    b.top - a.bottom,
  );
}

/// SYSTEM.md §13.2: « Targets that are adjacent need ≥8px between them ».
const ADJACENT = 8;

/// Layout positions are multiples of 1/64px and no spacing token is under 4px,
/// so a tenth of a pixel absorbs rounding without excusing anything real.
const HAIR = 0.1;

/// The stub's Koffi (`sc1`, stored as `+2250700000001`) as the card prints it.
const CARD_NUMBER = '+225 07 00 00 00 01';

/// The Pro client card's phone row, **measured**
/// (docs/design/amounts-that-fit.md §11 Q3: « a phone number never wraps — the
/// actions drop below it instead »).
///
/// Three things, and each was a class name with nothing looking at the result:
///
/// 1. **The number is on one line.** With `flex-wrap` and `whitespace-nowrap`
///    both gone it broke over six lines at 320 — « +225 / 07 / 00 / 00 / 00 /
///    01 » — and every generic check below stayed empty.
/// 2. **A dropped action does not lie over the number.** « Appeler » and
///    « WhatsApp » are 48px boxes on a 24px line (`-my-sm`): each reaches 12px
///    above its own line, which is what the row's `gap-y-sm` is there to
///    absorb. Folded back into `gap-s`, the boxes start 4px inside the
///    number's line.
/// 3. **The dropped actions keep §13.2's 8px from « Nouveau rendez-vous »**,
///    which they now sit directly above. They reach 12px below their line as
///    well, and the button's block was `mt-m` (16px): 4px between the hit
///    areas at every phone width. It is `mt-l` now — 24 − 12 = 12px.
///
/// The number is found by **what it says**, as a text node, so this holds
/// whether or not it has an element of its own; if the stub's Koffi changes,
/// the first assertion says so rather than the rest passing about nothing.
/// The card's two longest values, on any day of the year.
///
/// The stub dates the last visit « today », so this page's overflow verdict was
/// a verdict on the calendar: green through October, red from 1 November, when
/// « novembre » stopped fitting a half-width tile at 320 (and it would have gone
/// green again in January, with nothing fixed). September is the longest month,
/// and seven figures is an amount a good salon reaches.
async function clientCardLongestValues(page: Page) {
  await page.route(/\/api\/pro\/clients\/sc1(\?|$)/, async (route) => {
    if (route.request().method() !== 'GET') return route.fallback();
    const response = await route.fetch();
    const card = await response.json();
    await route.fulfill({
      response,
      json: {
        ...card,
        lastVisitAt: '2026-09-30T09:00:00.000Z',
        stats: { ...card.stats, spentFcfa: 1250000 },
      },
    });
  });
}

/// The tiles' shape, measured, because the text checks depend on the font: a
/// seven-figure amount fits a half-width tile at 320 on a Mac and not on CI's
/// wider Linux font. Two across at 375, one per row at 320, on any machine.
async function clientCardStatsShape(page: Page) {
  const width = page.viewportSize()?.width ?? 0;
  const xOf = async (label: string) =>
    (await page.getByText(label, { exact: true }).boundingBox())?.x;
  const [visits, spent] = [await xOf('Visites'), await xOf('Dépensé')];
  expect(visits, 'the « Visites » tile was not found').toBeDefined();
  if (width >= 360) {
    expect(spent, `two tiles across at ${width}px`).toBeGreaterThan(visits as number);
  } else {
    expect(spent, `one tile per row at ${width}px`).toBe(visits);
  }
}

/// The line a phone number is drawn on, found by what it says: the tops of its
/// line boxes, and the box of the line. `null`: the page does not show it.
async function numberLine(page: Page, shown: string) {
  return page.evaluate((text) => {
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let node: Node | null = null;
    while ((node = walker.nextNode())) {
      if ((node.nodeValue ?? '').trim() === text) break;
    }
    if (!node) return null;
    const range = document.createRange();
    range.selectNodeContents(node);
    // One client rect per line box the text occupies.
    const lineTops = Array.from(
      new Set(Array.from(range.getClientRects(), (r) => Math.round(r.top))),
    );
    // The number's LINE is the box of the element that holds it and nothing
    // else (a flex item: its box is its line). A bare text node has no box of
    // its own, so its glyphs' box stands in.
    const holder = node.parentElement!;
    const b =
      holder.childNodes.length === 1
        ? holder.getBoundingClientRect()
        : range.getBoundingClientRect();
    // What it takes on one line, whatever the room it was given.
    const alone = holder.cloneNode(false) as HTMLElement;
    alone.textContent = text;
    alone.style.cssText = 'position:absolute;visibility:hidden;white-space:nowrap';
    holder.after(alone);
    const oneLine = alone.getBoundingClientRect().width;
    alone.remove();
    return { lineTops, oneLine, left: b.left, top: b.top, right: b.right, bottom: b.bottom };
  }, shown);
}

async function clientCardPhoneRow(page: Page) {
  const at = `${page.viewportSize()?.width}px`;
  const number = await numberLine(page, CARD_NUMBER);
  expect(
    number,
    `« ${CARD_NUMBER} » is not on the card — nothing below would be measured`,
  ).not.toBeNull();

  expect(
    number!.lineTops,
    `the phone number is broken over ${number!.lineTops.length} lines at ${at} — a number may not break (SYSTEM.md §13.3)`,
  ).toHaveLength(1);

  const targets: [name: string, box: Box][] = [];
  for (const [name, locator] of [
    ['Appeler', page.getByRole('link', { name: 'Appeler' })],
    ['WhatsApp', page.getByRole('link', { name: 'WhatsApp' })],
    ['Nouveau rendez-vous', page.getByRole('button', { name: 'Nouveau rendez-vous' })],
  ] as const) {
    const b = await locator.boundingBox();
    expect(b, `« ${name} » has no box at ${at}`).not.toBeNull();
    targets.push([
      name,
      { left: b!.x, top: b!.y, right: b!.x + b!.width, bottom: b!.y + b!.height },
    ]);
  }

  for (const [name, box] of targets.slice(0, 2)) {
    // Every viewport this file measures is too narrow for one line: the row
    // needs about 278px and the widest column here is 229px. An action still
    // beside the number means the two checks after this one measure nothing —
    // and « WhatsApp » dropping alone is how the row first broke at 375.
    expect(
      box.left < number!.right,
      `« ${name} » did not drop below the number at ${at} — the row is no longer the wrapped one this measures`,
    ).toBe(true);
    expect(
      box.top,
      `« ${name} » starts ${(number!.bottom - box.top).toFixed(1)}px inside the number's line at ${at}`,
    ).toBeGreaterThanOrEqual(number!.bottom - HAIR);
  }

  for (let i = 0; i < targets.length; i += 1) {
    for (let j = i + 1; j < targets.length; j += 1) {
      const [a, boxA] = targets[i];
      const [b, boxB] = targets[j];
      const gap = apart(boxA, boxB);
      expect(
        gap,
        `« ${a} » and « ${b} » are ${gap.toFixed(1)}px apart at ${at} — adjacent targets need ${ADJACENT}px (SYSTEM.md §13.2)`,
      ).toBeGreaterThanOrEqual(ADJACENT - HAIR);
    }
  }
}

/// The number the stub's client gave, as a booking's page prints it.
const BOOKING_NUMBER = '+225 07 00 00 01 01';

/// The « Téléphone » block of a booking's page (docs/design/
/// client-phone-for-salon.md §3.5), at any width and text size: the number on
/// one line whenever its card can hold it, and broken once when it cannot; each
/// action beside it or wholly below it, never over it; the whole block inside
/// its card; 8px between every two targets around it.
async function bookingPhoneBlock(page: Page) {
  const at = `${page.viewportSize()?.width}px`;
  const number = await numberLine(page, BOOKING_NUMBER);
  expect(number, `« ${BOOKING_NUMBER} » is not on the page — nothing below would be measured`).not.toBeNull();
  const card = await page.evaluate(() => {
    const section = document.querySelector('a[href^="tel:"]')!.closest('section')!;
    const r = section.getBoundingClientRect();
    const s = getComputedStyle(section);
    return {
      left: r.left + parseFloat(s.borderLeftWidth) + parseFloat(s.paddingLeft),
      right: r.right - parseFloat(s.borderRightWidth) - parseFloat(s.paddingRight),
    };
  });
  const fits = number!.oneLine <= card.right - card.left;
  expect(
    number!.lineTops,
    `the number takes ${number!.oneLine.toFixed(0)}px of its card's ${(card.right - card.left).toFixed(0)} at ${at}, and is on ${number!.lineTops.length} lines (SYSTEM.md §13.3)`,
  ).toHaveLength(fits ? 1 : 2);

  const targets: [name: string, box: Box][] = [];
  for (const [name, locator] of [
    ['Appeler', page.getByRole('link', { name: 'Appeler' })],
    ['WhatsApp', page.getByRole('link', { name: 'WhatsApp' })],
    ['Voir la fiche', page.getByRole('link', { name: 'Voir la fiche' })],
    ['Reprogrammer', page.getByRole('button', { name: 'Reprogrammer' })],
  ] as const) {
    const b = await locator.boundingBox();
    expect(b, `« ${name} » has no box at ${at}`).not.toBeNull();
    targets.push([name, { left: b!.x, top: b!.y, right: b!.x + b!.width, bottom: b!.y + b!.height }]);
  }
  for (const [name, box] of targets.slice(0, 2)) {
    expect(box.bottom - box.top, `« ${name} » is under 48px high at ${at}`).toBeGreaterThanOrEqual(48 - HAIR);
    expect(
      box.left >= number!.right - HAIR || box.top >= number!.bottom - HAIR,
      `« ${name} » lies over the number at ${at}`,
    ).toBe(true);
  }
  for (const [name, box] of [['the number', number!], ...targets.slice(0, 2)] as [string, Box][]) {
    expect(box.left, `${name} runs past its card's left edge at ${at}`).toBeGreaterThanOrEqual(card.left - HAIR);
    expect(box.right, `${name} runs past its card's right edge at ${at}`).toBeLessThanOrEqual(card.right + HAIR);
  }
  for (let i = 0; i < targets.length; i += 1) {
    for (let j = i + 1; j < targets.length; j += 1) {
      const gap = apart(targets[i][1], targets[j][1]);
      expect(
        gap,
        `« ${targets[i][0]} » and « ${targets[j][0]} » are ${gap.toFixed(1)}px apart at ${at} (SYSTEM.md §13.2)`,
      ).toBeGreaterThanOrEqual(ADJACENT - HAIR);
    }
  }
}

/// One `describe` per viewport, and it is not a stylistic choice: `test.use` is
/// a **declaration**, legal at file scope or inside a `describe` callback and
/// nowhere else. Called from a bare `for` at file scope it re-declares the
/// file-level option — last write wins for the whole file — so the viewport
/// dimension cannot be a loop around `test()`. This is the shape the repo
/// already uses at `z-layers.spec.ts:35` and `booking.spec.ts:37`.
///
/// The file-level `test.use` above is deliberately kept: it is what the journal
/// line-height test at the bottom still runs under, unchanged.
for (const vp of VIEWPORTS) {
  test.describe(vp.name, () => {
    test.use({ viewport: vp.size });

    for (const [name, url, anchor] of PUBLIC_ROUTES) {
      test(`${name} — no overflow at ${vp.name}`, async ({ page }) => {
        await page.goto(url);
        // The content anchor is BOTH the "page rendered" signal AND the vacuity
        // guard — waiting on it beats `networkidle`, which never fires on the
        // image-bearing routes (the stub's salon photos point at an
        // unresolvable `cdn.stub`, so `next/image` keeps the network busy past
        // the 30s timeout; since B11.3 `_cdn-stub-dns.cjs` fails that lookup at once, so
        // it settles, and the anchor stays for the vacuity it guards). B8 found the salon route had been silently scanning
        // the 404 page for months (a slug rename left it 404, and the 404 page
        // doesn't overflow either — a green gate measuring nothing); a heading
        // unique to the REAL page makes that vacuity loud.
        // `.first()`: some routes carry a responsive heading twin (a visible h1
        // + an sr-only lg:hidden one); one is enough to prove the DOM is right.
        await expect(
          page.getByRole('heading', { name: anchor }).first(),
          `${url} did not render its own page (wrong DOM — vacuous scan)`,
        ).toBeVisible();
        expect(
          await horizontalOverflow(page),
          `the page scrolls sideways at ${vp.name}`,
        ).toEqual([]);
        expect(
          await overflowingText(page),
          `text spills out of its own box at ${vp.name}`,
        ).toEqual([]);
        // The third check belongs here too. B9 first wired it into the authed
        // loop only, which would have left the five public routes measured by
        // two of the three defect classes with nothing saying so.
        expect(
          await overflowingFlexRows(page),
          `a nowrap flex row does not fit its own container at ${vp.name}`,
        ).toEqual([]);
        // The two loss-of-information checks. They are the reason this file can
        // now call itself a 1.4.10 gate: the three above prove nothing SPILLS,
        // and these prove nothing was silenced to achieve that.
        expect(
          await verticalClipping(page),
          `text is cut off the bottom of its own box at ${vp.name}`,
        ).toEqual([]);
        expect(
          await truncationLosses(page),
          `text is being truncated away at ${vp.name}`,
        ).toEqual([]);
      });
    }
  });
}

/// The authed half of the matrix (B9).
///
/// Every one of these was previously either a bespoke `test()` with its own
/// copy of the login, or — for four of the five tab strips — not visited at all.
const AUTHED_ROUTES: Route[] = [
  {
    // Pre-B9 this was a hand-written test and it DID assert both. Kept as the
    // proof that the matrix form loses nothing: DayHoursEditor is the densest
    // field row in the product (checkbox + two time inputs at `px-s py-xs`),
    // and B8 grew the typed text 14 → 16.
    //
    // HONEST NOTE, carried over: `overflowingText()` never queries inputs (a
    // field clips its own value by design), so the page-level scrollWidth
    // check is the real assertion here; the per-element pass covers the labels
    // around them.
    name: 'disponibilités — the tightest input geometry survives 16px digits (B8)',
    url: '/pro/disponibilites',
    anchor: 'Disponibilités',
    auth: 'pro',
  },
  {
    // docs/design/web-pro-journal-panel-deposit.md — the « Journée » panel
    // opened on pj2 (pending, 5 000 FCFA deposit, screenshot): the acompte
    // line, the guidance sentence, the 144px thumbnail, « Voir le
    // rendez-vous », Accepter/Refuser. At 375 and 320 the panel IS the screen
    // (`w-full max-w-sm`), so this is where a long French sentence or a wide
    // screenshot would push it sideways.
    name: 'the journal panel — the deposit, its screenshot, the link',
    url: '/pro/rendez-vous',
    anchor: 'Rendez-vous',
    auth: 'pro',
    setup: async (page) => {
      await serveStubImages(page);
      await page.getByRole('button', { name: /Aminata/ }).click();
      // Vacuity guard: measured with the screenshot LOADED, not its skeleton
      // or its failure sentence.
      await expect(
        page.getByRole('button', { name: 'Agrandir le justificatif d’acompte' }),
      ).toBeVisible();
    },
  },
  {
    // **Strip #1** — « Journée » · « Calendrier » · « Liste ». Pre-B9 this page
    // was visited and measured for a `line-height` only.
    name: 'the pro agenda — the view switcher (strip #1)',
    url: '/pro/rendez-vous',
    anchor: 'Rendez-vous',
    auth: 'pro',
  },
  {
    // docs/design/web-pro-week-strip.md — seven day buttons sharing the
    // width with no gap: at 320 each has ~41px for « Lun », the number and
    // the dot. `ready` is the vacuity guard — measured with the strip drawn.
    name: 'the pro agenda — the week strip above the Journée',
    url: '/pro/rendez-vous',
    anchor: 'Rendez-vous',
    auth: 'pro',
    ready: (page) => page.getByRole('group', { name: /^Semaine du / }),
  },
  {
    // **Strip #2** — « Aujourd'hui » · « À venir » · « En attente » · « Tous »,
    // the widest of the five and the only one computed to overflow at 375.
    // It renders only when `view === 'list'`, and the default is `journal`.
    name: 'the pro agenda, list view — the four status tabs (strip #2)',
    url: '/pro/rendez-vous',
    anchor: 'Rendez-vous',
    auth: 'pro',
    setup: async (page) => {
      await page.getByRole('button', { name: 'Liste' }).click();
    },
  },
  {
    // docs/design/web-pro-deposit-app-rules.md — the app's explanations
    // (the longest: the cancellation sentence) and the delay choices.
    name: 'the pro deposit page — explanations and the delay choices',
    url: '/pro/acompte',
    anchor: 'Acompte',
    auth: 'pro',
    ready: (page) => page.getByRole('radiogroup', { name: 'Politique d’annulation' }),
  },
  {
    // **Strip #3** — « Services » · « Employés ».
    name: 'the pro catalogue — services vs employés (strip #3)',
    url: '/pro/catalogue',
    anchor: /Catalogue|Services/,
    auth: 'pro',
  },
  {
    // **Strip #4** — « Photos » · « Avant / Après ».
    name: 'the pro media library — photos vs avant/après (strip #4)',
    url: '/pro/medias',
    anchor: 'Médias',
    auth: 'pro',
  },
  {
    // **Strip #5** — « À venir » · « Passés » · « Annulés ». The only strip on
    // the consumer surface, and the only authed consumer route this file has
    // ever measured.
    name: 'the consumer account — the booking tabs (strip #5)',
    url: '/mon-compte',
    anchor: 'Mon compte',
    auth: 'consumer',
    // The strip itself, not the shell's heading — see `ready` above.
    ready: (page) =>
      page.getByRole('group', { name: 'Filtrer mes rendez-vous' }),
  },
  {
    // A2w (appointment-detail-complete.md §2.2): the detail's sections — the
    // salon's four buttons, the deposit form, the « Heure » row.
    name: 'the consumer booking detail — every section (A2w)',
    url: '/mon-compte/appt9',
    anchor: /Beauté Divine/,
    auth: 'consumer',
    measure: async (page) => {
      await expect(page.getByRole('heading', { level: 2, name: 'Le salon' })).toBeVisible();
      await expect(page.getByRole('button', { name: 'Envoyer la preuve' })).toBeVisible();
    },
  },
  {
    // A2w: a long salon name and a long address, at a live salon with no
    // photo and no position — the header is `overflow-hidden` (the cover's
    // corners), so a word that does not wrap would be clipped, not scrolled.
    name: 'the consumer booking detail — a long salon name (A2w)',
    url: '/mon-compte/appt10',
    anchor: /Institut Beauté/,
    auth: 'consumer',
    // The header is `overflow-hidden` (the cover's corners), so a word that
    // does not wrap is CLIPPED, not scrolled: neither page scroll nor a
    // spilling text box sees it. Measured directly: the name stays inside
    // the card that holds it.
    measure: async (page) => {
      const h1 = page.getByRole('heading', { level: 1 });
      const card = h1.locator('xpath=ancestor::section[1]');
      const [a, b] = [await h1.boundingBox(), await card.boundingBox()];
      expect(a && b, 'no box').toBeTruthy();
      expect(a!.x + a!.width, 'the salon name runs past its card').toBeLessThanOrEqual(
        b!.x + b!.width + 0.5,
      );
      const spill = await h1.evaluate((el) => el.scrollWidth - el.clientWidth);
      expect(spill, 'the salon name spills its own box').toBeLessThanOrEqual(1);
    },
  },
  {
    // A1w (docs/design/web-account-bookings-truth.md §2.3, §2.4): « Passés » is
    // a tab, so the row above never drew it. Its longest chip (« Non
    // confirmé »), the summary's two cards (which must WRAP, not spill, when
    // the total no longer fits beside the count) and the full-width
    // « Réserver à nouveau » live only here.
    name: 'the consumer account — « Passés » (A1w)',
    url: '/mon-compte',
    anchor: 'Mon compte',
    auth: 'consumer',
    ready: (page) =>
      page.getByRole('group', { name: 'Filtrer mes rendez-vous' }),
    setup: async (page) => {
      await page.getByRole('button', { name: 'Passés', exact: true }).click();
    },
    // The vacuity guard: the tab actually drew what this row is here for.
    measure: async (page) => {
      await expect(page.getByText('Non confirmé').first()).toBeVisible();
      await expect(page.getByRole('term').first()).toBeVisible();
      await expect(
        page.getByRole('link', { name: /^Réserver à nouveau chez / }).first(),
      ).toBeVisible();
    },
  },
  // ---- B11 -----------------------------------------------------------------
  //
  // Six routes this file had never visited, added because the reflow gate's
  // loss-of-information half is **blind to a page it does not open**. Three of
  // the four sites where a truncated string is the ONLY copy of its information
  // — the team member's e-mail, the uploaded document's filename, the client
  // list — live here. Measuring `truncate` on routes that carry none of them is
  // how a gate reports clean about a defect it was written to find.
  //
  // Every one of them is already scanned by `axe.spec.ts`, with these same
  // helpers, so their reachability was never in question.
  {
    name: 'the pro dashboard — three stat tiles and a French label each',
    url: '/pro',
    anchor: /Aujourd’hui/,
    auth: 'pro',
  },
  {
    name: 'the pro roster — the e-mail column is the row’s only identity',
    url: '/pro/equipe',
    anchor: 'Équipe',
    auth: 'pro',
  },
  {
    name: 'the pro client list — names in a table that truncates',
    url: '/pro/clients',
    anchor: 'Clients',
    auth: 'pro',
  },
  {
    // pro-revenue-analytics.md §5.1, §4.12 (R4): the figures (an amount never
    // breaks), the period bar, the chart, the tables that scroll in their box.
    name: 'the pro « Revenus » — figures, period bar, chart and tables',
    url: '/pro/revenus',
    anchor: 'Revenus',
    auth: 'pro',
  },
  {
    name: 'the pro revenue ledger — five columns and its filters',
    url: '/pro/revenus/rendez-vous',
    anchor: 'Rendez-vous',
    auth: 'pro',
  },
  {
    name: 'the pro KYC page — the uploaded filename appears nowhere else',
    url: '/pro/verification',
    anchor: 'Vérification',
    auth: 'pro',
  },
  {
    name: 'the consumer notification prefs — the switch row and its title bar',
    url: '/mon-compte/notifications',
    anchor: 'Notifications',
    auth: 'consumer',
  },
  {
    // The planning census called `AvisClient.tsx:108`'s `min-w-56` (224px) the
    // ONE uncontained hard floor in the product. Measured here rather than
    // argued: its parent `Card` is `flex flex-wrap`, so the list wraps onto its
    // own line and 224 fits the ~240 a 320 viewport leaves. The census read the
    // child and not the parent. True at a 16 px root only: `min-w-56` is 14
    // rem, and at a 32 px root the page was 489 px wide. It is `w-56 grow`
    // now, and the « Signaler » block below runs this page at that root
    // (web-report-rows-doubled-text.md §3.3).
    name: 'the pro reviews — the 224px distribution list the census flagged',
    url: '/pro/avis',
    anchor: 'Avis',
    auth: 'pro',
  },
  {
    // The salon's notification center (web-pro-notifications.md §6): the
    // « Tout marquer comme lu » button beside the h1, and the reschedule
    // body — the longest sentence the server writes to a salon.
    name: 'the pro notification center',
    url: '/pro/notifications',
    anchor: 'Notifications',
    auth: 'pro',
  },
  {
    // docs/design/salon-email-alerts.md §4 — « Alertes par e-mail »: a long
    // sentence carrying the member's address (an unbreakable string) beside
    // the 48px switch. `ready` is the switch: measured with it drawn.
    name: 'the pro notification center — « Alertes par e-mail »',
    url: '/pro/notifications',
    anchor: 'Notifications',
    auth: 'pro',
    ready: (page) => page.getByRole('switch', { name: 'Alertes par e-mail' }),
  },
  {
    // docs/design/web-pro-browser-push.md §3 — « Notifications du
    // navigateur » above « Alertes par e-mail »: its long sentence beside the
    // 48px switch. `ready` is the switch.
    name: 'the pro notification center — « Notifications du navigateur »',
    init: asUnaskedBrowser,
    url: '/pro/notifications',
    anchor: 'Notifications',
    auth: 'pro',
    ready: (page) => page.getByRole('switch', { name: 'Notifications du navigateur' }),
  },
  {
    // §2 — the Accueil's band, its sentence and its two buttons.
    name: 'the pro home — the notifications band',
    init: asUnaskedBrowser,
    url: '/pro',
    anchor: 'Aujourd’hui',
    auth: 'pro',
    ready: (page) => page.getByRole('heading', { name: 'Activer les notifications' }),
  },
  // ---- amounts-that-fit (docs/design/amounts-that-fit.md §8.5) -------------
  {
    // The client CARD — the page behind every row of « the pro client list »
    // above, and until this entry in no matrix at all. **It was scrolling
    // sideways at all three viewports**, and this entry is what said so, run
    // against the card as it was: `<div class=""> right 379 > 375 (width
    // 355)`, and `379 > 320`. Its header row — the stored number, « Appeler »,
    // « WhatsApp » — was a `nowrap` flex row of three unbreakable items, so the
    // card could not be narrower than 355px. The row now wraps: the number
    // keeps its line and the two actions drop below it.
    //
    // `ready` is the phone row itself, not the `<h1>`: a card that rendered
    // without its phone row would be measured clean about the one thing this
    // entry is here for. « Appeler » exists only on the LOADED card of a client
    // who has a number (`sc1`, the stub's Koffi) — the error state and
    // « Client introuvable. » carry neither it nor the name.
    //
    // **What the five checks do NOT say, and `measure` does.** With BOTH
    // `flex-wrap` and `whitespace-nowrap` removed the number breaks over six
    // lines at 320 — « +225 / 07 / 00 / 00 / 00 / 01 » — and all five stay
    // empty, because wrapping is how a layout succeeds; they only see the
    // overflow that losing `flex-wrap` alone brings back. Before `measure` this
    // row would have stayed green about a number in six pieces: the rule was
    // held by two class assertions in jsdom. `clientCardPhoneRow` looks at the
    // rendered line, and at where the dropped actions landed.
    name: 'the pro client card — the grouped number and its two actions',
    url: '/pro/clients/sc1',
    anchor: /Koffi/,
    auth: 'pro',
    ready: (page) => page.getByRole('link', { name: 'Appeler' }),
    measure: clientCardPhoneRow,
  },
  {
    // A booking's page, never rendered here before it carried a number.
    // « Appeler » exists only on the loaded page of a client with one.
    name: 'a booking — its client’s number and its two actions',
    url: '/pro/rendez-vous/pappt1',
    anchor: 'Détails du rendez-vous',
    auth: 'pro',
    ready: (page) => page.getByRole('link', { name: 'Appeler' }),
    measure: bookingPhoneBlock,
  },
  {
    // Not the phone row: the stat tiles, with their longest values. `ready`
    // waits for the seven figures, so a route that stopped matching cannot
    // pass by measuring the stub's short ones.
    name: 'the pro client card — its stats at their longest',
    init: clientCardLongestValues,
    url: '/pro/clients/sc1',
    anchor: /Koffi/,
    auth: 'pro',
    ready: (page) => page.getByText(/1.250.000/),
    measure: clientCardStatsShape,
  },
];

for (const vp of VIEWPORTS) {
  test.describe(vp.name, () => {
    test.use({ viewport: vp.size });

    for (const route of AUTHED_ROUTES) {
      test(`${route.name} — no overflow at ${vp.name}`, async ({ page }) => {
        await route.init?.(page);
        if (route.auth === 'pro') await signInPro(page);
        else await signInConsumer(page);

        await page.goto(route.url);
        await expect(
          (route.ready?.(page) ??
            page.getByRole('heading', { name: route.anchor })).first(),
          `${route.url} did not render its own page (wrong DOM — vacuous scan)`,
        ).toBeVisible();
        await route.setup?.(page);

        // **The anchor alone is not enough, and the adversarial review proved
        // it.** Every authed client hands `ErrorState` its own page title, and
        // `ErrorState` renders that title as an `<h1>` (`ErrorState.tsx:31`) —
        // so a failed stub fetch produces a page whose heading matches the
        // anchor *exactly*, and all five assertions below then scan an error
        // page: one heading, one sentence, one button. Nothing overflows,
        // nothing clips, nothing truncates. **Green, about nothing.**
        //
        // That is the vacuity this file's own header memorialises about the 404
        // page, reintroduced on 11 of 12 authed rows — including all six added
        // because "the gate is blind to a page it does not open". `ready` was
        // the documented escape hatch and only `/mon-compte` used it.
        //
        // One structural check covers every row instead of eleven bespoke ones:
        // a page-level `ErrorState` always renders `<p role="alert">` carrying
        // its message, whatever its title.
        //
        // **The text filter is load-bearing, not tidiness.** Next.js renders
        // `<div id="__next-route-announcer__" role="alert">` on every page for
        // SPA navigation announcements — always present, empty on load. Keying
        // on the role alone reddened all 11 authed rows on framework chrome,
        // which is the "gate that is red on correct behaviour" failure this file
        // keeps warning about. An error state is an alert **with something to
        // say**.
        //
        // **And the announcer is excluded by its id, not by being empty.** It is
        // empty only until a client-side navigation — then it reads the new
        // page title aloud. Since the agenda keeps its view in the address
        // (web-pro-agenda-in-url.md), « Liste » IS such a navigation, and the
        // announcer saying « Pro — Rendez-vous · MyWeli » read as an error.
        expect(
          (await page.locator('[role="alert"]:not(#__next-route-announcer__)').allTextContents())
            .map((t) => t.trim())
            .filter(Boolean),
          `${route.url} rendered an error state — every assertion below would be vacuous`,
        ).toEqual([]);

        await route.measure?.(page);

        expect(
          await horizontalOverflow(page),
          `the page scrolls sideways at ${vp.name}`,
        ).toEqual([]);
        expect(
          await overflowingText(page),
          `text spills out of its own box at ${vp.name}`,
        ).toEqual([]);
        expect(
          await overflowingFlexRows(page),
          `a nowrap flex row does not fit its own container at ${vp.name}`,
        ).toEqual([]);
        // The two loss-of-information checks. They are the reason this file can
        // now call itself a 1.4.10 gate: the three above prove nothing SPILLS,
        // and these prove nothing was silenced to achieve that.
        expect(
          await verticalClipping(page),
          `text is cut off the bottom of its own box at ${vp.name}`,
        ).toEqual([]);
        expect(
          await truncationLosses(page),
          `text is being truncated away at ${vp.name}`,
        ).toEqual([]);
      });
    }
  });
}

test('the pro journal — the 11px block label still fits its ~15px row', async ({
  page,
}) => {
  // The tightest box in the product, and the one B2b touched most riskily:
  // `text-[11px]` → `text-labelSmall`, which carries a 16px line the arbitrary
  // value never had. `leading-tight` overrides it back to 13.75px — this is what
  // proves that actually happens in a browser rather than only in the cascade.
  await signInPro(page);
  await page.goto('/pro/rendez-vous');
  await expect(page.getByText('Awa').first()).toBeVisible();

  const line = await page
    .getByRole('button', { name: /Koffi/ })
    .first()
    .evaluate((el) => getComputedStyle(el).lineHeight);
  expect(line, 'leading-tight must still beat the token’s baked 16px line').toBe(
    '13.75px',
  );
});

/// docs/design/web-pro-week-view.md — the « Semaine » tab exists from desktop
/// width only, so the phone matrix above cannot see it. At the narrowest
/// desktop (1024, the sidebar beside it) and a common one: the page never
/// scrolls sideways (the seven columns scroll inside their own box), and no
/// text spills from its box.
test.describe('the « Semaine » tab at desktop widths (web-pro-week-view)', () => {
  for (const width of [1024, 1280]) {
    test(`no overflow at ${width}`, async ({ page }) => {
      await page.setViewportSize({ width, height: 800 });
      await signInPro(page);
      await page.goto('/pro/rendez-vous?vue=semaine');
      await expect(page.getByRole('table', { name: /^Semaine du / })).toBeVisible();
      await expect(page.getByRole('button', { name: /— Sans artiste, Lun \d+ à 15:30$/ })).toBeVisible();
      expect(await horizontalOverflow(page), `the page scrolls sideways at ${width}`).toEqual([]);
      expect(await overflowingText(page), `text spills out of its own box at ${width}`).toEqual([]);
    });
  }
});

/// docs/design/web-swiss-salon.md §1.3: the salon's name stands in a narrow column from `lg`
/// (309px at 1024), and on a phone in 288px. A long name, next to « ✔ Vérifié » on one flex
/// line, squeezed the chip into 54px on two lines. The `<h1>` wraps now, so the chip takes a
/// line of its own and keeps its words together.
///
/// The name is the stub's own salon renamed in the page: the stub has one public salon on
/// purpose (a new slug moves `served-html`'s and `provider`'s counts), and the layout reads
/// the text it is given, wherever it came from.
test.describe('a long salon name beside « ✔ Vérifié »', () => {
  const LONG = 'Institut de beauté et coiffure afro Excellence Riviera Palmeraie';
  for (const width of [320, 1024, 1280]) {
    test(`at ${width} the chip keeps one line, and nothing spills`, async ({ page }) => {
      await page.setViewportSize({ width, height: 800 });
      await page.goto('/beaute-divine');
      const h1 = page.getByRole('heading', { level: 1 });
      await expect(h1).toContainText('Beauté Divine');
      await h1.evaluate((el, name) => {
        el.firstChild!.textContent = name;
      }, LONG);
      await expect(h1).toContainText(LONG);
      const read = await h1.evaluate((el) => {
        const lines = (node: Node) => {
          const range = document.createRange();
          range.selectNodeContents(node);
          return new Set([...range.getClientRects()].map((r) => Math.round(r.top))).size;
        };
        const chip = [...el.children].find((c) => c.textContent?.includes('Vérifié'))!;
        return { name: lines(el.firstChild!), chip: lines(chip) };
      });
      expect(read.name, 'the name fits one line, so this proves nothing').toBeGreaterThan(1);
      expect(read.chip, '« ✔ Vérifié » broke in two').toBe(1);
      expect(await horizontalOverflow(page), `the page scrolls sideways at ${width}`).toEqual([]);
    });
  }
});

/// The salon page at doubled text (docs/design/web-salon-price-reflow.md).
///
/// Everything above renders text at its normal size, and that is how the salon
/// page shipped 441px wide at 200 % text on a 320 phone: the price was
/// `whitespace-nowrap`, and « 15 000 – 25 000 FCFA » at 32px could not fit
/// beside « Tresses ». A phone doubles text in two ways, and they fail
/// differently, so both run:
///
/// - **Android-style** (a touch phone, `text-size-adjust: 200%`): the browser
///   grows the LAYOUT viewport to hold the overflow — 441×783 on a 320×568
///   screen — so the fixed « Réserver » bar and the favourites toast are placed
///   off screen. `horizontalOverflow` measures against that grown viewport and
///   reads clean; the viewport's own size is the assertion that sees it.
/// - **The browser font at 200 %** (a 32px root): the viewport stays 320 and the
///   document scrolls sideways — `horizontalOverflow`'s case.
const DOUBLED_TEXT = [
  {
    name: 'Android-style doubled text',
    use: { isMobile: true, hasTouch: true, deviceScaleFactor: 2 },
    // `!important` because preflight pins `-webkit-text-size-adjust: 100%` on
    // `html`; this stands in for the phone's setting, which outranks the page.
    css: 'html { -webkit-text-size-adjust: 200% !important; text-size-adjust: 200% !important; }',
  },
  {
    name: 'the browser font at 200 %',
    use: {},
    // The preference sets the root size; nothing on the site sets its own.
    css: 'html { font-size: 32px; }',
  },
] as const;

/// The smallest phone screen 1.4.10 names, at a real phone's height.
const PHONE_320 = { width: 320, height: 568 };

/// « Services & tarifs », measured row by row: the service name's box, the
/// price's box, the row's, the price's computed font size, its line count, and
/// every token of the price that spans more than one line box.
///
/// **A token is what may not break** (amounts-that-fit.md §2): a number with
/// its grouping spaces, a word, the dash. The plain spaces between them are the
/// only legal breaks, so a token is a run between U+0020 — NOT `\s`, which in
/// JavaScript also matches the U+202F that groups « 250 000 », the same trap
/// that blinded mobile's `expectNoMidWordBreak`. Found in the price's text
/// nodes, so this holds whatever the price's markup becomes.
async function priceRows(page: Page) {
  return page
    .locator('section', { has: page.getByRole('heading', { name: 'Services & tarifs' }) })
    .locator('li')
    .evaluateAll((items) =>
      items.map((li) => {
        const name = li.querySelector<HTMLElement>(':scope > div > p')!;
        const price = li.querySelector<HTMLElement>(':scope > p')!;
        const box = (el: Element) => {
          const r = el.getBoundingClientRect();
          return { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
        };
        const whole = document.createRange();
        whole.selectNodeContents(price);
        const lines = new Set(Array.from(whole.getClientRects(), (r) => Math.round(r.top))).size;
        const broken: string[] = [];
        const walker = document.createTreeWalker(price, NodeFilter.SHOW_TEXT);
        for (let text = walker.nextNode(); text; text = walker.nextNode()) {
          for (const m of (text.nodeValue ?? '').matchAll(/[^ ]+/g)) {
            const range = document.createRange();
            range.setStart(text, m.index!);
            range.setEnd(text, m.index! + m[0].length);
            const lines = new Set(Array.from(range.getClientRects(), (r) => Math.round(r.top)));
            if (lines.size > 1) broken.push(m[0]);
          }
        }
        return {
          name: name.textContent ?? '',
          price: price.textContent ?? '',
          fontSize: parseFloat(getComputedStyle(price).fontSize),
          nameBox: box(name),
          priceBox: box(price),
          row: box(li),
          lines,
          broken,
        };
      }),
    );
}

/// **The stub's prices are too short to test the rule.** At 32px « 15 000 –
/// 25 000 » still fits one 288px line, so no number is ever asked to break, and
/// a price put back to `whitespace-nowrap` ends at x 317 — inside a 320 screen,
/// past its row, and invisible to every check. Both mutations passed this guard
/// until it measured a price that must wrap — and `break-all` passed even then,
/// cutting « F / CFA » rather than a number, until the check took words as
/// tokens too (see `priceRows`). So the second service is given the
/// longest range a salon here plausibly charges, written by the page's own
/// formatter; in the page rather than in the stub, whose prices other specs
/// count on.
const LONGEST_PRICE = priceRange(150000, 250000);

async function withLongestPrice(page: Page) {
  const shown = await page
    .locator('section', { has: page.getByRole('heading', { name: 'Services & tarifs' }) })
    .locator('li')
    .nth(1)
    .evaluate((li, text) => {
      const price = li.querySelector(':scope > p')!;
      price.textContent = text;
      return price.textContent;
    }, LONGEST_PRICE);
  expect(shown, 'the second service\'s price was not replaced').toBe(LONGEST_PRICE);
}

test.describe('the salon page at doubled text (web-salon-price-reflow)', () => {
  for (const mode of DOUBLED_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      test(`${mode.name} — the page keeps the screen's size at 320×568`, async ({ page }) => {
        await page.addInitScript((css) => {
          const add = () => {
            const style = document.createElement('style');
            style.textContent = css;
            document.head.appendChild(style);
          };
          if (document.head) add();
          else document.addEventListener('DOMContentLoaded', add);
        }, mode.css);
        await serveStubImages(page);
        await page.goto('/beaute-divine');
        await expect(
          page.getByRole('heading', { name: 'Beauté Divine' }).first(),
          '/beaute-divine did not render its own page (wrong DOM — vacuous scan)',
        ).toBeVisible();
        await withLongestPrice(page);

        const rows = await priceRows(page);
        expect(rows.length, 'fewer than two service rows — nothing below would be measured').toBeGreaterThanOrEqual(2);
        // The vacuity guard for the mode itself: a Chromium that ignored the
        // emulation would pass every check below at 16px.
        for (const row of rows) {
          expect(row.fontSize, `« ${row.price} » is not doubled — the mode did not apply`).toBe(32);
        }

        expect(
          await page.evaluate(() => [window.innerWidth, window.innerHeight]),
          'the layout viewport grew past the screen — fixed bars and toasts are placed off it',
        ).toEqual([PHONE_320.width, PHONE_320.height]);
        expect(await horizontalOverflow(page), 'the page scrolls sideways').toEqual([]);
        for (const row of rows) {
          expect(
            row.priceBox.right,
            `« ${row.price} » runs past its row's right edge`,
          ).toBeLessThanOrEqual(row.row.right + HAIR);
          expect(row.priceBox.left, `« ${row.price} » starts before its row`).toBeGreaterThanOrEqual(
            row.row.left - HAIR,
          );
        }
        expect(
          rows[1].lines,
          `« ${LONGEST_PRICE} » fits one line — the whole-token check below measures nothing`,
        ).toBeGreaterThan(1);
        for (const row of rows) {
          expect(
            row.broken,
            `« ${row.price} » breaks inside a token — a number or a word may not break (amounts-that-fit.md §2)`,
          ).toEqual([]);
        }
        expect(await overflowingText(page), 'text spills out of its own box').toEqual([]);
        expect(await overflowingFlexRows(page), 'a nowrap flex row does not fit its own container').toEqual([]);
        expect(await verticalClipping(page), 'text is cut off the bottom of its own box').toEqual([]);
        expect(await truncationLosses(page), 'text is being truncated away').toEqual([]);
      });
    });
  }

  /// The other half of the decision: at normal text the price never moves. It
  /// leaves its service's line only when the two cannot share one, which at
  /// 16px on the stub's services never happens — so a layout that always drops
  /// the price, or pulls it off the right edge, goes red here.
  for (const viewport of [PHONE_320, { width: 375, height: 812 }]) {
    test.describe(`normal text at ${viewport.width}`, () => {
      test.use({ viewport });

      test(`normal text — each price stays beside its service at ${viewport.width}`, async ({ page }) => {
        await serveStubImages(page);
        await page.goto('/beaute-divine');
        await expect(page.getByRole('heading', { name: 'Beauté Divine' }).first()).toBeVisible();
        await withLongestPrice(page);

        const rows = await priceRows(page);
        expect(rows.length, 'fewer than two service rows — nothing below would be measured').toBeGreaterThanOrEqual(2);
        for (const row of rows) {
          expect(row.fontSize, `« ${row.price} » is not at its normal size`).toBe(16);
          expect(
            row.priceBox.top,
            `« ${row.price} » left the line of « ${row.name} » at normal text`,
          ).toBeLessThan(row.nameBox.bottom);
          expect(
            Math.abs(row.priceBox.right - row.row.right),
            `« ${row.price} » is off the right edge of its row`,
          ).toBeLessThanOrEqual(HAIR);
        }
      });
    });
  }
});

/// The booking funnel at doubled text (docs/design/web-funnel-doubled-text.md).
///
/// The same failure as the salon page, in two rows the funnel repeats: a step
/// header (`SectionCard` — « Spécialiste » beside « Pas de préférence ») and a
/// recap row (`Recap` — a `dt` beside its `dd`). At 2× neither side has a word
/// short enough to give, so the row ran off its card and, at 320, the page grew
/// to 344×611 — taking the fixed « Confirmer » bar off the screen. And
/// « Confirmation » was one word wider than its card. The rule is the salon
/// page's: a value that cannot sit beside its label moves under it, on the
/// right edge.

/// Every label/value row the funnel draws: the step headers (a button that
/// opens its step, the title and the current choice) and the recap rows. For
/// each: both boxes, the row's, and every token of either side that spans two
/// line boxes — a token is a run between plain spaces (see `priceRows`), so a
/// date, a time, a price or a salon's name broken mid-word reads here.
async function funnelRows(page: Page) {
  return page.evaluate(() => {
    const rows = [
      ...Array.from(document.querySelectorAll<HTMLElement>('section > button[aria-expanded]')),
      ...Array.from(document.querySelectorAll<HTMLElement>('dl > div')),
    ].filter((row) => row.children.length === 2);
    const box = (el: Element) => {
      const r = el.getBoundingClientRect();
      return { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
    };
    const brokenTokens = (el: Element) => {
      const broken: string[] = [];
      const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
      for (let text = walker.nextNode(); text; text = walker.nextNode()) {
        for (const m of (text.nodeValue ?? '').matchAll(/[^ ]+/g)) {
          const range = document.createRange();
          range.setStart(text, m.index!);
          range.setEnd(text, m.index! + m[0].length);
          if (new Set(Array.from(range.getClientRects(), (r) => Math.round(r.top))).size > 1) {
            broken.push(m[0]);
          }
        }
      }
      return broken;
    };
    return rows.map((row) => {
      const [label, value] = Array.from(row.children);
      return {
        kind: row.tagName === 'BUTTON' ? ('step' as const) : ('recap' as const),
        label: label.textContent?.trim() ?? '',
        value: value.textContent?.trim() ?? '',
        labelFont: parseFloat(getComputedStyle(label).fontSize),
        labelBox: box(label),
        valueBox: box(value),
        row: box(row),
        broken: [...brokenTokens(label), ...brokenTokens(value)],
      };
    });
  });
}

/// The funnel, walked as `booking.spec.ts` walks it — a service, « Pas de
/// préférence », the first slot, « Confirmer », the code — calling `at` with
/// every step's rows in view.
///
/// **Clicks go through the DOM, and that is a recorded cost, not a shortcut.**
/// At doubled text the fixed bar covers 34–57 % of the screen
/// (web-funnel-doubled-text.md §6), so a pointer click on a control the page
/// scrolled to lands on the bar. The bar's shape is the open follow-up; this
/// file measures layout, and a pointer that cannot reach is not a layout fact.
async function walkFunnel(page: Page, at: (step: string) => Promise<void>) {
  const tap = (locator: ReturnType<Page['getByRole']>) =>
    locator.evaluate((el) => (el as HTMLElement).click());
  await page.goto('/beaute-divine/reserver');
  await expect(page.getByRole('heading', { level: 1, name: /Réserver chez Beauté Divine/ })).toBeVisible();
  await at('the steps, nothing chosen');
  await tap(page.getByRole('checkbox').first());
  await tap(page.getByRole('radio', { name: /Pas de préférence/ }));
  await tap(page.getByRole('button', { name: /^\d{2}:\d{2}$/ }).first());
  await expect(page.getByRole('button', { name: /^Date et heure/ })).toContainText(':');
  await at('the steps, a service, a specialist and a time chosen');
  await tap(page.getByRole('button', { name: 'Confirmer', exact: true }).last());
  await page.getByLabel('Votre e-mail').fill('awa@example.com');
  await tap(page.getByRole('button', { name: 'Continuer avec e-mail' }));
  await page.getByLabel('Code à 6 chiffres').fill('123456');
  await tap(page.getByRole('button', { name: 'Se connecter' }));
  await expect(page.getByRole('button', { name: 'Confirmer la réservation' })).toBeVisible();
  await at('the confirm step');
}

/// The double-unit total « 15 000 FCFA – 25 000 FCFA » that the bar, the side
/// panel and the recap printed (amounts-that-fit.md §2: a range prints its unit
/// once). Nothing else pins it.
const DOUBLE_UNIT = /FCFA\s–/;

/// The share of the screen the pinned bar may take (web-funnel-bar-fit.md §2):
/// above it, the bar sheds its total and keeps « Confirmer ».
const BAR_LIMIT = 0.25;

/// The funnel's pinned bar, measured (web-funnel-bar-fit.md).
///
/// Found from what it does rather than how it is styled: the visible
/// « Confirmer », then its first `sticky` or `fixed` ancestor. Reports the bar's
/// share of the screen, whether a total is shown visibly in the bar or in the
/// summary panel, and — after scrolling to the end of the page, then back —
/// how many px of the footer's last link and of the last step card sit under
/// it. The scroll is restored, so the walk continues where it was.
async function pinnedBar(page: Page) {
  return page.evaluate(() => {
    const confirm = Array.from(document.querySelectorAll('button')).find(
      (b) => b.textContent?.trim() === 'Confirmer' && b.checkVisibility(),
    );
    let bar: HTMLElement | null = confirm ?? null;
    while (bar && !['sticky', 'fixed'].includes(getComputedStyle(bar).position)) bar = bar.parentElement;
    if (!bar) return null;
    const isTotal = (el: Element) => /^\d[\d\s]*( – \d[\d\s]*)? FCFA$/.test(el.textContent?.trim() ?? '');
    const shown = (el: Element) => el.checkVisibility() && el.getBoundingClientRect().height > 0;
    const inBar = Array.from(bar.querySelectorAll('*')).some((el) => isTotal(el) && shown(el));
    const summary = bar.parentElement?.querySelector('aside');
    const inSummary = !!summary && Array.from(summary.querySelectorAll('*')).some((el) => isTotal(el) && shown(el));
    const share = bar.getBoundingClientRect().height / window.innerHeight;

    const y = window.scrollY;
    window.scrollTo(0, document.documentElement.scrollHeight);
    const b = bar.getBoundingClientRect();
    const under = (el: Element | null | undefined) => {
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return Math.max(0, Math.min(r.bottom, b.bottom) - Math.max(r.top, b.top));
    };
    const links = document.querySelectorAll('footer a');
    const cards = Array.from(document.querySelectorAll('section')).filter((s) => s.querySelector(':scope > button[aria-expanded]'));
    const ends = { footerLink: under(links[links.length - 1]), lastCard: under(cards[cards.length - 1]) };
    window.scrollTo(0, y);
    return { share, inBar, inSummary, ...ends };
  });
}

/// The bar's checks, at every step that has one (the confirm step does not).
async function expectBarFits(page: Page, step: string, normalText: boolean) {
  const bar = await pinnedBar(page);
  expect(bar, `${step}: no pinned bar holds the visible « Confirmer »`).not.toBeNull();
  expect(bar!.share, `${step}: the bar takes ${Math.round(bar!.share * 100)} % of the screen`).toBeLessThanOrEqual(BAR_LIMIT);
  expect(bar!.inBar || bar!.inSummary, `${step}: no total is shown, in the bar or in the summary`).toBe(true);
  expect(bar!.footerLink, `${step}: at the page's end the footer's last link is under the bar`).toBe(0);
  expect(bar!.lastCard, `${step}: at the page's end the last step is under the bar`).toBe(0);
  if (normalText) expect(bar!.inBar, `${step}: at normal text the bar carries the total`).toBe(true);
}

test.describe('the booking funnel at doubled text (web-funnel-doubled-text)', () => {
  for (const mode of DOUBLED_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      test(`${mode.name} — every step keeps the screen's size at 320×568`, async ({ page }) => {
        await page.addInitScript((css) => {
          const add = () => {
            const style = document.createElement('style');
            style.textContent = css;
            document.head.appendChild(style);
          };
          if (document.head) add();
          else document.addEventListener('DOMContentLoaded', add);
        }, mode.css);
        await serveStubImages(page);

        await walkFunnel(page, async (step) => {
          const rows = await funnelRows(page);
          expect(rows.length, `${step}: no label/value rows — nothing would be measured`).toBeGreaterThanOrEqual(3);
          const headers = rows.filter((row) => row.kind === 'step');
          for (const row of headers) {
            expect(row.labelFont, `${step}: « ${row.label} » is not doubled — the mode did not apply`).toBe(32);
          }
          // The confirm step has no step titles, and it is where Chromium's
          // text autosizer — which implements `text-size-adjust` — was seen to
          // drop the doubling after the DOM changed. Its recap labels are the
          // 14px `bodyMedium`: doubled by the Android mode, untouched by a
          // larger root, whose px tokens do not follow it.
          const salon = rows.find((row) => row.kind === 'recap' && row.label === 'Salon');
          if (salon) {
            expect(salon.labelFont, `${step}: the recap is not at this mode's size`).toBe(
              'isMobile' in mode.use ? 28 : 14,
            );
          }
          expect(headers.length + (salon ? 1 : 0), `${step}: nothing proves the mode applied here`).toBeGreaterThan(0);
          expect(
            await page.evaluate(() => [window.innerWidth, window.innerHeight]),
            `${step}: the layout viewport grew past the screen — the bar is placed off it`,
          ).toEqual([PHONE_320.width, PHONE_320.height]);
          expect(await horizontalOverflow(page), `${step}: the page scrolls sideways`).toEqual([]);
          for (const row of rows) {
            for (const [side, b] of [['label', row.labelBox], ['value', row.valueBox]] as const) {
              expect(b.right, `${step}: « ${row.label} »'s ${side} runs past its row`).toBeLessThanOrEqual(row.row.right + HAIR);
              expect(b.left, `${step}: « ${row.label} »'s ${side} starts before its row`).toBeGreaterThanOrEqual(row.row.left - HAIR);
            }
            expect(row.broken, `${step}: « ${row.label} · ${row.value} » breaks inside a word`).toEqual([]);
          }
          expect(await overflowingText(page), `${step}: text spills out of its own box`).toEqual([]);
          expect(await overflowingFlexRows(page), `${step}: a nowrap flex row does not fit its own container`).toEqual([]);
          expect(await verticalClipping(page), `${step}: text is cut off the bottom of its own box`).toEqual([]);
          expect(await truncationLosses(page), `${step}: text is being truncated away`).toEqual([]);
          expect(
            await page.getByText(DOUBLE_UNIT).count(),
            `${step}: a total prints « FCFA » twice`,
          ).toBe(0);
          if (step !== 'the confirm step') await expectBarFits(page, step, false);
        });
        await expect(page.getByRole('heading', { level: 2, name: 'Confirmer' })).toBeVisible();
      });
    });
  }

  /// The other half: at normal text no value moves. Each sits on its label's
  /// line, at the row's right edge — the date card at 320 included, whose value
  /// wraps beside its title rather than under it.
  for (const viewport of [PHONE_320, { width: 375, height: 812 }]) {
    test.describe(`normal text at ${viewport.width}`, () => {
      test.use({ viewport });

      test(`normal text — every value stays beside its label at ${viewport.width}`, async ({ page }) => {
        await serveStubImages(page);
        await walkFunnel(page, async (step) => {
          const rows = await funnelRows(page);
          expect(rows.length, `${step}: no label/value rows — nothing would be measured`).toBeGreaterThanOrEqual(3);
          for (const row of rows) {
            expect(row.valueBox.top, `${step}: « ${row.value} » left the line of « ${row.label} »`).toBeLessThan(row.labelBox.bottom);
            expect(
              Math.abs(row.valueBox.right - row.row.right),
              `${step}: « ${row.value} » is off the right edge of its row`,
            ).toBeLessThanOrEqual(HAIR);
          }
          expect(await page.getByText(DOUBLE_UNIT).count(), `${step}: a total prints « FCFA » twice`).toBe(0);
          if (step !== 'the confirm step') await expectBarFits(page, step, true);
        });
        await expect(page.getByText(priceRange(15000, 25000), { exact: true }).first()).toBeAttached();
      });
    });
  }
});

/// `/pro/suppression-compte` at doubled text (B0.19,
/// docs/design/web-pro-account-deletion.md §4.4, §10 #14).
///
/// The page prints « support@myweli.com » three times, in the same 720px
/// column as `/mentions-legales` — which that one address widens to 343px on a
/// 320 phone in the Android mode (WEB-SYSTEM §15 row 38). Here the address goes
/// through `Email`, which lets it break after « @ » (`<wbr>`), and the CTA is a
/// `ButtonLink` with no `nowrap`. Both modes, as the salon page runs them.
test.describe('the Pro account-deletion page at doubled text', () => {
  for (const mode of DOUBLED_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      test(`${mode.name} — /pro/suppression-compte keeps the screen's size at 320×568`, async ({ page }) => {
        await page.addInitScript((css) => {
          const add = () => {
            const style = document.createElement('style');
            style.textContent = css;
            document.head.appendChild(style);
          };
          if (document.head) add();
          else document.addEventListener('DOMContentLoaded', add);
        }, mode.css);
        await page.goto('/pro/suppression-compte');
        await expect(
          page.getByRole('heading', { level: 1, name: 'Supprimer votre compte MyWeli Pro' }),
          'the page did not render its own h1 (wrong DOM — vacuous scan)',
        ).toBeVisible();
        expect(await page.getByRole('link', { name: 'support@myweli.com' }).count(), 'the three addresses').toBe(3);

        // The vacuity guard for the mode itself. The reading copy is the 16px
        // `bodyLarge`: the Android mode doubles it; a 32px root does not move a
        // px token (WEB-SYSTEM §15 row 31) but does move every rem box, the
        // CTA's 48px floor among them.
        const read = await page.evaluate(() => {
          const p = document.querySelector('main > p:not(:first-of-type)') as HTMLElement;
          const cta = [...document.querySelectorAll('main a')].find((a) => a.textContent === 'Se connecter à l’Espace Pro') as HTMLElement;
          return {
            body: parseFloat(getComputedStyle(p).fontSize),
            root: parseFloat(getComputedStyle(document.documentElement).fontSize),
            ctaMin: parseFloat(getComputedStyle(cta).minHeight),
          };
        });
        if ('isMobile' in mode.use) {
          expect(read.body, 'the reading copy is not doubled — the mode did not apply').toBe(32);
        } else {
          expect(read.root, 'the root is not 32px — the mode did not apply').toBe(32);
          expect(read.ctaMin, 'the CTA’s rem floor did not follow the root').toBe(96);
        }

        expect(
          await page.evaluate(() => [window.innerWidth, window.innerHeight]),
          'the layout viewport grew past the screen — the page is wider than the phone',
        ).toEqual([PHONE_320.width, PHONE_320.height]);
        expect(await horizontalOverflow(page), 'the page scrolls sideways').toEqual([]);
        expect(await overflowingText(page), 'text spills out of its own box').toEqual([]);
        expect(await overflowingFlexRows(page), 'a nowrap flex row does not fit its own container').toEqual([]);
        expect(await verticalClipping(page), 'text is cut off the bottom of its own box').toEqual([]);
        expect(await truncationLosses(page), 'text is being truncated away').toEqual([]);

        // The five cannot see a number that sticks out to the LEFT: it makes
        // no sideways scroll. A browser `::marker` outside the text grows with
        // the text while the list's padding does not, so at doubled text
        // « 1. » landed in the 16px gutter, 6px from the screen's edge.
        const steps = await stepNumbersPastTheColumn(page);
        expect(steps.count, 'the four web steps (wrong DOM — vacuous check)').toBe(4);
        expect(steps.outside, 'a step number starts left of the text column').toEqual([]);
      });
    });
  }
});

/// Where each step number of `main > ol` starts, against `<main>`'s content
/// edge (its left padding: the page's 16px gutter). A number drawn as an
/// element is measured as one. A browser marker has no box, so its left is the
/// item's left minus the marker's text (« 1. », with the space the browser
/// adds) measured in the marker's own font, which is what lays it out.
async function stepNumbersPastTheColumn(page: Page) {
  return page.evaluate(() => {
    const main = document.querySelector('main') as HTMLElement;
    const edge = main.getBoundingClientRect().left + parseFloat(getComputedStyle(main).paddingLeft);
    const ctx = document.createElement('canvas').getContext('2d')!;
    const items = [...document.querySelectorAll<HTMLElement>('main > ol > li')];
    const outside: string[] = [];
    items.forEach((li) => {
      const n = [...li.parentElement!.children].indexOf(li) + 1;
      const s = getComputedStyle(li);
      let left: number;
      if (s.display === 'list-item' && s.listStyleType !== 'none' && s.listStylePosition === 'outside') {
        const m = getComputedStyle(li, '::marker');
        ctx.font = `${m.fontStyle} ${m.fontWeight} ${m.fontSize} ${m.fontFamily}`;
        left = li.getBoundingClientRect().left - ctx.measureText(`${n}. `).width;
      } else {
        left = (li.firstElementChild ?? li).getBoundingClientRect().left;
      }
      if (left < edge - 0.5) outside.push(`step ${n}: its number starts at ${left.toFixed(1)}px, the column at ${edge}px`);
    });
    return { count: items.length, outside };
  });
}

/// The sign-ins' code step with a long address (docs/design/web-code-sent-to.md).
///
/// The step names the address the code went to, and a browser never cuts
/// inside a word. So an address wider than the line did not break: in the
/// Android mode it pushed the layout viewport to **408×725**
/// (« aminata.kone@exemple.ci ») and **483×858** (« awa.kone.nouvelle@exemple.ci »)
/// on a 320×568 phone, on both sign-ins — measured on main (da6e947b) before a
/// line was written. No row of this file reached the step: the sign-in rows
/// measure each page as it opens, before an address is typed.
///
/// What the step must draw (SYSTEM.md §13.3, the app's `CodeSentTo`): the
/// sentence, then the address on a line of its own, with no period, broken only
/// at its seams — « aminata.kone » / « @exemple.ci ». What a screen reader hears
/// does not change: one paragraph, the sentence it always read, period included.
const CODE_STEP_TEXT = [{ name: 'normal text', use: {}, css: null }, ...DOUBLED_TEXT];
const CODE_STEP_LEAD = 'Entrez le code reçu par e-mail à';

/// [address, its lines at 32px in a 288px column]. At 16px each fits one line.
const LONG_ADDRESSES: [address: string, doubled: string[]][] = [
  ['aminata.kone@exemple.ci', ['aminata.kone', '@exemple.ci']],
  ['awa.kone.nouvelle@exemple.ci', ['awa.kone.nouvelle', '@exemple.ci']],
  // A piece wider than a line by itself: no seam can help, so `break-words`
  // cuts inside it — the fallback, and the app's limit too. Without it the
  // page grows to 332px. The only row that holds the fallback in a layout:
  // with the two above, removing `break-words` left this block green.
  ['ouattaraaminatakone@exemple.ci', ['ouattaraaminatako', 'ne@exemple.ci']],
];

/// The code step's paragraph as it is DRAWN: its visible text, line by line
/// (a line is the characters that share a top), and the drawn font size. Words
/// only a screen reader reads (`sr-only`: placed absolutely and clipped) are
/// not drawn, so they are not read here — see `Toast.tsx`'s `unseen`.
async function codeStepLines(page: Page, lead: string) {
  return page.evaluate((lead) => {
    const p = [...document.querySelectorAll('p')].find((el) => el.textContent?.includes(lead));
    if (!p) return null;
    const unseen = (node: Node) => {
      for (let el = node.parentElement; el && el !== p.parentElement; el = el.parentElement) {
        const s = getComputedStyle(el);
        if (s.position === 'absolute' && s.clip && s.clip !== 'auto') return true;
      }
      return false;
    };
    const rows = new Map<number, string>();
    let font = 0;
    const walker = document.createTreeWalker(p, NodeFilter.SHOW_TEXT);
    for (let t = walker.nextNode(); t; t = walker.nextNode()) {
      if (unseen(t)) continue;
      font = Math.max(font, parseFloat(getComputedStyle(t.parentElement!).fontSize));
      const s = t.nodeValue ?? '';
      for (let i = 0; i < s.length; i++) {
        const r = document.createRange();
        r.setStart(t, i);
        r.setEnd(t, i + 1);
        const rect = [...r.getClientRects()].find((x) => x.width > 0);
        if (!rect) continue; // a space the line ended on
        const top = Math.round(rect.top);
        rows.set(top, (rows.get(top) ?? '') + s[i]);
      }
    }
    return {
      lines: [...rows.entries()].sort((a, b) => a[0] - b[0]).map(([, text]) => text.trim()),
      font,
      root: parseFloat(getComputedStyle(document.documentElement).fontSize),
    };
  }, lead);
}

test.describe('the sign-ins’ code step with a long address (web-code-sent-to)', () => {
  for (const mode of CODE_STEP_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      for (const [surface, url] of [['the sign-in', '/connexion'], ['the Pro sign-in', '/pro/connexion']]) {
        for (const [address, doubled] of LONG_ADDRESSES) {
          test(`${mode.name} — ${surface}: « ${address} » on a line of its own, broken at its seams, at 320×568`, async ({ page }) => {
            if (mode.css) {
              await page.addInitScript((css) => {
                const add = () => {
                  const style = document.createElement('style');
                  style.textContent = css;
                  document.head.appendChild(style);
                };
                if (document.head) add();
                else document.addEventListener('DOMContentLoaded', add);
              }, mode.css);
            }
            await page.goto(url);
            await page.getByLabel('Votre e-mail').fill(address);
            await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
            await expect(page.getByLabel('Code à 6 chiffres'), 'the code step did not open (wrong DOM — vacuous scan)').toBeVisible();

            // What a screen reader hears, before and after: one paragraph, the
            // whole sentence, period included — never the drawing's two runs.
            expect(await page.locator('p', { hasText: CODE_STEP_LEAD }).ariaSnapshot()).toBe(
              `- paragraph: ${CODE_STEP_LEAD} ${address}.`,
            );

            const read = await codeStepLines(page, CODE_STEP_LEAD);
            expect(read, 'the code step’s sentence is not on the page').not.toBeNull();
            // The vacuity guard for the mode, read at the moment of measuring:
            // Chromium's autosizer recomputes on DOM changes (WEB-SYSTEM §9).
            const androidMode = 'isMobile' in mode.use;
            if (androidMode) expect(read!.font, 'the address is not doubled — the mode did not apply').toBe(32);
            else expect(read!.font, 'the address is not at its normal size').toBe(16);
            if (mode.css && !androidMode) expect(read!.root, 'the root is not 32px — the mode did not apply').toBe(32);

            expect(
              await page.evaluate(() => [window.innerWidth, window.innerHeight]),
              'the layout viewport grew past the screen — the address is wider than the phone',
            ).toEqual([PHONE_320.width, PHONE_320.height]);
            expect(await horizontalOverflow(page), 'the page scrolls sideways').toEqual([]);
            expect(await overflowingText(page), 'text spills out of its own box').toEqual([]);

            // The sentence ends a line of its own: the address never starts on
            // a line the sentence has begun (« par e-mail à awa » / « .kone… »).
            const lines = read!.lines;
            let i = 0;
            let lead = '';
            while (i < lines.length && lead !== CODE_STEP_LEAD) lead = lead ? `${lead} ${lines[i++]}` : lines[i++];
            expect(lead, `the address shares a line with the sentence: ${JSON.stringify(lines)}`).toBe(CODE_STEP_LEAD);
            // Then the address, line by line: whole when it fits, else cut only
            // at its seams — and no period drawn after it.
            expect(lines.slice(i), 'the address, line by line').toEqual(androidMode ? doubled : [address]);
          });
        }
      }
    });
  }
});

/// Every other place on the website that draws an e-mail address
/// (docs/design/web-email-seams.md, §9's rule: an address breaks only before
/// its « @ » or a « . » of its name part; a sentence that names one gives it a
/// line of its own).
///
/// #898 measured the code step and named four other places; a sweep found
/// twelve. Measured on #898's head (`a36f06d8`) before a line was written, at
/// 320×568 in the Android mode: the roster, the sidebar and Profil cut the
/// address anywhere (`break-all`: « aminat » / « a.kone » / « @exem » / « ple.ci »,
/// and at 1024 even with normal text, « aminata.kone@exem » / « ple.ci »); the two
/// dialogs drew it off the screen (to 437 px; a fixed dialog does not grow the
/// page, so nothing saw it); « Alertes par e-mail » grew the page to 450×799,
/// `/mon-compte/donnees` to 520×923, `/mentions-legales` to 343 and `/support`
/// to 352; the team's toast ran off both edges.
///
/// **What a screen reader is given is read off Chromium's own tree (CDP), not
/// Playwright's**: Playwright computes its own names and hides what Chromium
/// does to a `<wbr>` — a text node per piece, and a space in a link's name
/// (« support@ myweli.com », today's `Email`).
const SEAM_ADDRESSES = ['aminata.kone@exemple.ci', 'awa.kone.nouvelle@exemple.ci'];
/// A name piece wider than a line by itself: no seam can help, so the
/// `break-words` fallback cuts inside it — and only inside it.
const WIDE_PIECE = 'ouattaraaminatakone@exemple.ci';
const SEAM_TEXT = CODE_STEP_TEXT;
const PRO_DESKTOP = { width: 1024, height: 768 };

/// Where an address may break: before its last « @ », and before each « . »
/// of its name part (the first of a run of dots). Written here, not imported:
/// the gate must not take the rule from the code it checks.
function seamsOf(address: string): number[] {
  const at = address.lastIndexOf('@');
  const seams = [at];
  for (let i = 1; i < at; i++) if (address[i] === '.' && address[i - 1] !== '.') seams.push(i);
  return seams;
}

/// The index of every break the drawing made, from its lines.
function breaksOf(lines: string[]): number[] {
  const out: number[] = [];
  let i = 0;
  for (const line of lines.slice(0, -1)) out.push((i += line.length));
  return out;
}

async function inMode(page: Page, css: string | null) {
  if (!css) return;
  await page.addInitScript((css) => {
    const add = () => {
      const style = document.createElement('style');
      style.textContent = css;
      document.head.appendChild(style);
    };
    if (document.head) add();
    else document.addEventListener('DOMContentLoaded', add);
  }, css);
}

/// Puts `to` wherever the API's JSON says one of `from`: the stub's accounts
/// keep their own addresses, the page draws a long one.
async function serveAddress(page: Page, from: string[], to: string) {
  await page.route('**/api/**', async (route) => {
    const r = await route.fetch();
    if (!(r.headers()['content-type'] ?? '').includes('json')) return route.fulfill({ response: r });
    let body = await r.text();
    for (const f of from) body = body.split(f).join(to);
    await route.fulfill({ response: r, body });
  });
}

type DrawnAddress = {
  lines: string[];
  font: number;
  /// The right edge of its drawn text; of the column it is laid out in (the
  /// content edge of its nearest block, not its own inline box, which grows
  /// with the text); and of the screen.
  textRight: number;
  boxRight: number;
  /// The box whose content edge `boxRight` is, for the failure message.
  column: string;
  screen: number;
  /// No character outside the address is drawn on one of its lines.
  ownLine: boolean;
};

/// Every element under `scope` that DRAWS `address`: its text is the address
/// alone and it is drawn (not the screen reader's clipped copy, not a closed
/// drawer). The innermost ones, each read line by line (a line is the
/// characters that share a top).
async function drawnAddresses(page: Page, address: string, scope: string): Promise<DrawnAddress[]> {
  return page.evaluate(
    ([address, scope]) => {
      const root = document.querySelector(scope);
      if (!root) return [];
      const clipped = (node: Node) => {
        for (let el = node.parentElement; el; el = el.parentElement) {
          const s = getComputedStyle(el);
          if (s.position === 'absolute' && s.clip && s.clip !== 'auto') return true;
        }
        return false;
      };
      const chars = (host: Element) => {
        const out: { ch: string; top: number; right: number; node: Node }[] = [];
        const walker = document.createTreeWalker(host, NodeFilter.SHOW_TEXT);
        for (let t = walker.nextNode(); t; t = walker.nextNode()) {
          if (clipped(t)) continue;
          const s = t.nodeValue ?? '';
          for (let i = 0; i < s.length; i++) {
            const r = document.createRange();
            r.setStart(t, i);
            r.setEnd(t, i + 1);
            const rect = [...r.getClientRects()].find((x) => x.width > 0);
            if (rect && rect.right > 0) out.push({ ch: s[i], top: Math.round(rect.top), right: rect.right, node: t });
          }
        }
        return out;
      };
      const all = [...root.querySelectorAll('*')].filter(
        (el) => el.textContent === address && chars(el).length === address.length,
      );
      const inner = all.filter((el) => !all.some((o) => o !== el && el.contains(o)));
      return inner.map((el) => {
        const own = chars(el);
        const rows = new Map<number, string>();
        for (const c of own) rows.set(c.top, (rows.get(c.top) ?? '') + c.ch);
        const tops = new Set(own.map((c) => c.top));
        const block = el.closest('p, li, dd, td, [role="cell"], div') ?? el;
        const others = chars(block.closest('[aria-hidden="true"]')?.parentElement ?? block).filter(
          (c) => !el.contains(c.node) && c.ch.trim() !== '',
        );
        return {
          lines: [...rows.entries()].sort((a, b) => a[0] - b[0]).map(([, x]) => x),
          font: Math.max(...[...el.querySelectorAll('*'), el].map((e) => parseFloat(getComputedStyle(e).fontSize))),
          textRight: Math.round(Math.max(...own.map((c) => c.right))),
          // The tightest content edge among the boxes it is laid out in, up
          // to the first that scrolls or clips sideways (the roster's table
          // scroller): a flex item that cannot shrink below its text
          // overflows its row by the text's excess, so its own box would
          // hide the spill (the data row without `min-w-0`, by 1 px).
          ...(() => {
            let edge = Infinity;
            let column = '';
            for (let a: Element | null = el; a && a !== document.body; a = a.parentElement) {
              const s = getComputedStyle(a);
              const r = a.getBoundingClientRect();
              // An inline box grows with its text, and a `contents` or empty
              // box lays nothing out: neither is a column.
              if (s.display !== 'inline' && s.display !== 'contents' && r.width > 0) {
                const right = r.right - parseFloat(s.paddingRight) - parseFloat(s.borderRightWidth);
                if (right < edge) {
                  edge = right;
                  column = `<${a.tagName.toLowerCase()} class="${(a.getAttribute('class') ?? '').slice(0, 60)}">`;
                }
              }
              if (s.overflowX !== 'visible') break;
            }
            return { boxRight: Math.round(edge), column };
          })(),
          screen: window.screen.width,
          ownLine: !others.some((c) => [...tops].some((t) => Math.abs(t - c.top) <= 1)),
        };
      });
    },
    [address, scope] as const,
  );
}

/// What Chromium gives a screen reader: every node of its accessibility tree
/// that is not ignored, with its role and name.
async function heardByChromium(page: Page) {
  const cdp = await page.context().newCDPSession(page);
  const { nodes } = (await cdp.send('Accessibility.getFullAXTree')) as {
    nodes: { ignored: boolean; role?: { value: string }; name?: { value: unknown } }[];
  };
  await cdp.detach();
  return nodes
    .filter((n) => !n.ignored)
    .map((n) => ({ role: n.role?.value ?? '', name: String(n.name?.value ?? '') }));
}

/// The address reaches a screen reader whole: never as its pieces (a text node
/// per `<wbr>`), and a link that draws it is named exactly it.
async function expectHeardWhole(page: Page, address: string, links = 0) {
  const heard = await heardByChromium(page);
  const cuts = seamsOf(address).sort((a, b) => a - b);
  const pieces = [0, ...cuts].map((from, i) => address.slice(from, [...cuts, address.length][i])).filter(Boolean);
  expect(
    heard.filter((n) => n.role === 'StaticText' && pieces.includes(n.name.trim())).map((n) => n.name),
    'a screen reader is given the address in pieces',
  ).toEqual([]);
  expect(heard.some((n) => n.name.includes(address)), 'a screen reader is not given the address').toBe(true);
  if (links) {
    const named = heard.filter((n) => n.role === 'link' && n.name.replace(/\s+/g, '').includes(address));
    expect(named.map((n) => n.name), 'the link is not named exactly the address').toEqual(Array(links).fill(address));
  }
}

/// Drawn at its seams only, inside its box and the screen; broken at least
/// once when `broken` (the vacuity guard: a check of breaks that never break
/// proves nothing); on a line of its own in a sentence.
function expectDrawnAtItsSeams(
  d: DrawnAddress,
  address: string,
  opts: { font: number; broken: boolean; sentence?: boolean },
) {
  expect(d.font, 'the address is not at the size this mode draws it — the mode did not apply').toBe(opts.font);
  expect(d.lines.join(''), 'the address’s lines do not spell it').toBe(address);
  const seams = seamsOf(address);
  const at = address.lastIndexOf('@');
  const outside = breaksOf(d.lines).filter((i) => !seams.includes(i));
  if (address === WIDE_PIECE) {
    // Only the name piece that is wider than a line may be cut inside.
    expect(outside.filter((i) => i > at), `cut inside its domain: ${JSON.stringify(d.lines)}`).toEqual([]);
  } else {
    expect(outside, `broken outside its seams: ${JSON.stringify(d.lines)}`).toEqual([]);
  }
  if (opts.broken) expect(d.lines.length, 'the address never broke here (vacuous)').toBeGreaterThan(1);
  expect(d.textRight, `the address spills its column: ${JSON.stringify(d)}`).toBeLessThanOrEqual(d.boxRight + 1);
  expect(d.textRight, `the address runs off the screen: ${JSON.stringify(d)}`).toBeLessThanOrEqual(d.screen + 1);
  if (opts.sentence) expect(d.ownLine, `the address shares a line with its sentence: ${JSON.stringify(d.lines)}`).toBe(true);
}

async function expectScreenSize(page: Page, vp: { width: number; height: number }) {
  expect(
    await page.evaluate(() => [window.innerWidth, window.innerHeight]),
    'the layout viewport grew past the screen — something is wider than the phone',
  ).toEqual([vp.width, vp.height]);
  expect(await horizontalOverflow(page), 'the page scrolls sideways').toEqual([]);
}

const longMember = (email: string) => ({
  id: 'm-long',
  providerId: 'p1',
  accountId: null,
  email,
  role: 'staff',
  artistId: null,
  artistName: null,
  status: 'invited',
  invitedAt: '2026-11-20T00:00:00.000Z',
  acceptedAt: null,
  revokedAt: null,
  expiresAt: '2026-12-20T00:00:00.000Z',
  expired: false,
  resendsLeft: 3,
});

test.describe('every other place that draws an address (web-email-seams)', () => {
  for (const mode of SEAM_TEXT) {
    const android = 'isMobile' in mode.use;
    /// The drawn size of a token in this mode: doubled by Android's setting,
    /// untouched by a 32px root (the type tokens are px, §9).
    const size = (px: number) => (android ? 2 * px : px);

    test.describe(mode.name, () => {
      for (const vp of [PHONE_320, PRO_DESKTOP]) {
        test.describe(`${vp.width}`, () => {
          test.use({ viewport: vp, ...mode.use });
          const addresses = vp === PHONE_320 ? [...SEAM_ADDRESSES, WIDE_PIECE] : SEAM_ADDRESSES;

          for (const address of addresses) {
            test(`${mode.name} at ${vp.width} — Équipe: « ${address} » in the roster, both dialogs and the toast`, async ({ page }) => {
              await inMode(page, mode.css);
              await page.route('**/api/pro/members', async (route) => {
                if (route.request().method() !== 'GET') return route.fallback();
                const r = await route.fetch();
                const json = await r.json();
                json.items.push(longMember(address));
                await route.fulfill({ response: r, json });
              });
              await page.route('**/api/pro/members/m-long/resend', (route) =>
                route.fulfill({ status: 200, json: longMember(address) }),
              );
              await signInPro(page);
              await page.goto('/pro/equipe');
              const dots = page.getByRole('button', { name: `Actions pour ${address}` });
              await expect(dots, 'the long member is not in the roster (wrong DOM — vacuous scan)').toBeVisible();

              const roster = await drawnAddresses(page, address, '[role="table"]');
              expect(roster.length, 'the roster draws the address once').toBe(1);
              expectDrawnAtItsSeams(roster[0], address, { font: size(14), broken: android });
              await expectHeardWhole(page, address);
              await expectScreenSize(page, vp);

              if (vp === PHONE_320) {
                await dots.click();
                await page.getByRole('button', { name: 'Changer le rôle' }).click();
                const roleDialog = await drawnAddresses(page, address, '[role="dialog"]');
                expect(roleDialog.length, '« Changer le rôle » draws the address once').toBe(1);
                expectDrawnAtItsSeams(roleDialog[0], address, { font: size(14), broken: android });
                await page.keyboard.press('Escape');
                await expect(page.getByRole('dialog')).toBeHidden();

                await dots.click();
                await page.getByRole('button', { name: 'Révoquer l’accès' }).click();
                const revoke = await drawnAddresses(page, address, '[role="dialog"]');
                expect(revoke.length, '« Révoquer l’accès » draws the address once').toBe(1);
                expectDrawnAtItsSeams(revoke[0], address, { font: size(14), broken: android, sentence: true });
                // Rename-tolerant: pro.spec's profil journey renames the shared
                // stub salon to « Beauté Divine Web », in whatever order the
                // workers run.
                expect(
                  await page.getByRole('dialog').locator('p').first().ariaSnapshot(),
                  'what a screen reader hears of the sentence',
                ).toMatch(
                  new RegExp(
                    `^- paragraph: ${address.replace(/\./g, '\\.')} perdra immédiatement l’accès à Beauté Divine( Web)?\\. Son compte MyWeli n’est pas supprimé\\.$`,
                  ),
                );
                await expectHeardWhole(page, address);
                await page.keyboard.press('Escape');
                await expect(page.getByRole('dialog')).toBeHidden();

                await dots.click();
                await page.getByRole('button', { name: /Renvoyer l’invitation/ }).click();
                const toast = page.getByRole('status').filter({ hasText: 'Invitation renvoyée' });
                await expect(toast).toHaveText('Invitation renvoyée.');
                const pill = await toast.locator('div').first().boundingBox();
                expect(pill!.x, 'the toast runs off the left edge').toBeGreaterThanOrEqual(0);
                expect(pill!.x + pill!.width, 'the toast runs off the right edge').toBeLessThanOrEqual(vp.width);
              }
            });

            test(`${mode.name} at ${vp.width} — a member’s own address: « ${address} » in the sidebar and Profil`, async ({ page }) => {
              await inMode(page, mode.css);
              await serveAddress(page, ['fatou.reception@equipe.test'], address);
              await signInPro(page, 'fatou.reception@equipe.test');
              await page.goto('/pro/profil');
              await expect(page.getByRole('heading', { level: 1, name: 'Profil' })).toBeVisible();

              const profil = await drawnAddresses(page, address, 'main');
              expect(profil.length, 'Profil draws the address once').toBe(1);
              // Profil's column is wide at 1024: there the address fits whole.
              expectDrawnAtItsSeams(profil[0], address, { font: size(14), broken: android && vp === PHONE_320 });
              await expectScreenSize(page, vp);

              if (vp === PHONE_320) {
                // The drawer slides in; without the motion it is where it stops.
                await page.emulateMedia({ reducedMotion: 'reduce' });
                await page.getByRole('button', { name: 'Ouvrir le menu' }).click();
                await expect
                  .poll(() => page.locator('aside').evaluate((el) => el.getBoundingClientRect().left))
                  .toBe(0);
              }
              const sidebar = await drawnAddresses(page, address, 'aside');
              expect(sidebar.length, 'the sidebar draws the address once').toBe(1);
              expectDrawnAtItsSeams(sidebar[0], address, { font: size(12), broken: android });
              await expectHeardWhole(page, address);
            });
          }
        });
      }

      test.describe('320', () => {
        test.use({ viewport: PHONE_320, ...mode.use });

        // The wide piece here too: with the two others every piece fits these
        // columns, so the fallback and the `min-w-0` that lets it narrow a
        // flex item went untested (two mutations survived, web-email-seams.md §6).
        for (const address of [...SEAM_ADDRESSES, WIDE_PIECE]) {
          test(`${mode.name} at 320 — « Alertes par e-mail »: « ${address} » ends the sentence on a line of its own`, async ({ page }) => {
            await inMode(page, mode.css);
            await serveAddress(page, ['salon@example.com'], address);
            await signInPro(page);
            await page.goto('/pro/notifications');
            await expect(page.getByRole('switch', { name: 'Alertes par e-mail' })).toBeVisible();

            const drawn = await drawnAddresses(page, address, 'main');
            expect(drawn.length, '« Alertes par e-mail » draws the address once').toBe(1);
            expectDrawnAtItsSeams(drawn[0], address, { font: size(12), broken: android, sentence: true });
            expect(
              await page.locator('p', { hasText: 'nous vous écrivons à' }).first().ariaSnapshot(),
              'what a screen reader hears of the sentence',
            ).toBe(
              `- paragraph: Si une notification de l’app MyWeli Pro ne peut pas vous parvenir (nouvelle demande, report, annulation, justificatif d’acompte), nous vous écrivons à ${address}.`,
            );
            await expectHeardWhole(page, address);
            await expectScreenSize(page, PHONE_320);
          });

          test(`${mode.name} at 320 — the client’s account: « ${address} » on /mon-compte and /mon-compte/donnees`, async ({ page }) => {
            await inMode(page, mode.css);
            await serveAddress(page, ['awa@example.com', 'client@example.com'], address);
            await signInConsumer(page);
            await expect(page.getByRole('heading', { level: 2, name: 'Mes rendez-vous' })).toBeVisible();

            const account = await drawnAddresses(page, address, 'main');
            expect(account.length, '/mon-compte draws the address once').toBe(1);
            expectDrawnAtItsSeams(account[0], address, { font: size(14), broken: android });
            await expectHeardWhole(page, address);
            // The page keeps the screen's size: #902 left this out, because in
            // the Android mode « Exporter mes données » (`shrink-0`) grew it to
            // 466 with ANY address (web-dialogs-toast-doubled-text.md §2.1).
            await expectScreenSize(page, PHONE_320);

            await page.goto('/mon-compte/donnees');
            await expect(page.getByRole('heading', { level: 1, name: 'Mes données' })).toBeVisible();
            const data = await drawnAddresses(page, address, 'main');
            expect(data.length, '/mon-compte/donnees draws the address once').toBe(1);
            expectDrawnAtItsSeams(data[0], address, { font: size(14), broken: android });
            await expectHeardWhole(page, address);
            await expectScreenSize(page, PHONE_320);
          });
        }

        test(`${mode.name} at 320 — the support address on /pro/suppression-compte, /mentions-legales and /support`, async ({ page }) => {
          await inMode(page, mode.css);
          for (const [path, count] of [
            ['/pro/suppression-compte', 3],
            ['/mentions-legales', 1],
            ['/support', 1],
          ] as const) {
            await page.goto(path);
            await expect(page.getByRole('heading', { level: 1 }), `${path} did not render (wrong DOM — vacuous scan)`).toBeVisible();
            const drawn = await drawnAddresses(page, 'support@myweli.com', 'main');
            expect(drawn.length, `${path} draws the address ${count} time(s)`).toBe(count);
            for (const d of drawn) expectDrawnAtItsSeams(d, 'support@myweli.com', { font: size(16), broken: android });
            await expectHeardWhole(page, 'support@myweli.com', count);
            await expectScreenSize(page, PHONE_320);
          }
        });
      });
    });
  }
});

/// The « Signaler » forms at doubled text (docs/design/web-report-rows-doubled-text.md).
///
/// A review's « Signaler » opens a form under it: a reason field, then
/// « Annuler » and « Signaler » in a `justify-end` row. Measured on `main`
/// before the change, at 320×568: the row did not wrap, so on the salon page
/// the open form could not be narrower than its two buttons and grew the
/// layout viewport to 428×760 in the Android mode (and, at normal text, ran
/// into its card's padding and squeezed the date to three lines); on
/// `/pro/avis` the buttons ran out at the row's START — « Annuler » outside its
/// panel at normal text, from x −37 in the Android mode, where no page can be
/// scrolled to, so the viewport did not grow and only the button's own box
/// tells. With the 32 px root `/pro/avis` was 489 px wide before anything
/// opened: the distribution list's `min-w-56`, 448 px at that root.
const REPORT_FORM_TEXT = [{ name: 'normal text', use: {}, css: null }, ...DOUBLED_TEXT];

const REPORT_FORMS = [
  {
    surface: 'the salon page',
    url: '/beaute-divine',
    pro: false,
    anchor: (page: Page) => page.getByRole('heading', { name: 'Beauté Divine' }).first(),
    review: (page: Page) =>
      page.locator('section', { has: page.getByRole('heading', { name: /^Avis \(/ }) }).locator('li').first(),
  },
  {
    surface: '/pro/avis',
    url: '/pro/avis',
    pro: true,
    anchor: (page: Page) => page.getByRole('heading', { name: 'Avis', exact: true }),
    review: (page: Page) => page.locator('main li').filter({ hasText: 'Service impeccable' }).first(),
  },
] as const;

/// The open form, read in one evaluation so the drawn sizes are the ones the
/// geometry was laid out with (Chromium's autosizer recomputes on DOM changes,
/// WEB-SYSTEM §9): the review card's content box, the form's, the two buttons,
/// their drawn size, the root's, and — on the salon page — the date's lines.
async function reportForm(review: import('@playwright/test').Locator) {
  return review.evaluate((li) => {
    const box = (el: Element) => {
      const r = el.getBoundingClientRect();
      return { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
    };
    const content = (el: Element) => {
      const r = el.getBoundingClientRect();
      const s = getComputedStyle(el);
      return {
        left: r.left + parseFloat(s.borderLeftWidth) + parseFloat(s.paddingLeft),
        right: r.right - parseFloat(s.borderRightWidth) - parseFloat(s.paddingRight),
      };
    };
    const input = li.querySelector('input[aria-label="Raison du signalement"]');
    if (!input) return null;
    const form = input.parentElement!;
    const buttons = Array.from(form.querySelectorAll('button')).map((b) => ({
      text: (b.textContent ?? '').trim(),
      font: parseFloat(getComputedStyle(b).fontSize),
      ...box(b),
    }));
    // The salon page's date shares the form's row; /pro/avis has none there.
    const row = form.parentElement!.parentElement!;
    const date = row.matches('.justify-between') ? row.querySelector(':scope > p') : null;
    let dateLines = 0;
    if (date) {
      const range = document.createRange();
      range.selectNodeContents(date);
      dateLines = new Set(Array.from(range.getClientRects(), (r) => Math.round(r.top))).size;
    }
    return {
      card: content(li),
      form: box(form),
      formContent: content(form),
      buttons,
      dateLines: date ? dateLines : null,
      root: parseFloat(getComputedStyle(document.documentElement).fontSize),
    };
  });
}

test.describe('the « Signaler » forms at doubled text (web-report-rows-doubled-text)', () => {
  for (const mode of REPORT_FORM_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      for (const f of REPORT_FORMS) {
        test(`${mode.name} — ${f.surface}: the open form keeps to its card and the screen at 320×568`, async ({ page }) => {
          if (mode.css) {
            await page.addInitScript((css) => {
              const add = () => {
                const style = document.createElement('style');
                style.textContent = css;
                document.head.appendChild(style);
              };
              if (document.head) add();
              else document.addEventListener('DOMContentLoaded', add);
            }, mode.css);
          }
          if (f.pro) await signInPro(page);
          else await serveStubImages(page);
          await page.goto(f.url);
          await expect(f.anchor(page), `${f.url} did not render its own page (wrong DOM — vacuous scan)`).toBeVisible();

          const review = f.review(page);
          await expect(review, 'the review is not on the page — nothing below would be measured').toBeVisible();
          // From the keyboard: on the salon page the fixed « Réserver » bar may
          // stand over the link, and the form is what is measured, not the tap.
          await review.getByRole('button', { name: 'Signaler' }).focus();
          await page.keyboard.press('Enter');
          await expect(review.getByLabel('Raison du signalement'), 'the form did not open').toBeVisible();

          const read = await reportForm(review);
          expect(read, 'the open form was not found in the review').not.toBeNull();
          expect(read!.buttons.map((b) => b.text), 'the form’s buttons').toEqual(['Annuler', 'Signaler']);
          // The vacuity guard for the mode, read with the geometry.
          const androidMode = 'isMobile' in mode.use;
          for (const b of read!.buttons) {
            expect(b.font, `« ${b.text} » is not at the size this mode draws`).toBe(androidMode ? 28 : 14);
          }
          // The Android mode doubles the root's drawn size too, so the root
          // tells the other two apart only.
          if (!androidMode) expect(read!.root, 'the root is not at the size this mode sets').toBe(mode.css ? 32 : 16);

          expect(
            await page.evaluate(() => [window.innerWidth, window.innerHeight]),
            'the layout viewport grew past the screen — fixed bars and toasts are placed off it',
          ).toEqual([PHONE_320.width, PHONE_320.height]);
          expect(await horizontalOverflow(page), 'the page scrolls sideways').toEqual([]);

          expect(read!.form.left, 'the form starts before its card’s content edge').toBeGreaterThanOrEqual(read!.card.left - HAIR);
          expect(read!.form.right, 'the form runs past its card’s content edge').toBeLessThanOrEqual(read!.card.right + HAIR);
          for (const b of read!.buttons) {
            expect(b.left, `« ${b.text} » starts outside its form`).toBeGreaterThanOrEqual(read!.formContent.left - HAIR);
            expect(b.right, `« ${b.text} » runs past its form`).toBeLessThanOrEqual(read!.formContent.right + HAIR);
            expect(b.left, `« ${b.text} » starts off the screen`).toBeGreaterThanOrEqual(-HAIR);
            expect(b.right, `« ${b.text} » runs off the screen`).toBeLessThanOrEqual(PHONE_320.width + HAIR);
          }
          if (androidMode) {
            // Two 150 px buttons cannot share a 240 or 166 px row: the guard
            // that the wrap, and not a roomier row, is what passed above.
            const [cancel, send] = read!.buttons;
            expect(send.top, 'the two buttons share a line — the wrap is not what is tested').toBeGreaterThanOrEqual(cancel.bottom);
            expect(send.top - cancel.bottom, 'the two lines are under 8 px apart (SYSTEM.md §13.2)').toBeGreaterThanOrEqual(ADJACENT - HAIR);
          }
          if (!f.pro) {
            expect(read!.dateLines, 'the date is squeezed beside the open form').toBe(1);
            // Beside the date or alone on its line, the form keeps to the
            // right, where « Signaler » was (`ml-auto`): without it the row's
            // `justify-between` puts a lone item at the left.
            expect(read!.form.right, 'the open form does not keep to the right of its card').toBeGreaterThanOrEqual(
              read!.card.right - HAIR,
            );
          }

          expect(await overflowingText(page), 'text spills out of its own box').toEqual([]);
          expect(await overflowingFlexRows(page), 'a nowrap flex row does not fit its own container').toEqual([]);
          expect(await verticalClipping(page), 'text is cut off the bottom of its own box').toEqual([]);
          // One declared loss is excused, on the Pro page only: the sidebar's
          // salon switcher (`ProSidebar.tsx`, `// clip-ok:`, chrome in a 240 px
          // rail, its full name in the button's accessible name and on
          // /pro/profil). In the Android mode « Beauté Divine » is cut there,
          // 156 of 174 px. Matched by the name the switcher shows NOW, read off
          // the page: pro.spec renames the stub's salon to « Beauté Divine
          // Web » from another worker (see roles.spec). Anything else
          // truncated still fails.
          const switcher = f.pro
            ? await page.evaluate(
                () =>
                  document
                    .querySelector('button[aria-label="Changer de salon"] > span.truncate')
                    ?.textContent?.trim() ?? null,
              )
            : null;
          const losses = (await truncationLosses(page)).filter(
            (l) => !(switcher && l.startsWith(`<span class="truncate"> "${switcher.slice(0, 40)}"`)),
          );
          expect(losses, 'text is being truncated away').toEqual([]);

          // Reachable: « Annuler » pressed closes the form.
          await review.getByRole('button', { name: 'Annuler' }).click();
          await expect(review.getByLabel('Raison du signalement'), '« Annuler » did not close the form').toHaveCount(0);
        });
      }
    });
  }
});

/// The dialogs, the toast and `/mon-compte` at doubled text
/// (docs/design/web-dialogs-toast-doubled-text.md; WEB-SYSTEM §8, §9, §15 row
/// 40). #902's §7 named three overflows that are not about addresses; measured
/// at 320×568 on its head (`764e7598`) before a line was written:
///
/// - `/mon-compte` grew the layout viewport to 466×828 in the Android mode
///   (« Exporter mes données », `shrink-0`), and behind it to 324×576 (the
///   heading « Confidentialité », one word wider than its column).
/// - A dialog taller than the screen was cut at both ends and nothing
///   scrolled: « Changer le rôle » 988–1,194 px tall in the Android mode,
///   « Annuler » unpressable; « Inviter un membre » with « Collaborateur » 716
///   px tall at NORMAL text, « Envoyer l’invitation » unreachable. Its fiche
///   row ran « Créer une fiche » to x 330 and « Créer » to 343 at normal text;
///   five footers put « Annuler » off the left at 200 % (to x −67). A fixed
///   dialog does not grow the page, so no page gate saw any of it.
/// - The toast's pill, as wide as its longest word, ran x −34 to 354 with a
///   one-word salon name in the Android mode.

/// Every control of the open dialog `name`, read in its panel: the panel is
/// wholly on the screen; no control runs past the panel's content edge; no
/// select or date/time field is squeezed narrower than its own drawing while
/// the panel has the room (a row that does not wrap squeezes its `min-w-0`
/// fields side by side instead of running past the panel: the mutation pass
/// found the date and time of « Nouveau rendez-vous » cut that way, which the
/// two checks before it could not see); each control, scrolled into view
/// inside the panel, is wholly on the screen (a person can reach it).
/// `scrolls`: the panel's content is taller than its box, so the scroll is
/// what is under test (the vacuity guard).
async function expectDialogUsable(page: Page, name: string, opts: { title: number; scrolls?: boolean }) {
  const dialog = page.getByRole('dialog', { name });
  await expect(dialog, `« ${name} » did not open`).toBeVisible();
  const read = await dialog.evaluate((d) => {
    const panel = d.querySelector<HTMLElement>(':scope > [tabindex="-1"]')!;
    const p = panel.getBoundingClientRect();
    const s = getComputedStyle(panel);
    const content = {
      left: p.left + parseFloat(s.borderLeftWidth) + parseFloat(s.paddingLeft),
      right: p.right - parseFloat(s.borderRightWidth) - parseFloat(s.paddingRight),
    };
    const label = (e: Element) =>
      ((e as HTMLInputElement).placeholder || e.getAttribute('aria-label') || e.textContent || e.tagName).trim().slice(0, 30);
    const controls = [...panel.querySelectorAll<HTMLElement>('h2, button, select, input, textarea, a[href]')].filter(
      (e) => e.getBoundingClientRect().width > 0,
    );
    const past = controls
      .filter((e) => {
        const b = e.getBoundingClientRect();
        return b.left < content.left - 1 || b.right > content.right + 1;
      })
      .map((e) => `${label(e)} [${Math.round(e.getBoundingClientRect().left)}, ${Math.round(e.getBoundingClientRect().right)}]`);
    // A native field draws one line and cannot wrap: narrower than its own
    // drawing, it cuts it. Its natural width is read in place (the field
    // sized to `max-content` for the read, then given back its style), so it
    // keeps its fonts — and in the Android mode its text cluster's doubling.
    const squeezed: string[] = [];
    for (const e of panel.querySelectorAll<HTMLElement>('select, input[type="date"], input[type="time"], input[type="datetime-local"]')) {
      const cs = getComputedStyle(e);
      const box = e.getBoundingClientRect();
      if (!box.width || cs.position === 'absolute' || cs.opacity === '0') continue;
      const before = e.getAttribute('style');
      e.style.setProperty('width', 'max-content', 'important');
      e.style.setProperty('min-width', '0', 'important');
      e.style.setProperty('max-width', 'none', 'important');
      e.style.setProperty('flex', 'none', 'important');
      const natural = e.getBoundingClientRect().width;
      if (before === null) e.removeAttribute('style');
      else e.setAttribute('style', before);
      const room = content.right - content.left;
      if (box.width < Math.min(natural, room) - 1) {
        squeezed.push(`${label(e)}: ${Math.round(box.width)} px of its ${Math.round(natural)} (room ${Math.round(room)})`);
      }
    }
    const unreachable: string[] = [];
    for (const e of controls) {
      e.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      const b = e.getBoundingClientRect();
      if (b.left < -0.5 || b.top < -0.5 || b.right > innerWidth + 0.5 || b.bottom > innerHeight + 0.5) {
        unreachable.push(`${label(e)} [${[b.left, b.top, b.right, b.bottom].map(Math.round).join(', ')}]`);
      }
    }
    panel.scrollTop = 0;
    return {
      panel: [p.left, p.top, p.right, p.bottom].map(Math.round),
      screen: [innerWidth, innerHeight],
      title: parseFloat(getComputedStyle(panel.querySelector('h2')!).fontSize),
      scrollable: panel.scrollHeight > panel.clientHeight + 1,
      past,
      squeezed,
      unreachable,
    };
  });
  expect(read.title, `« ${name} »: the title is not at this mode's size — the mode did not apply`).toBe(opts.title);
  const [left, top, right, bottom] = read.panel;
  expect(
    left >= 0 && top >= 0 && right <= read.screen[0] && bottom <= read.screen[1],
    `« ${name} »: the panel is not wholly on the screen: ${JSON.stringify(read)}`,
  ).toBe(true);
  expect(read.past, `« ${name} »: controls past the panel`).toEqual([]);
  expect(read.squeezed, `« ${name} »: native fields squeezed narrower than their drawing`).toEqual([]);
  expect(read.unreachable, `« ${name} »: controls a person cannot bring on the screen`).toEqual([]);
  if (opts.scrolls) expect(read.scrollable, `« ${name} » fits its panel here, so its scroll is untested (vacuous)`).toBe(true);
}

/// Closes the open dialog `name` by its « Annuler », pressed as a person would
/// (Playwright refuses a control it cannot bring on the screen).
async function cancelDialog(page: Page, name: string) {
  const dialog = page.getByRole('dialog', { name });
  await dialog.getByRole('button', { name: 'Annuler', exact: true }).click({ timeout: 5_000 });
  await expect(dialog).toBeHidden();
}

/// A salon's name is data, and a brand can be one long word: at 28 px it is
/// wider than the pill's line on a 320 phone, at 14 px it fits.
const ONE_WORD_SALON = 'BeautéDivineCocodyRiviera';

test.describe('the dialogs, the toast and /mon-compte at doubled text (web-dialogs-toast-doubled-text)', () => {
  for (const mode of CODE_STEP_TEXT) {
    const android = 'isMobile' in mode.use;
    const size = (px: number) => (android ? 2 * px : px);

    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      test(`${mode.name} at 320 — /mon-compte keeps the screen's size; « Exporter mes données » and « Confidentialité » inside their section`, async ({ page }) => {
        await inMode(page, mode.css);
        await signInConsumer(page);
        await expect(page.getByRole('heading', { level: 2, name: 'Mes rendez-vous' })).toBeVisible();
        const link = page.getByRole('link', { name: 'Exporter mes données' });
        await expect(link).toBeVisible();
        const read = await link.evaluate((a) => {
          const section = a.closest('section')!;
          const r = section.getBoundingClientRect();
          const s = getComputedStyle(section);
          const edge = r.right - parseFloat(s.borderRightWidth) - parseFloat(s.paddingRight);
          const heading = section.querySelector('h2')!;
          const textRight = (el: Element) => {
            const range = document.createRange();
            range.selectNodeContents(el);
            return Math.max(...[...range.getClientRects()].map((x) => x.right));
          };
          return {
            font: parseFloat(getComputedStyle(a).fontSize),
            heading: heading.textContent?.trim(),
            edge: Math.round(edge),
            link: Math.round(textRight(a)),
            headingRight: Math.round(textRight(heading)),
          };
        });
        expect(read.font, 'the link is not at this mode’s size — the mode did not apply').toBe(size(14));
        expect(read.heading).toBe('Confidentialité');
        expect(read.link, `« Exporter mes données » runs past its section: ${JSON.stringify(read)}`).toBeLessThanOrEqual(read.edge + 1);
        expect(read.headingRight, `« Confidentialité » runs past its section: ${JSON.stringify(read)}`).toBeLessThanOrEqual(read.edge + 1);
        await expectScreenSize(page, PHONE_320);
        // The deletion's confirmation is part of the same section.
        await page.getByRole('button', { name: 'Supprimer mon compte' }).click();
        await expect(page.getByText('Tapez SUPPRIMER pour confirmer')).toBeVisible();
        await expectScreenSize(page, PHONE_320);
      });

      test(`${mode.name} at 320 — Équipe: « Inviter un membre », « Changer le rôle » and « Révoquer l’accès » on the screen, every control reachable`, async ({ page }) => {
        await inMode(page, mode.css);
        const member = { ...longMember('awa@example.com'), accountId: 'acc-long', role: 'reception', status: 'active', acceptedAt: '2026-11-21T00:00:00.000Z', expiresAt: null };
        await page.route('**/api/pro/members', async (route) => {
          if (route.request().method() !== 'GET') return route.fallback();
          const r = await route.fetch();
          const json = await r.json();
          json.items.push(member);
          await route.fulfill({ response: r, json });
        });
        await signInPro(page);
        await page.goto('/pro/equipe');
        const title = size(22);

        for (const [opener, name] of [
          [() => page.getByRole('button', { name: '+ Inviter un membre' }).click(), 'Inviter un membre'],
          [
            async () => {
              await page.getByRole('button', { name: 'Actions pour awa@example.com' }).click();
              await page.getByRole('button', { name: 'Changer le rôle' }).click();
            },
            'Changer le rôle',
          ],
        ] as const) {
          await opener();
          await expectDialogUsable(page, name, { title });
          const dialog = page.getByRole('dialog', { name });
          // « Collaborateur »: the fiche row (a select and « Créer une fiche »).
          await dialog.getByRole('button', { name: /^Collaborateur/ }).click();
          await expect(dialog.getByLabel('Fiche employé')).toBeVisible();
          await expectDialogUsable(page, name, { title, scrolls: android });
          // « Créer une fiche »: the name row (a field and « Créer »).
          await dialog.getByRole('button', { name: 'Créer une fiche' }).click();
          await expect(dialog.getByPlaceholder('Nom de l’employé')).toBeVisible();
          await expectDialogUsable(page, name, { title, scrolls: android });
          await cancelDialog(page, name);
        }

        await page.getByRole('button', { name: 'Actions pour awa@example.com' }).click();
        await page.getByRole('button', { name: 'Révoquer l’accès' }).click();
        await expectDialogUsable(page, 'Révoquer l’accès', { title });
        await cancelDialog(page, 'Révoquer l’accès');
        await expectScreenSize(page, PHONE_320);
      });

      test(`${mode.name} at 320 — « Ajouter un client », « Modifier le numéro » and « Nouveau rendez-vous » on the screen, every control reachable`, async ({ page }) => {
        await inMode(page, mode.css);
        await signInPro(page);
        const title = size(22);

        await page.goto('/pro/clients');
        await page.getByRole('button', { name: '+ Ajouter un client' }).click();
        await expectDialogUsable(page, 'Ajouter un client', { title });
        await cancelDialog(page, 'Ajouter un client');

        // The stub's guest card: a number of its own, editable.
        await page.goto('/pro/clients/sc2');
        await page.getByRole('button', { name: 'Modifier le numéro' }).click();
        await expectDialogUsable(page, 'Modifier le numéro', { title });
        await cancelDialog(page, 'Modifier le numéro');

        await page.goto('/pro/rendez-vous');
        await page.getByRole('button', { name: '+ Nouveau rendez-vous' }).click();
        await expectDialogUsable(page, 'Nouveau rendez-vous', { title, scrolls: android });
        await cancelDialog(page, 'Nouveau rendez-vous');
      });

      test(`${mode.name} at 320 — the toast: a one-word salon name stays inside the gutters, broken inside the pill`, async ({ page }) => {
        await inMode(page, mode.css);
        // The rejoin of roles.spec, by a former member of this test's own
        // (`nomlong` in the stub: a sign-in re-arms its one pending
        // invitation, and sharing roles.spec's « rejoint » across parallel
        // workers would race). Rename-tolerant (pro.spec's « Beauté Divine
        // Web »).
        await page.route('**/api/pro/invitations', async (route) => {
          if (route.request().method() !== 'GET') return route.fallback();
          const r = await route.fetch();
          const body = (await r.text()).replace(/Beauté Divine( Web)?/g, ONE_WORD_SALON);
          await route.fulfill({ response: r, body });
        });
        await page.goto('/pro/connexion');
        await page.getByLabel('Votre e-mail').fill('ancien.nomlong@equipe.test');
        await page.getByRole('button', { name: 'Continuer avec e-mail' }).click();
        await page.getByLabel('Code à 6 chiffres').fill('123456');
        await page.getByRole('button', { name: 'Se connecter' }).click();
        await expect(page.getByRole('heading', { level: 1, name: 'Invitations' })).toBeVisible();
        await page.getByRole('button', { name: 'Rejoindre' }).click();

        const said = page.getByRole('status').filter({ hasText: `Vous avez rejoint ${ONE_WORD_SALON}` });
        await expect(said).toBeVisible();
        const read = await said.evaluate((region, word) => {
          const pill = region.firstElementChild as HTMLElement;
          const b = pill.getBoundingClientRect();
          const walker = document.createTreeWalker(pill, NodeFilter.SHOW_TEXT);
          let lines = 0;
          let textRight = 0;
          for (let t = walker.nextNode(); t; t = walker.nextNode()) {
            const at = (t.nodeValue ?? '').indexOf(word);
            if (at < 0) continue;
            const range = document.createRange();
            range.setStart(t, at);
            range.setEnd(t, at + word.length);
            const rects = [...range.getClientRects()].filter((x) => x.width > 0);
            lines = new Set(rects.map((x) => Math.round(x.top))).size;
            textRight = Math.max(...rects.map((x) => x.right));
          }
          return {
            pill: [b.left, b.right].map(Math.round),
            screen: innerWidth,
            font: parseFloat(getComputedStyle(pill).fontSize),
            lines,
            textRight: Math.round(textRight),
          };
        }, ONE_WORD_SALON);
        expect(read.font, 'the toast is not at this mode’s size — the mode did not apply').toBe(size(14));
        expect(read.lines, 'the salon’s name is not in the pill').toBeGreaterThan(0);
        // `m`, 16 px, from each edge: the gutter the placement code keeps (EDGE).
        expect(read.pill[0], `the pill comes nearer the left edge than 16 px: ${JSON.stringify(read)}`).toBeGreaterThanOrEqual(16);
        expect(read.pill[1], `the pill comes nearer the right edge than 16 px: ${JSON.stringify(read)}`).toBeLessThanOrEqual(read.screen - 16);
        expect(read.textRight, `the name runs past the pill: ${JSON.stringify(read)}`).toBeLessThanOrEqual(read.pill[1]);
        // At 28 px the word is wider than the pill's line: it must break (the
        // vacuity guard); at 14 px it fits on one.
        if (android) expect(read.lines, 'the word never broke where it must (vacuous)').toBeGreaterThan(1);
        else expect(read.lines, 'the word broke where it fits').toBe(1);
        await expectScreenSize(page, PHONE_320);
      });
    });
  }
});

/// A phone number at doubled text (docs/design/client-phone-for-salon.md §3.5):
/// the widest thing on these pages that may not break while the screen can give
/// it a line, with two controls beside it. At 360 the booking's card can; at 320
/// in the Android mode it cannot, and the number breaks between two pairs. Not
/// the client card, which draws the same row: its page is 375px wide there for
/// its stat tiles (WEB-SYSTEM §15 row 38).
test.describe('a client’s number at doubled text (client-phone-for-salon)', () => {
  for (const mode of DOUBLED_TEXT) {
    for (const vp of [PHONE_320, { width: 360, height: 640 }]) {
      test.describe(`${mode.name} at ${vp.width}`, () => {
        test.use({ viewport: vp, ...mode.use });
        const android = 'isMobile' in mode.use;

        test(`${mode.name} at ${vp.width} — a booking: the number and its actions inside the card, the page at the screen's size`, async ({ page }) => {
          await inMode(page, mode.css);
          await signInPro(page);
          await page.goto('/pro/rendez-vous/pappt1');
          const number = page.getByText(BOOKING_NUMBER, { exact: true });
          await expect(number).toBeVisible();
          expect(
            await number.evaluate((e) => parseFloat(getComputedStyle(e).fontSize)),
            'the number is not at this mode’s size — the mode did not apply',
          ).toBe(android ? 28 : 14);
          await bookingPhoneBlock(page);
          // The vacuity guard of « breaks only when it must »: both happen here.
          const line = await numberLine(page, BOOKING_NUMBER);
          expect(line!.lineTops).toHaveLength(android && vp.width === 320 ? 2 : 1);
          await expectScreenSize(page, vp);
        });
      });
    }
  }
});

/// The note on a booking (docs/design/salon-sees-booking-note.md §3.2): whole,
/// at doubled text, on the smallest phone. The stub's has a word wider than the
/// line, so a missing `break-words` pushes the page sideways or is cut; and it
/// has three lines, so a cut one is caught by its height.
test.describe('a booking’s note at doubled text (salon-sees-booking-note)', () => {
  for (const mode of DOUBLED_TEXT) {
    test.describe(mode.name, () => {
      test.use({ viewport: PHONE_320, ...mode.use });

      for (const [where, open] of [
        ['the booking’s page', async (page: Page) => {
          await page.goto('/pro/rendez-vous/pappt1');
        }],
        ['the journal’s panel', async (page: Page) => {
          await page.goto('/pro/rendez-vous');
          await page.getByRole('button', { name: /^Aminata.*, note du client$/ }).click();
        }],
      ] as const) {
        test(`${where}: whole, inside the card`, async ({ page }) => {
          await inMode(page, mode.css);
          await signInPro(page);
          await open(page);
          const label = page.getByText('Note du client', { exact: true });
          await expect(label).toBeVisible();
          const note = page.getByText(/^\s*Allergie à l’ammoniaque\./);
          await expect(note).toBeVisible();
          const box = await note.evaluate((e) => {
            const range = document.createRange();
            range.selectNodeContents(e);
            const text = range.getBoundingClientRect();
            const own = e.getBoundingClientRect();
            return {
              lines: new Set([...range.getClientRects()].map((r) => Math.round(r.top))).size,
              right: text.right - own.right,
              bottom: text.bottom - own.bottom,
              cut: e.scrollHeight - e.clientHeight,
              screen: own.right - window.innerWidth,
            };
          });
          // Three lines were written, and the long word takes a second one.
          expect(box.lines).toBeGreaterThan(3);
          for (const over of [box.right, box.bottom, box.cut, box.screen]) {
            expect(over, JSON.stringify(box)).toBeLessThanOrEqual(1);
          }
          await expectScreenSize(page, PHONE_320);
        });
      }
    });
  }
});

/// What was booked, at doubled text (docs/design/pro-booking-names-services.md
/// §3.4): every service, one deleted since included, inside its card. The
/// stub's deleted one has a word about as wide as a small phone's card: it is
/// broken only where the line is too narrow for it (SYSTEM.md §13.3), and never
/// pushes the page sideways.
test.describe('a booking’s services at doubled text (pro-booking-names-services)', () => {
  const NAMES = 'Tresses, Photorajeunissement du visage';
  const WORD = 'Photorajeunissement';

  for (const mode of DOUBLED_TEXT) {
    for (const vp of [PHONE_320, { width: 360, height: 640 }]) {
      test.describe(`${mode.name} at ${vp.width}`, () => {
        test.use({ viewport: vp, ...mode.use });
        const android = 'isMobile' in mode.use;

        for (const [where, open] of [
          ['the booking’s page', async (page: Page) => {
            await page.goto('/pro/rendez-vous/pappt1');
          }],
          ['the journal’s panel', async (page: Page) => {
            await page.goto('/pro/rendez-vous');
            await page.getByRole('button', { name: /^Aminata.*, note du client$/ }).click();
          }],
          // The status and the price share the card there, and the client's
          // name stands over the services: a long one too.
          ['a row of « Aujourd’hui »', async (page: Page) => {
            await page.route('**/api/pro/appointments', async (route) => {
              const response = await route.fetch();
              const body = (await response.text()).replaceAll('"Koffi"', '"Nguessankouadio"');
              await route.fulfill({ response, body });
            });
            await page.goto('/pro');
            await expect(page.getByText(/· Nguessankouadio$/).first()).toBeVisible();
          }],
        ] as const) {
          test(`${where}: whole, inside the card`, async ({ page }) => {
            await inMode(page, mode.css);
            await signInPro(page);
            await open(page);
            const value = page.getByText(NAMES, { exact: true }).first();
            await expect(value).toBeVisible();
            const read = await value.evaluate((e, word) => {
              const text = e.firstChild!;
              const at = (text.nodeValue ?? '').indexOf(word);
              const range = document.createRange();
              range.setStart(text, at);
              range.setEnd(text, at + word.length);
              const rects = [...range.getClientRects()].filter((r) => r.width > 0);
              const row = (e.closest('dl') ?? e.closest('a')?.firstElementChild)!;
              const box = row.getBoundingClientRect();
              const css = getComputedStyle(row);
              const left = box.left + parseFloat(css.borderLeftWidth) + parseFloat(css.paddingLeft);
              const right = box.right - parseFloat(css.borderRightWidth) - parseFloat(css.paddingRight);
              const textOf = (n: Node) => {
                const all = document.createRange();
                all.selectNodeContents(n);
                return all.getBoundingClientRect();
              };
              const drawn = textOf(e);
              // In a row: its two parts, the names and the status with the price.
              const [one, two] = e.closest('dl') ? [] : [...row.children].map(textOf);
              // The word on one line, as wide as it wants to be.
              const probe = document.createElement('span');
              probe.textContent = word;
              probe.style.cssText = 'position:absolute;visibility:hidden;white-space:nowrap';
              e.append(probe);
              const wants = probe.getBoundingClientRect().width;
              probe.remove();
              return {
                font: parseFloat(getComputedStyle(e).fontSize),
                lines: new Set(rects.map((r) => Math.round(r.top))).size,
                wants,
                room: right - left,
                past: Math.max(drawn.right - right, left - drawn.left),
                cut: e.scrollWidth - e.clientWidth,
                over: one && two
                  ? Math.min(one.right - two.left, one.bottom - two.top)
                  : 0,
              };
            }, WORD);
            expect(read.font, 'the mode did not apply').toBe(android ? 28 : 14);
            expect(read.past, JSON.stringify(read)).toBeLessThanOrEqual(1);
            expect(read.cut, JSON.stringify(read)).toBeLessThanOrEqual(1);
            expect(read.over, `drawn over the status and the price: ${JSON.stringify(read)}`).toBeLessThanOrEqual(1);
            if (read.wants <= read.room) {
              expect(read.lines, `the word is broken, and the card can hold it: ${JSON.stringify(read)}`).toBe(1);
            }
            await expectScreenSize(page, vp);
          });
        }
      });
    }
  }
});
