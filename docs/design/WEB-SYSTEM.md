# Myweli Web — the design system

The canonical design system for `web/` (Next.js, myweli.com). It is the **browser
half of one system**, not a second system.

**This document supersedes `WEB-DESIGN-STANDARDS.md`.**

> **Read [SYSTEM.md](SYSTEM.md) first.** The tokens, the four-states contract, the
> accessibility targets, the forms rules, the feedback rules, the microcopy rules
> and the market-data rule are **defined there and are not restated here**. This
> doc covers only what a browser changes: how the tokens reach Tailwind, semantic
> HTML, focus and keyboard, ARIA, responsive/desktop layout, SEO/AEO/GEO, the
> app-install push, and the web's own violations register.
>
> Deliberate duplication is how two documents drift. If a rule is true on both
> surfaces, it lives in SYSTEM.md and is linked from here.

Enforced by the **`myweli-web-guardrails`** skill.

**Contents** — [1 Tokens → Tailwind](#1-tokens--tailwind) · [2 The closed theme](#2-the-closed-theme)
· [3 Type on the web](#3-type-on-the-web) · [4 Semantic HTML](#4-semantic-html)
· [5 Focus & keyboard](#5-focus--keyboard) · [6 Forms & ARIA](#6-forms--aria)
· [7 Announcements](#7-announcements-live-regions) · [8 Dialogs](#8-dialogs)
· [9 Responsive & desktop](#9-responsive--desktop) — incl. [text scale & reflow](#text-scale--reflow-wcag-1410)
· [10 Components](#10-components)
· [11 Rendering & performance](#11-rendering--performance) · [12 SEO / AEO / GEO](#12-seo--aeo--geo)
· [13 The app-install push](#13-the-app-install-push) · [14 Enforcement](#14-enforcement)
· [15 The known-violations register](#15-the-known-violations-register)
· [16 The public pages' look](#16-the-public-pages-look)

---

## 1. Tokens → Tailwind

`web/styles/tokens.ts` mirrors `mobile/lib/core/theme/`. Tailwind consumes it in
`tailwind.config.ts`. **Use the token utility, never a raw hex or px.**

**The mirror is gated since B3** (`tests/tokens.mirror.test.ts`): the Dart
sources are parsed on every test run and any mismatch — missing, extra, or
changed, either direction — fails the blocking vitest job. `npm run gen:tokens`
prints the healing blocks. The six historical drifts (row 19) cannot recur
silently.

The values, the contrast ratios and the *rules about which token may be used
where* are in [SYSTEM.md §3–§10](SYSTEM.md#3-color). What follows is only the
mapping:

| Token | Tailwind utility | Notes |
|---|---|---|
| `primary` `#000000` | `bg-primary` `text-primary` | Brand fills — **never body text** ([SYSTEM.md §1](SYSTEM.md#the-two-blacks--brand-vs-ink)) |
| `primaryHover` `#333333` | `hover:bg-primaryHover` | Renamed from `primaryLight` (which was `#1A1A1A` — an invisible hover step off black) |
| `textPrimary` `#1A1A1A` | `text-textPrimary` | Ink |
| `textSecondary` `#4A4A4A` | `text-textSecondary` | |
| `textTertiary` `#6E6E6E` | `text-textTertiary` | The lightest legal text (4.76:1) |
| `textDisabled` `#9E9E9E` | `text-textDisabled` | Disabled controls only |
| `divider` `#E0E0E0` | `border-divider` | Decorative rules |
| `border` `#D0D0D0` | `border-border` | Container hairlines |
| **`borderStrong`** `#8A8A8A` | `border-borderStrong` | **An interactive control's boundary.** On the web since B11.6: chips and the before/after viewer only; fields and buttons use the black line (§16) |
| **`borderFocus`** `#000000` | `outline-borderFocus` | The focus ring (§5) |
| semantic | `text-success` `bg-error` … | Status only |
| **`gold`** `#B5830A` | `border-gold` `bg-gold/15` | Non-text accent (3.10:1 on `surfaceVariant`, the worst surface — darkened from `#B8860B`/2.98 in the mirror-debt slice, §15 row 23). **Was missing from `tokens.ts` entirely**, so `TeamRoleChip` silently substituted `starRating` — a drift bug the closed theme (§2) makes impossible. |
| spacing | `p-m` `gap-s` … + **`sm` = 12px** · **`0`** · **`xxxl` = 64px** · **`fab` = 96px** | `sm` (the §5 half-step) and `xxxl` were in the apps and had silently gone missing from the web mirror — the **second** drift after `gold`, and more evidence for row 19's generator. `0` is not a "spacing value" but `inset-0`/`pb-0` need the key. `fab` mirrors `AppTheme.fabClearance` (B7.4): `pb-fab` is what a view that scrolls under a floating button owes it at its end (SYSTEM §13.3). |
| radius | `rounded-lg` … + **`rounded-pill`** + **`rounded-control`** (0, web-only: §16) | `pill` = 999px, mirroring `AppTheme.radiusPill`. It replaces `rounded-full`, which was Tailwind's own key and dies with the closed theme. |
| z-index | `z-sticky` `z-modal` … | The layer, **named** — never a number (§9). |
| motion | `duration-base` … | SYSTEM.md §9's scale. `transitionDuration.DEFAULT` **must** stay defined: every bare `transition`/`transition-colors` reads it, so dropping it makes them all instant — silently. |

**A raw hex in `app/` or `components/` is a review failure.** The only literal
allowed is `transparent`. The "3 sanctioned alpha-black scrims" carve-out is gone:
`black` *is* `primary` (both `#000000`), so `bg-black/80` → `bg-primary/80` is
pixel-identical and the Lightbox scrim now matches the dialog scrim family. A
carve-out that was never needed is a carve-out someone else will widen.

## 2. The closed theme

Tailwind's `theme.extend` **adds to** the default palette; `theme` **replaces**
it. Today we use `extend`, which means `bg-red-500`, `text-gray-400` and
`rounded-2xl` all still work — the token discipline holds only because everyone
has been well-behaved. It is a convention, not a constraint.

**The theme is closed**: colors, radius, spacing, fontSize, screens, zIndex and
duration move into `theme`, so a non-token utility simply does not exist.

This creates one hazard that must be handled in the same change: **Tailwind does
not error on an unknown utility — it emits nothing.** `className="bg-red-500"`
after closing the theme is not a build failure; it is an element with no
background, shipped. Grep can't catch the template-literal cases either. So the
actual gate is lint:

- **`eslint-plugin-tailwindcss`** with `no-custom-classname` and
  `no-arbitrary-value` as **errors**.

Arbitrary values (`z-[1100]`, `py-[2px]`, `w-[380px]`) are banned by the same
rule. Most are a token that should exist — add it to the theme instead.

**But not all of them are**, and the rule has to say so or it gets ignored. There is
no token that can hold `h-[calc(100dvh-6.5rem)]`, `grid-cols-[minmax(0,55%)_minmax(0,1fr)]`
or a `repeating-linear-gradient`, and a switch knob's travel is exact geometry
(track 44 − knob 20 − inset 2 = **22**), not spacing. So the escape hatch is a
**declared exception**, mirroring SYSTEM.md §20's `// ds-ignore`:

```tsx
// ds-ignore: <why no token can express this>
// eslint-disable-next-line tailwindcss/no-arbitrary-value
className="h-[calc(100dvh-6.5rem)]"
```

The reason goes **above** the directive (`-next-line` binds to the line that
follows), and `tokens.theme-pin.test.ts` fails an `eslint-disable` that has no
`ds-ignore:` reason within 10 lines (6 until B11, which hit that limit twice in one
slice with reasons that were already true). An undocumented disable is not a decision, it is
a silencer. B2a left **17**.

### What is closed, and what is not

`colors` · `borderRadius` · `spacing` · `zIndex` · `screens` · `transitionDuration`
(B2a) · **`fontSize`** — the 15 type roles + §7's 5 icon sizes (B2b, B2c) ·
**`maxWidth`** (B2c) · **`fontFamily`** — one family (§3, B11.0). Everything a token
*should* govern is closed.

**Sizing stays open — and that is the answer, not a deferral (B2c).** B2a carved the
sizing keys out "until the web gets a sizing scale". B2c checked that premise and it
does not hold: **sizing is not a token class in this design system**
([SYSTEM.md §5](SYSTEM.md#what-§5-does-not-govern)). `AppTheme` has 19 constants — 8
spacing, 6 radius, 5 icon. Mobile sizes every box with a raw number, its pin cannot
see them *by construction*, and it calls the firewall complete anyway. A web-only
sizing scale would be the **fourth** mirror divergence after `gold`, `sm`/`xxxl` and
§4's tracking — and the first with no upstream for B3's generator to track. So
`w-60` is not a violation; `p-4` is. Row 6b is closed as **won't do**.

> ⚠️ **If you ever do close them, read this.** Each key's literals — `w-full` (**58
> uses**), `h-auto`, `w-1/2`, `left-1/2`, `-translate-x-1/2`, `h-screen`,
> `min-h-screen` — do **not** come from `spacing`; they live in the key's *own*
> default block. Writing `theme.width = {…}` deletes all of them, silently: **112 of
> the 250 sizing usages (45%)**. Preserve the function form and re-include the
> literals, or watch half the layout vanish with a green build.

> ⚠️ **And know what unit you are leaving open (B11).** These keys are
> `defaultTheme.spacing`, which is **`rem`** — while the type scale and the
> `spacing` scale above are **`px`**. So `min-h-12` is `3rem`, not 48px, at **84
> call sites** including the §13.2 tap floor, and under a large browser font the
> boxes grow while the words do not. Nobody chose that: the paragraph above
> discusses these keys' *literals* at length and never mentions their unit. The
> consequences and the accepted trade-offs are in
> [§9 — Text scale & reflow](#text-scale--reflow-wcag-1410); the short version is
> that **a px offset positioned against one of these boxes is a defect**.

> Measuring beats auditing here: padding/margin/gap turned out to be **already 100%
> tokenised** — `p-3` and `gap-2` do not appear anywhere. The debt was never rhythm.

### Two blind spots the lint has, and why the pin test exists

`eslint-plugin-tailwindcss` is the ergonomic gate (it fires in the editor). It is not
the net, because it cannot see:

1. **A bare `const s = 'rounded-full px-l …'`** — it only reads JSX `className`/`class`
   and configured callees. Three such strings exist. B2a's `rounded-full` sweep had to
   be a **text** replace, not an AST codemod, for exactly this reason: a codemod would
   have left `TaxonomyLandingView`'s chip un-pilled and lint would have said green.
2. **A bare `rounded`.** `borderRadius` has no `DEFAULT`, so Tailwind emits **nothing**
   for it — but the plugin recognises `rounded` as a known class name and passes it
   clean. *Verified.* Lint alone would ship it as an unstyled element.

Hence `tests/tokens.theme-pin.test.ts` — a source sweep, the mirror of mobile's
`design_system_pin_test.dart`.

## 3. Type on the web

**The typeface is Hanken Grotesk, on the web only (B11.0).** One family at every
size, from one variable file self-hosted with `next/font/local` in `styles/font.ts`:
no build-time network, and no visitor's browser asks a third party for it.
`display: 'swap'` and `adjustFontFallback`, so text is never hidden and each line keeps its height. **The fallback's widths are close, not equal, so a swap can re-wrap a paragraph** (0.064 on `/suppression-compte`, WEB.md §7). The apps stay on system fonts.

**The file is trimmed to 400–600, 18.7 KB (`styles/fonts/README.md`).** The full file
went over the LCP budget, and a theme pin refuses `font-bold` and the other weights
it no longer carries. **It stays preloaded:** without that, first paint gets 300 ms
worse (WEB.md §7).

The file carries all of French except « Ÿ », which we never print, and its digits are
all one width, so prices line up with no `tabular-nums` (the font has no `tnum`).
**It does not carry U+202F**, the narrow no-break space in every `Intl` French amount
(« 5 000 FCFA »), nor the symbols ★ ♥ ✓ ✕ ← → and their kin. The browser draws those
from the system stack behind it, as it always did. Looked at on real amounts: the
space sits right, and the amount does not break.

Same scale as the apps ([SYSTEM.md §4](SYSTEM.md#4-type)), mapped to **semantic**
Tailwind names so the class says what the text *is*, not how big it happens to be:

The whole scale is live (B2b) — `fontSize` is **closed**, so `text-sm` does not
exist. Each token carries **size + line-height + tracking**; the *weight* is the one
thing it does not carry (see below), so it stays on the element as `font-*`.

| Utility | Size / line | Weight to pair | Was |
|---|---|---|---|
| `text-labelSmall` | 11 / 16 | 500 | `text-[10px]` ×4 (**illegal — under the floor**) + `text-[11px]` |
| `text-bodySmall` | 12 / 16 | 400 | `text-xs` ×82 |
| `text-labelMedium` | 12 / 16 | 500 | `text-xs font-medium` ×8 |
| `text-bodyMedium` | 14 / 20 | 400 | `text-sm` ×355 — the workhorse |
| `text-labelLarge` / `text-titleSmall` | 14 / 20 | 500 | `text-sm font-medium` ×25. Pixel-identical to each other; the name is the role |
| `text-bodyLarge` / `text-titleMedium` | 16 / 24 | 400 / 500 | `text-base` ×1 |
| `text-titleLarge` | 22 / 28 | 600 | **`text-lg` ×33 (18px) + `text-xl` ×18 (20px)** |
| `text-headlineSmall` | 24 / 32 | 600 | `text-2xl` ×27 |
| `text-headlineMedium` | 28 / 36 | 600 | `text-3xl` ×5 (30px) ⚠️ **C8d: five, not two.** `CatalogueClient.tsx:106`, `MediasClient.tsx:65` and `RendezVousClient.tsx:174` carry the same strip, unprotected. |
| `text-headlineLarge` | 32 / 40 | 600 | `text-4xl` ×1 (36px) |
| `text-displaySmall` · `text-displayMedium` · `text-displayLarge` | 36/44 · 45/52 · 57/64 | 600 | Mirrored from the apps; first used by the public hero (§16) |
| **`text-displayPoster`** | 80 / 84, −2px | 600 | **Web-only**, declared in `WEB_ONLY.type`: the public hero from `xl`. A second web-only size needs a reason |

**Not a zero-pixel rename — this is what B2b actually did.** The register said it
would be; measuring said otherwise, and the difference matters because "zero-pixel"
is the sentence a reader uses to skip visual review:

- **498 of 555 (90%) are exact** — 12/16, 14/20, 16/24, 24/32 reproduce size *and*
  line-height.
- **57 move the glyph.** Tailwind's 18/20/30/36 steps have no counterpart in a
  Material 11/12/14/16/22/24/28/32 scale, which is precisely *why* the same role had
  drifted: of 42 `<h2>` on main, **23 were 18px, 15 were 20px and 4 had no size at
  all** — three outcomes for one role. Snapping by §4's own names (`titleLarge` =
  "card/section heading") is what makes that impossible again.
- **Line-heights hold — with exactly 2 carve-outs**, both measured in a browser, both
  caused by the same subtlety: `leading-*` is a **unitless multiplier**, so it does
  not pin a px value, it *transmits* the size change.
  - `ProviderCard`'s ♥ (`leading-none`): 18 → 22px line, +4px box.
  - `ClientCardClient`'s MyWeli badge: it had no line-height of its own (an
    arbitrary `text-[10px]` emits font-size only) and **inherited its `<h1>`'s
    absolute 28px**; `labelSmall` gives it 16px, so the pill shrinks 28 → 16px.
    That is a fix — it was a huge pill around a 10px word — but it is visible.
- **Tracking arrives on 476 of the 560.** The other **84 are the headings**
  (`titleLarge` ×51, `headlineSmall` ×27, `headlineMedium` ×5, `headlineLarge` ×1),
  whose tracking is **0 by design** in §4. The web had none anywhere; the app has had
  it all along.
- **Two sites are a role the scale does not have.** `Lightbox`'s ✕ and
  `ProviderCard`'s ♥ are interactive **icon glyphs**, and they took `titleLarge`
  ("card/section heading") purely because 18px has no token. The web has no icon-size
  scale — SYSTEM.md §7 defines one for the apps, and the web's sizing lands with
  **B2c** (row 6b). Until then the class names those two elements wrongly.

### Icons are text, so their size is a font-size (B2c)

§7's scale ported verbatim from `AppTheme.iconXS…iconXL`, and it lives in `fontSize`
beside the type roles — because **every icon on the web is a text character**
(✕ ♥ ★ ✓ ⋯), so its size *is* a font-size.

| Utility | Size | Use for |
|---|---|---|
| `text-iconXS` | 16 | Inline with `bodySmall`/`labelMedium`; dense chips |
| `text-iconS` | 20 | Inline with text — the leading icon in a button, a row |
| `text-iconM` | 24 | **The default action icon** |
| `text-iconL` | 32 | Feature / avatar-scale glyphs |
| `text-iconXL` | 64 | The empty-state illustration |

**A size, and only a size** — a bare value, not a `[size, {lineHeight}]` tuple like
the type roles. That is what makes it a *port*: `AppTheme.iconXS` is `16.0`, and
Flutter's `Icon(size:)` has no line-height, so baking one would invent a concept the
upstream doesn't have. It is also load-bearing — B2c first shipped `lineHeight: 1`
and the review measured it **shrinking seven controls' boxes by 4–8px**, because
preflight's `html { line-height: 1.5 }` is what gives an inheriting button its height.
§7 says *never grow the glyph to make the target bigger — grow the target*; that cuts
both ways, and a font-size token has no business shrinking one (§15 row 7h).

Before B2c the same `✕` rendered at **12, 14, 22px and three different inherited
sizes**, and two wore `titleLarge` — a class reading "card/section heading" on a close
button. Snapped by §7's own method (nearest; ties round up).

**A glyph *inside a text run* is not an icon.** `★ 4,8 sur 5` and `← Tableau de bord`
are sentences; they track the type scale and were left alone. Only a control whose
entire content is the glyph takes an icon token.

**SVG icons live in `<Icon>` since B6** — one named Material-path registry,
sized by this scale, `currentColor`, `aria-hidden` unless labelled. The channel
doctrine, settled: text-character glyphs stay font-sized (this section's own
rule); the 44px `.myweli-pin` is marker/tap GEOMETRY hosting an on-scale 20px
`<Icon>` and the 22px user dot is a dot — neither is an icon size; the ProShell
hamburger is the one stroke svg, kept in place.

⚠️ **An icon's size and its tap target are different things** ([SYSTEM.md §7](SYSTEM.md#7-icon-size)):
`iconM` is 24px of glyph inside a **≥48px** target (§13.2). Never grow the glyph to
make the target bigger — grow the target. **No web control reaches 48 today** (§15) —
that is not fixable with a font-size.

**Weight is not in the token, deliberately** — the single place the web mirror
diverges from Flutter's atomic `TextStyle`, so B3's generator must encode it. Tailwind
emits fontSize (118) before fontWeight (119), so a baked weight is only a default that
any `font-*` beats — but it would still silently override *inheritance* (the MyWeli
badge inherits 600 from its `<h1 font-semibold>`; a baked 500 would quietly undo it),
and it buys nothing while `fontWeight` itself stays an open key. Omitting it means B2b
changed **zero** weights.

**Where you read, the web now reads at 16** (B8, row 17 —
[web-b8-reading-text.md](web-b8-reading-text.md)). The old ⚠️ here claimed "356
× bodyMedium, bodyLarge used once, the app reads at 16px" — measured, all
three parts were wrong: the base was **308**, `bodyLarge` sat at **zero**, and
mobile itself is MIXED (its salon descriptions and empty-state bodies read at
14; its real 16s are the settings ListTiles, auth prompts and **typed input
text** — the M3 default). Shipped as the owner's HYBRID: reading copy wears
`text-bodyLarge` (descriptions, FAQ/review text, empty/error bodies,
dialog/confirmation copy, settings rows, auth prompts), **every field types at
16** (M3 parity — and iOS Safari stops auto-zooming focused fields; the phone
widget had been 16 only by inheritance accident, now declared), and density
surfaces stay `text-bodyMedium` **by doctrine** (tables, meta, controls,
hints/field-errors — the exclusion list is part of row 17). Mobile's own 14px
paragraphs are now ITS row (SYSTEM §21 row 27).

## 4. Semantic HTML

The element *is* the accessibility API. Reach for the native one first — it comes
with focus, keyboard, and screen-reader semantics for free, and every hand-rolled
replacement re-implements them (usually badly).

- `<button>` for actions, `<a>` for navigation. **A clickable `<div>` is a bug.**
- One `<h1>` per page = the page's core entity. **Heading levels never skip** —
  `h1 → h3` is a WCAG failure and a real one on `/recherche` today.
- Landmarks: `<header> <nav> <main> <footer>`. One `<main>`.
- Lists are `<ul>/<li>`; tables are `<table>` with `<th scope>`.
- Every `<img>` has `alt` — descriptive when it carries meaning, `alt=""` when it's
  decoration.

## 5. Focus & keyboard

**Everything reachable by mouse is reachable by keyboard, and you can always see
where you are.**

Today `focus-visible:` and `focus:` appear **zero times** across 178 buttons and 93
form controls. Nobody broke the focus ring (`outline-none` is never used) — it was
simply never designed, so the browser default is doing all the work, unstyled and
unbranded, on top of a black-and-white UI where it is barely visible.

The fix is one base-layer rule, not 271 utilities — **shipped in B4**
(`styles/globals.css`, and `tests/e2e/focus.spec.ts` pins its computed values):

```css
:focus-visible {
  outline: 2px solid theme('colors.borderFocus');
  outline-offset: 2px;
}
```

**No radius here since B11.6.** This rule used to set 8px, so a square control with no radius class of its own rounded the moment it was clicked. The ring now follows what it surrounds.

- `:focus-visible`, **not** `:focus` — a clicked **button** shows no ring. A
  clicked **text field** does, and that is platform-correct (a field you clicked
  is a field you will type in) — don't "fix" it; the e2e asserts on a button.
- Never `outline: none` without an equally visible replacement. One place cannot
  use the global ring at all: the phone widget's country `<select>` is an
  opacity-0 overlay, so its focus is painted on the sibling flag icon in
  `.myweli-phone` CSS — kept hand-written, deliberately.
- Tab order follows DOM order; `tabIndex` > 0 is banned.
- The "Aller au contenu" skip link is the first focusable element on every page
  (`app/layout.tsx` → the `#contenu` wrapper) — and the ring's most visible
  proof: the first Tab on any page shows both.
- Hover-only affordances (menus, tooltips) must also open on focus (the
  `/recherche` result-card ↔ map-pin highlight sync gained `onFocus`/`onBlur`
  in B4 for exactly this).
- **A control disabled while it holds the focus drops it to `<body>`**
  (Chromium), and the keyboard user starts again from the top of the page. When
  its busy state ends, give the focus back to it — unless the person moved it
  meanwhile: `useFocusBackAfter(busy, ref)` (`lib/pro/upload-hooks.ts`; first
  callers, the four Pro photo controls — [web-pro-upload-resize.md](web-pro-upload-resize.md) §2.7).

## 6. Forms & ARIA

The rules are in [SYSTEM.md §14](SYSTEM.md#14-forms--validation) — errors belong
to fields, not toasts. The web adds the wiring that makes that true for assistive
tech:

```tsx
<label htmlFor={id}>Numéro de téléphone</label>
<input
  id={id}
  aria-invalid={!!error}
  aria-describedby={error ? errorId : hintId}
/>
{error && <p id={errorId} role="alert">{error}</p>}
```

- **Every placeholder is `textTertiary`,** from one base rule in `globals.css`, so a raw field can't miss it. Left alone it is Tailwind's own grey: off the palette, and 2.43:1 in the main search. Axe does not read placeholders, so `e2e/controls-shape.spec.ts` asks for the rendered colour.
- **Every input has a real `<label htmlFor>`.** A placeholder is **not** a label: it
  vanishes on focus, fails contrast, and is not announced as the field's name.
  There are ≥6 placeholder-only inputs today — **in the login funnels**.
- `aria-invalid` + `aria-describedby` tie the message to the field. Today
  **`aria-invalid` appears zero times**: no error in the entire web app is
  programmatically connected to the input that caused it.
- Autocomplete/inputmode set (`tel`, `email`, `one-time-code`) — it's a keyboard
  and an autofill win on the phones most of our users hold.

All of this lives in **one shared `<TextField>`** (§10) — shipped in B4
(`components/TextField.tsx`, mirroring the app's `InputDecorationTheme` state
table: `primary` (`borderStrong` before B11.6) → `borderFocus`+ring on focus → `error`, soft `border`
disabled; `min-h-12`; `useId`). `PhoneField` wears the same shell — the library
forwards `id`/`aria-*` to its inner input. Seven ad-hoc input copies is how we
ended up with zero labels; the copies are gone.

§14's rule 2 has a hook: `lib/forms/useFieldErrors.ts` (validate on submit,
re-validate on change once errored, `set()` for server-side field faults — «
Code incorrect ou expiré » belongs under the code field too). The auth funnels
are the reference implementation, and their old `disabled={!emailValid}` gates
— rule 5's dead-end anti-pattern — are gone with it.

## 7. Announcements (live regions)

A visual toast is silent to a screen reader. Anything that appears without a page
navigation must announce itself:

- **Toasts / status messages** → `role="status"` + `aria-live="polite"`.
- **Errors that interrupt** → `role="alert"` (assertive; use sparingly).
- **Async results** ("12 salons trouvés") → a polite live region.
- The region must exist in the DOM **before** the text lands, or nothing is read.
- **An alert heard is not one seen:** a form's outcome line (`role="alert"`) that a person did not scroll to is **brought into view** when it appears, with `scrollIntoView({ block: 'nearest' })`. That is a jump, not an animation: no `behavior: 'smooth'`, so reduced motion has nothing to undo, and there is no move when the line is already in view. At doubled text on a 320 phone, the line under the sign-in's buttons sits below the fold. This is the web twin of the app's `RevealWhenShown` (SYSTEM.md §11.1). It was first applied on `/pro/connexion` (B16.4c, [auth-store-twins.md](auth-store-twins.md) §8.9), and `tests/e2e/pro-link-taken.spec.ts` holds the line's box inside the visual viewport at doubled text.

**Shipped in B5** — `components/Toast.tsx` + `lib/useToast.ts` is the single
transient-feedback entry point (SYSTEM §15's kind/duration table: success/info
3 s, error 6 s; the with-action row is deliberately absent — zero callers
product-wide). The component **always** renders the `role="status"` region and
swaps the pill inside it — the region-before-text rule held structurally; every
pre-B5 toast (including the one that had `role="status"`) mounted the region
together with its text. Beyond the toasts, B5 swept **56 silent error-outcome
sites** onto `role="alert"` (insertion-announced — the alert exception), the
five « Enregistré. » confirmations + the go-live banner onto persistent
`role="status"` regions whose **text** toggles, and the two « Copié ✓ » label
swaps onto sr-only status twins. « Chargement… » strings await B6's `Loading`.

**A toast never covers a floating control where the screen has room** (specified
2026-11-06 for B11.4's cover branch, [web-swiss-salon.md](web-swiss-salon.md)
§2.3, not merged; BACKLOG 100, which replaces decision 86's « the toast stays
where it is »). A page whose control floats at the screen's foot under `lg` marks
it `data-floating-control` and gives `Toast` its home: `aboveFloatingControl`
(« Carte », 80px, px like the band the button rides in) or `aboveBookingBar` (the
salon page's bar, `bottom-20`, rem like the bar). From that home the pill is
measured against every marked control on the screen, and where one comes within
`s` (8px) it moves, in this fixed order: **aside**, within the `m` (16px) gutters,
unless the slid pill would newly cover another control's label (the visible words
of a link or button, such as a row's ♥, never its tap area, nor words only a
screen reader reads, `sr-only`); **else up or down,
whichever is the shorter move**, up on a tie, never nearer the screen's top or
foot than `m`; **where neither clears**, it stays whole on the screen where it
covers the control least. Moves are whole px, rounded so the `s` of air and the
`m` edges stay whole, and are worn on the region's own inline style: `translate`
aside, so the pill never re-wraps, `margin-bottom` up and down. It is placed again
on scroll, on resize, on a `ResizeObserver` of the pill and the controls, and on a
`MutationObserver` for a control that appears. Without the CSS `translate`
property it only goes up or down, and without either observer it still places on
scroll and resize. The region, its role and what it says do not change. **A toast
with neither prop is never measured:** every other page's stays at `bottom-l`.

## 8. Dialogs

Six hand-rolled modals, **zero** focus traps. A modal that doesn't trap focus lets
a keyboard user tab out into the page behind it — where they are stuck, invisible,
interacting with content that is visually covered.

One shared `<Modal>` — **shipped in B5** (`components/Modal.tsx`), all six
dialogs converted:

- `role="dialog"` `aria-modal="true"` `aria-labelledby` (Modal renders its own
  `<h2>` title; `label` replaces it for the title-less Lightbox).
- **Focus moves in on open** (`initialFocusRef` ?? first focusable — the
  EquipeClient revoke confirm points it at **Annuler**, SYSTEM §15's
  cancel-gets-focus), **is trapped inside** (Tab/Shift+Tab cycle), **and
  returns to the opener on close** (guarded — the opener may have unmounted).
- **Esc closes** (capture + stopPropagation, so a modal above the pro drawer
  closes alone). Background scroll locks.
- The overlay is an `aria-hidden` scrim sibling carrying the dismiss click —
  never a `<div onClick>` masquerading as a button. Deliberately hand-rolled,
  not native `<dialog>`: jsdom has no `showModal()` and `z-layers.spec.ts`
  asserts the token stack.
- **A panel taller than the screen scrolls inside it** (2026-11-27, §15 row
  40, [web-dialogs-toast-doubled-text.md](web-dialogs-toast-doubled-text.md)):
  `max-h-full overflow-y-auto overscroll-contain`, in `Modal` itself and
  outside `panelClassName`, so no dialog loses it by passing its own panel.
  Before, the wrapper centred the panel and nothing scrolled (the page behind
  is locked), so a tall panel was cut at both ends: « Changer le rôle » 988 px
  tall on a 568 px phone at Android's 200 %, « Annuler » unpressable;
  « Inviter un membre » 716 px at normal text, « Envoyer l’invitation »
  unreachable. Nothing in a dialog may be placed outside its panel, or the
  scroll clips it. When the focus opens on a control near the end (« Annuler »
  of « Révoquer l’accès », the safe path), the panel opens scrolled to it; the
  title is the dialog's name for a screen reader, and a scroll up for the eye.

## 9. Responsive & desktop

**Mobile-first** for public + consumer surfaces — most Ivorian traffic is a phone
browser. Single column, thumb-friendly, fast.

**Desktop-grade for the pro dashboard.** A salon runs this on a PC all day; it must
feel like a desktop tool (the Planity bar): multi-pane agenda, dense tables,
persistent nav, keyboard shortcuts, hover affordances. **Shipped in B7**
([web-b7-desktop.md](web-b7-desktop.md)): Aujourd'hui is a two-pane at `xl:` —
the day's list in the main pane, a 320px right rail (a NAMED grid template,
`grid-cols-desk`, because `grid-cols-[…]` is banned) — one DOM tree, stacked
below `xl`; the journal's artist columns grow past their 168px floor and fill
1280/1536; the list pages run on `<DataTable>`; every pro page owns a width cap
at the *page* level (tables `max-w-5xl` · reading `max-w-3xl` · forms/detail
`max-w-content`) so skeleton, error and success share it; the shell breathes
(`xl:p-xl`); Médias gains its `2xl:` fourth column.

**Keyboard shortcuts (§9, B7).** The journal set: **←/→** = jour
précédent/suivant, **T** = aujourd'hui — on the Journée view only, guarded four
ways (no modifier chords · never while typing in
input/textarea/select/contenteditable · never while any `[role="dialog"]` is
open · view-scoped), with `title` hints on the matching buttons. **T is a
single-character shortcut (WCAG 2.1.4)**: the typing guard + view scope are the
mitigation, recorded here — if a remap/disable setting ever ships, T moves
behind it. A global shortcut system beyond this set is deliberately out of
scope until a real second consumer exists.

Breakpoints are Tailwind's `sm 640 · md 768 · lg 1024 · xl 1280 · 2xl 1536`, and
they map onto the same window classes as the apps
([SYSTEM.md §10](SYSTEM.md#10-layout-breakpoints-content-width-z-index)).

**A layout that only exists at one width is a bug at every other width.** The pro
dashboard's nav is the reference: a persistent sidebar at `lg+`, an off-canvas
**drawer** below — one `<ProSidebar>`, repositioned by CSS, opened by a hamburger
in a slim top bar (B0; [web-pro-mobile-nav.md](web-pro-mobile-nav.md)). It used to
be `w-60` with no breakpoint, eating 240px of a 375px phone on every `/pro` route.

**One public layout reads the window's shape, not only its width: `/recherche`'s
split view** (specified 2026-11-06 for B11.4's cover branch,
[web-swiss-salon.md](web-swiss-salon.md) §2.5, not merged; BACKLOG 101). The map
stands beside the list from `lg`, and from `md` in a window wider than tall: each
`lg:` class of the split view has a `md:landscape:` twin (`landscape` is
Tailwind's built-in orientation variant), except the list column's `lg:px-l`:
below `lg` its gutter stays `m`, so the `<h1>` keeps the header logo's x. Why: below `lg` the footer stacks and is
taller than such a window (927px at 1023 wide), so a floating « Carte » that stops
above it had left the screen by the page's end (y −255 at 1023×768, −572 at
844×390); beside the list there is no button to lose. Portrait windows keep the
list and « Carte ». The apps' phones are portrait (Android's manifest, the
iPhone's orientations; no app declares iPad, decision 162), so this layout has no app twin.
**The ordering trap:** Tailwind writes every `md:landscape:` rule after every
`lg:` rule, so in a landscape window from `lg` the `md:landscape:` twin is the one
that applies, and each pair must carry the same value. `RechercheClient`'s comment
says so. Scoping the twins with `max-lg:` would remove the trap, at the cost of
three-variant classes.

### z-index

Arbitrary z-values (`z-[5]`, `z-[6]`, `z-[7]`, `z-[1100]`) are banned. The scale is
the layer, named:

| Token | Value | Layer |
|---|---|---|
| `z-base` | 0 | Content |
| `z-sticky` | 10 | Sticky headers, the map's floating controls, the pinned action bars |
| `z-dropdown` | 20 | Menus, popovers |
| `z-overlay` | 30 | Scrims |
| `z-modal` | 40 | Dialogs, sheets |
| `z-toast` | 50 | Feedback — always on top |
| `z-auto` | `auto` | The escape from the scale. Load-bearing at one site: at `lg:` the pro sidebar is a **flex item**, and z-index applies to flex items whatever their `position` — `z-base` (0) is *not* a substitute, because `0` creates a stacking context on a flex item and would trap the salon-switcher dropdown inside the aside; `auto` does not. |

**Ties are resolved by DOM order — so if two things at the same layer can coexist,
one of them is at the wrong layer.** That is not pedantry: `JournalPanel` and the
mobile drawer were both `z-40`, and the panel renders later, so it painted above the
drawer's `z-30` scrim and stayed **bright while the whole page dimmed** (B2a). A
number carries no intent, so nobody could see the collision; `dropdown` vs `modal`
states it. Note what could *not* catch it — the two sit on opposite edges and never
overlap, and `<main>` is `inert` while the drawer is open, so a hit-test returns the
scrim regardless. Only comparing the computed layers sees it
(`tests/e2e/z-layers.spec.ts`).

### Text scale & reflow (WCAG 1.4.10)

The shared rule is [SYSTEM.md §13.3](SYSTEM.md#133-text-scaling--up-to-200) — *the
OS/browser text setting is a first-class input, a box that contains text may not
have a fixed height or width, and the fix is always more room, never a smaller
font.* This section is only what a **browser** changes about it.

**The standard is 1.4.10 Reflow (AA)**, and it is stated in CSS pixels rather
than as a font multiplier because **page zoom scales the viewport too** — a
multiplier could not describe it. Content must work, without loss of information
or functionality and **without two-dimensional scrolling**, at:

| | requirement | why that number |
|---|---|---|
| vertically-scrolling content | **320 CSS px wide** | 1280 / 4 — the 400%-zoom equivalent |
| horizontally-scrolling content | **256 CSS px tall** | 1024 / 4 |

Our pages scroll vertically, so **320 wide is the requirement that binds them**.
The gate also runs a 320×256 viewport, which is deliberately beyond the SC: it
is where sticky and fixed chrome fails, and it costs one array entry.

**320 is below every breakpoint** (`sm: 640px`), so it renders the *same*
mobile-first layout as 375 with 55px less room. There is no second layout to
design — there is one layout that has to survive less space.

**Four rules, each earned by something this gate found:**

1. **A row that cannot fit must wrap, not spill.** `flex-wrap` is the answer, as
   it was for the tab strips in §10. The journal's date navigator — `‹`, a
   `type="date"` field whose intrinsic width the UA owns, `›`, « Aujourd'hui » —
   measured 312px of the 272 available and pushed the whole page sideways.
   **A `justify-end` row that cannot wrap spills at its start**, left of x 0,
   where no page can be scrolled to: the layout viewport keeps its size and
   `horizontalOverflow` reads clean, so only the box's own edges tell. That is
   how `/pro/avis`'s « Annuler » started at x −37 at Android's 200 %, and sat
   outside its panel at normal text (§15 row 41). Every row of buttons wraps,
   in a dialog (§8, #906) or in the page.
2. **A `justify-between` row needs a `gap`.** Without one, two items may touch
   at any width, which is also SYSTEM.md §13.2's ≥8px adjacency floor going
   unmet. Both identity rows on `/mon-compte` were `justify-between` with no gap.
3. **Truncation is a loss, and every loss is declared.** A `truncate` removes
   information; whether that is acceptable depends on whether the string appears
   anywhere else, which no machine can decide. Each site carries
   `// clip-ok: <why the clipped text is not the only copy>`, pinned by
   `tokens.theme-pin.test.ts`. If it *is* the only copy, it is a 1.4.10 failure
   and gets room instead — the roster's e-mail was cut from 213px to 108 at
   **every** viewport, and it is the only on-screen identity that row has.
4. **Content requiring two-dimensional layout is an exception, and exceptions
   are written down.** The SC carves out data tables and maps. An undeclared
   exception is indistinguishable from a bug, so the four are named in
   [web-b11-reflow.md](web-b11-reflow.md) §5: `DataTable`, the pro journal grid,
   the three map canvases, and `MonthCalendar`.

**Doubled text is a second input, and 320 at normal size does not cover it.**
The salon page passed every row of this gate and still went **441 px** wide at
200 % text on a 320 phone: one `whitespace-nowrap` price
([web-salon-price-reflow.md](web-salon-price-reflow.md)). A phone doubles text
in two ways, and they fail differently:

- With **Android-style text scaling** (`text-size-adjust: 200%` on a touch
  phone), the browser grows the *layout viewport* to hold the overflow. Fixed
  bars and toasts are then placed off the screen. The document does not scroll
  sideways, so `horizontalOverflow`, which measures against that grown
  viewport, reads clean. The assertion that sees it is the viewport's own
  size: `innerWidth × innerHeight` must equal the screen's.
- With the **browser font at 200 %** (a 32px root), the viewport stays 320 and
  the page scrolls sideways.

`type-overflow.spec.ts` runs the salon page, the booking funnel and
`/pro/suppression-compte` (B0.19) at 320×568 in both modes, with a vacuity check
that the text really is doubled; and both « Signaler » forms opened, the salon
page's and `/pro/avis`'s (§15 row 41). The Pro page's first run was red: a list item's
text is a flex item that cannot shrink below its longest word, and
« automatiquement&nbsp;; » at 32px grew the page to 335px. Its items (`Item` in
`LegalPage.tsx`) hyphenate, with `break-words` as the fallback — the 404's remedy
(web-funnel-doubled-text.md §5); `Li` stays as it is on the five. Its numbered
steps (`Ol`) draw their number in the same flex shape: the browser's
`list-decimal` marker grows with the text while the list's padding does not, so
« 1. » sat in the 16px gutter, 6px from the screen's edge, with no sideways
scroll to give it away. The run now checks that each step's number starts
inside the column (a review of S1, 2026-11-14). Six more
pages widen in the Android mode and are not gated yet: §15 row 38. One trap,
measured: Chromium implements `text-size-adjust` through its text autosizer,
which recomputes when the DOM changes, so an element screenshot or a text
edit can silently drop the doubling. Check the size at the moment you
measure.

**An e-mail address breaks only at its seams, and a sentence that names one
gives it a line of its own** (2026-11-27, §15 row 39,
[web-code-sent-to.md](web-code-sent-to.md)). The app's two lines in
[SYSTEM.md §13.3](SYSTEM.md#133-text-scaling--up-to-200) (#895) hold here; what a
browser changes is the failure. A browser never cuts inside a word, so an
address wider than its line does not break, it spills: on both sign-ins' code
step, « awa.kone.nouvelle@exemple.ci » at Android's 200 % grew a 320 phone's
layout viewport to 483 px. The web form of the rule:

- The seams are a `<wbr>` before the « @ » and before each « . » of the name
  part, never in the domain (`emailSeams` in `lib/format.ts`). Not the app's
  U+200B: a `<wbr>` copies as nothing, so a pasted address stays clean.
- `break-words` (`overflow-wrap: break-word`) is the fallback only, for a piece
  wider than a line by itself. Alone it cuts anywhere: « aminata.kone@exe » /
  « mple.ci », « koffi.yao@gmail.co » / « m ».
- In a sentence, the address is a `block` run of its own with no period drawn
  (`CodeSentTo`). Inline, the `<wbr>`s let it start on the sentence's line:
  « par e-mail à awa » / « .kone.nouvelle » / « @exemple.ci. ».
- A screen reader hears the sentence as it was, from an `sr-only` copy; the
  drawing is `aria-hidden`, because its runs are element boundaries where a
  screen reader may read the address in pieces.

Gate: `type-overflow.spec.ts`, « the sign-ins' code step with a long address ».

**Every other address on the site** follows the same rule (2026-11-27, §15 row
39, [web-email-seams.md](web-email-seams.md)), through `components/BreakableEmail.tsx`:

- **An address on its own** (a roster cell, the Pro sidebar, a profile, a
  dialog's subtitle): `BreakableEmail` — an `sr-only` copy for a screen reader,
  the drawing `aria-hidden`. Not a bare `<wbr>` drawing: Chromium's
  accessibility tree holds one text node per piece (« aminata », « .kone »,
  « @exemple.ci »), and Playwright's own name computation does not show it —
  read it off CDP. **In a flex or grid item, that item needs `min-w-0`**:
  `break-words` does not lower an item's min-content, so without it the
  fallback cannot narrow the item and the page grows (« Alertes par e-mail »
  grew a 320 phone to 450 px).
- **A link that draws one** (the support address on the legal pages):
  `EmailLink` — named by its `aria-label`, the drawing hidden, and no second
  copy, because those pages' text is what search engines and AI assistants
  read. A link named from a `<wbr>` drawing gets a space at each `<wbr>`
  (« support@ myweli.com »).
- **A sentence that names one** draws it on a line of its own, in ink, no
  period after it, and a screen reader hears the sentence whole from an
  `sr-only` copy (`CodeSentTo`, « Révoquer l'accès », « Alertes par e-mail »,
  whose words were reordered so the address ends it); `EmailSeams` is the
  drawing they share. **Except the legal prose**: there the support address
  keeps its place in the sentence and only its seam moves — it is short and
  fixed, whole at normal text, and a block mid-paragraph would break the prose
  at every size.
- **A toast does not carry an address.** A pill is as wide as its longest
  word, so an address pushed it off both edges of a 320 phone at 200 %; it
  says what happened (« Invitation renvoyée. »), and the row on screen names
  who.
- **A column that holds an address is at least as wide as « @exemple.ci » at
  200 %**, or the fallback cuts a piece that a seam would have kept: the
  roster's « Membre » takes 5 parts of 13; `/mon-compte/donnees` lets the
  address go under its label.

Gate: `type-overflow.spec.ts`, « every other place that draws an address »
(each place × three addresses × the three text modes, at 320 and 1024).

**A fixed box keeps to the screen at doubled text: a dialog scrolls and its
rows wrap, a toast keeps to the gutters** (2026-11-27, §15 row 40,
[web-dialogs-toast-doubled-text.md](web-dialogs-toast-doubled-text.md)). A
fixed box does not grow the page, so every page gate reads it clean while it
runs off the screen; it is measured where it is drawn.

- **A dialog**: its panel scrolls (§8). **A row of a field and its button, and
  a row of buttons, wraps** (rule 1): « Changer le rôle » and « Inviter un
  membre » ran « Créer une fiche » to x 330 and « Créer » to 343 on a 320 phone
  at normal text, and five footers ran « Annuler » off the left at 200 % (to
  x −67). A field in such a row is `min-w-0 flex-auto`: a form control's
  automatic minimum width is its intrinsic one (a select's longest option, an
  input's 20 characters, a date's own drawing), and `flex-1`'s zero basis
  would squeeze it beside the button rather than wrap. Held for every dialog
  by a discovered-not-listed pin (`dialogs-toast-doubled-text.test.tsx`: in a
  file that renders `<Modal>`, a `justify-end` row with a gap wraps).
- **The toast is never wider than the screen less its two `m` gutters**
  (`max-w-gutterBound`, the same 16 px its placement code keeps from an edge),
  and its words sit in a `min-w-0 break-words` item, so a word wider than that
  breaks inside the pill: a one-word salon name ran it from x −40 to 360. Its
  width is otherwise unchanged: placed by `left-1/2`, a pill is at most half
  the screen, the width decisions 91 and 100 rest on (the owner kept it,
  2026-11-27); at 200 % a long message is tall there (« Ce client a un compte
  MyWeli : son numéro est celui du compte. », 10 lines, 416 px of 568).
- **One word wider than its heading's column hyphenates**, `break-words` the
  fallback (`/mon-compte`'s « Confidentialité », 291 px in 254 at 44 px; the
  404's remedy).
- **Declared loss: a native `<select>`, or a date field, draws one line.**
  At 200 % on a 320 phone the fiche select is 238 px and « Choisir une
  fiche… » needs about 265: the closed control shows it cut after « fi », and
  a long fiche name is cut the same way. The picker lists every option whole
  and the label names the field; the app's dropdowns ellipsize their chosen
  item for the same reason (SYSTEM.md §21 row 66). Accepted by the owner for
  the select, 2026-11-27; replacing the control is a redesign, not a reflow
  fix. **The same holds for « Nouveau rendez-vous »'s date** (measured after
  the sign-off): its drawing needs 297 px at 32 px and the panel has 238, so
  the closed field is cut; its picker shows the date whole. Before, it ran
  past the screen. The gate allows a native field narrower than its drawing
  only when the panel itself is (below).

Gate: `type-overflow.spec.ts`, « the dialogs, the toast and /mon-compte at
doubled text » (each dialog state: the panel on the screen, no control past
it, no select or date/time field squeezed narrower than its own drawing while
the panel has the room, every control brought on the screen by its scroll,
« Annuler » pressed;
the toast through a real flow with a one-word salon name; `/mon-compte` the
screen's size), × the three text modes at 320×568.

**A pinned action bar is fixed, with measured room, and it takes at most a
quarter of the screen** (decisions 103–105; [web-swiss-salon.md](web-swiss-salon.md)
§3, [web-funnel-bar-fit.md](web-funnel-bar-fit.md) §6). Two bars hold a page's
one action on a phone: the salon page's « Réserver » (decision 103; specified
and built 2026-11-06 on the cover update's branch, not merged) and the booking
funnel's « total + Confirmer » (decision 105; specified and built 2026-11-09 on
its own branch, stacked on that one, not merged). Both are `fixed` at the screen's foot
below `lg`, so the action never leaves the screen, as the apps' never does, and
both answer a fixed bar's fault, covering whatever ends the document, by
measurement rather than by `sticky`:

- **`BarClearance`**, rendered inside the bar, gives `<html>` an inline
  `padding-bottom` of the bar's measured height while the bar is mounted and
  below `lg`, so the page ends below the footer and its last link stays clear
  above the bar, and a `scroll-padding-bottom` of that height plus `s`, so
  focus, anchors and find-in-page stop 8 px above it at every text size
  (WCAG 2.4.11). Set before paint, kept in step by a `ResizeObserver` and
  `resize` (a text size, a compact switch, a rotation), taken off from `lg`
  and when the bar goes (the funnel's confirm step has none); no rule in the
  shared stylesheet, so the five store-linked pages never carry it. Until the
  page's script runs, the bar has no room under it (the footer's last link
  about 33 px under it at the very end with normal text, and further with
  larger text: up to 81 px under the funnel's bar and 105.5 px under the
  salon page's with doubled text, wholly under on a 320×568 phone, and about
  81 px with the browser font at 200 %; web-funnel-bar-fit.md §6.3,
  web-swiss-salon.md §3.3); once it runs, a visitor at the end is kept at
  the end.
- It is not printed (`print:hidden`): a fixed bar would stand at the foot of
  every printed page. It is as wide as the screen and never wider
  (`w-screen max-w-full`): with Android's large text a row wider than the
  screen makes Chrome widen the layout viewport past it (§15 row 38), and a
  fixed box spans that viewport.
- **Why not sticky.** From #744 to decision 105 this rule read « sticky, not
  fixed »: a sticky bar, last in its flow, takes its own room and stops above
  the footer, which a fixed bar with no room covered. But stopped above the
  footer it has left the screen by the page's very end: up to 580, 616 and
  1,060 px of scrolling back for « Réserver », and 604, 652 and 1,084 px for
  « Confirmer », at normal text, doubled text and the browser font at 200 %
  (plans 103 and 105); and the browser scrolls a focused control just into
  view at the screen's foot, under a sticky bar as under a fixed one (91
  controls wholly hidden under the funnel's, in 48 of 108 settings).
- **« Carte » stays sticky** (web-swiss-cards.md decision 5; decision 91): it
  is a floating control over `/recherche`'s list, not a page's action bar,
  and it stops above the footer; from `md` in a window wider than tall the
  map stands beside the list instead (above). A fixed bar anywhere else needs
  its own decision.
- **The quarter rule.** When the full bar would exceed 25 % of the screen, it
  keeps its action and sheds the rest into the page; the page measures the
  full bar before paint and doesn't branch on the text scale (the funnel's
  compact rule, #744). It does not bring every setting under a quarter, and
  both exceptions are written down. The salon page's bar takes more than
  25 % at 5 of the 27 settings measured (320×256 at every text setting, 25.4,
  53.5 and 44.1 %; 844×390 and 640×400 with the browser font at 200 %, 29.0
  and 28.3 %), and the compact form would bring none of the five under a
  quarter (inferred: about 73 px, 28.5 %, at 320×256 with doubled text;
  elsewhere the bar is already its button's height); accepted (decision 104).
  The funnel's compact bar takes more than 25 % at the same five (25.4, 28.5
  and 44.1 %; 29.0 and 28.3 %), today as when it was sticky, and fixed it no
  longer leaves the screen there; accepted (decision 105).

**The unit contract, stated because it was an accident until B11.** The type
scale (`styles/tokens.ts`) and the spacing scale are **px**; the sizing keys —
`width`, `height`, `minWidth`, `minHeight`, `maxHeight`, `inset`, `translate` —
are **rem**, because §2 leaves them open and Tailwind's default scale is rem. So
under a large browser font **the boxes grow and the type does not**.

- That the 48px tap floor grows with the root is **accepted**: WCAG 2.5.5 is a
  minimum, and a user who asked for larger text plausibly wants larger targets.
  It is now a decision rather than something `defaultTheme.spacing` decided.
- **A px offset positioned against a rem box is a defect**, because the two
  drift apart at any root but 16. Four were fixed in B11 — the notifications
  switch knob (`left-[22px]` inside a rem track: it stopped a third of the way
  across at a 24px root), the journal's `top: 32` offsets against an `h-8`
  header, a duplicated `320px`/`20rem` grid rail, and a `48px` claiming to match
  `min-h-12`.
- **A rem floor that fits at a 16 px root may not fit at 32.** `/pro/avis`'s
  distribution list was `min-w-56`: 224 px, then 448 px with the browser font
  at 200 %, and the page scrolled sideways to 489 px on a 320 phone (§15 row
  41). A `w-*` that the item may shrink below (`w-56 grow`) still sends it to
  a line of its own and then fits the line; a `min-w-*` cannot.
- **A toast against a floating control is placed by measurement, not by an
  offset** (§7; specified 2026-11-06, not merged). Its home may be px
  (« Carte »'s, like the band the button rides in) or rem (the salon page's bar's,
  like the bar), and from either it moves clear of the control's real box, so a px
  home cannot drift into a rem control at a large root. The home is still a token
  offset; the measuring is what keeps the two apart.

**The honest limit: this contract does not make a browser font preference
work.** Text stays px, so Chrome's Appearance → Font size still moves the boxes
and not the words. Migrating the type and spacing scales to `rem` is §15's own
row, and it is not free — the Flutter↔web mirror deep-equals raw strings and its
generator emits px, so the healing path fights the migration.

**There is no screenshot harness on the web.** Mobile found §21 rows 62 and 69
by *looking at* the 2× goldens; every finding here comes from computed geometry.
Anything ugly-but-not-clipped is outside what these gates can say.

## 10. Components

Shared components live in `web/components/`. **The library is currently one
component** (`Button`, 108 uses) — which is why there are 35 inline "Chargement…"
strings (17 of them byte-identical), 6 hand-rolled modals, 5 hand-rolled toasts and
7 ad-hoc inputs. A missing primitive doesn't prevent the UI from being built; it
just guarantees it's built inconsistently, N times.

Existing: `Button` (48-floor, `text` variant, `isLoading` — B4) · **`TextField`**
(B4) · `PhoneField` (B4) · **`Toast`**/`useToast` + **`Modal`** (B5) ·
**`Icon`** · **`Loading`** · **`Skeleton`** (+Rows/Grid) · **`EmptyState`** ·
**`ErrorState`** · **`Rating`** · **`Chip`**/`ChipButton` (all B6) ·
**`Card`** · **`StatusChip`**/`statusChipKind` · **`DataTable`** (all B7) ·
**`Tabs`** (B9 — wraps, named `role="group"`, `min-h-12`) ·
`ClientStatusChip` (A1w — a client's OWN booking only: the client rule's words,
« Non confirmé » included, and neutral drawn `ink`, the app's neutral;
`StatusChip` stays the Espace pro's, and a test keeps the client helpers out of
every file the Espace pro renders through, `StatusChip` included —
[web-account-bookings-truth.md](web-account-bookings-truth.md) §2.3, §8) ·
`AppInstallBanner` · `OpenInAppButton` · `SalonTimeHint` · `LocalityPicker` ·
`ProviderCard` · `TeamRoleChip` (a `Chip` caller since B6) · `JsonLd` ·
`Lightbox` · `SiteChrome` / `Header` · the revenue analytics' `KpiGrid`,
`DeltaBadge`, `ShareBar`, `BarSeries` (`components/pro/revenue/`, R4 — the
web twins of SYSTEM §11.3's; the chart is **one** focusable ARIA slider,
never a button per bar — [pro-revenue-analytics.md](pro-revenue-analytics.md) §22).

To build (specified in [SYSTEM.md §11.3](SYSTEM.md#113-to-build-the-gaps-this-system-creates-work-for)
where they have an app twin):

| Component | Why |
|---|---|
| ~~**`Toast`**~~ | §7 — `aria-live`. **Shipped in B5** (+ `useToast`, §15 durations). |
| ~~**`Modal`**~~ | §8 — focus trap. **Shipped in B5** — all 6 dialogs converted. |
| ~~`Loading` / `Skeleton`~~ | Kills the 35 inline "Chargement…" strings. **Shipped in B6** — per §12's shape rule (lists → Rows, grids → Grid, unknown → spinner). |
| ~~`EmptyState` / `ErrorState`~~ | ~15 error paths offered **no retry**. **Shipped in B6** — retry is real, the h1 survives the error state. |
| ~~`Rating`~~ | Glyph + numeral ([SYSTEM.md §3.5](SYSTEM.md#35-accents)). **Shipped in B6** — with the French comma the old `toFixed(1)` never had. |
| ~~`Chip`~~ | §11.3's variants; outlined = `borderStrong` (§16). **Shipped in B6** (+ `ChipButton`, the dense tier). `StatusChip.forStatus` mapping stays with the density work. |
| ~~`Card` · `StatusChip.forStatus` · `DataTable`~~ | The pro/admin density work. **Shipped in B7.** `DataTable` is the `AdminDataTable` twin mirrored from the **code** (header `bodySmall`/`textTertiary`, not the admin doc's labelMedium — the B3 lesson; **no in-widget pagination** — the doc's footer was never built in the reference either, callers own paging); four states, pulsing skeleton (the web upgrade), 48px rows. A **navigation row is a link wrapping its cells** (open-in-new-tab works; the first draft's pointer-events-under-button pattern broke real hit-testing on row text — pro.spec's clients flow caught it). `StatusChip`: **kind, not color, is the API** (`ok \| pending \| danger \| neutral`, mobile's `AdminChipKind` widened to the cross-surface inventory). `Card`: §11.3 verbatim at `p-m`. |

| ~~`Tabs`~~ | **Nothing in this section had ever specified a tab or segmented control** — no `Tabs`, no `SegmentedControl`, and no row here asking for one. The result was **five byte-identical** hand-rolled strips (`grep -rn "flex gap-s border-b border-divider" web/components` returned all five in one line), each carrying the same overflow and the same 38px tap target. **`Tabs` shipped in B9**; a general `SegmentedControl` did NOT — the one other control of that family (`DisponibilitesClient`'s buffer presets) became a `ChipButton`, which is the existing primitive for a selection chip row. It wraps rather than scrolls (a desktop has no swipe affordance), plain buttons inside a named `role="group"` rather than ARIA tabs (which would oblige APG arrow-key navigation), and `min-h-12`. A missing primitive does not stop the UI being built; it guarantees it is built inconsistently, N times — and this is the section's own sentence, proven a second time. |

(`TextField` and Button's `text`/`isLoading` parity landed in B4. The switch
remains hand-rolled in NotificationsClient — §10 specs no Switch primitive; its
48px target and row-label association were fixed in place.)

## 11. Rendering & performance

Per [WEB.md](../WEB.md): public pages are SSG/ISR (crawlable, fast); authed
surfaces are SSR + client components. All API access goes through the **generated
typed client** — never hand-rolled fetch types. Meet the Core Web Vitals budgets:
minimal public-page JS, `next/image`, code-split authed routes.

## 12. SEO / AEO / GEO

*(Carried forward — presentation conventions for every public page.)*

- One `<h1>` = the page's core entity (salon name + commune; or « Coiffure à
  Cocody »).
- **Answer-first**: a concise, extractable lead paragraph, then the detail.
- **Structured data is part of the design** — every public page ships valid JSON-LD
  (`LocalBusiness` / `Review` / `Service` / `FAQPage` / `Breadcrumb`) as a
  first-class output, not an afterthought.
- Headings phrased as real user questions where natural; FAQ blocks on provider and
  landing pages. The brand `Organization` entity and `llms.txt` stay consistent.

## 13. The app-install push

*(Carried forward.)* A recurring, **non-annoying** nudge to install the mobile app —
web converts, the app deepens:

- **`AppInstallBanner`** — dismissible, on public + consumer pages (« Réservez plus
  vite — téléchargez l'app »), store links + deferred deep link. Remembers
  dismissal; never blocks content; one per session.
- **`OpenInAppButton`** — contextual (« Ouvrir dans l'app ») on a provider/booking.
- After a successful web booking → a « continuez dans l'app » card.
- Always token-styled, French, and **never a modal interstitial** (it would hurt
  both SEO and CWV).
- **One declared exception: `/pro/suppression-compte`** (B0.19,
  [web-pro-account-deletion.md](web-pro-account-deletion.md) §4.2). It is a
  `/pro/…` page and wears the Pro sign-in's header (`SiteChrome`'s `PRO_AUTH`),
  so no banner renders there: the only banner is the client app's, and a person
  deleting a salon account is not pushed to install. Held by
  `site-chrome.test.tsx` (a store link set, no banner on that path).

## 14. Enforcement

| Rule | Gate |
|---|---|
| Token contrast (§1) | `tokens.contrast.test.ts` — real WCAG math, same floors as the apps, **and (B3) a completeness gate: every `colors` key must carry an assertion** |
| The Flutter↔web mirror (§1) | **`tokens.mirror.test.ts`** (B3) — parses `mobile/lib/core/theme/` + the §9 doc tables per run; per-family equality both directions; parser self-checks (comments stripped, then every `static const\|final … =` candidate must parse — a `static final` or type-inferred declaration screams; doc tables row-counted; the theme directory manifest-pinned); heal with `npm run gen:tokens` |
| The brand font (§3) | **`e2e/served-html.spec.ts`** asks the browser what the `<h1>` computed, which face loaded, and that the file came from our origin with a 200: a missing class on `<html>` only falls back, silently. **`brand-font.test.ts`**: the file is a real woff2 within 20 KB, its licence travels with it, `swap`, the fallback adjustment and the preload are set, and no code imports a Google font. **`tokens.theme-pin.test.ts`**: one family, the variable first, and no weight the file lacks |
| Script weight (WEB.md §7) | **`lighthouserc.json`**: `resource-summary:script:size`, 175 KB on `/`, `/suppression-compte` and `/pro/suppression-compte` (B0.19; the last also in `tool/lighthouse-production.json`). **`sentry-bundle.test.ts`**: Sentry's tracing code stays out of the bundle and no config samples anything, because with the code gone a sample rate would silently do nothing |
| Tokens only (§2) | **Closed Tailwind theme** (B2a) + `eslint-plugin-tailwindcss` (`no-custom-classname`, `no-arbitrary-value`) as **errors** — **and** `tokens.theme-pin.test.ts`, because the lint has two blind spots (bare `const` class strings; a bare `rounded`, which it passes clean while Tailwind emits nothing). Config lives in **`.eslintrc.js`**, not `.json`: the plugin resolves `tailwindcss` relative to `dirname(settings.tailwindcss.config)`, so a *relative* config path makes it look in `.` and throw — JSON cannot compute an absolute path |
| Layering (§9) | `tests/e2e/z-layers.spec.ts` — the drawer/scrim/panel stack and the map control, asserted on **computed layers** (a hit-test can't see it: `<main>` is `inert` while the drawer is open, and inert content isn't hit-tested) |
| Semantic HTML, labels, keyboard (§4–§6) | **`eslint-plugin-jsx-a11y` strict** — `label-has-associated-control`, `click-events-have-key-events`, `heading-has-content`, `anchor-is-valid`, … |
| The whole of §4–§8, on real pages | **`@axe-core/playwright`** over **13 routes + 2 stateful scans** (an open Modal, a visible toast) inside the **already-blocking** e2e job (`tests/e2e/axe.spec.ts`, B5; proof-red at base: 11 violations / 5 rules / 8 routes — 3 rules were new finds) |
| Regression | Lighthouse a11y ≥ **0.95** as an **error** on `/` + `/connexion` (B5; SEO ≥ 0.9 errors on `/` — `/connexion` is deliberately noindex, so its SEO score gates nothing). `/suppression-compte` (L1) and `/pro/suppression-compte` (B0.19, indexed by decision 140) carry a11y 0.95 **and** SEO 0.9 as errors. **Each collected URL is asserted by exactly one block**, every pattern anchored to its host and end, in both configs (`cwv-budget.test.ts`; §15 row 27) |
| **Reflow — WCAG 1.4.10 (§9)** | **`tests/e2e/type-overflow.spec.ts`** (B11) — every route **in its matrix** (20 today, not every route in the app) at **375×812, 320×512 and 320×256**, one `describe` per viewport (`test.use` is a declaration; it cannot be a loop around `test()`). Five assertions per subject: no document-level sideways scroll **naming the elements that start it**, no element spilling its own box, no `nowrap` flex row overflowing its container, **nothing cut off the bottom of a `hidden`/`clip` box**, and **nothing actually truncating**. `/pro/connexion` runs before every authed row, because `signInPro` drives that UI and a login broken at 320 would misattribute every authed failure. **What the five cannot see** is a line count or a distance — a row that wraps is, to them, a row that fits — so a subject may carry its own `measure` hook, run before them. One does: the Pro client card's phone row (the 20th subject) — the number on **one rendered line**, a dropped action clear of the number's line, and « Appeler » / « WhatsApp » / « Nouveau rendez-vous » **≥8px apart** (SYSTEM.md §13.2), which is the only place adjacency is measured on the web. **Doubled text** (§9) is a second run in the same file, at 320×568 in both modes: the salon page, the booking funnel and `/pro/suppression-compte` (B0.19) |
| **Truncation is declared (§9)** | **`tokens.theme-pin.test.ts`** (B11) — every `truncate` / `line-clamp-*` / `text-ellipsis` carries `// clip-ok: <why the clipped text is not the only copy>`. Reads the TypeScript AST's string literals, so prose *about* truncation is never flagged. The browser half proves nothing is being cut; this proves every class that could cut was thought about |
| Type does not overflow (§3) | `tests/e2e/type-overflow.spec.ts` — the same file, and it predates the reflow work (B2b). **Listed here for the first time in B11**: it and the tap-target gate below have existed for several slices and appeared nowhere in this table, which is how an enforcement inventory quietly stops being one |
| Tap targets ≥ 48 (SYSTEM.md §13.2) | `tests/e2e/tap-targets.spec.ts` — an explicit named list of controls, so it sees nothing it was not told about. Row 26 (`Faq.tsx`'s `<summary>` at ≈35px) is exactly what that costs |
| A salon with no name (SYSTEM.md §17.2) | **`tests/unnamed-salon.test.ts`** (B9.10) — the words from `lib/salon-name.ts`, and a pin: no « ce salon » / « votre salon » / « le salon » literal, no `?? 'Salon'` or `?? 'MyWeli'` fallback, outside that file |
| Everything | typecheck · lint · `vitest` · `next build` |

Two of these are the point:

- **`.eslintrc.js`** (not `.json` — stale since B2a) now extends
  **`plugin:jsx-a11y/strict`** (B4): the four rules named above plus ~20 more, as
  errors, with one calibration — `label-has-associated-control: {depth: 25}`
  (the default depth-2 walk false-positived on label text three levels deep).
  At B4's branch base the strict set measured **16 errors across 5 rules**; all
  16 were fixed for real — **zero disables** — and the theme-pin now rejects any
  `eslint-disable jsx-a11y/*` that lacks `ds-ignore:` prose. Trivia with a moral:
  three of the 16 were `img-redundant-alt` catching the **French** word « Photo »
  — the rule's banned-word list is language-blind, the alts were reworded to say
  what the image shows.
- **Lighthouse was `continue-on-error: true`, a11y `warn`, one URL** — a gate
  that cannot fail, looking at one page. B5 promoted it: the job blocks, a11y
  0.95 + SEO 0.9 are errors (perf/best-practices stay `warn` — the flake-prone
  pair), and `/connexion` joined via `assertMatrix` (a11y only — it is noindex
  by design).

## 15. The known-violations register

Counted in the code as of 2026-07-14. Each burn-down PR drives a row to **0**.

| # | Rule | Violations | Worst instance | Slice |
|---|---|---|---|---|
| 1 | Layout works at every width (§9) | ~~1~~ → **0** | the pro sidebar ate 240px of a 375px phone on every `/pro` route; now an off-canvas drawer below `lg`, persistent at `lg+` ([web-pro-mobile-nav.md](web-pro-mobile-nav.md)) | ✅ **B0** |
| 2 | `textTertiary` ≥ 4.5:1 | ~~170~~ → **0** | was 3.22:1; the token is now **4.76:1** (the value alone healed all 170) — and the ink softened to `#1A1A1A` | ✅ **B1** |
| 3 | Control borders ≥ 3:1 | ~~186~~ → **0** | `borderStrong` on every control boundary: `<TextField>` bakes it in; the 6 copy-pasted `const input` strings and every remaining hand-classed control were upgraded in place, **including the phone widgets the original count never saw** (react-phone-number-input renders an input + a country select the grep missed — `.myweli-phone` now draws borderStrong too). "~20 hand-classed" was really 93 literal controls + ~12 phone-widget internals | ✅ **B1 → B4** |
| 4 | Token exists ⇒ no substitution | ~~1~~ → **0** | `gold #B8860B` is exported; `TeamRoleChip` uses it. A test grep-pin fails if any `bg-/border-starRating` returns | ✅ **B1** |
| 5 | Splash matches the app | ~~1~~ → **0** | `manifest.ts` `background_color` → `#F6F7F9` (no more black flash); `theme_color` stays brand black | ✅ **B1** |
| 6 | Closed theme (§2) | open → **closed, except sizing** | `colors` · `borderRadius` · `spacing`(rhythm) · `zIndex` · `screens` · `transitionDuration` are now `theme`, not `theme.extend`: a non-token utility **does not exist**. Held by `no-custom-classname` (**0**) + `tokens.theme-pin.test.ts`, because Tailwind emits *nothing* for an unknown utility — a dead class ships as an unstyled element and no build, typecheck or test can see it. Proven by diffing the emitted CSS: 298 → 287 selectors, every one of the 11 deliberate. **`fontSize` closed in B2b** — the 15-style scale now lives in `tokens.ts`, mirrored from `text_styles.dart` (the code) rather than §4's table (the doc, which omitted tracking). **`maxWidth` closed in B2c**, which also fixed a live leak (row 7g). **Sizing is deliberately NOT closed** — it is not a token class (row 6b) | ✅ **B2a + B2b + B2c** |
| 6b | A sizing scale (§2, §9) | **won't do** | B2c checked the premise and it is wrong: **sizing is not a token class** ([§5](SYSTEM.md#what-§5-does-not-govern)). `AppTheme` has 19 constants (8 spacing · 6 radius · 5 icon); mobile sizes every box with a raw number; its pin cannot see them *by construction* (the regex needs `)` right after the number, so a sized container never matches) and calls the firewall **complete** anyway. A web-only scale would be the **fourth** mirror divergence — and the first with no upstream for B3. What B2c did instead: ported §7's icons, closed `maxWidth`, and put the doctrine in §5 where a reader will find it. ⚠️ And recorded the trap: closing these keys would silently delete `w-full` (**58 uses**) and 111 other literals — they come from each key's own block, not from `spacing` | ✅ **B2c** |
| 7 | No arbitrary values (§2) | ~~`z-[5]` `z-[6]` `z-[7]` `z-[1100]` `py-[2px]`~~ → **0 undeclared** | `no-arbitrary-value` is an **error**. Every arbitrary `z-` is gone: `z-[5/6/7]` were never isolated (no stacking context in the chain) so the JournalGrid column is now ordered bottom-to-top in the **DOM** and needs no z at all; `z-[1100]` was cargo cult (maplibre's own vocabulary is 1/2) → `z-sticky`. **14 declared exceptions** remain (B2a left 18; B2b cleared the 4 type ones — `JournalGrid`'s survives for its `py-[2px]`), each with a `ds-ignore:` reason the pin test enforces: a `calc()`, two grid templates, a gradient, the switch's exact 44−20−2 travel, the 2px chip paddings… | ✅ **B2a** |
| 7b | Type below the §3 floor | ~~4~~ → **0** | the 4 `text-[10px]` are `text-labelSmall` (11px). Not a rename — §4 is explicit ("there is no 10px token and there will not be one"), so this is a redesign: +1px, and the badges gain the line-height an arbitrary size never emitted. `ClientCardClient`'s inherited its `<h1>`'s 28px line and is now a 16px box — smaller, and correct | ✅ **B2b** |
| 7c | **The pin was blind** | ~~2 files~~ → **0** | B2a's `stripComments` read the `/*` in `accept="image/*"` as a block comment with no close, so the pin saw **nothing** from that line to EOF in `MediasClient` + `DepositProof` — hiding 6 real type usages. It shipped that way. Replaced with a **TypeScript AST walk**: comment-immune by construction rather than by regex, and it reaches the 4 bare-`const`/default-param strings ESLint cannot see | ✅ **B2b** |
| 7d | **The pin had no positive rule** | ~~1~~ → **0** | every rule was a prohibition, and during B2b's own migration window — classes renamed, config not yet wired — all 555 emitted **nothing**, the site rendered at browser-default 16px, and the pin passed **green**, because the old tokens it bans were gone. "No forbidden classes" ≠ "the classes we use exist". A `resolveConfig` assertion now makes the second claim | ✅ **B2b** |
| 8 | **Visible focus (§5)** | ~~0~~ → **shipped** | §5's base rule verbatim (2px `borderFocus`, offset 2, radius md) + the "Aller au contenu" skip link as the first focusable on every page. Counts corrected: **180** buttons (109 `<Button>` + 71 raw), not 178. Keyboard-only trigger **measured** in `focus.spec.ts` (proven red first): ring on Tab, none on a clicked button — and a clicked *text field* legitimately shows it (platform behaviour, recorded not fought). The one place the global ring cannot work — the phone country select, an invisible overlay — keeps a hand-written ring on its sibling icon, fixed from its pre-§5 form (`:focus` → `:focus-visible`, `primary` → `borderFocus`, offset 1 → 2) | ✅ **B4** |
| 9 | Labelled inputs (§6) | ~~0~~ → **every control associated** | `<TextField>` (label + `useId`) across the funnels, account, booking, clients, dialogs; label-*wrapped* forms (ProfilClient's `Field`, the label-wrapped dialogs) kept their working implicit association — the metric that matters is *associated*, not *htmlFor specifically*. The funnels' 8 placeholder-only inputs have real labels ("Votre e-mail" replaced its placeholder; "Code à 6 chiffres" became one; "07 00 00 00 00" survives as a format example, the one legitimate placeholder role). Optional fields say « (optionnelle) » in the label (§14 rule 6) | ✅ **B4** |
| 10 | Errors tied to fields (§6) | ~~0~~ → **wired** | `<TextField>`/`PhoneField` render `aria-invalid` + `aria-describedby` (error id first, hint id second) + `<p role="alert">`; `useFieldErrors` implements §14 rule 2 (validate on submit, re-validate on change once errored, `set()` for server faults — « Code incorrect ou expiré » now renders under the code field). The funnels' `disabled={!emailValid}` gates — rule 5's dead-end anti-pattern — are gone; an invalid submit answers with a field error. E2e-proven: the describedby chain resolves id-by-id. **The first `validate()` replaced the whole error map** — a step-2 submit wiped a still-unfixed step-1 error and the submit fired with the empty value (the review proved it on ProRegister's businessName); it now **merges**, touching only the keys it validated, and ProRegister validates each path's full field subset | ✅ **B4** |
| 11 | jsx-a11y strict (§14) | ~~off~~ → **on, 0 errors, 0 disables** | branch-base proof-red = **16 errors / 5 rules** (3 were `label-has-associated-control` depth-2 false positives → `{depth: 25}`; 3 were `img-redundant-alt` catching the **French** « Photo » — reworded to say what the image shows; the rest: the 2 raw PhoneInput labels, the dialog backdrops restructured to ProShell's aria-hidden-scrim precedent, the `/recherche` hover-sync wrapper gaining focus parity). The theme-pin rejects an undocumented `eslint-disable jsx-a11y/*` | ✅ **B4** |
| 12 | Announcements (§7) | ~~0~~ → **wired product-wide** | the count was low three ways: 5 toasts (1 announced — unreliably: its region mounted WITH the text, against §7's own rule — and it was the one toast missing `z-toast`), **plus ~63 silent outcome sites nobody had counted**. Shipped: `<Toast>`/`useToast` (§15 durations; the region always exists, text swaps inside) over the 4 fixed toasts + the map note in place; `role="alert"` on **56** error-outcome sites; persistent `role="status"` on the 5 « Enregistré. » confirmations + the go-live banner; sr-only status twins for the 2 « Copié ✓ » swaps. « Chargement… » → B6's `Loading`. **The review then broke the first "wired product-wide" claim four ways**, all fixed: in-dialog errors announced via the OUTSIDE toast — which `aria-modal` prunes from the a11y tree (ManualBooking's « Ce créneau est déjà pris. » was inaudible with the dialog open) → in-dialog `role="alert"`, the dialog's `onToast` died; three **replaced-form successes** (ReviewForm, DepositProof — the payments flow —, ReviewList's report) were silent AND dropped focus to `<body>` → the confirmation takes focus itself (`lib/focusOnMount.ts`; a focused element is announced, a status region mounted with its text is not); ReviewList's 401 prompt → alert; and the « Copié ✓ » status said « Identifiant copié. » while the button copies the **data export** → « Données copiées. » | ✅ **B5** |
| 13 | Focus-trapped dialogs (§8) | ~~0 of 6~~ → **6 of 6** | the debt was wider than the trap: focus-in/restore **0/6**, scroll lock **0/6**, Escape **2/6**, three scrim patterns. One `<Modal>` (trap · Escape · restore guarded on `isConnected` · scroll lock · aria-labelledby'd h2) converted all six; the revoke confirm focuses **Annuler** (SYSTEM §15). `Button` gained `forwardRef` for exactly that. **Review corrections**: the Lightbox conversion had broken portrait photos (the panel's content-driven height severed the `max-h-full` chain — clipped, unscrollable) → `panelClassName="contents"` restores the pre-B5 geometry byte-for-byte; the ⋯-menu dialogs restored focus to `<body>` (the menu item — the captured opener — unmounts in the very commit the dialog mounts) → `returnFocusRef` aims at the row's ⋯ trigger; Escape now ignores `isComposing` (an IME cancel must not eat the dialog) | ✅ **B5** |
| 14 | Heading order (§4) | ~~1~~ → **0** | the count was 1 of **2**: `/recherche`'s h1→h3 (fixed by promoting the tertiary count `<p>` to the visible « N salons » h2 — the card was already correct on home/landing under their h2 sections) — and `/mon-compte/[id]` had **no h1 at all** (the salon-name h2 is promoted; it is the page's only heading). Row 7f's 4 token-less h2s joined `text-titleLarge` here. **The review then found the count was really 5**: AREA taxonomy landings skipped h1→h3 (the two h2 sections above the list are root/city-gated) → the « N salons » count h2, same pattern; `/recherche`'s mobile « Carte » view display:none'd the page's only h1 → an sr-only, `lg:hidden` twin in the map pane; and `/mon-compte/[id]`'s not-found state — the route this slice promoted an h1 on — was a zero-heading dead end → a real error state (h1 + alert + « ← Mes rendez-vous »). The ~15 pro clients' one-line error states remain h1-less inside the shell's landmarks — B6's `ErrorState` owns them (row 16) | ✅ **B5** |
| 15 | axe on real routes (§14) | ~~none~~ → **13 routes + 2 stateful scans, blocking** | proof-red at base (measured in a worktree, `axe-base.json`): **11 violations / 13 nodes / 5 rules / 8 of 12 routes** — and 3 of the 5 rules were violations **nothing in this register knew**: `region` ×7 routes (the home hero — h1 + search — sat OUTSIDE `<main>`; the install banner was landmark-less chrome everywhere), `nested-interactive` (maplibre stamps `role=button` on its marker wrapper around our named pin — the child now claims the wrapper as presentation before `addTo`), `aria-prohibited-attr` (MapEmbed's aria-label on a role-less div), `empty-table-header` (Équipe's actions column). The row-21 radiogroup never fired at base because the stars' route wasn't in the first matrix — it is now (13th route). Lighthouse promoted to blocking (a11y 0.95 + SEO 0.9 as errors; `/connexion` a11y-only — noindex by design). **Review hardening**: the gate now aborts the CARTO basemap CDN like every other map spec (live tiles + `networkidle` + a 6-route budget = a blocking gate that flakes, and proof-red vs CI scanning different DOMs); the matrix grew to **15** (+ the area landing whose skip it had missed, + `/pro/apercu`); the toast scan asserts the pill **survived** `analyze()` (success auto-dismisses at 3 s — expiry would have made the scan silently vacuous) | ✅ **B5** |
| 16 | Shared primitives (§10) | ~~1~~ → **the library is real** | the ledger, closed item by item: the 35 « Chargement… » (18 byte-identical) → `Loading`/`Skeleton` per §12's shape rule — the first skeletons with `animate-pulse` in the product (`motion-reduce` stilled); the ~20 empties (ZERO icons product-wide) → `EmptyState` with mobile's anatomy (icon · title · WHY · action — favoris/clients gained real actions; the emptiness LINE keeps sub-section one-liners inline, recorded in the spec); the 12 dead-end errors whose copy said « Réessayez. » with no control → `ErrorState` with REAL retry (named `load()` or a reloadKey re-arming the init effect) + the page h1 (closing B5's ~15 h1-less states); 6 hand-rolled « Envoi… » swaps → `Button isLoading` (the 7th is a file-pick `<label>` — recorded); `OtpLoginForm` **deleted** (zero callers, zero tests); the Toast action row stays deferred — `ErrorState`'s retry is an inline button, still zero action callers. **The review then caught the retries LYING** (all fixed): ClientsClient retried unfiltered under filter UI still marked active; Revenus retried 'all' under a selected « Semaine » chip; ProAppointmentDetail told the pro a 5xx meant « introuvable » (only the true 404 is terminal now); Notifications' prefs failure said « Rechargez la page » with no control; « Effacer la recherche » flashed the onboarding empty-state mid-reload and raced its own debounce; BookingFlow's bimodal session probe wore a list skeleton | ✅ **B6** |
| 7e | Icons borrow a type role | ~~2~~ → **0** | the count was the *tokenised* ones. Measured, the same `✕` rendered at **12, 14, 22px and three inherited sizes** — the drift was in the 24 nobody counted. §7's scale is ported (`text-iconXS…XL`, **a bare size** — see §3) and 10 standalone glyph controls snapped to it by §7's own method. The inheriting ✕s sat at the 16px body default → `iconXS` is **zero-pixel, box included** (measured: font 16 · line 24 · box 24 on both sides); the rest move by the snap and every one **grows** (♡ 22→24, box 26→28), which is the right direction for row 7h. **The first attempt did not**: baking `lineHeight: 1` shrank 7 boxes by 4–8px, and the review measured it — a font-size token quietly regressing the tap-target metric this very slice added. A glyph *inside a sentence* (`★ 4,8 sur 5`, `← Tableau de bord`) is text, not an icon, and was left alone | ✅ **B2c** |
| 7g | **The `maxWidth` leak** | ~~5~~ → **0** | `maxWidth` spread `spacing` **first**, so `max-w-s`=8px · `max-w-m`=16px · `max-w-l`=24px · `max-w-xxl`=48px · `max-w-xxxl`=64px — rhythm tokens acting as max-widths — while `max-w-sm`=24rem and `max-w-xl`=36rem, because Tailwind's names win where they collide. `max-w-l` (24px) and `max-w-xl` (576px) sat adjacent in one scheme, **24× apart**. Closed to the named steps; the 7 in use are byte-identical | ✅ **B2c** |
| 7h | **Tap targets ≥ 48 (§13.2)** | ~~0 of ~10~~ → ~~0 remaining~~ → ~~**5 more, found in B9**~~ → **a sixth, found in B11 (row 26)** | the count was wrong **three** times over: the glyph floor was **16px** (not 18); the census missed HeaderBell (20×20) and the phone country selects; and the first "0 remaining" claim here was **false** — the adversarial review measured a long tail the sweep never reached (the header logo 70×28 and « MyWeli Pro » 112×28 wordmark links, sidebar nav links 207×36 at a 4px stride, the salon switcher ~30, ManualBookingDialog's checkbox/client rows 28 and « Changer » 57×20, ClientCardClient's tag pills + tel links + « Supprimer », DayHoursEditor's « Travaille » rows) — **and** four adjacency violations the sweep itself had *created* with two-sided negative margins (banner ✕/bell/hamburger abutting neighbours at 0–4px; fixed one-sided), plus MediasClient's 3×48 IconBtn row overflowing its 155px grid-cols-2 card at 375 (fixed: 1-col base / `sm:2` / `lg:3` + a wrapping footer). Fixed by A4a's two patterns, ported: bordered boxes/pills grow visibly (`Button` 36→48 = mobile A3's `Size(0, 48)`; chips 28→48; IconBtn; the Lightbox ✕ pill; ReviewForm's stars 24→48 each **+ `gap-s` fixing their 4px adjacency violation**); tight-layout glyphs grow invisibly (padding + **one-sided** negative margin where a neighbour exists, glyph unmoved); the switch keeps its 44×24 track inside a 48 target, labelled by its row title; the photo-✕ badges got 48 wrappers at compensated offsets; text-links became `<Button variant="text">` or floored in place. MonthCalendar cells: **height floored at 48, width grid-bound (~43 at 375px)** — recorded, not hidden. Pinned by `tap-targets.spec.ts` (boundingBox ≥ 48 over the control table, incl. the review's finds; EquipeClient's ⋯ is floored in code but **not pinnable** — the stub seeds no second member, and the first draft's guard passed vacuously). B5 found one more in passing — the map's « Autour de moi » at 40px — floored + `borderStrong`; B6 found another — Revenus' period chips (`px-m py-xs`, no floor) — fixed by `ChipButton` | ✅ **B4** (+B5, B6)  ⚠️ **"0 remaining" was wrong a fourth time (B9).** Every button in all five tab strips measured **38px** — `py-s` on a 20px line, plus the active tab's 2px underline — and `tap-targets.spec.ts` never saw them, because it asserts an explicit list of controls and no entry named a tab. **And the widest strip passed a tap-target check at 56px while being the most broken of the five:** its row needed 340px of 327, so flexbox shrank the items, `min-width: auto` stopped « En attente » at its longest word, the label wrapped to two lines and `align-items: stretch` grew all four buttons to match. Fixing the overflow alone would have turned that green subject red — which is why B9's `<Tabs>` carries `min-h-12` and `flex-wrap` as one change. All five gated now — **and a SIXTH, which the class-string sweep could not reach**: `DisponibilitesClient.tsx`'s five buffer-preset buttons, same family, same 38px, on a route `tap-targets.spec.ts` did not cover at all. It escaped because it already wraps — the overflow was never what it got wrong. Converted to `ChipButton` (which carries the floor, and fixes a §16 `border-border`→`borderStrong` miss in passing). Both the active AND inactive states are measured now: every subject had named the default-active tab, so the 36px inactive button — the commoner state — had never been measured in a browser |
| 7i | No `<Icon>` component | ~~4 channels~~ → **governed, honestly recounted** | `<Icon>` (a named Material-path registry, §7-token sized, `currentColor`) unifies the SVG channels — the two private inline registries (salon-pin ×4, Notifications ×7) consolidated, the 4 registry sites converted; the hamburger stays the one stroke svg (redrawing it filled = a look change for zero doctrine gain). The recount: the font-size glyph channel is **CORRECT by §3's own doctrine** (a text character's size IS a font-size — B2c governs it, not a violation); the two `globals.css` sizes are **not icon sizes** (the 44px `.myweli-pin` is marker/tap geometry HOSTING an on-scale 20px `<Icon>`; the 22px user dot is a dot) — documented in §3 | ✅ **B6** |
| 7j | `contentMaxWidth` unapplied | ~~defined, **zero** usages~~ → **applied — the selector is emitted for the first time** | the census found >720px prose at exactly five places, all capped: the taxonomy landing (768→720) · ProviderView's description + FAQ (the 768–1024 band, where prose ran to ~1024; at `lg+` the 3-col grid already held ~650) · Revenus (768→720, the ledger fits) · Disponibilités + ProAppointmentDetail (were unbounded). **The exclusion list is part of the row** (web-b7-desktop.md): maps, the journal, media grids, calendars, card grids, and Abonnement's `md:grid-cols-3` offer CARDS keep their widths — §10 caps *text and forms*, not layouts **A11 C6 gave it an upstream.** The `720px` was hard-coded here, under a comment admitting it stood in for §10 — which lived in prose and in no code on either surface. It is generated now, from `AppTheme.contentMaxWidth` through a fourth token family (`LAYOUT_KEYS` → the `layout` export → `maxWidth`), so the surfaces agree by construction rather than coincidence. §2's objection to a web sizing scale — *"the first with no upstream for B3's generator to track"* — is retired by supplying the upstream, not by ignoring it. And `maxWidth` gained the wiring assertion it never had. | ✅ **B7** |
| 7f | `<h2>` with no type token | ~~4~~ → **0** | all four (`ClientCardClient` ×2, `JournalPanel`, `ProRegisterClient`) joined their 38 peers on `text-titleLarge` (ProRegister's also traded `font-medium` for the peers' `font-semibold`) | ✅ **B5** |
| 17 | Reading text = 16px (§3) | ~~356~~ → **0 reading sites at 14** | the row was wrong THREE ways: the base was **308** (not 356), `bodyLarge` had **ZERO** usages (not "once"), and "the app reads at 16px" was false for paragraphs — mobile's salon descriptions + empty-state bodies are bodyMedium(14); its real 16s are the settings ListTiles, auth prompts and TYPED TEXT (M3's default; role counts 227 bodySmall · 159 bodyMedium · 86 titleMedium · 31 bodyLarge). Shipped as the owner's **HYBRID** — the reconciliation is exact: **308 = 72 net-flipped + 236 stay** (three ③ over-flips were reverted in the adversarial review — a caption, a terse tick, a picker placeholder — so they count as stay), plus **8 token-less reading paragraphs declared** (the salon page's intro — the most-read sentence on the most important public page — carried NO type token and read 16 only via the browser default, the phone-input accident in prose form) and the phone widget's typed text made explicit in CSS. Flipped: reading copy (descriptions, FAQ + review text on both surfaces, EmptyState/ErrorState bodies, dialog guidance, replaced-form confirmations, the account + pro settings rows — mobile's ListTile-bodyLarge twins, auth prompts) + **ALL typed input text** (7 shared consts + 21 inline fields, one of which — DepositProof — the census missed and the whole-product tag scan caught; and HomeSearch's two inputs, which typed 16 only by a token-less accident — invisible to the audit grep, caught by the review, now declared). Stays 14 BY DOCTRINE (the exclusion list is part of the row): DataTable cells, meta lines, controls/tabs/menus/sidebar, Toast/Loading/banners, `<dl>` fact-lists, field labels/hints + the 37 `role=alert` field errors (M3 parity), the five terse « Enregistré. » ticks (a toast that didn't float), operator-row primaries. **Found in passing**: type-overflow's salon route had been VACUOUS since the slug scheme changed (`/salon/salon-excellence` scanned the 404 page, which also doesn't overflow) → repointed at the real salon. Emitted CSS: **+1 selector — `.text-bodyLarge`'s first emission ever** (16px/24px/0.5) — and −0. Mobile's own 14px paragraphs → SYSTEM §21 row 27 | ✅ **B8** |
| 18 | Desktop-grade pro dashboard (§9) | ~~`xl:`/`2xl:` = 0~~ → **13 selectors, every one deliberate** | the stretched phone column, dismantled piece by piece (emitted-CSS diff: +13/−3, the 3 removed died with Équipe's hand-rolled `<table>`): **Aujourd'hui two-pane** at `xl:` (main = the day's list, 320px rail = interrupts→stats→revenue→links; ONE DOM tree, grid placement; the template is a NAMED token `grid-cols-desk` because `grid-cols-[…]` is banned) · **four `DataTable` conversions** (Équipe re-based keeping `Actions pour {email}` + the ⋯ menu; Clients rows = LINKS to the card; Revenus' ledger; Catalogue with the inline editors RETHREADED below the table — same `open` state machine) · **journal columns `flex-1`** past their 168px floor (2×459px @1280, measured; the positional-click pin at pro.spec holds — position is column-relative) · page-level width caps (5xl/3xl/content — every state shares them) · `xl:p-xl` shell · Médias `2xl:grid-cols-4` · **shortcuts ←/→/T** (guarded; §9) · the **kind-tint sweep** (6 real pill sites; KYC + Abonnement are *banners*, honestly excluded) · **19 hand-rolled boxes → `<Card>`** at `p-m` density (the dialog panel + the interactive card-link stay — a Card is not an interactive host). **Corrections the slice itself forced**: the DataTable row-click first shipped as a full-row button UNDER pointer-events-none cells — real hit-testing on row text was broken (caught by pro.spec's clients flow) → navigation rows are links WRAPPING their cells; and the census found web's « À confirmer » counted TODAY only while the app's « Demandes » is `pendingRequests` across ALL dates — a salon with Monday requests read « 0 » on Friday → parity fixed, lockstep-pinned (1-from-stats vs 0-today-only). **The adversarial review then broke four more claims** (4 confirmed by execution + 8 whose refuters died on session limits, hand-verified — an unverified finding is not a rejected one): the DataTable had traded Équipe's REAL `<table>` semantics for an unlabelled div grid (WCAG 1.3.1 — and axe *cannot* see it: it only runs table rules on elements exposed as tables) → the markup is an **ARIA table** (`table → rowgroup → row → columnheader/cell`), the row control moved INTO the first cell with a row-wide stretch (cells stay outside it, so table nav reads clean), and tracks are `minmax(0, Nfr)` so one long email can't misalign its own row; the **Catalogue editor was UNKEYED** — main keyed it per row, so « Modifier » A→B kept A's `useState(initial)` form and **saved A's data onto B** → keyed by the edited id, the row carries `aria-current` + tint, `aria-expanded` on « Modifier », and a **focused heading** names the item (it mounted below the fold with zero feedback — focusOnMount scrolls AND announces); the **shortcuts fired under the open JournalPanel** (a panel, not a dialog — the guard couldn't see it) → the panel is a non-modal `role="dialog"`, plus `e.repeat` ignored and the request-id dedupe (a held → let the SLOWEST day response win); `statusChipLabel` was spelling-sensitive while the kind was not (`NO_SHOW` tinted danger but printed the raw enum) → normalized like the kind; and Revenus' spec'd « Rendez-vous » column has no printable name in the payload (`appointmentId` only) → the row **links** to the appointment instead of faking a column | ✅ **B7** |
| 19 | Token generator (Flutter → `tokens.ts`) | ~~hand-mirrored, drifted **six times**~~ → **gated** | the six: `gold` dropped (→ the invisible chip, row 4) · `spacingSM`/`XXXL` dropped · tracking nearly dropped (§4's own table omitted it — mirror the CODE) · `warningLight`/`infoLight` mobile-only for five slices (**closed here** — with warningLight's negative pin and the new completeness gate: every `colors` key must carry a contrast assertion) · `borderFocus` missing while §5's snippet consumed it. Now: `tokens.mirror.test.ts` parses the Dart sources + the §9 doc tables per test run — per-family equality both directions, parser self-checks — hardened by the review from opener-counts to comment-stripped CANDIDATE checks (a `static final`, a type-inferred const, a stale shadowing comment, a drifted doc-table row and a new theme file were all proven to slip the first version; every attack is pinned in `tests/dart-tokens.review.test.ts`) — `WEB_ONLY` declarations explicit and consumed, `screens` value-pinned. Proof-red at base was REAL: the gate's first run failed on exactly `warningLight`/`infoLight` and nothing else. Healing = `npm run gen:tokens` (a printer, not a writer — tokens.ts keeps the drift histories as comments). Mutation-proven: a flipped mobile hex and a non-idiom declaration both went red before being trusted | ✅ **B3** |
| 20 | Role pickers announce selection | ~~visual-only~~ → **`aria-pressed`** | ChangeRoleDialog/InviteMemberDialog's role rows showed the chosen role by border colour alone — a screen reader heard four identical buttons. Two lines each | ✅ **B4** |
| 21 | ReviewForm stars: toggle semantics | ~~5 × `aria-pressed`~~ → **a real radio group** | worse than "loose": `aria-pressed` buttons are **invalid children** of `role="radiogroup"` (axe `aria-required-children`). Now `role="radio"` + `aria-checked` on the chosen value, one roving tab stop, arrows move-and-select **wrapping at the edges** (APG); the ≥48px targets and `rating >= n` fill are untouched. Pinned by the axe matrix's 13th route | ✅ **B5** |
| 22 | FilePick is keyboard-inaccessible | ~~3~~ → **0** | the count was wrong twice: **5** hidden file inputs exist, but 3 (Verification, Catalogue, ReviewForm) already had focusable proxy `<Button>`s — only **MediasClient's two** label-wrapped pickers were keyboard-dead. Both: `hidden` → `sr-only` (a real tab stop) + §5's ring projected onto the label via `focus-within:outline-*`. DepositProof's sixth input was always visible | ✅ **B5** |
| 23 | `gold` ≥ 3:1 on EVERY surface | ~~2.98:1 on `surfaceVariant`~~ → **0** | found the moment B3's review made `surfaceVariant` (#F5F5F5 — DARKER than `background`, the true worst case) an assertion surface. Mobile mirrored the same value and never measured it either — its own contrast test stopped at background/surface/card and its comment wrongly called `background` the worst case. Fixed mobile-first (`AppColors.gold` `#B8860B`→**`#B5830A`**, a proportional darkening — hue unchanged — clearing 3:1 on all four surfaces: bg 3.15 · surface 3.24 · card 3.38 · **surfaceVariant 3.10**); the mirror gate carried it into `tokens.ts`, and the web contrast test's gold `on`-scoping + "fix mobile-first" note are both gone. Spec: [mobile-gold-reading.md](mobile-gold-reading.md) | ✅ **mobile A-series** |
| 24 | **No `<footer>` landmark existed anywhere** (§4) | ~~0 of 1~~ → **0** | §4 has listed `<header> <nav> <main> <footer>` as the landmark set since it was written, and `grep -rn "<footer" web/` returned exactly one hit — a comment in `DataTable.tsx:17` about pagination. **Neither register recorded the rule as unmet**, which is why a store-submission slice found it rather than a design one. `components/SiteFooter.tsx` is a **server** component (unlike `SiteChrome`, which is `'use client'` only to hide itself on `/pro`) rendered from the root layout after `<div id="contenu">` — the only place a site-wide footer can go. **It renders on `/pro` too**: `ProShell` is `min-h-screen lg:flex`, not `h-screen overflow-hidden`, so it scrolls into view and breaks nothing — and a professional needs the CGU *more* than a consumer, being the party that contracts and uploads identity documents. Links are `min-h-12` + `underline`, so `link-in-text-block` never fires. Run against `axe.spec.ts` **before any legal page existed**, so a footer regression could not hide behind a page regression: 8 passed, 11 routes, zero exclusions | ✅ **L1** |
| 25 | No legal document in any surface (launch blocker) | ~~0 of 4~~ → **0** | Both stores take a privacy-policy URL as a submission field, and Google Play an account-deletion URL since 2023. `web/app` had `[slug]`, `api`, `connexion`, `mon-compte`, `pro`, `recherche` — and nothing legal. Four TSX pages behind `lib/legal.ts` (one `LEGAL_UPDATED_AT`, one `COMPANY` where the RCCM becomes a single edit) and `LegalPage.tsx`, which **carries every `className` in the feature** — the four page files contain zero. That is a defence, not tidiness: the theme is closed and `no-custom-classname` is an error, but **Tailwind emits nothing for an unknown utility rather than failing**, so a typo ships an unstyled legal page with `tsc`, lint and every test green. One file to police beats five. **`/suppression-compte` is a transcription of the backend**, not a summary — its supprimé/anonymisé/conservé sections carry the same table as `openapi.yaml`'s `/me` `delete:` | ✅ **L1** |
| 26 | `Faq.tsx`'s `<summary>` is under the 48px floor (§13.2) | **1** | `components/provider/Faq.tsx` renders `<summary className="… py-s …">` with no `min-h`, measuring ≈35px — a survivor of row 7h's *"0 remaining"*, which the adversarial review of B4 already had to correct once for a long tail it had missed. Found while deciding how to render `/suppression-compte`'s FAQ; that page renders its questions as `H2`/`P` from the same array that feeds the JSON-LD **rather than inherit the defect**. Not fixed here — it is a shipped component with its own callers, and a store-submission PR is the wrong place to change one. **B11 closes it**: `flex min-h-12 items-center` (a bare `min-h` on a `<summary>` does not centre its marker). It was found by reading, not by a gate — `tap-targets.spec.ts` asserts an **explicit named list** of controls, so it can only ever confirm what someone already thought of, and that is now stated in §14's row for it | ✅ **B11** |
| 27 | A collected Lighthouse URL asserted on nothing | ~~1~~ → **0** | `lighthouserc.json` matches assertions by `assertMatrix` URL pattern, and adding `/suppression-compte` to `collect.url` would have produced a scored page with **no matching pattern and therefore no assertion** — collected, reported, and unfalsifiable, the same shape as the APK budget §21 row 37 records. It has its own entry: SEO ≥ 0.9 and accessibility ≥ 0.95 as **errors**. Recorded because the trap is invisible: nothing warns that a URL matched no pattern. **B0.19 met the trap's other face** ([web-pro-account-deletion.md](web-pro-account-deletion.md) §9): that entry's pattern was `.*/suppression-compte`, unanchored at the start, so it also matched `…/pro/suppression-compte`, and the guard asked only for « > 0 » blocks per URL — the Pro page, with no block of its own, would have read as covered by the client page's budget (`/connexion`'s `.*/connexion` had the same shape). Every pattern is now anchored to its host and end, the Pro page has its own block (SEO 0.9 an error: it is indexed), and `cwv-budget.test.ts` requires **exactly one** block per collected URL, in both configs | ✅ **L1** · ✅ **B0.19** |
| 28 | Five tab strips can push the page sideways, and the overflow gate was standing on one of them (§9) | ~~2 surfaces~~ → **5 strips · 1 live** | found by A11's mobile census and first recorded in the MOBILE register (SYSTEM.md row 54), which is the wrong register for a web defect — so it was copied here, **and then this copy was never corrected**. It said *two* long after row 54 had been corrected to *five* by C8d's review, and it repeated row 54's stated reason, which B9 measured and found **false**. `type-overflow.spec.ts` did **not** run `PUBLIC_ROUTES` only: it already had a `loginPro` helper and two authed tests, and one of them stood on **`/pro/rendez-vous` — the page carrying the first strip — asserting a computed `line-height` and nothing else.** The gate was there and looked the other way; that is worse than the gap the row described, and it is why the correction matters more than the count. The five (`RendezVousClient.tsx:174` + `:308`, `CatalogueClient.tsx:106`, `MediasClient.tsx:65`, `AccountClient.tsx:269`) were **byte-identical**: one `grep` of the class string returned all five, which the reading-based census could not do. **Measured in a browser rather than computed:** only strip #2 is live, at **340px of 327** — 13px, not the ≈41 the source arithmetic predicted; the other four are latent. The divergence the row cited is also overstated — `RevenusClient.tsx` is a `ChipButton` pill row, not this control, so web never 'solved it with flex-wrap', it built a different widget. **B9 closes it**: one `<Tabs>` that wraps, the authed routes are matrix entries with `setup` steps (strip #2 lives behind a « Liste » click), and a third helper that sums the in-flow children of a `nowrap` flex row — because `overflowingText` walks text elements and a flex item's `min-width: auto` means each button spills its PARENT, never itself | ✅ **B9** |
| 29 | **The web has no text-scale contract at all, and its `px` scale makes a user's font preference inert** | **0 mentions · 0 gates** | found while measuring row 28 (B9). `WEB.md`, `WEB-SYSTEM.md` and `WEB-DESIGN-STANDARDS.md` contain **zero** occurrences of 200%, reflow, WCAG 1.4.10 or zoom, and no web test scales text or zooms — `type-overflow`, `tap-targets`, `focus`, `z-layers`, `pro-mobile-nav`, `discovery` all pin 375×812 at 1×, and axe has no reflow rule. Mobile's twin is §13.3, gated at **9 subjects × 3 widths × 2 scales**; the web's equivalent does not exist, which is the same 'a range defined and one point measured' finding row 61 records for mobile. **And there is a second half specific to web**: the whole type scale is `px` (`styles/tokens.ts:140-160`), so a browser font-size preference — Chrome's Appearance → Font size, the closest analogue to iOS Dynamic Type — **has no effect on this product whatsoever**. Only page zoom scales it, and zoom scales the viewport too, which is why WCAG specifies reflow as **320 CSS px** rather than as a font multiplier. Two candidate answers, and they are different slices: migrate the type + spacing scale to `rem` so the preference works, or keep `px` and gate reflow at 320. Deliberately NOT folded into B9 — an overflow fix and a new accessibility contract in one diff is unreviewable. — **CORRECTION (B10 scoping, measured).** *"No effect whatsoever"* is **false**, and the truth is worse than the claim. `tailwind.config.ts:139-145` extends `width`/`height`/`minWidth`/`minHeight`/`maxHeight`/`inset`/`translate` from `defaultTheme.spacing`, which is **`rem`**. So under a large browser font the **boxes grow and the type does not** — the product does not ignore the preference, it **distorts** under it. `min-h-12`, the §13.2 48px tap floor at **83 call sites**, is already `3rem`; nobody decided that, `defaultTheme.spacing` did, and §2's ⚠️ block discusses the *literals* at length without mentioning it. One **live defect** follows directly: `components/account/NotificationsClient.tsx:242` pins the notifications switch knob's travel at `left-[22px]` (px) inside a rem track, with a `ds-ignore` whose stated arithmetic — *"44 − 20 − 2 = 22"* — holds only at a 16px root; at 24px the knob under-travels by 11px and stops mid-track. Two further corrections to this row's framing: **adding 320 to the matrix is not a 1.4.10 gate** (the SC also requires **256 CSS px vertically**, and its *"without loss of information"* clause is unmet because `overflowingText:94-95` skips `overflow-x != visible` and `textOverflow: ellipsis`, so all **10** `truncate` sites read clean while clipping); and the `rem` half carries an unflagged regression — `bodyLarge` in rem at Chrome's *"Small"* root drops the typed field below 16px and **re-enables iOS Safari's focus zoom**, which B8 explicitly bought off. The mirror risk is confirmed: `tokens.mirror.test.ts:127,155` deep-equal raw strings and `scripts/dart-tokens.mjs:274,284` hardcodes `px`, so the healing path prints px and actively fights the migration | ✅ **B11, the reflow half** — the `rem` half is now row 31. One more correction B11 owes this row: the *"9 subjects × 3 widths × 2 scales"* it cites for mobile is stale — `layout_test.dart` carries **13–15 subjects** inside that loop |
| 30 | **The e2e suite is flaky at roughly 2-in-3, and `retries: 1` hides it** | ~~≈2 of 3 runs~~ → **5 red / 29 runs (17.2 %)** → **0** → ⚠️ **not 0** | **B10 measured it, and three of this row's claims were wrong.** (a) The *"~2 in 3"* is real but **local-only**: it needs the stub process to survive between whole suite runs, which `reuseExistingServer: !CI` enables and CI never has — three runs against one kept-alive stub degraded **3 → 14 → 16 failures**, monotonically, with errors that are unambiguously state (a previous run's commune, its média upload, its published salon). In the CI configuration the true figure is **5 red / 29 runs**. (b) The *"missing `await expect(...)`"* diagnosis is **false for both named suspects** — `booking.spec.ts:104` and `_auth.ts:63,75` already await. (c) `proProvider` is **deep-cloned** (`stub-api.mjs:406`), so that interference path does not exist. Only **two** tests were genuinely flaky run-to-run, with different causes: `booking.spec.ts:85` (3/29) is a **product bug** — `BookingFlow.tsx` guarded only `loadSlots` with the app's `slotsRequestId` pattern, while `settle` and `onVariant` also write `s` after a round trip, so a click on « Prestations » landing in that window was reverted and the variant chips unmounted; and `salons.spec.ts:70` (2/29) is a **cross-file write-write** on the stub's single `salonOffers` entry, which `salons.spec.ts` set to Réseau and `team.spec.ts` to Business — the create then 403s and `toHaveURL` polls a *stable* wrong URL fourteen times, which no wait could ever fix. The eight `pro.spec.ts` rows in the table all failed in **one** polluted run, not as eight flaky tests. **B10 closes it**: `BookingFlow` gains **two** generation counters, because a pipeline decides two things whose field sets are disjoint — `selectionReq` drops a verdict computed for a selection the user has since changed, while `navReq` lets navigation win the card and **merges** the server's verdict on the time onto wherever the user now is. **B10's own first attempt used one counter for both and the adversarial review caught it**: dropping the verdict together with the auto-advance kept a time the salon can no longer honour with « Confirmer » still enabled, and on the `onVariant` path the backend accepts it — `createBooking` sends no hair length, so the duration is re-derived from the service default and the chair is under-blocked. That is a *worse* defect than the collapsed card it replaced, and it was shipped before being caught, which is the argument for the review step rather than against it. Also: both offer writers co-located in one file (serial by construction) and that file's ordering declared with `mode: 'serial'` — at the stated cost that one failure now skips the rest; **neither server is ever reused** — the stub because it is stateful with no reset, the Next server because reusing it skips `npm run build` and silently tests the *previous* build (with the port-collision remedy recorded beside the flag, since `npm run dev` shares port 3000); the assertion timeout stated (it was inheriting 5 s while the config advertised 30 s); and **two** assertions that could not fail repaired — including `\(\d+\/3\)` on the go-live gate, where **`\d+` matches `0`** — plus a third whose recorded *reason* was wrong twice over and whose assertion was correct all along. `retries: 0`, measured over **17 full runs on the shipped tree — 16 green, 1 red**, plus the targeted experiment that reproduced the race before, clean on the corrected guard: **84 executions, 1 failure → 0**. **The one red is reported, not rounded away**: `axe.spec.ts:86`, a test this slice does not touch and which never failed in the 29-run baseline, on the single run whose wall-clock was 2.7× the median. Its error text was **not captured**, so the obvious timeout reading stays a hypothesis — recording it as a cause is precisely the habit this row exists to break — and it is left **named rather than retried**, which is row 30's own instruction. Also found and recorded rather than fixed: a **308 served from `.next/cache` loses its `Location` header** (3/3 under a hand-started `npm run start`, 0/29 under `npm run e2e`, which rebuilds) — its own row | ✅ **B10** — **⚠️ REOPENED by B12.** B10's closing figure did not hold: `Web — e2e` has gone red **three times since** (twice on B11, once on A14b), always the same test, always `axe.spec.ts`'s `page.waitForLoadState('networkidle')`. B10 fixed the flakes it measured and did not look for an unbounded *wait*: `networkidle` cannot settle while the Next process is resolving `cdn.stub`, an unreachable host its own `remotePatterns` allow-lists, and which no `page.route` on that host can intercept because the optimizer fetch happens **server-side**. See [web-b12-axe-anchors.md](web-b12-axe-anchors.md) — and note B12 records the diagnosis as **plausible, not proven**, because with `retries: 0` and no `trace` the red run left nothing but a stack. `trace: 'retain-on-failure'` is now on, so the next one is answerable | ✅ **B12** |
| 30h | *(historical, superseded by row 30)* | | measured in B9 while proving a suspected regression was not one. With `web/` restored to `main` and the suite run three times: **1 failed · 1 failed · 109 passed**, the two failures being *different* tests with different errors (`toHaveURL` on a login redirect; `toHaveAttribute` on a booking variant). B9's own branch flakes at the same rate on a third test. So this is **not** a regression and not new — it is the standing state of the suite, invisible because `playwright.config.ts:17` sets `retries: process.env.CI ? 1 : 0` and a second attempt usually passes. **A gate that reports on the weather is worse than a slow one**: it trains everyone to re-run rather than read, which is exactly how B8 found a route that had been scanning the 404 page for months. The suspects are timing assertions taken immediately after a click on a card that mounts async (`booking.spec.ts:105`) and a post-login `toHaveURL` — both look like missing `await expect(...)` waits rather than product bugs, but that is inferred and the slice that fixes it should measure per-test failure rates first | ✅ **superseded by row 30** — kept verbatim because three of its claims were wrong and the record of *how* they were wrong is the useful part |
| 31 | **The type and spacing scales are `px`, so a browser font preference still cannot move the words** | **45 type values · 9 spacing values** | row 29's other half, split out by B11 because the reflow contract and a unit migration are different slices with different risks. Today the split is **stated** (§2's second ⚠️, §9) and its victims are fixed, but the incoherence remains: the sizing keys are rem and the words are px, so Chrome's Appearance → Font size grows every box and no text. **The measured obstacle, and it is not the sweep.** Changing `styles/tokens.ts` is a ~60-line diff — the 1,553 call sites reference token *names* and do not move. The cost is that `tests/tokens.mirror.test.ts:127,155` **deep-equals raw strings** and `scripts/dart-tokens.mjs:274,284` hardcodes `px`, so the mirror goes red on all 15 type keys and all 8 spacing keys at once, and the failure message says *"run `npm run gen:tokens`"* — which regenerates **px**. The healing path actively fights the migration, so the generator has to learn that a Flutter logical pixel is `1/16 rem`, which is a doctrinal claim about the mirror and not a refactor. **Two consequences neither candidate answer mentioned.** `letterSpacing` in rem is a **real divergence**: Flutter's tracking is absolute and does not scale with `textScaler`, so `0.5px → 0.03125rem` changes behaviour rather than units. And `bodyLarge` in rem at Chrome's *"Small"* root (12px) drops the typed field below 16px, **re-enabling iOS Safari's focus zoom** — which B8 explicitly bought off (`globals.css:59-64`, `textfield.test.tsx:60`). Icons are the third open question: `iconM` is a port of `AppTheme.iconM`, and Flutter's `Icon(size:)` does **not** scale with text — so rem icons would be a fifth mirror divergence, while px icons desynchronise from the text they sit beside | *new — its own slice, and it needs the mirror decision first* |
| 32 | **`JournalGrid`'s geometry is px arithmetic around rem text** | **7 inline heights · 2 constants · 1 text-gating literal** | found by B11 while fixing the four `top: 32` offsets (those are done — they now carry the header's own `2rem`). What remains is structural: `lib/pro/journal.ts` sets `PX_PER_MIN = 1` and `MIN_BLOCK_PX = 24`, so a 15-minute appointment is a **24px** box holding two lines of `text-labelSmall`; `JournalGrid.tsx:332` is the **only** `overflow-hidden` in the product that clips text, with its height from `style={{ height: box.height }}`; and `:343` reads **`box.height > 34`** to decide whether the price renders at all. That last one is SYSTEM.md §13.3's named A12 defect reproduced on the web — *"a constant that gates a text-dependent branch has to move with the text"* — and the mobile precedent is exact: `ProviderCard`'s `maxH < 260` against `142 + 68 × scale`, which crossed at ≈1.74×. Here the constant is px and the text is rem, so the crossing is a **root font size**, not a text scale. Declared a 1.4.10 2D exception by B11 (the horizontal axis IS the artist dimension), and that is orthogonal: the exception buys it the right to scroll horizontally, not the right to hide a price. Rebuilding the journal's vertical geometry is its own slice | *new — deferred deliberately; it would have swallowed B11* |
| 33 | **The axe gate had no content anchor on any of its 19 routes** | **19 routes · the whole of §4–§8** | found by B12 while fixing row 30, and it is the more serious of the two. `axe.spec.ts` waited on `networkidle` and scanned whatever DOM had arrived — so a 404, or an `ErrorState`, would have been scanned, found clean, and **passed**. Not hypothetical: **B8 caught exactly this in the overflow gate**, where a slug rename had left a route measuring the 404 page for months (the 404 page does not overflow either). Worse, `ErrorState.tsx:32` renders the page's own `<h1>`, so a heading anchor alone is still not enough — its `role="alert"` is the only discriminator. — **B12 closes it**: every route now waits on an anchor lifted from a spec that already proves it green (plus `lib/legal.ts`'s `h1`), a **second stage** where the page paints its heading before its content (`networkidle` was implicitly waiting for both, so an anchor-only wait would have *regressed* coverage), and a `role="alert"`-empty check with the `.filter(Boolean)` B11 measured as load-bearing. Two anchors were guessed wrong and corrected from the failure's own accessibility-tree dump rather than from a second guess | ✅ **B12** |
| 34 | **`MonthCalendar` drew out-of-month days dimmed AND clickable** | **12 live cells per month** | recorded in `myweli_month_grid.dart`'s source and **in no document at all**, which is why it survived: mobile's grid omits those days and web did not, so clicking one selected a day the header does not name. `textTertiary` is also already spent on *disabled*, so dimmed-but-active and disabled rendered the same grey. **A14c changes web to match mobile, not the other way round** — the cell stays as reserved space so the grid does not reflow. The first version of the gate was **vacuous and green against the defect**: it asserted no rendered day was `> 30`, and June's trailing cells are 1–5 *July*, which read « 1 »…« 5 ». Counting identities (30 buttons, not 42) is what made it fail | ✅ **A14c** |
| 35 | Wire formats are the contract's, not the widget's | ~~2 directions broken~~ → **0** | **A salon that onboarded on the web could never set its opening hours, so it could never go live.** `openapi.yaml:4033-4036` types `TimeSlot.startTime` as `format: date-time` ("only the time-of-day is significant — placeholder date") and the server normalises every value to `2024-01-01T09:00:00.000Z`. The mobile app complies; the web did not, in **both** directions. WRITE: `toApi` sent `d.start` verbatim, and `d.start` falls back to `'09:00'` whenever the salon has no stored slots — the server validates with `DateTime.tryParse`, which answers null to `'09:00'` → 400 `invalid_input`. That fallback fires exactly during onboarding, and `availability` is one of the six publish-gate keys. READ: `toEditable` fed the server's ISO straight into an `<input type="time">`, which accepts only `HH:mm`, so the field rendered blank for any salon that DID have hours. Both now go through one seam (`timeOfDay`/`wireTime`), parsed with a regex rather than a `Date` — `new Date('2024-01-01T09:00:00.000Z').getHours()` is 4 in New York, which would move a salon's opening hour with the browser's timezone. **Why 559 green tests said nothing: every fixture in `pro-availability.test.ts` used the bare `'09:00'` form, so the suite asserted the round-trip of a format the server never sends or accepts.** And the API-level funnel smoke (Q1) **could not have caught it either** — it speaks the wire format correctly, so it stays green while a client mis-speaks it. That is the standing limit of an API-level gate, and the reason this row exists rather than a note in the spec | ✅ **Q1** (found while building the funnel e2e; fixed red-first) |
| 36 | **The Google button said « Se connecter » while every other surface said « Continuer »** | **3 `renderButton` call sites** | the web half of [SYSTEM.md §21 row 87](SYSTEM.md#21). Google's button is painted by Google's script from an options object, and the three call sites had drifted apart with nothing to hold them together: two omitted `text`, so GIS fell back to `signin_with` and web read **« Se connecter avec Google » beside « Continuer avec Apple »** while both mobile apps said « Continuer avec »; a third omitted `locale: 'fr'`. Nothing failed and no test could fail — the button is a cross-origin iframe, so its label is not in our DOM and is unassertable from here. Only reading the three files together shows it, and they sit in three directories. Beside it, Apple was our `Button` at full container width against Google's fixed 320 × 40 — not a styling gap but a **structural** one, since Google's button cannot be restyled at all (its presets are the whole API, and it is the only source of the ID token the backend verifies) | ✅ **Closed.** `gisOptions(text)` in `components/auth/socialButton.ts` is one settled object; `social-buttons.test.ts` pins it and asserts **`text` is the only key permitted to vary**, which is the property that actually failed, tested at the only layer that can see it. `AppleSignInButton` matches the GIS silhouette in **px** — rem would drift from Google's absolutely-sized iframe the moment the root font size moves, which is row 31's problem arriving from the other direction. The 40px preset collides with `Button`'s pinned **48px** tap-target floor; resolved by **growing the target, not the glyph** — a 48px `<button>` wrapping a 40 × 320 painted `<span>` — so the floor and `button.test.tsx` both stand unweakened rather than being given an exception 🟢 |
| 37 | **A fixture dated « today » made the overflow gate a verdict on the calendar** | ~~1~~ → **0** | the stub's last visit is today, and `type-overflow.spec.ts` measured the Pro client card with it: green through October, **red from 1 November on every pull request**, because « novembre » does not fit a half-width tile at 320. A real spill, found only because the month changed, and it would have gone green again in January. Fixed the way the app already had it: the short date (`formatDateCompactFr`) and one tile per row at the narrowest widths. **The longest values are now pinned whatever the date**: September and seven figures, plus the tiles' shape, since the text checks depend on the font. **Still blind:** other pages' dates from the same fixture, and any date a subject shows that is not the worst month | ✅ **2026-11-02** |
| 38 | **Doubled text widens pages that pass at 320 with normal text** | ~~8 pages~~ → ~~7~~ → ~~6~~ → **4** in the Android mode · **0** with the browser font at 200 % | found 2026-11-06 on the salon page ([web-salon-price-reflow.md](web-salon-price-reflow.md)): a `whitespace-nowrap` price, « 15 000 – 25 000 FCFA » at 32px, made it **441px** wide on a 320 phone. Under Android-style text scaling (`text-size-adjust: 200%` on a touch phone) the browser grows the **layout viewport** to hold the overflow, so the « Réserver » bar and the favourites toast landed off screen while `horizontalOverflow`, measuring against that grown viewport, read clean (§9). The salon page is fixed and gated in both modes, and so is the booking funnel (344: its step headers and recap rows, [web-funnel-doubled-text.md](web-funnel-doubled-text.md)). **Left, at 320, Android mode only:** `/` and `/recherche` 352 (the card's « Note ★ 4,8 » is `whitespace-nowrap`, and #737 rewrites that card), the 404 336 (« introuvable », one word wider than its heading), and three store-linked pages. **The 404 is frozen with them**: `app/not-found.tsx` is every route's not-found boundary and its markup ships in all five store-linked pages' HTML, so its fix (hyphenation, specified in web-funnel-doubled-text.md §5) waits for Apple's decision too. The three store-linked pages, frozen while Apple reviews the Pro app: `/support` 352, `/politique-confidentialite` 375, `/mentions-legales` 343 (« support@myweli.com »). **`/support` and `/mentions-legales` fixed 2026-11-27** (row 39, [web-email-seams.md](web-email-seams.md)): both were the support address, which now breaks before its « @ ». Asked about those two, the owner answered « Unfrozen, include them »; whether the rest of the freeze is lifted (`/politique-confidentialite`, the 404, the install banner) was not asked. `/politique-confidentialite` stays open. **Latent, found 2026-11-06 by #741's review:** once a store link is set (no e2e build sets one, so the banner never renders there), the install banner's « Télécharger ✕ » row does not wrap, and every page is laid out up to 418 px wide at 320, 360 and 390, the five store-linked pages included; `AppInstallBanner` is in their graph (through `SiteChrome`), so its fix waits for Apple's decision. The salon page's fixed bar keeps to the screen meanwhile (`w-screen max-w-full`, [web-swiss-salon.md](web-swiss-salon.md) §3.3), and so does the booking funnel's, in width, fixed since decision 105 ([web-funnel-bar-fit.md](web-funnel-bar-fit.md) §6.3, §6.4; on its own branch, not merged). **Also found, 2026-12-03** ([client-phone-for-salon.md](client-phone-for-salon.md) §16): `/pro/clients/[id]` is 375px wide at 320 and 376 at 360 in the Android mode, for its stat tiles (it was 383, for its number, until the row could break it); never measured there before. Measured in Chromium's mobile emulation; real phones are not verified | ✅ the salon page · ✅ the booking funnel · ✅ `/support` and `/mentions-legales` (row 39) · the rest open; `/pro/clients/[id]` open (the 404, `/politique-confidentialite` and the install banner wait for Apple's decision; `/` and `/recherche` for #737) |
| 39 | **An e-mail address spilled off the sign-ins' code step** | **2 code steps** → **0** · **12 other places** → **0** | found 2026-11-27 while bringing the app's #895 to the web ([web-code-sent-to.md](web-code-sent-to.md)): « Entrez le code reçu par e-mail à {adresse}. » ran inline, and a browser does not cut inside a word, so at Android's 200 % on a 320 phone the address pushed the layout viewport to **408×725** (`aminata.kone@exemple.ci`) and **483×858** (`awa.kone.nouvelle@exemple.ci`), on `/connexion` (the booking funnel's inline sign-in too) and `/pro/connexion`. Row 38 never counted it: its pages were measured as they open, before an address is typed. Fixed by `CodeSentTo` (§9's rule), red first: 16 unit tests and 12 e2e cases. **The other places, 2026-11-27** ([web-email-seams.md](web-email-seams.md)): #898 named four, a sweep found twelve — the roster, the Pro sidebar and Profil cut the address anywhere (`break-all`, at 1024 even with normal text: « aminata.kone@exem » / « ple.ci »); « Changer le rôle » and « Révoquer l'accès » drew it off the screen at 200 % (to 437 px; a fixed dialog does not grow the page, so no gate saw it); the team's three toasts ran off both edges; « Alertes par e-mail » grew the page to 450 px, `/mon-compte/donnees` to 520, `/mentions-legales` to 343 and `/support` to 352 (row 38's two); and today's legal `Email` broke after the « @ » with a link named « support@ myweli.com » in Chromium's tree. Fixed by `BreakableEmail`, `EmailLink` and `EmailSeams` (§9), red first: 28 unit tests and 32 of 45 e2e cases; 40 mutations red (28 unit, 12 e2e), after the gate was taught to measure against the column, and that gate then found `/mon-compte`'s identity column without `min-w-0` (fixed). Chromium's mobile emulation; real phones not verified | ✅ the two code steps · ✅ the twelve others |
| 40 | **Doubled text ran fixed boxes off the screen — the dialogs and the toast — and widened `/mon-compte`** | **11 dialog states + 1 more found by the gate** → **0** · **the toast** → **0** · **`/mon-compte`** → **0** | found 2026-11-27 by #902's measurements ([web-email-seams.md](web-email-seams.md) §7) and measured in full before building ([web-dialogs-toast-doubled-text.md](web-dialogs-toast-doubled-text.md) §2), at 320×568. **A fixed box does not grow the page, so no page gate saw it.** The shared `Modal` centred its panel and nothing scrolled: « Changer le rôle » 988–1,194 px tall on a 568 px phone in the Android mode, its title above the screen and « Annuler » unpressable; « Inviter un membre » with « Collaborateur » **716 px tall at normal text**, « Envoyer l’invitation » unreachable; « Ajouter un client » too tall with the 32 px root. The field-and-button rows ran « Créer une fiche » to x 330 and « Créer » to 343 **at normal text**; five footers ran « Annuler » off the left at 200 % (to x −67). The toast's pill, as wide as its longest word, ran x −40 to 360 with a one-word salon name. `/mon-compte` grew to **466×828** (« Exporter mes données », `shrink-0`), then to 324 (« Confidentialité », one word wider than its column). **The new gate found one more**: « Nouveau rendez-vous »'s date and time, two `flex-1` fields, ran the time to x 340 at normal text. Fixed (§8, §9): the panel scrolls inside itself, every dialog row of buttons and every field-and-button row wraps (fields `min-w-0 flex-auto`), the toast is capped at the screen less its gutters with its words in a breakable item (its half-screen width kept, the owner's word), the account row wraps and its heading hyphenates. Red first: 24 of 33 unit tests and 11 of 21 e2e cases. **Declared loss** (§9): a native select or date field draws one line, so at 200 % on a 320 phone « Choisir une fiche… » and « Nouveau rendez-vous »'s date are cut in the closed control. **Not covered:** the toast's half width (decision 3 of the spec, kept). The two inline rows it named on `/pro/avis` and the salon page (`flex justify-end gap-s`, not dialogs) are the « Signaler » forms, measured and fixed since: row 41 (#910). Chromium's mobile emulation; real phones not verified | ✅ the dialogs · ✅ the toast · ✅ `/mon-compte` |
| 41 | **The « Signaler » forms ran off their cards and the screen at doubled text** | **2 forms** → **0** · **`/pro/avis` at a 32 px root** → **0** | found 2026-11-27, #906's follow-up, measured at 320×568 before building ([web-report-rows-doubled-text.md](web-report-rows-doubled-text.md)): a review's « Signaler » opens a form whose « Annuler » · « Signaler » row did not wrap. On the salon page the open form, beside the date in a row that did not wrap either, grew the layout viewport to **428×760** in the Android mode, and at normal text ran 12 px into its card's padding with the date squeezed to three lines in 28.5 px. On `/pro/avis` the row is `justify-end`, so the buttons ran out at its **start**: « Annuler » 34 px outside its panel **at normal text**, from **x −37** in the Android mode, where no page can be scrolled to, so the viewport kept its size and no page check saw it (§9 rule 1). **Found by measuring:** `/pro/avis` was **489 px** wide at a 32 px root before anything opened, from the distribution list's `min-w-56` (448 px at that root; §9's unit contract). Fixed: both rows wrap, the salon page's date row wraps and its form keeps to the right (`ml-auto`), the list is `w-56 grow`. Red first: 5 of 5 unit tests, 6 of 6 e2e cases; mutations 8 unit and 7 e2e, all red once the block also held the form's right edge. **Found by the new block, declared:** the Pro sidebar's salon switcher (`clip-ok`) cuts « Beauté Divine » at Android's 200 %, 156 of 174 px. Chromium's mobile emulation; real phones not verified | ✅ the two forms · ✅ `/pro/avis` at a 32 px root |

**Bold** slices are committed (the a11y tranche). *Italic* are specified and
scheduled for re-evaluation after it.

---

*Supersedes `WEB-DESIGN-STANDARDS.md`. Shared rules: [SYSTEM.md](SYSTEM.md).
Enforced by the `myweli-web-guardrails` skill.*

---

## 16. The public pages' look

**Decided 2026-11-02, applied page by page from B11.1.** The full reasoning, the page-by-page plan and the pattern's rules are in [web-swiss-direction.md](web-swiss-direction.md); this is what a new public page has to follow. Task surfaces (`/connexion`, `/mon-compte/*`, booking, legal, `/pro/*`) take only the font, header and footer. **One exception (2026-11-05):** the favourites on `/mon-compte` use the new salon card, in the columns and container they had, and the account's states stay as they are ([web-swiss-cards.md](web-swiss-cards.md), decision 3).

- **One container, one left edge:** `mx-auto max-w-screen-2xl px-m lg:px-l`, as `SITE_CONTAINER` in `lib/siteGrid.ts`, so it cannot drift. The logo, the `<h1>` and the first section start at the same x, at every width, held by `tests/e2e/site-look.spec.ts`. `/recherche` runs full width with `SITE_EDGE`.
- **A section** is `SiteSection`: the rule above it and the hanging heading come with it.
- **Twelve columns from `lg`,** one below. Reading text stays capped at `max-w-content` (SYSTEM §10). From `lg`, a section's `<h2>` hangs in columns 1–3 and its content takes 4–12.
- **Flush left**, empty states included: `EmptyState align="start"`, on public pages only. Its default stays centred, for the Espace pro and the account.
- **Rules instead of boxes.** A structural rule is 1px `border-primary`, a row rule 1px `border-divider`. The black rule is a **new, sanctioned use of `primary`**: on public pages as structure, and on every page as the line around a field or button. `Card` stays for real containers.
- **Anything you type in or press is square, with a thin black line** (`rounded-control`, `border-primary`; [web-swiss-fields.md](web-swiss-fields.md), B11.6). It holds on every page, the Espace pro included. Filter chips keep their pill, Google and Apple keep their own shape, and what only holds content is unchanged. **Corrected 2026-11-02:** this line first said rounded corners stay on controls, so that the site and the app feel related. The owner chose otherwise from pictures.
- **The search is one ruled bar** (`HomeSearch`): the form draws the box and the lines between.
- **Colour comes from photos.** Same-ratio crops, one ratio per use: `aspect-card` (4:3) on the salon card and `aspect-cover` (3:2) on the salon page's cover (**added 2026-11-06** with B11.4's cover, [web-swiss-salon.md](web-swiss-salon.md), not merged). No filters, no scrims, and **no AI-generated faces or results**.
- **A salon card is `ProviderCard`** ([web-swiss-cards.md](web-swiss-cards.md)): the salon's own photo at `aspect-card` (4:3), square and uncovered, with flush-left text and one thin rule at the foot of the media. `tile`, `row`, or `rowOnPhone`, which switches at `sm`, with `CARD_SIZES` for `sizes`. **`object-subject` (`50% 20%`) says where a salon's photo is cut in a fixed frame: a little above the centre, on the card and on the salon page's cover, and on nothing else, not a logo, a gallery or a before and after** (the owner chose it from pictures, web-swiss-cards.md §2.4). Lazy, except the first photo of a landing level or `/recherche`, which takes `imagePriority` from `firstPhotoIndex`, the card's own rule of what a photo is. With no photo, the logo in the bottom-left corner, otherwise the salon's letter; `content-initial` carries that letter on a photo that failed. The card's three tokens are in `tailwind.config.ts`, and the cover's `aspect-cover` joins them there (B11.4's cover, [web-swiss-salon.md](web-swiss-salon.md), not merged), never in `styles/tokens.ts`, because `Icon` imports that file and `Icon` is in the five store-linked pages' graph. Names wrap, never truncate. A list draws the rules between its rows, so a card never doubles one.
- **The salon page** (`ProviderView`; [web-swiss-salon.md](web-swiss-salon.md) §1; **added 2026-11-06 for B11.4's cover, not merged**). From `lg`: the site's container without its phone padding, the cover in columns 1–8 at `aspect-cover`, cut at `object-subject`, and columns 9–12 for the name block and then `BookingPanel`. **Only the panel sticks,** at `top-l`. Below `lg`: one column in the app's order, the cover full width at 3:2, and the booking bar, the last thing in `main`, **fixed at the screen's foot with a measured room under the footer** (§9's written exception; BACKLOG 103; [web-swiss-salon.md](web-swiss-salon.md) §3, specified and built 2026-11-06, not merged): `BarClearance` writes `<html>`'s inline `padding-bottom` (the bar's height) and `scroll-padding-bottom` (the bar's height plus `s`) while the page is mounted, so the footer's last link stays clear and whatever the keyboard focuses, in the page or in the footer, stops 8 px above the bar at every text size, wherever it fits above it. It is page-scoped because it is an inline style the page writes and takes off, never a rule the five store-linked pages' stylesheet carries; its new rules there are Tailwind's `print:hidden` and `w-screen` (the bar is `w-screen max-w-full`, so it keeps to the screen when Android's large text widens the layout, §15 row 38), which they never match. It replaces #741's first answer: the bar `sticky bottom-0` (it stopped above the footer, as « Carte » does, and left the screen at the page's very end), and `max-lg:[&_*]:scroll-mb-fab` on the two columns, an arbitrary *variant* with a token value, the first in the code (web-swiss-salon.md §1.4). So the page has no arbitrary value or variant left. The heart's toast rises above the bar in rem, `Toast`'s `aboveBookingBar` (`bottom-20`), because the bar's height is rem (`min-h-12`); « Carte »'s home, `aboveFloatingControl`, stays px, and from either home the message is moved clear of the bar or « Carte » by measurement (§7; BACKLOG 100; specified 2026-11-06 in [web-swiss-salon.md](web-swiss-salon.md) §2, not merged). **Its exceptions, on the record:** the cover takes the left edge and the `<h1>` starts in column 9 by design, so on this page the logo and the `<h1>` do not share an x (the first rule of this section; direction §6.2). Until B11.4's sections take `SiteSection`, two more: the sections stay one 8-column block, because hanging headings (the `<h2>` in columns 1–3, the content in 4–12) cannot sit beside a rail in 9–12; and their text starts at x 40 where the cover starts at 24 at 1280, because each section keeps its own `px-m`.
- **The pattern** (rows of plaits, black on white; `components/brand/Weave.tsx`): at most one visible per page, drawn on Home, `/professionnels` and 404 only, never behind text, `aria-hidden`, no animation, and it never replaces a salon's photo. **It keeps one scale:** it stops growing with the screen, because drawn large it stops being texture. Copy never calls it traditional or authentic. White on black is kept for a dark version. **« Drawn » and « visible » are the rule, not what the HTML holds:** Home and `/professionnels` carry both forms in their DOM, and the 404's band travels in every page's RSC payload ([web-swiss-direction.md](web-swiss-direction.md) §4.6).

