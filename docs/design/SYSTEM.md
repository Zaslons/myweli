# Myweli — the design system (apps)

The canonical design system for the three Flutter surfaces (consumer · pro ·
admin). It defines **every token, component, state and rule** a screen is allowed
to use, and it lists — honestly, in §14 — everywhere the current code still
breaks them.

**This document supersedes `DESIGN-STANDARDS.md`.** The web surface has its own
companion, [WEB-SYSTEM.md](WEB-SYSTEM.md), which shares these tokens and rules
and only documents what differs in a browser.

> **Standing rule** (enforced by the `myweli-dev-guardrails` skill): before any
> UI work — read this doc and the part's `docs/design/<part>.md` spec, design *to*
> the system, then build. After building, run the enforcement in §13. A screen may
> never invent a color, size, duration or pattern that isn't here. If you need one
> that doesn't exist, **add it to the system first** — that's a change to this
> doc, not a literal in a widget.

**Contents** — [1 Identity](#1-identity) · [2 How to read a token table](#2-how-to-read-a-token-table)
· [3 Color](#3-color) · [4 Type](#4-type) · [5 Spacing](#5-spacing) · [6 Radius](#6-radius)
· [7 Icon size](#7-icon-size) · [8 Elevation](#8-elevation) · [9 Motion](#9-motion)
· [10 Layout](#10-layout-breakpoints-content-width-z-index) · [11 Components](#11-components)
· [12 The four states](#12-the-four-states) · [13 Accessibility](#13-accessibility)
· [14 Forms & validation](#14-forms--validation) · [15 Feedback & destructive actions](#15-feedback--destructive-actions)
· [16 Iconography](#16-iconography) · [17 Content & microcopy](#17-content--microcopy)
· [18 Market data & salon time](#18-market-data--salon-time) · [19 Sanctioned exceptions](#19-sanctioned-exceptions)
· [20 Enforcement](#20-enforcement) · [21 The known-violations register](#21-the-known-violations-register)
· [22 Deferred](#22-deferred)

---

## 1. Identity

**Minimalist monochrome.** Black, white and gray carry the interface; **color is
reserved for status and the single primary action**, never decoration. Generous
spacing, rounded corners, semibold headlines. The admin console wears the same
identity adapted to a data-dense desktop tool
([admin-console-ui.md](admin-console-ui.md)).

### The two blacks — brand vs ink

This is the one identity rule that is easy to get wrong, because both colors were
`#000000` until this document existed.

| Role | Token | Value | What it is |
|---|---|---|---|
| **Brand** | `AppColors.primary` | `#000000` | The thing you look **at**. Button fills, selection strokes, the logo, the active indicator, the focus ring. Pure black is the identity — white on it is 21:1, and its absoluteness is what makes the monochrome read as *deliberate* rather than *unstyled*. |
| **Ink** | `AppColors.textPrimary` | `#1A1A1A` | The thing you read **through**. Every glyph of body and heading text. |

Long runs of pure-black glyphs on a near-white field halate — the eye fights the
maximum-contrast edge and the page feels harsh. `#1A1A1A` is still **16.24:1** on
our background (AAA, nearly three times the 4.5:1 floor), so nothing is lost but
the glare. A black *fill* has no such problem: it is one large edge, not
thousands.

**So:** text is never `primary`; a fill is never `textPrimary`. The logo, the
Lottie brand loader and the Android adaptive icon are brand assets and stay pure
black — do not "fix" them.

---

## 2. How to read a token table

Every color token carries the contrast ratio it achieves against our three
backgrounds and, critically, **what it is allowed to be used for**. WCAG 2.1 AA
sets three different floors, and a token that is legal as an icon can be illegal
as a label:

| Floor | Applies to | Rule |
|---|---|---|
| **4.5:1** | Normal text (< 18.66px regular / < 24px bold) | WCAG 1.4.3 |
| **3:1** | Large text (≥ 18.66px bold / ≥ 24px), **icons, borders of controls, focus rings, chart strokes** | WCAG 1.4.3 + **1.4.11 non-text contrast** |
| *(none)* | Disabled controls, pure decoration, logos | Exempt by 1.4.3 — but see the disabled rule in §13 |

Our surfaces, worst → best: **`surfaceVariant #F5F5F5`** (input fills,
skeletons — the darkest, so the TRUE worst case), `background #F6F7F9` (the
scaffold), `surface #FAFAFA`, `secondary #FFFFFF` (cards). **A token must clear
its floor on `surfaceVariant`** to be used anywhere. (The contrast gate long
measured only the middle three and called `background` the worst case; gold
slipped through at 2.98:1 on `surfaceVariant` — §21 row 3b. All four are
measured now.)

---

## 3. Color

Source: `mobile/lib/core/theme/colors.dart`. Tints via `.withValues(alpha: …)`,
never a new hex.

### 3.1 Brand & surface

| Token | Value | On bg | Use for | Never |
|---|---|---|---|---|
| `primary` | `#000000` | 19.59 | Primary button fill, selected states, active indicators, focus ring, logo | Body text |
| `primaryHover` | `#333333` | 11.79 | The hover/pressed step off `primary` (12.63:1 under white) | Anything static |
| `secondary` | `#FFFFFF` | — | Card surface, text **on** `primary` (21:1) | A page background |
| `secondaryVariant` | `#F5F5F5` | — | Pressed/hover tint on white | |
| `background` | `#F6F7F9` | — | The scaffold background | A card |
| `surface` | `#FAFAFA` | — | Raised neutral surface | |
| `surfaceVariant` | `#F5F5F5` | — | Input fills, skeleton base | |

Cards are `secondary` on `background` — a deliberate, low-contrast lift that
carries the whole layout without borders or shadows. Don't add a border to a card
"to make it pop"; that's what the surface step is for.
**A page that holds cards is therefore `background`, never `surface`:** white on
`#FAFAFA` is half the step, and six pages had leaned on shadows and borders to
hide it until B9.8 F2 removed both (`cards_pin_test.dart` holds it).

### 3.2 Text

| Token | Value | On bg | Floor | Use for |
|---|---|---|---|---|
| `textPrimary` | `#1A1A1A` | **16.24** | 4.5 ✅ | Ink. Headings, body, labels, anything a user reads. |
| `textSecondary` | `#4A4A4A` | **8.27** | 4.5 ✅ | Supporting text, field labels, subtitles. |
| `textTertiary` | `#6E6E6E` | **4.76** | 4.5 ✅ | The *lightest text that is still text*: hints, captions, timestamps, unselected nav labels, metadata. |
| `textDisabled` | `#9E9E9E` | 2.50 | exempt | Disabled control labels **only**. |

**`textTertiary` is the floor, not a decorative gray.** Its previous value
(`#8A8A8A`, 3.22:1) failed AA on 202 sites, including every input hint and the
bottom-nav label at 11px. If a piece of text feels like it wants to be lighter
than `textTertiary`, the answer is a smaller size or less prominence — **not a
lighter gray**. There is no legal text color below it.

`textDisabled` is exempt from the contrast rule because WCAG exempts inactive
controls — but exempt is not the same as invisible. It must remain legible enough
that a user can tell *what* is disabled; that's why it is `#9E9E9E` and not the
old `#C0C0C0` (1.70:1, effectively blank).

### 3.3 Borders — three roles, three weights

Borders were one token doing three jobs, so it was tuned for the softest one and
failed the strictest. Material 3 splits `outline` / `outlineVariant` for exactly
this reason; so do we.

| Token | Value | On bg | Floor | Use for |
|---|---|---|---|---|
| `divider` | `#E0E0E0` | 1.23 | exempt | **Decorative rules only** — the hairline between list rows. Carries no meaning; a screen reader ignores it; removing it loses nothing but rhythm. |
| `border` | `#D0D0D0` | 1.44 | exempt | **Container hairlines** — the edge of a card or section that isn't interactive. |
| **`borderStrong`** | `#8A8A8A` | **3.22** | 3.0 ✅ | **Mandatory on the boundary of any interactive control**: text inputs, unselected checkboxes/radios/switches, outlined chips, dropdowns. |
| `borderFocus` | `#000000` | 19.59 | 3.0 ✅ | The focus ring — **2px, with a 2px offset** so it never merges with the control's own edge. |

The rule in one line: **if the boundary is the only thing telling you a control is
there, it must be `borderStrong`.** A text input whose outline is `border` (1.44:1)
is a control the user cannot see — that was WCAG 1.4.11 failing on every form in
the app.

We deliberately did **not** darken all borders to 3:1. A card hairline is not a
control; darkening it would box the product in and lose the airy monochrome for no
accessibility gain.

**Where the line actually falls** (settled in A1, after walking all 34 bordered
interactive things): `borderStrong` goes on **form controls and selection states** —
inputs, OTP boxes, dropdowns, the custom checkbox, unselected chips and filter pills,
time-slot cells, radio-style option cards, picker rows, upload dropzones, outlined
buttons. A tappable **card** keeps the soft `border`: a stat card or an action tile is
identified by its icon and its label, not by its hairline, and 1.4.11 only demands 3:1
on the visual information *required to identify* a control.

**Disabled controls recede.** `inputDecorationTheme.disabledBorder` is the soft
`border` — deliberately *below* the enabled state. (It used to be unset, which meant a
disabled field fell through to an untokened Material default.)

### 3.4 Semantic

Status colors come from here — never `Colors.green`/`Colors.red`.

| Token | Value | On bg | As text | As icon/fill | White on it |
|---|---|---|---|---|---|
| `success` | `#2D5016` | 8.63 | ✅ | ✅ | 9.25 ✅ |
| `successLight` | `#4A7C2A` | 4.66 | ✅ | ✅ | — |
| `error` | `#8B0000` | 9.34 | ✅ | ✅ | 10.01 ✅ |
| `errorLight` | `#DC143C` | 4.66 | ✅ | ✅ | — |
| `warning` | `#6B5B00` | 6.28 | ✅ | ✅ | — |
| `warningLight` | `#FFB800` | 1.62 | ❌ | ❌ | — |
| `info` | `#1A1A2E` | 15.91 | ✅ | ✅ | ✅ |
| `infoLight` | `#2D3561` | — | ✅ | ✅ | — |
| `locationAccuracy` | `info` at 15 % (`0x261A1A2E`; the web's mirror `#1A1A2E26`) | — | ❌ | fill only | — |

⚠️ **`warningLight` (`#FFB800`) is not a foreground color** at 1.62:1. It is a
*background tint* for warning chips (with `textPrimary` on it — 10.04:1 ✅). Using
it as a text or icon color is a contrast failure; use `warning` (`#6B5B00`).

**`locationAccuracy` is not a foreground either.** It is the fill of the map's
accuracy circle under « Votre position »: how approximate the phone's position
is ([consumer-location.md](consumer-location.md) §2.1, A6). The dot carries the
meaning and its screen-reader label; the circle is decoration, outside the
semantics tree.

### 3.5 Accents

| Token | Value | On bg | Use for | Never |
|---|---|---|---|---|
| `starRating` | `#FFB800` | 1.62 | The **fill of a star glyph** | Text; any control whose only cue is this color |
| `favorite` | `#E53935` | 3.94 | The **fill of a heart glyph** (3:1 ✅) | Text (fails 4.5:1) |
| `gold` | `#B5830A` | 3.15 | A **non-text accent**: the owner-chip border, the unseen-story ring. Clears 3:1 on ALL surfaces incl. `surfaceVariant` (3.10) — darkened from `#B8860B`, which failed there at 2.98 (§21 row 3b) | Text (fails 4.5:1 — §21 row 28) |

**Meaning never rides on hue alone** (WCAG 1.4.1). A gold star at 1.62:1 is
invisible to a low-vision user and meaningless to a color-blind one — so it is
never *the* signal:

- **Ratings always pair the glyph with the number.** The shared `AppRating`
  renders `★ 4,8 (32 avis)` — the star is decoration, the numeral is the
  information. **No review, no numeral:** a salon nobody has reviewed reads
  « Nouveau » (a quiet pill), never « 0,0 ». An interactive star input encodes its state by **glyph**
  (`star_border` → `star`), not by color, so it still reads in grayscale.
- **Gold-as-state** (the owner chip, the unseen-story ring) uses `gold`, which
  clears the 3:1 non-text floor — and is *also* accompanied by a label or a
  position, never standing alone.

### 3.6 Category accents (a sanctioned exception — see §19)

| Token | Value | On bg |
|---|---|---|
| `categorySpa` | `#5B6B4F` (sage) | 5.35 ✅ |
| `categoryBarber` | `#6D5A4C` (taupe) | 6.09 ✅ |
| `categorySalon` | `#4F5B6B` (slate) | 6.44 ✅ |
| *(unknown)* | → `primary` | |

Always via **`categoryColor()`** (`core/utils/category_colors.dart`) — never
inline. It reads `markerColor` from **`discoveryCategories`**
(`core/constants/salon_categories.dart`), the one category list the chips,
the Pro editor and the map share (consumer-search.md §2.4): adding a category
means adding it there, with its token. `nails` and `massage` have no accent
yet — the map's drawing is shared with the website's `SalonPin`, which knows
the three above — so they wear the brand ink and the generic shop glyph,
on both.

---

## 4. Type

Source: `mobile/lib/core/theme/text_styles.dart`. Pick a scale entry and
`.copyWith(color: …)`; **never write `TextStyle(fontSize: …)` in a screen.**
Line-heights are baked in — don't override them.

| Style | Size / line | Weight | Tracking | Use for |
|---|---|---|---|---|
| `displayLarge` | 57 / 64 | 700 | −0.25 | Marketing & splash only. Not used in-product today. |
| `displayMedium` | 45 / 52 | 700 | 0 | ″ |
| `displaySmall` | 36 / 44 | 700 | 0 | ″ |
| `headlineLarge` | 32 / 40 | 600 | 0 | Screen title (rare — hero) |
| `headlineMedium` | 28 / 36 | 600 | 0 | Screen title |
| `headlineSmall` | 24 / 32 | 600 | 0 | **AppBar title**, section hero |
| `titleLarge` | 22 / 28 | 600 | 0 | Card/section heading |
| `titleMedium` | 16 / 24 | 500 | 0.15 | List-row title, dialog title |
| `titleSmall` | 14 / 20 | 500 | 0.1 | Dense row title |
| `bodyLarge` | 16 / 24 | 400 | 0.5 | **Default reading text** |
| `bodyMedium` | 14 / 20 | 400 | 0.25 | Secondary text (the workhorse) |
| `bodySmall` | 12 / 16 | 400 | 0.4 | Captions, metadata |
| `labelLarge` | 14 / 20 | 500 | 0.1 | Button labels |
| `labelMedium` | 12 / 16 | 500 | 0.5 | Chips, field labels |
| `labelSmall` | 11 / 16 | 500 | 0.5 | **The smallest text in the product** — nav labels, badges |

**The tracking column was missing until B2b**, while `text_styles.dart` had set it on
**9 of these 15** all along — so this table did not describe the code it claims to be
sourced from. That is not cosmetic: the web mirror is built *from this table*, and
building it faithfully would have shipped the web with no tracking at all against the
app's. It would have been the **third** silent mirror drift after `gold` (WEB-SYSTEM
§15 row 4) and the missing `sm`/`xxxl` spacing — which is the case for row 19's
generator, not for more careful reading.

**11px is the floor.** There is no 10px token and there will not be one: a 10px
French label on a low-end Android at arm's length is not readable, and adding the
token would legitimise it forever. If 11px doesn't fit, the layout is wrong.

**Never hardcode a size**, and never disable text scaling (see §13.3).

---

## 5. Spacing

An **8-pt grid** with one sanctioned half-step. Source:
`AppTheme.spacing*`.

| Token | Value | Use for |
|---|---|---|
| `spacingXS` | 4 | Icon↔label gap, tight inline pairs |
| `spacingS` | 8 | Between related elements |
| **`spacingSM`** | **12** | **The half-step.** Chip padding, dense list gaps, the gap between a title and its subtitle |
| `spacingM` | 16 | **The default.** Screen padding, card padding, between cards |
| `spacingL` | 24 | Between sections |
| `spacingXL` | 32 | Major section breaks |
| `spacingXXL` | 48 | Empty-state / hero breathing room |
| `spacingXXXL` | 64 | Rare, full-screen composition |
| **`fabClearance`** | **96** | **What a view that scrolls under a floating action button owes it at its end** — the extended button's 56, its 16 dp margin, and `spacingL` of air (B7.4, §13.3) |

`spacingSM = 12` is not a loosening of the grid — it is an **admission of the
truth**: 12px appears 76 times in the codebase because 8 is too tight and 16 too
loose for dense UI, and every one of those 76 was written as a raw `SizedBox(height: 12)`
*because the token didn't exist*. Naming it converts 76 violations into 76 correct
usages and gives the next developer a legal choice instead of a literal.

Nothing else is legal. `10`, `14`, `18`, `20` are not spacing values.

### What §5 does not govern

**Rhythm, not sizing.** This scale governs the gaps *between* things — padding,
margin, the space in a column. It does **not** govern how big a thing *is*: an
image's height, a sidebar's width, a map box, an avatar. `20` is not a legal
*spacing* value and is a perfectly ordinary *size*, and both are true at once.

That distinction was load-bearing and, until B2c, written down **nowhere a reader
would look** — it lived only in `design_system_pin_test.dart`'s doc comment and a
Tailwind config comment, while this section said "nothing else is legal" without
qualification.

**There is no sizing scale, and that is a decision.** `AppTheme` has 19 constants —
8 spacing, 6 radius, 5 icon — and nothing else. A layout dimension is a **named
constant at the call site** (`ProviderCard._imageHeight = 180`, the salon cover's
`_coverHeight = 224`, `JournalGrid.AXIS_W = 56`), because a map's height is not a design token: naming it `size-xl` would tell
the next reader nothing that `180` doesn't. The pin agrees by construction — its
spacing regex requires `)` immediately after the number, so a *sized container*
(`SizedBox(height: 48, width: 48, child: …)`) never matches, and the pin still calls
the firewall complete. The escape hatch (`// ds-ignore`) exists for the rare fixed
dimension that trips it anyway.

And for anything **bounding text**, the answer isn't a scale at all — it's
`AppTheme.textScaledBound` and §21/A5's rule: *prefer intrinsic; compute a bound only
under laziness; pin every computed bound with a test.*

---

## 6. Radius

| Token | Value | Use for |
|---|---|---|
| `radiusSmall` | 4 | Badges, tiny tags |
| `radiusMedium` | 8 | Inputs, small buttons |
| `radiusLarge` | 12 | **Default** — buttons, text fields, dialogs |
| `radiusXL` | 16 | **Cards** |
| `radiusXXL` | 24 | Bottom sheets, large surfaces |
| **`radiusPill`** | **999** | **Fully-rounded**: chips, avatars, badges, FABs, segmented controls |

`radiusPill` exists for the same reason as `spacingSM`: `999` was hand-written 21
times. A pill is a *shape*, not a number — name it.

**On the web, fields and buttons are square** (`rounded-control`, 0, web-only;
[web-swiss-fields.md](web-swiss-fields.md)). The apps keep this table. If they follow
one day, this is the seam.

---

## 7. Icon size

Source: `AppTheme.iconXS…iconXL`. The codebase used **19 distinct icon sizes**; five
is enough — the 146 `size:` call-sites are snapped to these tokens (nearest; ties
round up) and pinned (§20).

| Token | Value | Use for |
|---|---|---|
| `iconXS` | 16 | Inline with `bodySmall`/`labelMedium`; dense chips |
| `iconS` | 20 | **Inline with text** — the most common case (the leading icon in a button, a row) |
| `iconM` | 24 | **The default action icon** — AppBar, IconButton, nav. Material's own default. |
| `iconL` | 32 | Feature/avatar-scale glyphs |
| `iconXL` | 64 | The **empty-state** illustration glyph |

An icon's *size* and its *tap target* are different things: `iconM` = 24px of
glyph inside a **≥48px** touch target (§13.2). Never grow the glyph to make the
target bigger — grow the target.

---

## 8. Elevation

`AppTheme.elevation1…4` (black at 5–10% alpha). The identity is flat: **cards use
elevation 0 and rely on the surface step**; shadow is reserved for things that
genuinely float above the page (menus, sheets, the bottom nav). If you reach for
`elevation3` on a card, you're solving a contrast problem with a shadow.

**Pinned since B9.8 F2** (`cards_pin_test.dart`): a shadow is allowed on a
named list of things that float — the map's pins, the logo over the cover,
the before/after handle, the stories' rings, the booking's docked « Total »
(Q14) — and nowhere else. Before it, 19 cards carried `elevation1` (the
dead highlight tiles among them), besides the docked bar's `elevation2`.

---

## 9. Motion

Five tokens, and this table is where their values live. `AppMotion`
(`mobile/lib/core/theme/motion.dart`) and `motion` (`web/styles/tokens.ts`) both
mirror it, and `web/tests/tokens.mirror.test.ts` fails on any disagreement
between the three — editing a number in one place is a red CI job, not a drift.

| Token | Value | Curve | Use for |
|---|---|---|---|
| `motionStagger` | 50ms | — | The per-item delay in a staggered list reveal |
| `motionFast` | 100ms | `easeOut` | Immediate state feedback — ripple, checkbox, toggle |
| `motionBase` | 200ms | `easeInOut` | **The default** — most transitions, cross-fades, expand/collapse |
| `motionEmphasis` | 300ms | `easeOutCubic` | Entering surfaces — sheets, dialogs, snackbars |
| `motionSlow` | 400ms | `easeInOutCubic` | Full-screen / large-surface transitions |

Dart drops the prefix the file already carries: `AppMotion.stagger` / `.fast` /
`.base` / `.emphasis` / `.slow`, each with its `…Curve` twin. **Curves are
mobile-only** — Tailwind has no `easeOutCubic`, so the web mirrors durations and
stops. A declared divergence, and pinned as one.

**Pick by the Use column, not by nearest number.** Proximity only breaks ties
*within* a use. A8 got this wrong once and it cost a rule: a 1500ms splash fade
went to `motionSlow` because 1500 is nearest to 400, and `easeInOutCubic` still
eases *in* — so a fade-in kept violating "entering decelerates", just more
quietly than the `easeIn` it replaced. A logo appearing is an entering surface;
the answer was `motionEmphasis`.

**Entering** decelerates (`easeOut*`), **exiting** accelerates (`easeIn*`), and
things that move *and* stay use `easeInOut`. **Take the pair, not the number** —
the duration and its curve are one token. A8 found the rule already broken in the
only place prose could not catch it: the pro splash faded a logo *in* on
`easeIn`. The pairing is now pinned in the mirror test.

Nothing user-initiated may take longer than `motionSlow` — beyond ~400ms an
animation stops reading as *response* and starts reading as *lag*, especially on
the reference low-end Android.

**A content timer is not motion.** How long a story stays on screen, how long the
splash holds, how long a search waits before firing — these are measured in
reading time or network chatter, and this ladder cannot name them. They keep
their literal and carry a `// ds-ignore` saying which they are. §12's "~300ms"
spinner heuristic is the same: it collides numerically with `motionEmphasis` and
has nothing to do with it.

### 9.1 Reduced motion

When the user asks the OS to stop moving the screen, we listen — **on both
platforms**, which takes more than the one flag this section used to name.

- **Android** sets `disableAnimations` (and only when *Transition animation
  scale* is exactly 0). It rides `MediaQueryData`, so reading it rebuilds for
  free.
- **iOS** sets `reduceMotion`, and **the framework reads it nowhere** —
  `grep -rn "reduceMotion" packages/flutter/lib/` returns 0, and
  `kDisableAnimations` appears in no Darwin embedder. It is also not an
  `InheritedWidget`, so nothing rebuilds when it changes.

`reduceMotionOf(context)` (`mobile/lib/core/a11y/reduce_motion.dart`) reads both;
`ReduceMotionObserver`, installed at every app root, makes the iOS half reactive.
The accessor falls back to reading the dispatcher directly when no scope is above
it: a missing observer costs a rebuild, never the behaviour.

**Do not hand-wire what the framework already does.** Route transitions, `Hero`
and every implicit `AnimatedX` run plain controllers and collapse to 5 % on their
own (`animation_controller.dart:651`). Reach for the accessor only where that
scale cannot arrive:

- **`repeat()`**, which calls `_startSimulation` directly and never sees it —
  Lottie's ticker, an indeterminate `CircularProgressIndicator`;
- **involuntary movement**, where the app moves the page rather than the user —
  `Scrollable.ensureVisible`, an auto-advancing `PageController`.

**What replaces the motion matters as much as stopping it.** A frozen logo and a
broken screen look identical, so `BrandLoader` holds a still frame *and* says
« Chargement… ». Branding, colour, layout and timing stay exactly as they are for
everyone else: the user asked for less movement, not a different app.

**A content timer must not be collapsed.** `AnimationController` scales a
`normal` controller to 5 % under the flag, which is right for a transition and
wrong for a reading time — a 6-second story would flash past in 300ms. A
controller driving *dwell* rather than *movement* takes
`AnimationBehavior.preserve`.

### 9.1.1 Two ways of "not animating" that do not work

Both were written, shipped in a slice, and caught by the review that followed.
Neither is obvious from the API, and neither fails loudly.

- **`Duration.zero` is not "instant" everywhere.** `Scrollable.ensureVisible`
  special-cases it and jumps (`scroll_position.dart:872`). `PageController` does
  not: `animateToPage` reaches `DrivenScrollActivity`, whose constructor asserts
  `duration > Duration.zero` (`scroll_activity.dart:705`). Use **`jumpToPage`**.
  Read the API you are calling, not the one next to it.
- **Stopping a Lottie is not the same as showing one.** `animate: false` stops
  the ticker and parks progress at **frame 0** — and frame 0 of a draw-on
  animation is an empty canvas. Either render the static asset the animation
  draws towards (`BrandLoader`) or pin the progress to the end frame with
  `AlwaysStoppedAnimation` (the splash). A frozen blank screen is not a
  reduced-motion state.

**And a reduced-motion layout is a different layout.** Replacing motion with
text adds height that the surrounding box may not have — `BrandLoader`'s caption
overflowed a 60px avatar placeholder by 44px. The widget measures its incoming
constraints; §13.3's arithmetic rules apply, including checking 2×.

⚠️ **The remaining gap is the framework's, and it is iOS-only** — see §21 row 33.

---

## 10. Layout: breakpoints, content width, z-index

### Breakpoints (Material 3 window size classes)

| Class | Width | Surface behaviour |
|---|---|---|
| `compact` | **360–599** | Phone. Single column. The consumer & pro apps' primary target. |
| `medium` | 600–839 | Large phone / small tablet. Wider gutters, capped content width. |
| `expanded` | ≥ 840 | Tablet / desktop (admin). Multi-pane; persistent nav instead of a bottom bar. |

There are **zero breakpoints in the apps today** — every screen is a phone
column. That is fine for the consumer app (its users hold phones) and wrong for
admin. Until real tablet layouts land (§22), the rule is defensive:

- **`compact` has a FLOOR: 360dp** (A11). It used to read `< 600`, unbounded
  below, and that was not a range anyone had rendered — every rendering test in
  the repo measured **one** point in it, `kGoldenPhone`'s 390. 360 is the modal
  device in Côte d'Ivoire (PRD.md: Tecno/Infinix/itel at 720×1600) and 375 is
  every small iPhone; both were broken, in eight places, and nothing could see
  it. **320dp is explicitly out of contract** — six 48dp OTP boxes cannot fit it
  under any padding. Gated by `test/a11y/layout_test.dart` across the whole
  range, not at a point.
- **`contentMaxWidth = 720`** — text and forms never stretch past it. A 1000px-wide
  line of French body copy is unreadable, and an `ElevatedButton` whose theme says
  `minimumSize: Size(double.infinity, 48)` becomes a 1000px-wide button on a tablet.
  **Implemented in A11 C6** as `AppTheme.contentMaxWidth`, applied by
  `ContentWidthCap` at each phone root's `MaterialApp.router(builder:)`, and
  mirrored to web through the `layout` token family. Until then it lived here as
  prose and in no code on either surface. Two consequences, both deliberate:
  **dialogs are capped** (a dialog is a route under the Navigator), and so are
  **SnackBars** — `ScaffoldMessenger` is only the controller; `ScaffoldState`
  renders the bar against the Scaffold's own width, and the Scaffold is under the
  builder. A bar that tracks the column is the intent, not an accident.
- **The admin console is excluded**, and the exclusion is held by a test rather
  than by this sentence. §10 gives the reason two paragraphs up — *"wrong for
  admin"* — and the arithmetic gives the rest: `AdminScaffold` is a top-level
  `Row` with a 240dp sidebar, and seven `AdminDataTable` call sites divide their
  width with `Expanded` columns and no horizontal scroll, so 720 would leave
  ~431dp for a five-column table and truncate it.
- Buttons take their width from their **container**, not from `double.infinity`.

### z-index / layering

Flutter has no z-index — order is paint order — so the discipline is *conceptual*
and matters mostly for the web twin. The layers, lowest to highest: content →
sticky headers → the bottom nav → floating actions → drawers/sheets → dialogs →
snackbars → toasts. Nothing may be painted above a dialog except feedback.

---

## 11. Components

**Reuse before you build.** If a pattern appears twice, it becomes a shared
widget; a third inline copy is a review failure.

### 11.1 Shared (`lib/widgets/common/`)

| Component | API | Notes |
|---|---|---|
| `AppButton` | `text, onPressed, type: {primary,secondary,text}, isLoading, isFullWidth, icon, leading, focusNode, isDestructive` | `onPressed: null` = disabled. A busy button keeps its name for a screen reader, beside « Chargement… ». `focusNode`: the caller's own, to send the focus here (§13.5: the console gives it back to « Marquer payé » once its dialog has closed); without one, the button makes its own. **`isDestructive`** (false by default) draws the `text` type's label in `AppColors.error`; its loader and its disabled colour stay the ordinary ones: « Effacer le compte » in the console's bar ([admin-clients-page-erase.md](admin-clients-page-erase.md) §2.17). `isLoading` swaps the label for a `BrandLoader` **without changing the button's size** (no layout jump). |
| `AppTextField` | `label, hint, errorText, controller, focusNode, onChanged, keyboardType, obscureText, maxLines, maxLength, inputFormatters, enabled, prefixIcon, suffixIcon, textInputAction, onSubmitted, autofocus, helperText, semanticsLabel, showCounter, autofillHints, errorMaxLines` | **`errorText` is the contract for validation** — see §14. A7 **removed `validator`**: it cannot express rule 2, and its result silently overwrites `errorText`. **A4 (consumer-search.md §2.2):** `semanticsLabel` names a field that has no visible `label` — merged into the text field's own node, named first and the hint after, the name kept once text is typed (§13.4: a hint is an example, not a name); `helperText` guides without blaming (not red, wraps up to 3 lines); `showCounter: false` keeps `maxLength`'s cap without drawing « 12/100 ». **B16.3b (account-email-change.md §5.4):** `autofillHints` lets the platform suggest what it holds (`AutofillHints.email` on the new address). The other callers keep their defaults. **`errorMaxLines`** (3 by default): a sentence that needs more lines in 360 dp at 200 % passes its own, never a shorter sentence (the console's erase dialog). |
| `InlineFeedback` | `message, kind, action` | The form / in-modal outcome slot (§14, §15). `null` renders nothing. **`action`** (a `SnackAction`, optional; A6): the way out, a `TextButton` under the sentence at the end — « Ouvrir les réglages » inside the commune picker after a location refusal ([consumer-location.md](consumer-location.md) §2.2). A modal cannot raise a snackbar, so its way out lives here. |
| `RevealWhenShown` | `message, child` | Brings its child into view when `message` appears or changes: the form's line after an outcome the person did not scroll to. At 200 % text on a small phone, the line under the buttons sits below the fold (B16.4b, [auth-store-twins.md](auth-store-twins.md) §8.8). It jumps rather than animates (`Scrollable.ensureVisible` at `Duration.zero`), so reduce motion has nothing to scale. Used around `InlineFeedback` on the Pro sign-in, the Android sign-up and the console's payment dialog. |
| `PhoneNumberField` | `onChanged, label, initialValue, initialCountryCode, errorText, enabled, focusNode` | Country picker (default CI, any country) + national digits. **The only way to take a phone number** — true on every screen since phone-national-length.md converted the last three free-text ones (Acompte, Profil du salon ×2, Ajouter un salon). Emits the **normalized** value: `''` while no national digit is typed, else `+<indicatif><chiffres>` without a separator, and re-emits on a country switch — what a screen checks is what it sends. A prefilled `+…` shows under **its** country (longest calling code). `autovalidateMode` stays `disabled`: the rule is `Validators.phoneNumber` / `optionalPhoneNumber` through `FieldErrors` (§14 rule 2). |
| `LoadingIndicator` | `size, color` | The brand loader. The **only** spinner. |
| `EmptyState` | `icon, title, description, actionText, onAction, actionFocusNode` | Icon at `iconXL`. Bounded height: it scrolls; unbounded (inside a list or a box sliver): it centres. **Not in a `SliverFillRemaining(hasScrollBody: false)`** — that sliver asks its child for an intrinsic height, which the `LayoutBuilder` cannot give; use a `SliverToBoxAdapter` (B7.4). |
| `TimedCachedImage` | network + `asset:` + caching; `alignment` (centre by default) — where a covering image is cut: a salon's cover on the appointment detail passes `Alignment(0, -0.6)`, the web cards' `object-subject` (appointment-detail-complete.md §2.3) | The **only** way to show a remote image — **except in the admin console**, which draws every one with `AdminRemoteImage` (§11.2, §19). |
| `BrandLoader` / `BrandRefresh` | | Brand-mark loader + pull-to-refresh. |
| `CommunePickerSheet` / `CommunePill` | | Locality selection (market data — §18). |
| **`SalonMapMarker`** | `SalonMapMarker({required category, isFavorite})` + `salonCategoryIcon(category)` | A salon on a map — white disc, 2dp ring and icon in `categoryColor` (§3.6), heart badge when favourite. **The only salon pin**: « Carte » and the salon page's preview both draw it, and the web's `SalonPin` is the same drawing. Moved out of `map_screen.dart` (salon-location-map.md) |
| **`SalonLocationPreview`** (`lib/widgets/providers/`) | `SalonLocationPreview({salonName, category, latitude, longitude, onOpen})` | A **fixed** map of one salon — 160dp (a named constant, §5 « What §5 does not govern »), `radiusLarge`, zoom 15, `surfaceVariant` under the tiles, no gestures (the page scrolls over it), one semantics button « Voir {nom} sur la carte ». Every `FlutterMap(` in `lib/` goes through `CartoBasemapLayer` + `CartoAttribution` (`carto_basemap_layer_test.dart`). **Its credits open in a sheet** — `CartoAttribution.sheet()`: flutter_map's own popup is a column of text drawn inside the map, and a fixed 160dp box overflowed from 1.3× (§13.3: a box holding text has no fixed height). A map box of fixed height takes the sheet form (salon-location-map.md §2.1) — the pro « Profil du salon » pin map (240dp) does not yet (§11 of that spec) |
| `SalonTimeHint` | | The "heure du salon" affordance (§18). |
| **`SalonTeamSection`** / **`TeamMemberRow`** (`lib/widgets/providers/`) | `SalonTeamSection({artists, services, onBook})` · `TeamMemberRow({artist, onBook, focusNode})` | « Équipe » on the salon page (A5, [salon-team-and-reviews.md](salon-team-and-reviews.md) §2.2): a 48 dp photo or the initial, the name, the specialty, `AppRating` compact **from one review only** (never « Nouveau » on a person), and « Réserver ». The whole row is ONE merged button (≥ 48 dp, labelled « Réserver avec Awa Koné, Coiffeuse, note 4,8 sur 5, 12 avis »); `onBook: null` = not a target (the « Aperçu », or a person who does no active service — `artistDoesAnyService`). From 7 people: 5 and « Voir toute l’équipe (N) », the focus to the 6th. Above 1.3× text « Réserver » goes under the name. |
| **`ReviewSummaryCard`** (`lib/widgets/review/`) | `ReviewSummaryCard({average, count, countFor})` | The « Avis » card's contents, shared by MyWeli Pro's « Avis » and the client's reviews screen (A5, §5): the average, « N avis », the 5 → 1 bars (flexed, A11 C5). `countFor: null` = no bars (a server before A5-api). Its parent gives the `AppCard`. Above 1.3× text the bars go under the average. The average and each bar are their own semantics nodes (« Note moyenne 4,3 sur 5, 45 avis », « 5 étoiles : 25 avis »). At 0 reviews the client screen draws no card (§3.5's « Nouveau » rule). |
| `ComingSoonScaffold` | | The V2/V3 flag-hidden placeholder. |
| **`LabelValueRow`** | `LabelValueRow({required label, required value, labelStyle, valueStyle})` | a label and its value — « Total » · « 25 000 FCFA ». **A `Wrap`, not a `Row(spaceBetween)`**: eleven call sites across six files, nine of which shipped with neither child flexed, so each took its full intrinsic width and the row overflowed by up to ~150dp at 360×2× — on the deposit screens and the bar that is always visible while a booking is built. While both fit they sit at opposite ends exactly as the Row put them; when they stop fitting the VALUE drops to its own line. The `SizedBox(width: double.infinity)` is load-bearing, as in `SectionHeading` (A12) |
| **`BookingContact`** (`lib/widgets/pro/`) | `BookingContact({required booking, required read, required onRetry})` | « Téléphone » on a booking's page in MyWeli Pro ([client-phone-for-salon.md](client-phone-for-salon.md) §3.5): the number, what it is worth (« Donné par le client, non vérifié », « Numéro du compte client », nothing for one the salon typed), « Appeler » and « WhatsApp ». It says where the number's read stands: a `SkeletonBar`, or « Numéro non chargé. » with « Réessayer », under a booking that stays. **No number, no block.** The number takes `bodyLarge`, and `bodyMedium` when the card could not hold that on one line (§13.3, measured with `TextFit`). Its web twin: `ClientPhoneRow` |
| **`BookingNote`** (`lib/widgets/pro/`) | `BookingNote({required booking})`, `BookingNote.labelOf(booking)` | What was written on a booking, on its page in MyWeli Pro ([salon-sees-booking-note.md](salon-sees-booking-note.md) §3): « Note du client », or « Note du salon » on a booking the salon entered. **Never cut:** it wraps, keeps its line breaks, and scrolls with the page. **No note, or only blanks: no block.** On a day's card, one icon (`sticky_note_2_outlined`, `iconXS`) says that there is a note, with the label for a screen reader, and never what it says: a phone on the counter is read by the next client. The website's twin: `web/components/pro/BookingNote.tsx` |
| **`BookingServices`** (`lib/widgets/pro/`) | `BookingServices({required booking, required salon})` | « Prestations » on a booking's page in MyWeli Pro ([pro-booking-names-services.md](pro-booking-names-services.md) §3): what was booked, one service per line in the order it was booked. Which name is `bookedServiceNames`' rule, held to one table with the website's: today's, else the one kept with the booking, else « Prestation supprimée ». `salon` is the one the session holds, and another salon's says nothing of the booking; never the catalogue's own read, which a Collaborateur is refused. **Never cut**, and **no service, no block**. The names take `bodyLarge`, and `bodyMedium` together when one of their words would not fit the card (§13.3, measured with `TextFit`). Its web twin: `web/components/pro/BookingServices.tsx` |
| **`ProBookingCard`** (`lib/widgets/pro/`) | `ProBookingCard({required booking, required title, required onTap})` | A booking on « Calendrier » and in the list of MyWeli Pro ([pro-cards-name-services.md](pro-cards-name-services.md) §3.3): `title` (the time, or the date and the time), the client, every service with commas, the price, the status, the absences. **Nothing stands beside the text**, and nothing is cut: the status sits beside the price, and under it when both do not fit. The names go through `bookedServiceNamesIn`, as on « Détails » and « Ma journée ». « Ma journée » keeps its own card (its bar, its two times, its marks), and there the time goes above when a word of the name or of a service does not fit beside it |
| **`BookingPhoneLine`** (`lib/widgets/booking/`) | `BookingPhoneLine({required phone, required missing, required onEdit, askFocus})` | The client's own number, shown back on « Confirmer » with « Modifier » (same spec): the only check on a typo while SMS is off. Without one it asks for it, and `missing` is that line as the form's error (an `InlineFeedback`), never a greyed-out button; a refused press gives « Ajouter » the focus (`askFocus`, §14 rule 5). Its screen reads the account again first: what the phone keeps can be older than the website's change |
| **`SectionHeading`** | `SectionHeading({required title, style, action, onTap, headingLevel})` — `headingLevel` makes a screen reader announce the title as a heading of that level (§13.4: a section title inside a screen is level 2). Optional, so its older call sites are unchanged; the appointment detail passes 2 (A2) | a section title with an optional action beside it. **A `Wrap`, not a `Row`** — at 200% « Derniers rendez-vous » + « Voir tout » wants 564dp and a 360dp phone gives 328, so the action drops to its own line and the title takes the full width. Carries §13.2's `minHeight: 48` when the header is tappable. A11 C5 found the pattern three times, already drifted (`spaceBetween` vs `Spacer`, `titleLarge` vs `titleMedium`, and only one of the three with the touch-target guard) |
| **`StatusBanner`** | `StatusBanner({required color, required icon, required title, lines})` | where something stands, above the screen it is about: the state's colour on its 10% tint, `radiusLarge`, `spacingM` padding, an `iconM` glyph, the title in `titleSmall` and each line its own `bodySmall` `Text` in the same colour — no `maxLines`, a long word wraps. **One widget for « Vérification »'s KYC banner and « Configuration »'s validation banner** (B0.18, salon-go-live-approval §6.2: « the KYC banner's pattern »): moved out of `pro_kyc_screen.dart` box for box, and `pro_kyc_banner_parity_test.dart` holds KYC to what it drew before (KYC has no golden). The colour is a semantic token; a neutral state is `textSecondary`, as `AppChip`'s neutral tone. The glyph is excluded from semantics; the title carries the state in greyscale (§13.6). `pro_subscription_screen.dart`'s billing banner is a different shape (bordered, title beside the glyph, ink lines) and stays its own |

### 11.2 Admin (`lib/screens/admin/widgets/`)

| Component | Notes |
|---|---|
| `AdminScaffold` | Sidebar + top bar. The sidebar is a `FocusTraversalGroup` of its own: Tab goes through the whole menu, then the page, on every page (`test/a11y/admin_menu_order_test.dart`). It also mounts `AdminLateEraseNotice`. |
| **`AdminDataTable`** | **The reference implementation of the four-state contract** (§12) — the only component in the repo that does all four properly. New async components copy its shape. **B20.1** ([admin-salons-list-owner.md](admin-salons-list-owner.md) §2.5) added three optional parameters, and a table that passes none draws as before (its four goldens are byte-identical on Linux, `goldens.yml` on the console PR's head): **`refreshError`** — the failure's sentence of a re-read that failed **while rows are shown**: the rows stay, and a line above them says « La liste n’a pas été mise à jour. », that sentence, and « Réessayer » when the screen passes `onRetry` (an `InlineFeedback`: a live region, the way out under the sentence). It is **opt-in**: `error` beside rows still says nothing, because the other lists' stores keep the rows of the last tab, search or page when a load fails, and the line would stand above rows of another query. A screen passes it once its rows always belong to the query on screen (§12.1). **`emptyActionText` + `onEmptyAction`** — the empty state's way out (§12: « wherever an action can fix it »): « Effacer la recherche » under « Aucun résultat ». That button disappears when pressed, so its screen sends the focus somewhere (§13.5). **The line's « Réessayer » disappears when pressed too** (the store takes the line down as the read starts): the Salons list sends the focus to « Rafraîchir » and runs that button's own read, so a success says « Liste mise à jour » and another failure draws the line again. « Réessayer » under « Chargement impossible » (the shared `AppErrorView`, with no row) still sends the focus nowhere: older than B20.1, open. **B20.3** ([admin-clients-page-erase.md](admin-clients-page-erase.md) §2.2, §2.15), all optional, on `AdminRow` and on `AdminStackedRow`: **`semanticsLabel`** — the row's one name to a screen reader, on a node that is a button when the row takes a tap; a cell the sentence already says leaves its own semantics out, a cell that is its own node (a contact, a copy button) stays apart. **`focusNode`** — the row's focus, for a screen that sends it there (« Retour » to the row that opened the page). **`key`** — what the row is about: a row that a re-read draws lower is moved, not drawn afresh, and keeps the focus inside it; a list read again under the focus gives one. And **`emptyIsLive`** on both tables: the empty state is announced when it appears, for a search's answer. **B22.6** ([admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §3.4, §15) added **`errorIsLive`**, on both tables, off unless a screen says so: the page's error is announced when it appears. It is for the one failure that can take the place of rows away from what asked for the read: the Clients list's « Le serveur ne gère pas encore cette liste. », after « Rafraîchir » or on the way back from a client's page. An ordinary load's failure is not announced, as before, and a table that does not pass it draws and reads as before (the wrapper is semantics only: the drawn rectangle is the same, tested). |
| **`AdminStackedTable`** (+ `AdminStackedColumn`, `AdminCellText`, `AdminStackedRow`, `AdminStackedFact`) | `AdminStackedTable({required columns, required rows, required stackedLabel, required emptyTitle, emptyIcon, emptyDescription, emptyActionText, onEmptyAction, isLoading, error, errorIsLive, refreshError, onRetry})` — a console table that becomes **one column of blocks** when its columns cannot hold their content (B20.1, spec §2.4). **Measured with `TextFit`, never a constant** (§13.3): each column lists every string its cells draw on the page, each with its kind — `AdminCellText.words` (the longest word whole), `.address` (the RAW address: each seam piece within the width, and two lines at most, `TextFit.holdsEmail`), `.oneLine` (a phone: the whole string on one line) — and with the **fixed width** its controls and padding take first (`AdminStackedColumn.fixedWidth`; a string's own `fixedWidth` replaces it: a pill's padding, the copy button beside an address). A header is measured as words in the whole column. A string left out is not measured. A row gives both shapes as widgets: `cells`, one per column, and `block`, the same facts top to bottom (`AdminStackedFact(label, value)` is a `LabelValueRow` in the block's two styles; `AdminStackedFact.below(label, child)` puts a widget under its label). The four states are `AdminDataTable`'s, under the full header row or under `stackedLabel`; with no row, the headers alone decide the shape. « Salons à valider » and the Salons list both draw through it — the queue's private measure and blocks moved here box for box. **The measure is the drawn width** (decision 357, 2026-12-22): a column's share of what the table's frame (`AdminDataTable.frameWidth`, 1 dp on each side) and its row padding leave; `admin_stacked_table_test.dart` draws the table and holds each column's measured width to its drawn one. Before, the measure forgot the frame and gave a column up to 0.53 dp more than its cells got, against `TextFit.slack`'s 0.5. **`AdminStackedFact.below(excludeLabelSemantics: true)`** draws the label and does not read it, for a child that is its own node and names itself (the owner's contact, whose sentence starts « Propriétaire : »): in a row that takes a tap the label joined the row's name with nothing after it, then was said again. The default reads the label. |
| **`AdminPager`** | `AdminPager({required total, required one, required other, required page, required hasPrev, required hasNext, required onPrev, required onNext})` — the console's **one** pager, under a table: the server's count through `Formatters.count` (« 1 salon », « 120 salons »; `bodySmall`, `textTertiary`, flexed so a long count wraps), then « Précédent », « Page N », « Suivant » — two icon buttons, each named by its tooltip, each a 48 dp target (B20.1, spec §2.2, §2.11). **It only draws: each screen decides when it shows.** The Salons list keeps it mounted from the first answer on and while a page loads, both buttons disabled and the count on the last total — unmounting it takes the focus from the « Suivant » just pressed (§13.5) — and hides it only on page 1 with a total of 0; « Salons à valider » and « Journal » show it as they did. A button disabled by its own press drops the focus in Material; the Salons and the Clients lists wrap the pager and « Rafraîchir » in `DisabledKeepsFocus` (`admin_list_shared.dart`; `NavigationMode.directional` for that subtree) so the focus stays. Its cost: every disabled button under it is still a Tab stop (« Précédent » on page 1, « Suivant » on the last page, both while a page loads, « Rafraîchir » while it waits), and Enter on one asks nothing but still draws the press's ripple. |
| **`AdminOwnerContact`** (+ `AdminEmailText`, `AdminOwnerMark`, `AdminCopyButton`, `AdminOwnerEmailRow`, `AdminOwnerPhoneRow`; `AdminOwnerCard`) | `AdminOwnerContact.known({required email, required phone, salonPhone, reviewAccount})` · `.none({salonPhone})` · `.unknown()` — « Propriétaire » on the Salons list (B20.1, spec §2.3). **Plain values, not a model**: the list's row (`AdminSalonOwner`) and the validation view (`ValidationOwner`) both feed it. It draws the address — or « Pas d’e-mail », muted, never a phone in its place — the owner's phone, « Salon : » and the salon's own phone **only when it differs** (`samePhoneNumber`, digits only: the same digits, or one ends with the other and the shorter has 8 digits at least), then the marks « Relais Apple » and « Compte de revue » (`StatusChip`, neutral; **no tooltip**: a pill cannot take the keyboard's focus). No active owner: « sans propriétaire ». A server that does not say: « — », never « sans propriétaire ». **The address** is drawn through `Formatters.breakableEmail` (it breaks only at its seams, §13.3) with the raw address as its `semanticsLabel`; **a phone** through `Formatters.formatPhoneNumber`, whole on one line — `cellTexts` hands the table's measure every string with what the button and a pill take. **One button**, `AdminCopyButton` (48 dp, its tooltip is its name: « Copier l’e-mail », or « Copier le numéro » when there is no address; none when there is nothing to copy): it puts the **raw** value on the clipboard — no U+200B, a phone as stored — awaits the write, then says « E-mail copié » / « Numéro copié », or « La copie a échoué. Réessayez. » in an error bar. It takes its own press: the row under it does not open. **A screen reader hears one sentence** (`sentence`: « Propriétaire : {adresse}, téléphone {numéro}. », then the salon's phone, then each mark), then the button; the drawn lines are not read again. **`AdminOwnerCard`** (`AdminOwnerCard({required read, owner, onRetry})`) is the same contact as a card on a salon's page (spec §2.9): « E-mail » and « Téléphone », each with its copy button; under a marked address its mark and one sentence that says what it means; two skeleton bars while its own read is out; « Propriétaire non chargé. » with « Réessayer », which reads the owner alone; nothing at all against a server without the route. The page stacks its two columns when the left one cannot hold the address at its seams or a phone on one line (`AdminOwnerCard.holds`, measured), or, after a failed read, « Réessayer » on one line (`AdminOwnerCard.holdsRetry`, from the theme's button style and padding). Its third row, « KYC », is `adminKycLine(owner)`: « aucun document », or « 3 documents · En attente ». Its states, and where the focus waits while « Réessayer » reads, are `AdminReadCard`'s; while that read is out no focus ring shows. The page keeps the cards' column under one `GlobalKey`, so stacking moves the card instead of mounting it again. Its box is `AdminDetailCard`, the box `AdminProfileCard` now draws too (whose optional `footer`, under its rows, holds what a string cannot: the salon page's « Page publique » link); that card's title and pill are a `Wrap` (the pill goes under a name it has no room beside — at 200 % a `Row` broke « Suspendu » in two). |
| **`AdminReadCard`** (+ `AdminCardRow`, in `admin_detail_widgets.dart`) | `AdminReadCard({required title, required read, required skeleton, required failed, required content, onRetry, focusNode})` — a titled card fed by a support view's second read ([admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) §2.10, §2.13): one skeleton bar per width of `skeleton`, `content` once loaded, the `failed` sentence with « Réessayer », nothing at all against a server without the route. Its title is a level-2 heading. **« Réessayer » leaves the tree under its own press**, so the card has a node of its own, never a Tab stop, that takes the focus the button held (§13.5); `content` is given the same help for its own controls (`KeepCardFocus`). `holdsRetry` and `holdsButton` say whether a card of a given width draws a button's label on one line (§13.3): the page stacks its columns when one is false. `AdminOwnerCard`, `AdminOfferCard` and `AdminRequestCard` are built on it. `AdminCardRow(label, child)` is a label over its value, drawn as `AdminProfileCard` draws its rows. |
| **`AdminOfferCard`** | `AdminOfferCard({required read, required salonStatus, statusOutdated, offer, timezone, validation, owner, doubt, busy, onRetry, focusNode})` — « Offre » on a salon's page (same spec, §2.3): the offer in one sentence, its three dates, and **at most one line under them**, the first that applies: a date in doubt after a payment nobody answered (a live region, with « Réessayer », busy while it reads), the stores' review account's, or why a paid salon is not online (`offerPaidOfflineLine`; not while `statusOutdated`, when a payment put the salon back online and its status has not been read since). No pill: `StatusChip` has no word for an offer's states. |
| **`AdminRequestCard`** | `AdminRequestCard({required read, required onOpen, validation, onRetry})` — « Demande de mise en ligne » on a salon's page (§2.4): the request's pill (`StatusChip.forValidation`) and « Ouvrir la demande », also for a salon that never asked. |
| **`AdminBarNote`** | `AdminBarNote({required icon, required text})` — an icon and a sentence in a support view's bar: why a button is disabled, or what is left to finish (§13.6). `AdminActionBar(note:)` draws it above its buttons; the request's page places it itself. |
| **`AdminNoteFooter`** | `AdminNoteFooter({required rules, required note})` — under a note's field: its rules, which stay there, error or not, and its live counter « 12 / 500 », counted as the server counts (code points of the trimmed text). The refusal and the payment dialogs use it. |
| **`showPaymentDialog`** | `showPaymentDialog(context, {required id, required salonName, required onLeft})` → the outcome that closed it, or null when it was cancelled. « Marquer payé » (§2.7), on `showFormDialog`: the offer, one radio group of durations with none chosen, the date the payment will produce (a live region), a note. Every failure that leaves it open is said inside it, in view, with the focus back on the submit button; `onLeft` hears a payment whose page was left while it was out; with another page over the dialog, any outcome closes it, and the bar names the salon. |
| **`OfferLabels`** (`lib/core/utils/offer_labels.dart`) | The console's only words for a salon's offer: `sentence`, `rows`, `paidUntilValue`, `paymentStartSentence`, `paymentBlocked`, and the arithmetic of a payment's date (`paymentStart`, `paidUntilAfter`). The salon's page and the request's page both word an offer with it, so the two cannot differ. |
| **`AdminClientContact`** | `AdminClientContact(client, phoneAlsoOn: n)` — « E-mail et téléphone » on the Clients list (B20.3, [admin-clients-page-erase.md](admin-clients-page-erase.md) §2.2): `AdminOwnerContact`'s drawing for a person — the address or « Pas d’e-mail », the phone or « Pas de téléphone », « Numéro non vérifié » when it is not proven, « Aussi sur n autres comptes » when `phoneAlsoOn` other client accounts carry the number (B22.6, [admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §3.2: the muted style, words and not a control, the count glued to « autres » by `Formatters.count`; nothing without a number or with a count of 0, the default), the marks, one copy button. A screen reader hears, last, the page's sentence (« Ce numéro figure aussi sur n autres comptes clients. »). It is not `AdminOwnerContact`, whose sentence says « Propriétaire : »; `AdminClientContact.sentence` starts with the client's name, so that the copy button after it has an owner. `AdminCopyRow` (`admin_owner_contact.dart`) is the value beside its copy button, shared by the owner's card and the client's. |
| **`AdminClientCard`** · **`AdminOpenDisputesCard`** (+ `AdminOpenDisputeLine`) | A client's page (§2.4–§2.6): the name and the status, the address with what is known of it, the phone, the sign-up day, the ways to sign in and, at the foot, the ban or the last lifted one; then the open disputes, each with its booking's hour, its salon and « Voir le litige ». `AdminClientCard` is an `AdminProfileCard.widgets`, the constructor whose rows' values are widgets; the marks' meanings are `AdminOwnerCard.explained`, drawn as on a salon's page. `.holds` on both says whether a card of a given width keeps whole what may not break (§13.3). `AdminOpenDisputeLine` is also a line of the erase dialog's refusal. **Beside the bookings the two cards are one node for a screen reader** (`Semantics(container, explicitChildNodes)`), as they are one group for Tab: without it the disputes, lower on the left, are heard after the bookings on the right. |
| **`AdminBookingsCard`** (+ `AdminBookingWho`) | `AdminBookingsCard({required bookings, required who, required timezone, required onOpenDispute, required onSeeDispute, about, counts})` — the bookings of a client's page and of a salon's (§2.11): « À venir » and « Passés ou annulés », each with the server's total, « Les 20 premiers sur 43. » when it sent fewer, and one sentence when an older server sends none — never « aucun ». `who` gives the other party of a row: a name, and `onOpen` when it opens a page. Each row is one sentence for a screen reader, then its controls: the party's link, the dispute's pill (« Litige ouvert » opens it) and « Ouvrir un litige », named by the booking's date and hour. **Three shapes, measured once for all the rows** (`TextFit`): one line in columns, two lines, or the dispute under both. On hover the last one reads « Ouvrir un litige » alone (its `Tooltip` is out of the semantics). `AdminBookingsCardState.focusDispute(appointmentId)` sends the focus to that booking's dispute, in view: its pill while one is open, else « Ouvrir un litige »; `focusWho(appointmentId)` sends it to the party's link, and answers false when there is none. |
| **`showClientLookupDialog`** | `showClientLookupDialog(context, {required find, required onOpenClient})` — « Trouver un client par e-mail » (§2.3), the Pro lookup's twin: one exact address, sent in the request's body, the result announced and focused inside the dialog, « Ouvrir la fiche ». |
| **`showClientStatusDialog`** · **`showDisputeDialog`** · **`showAccountEraseDialog`** | Three writes on `showFormDialog` that **stay open until the answer** (§2.7–§2.9, §2.12): `showClientStatusDialog(context, {required move, required detail, required onLeft})`; `showDisputeDialog(context, {required appointmentId, required when, required who, required isShown, required look, required onLeft, required onSeeDispute})`, called through `openBookingDispute` by both pages; `showAccountEraseDialog(context, {required words, required reasons, required casePrefix, required expectedEmail, required isShown, required checking, required isChecking, required call, required blocks, required onLeft})`, which knows no kind of account (the client's words and blocks are in `client_erase.dart`). All three complete with the outcome that closed the dialog, null when it was cancelled; a refusal is said inside, in view, with what was typed kept; a request without an answer reads the page again inside the same call and says so meanwhile (« Pas de réponse : vérification en cours… »); `onLeft` hears an end whose page was left. **The erase's password** lives in the dialog's field and in one argument of one call, is emptied after every answer, when the field is also replaced so that Ctrl+Z does not bring it back, and has no « show » button and no autofill hint; no store has a field for one (`test/infra/admin_clients_guard_test.dart`). |
| **`DialogFieldLabel`** · **`DialogReasonField`** · **`DialogAnswer`** (`dialog_reason_field.dart`) | The parts those dialogs share. A label is **a line of text above its field**, which wraps, and the field is named with the same words: a label inside the field stays on one line and is cut at 200 %. A reason typed: three lines, focused as the dialog opens, Enter makes a new line. The answer: an `InlineFeedback` in a `RevealWhenShown`, « checking » or the refusal, with its way out. |
| **`AdminLateEraseNotice`** | `AdminLateEraseNotice({required child})` — says once, at the next sign-in, how an erase ended whose session had ended first (§2.9). |
| **`AdminSearchField`** | `AdminSearchField({required hint, required semanticsLabel, required onSubmitted, value, resetKey, onChanged, onClear, message, focusNode})` — the top bar's search. **It shows the query it applies** (B20.1, spec §2.6): stateful, it follows `value` (the store's applied query), so the box is no longer empty over a filtered list after leaving the page and coming back; a change of `resetKey` (the tab) puts the applied query back over text typed and not sent. While it holds text it has a clear button — « Effacer la recherche », 48 dp — that empties it, keeps the focus in the field and calls `onClear`, or `onSubmitted('')` when the screen passes none (the list reloads at once). `message` is a sentence under the field, a live region, never cut: the Salons and the Clients lists use it for « Pour chercher une adresse e-mail, utilisez « Trouver par e-mail ». » — their search rides in the web address, so a query that holds an « @ » is never sent. `focusNode` is the screen's own, for the empty state's « Effacer la recherche ». Enter applies. **`semanticsLabel` is its name** to a screen reader, kept once it holds text (« Rechercher un salon », « Rechercher un client »; applied as `AppTextField` does, §11.1): the hint is an example and is gone from a filled field, and the field now arrives already filled. Enter on the applied query with spaces around it shows the applied query again. While `message` shows, the outline keeps the field's own 8 dp corners and 1 dp, in `AppColors.error`. The hint wraps (three lines at most) instead of being cut at 150 % text and above, and holds the field open only while it shows (`maintainHintSize: false`): at 200 % the empty field is 80 dp and the filled one 56 dp. « Clients » passes the same, the « @ » rule included (« Rechercher un client »). |
| `StatCard` | |
| `StatusChip` | `StatusChip.forStatus(String)` → semantic kind + French label. Kind, not color, is the API. |
| `showReasonDialog` | A reason, then the dialog **closes before the request**: nothing typed survives a failure. Its callers: suspending a salon (the list, the page), refusing a KYC file, hiding a review, resolving a dispute. A write whose failure must keep what was typed uses `FormDialog` instead (`showClientStatusDialog`, `showDisputeDialog`). |
| **`AdminRemoteImage`** | `AdminRemoteImage({required url, fit = cover, semanticLabel, onReload, placeholder, errorPlaceholder})` — **the only way the console draws an image from another origin**: a signed KYC or deposit link, B0.18's salon photos on the public bucket. The browser draws it as a plain `<img>` (`WebHtmlElementStrategy.prefer`, no header), because R2 sends `admin.myweli.com` no CORS header and `TimedCachedImage` cannot load it there. Loading = `BrandLoader` on `surface`, held by `frameBuilder` until the first frame (the `<img>` path reports no progress); error = « Image indisponible », plus « Actualiser » when the screen passes `onReload` (it reloads the record, which signs new links; never a retry of the same link). A tile with its own looks passes `placeholder` / `errorPlaceholder`, still tokens (the salon photos: `surfaceVariant`, « Photo indisponible » to a screen reader, no « Actualiser » on a public link); an `errorPlaceholder` replaces the whole failure, so it never comes with `onReload`. Gate: `test/infra/admin_remote_images_guard_test.dart` walks the console's imports ([admin-remote-images.md](admin-remote-images.md)) |

**Two shared pieces changed with them (B20.1, spec §2.11)**, outside this folder:

- **`FormDialog`** (`lib/widgets/common/form_dialog.dart`; §15: no screen builds its own dialog). **Its child can submit it**: a field says `onSubmitted: (_) => FormDialog.submit(context)`, with a `context` from inside the child. That is the submit button's own press — the same `onSubmit`, the same loader, and nothing while a submit is already out. The fields are the caller's, so the dialog cannot know which of them Enter should submit: a note of several lines takes Enter as a new line. « Trouver par e-mail » is its first caller, and its `onSubmit` always answers `false`: the dialog never closes on « Rechercher », its result shows inside it, announced (a live region) and given the focus. The content is 420 dp wide at the default text size only — wider when the title's one line is (664.6 dp at 200 % in an 840 dp window), 264 dp in a 360 dp window at 200 % — so a result block is laid out for any width in between; it scrolls, and the buttons stay in the window. **An `onSubmit` that throws leaves the dialog usable** (the loader stops, « Annuler » and Esc work again); the throw is not caught there, and a caller with a sentence for it catches it in its own `onSubmit`, as the lookup does (`kGenericErrorMessage`). **The focus after a failure** ([admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) §2.7): the submit button is disabled while the submit is out, and loses the focus. An `onSubmit` about to answer `false`, whose failure is no field's, calls `FormDialog.focusSubmit(context)`, and the button has the focus again once it is enabled. **`autofocusCancel`** (false by default; `showFormDialog` has it too) gives « Annuler » the focus as the dialog opens, for a dialog with no field: « Réactiver » ([admin-clients-page-erase.md](admin-clients-page-erase.md) §2.8). A dialog with fields focuses its first one. It closes its own route only, wherever it is: a submit that ends with another page on top takes the dialog out from under it and leaves that page (`closeOwnSheet`).
- **`TextFit`** (`lib/core/utils/text_fit.dart`; §13.3). Its token split now knows **U+200B**, where `Formatters.breakableEmail` lets an address break: before, a marked address measured as one token as wide as the whole address. Two new measures: `lineCount(text, style, width)`, and **`holdsEmail(width, address, style, maxLines:)`** — each seam piece of the RAW address no wider than the box, and the marked address in `maxLines` lines at most. It marks the address itself, with the function that draws it, so the measure and the drawing cannot come apart; a marked address is about 0.5 dp wider than the raw one (the mark parts kerned letters). A phone on one line is `lineWidth(formatted, style) + TextFit.slack <= width`: `holds` asks only that each token fits, and a formatted number is pairs split at spaces.

### 11.3 To build (the gaps this system creates work for)

These exist as copy-pasted inline code today. They are specified here so that
when the burn-down reaches them, there is nothing left to decide.

*(`AppSnackBar` and `ConfirmDialog` were on this list until **A6** built them;
`FieldErrors` + `Validators` joined §11.1's roster in **A7**.)*

- **`AppRating`** — `★ 4,8 (32 avis)`. Glyph + numeral, always (§3.5). **Built 2026-10-13** (`widgets/common/app_rating.dart`; sizes compact / regular / large); a salon with **no review reads « Nouveau »**, never « ★ 0.0 · 0 avis » — same rule as the web's `SalonRating` ([salon-rating-new-and-visits-card.md](salon-rating-new-and-visits-card.md)). The numeral goes through `Formatters.formatRating` (« 4,8 »); `rating_format_pin_test.dart` forbids formatting a rating by hand.
- **`AppCard`** — `secondary` on `background`, `radiusXL`, elevation 0, `spacingM` padding. **Built 2026-10-25** (B9.8 F1, `widgets/common/app_card.dart`) **and every card moved onto it in F2** ([hygiene-batch9.md](hygiene-batch9.md) §2.7.3): 27 Material `Card`s and 31 drawn by hand — the shadows gone (§8), the borders gone (§3.1), `spacingL` to `spacingM` (Q15), the silent 4px `Card` margin gone. It is **one semantics container**, as `Card` is: read together, while a control inside — a salon card's heart — stays its own node (a merge would swallow it). `onTap` makes the whole card the target: the ripple clipped to the corner, announced as a button. `outlined` adds the `borderStrong` hairline for a card that is a control; `selected` is the chosen one, a **2px `primary` line on the white card** (Q13), announced when the card is the target. Padding other than `spacingM` carries its reason at the call site (zero around rows or an edge-to-edge photo, the calendar's arithmetic). `cards_pin_test.dart` forbids `Card(`, a hand-drawn `secondary` box at the card radius, and a shadow on anything that does not float.
- **`AppChip`** — filled (selected) / outlined (`borderStrong`) / tinted (status). `radiusPill`. **Built 2026-10-25 and every chip moved onto it** (B9.8 F3, `widgets/common/app_chip.dart`, [hygiene-batch9.md](hygiene-batch9.md) §2.7.4): `AppChip.choice` (Material's `ChoiceChip` under `chipTheme` — « sélectionné » said, a 48 target, **the ✓ on a chosen chip, taking the icon's place**, Q16 — the booking's slots included, Q17), `.tag`, `.action`, and `.status` — **the tone's 12% tint and its label in the tone's colour**, one pill for every status and badge (Q18; tones in `core/utils/chip_tone.dart` — beside `status_colors.dart`, not in `core/theme/`, whose files are the token sources the web's mirror gate parses, `appointmentStatusTone` beside `appointmentStatusColor`), each tone measured ≥ 4.5:1 on `background`; gold's label is ink, and **strong and gold carry their own line** (black's 12% tint is neutral's grey, 1.09:1 apart — the brand line, not `borderStrong`, which says « a control »). `chips_pin_test.dart` forbids a Material chip outside it and a status badge drawn by hand.
- **`AppAsyncView<T>`** — takes `isLoading`/`error`/`data` and renders the four states, so a screen cannot forget one. **Built 2026-10-25** (B9.8 F1, `widgets/common/app_async_view.dart`) **and every async screen moved onto it** — §12 has its rules, and the one load error, `AppErrorView`, that goes with it. The loading shapes are `widgets/common/app_skeleton.dart`.

- **`KpiGrid` / `KpiTile`, `DeltaBadge`, `ShareBar`, `BarSeries`** — the revenue analytics' pieces ([pro-revenue-analytics.md](pro-revenue-analytics.md) §12; specified 2026-11-25; **built 2026-11-27 in R3**, `lib/widgets/pro/revenue/`, the Accueil's stat cards moved onto `KpiGrid` with no change to their look — §21 of the spec; **their web twins built 2026-11-27 in R4**, `web/components/pro/revenue/` under the same names — spec §22: the figures follow the web's breakpoints rather than the measure, the chart is one ARIA slider). `KpiTile` keeps the Accueil's card: a `bodySmall` title with an optional `iconS` glyph beside it, the value in `headlineSmall`, then the delta and a caption; `fullWidth` takes a row of its own (« Prévu ») and is left out of the two-across measure; `onTap` makes the whole tile the target (the two « Revenus prévus » cards). `KpiGrid` is `_StatBlock` moved out of `dashboard_screen.dart` unchanged — two across, or every tile one per row when any tile's texts would not fit half the width, **measured** by `TextFit.columns` (never a text-scale threshold), values in `headlineSmall` — so the Accueil and « Revenus » share it. `DeltaBadge`: an arrow glyph (`iconS`) + a signed figure, `success`/`error` by the figure's good direction and `textSecondary` for « stable » — never the colour alone, and one sentence for screen readers. `ShareBar`: 4dp, `primary` on `surfaceVariant`, `radiusPill`, excluded from semantics (its row says the share in words). `BarSeries`: the chart — bars `primary`; with a selection, the others turn `borderStrong` (a fill change: a `borderFocus` outline would be black on a black bar); a named height of 160dp (§5 « What §5 does not govern »); **one** semantics node whose increase/decrease actions move the selection (per-bar buttons would be 10dp targets); and a list form for screen readers and 200 % text. No chart package (APK budget).
---

## 12. The four states

**Every screen and every async section renders four states.** A widget that only
handles the happy path is not done — this is the oldest rule in the project and
the most commonly half-kept.

| State | Requirement |
|---|---|
| **Loading** | Never a blank screen. **Skeleton** if the shape of the result is known (a list, a card) — it reduces perceived latency and prevents layout jump. **Spinner** (`LoadingIndicator`) only when the shape is *not* known, or the wait is < ~300ms. Never both. |
| **Empty** | `EmptyState` with an icon, a French title, a description that says *why* it's empty, and — wherever an action can fix it — a button. "Aucun résultat" alone is a dead end. |
| **Error** | A human French message + **a way out**. An error state without one is a crash with better manners. Never show a raw exception, HTTP code or stack trace. **The way out is a retry only when retrying can succeed.** This was written as « a retry control » flatly, and A14 found the flat version wrong twice: a booking past the salon's horizon is not full and not broken, so « Réessayer » invites the user to retry a date that can never be accepted (`mobile-a14-pickers.md` §24, register rows 48 and 76); and a salon that is not published or was suspended will refuse identically for as long as it stays that way (row 82). Both offer a way out that *leads somewhere* instead — the salon's own next bookable day, or another salon — and both are gated on it: `bookingErrorCta` returns `null` for every code whose answer really is « try again here », in `mobile/lib/core/utils/booking_error_cta.dart` and `web/lib/booking/window.ts`, with the two halves pinned against each other. A retry control that cannot succeed is not a way out; it is the dead end with a button on it. **And its page is one the app has** (2026-12-03): the twins share the words and the place, never the path. « Découvrir des salons » is Accueil, `/` on the website and `/home` in the app; the app's was `/` too, so the way out was go_router's « Page Not Found » ([salon-state-and-refusals.md](salon-state-and-refusals.md) §10). `route_literals_test` asks each app's router for every path its code holds, wherever it is written. |
| **Success** | The content. |

Plus the states that aren't about data: **offline**, **permission-denied**
(e.g. `PushBlockedBanner`; never asked yet: `PushOffCard`; location, A6: the
map's location line — asked first, once, and after a refusal the way that
works, « Autoriser », « Ouvrir les réglages » or the phone's location page —
and the same outcomes inside the commune picker and on « Profil du salon »,
[consumer-location.md](consumer-location.md) §2. **On iPhone, a message before
iOS's own question on location, the camera, the microphone, contacts, the
calendar or tracking has one button,** « Continuer », which opens it: no
« Plus tard », no « Fermer », and never « Autoriser ». If it is a line in a
page, it is shown once (§16 there, Apple's guidelines, 2026-12-04)), and
**auth-gated**: a screen that only makes sense signed in draws its own
signed-out page (`EmptyState`, why, and « Se connecter ») instead of sending
the person away, and every way into the sign-in goes through `openSignIn`,
which opens it OVER the current screen, with « Fermer » back to it
([consumer-signin-push.md](consumer-signin-push.md) §2.1, §2.5). `returnTo`
serves only a sign-in with nothing beneath it. And **a page that does not
exist**: « Page introuvable » (`MissingPageScreen`), over where the person was,
in the client app and in MyWeli Pro — never go_router's own page, which is in
English and lets nothing be opened over it
([salon-state-and-refusals.md](salon-state-and-refusals.md) §10.5).

### 12.1 The shared pieces (B9.8, 2026-10-25)

- **`AppAsyncView<T>`** renders the four states in `AdminDataTable`'s order:
  content when there is some — **it stays** through a reload and after a failed
  refresh; else the loading shape while loading; else the error; else, with
  nothing asked yet (`data` null, no error, not loading), the loading shape —
  never a flash of « empty »; else the empty state. `loading`, `empty` and
  `builder` are required. `onRefresh` puts the error and the empty state in the
  pull too (the pull is then the scroll view: an `empty` that is a list nests a
  second one); `sliver` places it as one section of a `CustomScrollView`.
  Placed that way, its error and empty state fill at least what is left of the
  viewport under the slivers before them. A `SliverLayoutBuilder` and a
  minimum height give that extent, **not** `SliverFillRemaining`: that one
  asks for an intrinsic height, which `EmptyState` cannot give (the row
  above). The first sliver caller with the shared empty state, the salon list
  of [consumer-search.md](consumer-search.md) §3.2, met that assertion.
- **`AppErrorView`** is the one load error: **« Chargement impossible »**, the
  failure's own sentence under it (`failure_messages.dart`, or a code's own),
  the **`wifi_off` icon only for `kNoConnectionMessage`** — `error_outline`
  otherwise — and « Réessayer » only when the screen passes `onRetry`. A state
  of the subject is not a failed load and keeps its own words: a salon gone
  (`SalonUnavailableView`'s `not_found` arm), a client not found.
- **The skeletons** (`app_skeleton.dart`) are **still** — a pulse is a
  `repeat()` loop that would have to read §9.1 and run on a duration no motion
  token names — and drawn **on a card**: `surfaceVariant` bars all but vanish
  on `background`. One label for screen readers, « Chargement… » or what is
  loading, the shapes excluded. The set: `SkeletonCardList` (lead `none` /
  `avatar` / `thumbnail`, an image `block`), `SkeletonTileList`,
  `SkeletonDetail` (a page of facts, a form), `SkeletonGrid` (photos),
  `SkeletonPills` (slots, operators — on the page, so the chip's silhouette,
  `secondary` + `border`, not a bar). A screen takes the shape of its content.
- **The spinner stays where the shape is not known** — the blocking dialog,
  « Déconnexion » under way, the rejoin gate's way out, the session gate.
  `async_states_pin_test.dart` holds that list, and forbids a hand-written
  « Réessayer » state and the retired titles (« Une erreur est survenue »,
  « Connexion impossible ») and description (« Vérifiez votre connexion et
  réessayez. »).
- **A view says only what its provider holds.** Moving the screens found
  where that was not the truth (hygiene-batch9.md §14): a selection that
  outlived its screen (the next one's first frame showed the last one's
  entity, and its actions), an `error` shared by a load and the writes, an
  `isLoading` shared by two reads, defaults shown as an answer. The rules that
  came out: **a detail's data is keyed to its id**; **a list's error is its
  load's** (`loadError`, `listError`); **a form or a managed list shows only a
  settled read** (`loaded && !isLoading && !loadFailed`) — kept on screen
  through a reload, a form would take the owner's edits back.
- **A list's rows belong to the query on screen** (B20.1, 2026-12-21;
  [admin-salons-list-owner.md](admin-salons-list-owner.md) §2.5). `AdminDataTable`'s
  order of states did not change: rows when there are some; else the skeleton
  while loading; else the error; else the empty state. What changed is what
  the Salons list's store hands it. **When the tab, the search or the page
  changes, the rows are removed** and the skeleton shows: before, the last
  query's rows stayed under the new tab until the answer came, and for ever
  when it failed. **A refresh or a quiet re-read keeps them**, and its failure
  is its own value (`refreshError`), said in a line above the rows that stay —
  the « failed refresh » that `AppAsyncView` keeps content through, now with
  words. **Nothing asked yet is the loading shape** there too: the screen
  passes `isLoading: p.isLoading || !p.hasAnswer`, so a store emptied by the
  session's end never reads « Aucun salon ». « Salons à valider » passes the
  same line since decision 356 (its store already removed its rows on a new
  tab). The line is opt-in because the rule has to hold first: the other
  admin lists still keep old rows under a new tab, and each takes the rule
  in its own round.

---

## 13. Accessibility

Target: **WCAG 2.1 level AA**. This section is the largest gap between what the
old standards *said* ("≥4.5:1 contrast (monochrome passes)") and what the code
does — see §21.

**Reduced motion lives in [§9.1](#91-reduced-motion), and it belongs here too.**
WCAG 2.3.3 is an accessibility criterion, not a styling preference: vestibular
disorders make involuntary movement genuinely nauseating. It is written up with
the motion tokens because that is where the mechanism is, and cross-referenced
here because this is where anyone auditing accessibility will look.

### 13.1 Contrast

Every rule in §3 is **executable**: `test/unit/design_contrast_test.dart` computes
real WCAG relative luminance for every token pair and asserts it against its floor,
using the same `test/support/wcag.dart` the goldens use — so the two can never
disagree about what "passes" means. A token that fails cannot be merged. Prose can
drift; a failing test cannot.

It also pins the two **usages** A1 fixed, because a value can be asserted but a usage
has to be grepped: the ink may never appear as a fill or a stroke (that is how the
brand black silently softens), and `starRating` may only ever colour a star glyph.

### 13.2 Touch targets — ≥48×48

**Every interactive element has a ≥48×48 dp touch target**, regardless of how big
its glyph is (WCAG 2.5.5 / Material's `androidTapTargetGuideline`). Padding
between the glyph and the target edge is free; the target is what the finger gets.

- `IconButton` gives you 48 by default — **don't fight it** with `constraints:` or
  `padding: EdgeInsets.zero`.
- A hand-rolled `GestureDetector`/`InkWell` gives you **nothing**. If you must
  hand-roll, wrap the child in `ConstrainedBox(minWidth: 48, minHeight: 48)` — or
  better, don't hand-roll.
- Targets that are *adjacent* need ≥8px between them, or a fat finger hits the
  wrong one.
- **The admin console runs on `AppTheme.consoleTheme()`** (B0.18): in a desktop
  browser Flutter Web reports the host OS as the platform, and `ThemeData`'s
  desktop defaults — `VisualDensity.compact`, `MaterialTapTargetSize.shrinkWrap`
  — measured every 48dp target at 40. The console theme pins `standard` and
  `padded`; its tap-target tests run on macOS and Windows as well as Android.
- **`leadingWidth: 48` on the app bar is legal, and free** (A15) precisely
    because of the first bullet: a `BackButton` lays out at exactly 48 under
    `MaterialTapTargetSize.padded`, so the theme is asking for the floor rather
    than shaving it, and nothing was ever painted in the other 8. **`titleSpacing:
    0` is a different question and the answer is no** — that gap applies whether
    or not a leading exists, so zeroing it puts a *root* bar's title at x = 0
    against a body that keeps its 16dp gutter. One screen, two gutters.

### 13.3 Text scaling — up to 200%

The OS font-size setting is a **first-class input**, not an edge case. A user who
sets 200% has told the system they cannot read the default; a layout that clips at
150% is unusable for them.

- **Never** `MediaQuery.withNoTextScaling` or a hardcoded `textScaleFactor: 1.0`.
  Disabling scaling to "protect the layout" protects the layout by breaking the
  user.
- **A view that scrolls under a floating action button ends `fabClearance`
  (96 dp) from the bottom** (B7.4, §21 row 80) — or its last line cannot
  scroll clear of the button. One control per action: a floating button and
  an in-page button that push the same route touch at 200 % (row 81).
- **A lone figure with no column to give up — the « Total réalisé » — takes
  the largest headline size in which it stays whole** (Large → Medium →
  Small), still scaled by the user's setting; at the default size nothing
  changes. The one exception to amounts-that-fit's « nothing shrinks »,
  decided by the owner on 2026-10-22 (B7.10).
- **A box that contains text may not have a fixed height.** `SizedBox(height: 50)`
  around a `Text` is a clip waiting to happen — use `minHeight` or let it grow.
- **…and it may not have a fixed width either. Divide the row; don't dimension
  the boxes.** (A11 C3 — this bullet's absence is why `Container(width: 50)`
  around a `TextField` survived every gate this document has. Every rule in
  §13.3 was vertical, so the horizontal twin was true, unwritten and unenforced.)
  `N` items across a row are `N` `Expanded`s under a `Row(spacing: …)` — the gaps
  belong to the parent, **not** as a `margin` on the child, which is spent
  *inside* its own flex slot and silently shrinks the middle items while leaving
  the ends alone. The width then falls out as `(W − 2×padding − (N−1)×gap)/N`,
  which is a property of the layout rather than a coincidence, and cannot
  overflow at any width. Precedents: `otp_code_row.dart`,
  `pro_journal_screen.dart`'s 7 day pills.
- **A `TabBar` whose labels do not fit must not divide the width** — the same
  rule seen from the other side, and the app's worst case of it (A11 C4). A
  non-scrollable bar wraps every tab in `Expanded` (`tabs.dart:1977`) so each
  gets `W/n`, and a `Tab`'s label is `softWrap: false, overflow: fade`
  (`tabs.dart:183`) — hard-coded, no override. **A label too long for its share
  is faded away without throwing**: no overflow, no exception, French copy cut
  off in the product. A10 photographed « Aujourd'hui » truncated on the pro
  earnings screen and 777 tests were silent about it.
  - The fix is **`isScrollable: true` + `tabAlignment: TabAlignment.center`**.
    `center` is the only alignment legal in **both** modes
    (`tabs.dart:1809-1821`), and it degrades correctly — genuinely centred while
    the labels fit, start-anchored and scrolling once they do not.
  - **Never take the M3 default.** For a scrollable bar it is
    `TabAlignment.startOffset` (`tabs.dart:2727`), which spends 52dp on an empty
    leading gutter — 14% of a 360dp screen — and is not accounted for in the
    scroll-centring math (`tabs.dart:1669-1683`), so the selected tab lands 52dp
    off-centre.
  - **`tabAlignment` never goes in `tabBarTheme`.** The assert is evaluated
    per-bar against that bar's own `isScrollable`, so a theme value throws on
    every non-scrollable bar in the app.
  - A bar whose labels **do** fit may keep `fill` — `« Calendrier »/« Liste »`
    does — but that is a measurement, not a default. The width gate is what
    keeps it true.
- **A value the user reads as one token, and a control's label, may not break
  INSIDE a word** (A11 C8). Flutter breaks mid-word whenever the box is narrower
  than the word, and **nothing else in this document or in the gates forbids it**:
  the truncation walk permits wrapping *deliberately* — a heading that wraps to
  two lines is the correct fix — and no overflow ever fires, because wrapping is
  how the layout succeeds. So a date rendered « 13/03/20 » / « 26 » and a call
  button reading « Appel » / « er » both passed 846 tests, and were found by
  looking at the first 200% pictures (§20.1, §21 row 62).
  - **May not break**: a date, a time, a price, a phone number, a reference — and
    **any control's label**, because a button is read as one thing.
    A price is broken when its NUMBER is (« 180 00 » / « 0 FCFA »); the unit
    on the next line is not a break. A phone number stays on one line while
    the screen can give it one — the controls beside it move first.
    Gate: `expectPhoneOnOneLine` (`test/a11y/_a11y.dart`), by name — it reads
    the lines the number is drawn on (`linesOf`) and asks for one, equal to
    the number. `expectNoMidWordBreak` cannot be that gate: a formatted
    number is pairs joined by spaces, so « +225 07 07 » / « 07 07 07 » keeps
    every pair whole and passes it (B20.1,
    `admin_salons_owner_layout_test.dart` shows both verdicts on one number).
  - **A count stays with its noun, and a relative time stays whole**
    (2026-11-29, §21 row 101): « 12 visites », « il y a 25 min ». « 12 » at a
    line's end says nothing, where « 180 000 » reads as money.
    `Formatters.count` and `Formatters.formatRelative` glue them with U+00A0,
    which Roboto draws exactly as wide as a space; a count drawn in a sentence
    goes through `Formatters.count`. `expectKeptTogether` checks it by name: a
    split at a plain space is a legal break, which no token gate can see
    ([app-count-noun-glue.md](app-count-noun-glue.md)).
  - **An e-mail address breaks only at its seams** (2026-11-27, §21 row 99):
    before its « @ », or before a « . » of its name part — « aminata.kone » /
    « @exemple.ci ». At 200 % on 360dp a line holds about 18 characters, fewer
    than most real addresses, so "keep it whole" cannot be the rule.
    `Formatters.breakableEmail` marks the seams with U+200B (a break that draws
    nothing); **never a « . » of the domain**, because the engine fills each
    line greedily and orphans its end (« koffi.yao@gmail » / « .com »). A piece
    longer than a line by itself still breaks inside: past that point no
    layout has more to give. **Measure the domain before saying so**: it is
    one piece, and `@hotmail.com` is 214 dp at 2× in `bodyLarge`. « Équipe »'s
    roster had 192 dp beside an initial avatar, and gave the avatar up
    (row 99, [app-team-email-seams.md](app-team-email-seams.md) §3).
  - **A sentence that names an address gives it a line of its own**
    (`CodeSentTo`: « Entrez le code reçu par e-mail à » / the address, in ink,
    no period drawn; one semantics node reads the whole sentence). Both are
    drawn by `EmailSentence`, which puts the address last or first:
    « Équipe »'s « Révoquer l’accès ? » begins with it. Inline, the
    engine moves a word that fits a line to the next one whole, but starts a
    word that does not fit on the line already begun and cuts it where that
    line ends: « par e-mail à aminata. » / « kone@exemple.ci. ». Gate:
    `expectEmailAddressOnItsOwnLine` (`test/a11y/_a11y.dart`), by name.
  - **May**: a heading, a sentence. **A salon's NAME may not** (A13) — this
    line used to permit it, on the grounds that « Salon Ex/cellence » is "ugly,
    not a defect". A13 decides otherwise and the reason is that a salon's name
    is not decoration: it is what identifies the business a user is about to
    book, and « Salon Ex / cellence » does not identify anything. The same
    reasoning promotes any proper noun that names a thing the user is choosing
    between.
  - And note what the story cards taught (§21 row 62): a title that *looks* like
    a heading may be a **control's label**. `announcement_stories.dart` wraps
    each card in `Semantics(button: true)` + `InkWell`, so the title IS the
    control's accessible name and the first clause above already covered it.
    Ask what the string DOES, not what it looks like.
  - The fix is always **more width**, never a smaller font: a one-word label
    cannot wrap its way out, so the row wraps (`Wrap`) or the bar stacks. A
    text-scale branch is legitimate here and is not a §10 breakpoint — what
    changed is how much room a word needs, not how much room the screen has.
  - Gate: `expectNoMidWordBreak` (`test/a11y/_a11y.dart`) — a paragraph breaks
    inside a word **iff** its box is narrower than its widest word. Applied **by
    name**, because a sweep would red on the headings this rule allows.
- **A flexed label may not be squeezed below a readable prefix** (A12). The
  truncating twin of the mid-word rule: a `Text` inside `Expanded`/`Flexible`
  beside an unflexed sibling spends its **declared** ellipsis on a squeeze it did
  not choose, and a declared ellipsis is exactly what `expectNoUndeclaredTruncation`
  skips. `CompactAppointmentTile` rendered a salon's name as **nothing but an
  ellipsis** — 0 characters in 26.8dp — on two screens that had been width-gate
  subjects since C5, with every assertion green.
  - The floor is **8 characters**, and it is measured rather than chosen: see
    §21 row 69 for the table and the one-character margin it sits in.
  - The fix is more width — flex the sibling, or `Wrap` the row — never a
    smaller font.
  - Gate: `expectNoLegibilityCrush`, applied as a **sweep**, unlike
    `expectNoMidWordBreak`. §13.3 gives that one a role exception (a date may
    not break, a heading may); legibility has none — three characters is
    illegible in a heading too.
  - It measures a label the way the engine draws it: on its `maxLines` lines,
    and on **one line when it has an ellipsis and no `maxLines`**. That last
    is the commonest truncation shape in `lib/` (`Text(overflow: ellipsis)`
    and nothing else), and the gate could not see it until 2026-11-27
    (row 100).
- **The fixed-height rule above is now enforced** (A12), and it had been prose
  since A5. `expectNoVerticalClip` asks the framework's own arithmetic —
  `getMaxIntrinsicHeight(size.width) > size.height` — in one pump. **Vertical
  only**: the horizontal twin is true of almost every sentence on a 360dp phone,
  because wrapping is how the layout succeeds. `childAspectRatio` is separately
  **prohibited** by a source pin, because it freezes tile HEIGHT as a multiple of
  tile WIDTH and width does not move with the font.
- **A constant that gates a text-dependent branch has to move with the text**
  (A12, found on a device *after* the fix it undermined had shipped). It is the
  fixed-box rule one level up: not a fixed size around text, but a fixed
  **threshold** deciding which layout the text gets. `ProviderCard` chose its
  compact design with `maxH < 260` while A12's own `gridHeight` was
  `142 + 68 × scale` — the two cross at **≈1.74×**, above which the card drew
  the full-size image inside a box measured for the compact one and overflowed
  by 55dp on a real phone at ≈1.95×.
  - The fix is to test against **the other layout's own height** rather than a
    number that approximates it, so the two cannot disagree by construction.
  - **A threshold that is a proxy for the rule cannot gate the rule.** The
    repo already had a test for this exact class, and it asserted
    `carouselHeight >= 260` — it guarded the bound dipping *below* the number
    and said nothing about a smaller bound crossing it going *up*. Assert the
    thing itself: which branch the widget actually took.
  - Where the threshold is about **width** (can this cell still name a salon?),
    do not express it as a text scale: the crossing moves with the screen, so a
    scale constant is wrong at some of §10's widths and right at others.
    `ProviderCard.minGridCellWidth` is the shape.
  - **When what must fit is DATA — an amount, a number — measure it**
    ([amounts-that-fit.md](amounts-that-fit.md), §21 row 93).
    `minGridCellWidth` answers for a label known in advance; nobody knows the
    amount in advance. The client card's four tiles went 2 × 2 « above 1.1× »,
    a constant measured on the label « Absences »: at 360dp « 180 000 » needs
    64.7dp of the tile's 60 at 1.1×, and « 1 250 000 » does not fit at the
    default size — both drawn broken inside the number. The rule is now **the
    widest shape in which every value stays whole**:
    - the layout lists its shapes, widest first (client stats 4 → 2 → 1; the
      Pro home's stat cards 2 → 1, all of them together; the visit summary
      2 → 1; the client header's actions beside the number → under it), and
      takes the first whose cell holds every unbreakable token of the strings
      it is about to draw;
    - it asks `TextFit` (`core/utils/text_fit.dart`), which measures the way
      `Text` draws — the `DefaultTextStyle` merge, OS bold text, the spacing
      overrides, the ambient scaler. The app's styles name no font, so a bare
      `TextPainter` measures another face;
    - from a `LayoutBuilder` placed OUTSIDE any `IntrinsicHeight` (it cannot
      answer an intrinsic query), so the shape is decided again when the
      width, the text size or the data changes;
    - **nothing is shrunk, cut or abbreviated** — what gives way is the number
      of columns. Beyond the last shape an amount may break; say where that is
      (nine digits hold at 200 % on 360dp in each surface's widest shape).
  - **A token is what the ENGINE may not break — not what `\s` separates.**
    French groups thousands with U+202F and a no-break space is glue: « 180
    000 » is ONE token. Dart's `\s` matches U+00A0, U+2007 and U+202F, so
    splitting on it turns every amount into three-digit « words »; the guard
    did exactly that and passed a number drawn « 180 00 » / « 0 FCFA ». The
    plain space before the unit is a legal break (« 180 000 » / « FCFA » is a
    price that is whole), and so is a hyphen between letters.
- Text that *can* overflow gets `maxLines` + `TextOverflow.ellipsis`. Today only
  4.8% of `Text` widgets do.
- **An `AppBar` title is the one place in the product that cannot reflow, so it
  is the one place with a length rule** (A15, §21 row 79). Material gives the
  title one line, a fixed height and an ellipsis it never announces — every
  other rule above says "the fix is more width", and a bar has none to give. The
  A14 device run photographed « Dat… », « Tableau de b… » and « Nouveau
  rendez… » on a phone while the whole suite was green.
  - **Budget: 280dp**, which is 360 minus a 48dp leading and 16dp of
    `titleSpacing` on each side (`app_theme.dart` — see §13.2). Material clamps the
    title's own scaling to **1.34×** (`app_bar.dart:44`, applied at `:1092`), so
    the title is measured at 1.34 and not at 2.0.
  - **An action is NOT clamped**, and that is the half the rule almost missed: a
    `TextButton` action label scales by the full system scaler, so « Réinitialiser »
    costs ~182dp at 2× and leaves a four-letter title unable to fit. **On a bar
    with a text action the title is never the defect** — convert the action to
    `IconButton` + `tooltip:` (§13.4 already blesses this, and a tooltip has the
    whole screen, so it can be *clearer* than the label was).
  - **A title may not interpolate data.** « {Salon} — votre planning » has no
    width it can promise: « Salon Excellence » fits and « Institut de Beauté
    Cocody Riviera » does not. Move the datum one line down into the body, where
    it can wrap.
  - The way out, when a title genuinely cannot shorten, is a **declaration**:
    `// clip-ok: <why>` in the ten lines above the bar. Same word, same window
    and same "a reason, always" rule as the web (below) — a marker that governs
    no title is itself an offence.
- Gate: the key screens are pumped at `TextScaler.linear(2.0)` and asserted not to
  overflow — **and across §10's whole compact range**, not at one width
  (`test/a11y/layout_test.dart`). Those subjects are **route-pushed**, because a
  screen pumped as `home:` draws no back button and is measured on a bar 72dp
  wider than the one the product renders. Titles additionally get a corpus run
  over every literal in `lib/` (`test/a11y/a15_titles_test.dart`).

**On the web, the same rule has a different unit and a different number**
([WEB-SYSTEM §9 — Text scale & reflow](WEB-SYSTEM.md#text-scale--reflow-wcag-1410)).
A browser has two independent inputs where the OS has one: a **font-size
preference**, which moves text only, and **page zoom**, which scales the CSS
pixel and therefore the viewport too. So the web standard is **WCAG 1.4.10
Reflow** and it is stated as a width — **320 CSS px** — rather than as a
multiplier, because a multiplier cannot describe zoom. Three differences worth
knowing before porting a rule across:

- **`overflow: visible` does not clip.** A web box paints its excess *outside*
  itself, so the vertical-clip predicate is `overflow-y: hidden|clip`, not
  "content taller than box". Porting this section's twin literally would fire on
  every long page.
- **Declared truncation is still a loss.** Flutter's ellipsis and CSS's are the
  same decision, and 1.4.10 does not care that it was intentional — so the web
  requires a written reason per site (`// clip-ok:`) rather than treating an
  ellipsis as an opt-out. **A15 makes this a convergence rather than a
  divergence**: mobile app-bar titles now use the same marker, the same
  ten-line window and the same orphan rule, because they are the one mobile
  surface where an ellipsis is also unavoidable-by-construction. The rest of
  mobile still treats a declared ellipsis as an opt-out, which is the remaining
  half of the difference.
- **There is no golden harness on the web.** §20.1's "look at the 2× pictures" —
  which is how rows 62 and 69 were found — has no web equivalent; every web
  finding comes from computed geometry.

### 13.4 Semantics (screen readers)

TalkBack and VoiceOver read the **semantics tree**, not the pixels. Today the
three apps contain **zero** `Semantics()` widgets, which means every custom
control is announced as nothing at all.

- **Icon-only controls carry a `tooltip:`** — on `IconButton` this is both the
  long-press hint *and* the screen-reader label. One property, two wins.
- **A custom gesture widget gets a `Semantics(button: true, label: …)`.** A
  `GestureDetector` is invisible to a screen reader without it. Inside an
  `AppCard`, add **`container: true`**: the card is one node, and without it the
  card takes the tap with all its own text, so the whole card reads as a button.
- **A control beside its label is still unnamed** (2026-12-04). A bare `Switch`
  after a `Text` is another node: it says « activé » and never what. Wrap it in
  `Semantics(label: …)` with the same words, or use a `SwitchListTile`.
- **A `Slider` is given a `semanticFormatterCallback`** (2026-12-04). Without one
  it says how far along its track it is, not its value: « 33% » for 30 % on a
  track that runs from 5 to 80. No guideline looks at a slider; a test must read
  its `value`.
- **An image that carries meaning gets a label**; a decorative one is
  `ExcludeSemantics`d so it isn't announced as noise.
- **Group what is read together** (`MergeSemantics`) so a card announces as one
  coherent sentence rather than six disconnected fragments.
- **Announce what changed** (`SemanticsService.announce`) when something happens
  away from focus — a booking confirmed, a filter applied.
- **Titles are headings** (2026-11-11). A route's title — its app bar title, or
  a sheet's title — carries `headingLevel: 1`; a section title inside a screen
  carries `headingLevel: 2`. `header: true` alone makes a heading on **no
  phone**: iOS sets VoiceOver's Header trait from `headingLevel > 0` only since
  Flutter 3.47, Android TalkBack's since 3.38, and neither sends the number on
  (only the web does). So an app bar title is a **`ScreenTitle`**
  (`widgets/common/screen_title.dart`) — `AppBar`'s own `header: true` reaches
  no phone, and on iOS the bar names no route either, which left VoiceOver no
  screen title at all (WCAG 1.3.1, level A; mobile-flutter-3.47-upgrade.md
  §3.1). A page whose bar has no title carries the heading on the title it
  shows (the salon page: the salon's name). Tests assert `headingLevel > 0` on
  the node that carries the text, which is what a phone reads. Gate:
  `test/infra/screen_title_guard_test.dart` (§20). Not yet true everywhere:
  §21 row 98.
- Gate: `meetsGuideline(androidTapTargetGuideline)`, `meetsGuideline(labeledTapTargetGuideline)`
  and `meetsGuideline(textContrastGuideline)` over the top ~10 screens. Flutter
  ships these; we simply have not been calling them.

### 13.5 Focus

Every interactive element shows a visible focus state: `borderFocus`, 2px, 2px
offset (§3.3). Dialogs and sheets take focus on open and **return it on close**.
Order follows reading order.

### 13.6 Color independence

No information is carried by color alone (§3.5): pair it with a glyph, a label, a
numeral or a position. The test is simple — **screenshot it in grayscale; if you
lose information, it's a bug.**

---

## 14. Forms & validation

**Errors belong to fields, not to toasts.**

*Until A7, `AppTextField` exposed `errorText` and exactly **one caller passed
it** — and that caller was unreachable, so the product had **zero** working
field-anchored errors. The de-facto pattern was not, as this section long
claimed, "throw a red snackbar": it was the **silent disabled button** (22
sites), then hand-rolled red `Text` (10), then a toast (4 live, 4 dead). All
three fail the same way — the message doesn't say which field is wrong, and it
disappears, or never appears at all.*

The rules:

1. **The message renders under the field it belongs to** (`errorText`), stays until
   fixed, and is associated with the input for assistive tech.
2. **Validate on submit; re-validate on change once a field has already errored.**
   Never validate a field the user hasn't finished typing into — the form that
   yells "email invalide" at `s@` is hostile.
3. **A snackbar is for the *outcome*** ("Connexion impossible — réessayez"), never
   for a field-level fault.
4. **Say what to do, not what happened.** "Le numéro doit comporter 10 chiffres",
   not "Format invalide".
5. **Disable submit only while submitting**, never as a way of expressing "the form
   is invalid" — a disabled button with no explanation is a dead end.
6. Required vs optional is stated, not implied by an asterisk alone.

**Rule 5's one exception is §15's destructive ladder.** `ConfirmDialog` holds
its confirm disabled until the reason is typed or the confirm word matches —
that is deliberate friction on an irreversible action, not a form judging its
input, and §15 specifies it. A rate limit is the other legitimate disable (a
resend cooldown, an OTP lockout), and it must label itself: « Renvoyer dans
0:24 » says when it reopens. Nothing else may be disabled to mean "invalid".

**Focus follows the first error.** §13.5 covers focus on open and on close and
says nothing about submit — but once rule 5 makes every button tappable, a press
can produce a message the user never sees. A failed submit scrolls the first
errored field into view and focuses it, in the form's **reading order**
(`focusFirstError`, `core/forms/field_errors.dart`).

**A server's refusal goes where its field is, too** (B9.7). Rule 1 does not
stop at the client's own checks: « Code incorrect. » is the code's, so the
e-mail sign-ins put it under the code — one table, `core/forms/sign_in_refusal.dart`,
the app's copy of the web's `lib/auth/otp-failure.ts` (web-client-polish.md
§2.1, Q1). The code's refusals (`otp_invalid`, `invalid_input`, `otp_expired`,
`otp_none`, `otp_locked`) go under the code, `invalid_email` under the e-mail
— **when that field is on screen**; everything else, and an unknown code,
stays the form's. A new code sent drops the last code's fault.

**Three slots, and only three** (A7; the modal half is A6's finding):

| Slot | Widget | Owns |
|---|---|---|
| field fault | `AppTextField.errorText` | "this input is wrong" — persists until fixed |
| form / in-modal outcome | `InlineFeedback` | « Connexion impossible » · anything inside a sheet, where a snackbar is pruned by `ModalBarrier` (§15) |
| screen outcome | `AppSnackBar` | rule 3 — the outcome, never a field fault |

**Flutter has no `aria-describedby`, and the spec should not pretend otherwise.**
Measured in A7: `errorText` is **not** folded into the field's semantics label —
it renders as a **child node** of the field's node, so a screen reader reaches it
immediately *after* the input rather than hearing it *with* the input.
`MergeSemantics` cannot change that (a `TextField`'s node is a semantics
boundary; wrapping one produces a byte-identical tree). So rule 1's "associated"
means **structurally associated and reachable** on this platform — which is what
`test/a11y/field_error_test.dart` holds. Do **not** reach for `SemanticsService`
to close the gap: `supportsAnnounce` is false on Android, where a direct
announcement clears TalkBack's queue (§15, A6).

---

## 15. Feedback & destructive actions

### Snackbars

~~118 `showSnackBar` calls exist; 73 are raw inline `SnackBar(...)`~~ — **A6
closed this**: every snackbar in the product goes through **`AppSnackBar`**,
and the kind is the API (a call site never picks a colour or a duration).

| Kind | Color | Glyph | Duration |
|---|---|---|---|
| success | `success` | `check_circle_outline` | 3s |
| info | `textPrimary` | `info_outline` | 3s |
| error | `error` | `error_outline` | **6s** (an error needs time to read) |
| with action | — | — | **10s** — *when the snackbar is the only route back* |

**The glyph is not decoration (§13.6).** `success` (#2D5016) and `error`
(#8B0000) have relative luminances of 0.072 and 0.062 — screenshot them in
greyscale and the outcome is gone. Colour + glyph is two cues, the same fix
A4b made on the story ring. *(A6 amendment.)*

**The 10s rule is scoped.** §15 originally gave every action-bearing snackbar
10s. But when the SCREEN itself is the undo — the favourite heart is one tap —
ten seconds of occlusion on a routine action is a cost with no benefit. 10s is
for when the bar is the only way back (a deleted photo); otherwise the kind
keeps its own duration. `SnackAction.isOnlyRouteBack` says which.
*(A6 amendment.)* **« Votre session a expiré · Se connecter » has the 10s**
(decision 314, 2026-12-03): it comes without a tap, so it is easily missed, and
most screens it lands on have no « Se connecter » of their own.

**A bar with an action leaves too, unless a screen reader or a switch drives
the phone** (2026-12-03). Since 3.38, Flutter keeps a bar with an action until
it is touched, whatever its `duration`: `SnackBar.persist` defaults to
`action != null`. A6 was built on 3.38.6, so the durations above had never been
true for those bars, and the tests that read the `duration` field stayed green.

- **`AppSnackBar` decides it, not a call site:** `persist` is
  `action != null && MediaQuery.accessibleNavigationOf(…)`, what Flutter itself
  did before 3.38. The phone's setting is read when the bar is shown: VoiceOver
  turned on under a bar does not hold it.
- **Why they leave:** the messenger is the whole app's, so a bar that stays
  covers the foot of every page the person opens next. On a heart, a tap people
  make all day, that is the occlusion the scoped 10s rule already refused.
- **Why they stay for some:** Flutter changed the default for accessibility.
  Someone who swipes or scans through the screen to « Annuler » needs longer
  than 3 or 10s, so there the bar waits, as long as it takes. It can be sent
  away without its action (the `dismiss` semantics action: VoiceOver's escape
  gesture, Android's `ACTION_DISMISS`), and the next message replaces it.
- **Who that is,** read in the engine of 3.47.9: VoiceOver and Switch Control on
  iOS; on Android, any service that reads the screen (TalkBack, Switch Access,
  Voice Access). **Not covered**, because Flutter does not say it: iOS Voice
  Control, and Android's own « time to take action » setting.
- **So an action that leaves is never the last way there.** The app offers the
  same thing again (the heart, « Profil » › « Se connecter », « Confirmer » or
  « Utiliser ma position » touched once more), or the bar is the only way back
  and has 10s (a deleted photo). An action that must not be missed goes on the
  page (§12), not in a bar.
- A bar **without** an action is only to be read or heard: it keeps its duration
  for everyone.

Gates: `test/widget/app_snack_bar_test.dart` looks at the screen just before and
just after each duration, with and without an action;
`test/a11y/feedback_test.dart` turns the phone's setting on.

**A transient message never covers a floating control where the screen has
room** (2026-11-06; BACKLOG 100). In the app, Flutter's `Scaffold` lifts a
floating `SnackBar` above a `FloatingActionButton` (framework behaviour;
UNVERIFIED in this app's screens). On the web, `Toast` measures the page's
marked floating controls and moves clear of them by one fixed rule
([WEB-SYSTEM.md §7](WEB-SYSTEM.md#7-announcements-live-regions);
[web-swiss-salon.md](web-swiss-salon.md) §2.3, not merged).

**Feedback raised while a dialog or sheet is open is NOT a snackbar.**
`ModalBarrier` renders `BlockSemantics(ExcludeSemantics(…))`, so the bar is
pruned from the semantics tree — a screen reader never hears it — and it paints
*under* the scrim (§10). It belongs inside the modal that raised it:
**`InlineFeedback`**, which borrows the same `SnackKind` so feedback speaks one
vocabulary wherever it lands. *(A6 amendment; the mirror of web B5's
`aria-modal` finding.)*

**Announcements: the `SnackBar` is already a live region** (Flutter wraps every
one in `Semantics(liveRegion: true)`), which is the mechanism both platforms
support — and the ONLY one on Android, where `supportsAnnounce` is false and a
direct announcement clears TalkBack's queue. **Do not add `SemanticsService`
beside a snackbar**; A6 deleted the six sites that did. `Helpers.announce`
remains right for genuinely off-focus events that are *not* snackbars (the map
sheet's favourite, pull-to-refresh). *(A6 correction — the pre-A6 register
claimed the opposite.)*

**After an `await`, two things may be gone: the person, and the page.** Salons
share phones, and a person does not wait for the server
([pro-account-scope.md](pro-account-scope.md) §13; the client app:
[consumer-account-scope.md](consumer-account-scope.md) §12).

- **What it came to is said to the person who asked, and to nobody else.** The
  messenger outlives the page, so `mounted` is the wrong guard both ways: it
  silences a person who only went back, and says nothing about who is signed in.
  Read the number before the `await` and ask `someoneElseSince` after it:
  `ProAuthProvider.account` in MyWeli Pro, `AuthProvider.person` in the client
  app. *Not yet true everywhere: §13.7 and §12.8 there list the screens that stay
  silent once left.*
- **In the client app a page outlives its account**: a session the server ended
  leaves the page in place, and the sign-in opens over it. The same person comes
  back to it. Someone else's sign-in closes it (decision 315, §13 there), but only
  as it ends: at the step that asks a new account for its number they are signed
  in already, and `mounted` is true for the next person. So every page that acts
  on an answer asks, whether or not it speaks on the messenger — what it opens (a
  picture, a sheet) included. **And the ordinary case is the same person coming
  back**: what she asked before is still hers.
- **A page or a sheet that closes itself uses `popOwnRoute(context)`**
  (`core/utils/pop_own_route.dart`), never `Navigator.pop`, which closes
  whatever is on top. Left by « Retour » or closed by hand, a page stays
  `mounted` while it slides out — and closed the one under it.
  In the client app a sheet uses `closeOwnSheet(context)`, which also takes it out
  from under a page opened since, and one that holds what a person wrote or paid
  mixes in `CloseForSomeoneElse`: it goes when someone else signs in over it.
- **A button that asked stays busy until what it asked for is over — the page
  gone, not the first answer in.** « Confirmer » was given back while the phone
  registered for its notifications, and a second tap was a second booking
  (consumer-account-scope.md §12.4, 2026-12-03).

### Destructive actions — the confirm ladder

~~Eleven copy-pasted `showDialog<bool>` confirmations exist.~~ — **A6 closed
this** (13 `AlertDialog`s, once the admin's `showReasonDialog` and the caption
prompt were counted). One **`ConfirmDialog`** serves them all, and the friction
is proportional to the damage:

| Damage | Pattern |
|---|---|
| **Reversible** (mark read, remove a favourite) | **Do it immediately, offer Undo** in the snackbar. Don't ask permission for something you can take back — a confirm dialog for a reversible action is a tax on the 99% who meant it. |
| **Hard to undo** (cancel a booking, delete a photo) | `ConfirmDialog` — name the exact thing, state the consequence, and label the button with the **verb** ("Annuler le rendez-vous"), never "OK". |
| **Irreversible + high-value** (delete an account, delete a salon) | `ConfirmDialog` + **type-to-confirm**. |

The destructive button is `error`; the cancel path is the safe default and gets
focus. Never place the destructive action where "OK" usually sits.

**In the console, the irreversible one is an account's erase**
([admin-clients-page-erase.md](admin-clients-page-erase.md) §2.9). It is not a
`ConfirmDialog`, which closes before the answer, but `showAccountEraseDialog`: a
closed list of reasons with none chosen, the case number of the request, the
account's address typed or pasted, and the admin's password again. Its button on
the page is the quiet one (`AppButton(type: text, isDestructive: true)`), so that
the one under the hand can be undone, and it is disabled with the reason written
above it. What stops the erase — bookings to come, an open dispute — is listed
inside the dialog with its links; the console never cancels a booking for it.

**A dialog's icon sits BESIDE its title while the title's longest word fits
there, and ABOVE it when it does not** (B7.2). At 200 % on 360 dp the title
beside its icon had 232 dp and « Abandonne/r », « Déconne/xion » broke inside
the word. The room is measured against the narrowest dialog Flutter draws
(280 dp, title padding scaled 24 → 8 dp) — `AlertDialog` sizes its content
with `IntrinsicWidth`, so a `LayoutBuilder` cannot ask. A title whose word is
wider than the whole dialog is reworded (« Abandonner les modifications ? » →
« Abandonner ? »). `test/a11y/dialog_titles_test.dart` reads every literal
title in `lib/` and draws it at 200 % on 360 dp, with its icon.

**Undo undoes ONE action — it never restores a snapshot.** A6's review caught
the trap: when the service takes a whole collection, the obvious undo is to
capture the list before the delete and PUT it back. That is not undo, it is a
rewind — and everything the user did during the 10-second window is destroyed
by the button whose entire promise is that nothing was lost (a reorder
reverted, a photo uploaded in the meantime deleted for good). Re-insert the one
removed item into the **current** collection instead — **and only while it is still the
collection the item left**: the salon can change during the 10 seconds, and a
whole-list save made from the next salon's list, or from the empty one a switch
leaves, replaces what it names. The same for a confirm dialog and an image
picker, which wait for a person too (2026-12-02,
[pro-account-scope.md](pro-account-scope.md) §13.4). And an undo that fails
must say so: the restore's result is feedback, never a discarded `Future`.

**A dialog `scrollable: true`.** A consequence sentence plus a type-to-confirm
field overflows its own box at 200 % text (§13.1) — measured at 4px on a
400×700 surface — and paints the message over the buttons; a keyboard rising
under a field does the same.

---

## 16. Iconography

Material Icons, **outlined** style, at the five sizes in §7. Filled variants are
reserved for the **selected/active** state (`star_border` → `star`,
`favorite_border` → `favorite`) — which is also what makes those states survive
grayscale (§13.6). One concept, one icon, product-wide.

---

## 17. Content & microcopy

**The brand is written `MyWeli`** — capital M, capital W, everywhere a human reads
it: labels, body copy, notification channels, legal documents, store listings.
Not `Myweli`, not `MYWELI`, not `myweli`. Identifiers in code (`MyweliMonthGrid`)
and infrastructure keys (`myweli_default`, `myweli-uploads`) are exempt — they are
not read as the brand. §21 row 89 is what happens without this line.

- **French, everywhere** — labels, errors, empty states, buttons. Vouvoiement
  ("Réservez", "Votre rendez-vous"). Warm and plain, never cute; never
  technical.
- **FCFA, phone, duration, date** via `core/utils/` formatters — never
  hand-formatted.
- **Buttons are verbs** that name the outcome ("Réserver", "Confirmer le
  paiement"), not "OK" / "Soumettre".
- **The error formula: what happened → why → what to do.** "Paiement non confirmé
  — le justificatif n'a pas été reçu. Renvoyez la capture d'écran."
- **Never blame the user**, never show them an error code alone.
- **Two sentences for « it failed », and one for « nobody knows »** (docs/design/app-failure-messages.md §8,
  network-time-limits.md §4.2):
  **« Pas de connexion. Réessayez. »** when *nothing answered* — app
  `kNoConnectionMessage`, web `NO_CONNECTION_MESSAGE`, the code `network`;
  **« Une erreur est survenue. Réessayez. »** for an answer that cannot be read,
  a refusal whose code has no words of its own, or an exception — app
  `kGenericErrorMessage`, web `GENERIC_ERROR_MESSAGE`;
  **« Pas de réponse. C’est peut-être enregistré : vérifiez avant de réessayer. »** for a
  save the app gave up waiting for, without a key to repeat it safely — app
  `kMaybeSavedMessage`, still the code `network`. A refusal whose code has
  its own sentence keeps it. **Never** an exception's text (« FormatException… »),
  **never** « Erreur » alone, **never** the server's own `message`, and no third
  offline sentence (« Connexion au serveur impossible » is retired). The app's
  pins (`test/unit/failure_messages_pin_test.dart`) read the whole tree.
- **French is ~20% longer than English** — every label must survive expansion *and*
  200% text scale (§13.3). Design for the long string, not the demo one.

### 17.1 Typography — one spelling per character

Added in **A9**, because until then this section had **no typography rule at
all** and §20 had no row for §17 — the only substantive section with neither,
which is exactly why the copy drifted into two spellings of the same word.

| Rule | Write | Never |
|---|---|---|
| Ellipsis | `…` (U+2026) | `...` |
| Apostrophe | `’` (U+2019) | `'` (U+0027) |
| Plural (A13) | « 1 prestation » · « 2 prestations » — `Formatters.count` | « 1 prestation(s) » |

**The plural rule passes this section's own test**, which is why it is here and
not in a style guide: A9 added the two rules above because *the app contradicted
itself*, and explicitly declined to invent conventions that were merely absent.
`(s)` is the first kind — the app rendered it in **7** places against **17**
correct plurals. And it is not a preference: the parenthetical is an English
habit that French does not use.

`Formatters.count(n, one, other)` asks CLDR through `Intl.plural`, which matters
for one value: **French puts 0 in the SINGULAR.** That is the only place the four
idioms the app had grown — `== 1`, `<= 1`, `> 1`, and a hard-coded plural —
disagree, which is exactly why they coexisted unnoticed. The helper passes
`locale: kAppLocale` explicitly, because `Intl.getCurrentLocale()` falls back to
`en_US` and English differs from French **only at n = 0**.

**`invité(e)` is deliberately not covered.** It is gender, not count; a French
administrative habit rather than an English one; and a live test asserts it. It
is the guillemets case — absent-not-contradictory — and is left as its own
decision.

Measured at A9's base: `…` 10 sites vs `...` 5, and `’` 56 lines vs `\'` 90 —
including `Chargement...` in `availability_screen` beside `Chargement…` in
`BrandLoader`. **The same word, two spellings, one app.** Pinned in §20.

**What is deliberately NOT a rule here**, so nobody adds it later as an
oversight-correction: **guillemets « »** and the **narrow no-break space** before
`! ? : ;`. Both are correct French typography and both are *absent* rather than
inconsistent — 0 NBSP in 85 eligible sites, and guillemets in ~5 strings against
138 in doc comments. A9 fixed what the app contradicted itself about; inventing a
convention across 85 invisible characters is a different decision, and should be
taken as one.

### 17.2 A salon with no name (B9.10)

An erased salon, or one not loaded yet, has one set of words, the same on both
surfaces (`core/constants/unnamed_salon.dart`, `web/lib/salon-name.ts`):

| Where | Word |
|---|---|
| A title — a card's or a row's name, a heading, « Rendez-vous — Salon » | **« Salon »** |
| A client's sentence, or an invitation's | **« le salon »** (« Le salon » to open one) |
| A sentence about the Pro session's own salon | **« votre salon »** |
| The Collaborateur's « Aujourd'hui » title | **« Votre planning »** (« {salon} — votre planning » when named) |

Never an empty string — `?? 'Salon'` let `''` through as an empty title — and
never « MyWeli ». A sentence that only addresses the salon by name drops it
rather than say « Bienvenue, votre salon »; a lost salon with no name is the
`not_a_member` sentence, « Votre accès à ce salon a été retiré. ». Pinned on both
surfaces: a fallback literal outside the constants fails `unnamed_salon_test.dart`
and `unnamed-salon.test.ts`. There were five forms: « Salon », « le salon »,
« votre salon », « ce salon », « MyWeli », and the empty one.

---

## 18. Market data & salon time

*(Carried forward unchanged — this rule predates the design system and outranks
it.)*

Market-specific facts — communes/localities, Mobile Money operators, currency,
timezone, phone prefixes and national number lengths — live **only** in their
seams (`core/constants/communes.dart`, `core/utils/mobile_money.dart`,
`core/utils/formatters.dart`, `core/utils/salon_time.dart`,
`core/utils/phone_numbering.dart`). Displayed times and day boundaries are
**salon time**, never the device's
([modules/multi-pays.md](../modules/multi-pays.md) §3/§9). Hardcoding a market
fact in a widget fails review **even when it works for Côte d'Ivoire** — it is
grep-pinned by `salon_time_pin_test.dart` (time, localities) and
`phone_numbering_pin_test.dart` (phone lengths).

**The seam list above is closed and enumerated: an unlisted seam is itself a §18
violation.** Two were added after the rule was written, each in its own slice:
`core/utils/app_clock.dart` (A10, below) and `core/utils/phone_numbering.dart`
(phone-national-length, after it). A10's gap is worth naming, because
the rule read for two years as though it were already covered. §18 governs which
**zone** a time renders in. It never owned which **instant** "now" is — and an
unfreezable "now" on a render path is a screen that cannot be photographed
(§20.1). So:

- **`core/utils/app_clock.dart` is the only legal source of the current
  instant.** `AppClock.now()`; for anything a user sees, prefer the
  `salon_time.dart` helper that wraps it. A direct `DateTime.now()` in `lib/`
  fails `salon_time_pin_test.dart` unless it is on the declared exemption list,
  and each exemption is a claim — *this read never reaches a pixel* — that has to
  survive review.
- **Day, week and month boundaries come from `salonDayBoundsUtc()` /
  `salonWallClockToUtc()`, never from `DateTime(y, m, d)`.** Local midnight is
  the device's, and it is invisible in Abidjan — UTC+0 makes the two agree — and
  wrong in every other wave. A10 found five of these in one function.
- **A test that freezes the clock builds its fixtures from the frozen instant.**
  Mixing a freeze with a wall-clock fixture decouples two clocks that used to
  agree, and the symptom is a wrong *number* — « 12 jours » where the trial says
  14 — not a crash. Pinned; `test/support/frozen_clock.dart` is the entry point,
  and it re-seeds `MockData` so a freeze cannot be half-applied.

**`core/utils/phone_numbering.dart` is the only home of a national number
length** ([phone-national-length.md](phone-national-length.md)). « +225 → 10
chiffres » is a market fact like a commune: `kNationalNumberLength`, keyed by
the calling code without `+` — the same key and value as the server's
`backend/lib/src/localities/phone_numbering.dart`, and
`phone_numbering_pin_test.dart` reads that file and holds the two equal.
`Validators.phoneNumber` reads the table (and builds its « Le numéro doit
comporter 10 chiffres après +225. » from it); a calling code with no row gets
the generic E.164 rule. The same test greps `lib/`, outside this seam and
`formatters.dart` (whose display grouping still knows the pre-2021 8-digit
form, for numbers already stored), for the current length written as a rule —
`{10}`, `.length ==/!= 10`, « 10 chiffres », a `'225': 10` row — the pin that
`Validators.localPhoneNumber`, a « 10 chiffres » rule in `validators.dart`
with no caller, would have failed — and for any length compared on a line that
names the calling code (`startsWith('+225') && cleaned.length == 12`, the
8-digit mask that [phone-leftovers.md](phone-leftovers.md) §5 made generic). It
does not see a length on a line without `225`, nor a quantifier other than
`{10}`.

---

## 19. Sanctioned exceptions

Deliberate, bounded, **not** debt:

- **Service-category accents** — color genuinely aids wayfinding on the map and the
  category chips, so the muted/earthy palette in §3.6 is an explicit exception to
  monochrome. **Always via `categoryColor()`.**
- **Story scrims** — the black→transparent gradient in `story_viewer` /
  `announcement_stories` is a neutral readability overlay; a literal alpha-black is
  acceptable there.
- **Brand black** — the logo, the `BrandLoader` and the app icon stay `#000000`
  (§1). They are brand assets, not ink.
- **`Colors.transparent`** and alpha-black/white **for scrims and overlays only**.
- **The admin console's remote images** — the KYC documents, the deposit
  proofs and B0.18's salon photos (« Salons à valider ») — are drawn by
  `AdminRemoteImage` (§11.2), not `TimedCachedImage` (§11.1). R2 sends
  `admin.myweli.com` no CORS header on any bucket (the public one answers its
  preflight 403 with no `Access-Control-Allow-Origin`, the private ones allow
  it no GET; probed 2026-11-12), so Flutter Web cannot fetch the bytes there;
  the widget has the browser draw a plain `<img>`, which needs none. **One
  widget for the whole console, not one per screen**: the salon photos had
  their own `Image.network(prefer)` until #777 was rebased onto them, and
  `test/infra/admin_remote_images_guard_test.dart` now fails on any other way
  to draw a network image in a file `lib/main_admin.dart` imports.
  Placeholders and failure states stay tokens
  ([admin-remote-images.md](admin-remote-images.md),
  [salon-go-live-approval.md](salon-go-live-approval.md) §4.4).

Everything else: no `Color(0x…)`, no named `Colors.<hue>`, no raw `fontSize:`.

---

## 20. Enforcement

Rules that aren't executed rot. Each rule in this document maps to a gate:

| Rule | Gate |
|---|---|
| Contrast (§3, §13.1) | **`test/unit/design_contrast_test.dart`** — real WCAG math per token pair, + grep-pins on the ink/brand split and gold-as-state |
| No literals (§4, §5, §6, §7) | **`test/unit/design_system_pin_test.dart`** — sweep-as-test: no raw spacing (§5), radius (§6), type (§4), or icon-size (§7) literal survives. Excludes `core/theme/` (token defs) + the flag-hidden `features/` (§22); a `// ds-ignore` line is a declared fixed-dimension exception. **A11 C3 added the sixth rule and withdrew the word "complete"**: the sweep scanned `SizedBox(…)` and `EdgeInsets.*` and had never looked at **`spacing:`/`runSpacing:`** — which `Wrap` has always had and `Flex` gained in 3.27 — so a gap written that way was invisible. It went red at **21** across 11 files; nineteen were already the token's value, and two were `spacing: 10` (booking hub) and `spacing: 6` (appointment card), both off the 8pt grid §5 declares mandatory. Two known limits, recorded rather than papered over: ~~the sweep reads comments as code~~ — **fixed in C5** after it happened twice in three commits (a docstring quoting §13.3's example, then one naming the literal it had just deleted): a line that is *entirely* a comment is now skipped. An end-of-line `// …` is deliberately not, because truncating at the first `//` would also cut a line containing a URL, and a *sized container* is deliberately out of scope, which is exactly how `Container(width: 50, height: 64)` survived — that one is now §13.3's job, not the pin's |
| Tap targets + labels (§13.2, §13.4) | **`test/a11y/`** — **complete**: `meetsGuideline(androidTapTargetGuideline)` (A4a) + `labeledTapTargetGuideline` (A4b) + `textContrastGuideline` (A4c), all live over the key components. **Labels, on every screen a test draws (2026-12-04):** `pumpAtWidth` itself runs `labeledTapTargetGuideline`, so a new subject is covered by being drawn. It sees only a tap with **no** name: not a wrong one, not a slider, and not a tap a card took with its own text. `control_names_test.dart` holds the words |
| Text scale (§13.3) | **`test/a11y/text_scale_test.dart`** — the key components pumped at `TextScaler.linear(2.0)`. **Three** assertions, because each of the first two passed against a real bug: `takeException()` is null (nothing *overflows*); **and** `expectGrowsWithTextScale` (the height actually grew — a fixed bound doesn't overflow, it **clips silently**); **and**, for any *computed* bound, that it still covers the widget's real content at **0.82× → 2×** and doesn't over-provision. Pump the widget **as it ships** — bounded, and in the variant that breaks: unbounded, nothing can overflow and the gate is vacuous |
| **Forms & validation (§14)** | **`test/unit/field_errors_test.dart`** (rule 2's state machine, incl. the merge case web's review had to fix) + **`test/unit/validators_test.dart`** (one rule per concept) + **`test/a11y/field_error_test.dart`** (unclipped at 200 %, grows its field, reachable in the field's semantics) + two pins in `design_system_pin_test.dart` — no `validator:`, one e-mail definition. **The rule a regex cannot express — "a field fault is never a bar" — is held behaviourally on SIX named funnels**, each asserting: submit invalid → the message renders *under the field* · **no `SnackBar` in the tree** · the flow does not advance · fixing it clears the message without a second submit. Those funnels are `login_screen` · `pro_register_screen` · `pro_salon_profile_screen` · `deposit_settings_screen` · `client_list_screen`'s add-client sheet · `invite_member_sheet` (gated since A6-era A7④a) — chosen because each is a defect A7 actually shipped. **A seventh, `client_detail_screen`'s tag sheet, sat OUTSIDE this arithmetic until B9.7**: it held a bare `String? _tagError`, no validator map; it is on `FieldErrors` now — see row 32. Two of them are **lockout regressions**: load the stored value and save without editing, which is the assertion that catches "the app cannot save data it just loaded". Every one was mutation-proven red before it was trusted. **Coverage is 15 of the 17 screens on `FieldErrors` since B9.7** (the notes, the admin and Pro sign-ins, the staff and service forms joined) — the two left are the client phone sign-in and its code screen, unrouted until SMS returns; see §21 row 32. A7 first claimed this row when one such test existed; the count is now named rather than implied. |
| **Motion (§9, §9.1)** | **5 pins** in `design_system_pin_test.dart` — no `Duration(milliseconds:` and no `Curves.` under `screens/`+`widgets/` (red at **10 · 7**), plus a guard that the scan sees >100 files so an empty sweep can't read as a clean one — **and** `test/a11y/motion_test.dart`: the loader animates with motion on (the control), stops under the flag, stops on the **iOS flag alone**, stops when the flag is raised **mid-session**, stops with **no scope above it**, carries a `Semantics` label in both modes with exactly ONE node saying it, shows the **static mark** rather than a blank frozen Lottie, and unregisters its binding observer on dispose. Every app root is source-pinned to install `ReduceMotionObserver` (globbed, not listed). Three more pins close holes the review found rather than defects it saw, and are at **zero** with no measured red: no hand-rolled easing shape (`Cubic`, `SawTooth`, `Threshold`, `FlippedCurve`, `CatmullRom`, `Elastic*Curve` — `Curves.` is the idiom, not the language), no `duration:` in **seconds**, and `core/router/` in scope because that is where a full-screen transition belongs even though none lives there today. Values are pinned three ways — §9's table ↔ `AppMotion` ↔ `tokens.ts` — by `web/tests/tokens.mirror.test.ts`, **including the Curve column**, which the first version compared against a literal in the test file and therefore pinned against itself. **17 assertions, 20 mutations each watched fail.** The gates that matter most are the ones added *after* the review: the story reel's page position (two-legged — "jumps for nobody" and "jumps for everybody" both go red), the splash's pinned frame **and its 3800ms hold**, and the caption's bound in both directions at 2× text. **What is NOT gated: the story reel's 6 s dwell** — two attempts to reproduce it both came back green, so it is an open question, not a fix (see `mobile-a8-motion.md`). |
| **Language & typography (§17, §17.1)** | **§17's first gate**, and the reason it drifted: it was the only substantive section with none. `test/unit/french_test.dart` — the app resolves French localizations on **three independent mechanisms** (`GlobalMaterialLocalizations`, `GlobalCupertinoLocalizations`, `Intl.defaultLocale`), each asserted separately because any one can be right while the others are broken; a typed date reads as `dd/MM/yyyy`; the calendar starts Monday; the time picker gives a 24h dial with the device toggle off; every `MaterialApp` in `lib/` **and `test/support/`** declares the delegates (globbed, not listed). `test/unit/status_labels_test.dart` — no status renders English on any surface, `NO_SHOW`/`noShow`/`no-show` normalise to one label, an unknown status renders « — » and never the wire value, and no screen keeps its own vocabulary. Plus **3** pins in `design_system_pin_test.dart` for §17.1 (`…`, `’`, and A13's `(s)` — the parenthetical plural) — the escaped apostrophe scanned at **line** level because a literal parser cannot see inside an interpolation, which is a hole a failing test found while the pin was green. |
| **Width (§10) — the compact RANGE** | **`test/a11y/layout_test.dart`** (A11 C2) — §10 *used to* define `compact` as everything **under 600dp with no floor** — C6 gave it the 360 floor it now carries — and every rendering test in the repo measured one point in it: `kGoldenPhone`, 390. The gate pumps **9 subjects × {360, 375, 390} × {1×, 2×}** — 360 being the modal Android device in CI, 375 every small iPhone — and asserts three things, because the first two each pass against a real defect: `takeException()` is null (nothing **overflows**); **and** `expectNoUndeclaredTruncation` (no text is **clipped** — a `Tab` is `softWrap: false, overflow: fade`, so it truncates French copy without throwing, which is why A10's earnings photograph showed a cut-off « Aujourd'hui » that 777 tests were silent about); **and** that the screen rendered its **content** — two subjects reach an empty state by default and would measure the padding around « Aucun rendez-vous ». **Two harness rules are load-bearing and were each verified rather than reasoned.** ① The width loop must sit **outside** `testWidgets`: `_overflowReportNeeded` latches once per render object, and the collapsed shape reports the OTP overflow at 360 and **nothing at 375 while it is still broken**. ② The suite must `loadRealFonts()` — with none loaded, `flutter_test` draws every glyph as a square of the font size, and the gate's first run condemned « Semaine », « À venir » and « Annulés » as clipped, all three measuring **98.7dp to a tenth of a pixel** against Roboto's 55.3 / 44.1 / 51.4. `pumpAtWidth` now pins the font and refuses to run without it. Plus **`test/a11y/content_width_test.dart`** (C6) for §10's other half — the 720 cap measured at 1024, 720 and 390, its gutters, its effect on a SnackBar, and **two source pins**: every phone root installs `ContentWidthCap`, and `main_admin.dart` does not. Those pins exist because **no test in this repo renders an app root**, so the cap is invisible to every other assertion. **GREEN at 55 of 55** as of C5 — 27 red after C2, then C3 closed the OTP row (8), C4 the tab bars (15), and C5 the headings. C5 also added a ninth subject (`ProviderDetailScreen`) and three assertions the walk could not make, which took the count 4 → 7 before it went to 0; see `mobile-a11-width.md` §3.1 for the measurement table |
| Visual regression | **Goldens** — `test/golden/`, see below |
| Market data (§18) | `salon_time_pin_test.dart` |
| **Titles are headings (§13.4)** | **`test/infra/screen_title_guard_test.dart`** — every `AppBar(` and `SliverAppBar(` under `lib/`, comments stripped and read to its balanced parenthesis (a line regex misses the split ones), must title itself with a `ScreenTitle`; a title-less bar only where listed, with where its heading lives instead; it asserts it saw ≥60 titled bars, so an empty sweep cannot pass. Behind it, `screen_title_test.dart` and one test per explicit heading assert `headingLevel` on the text's own node |
| **The clock (§18, §20.1)** | **`test/unit/salon_time_pin_test.dart`**, three pins in the same file as §18's firewall because they are the same rule — the zone half and the instant half. No `DateTime.now()` in `lib/` outside `core/utils/app_clock.dart`, with **seven** declared exemptions each carrying its argument for why that read never reaches a pixel; none under `test/golden/`, because a golden built from the wall clock is a picture of the day it was taken; and **no file that both freezes the clock and reads the wall clock** — the one that matters, because a blanket ban across `test/` would have hit 38 legitimate relative fixtures while the actual hazard is the *mix*: 12 subscription fixtures compared against a `SalonSubscription` that now reads the seam, decoupling silently the day one of them gains a freeze, and reporting « 12 jours » where the trial says 14. A fourth assertion guards against a **vacuous sweep** — `listSync` throws on a missing root but not on one that yields nothing, and the first draft of that guard was itself red, having asserted 300 files where there are 292. Plus **`test/unit/clock_test.dart`**: the seam defaults to the wall clock (the control, without which every other assertion would pass on a seam returning a constant), it freezes and restores, the journal strip renders the frozen week and a *different* frozen week gives a different one, and `getDashboardStats` buckets by the frozen month. **4 mutations, each watched fail.** |
| Everything | `flutter analyze --fatal-infos` = 0 |

The manual sweep (must not grow; ideally → 0), from `mobile/`:

```bash
grep -rn  --include='*.dart' "Color(0x" lib | grep -v lib/core/theme/
grep -rEn --include='*.dart' "Colors\.(red|green|blue|orange|grey|gray|amber|purple|teal|pink|yellow|indigo|cyan|brown)" lib | grep -v lib/core/theme/
grep -rn  --include='*.dart' "fontSize:" lib | grep -v lib/core/theme/
```

### 20.1 Goldens — the eye

`mobile/test/golden/` holds **34** goldens, and they are the **only** thing in the
repo that renders the real design system: not one of the 34 widget tests passes
`theme:`, so the whole suite would stay green while the product restyled
underneath it (until the `pumpApp()` migration, A3b).

- **The token catalogue** (`tokens_*`, `components_*`) — every colour with its
  measured ratio, the whole type scale, the buttons, the text field in all five
  states, status/chips/cards/rating, `AdminDataTable`'s four states, and the
  **themed Material components** (`components_material` / `components_dialog` — the
  proof A3 de-purpled the chips/switch/checkbox/slider/tabs/icons and the dialog).
  A token or theme change lights these up immediately.
- **Real screens** (`consumer_*`, `pro_*`) — because a token can be right in the
  catalogue and still wreck a page.
- **A rendering CONDITION** (`*_w360`, `*_w360_x2`) — seven baselines: five
  added by A11 C7, a sixth (`pro_login_w360_x2`) by C8, and a seventh
  (`pro_dashboard_w360_x2`) by A12 — added precisely because regenerating every
  baseline after the dashboard fixes moved **nothing**. The first whose reason for
  existing is not their subject but the
  **surface they are rendered on**. Everything else here is 390 × 1×, which is
  one point in §10's `compact` range and the OS default. The floor is 360, and
  200% text is a first-class input (§13.3) — so a picture at 390 × 1× is blind
  to an entire class of defect **by construction**. Concretely: four of A11's
  fixes are the identity at 1×, and `tabAlignment` reddens *nothing* in
  `flutter test`. Not a survey of widths; the floor, once. Suffix them `_w360`
  and `_w360_x2` — the first *condition* suffixes in a set of content ones
  (`_all`, `_day`, `_success`), which is an honest signal that they differ in
  kind.

**Goldens are authored on Linux, and only on Linux.** Flutter rasterizes glyphs
through CoreText on macOS and FreeType on Linux — same font, same Skia, different
pixels — so a Mac-authored golden fails in CI on every PR, forever. CI (ubuntu,
Flutter 3.47.9) therefore *is* the authority: the goldens run inside the existing
blocking `analyze-and-test` job. Everywhere else they **skip with a reason**, so
`flutter test` on a Mac says so out loud instead of failing mysteriously.

```bash
./tool/update_goldens.sh          # regenerate in the pinned Linux image (Docker)
./tool/update_goldens.sh <name>   # …just the ones matching a name
```

No Docker? Run the **“Goldens — regenerate”** workflow from the Actions tab and
download the `goldens` artifact. Either way: **review every changed PNG before
committing.** A wrong baseline is worse than none, because every later PR is then
diffed against a lie. When a golden fails in CI, the diff images are uploaded as
the `golden-failures` artifact — a golden failure is a picture, and you should
look at it.

**No fonts are vendored.** The harness loads Roboto and MaterialIcons out of the
SDK's own cache (`$FLUTTER_ROOT/bin/cache/artifacts/material_fonts/`), and CI pins
the same SDK — so the bytes are identical on both sides, nothing is committed, and
it cannot drift. Roboto is also Android's system font, our primary target.

**One thing a golden cannot pin** — **half a thing, since A8 and A10 closed the
rest**:
- **The brand loader, animating.** With motion on, `BrandLoader` is an
  infinitely-repeating Lottie and any golden of it is a picture of an arbitrary
  frame. **Its reduced-motion state is now pinned** (`components_loader_reduced_motion`)
  because it is a still brand mark by design — and taking that picture is what
  found the bug: the first version froze the Lottie with `animate: false`, which
  stops the ticker and renders **frame 0**, an empty canvas. The property
  assertion passed; the pixels were blank. The other static loading states we
  pin are `AdminDataTable`'s skeleton and, since B9.8, the whole skeleton set
  (`components_async_skeletons`) — still, so a picture is exact.
~~**Anything that reads the wall clock.**~~ **Closed by A10.**
`core/utils/app_clock.dart` is a function pointer every render-path clock read
goes through, so a test can freeze it and the picture stops being "a photograph
of the day it was taken". **Four** baselines that could not exist now do —
`pro_dashboard`, `pro_journal`, `pro_journal_day`, `pro_earnings` — and the two
consumer screens that were stable **by luck** are now frozen too.

*(The first version of this passage said "six baselines that could not exist",
counting two that have existed since PR-0.5, and called the consumer pair
"stable by construction" when `consumer_screens_golden_test.dart` did not call
`freezeClock` at all. That made the two-instant proof **vacuous** for them — a
file that never reads `kFixedNow` cannot change when `kFixedNow` moves, so their
byte-identity proved nothing, which is the exact failure this section warns about
one paragraph later. Both golden files now freeze **before** their services are
constructed: several mocks seed clock-relative data in instance-field
initialisers, and the locator's fields are `late final`, assignable once, so a
later `setUp` cannot replace them.)*

**The proof is a re-run, not an argument.** Every baseline was generated twice,
under two frozen instants eighteen months apart (11 Mar 2026 and 22 Sep 2027).
**23 of 26 are byte-identical**, and C7's five were put through the same two instants: `pro_reviews_w360` identical (its `Review` fixtures carry absolute dates), the other four **differ**, in the appointment dates they print from `AppClock.now()` seeds — where identity would have been the bug, which is what proves no hidden wall-clock read
leaks in. The three that differ — `pro_journal`, `pro_journal_day`, `pro_team` —
differ *only* in rendered dates and in a roster ordered by `invitedAt`, and an
identical result there would have been the bug: it would mean the screen ignored
the freeze. Regenerate a clock-bearing golden and you must be able to name which
of the two it is.

**And identity is only half a proof.** `pro_dashboard` was byte-identical across
both of those instants because both sit mid-month — an *unfrozen* dashboard shot
twice the same afternoon would have matched too. A third run frozen on a month
edge (30 Sep 2027) moves it: « Ce mois » goes 5 000 FCFA → 0, which is exactly
the flake row 23 named. So: identity proves absence of leakage only for a screen
that renders nothing clock-derived; for one that does, **sensitivity must be
shown by a freeze that changes the value.**

**A golden photographs the end state, not the tween.** A8 changed six animation
durations and expected `consumer_booking_hub` and `consumer_provider_detail` to
move; **not one byte changed**. Worth knowing before a future slice budgets time
for a golden review it does not need — and worth knowing as a limit: no golden
can catch a duration regression.

---

## 21. The known-violations register

**The audit, as a work list.** Every row is a real, counted defect in the code as
of 2026-07-14. Each burn-down PR drives its row to **0** and shrinks the pin
test's allowlist. This table is the honest answer to "does the product follow its
own design system?" — today, mostly not.

| # | Rule | Violations | Worst instance | Slice |
|---|---|---|---|---|
| 1 | `textTertiary` ≥ 4.5:1 (§3.2) | ~~202~~ → **0** | was 3.22:1 on every input hint and the 11px nav label; now **4.76:1** | ✅ **A1** |
| 2 | Control borders ≥ 3:1 (§3.3) | ~~every input~~ → **0** | every field was outlined at **1.44:1**; the worst was a *tappable* journal tile on `divider` at **1.24:1**. Now `borderStrong` (3.22:1) on ~30 form controls + selection states — and *not* on content-identified cards, which would have boxed the product for no gain | ✅ **A1** |
| 3 | Ink ≠ brand black (§1) | ~~130~~ → **0** | `textPrimary` is `#1A1A1A`; `primary` stays `#000000`. Exactly ONE site had the brand black wearing the ink token (a `CircleAvatar` fill) — now grep-pinned so it can't come back | ✅ **A1** |
| 3b | Gold carries state at ≥3:1 (§3.5) | ~~3~~ → **0** | the unseen-story ring was a **1.62:1** stroke — a state indicator you could not see. Gold-as-state → `gold`; the 12 real star glyphs keep `starRating`. **A1 measured only 3 surfaces** (its contrast test wrongly called `background` the worst case) and gold slipped through at **2.98:1 on `surfaceVariant`** — the darker 4th surface; caught web-side (WEB-SYSTEM §15 row 23), fixed here: `#B8860B`→**`#B5830A`** clears 3:1 on all four (worst is surfaceVariant, 3.10), and the test now measures surfaceVariant too. The register got more honest, not just shorter | ✅ **A1** (+ surfaceVariant follow-through) |
| 4 | Spacing on-grid (§5) | ~~128~~ → **0** | the register **under-counted**: it missed the pixel-identical on-grid literals, so the true in-scope set was **~488** raw spacing literals. `12`×76 → the new `spacingSM`; ~90 off-grid (`2/6/10/14/20/28/…`) resolved to the nearest token (tie → up); the rest are exact-value swaps. One fixed clearance keeps its literal under `// ds-ignore`. Pinned by `design_system_pin_test.dart` | ✅ **A2** |
| 5 | Radius tokens (§6) | ~~23~~ → **0** | `999`×21 → `radiusPill`; `16`/`24` → `radiusXL`/`radiusXXL`; `7`/`2` → nearest. Pinned | ✅ **A2** |
| 6 | Type scale ≥ 11px (§4) | ~~9~~ → **0** | the six `fontSize: 10` labels → `labelSmall` (11, the floor); the photo counter → `bodyMedium`; the two OTP boxes drop the magic `26` → `headlineMedium`. Pinned | ✅ **A2b** |
| 7 | Icon-size tokens (§7) | ~~19 distinct values~~ → **0** | 146 `size:` sites snapped to the 5 `AppTheme.icon*` (nearest; ties → up — `18`→20, `48`→64 = the empty-state glyph, §7). Pinned | ✅ **A2b** |
| 8 | Motion tokens (§9) | ~~12 distinct durations, 0 constants~~ → **0** | **both figures were wrong, and in opposite directions.** The 12 counted `Duration(milliseconds:)` literals **app-wide, blind to category** — mock latency, OTP cooldowns and a search debounce among them — while missing motion written any other way. "0 constants" was simply false: nine named `Duration` constants existed. Measured in scope (`screens/` + `widgets/`): **7 motion sites, 6 distinct values** — 350 · 240 · 220 · 200 ×2 · 180 · **1500**. All → `AppMotion` (§9's five), nearest token, ties faster. The 1500 was a pro-splash logo fade sitting 3.75× over §9's own ceiling; it also faded a logo **in** on `Curves.easeIn`, an inversion of the rule §9 states in prose — which is why the curve pairing is now pinned in the mirror test, not just written down. Three literals stay with a `// ds-ignore` and a reason: two content timers and a debounce, none of which §9's 50–400ms ladder could name. **The pin design the plan called for had to be thrown away**: argument-position (`duration:` + `Duration(` on one line) measured 8/8 before A8's reduced-motion sweep and 5/8 after it, because the sweep turned three of them into ternaries — it would have gated the code A8 did not touch. The shipped pin matches the literal and pays for it with a directory scope. The mapping rule needed narrowing too: "nearest token, ties faster" sent the splash to `motionSlow`, whose `easeInOutCubic` still eases **in** on a fade-in — one §9 violation swapped for a quieter one. §9's **Use column decides**; proximity only breaks ties within a use. Gated by 5 pins (red at **11 · 7** at the slice's base `31ce0e8`, quoted as 10 · 7 in ③ because ② had already merged two of them; the other three are guard rails at zero, proven by throwaway mutation and labelled as such) + the three-legged mirror (doc ↔ Dart ↔ web) — whose **Curve column was read by nothing** until the review, so `dartMotionCurves` was compared to a hardcoded literal in the test that asserted it | ✅ **A8** |
| 9 | Full `ColorScheme` + component themes (§3) | ~~23 missing~~ → **0** | the scheme set 8 of ~30 slots, so unthemed M3 widgets (pickers, snackbars, chips, tabs, icons, sheets) fell back to **Material purple**. Now the full scheme + a component theme for every component the app renders — verified by the `components_material` golden | ✅ **A3** |
| 10 | Button min-height 48 (§13.2) | ~~all~~ → **0** | `textButtonTheme.minimumSize` `Size(0, 40)` → `Size(0, 48)` — raw TextButtons and `AppButton.text` alike | ✅ **A3** |
| 11 | Buttons sized by container (§10) | ~~all~~ → **0** | `elevated`/`outlinedButtonTheme` `Size(double.infinity, 48)` → `Size(0, 48)` — width comes from the container, not a forced full-width bar | ✅ **A3** |
| 12 | Tap targets ≥ 48 (§13.2) | ~~67~~ → **0** | **26** of the 67 rendered <48 (favourite hearts, photo arrows, close/remove ×, contact + text-link rows, pills, segments) + 3 adjacency (<8px) + `review_tile`'s `shrinkWrap` 32px button. Icon-glyphs → 48 transparent hit area (glyph unmoved, anchor compensated); rows/pills → `ConstrainedBox(minHeight: 48)` (grows with text scale). New **`test/a11y/`** gate — `meetsGuideline(androidTapTargetGuideline)` on 5 components — went **red** before the fixes | ✅ **A4a** |
| 13 | Icon-only controls labelled (§13.4) | ~~26 of 40~~ → **0** | `tooltip:` (= the SR label on IconButton) on the 21 unlabelled buttons + the 3 FABs, state-dependent for toggles ("Ajouter/Retirer des favoris", "Noter N étoiles"); `Semantics(label:)` on the gesture-icons (hearts, remove-×). Pinned by `labeledTapTargetGuideline` | ✅ **A4b** |
| 14 | `Semantics` on custom controls (§13.4) | ~~0~~ → **0** | **A4b** — roles + states: `Semantics(button/checked/selected/expanded/slider+value)` on the hand-rolled controls (services checkbox / artist radio rows, accordion, date row, before/after slider + thumbnails, segments, pill, hearts). **A4c** — the reading experience: `TimedCachedImage` gains a `semanticLabel` (decorative by default, so images stop being announced as noise); `MergeSemantics` done right (whole-tile on the sub-button-less tappable tiles, content-only on `InvitationCard`; tappable cards with sub-buttons keep tap-aggregation); `SemanticsService.announce` at the snackbar helper + the off-focus events (favourite, review published, pull-to-refresh). | ✅ **A4b + A4c** **A6 correction**: the announcement half of this row was WRONG. Flutter wraps every `SnackBar` in `Semantics(liveRegion: true)` (snack_bar.dart:831) — the mechanism both platforms support, and the ONLY one on Android, where `supportsAnnounce` is false and a direct announcement clears TalkBack's queue. So the 6 sites that ALSO called `SemanticsService` were the anomaly (double-speaking on iOS), not the 111 that didn't. A6 deleted them and gates the live region instead; `Helpers.announce` stays for genuinely off-focus non-snackbar events. |
| 15 | 200% text scale (§13.3) | ~~3~~ → ~~0 (A5, wrongly)~~ → **0** | the count under-read it (as row 4 did): **9** boxes bounded *text* with a constant and clipped it — `category_chips` (the named worst, 50), the home's two card carousels (280) + its tile strip (92), provider-detail's tile strip (100), the journal's artist chips (48) + day pill (32), the client tag strip (44), admin's search field (38). **Two of them clipped at 1×** — the tile strips were shipping a bug at the *default* font size (the strip gives 92/100; the tile measures 96/120), so this row was never only an a11y row. Three fixes, chosen by what the box actually is: short scroller → `SingleChildScrollView` + `Row`, **intrinsic**, no bound at all (the default — no arithmetic can rot); long/lazy scroller, which *must* have a bound → the widget exposes it (`ProviderCard.carouselHeight`) via `AppTheme.textScaledBound`; plain box → delete the constant. Boxes bounding an image/logo/divider are correctly fixed and were left alone — see the "wrong target" note below **⚠️ Corrected by A11 C5 — this row claimed 0 and was wrong.** Every one of its nine boxes was a *height*, and A5's gate rendered a single width (390) with the home screen **signed out**, where both of the headings below are hidden behind `isAuthenticated`. So the class was never closed: C5 found `home_screen`'s two heading rows (236/221/206dp and 89/74/59dp), `search_bar`'s unflexed placeholder (75/60/45dp) **and** its own `height: 48` around text, `provider_detail`'s `expandedHeight: 160` clipping the salon header by 92dp, three of its contact rows, `review_tile`'s verified badge, and `reviews_screen`'s fixed-width bar. Nine more boxes, all at 200%, all invisible to a one-width gate. The lesson is the row's own: **a count is only as closed as the gate that measured it** | ✅ **A5**, reopened and re-closed by **A11 C5** |
| 16 | Overflow discipline (§13.3) | ~~46 of 963~~ → ~~0 (A5, wrongly)~~ → **0** | the "4.8% have `maxLines`" figure was a **proxy** — most `Text` sits in a `Flexible`/`Wrap` and never overflows, so the count measured the wrong thing. The real check is executable: pumped at **2×**, a `Text` that can't fit throws. That found **one** genuine break the proxy never would have ranked: `compact_appointment_tile`'s hint `Row` overflowed by **217px** at 200% — a `Row` hands its children infinite width, so an unflexed `Text` never wraps, it just runs off the tile. `Flexible` fixes it. The rest of the audited `Text` already ellipsises correctly **⚠️ Corrected by A11 C5 — same reason as row 15.** "The rest of the audited `Text` already ellipsises correctly" generalised from **one** measured break at **one** width. Eight more width breaks were waiting at 360–390 × 2×, and the audit could not have seen them: it rendered 390 only, and the two worst were behind `isAuthenticated` | ✅ **A5**, reopened and re-closed by **A11 C5** |
| 17 | One snackbar entry point (§15) | ~~118 calls; 73 raw; 1 with an action~~ → **0** | the counts were RIGHT — the first rows a census hasn't disproven — but they hid the defects. `.showSnackBar(` 116 → **1** and `SnackBar(` 111 → **2**, both inside `AppSnackBar`, whose kind IS the API. Fixed with them: the tone (only 7 of 31 successes were green, 30 of 61 errors weren't red), the durations (2s ×15 · 1s ×4 · Material's 4s ×99 — §15's 3/6/10 appeared NOWHERE, including on the one action-bearing bar), the two local re-inventions (`_toast`, `_showError`) and `Helpers.showSnackBar` itself. **Six sites were feeding a modal-blocked bar** — pruned by `BlockSemantics`, painted under the scrim — and now raise `InlineFeedback` inside the sheet that owns the failure. **The worst-instance note here was stale** (A3 had already removed `Colors.black87`) and the a11y claim inverted: see row 14. Gated by 2 pin rules + `test/a11y/feedback_test.dart` | ✅ **A6** |
| 18 | One `ConfirmDialog` (§15) | ~~11 copy-pasted~~ → **0** | 11 was right for `showDialog<bool>`, but `AlertDialog(` counted **13** — the admin's `showReasonDialog` (9 call sites) and the caption prompt were never counted. All 13 → one component; `showReasonDialog` survives as a 6-line delegation so the admin didn't change a line. The ladder is now real: the 2 title-only deletes state their consequence, « Oui, annuler » became « Annuler le rendez-vous », the **pro** salon delete gained the type-to-confirm its consumer twin always had, and destructive is a stated classification (red where something is destroyed; explicitly NOT for logout / report-a-review / no-show, so the red keeps its meaning). **Cancel-takes-focus was 0/11** (§15 AND §13.5) — the component does it for all. Its 4 missing `mounted` guards and 3 leaked controllers died with the copies. Gated by 2 pin rules + `test/widget/confirm_dialog_test.dart`. **The 0 missed one, found 2026-12-22**: the console's « Marquer payé » was a `SimpleDialog` in a `showDialog<int>`, which neither rule named, and one click in it recorded a payment. It is a `FormDialog` ([admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) §2.7), and the pins name both | ✅ **A6** · `SimpleDialog` with **B20.2** |
| 19 | Field-anchored errors (§14) | ~~**1** caller passes `errorText`~~ → **0** | **both halves of this row were wrong, and the correction is the slice.** The one `errorText` caller was **dead code** — `invite_member_sheet:191` could only be reached through a button gated on the value already being valid, so the product had **zero** working field-anchored errors, not one. And validation was **not** "a red toast": only **4** validation snackbars fired on a live screen (4 more were dead code shadowed by their own disabled button), while the real pattern was the **silent disabled button ×22** and **10 hand-rolled red `Text` blocks**. A slice built on this row's framing would have hunted toasts that mostly weren't there. It was also not greenfield: **5 live screens already ran Flutter's `Form`/`validator`** with 13 validators, so two mechanisms shipped — and they collide, because a `validator` result silently overwrites `decoration.errorText`. Now **one**: `FieldErrors` (validate on submit · re-validate once errored · **merge**, never replace · `set()` for server faults) feeding `errorText`, with `GlobalKey<FormState>` and `Form(` both at **0** and the `validator` param deleted. Fixed with it, because "where the error renders" was hiding "whether the rule is right": **5 e-mail regexes → 1** (two definitions of valid e-mail shipped in one app) · the **OTP gate accepted 4 digits** on a « Code à 6 chiffres » field, on 3 live screens · the **Mobile Money number had no validation at all** — `"abc"` saved, rendered to the client, and went into the Wave deep link · 2 `PhoneNumberField`s with no rule of their own — **and A7's stated reason for that was false**: it claimed the package's validator "could never run" without a `Form` ancestor. Measured afterwards, `IntlPhoneField` defaults to `onUserInteraction`, needs no `Form`, and was judging from the first keystroke while *overwriting* the app's message. Silenced with `autovalidateMode: disabled` · a tag sheet whose 3 rules were **silent no-ops** with the button enabled · « Ce numéro existe déjà. » raised on the **list screen after the sheet had popped**, one frame before navigating away. Gated by 2 pins (red measured at 13 · 5) + `field_errors_test` + `validators_test` + `a11y/field_error_test` | ✅ **A7** |
| 20 | Reduced motion (§9) | ~~0~~ → **0 honoured** | the count was right and the framing was not: rows 8 and 20 are **nearly disjoint**, so closing row 8 would have moved none of this. The register points at expand/collapse tweens; the harm was two `repeat: true` Lotties, an indeterminate spinner, a 6-call-site involuntary scroll and an auto-advancing story reel — **not one of them a counted number**. Two more things the row could not have known. §9 named `MediaQuery.disableAnimations`, which is **Android-only**: iOS reports `reduceMotion` and the framework reads it nowhere, so the rule as written was an iOS no-op (§9.1 now names both flags; `ReduceMotionObserver` makes the iOS half reactive, because `MediaQueryData` has no field for it and nothing rebuilds when it changes). And the framework already does the *other* half for free — plain controllers scale to 5 %, so route transitions and every implicit `AnimatedX` were never the work; `repeat()` bypasses that scale entirely and was 100 % of it. Found on the way past: **`BrandLoader` had no `Semantics` at all**, at 68 call sites — the app's most common transient state was silent to a screen reader in *both* modes. **And the first pass shipped three defects of its own, all found by the adversarial review, all in reduced-motion paths the gates never pumped** — ①–①c wrote four gate commits and every one of them pumped `BrandLoader`: six `reduceMotionOf` call sites shipped and five were asserted by nothing. The story reel **threw** on its first advance (`Duration.zero` is a jump for `ensureVisible` and `assert(duration > Duration.zero)` for `PageController`); the splash rendered a **blank screen for 3800ms** (`animate: false` parks at frame 0, which in that composition is an empty canvas — the exact bug the slice had just documented fixing in `BrandLoader`); and the caption **overflowed a 60px avatar by 44px**, because `LoadingIndicator` never passes `fast` and ~50 sites took the caption branch. Writing gates before sweeps is necessary and not sufficient — gates that all point at one widget are one widget's coverage. Gated by `test/a11y/motion_test.dart` (17 assertions, 20 mutations each watched fail) | ✅ **A8** |
| 21 | Tests wrap the real theme | ~~0 of 34~~ → **34 of 34** | all 34 widget tests migrated to `wrapApp`/`pumpApp` (`test/support/pump_app.dart`) — they render `AppTheme.lightTheme`, so a restyle that breaks a screen's layout now fails a test. `pump_app_test.dart` asserts the harness injects the real theme. | ✅ **A3b** |
| 22 | Deferred V2/V3 `Colors.*` | ~52 | flag-hidden `ComingSoon` screens | *allowlisted — fix if un-shelved* |
| 23 | **No clock seam** (§18, §20.1) | ~~2 screens unphotographable~~ → **0** | **⚠️ This row was copied verbatim from a code comment, and two of its three specifics were wrong.** There is no `MockProService.getDashboard()` — it is `getDashboardStats(String providerId)`. `weekday` reaches exactly one value, `weekRevenue`, and **no screen renders it**: the "weekly stat cards" the row blames do not exist. And the journal does **not** print today's date into its header — on the default path `isToday` is always true, so it stably reads « Aujourd'hui »; the flake was the **week strip**, seven pills printing `${d.day}`, all moving daily. The dashboard's real flake was monthly and rare: an appointment seeded at `now + 2d` falls into the next month on the last two days of one, and `monthRevenue` drops to zero. A slice that trusted this row would have gated a card that does not exist. **The row was also a large undercount** — `earnings_screen` is the screen its description actually fits, and `appointment_list`, `appointment_calendar_view`, `pro_manual_booking`, `availability` and `pro_subscription` all read the clock on a render path too. `DateTime.now()` in `lib/` measured **106**, and that grep is the wrong instrument: **19 render-path sites carry no token at all**, calling `salonToday()`/`salonNow()` with `now:` omitted. True total: **38 sites across 16 files**. Closed by `core/utils/app_clock.dart` — a function pointer, **not `package:clock`**, which was the first decision and was measured wrong: `flutter_test` already overrides the ambient clock with FakeAsync seeded off the real wall clock, `fake_async` captures a timer's zone at *creation* so the mocks' 300 ms delay escapes any body-level `withClock`, `MockData.appointments` is `static final` and memoised in whatever zone touched it first, and the import trips `depend_on_referenced_packages` → CI red under `--fatal-infos`. **The leverage was four reads inside `salon_time.dart`**, which made 19 of the 38 deterministic with zero call-site churn | ✅ **A10** |
| 24 | Disabled labels legible | ~~all~~ → **0** | was `#5C5C5C` on `#949495` (2.21:1). Now a legible-inert pair (`surfaceVariant` / `textDisabled`) in the button themes + `AppButton`. WCAG exempts disabled, but it now reads as *disabled*, not blank. | ✅ **A3** |
| 25 | No meaning by colour alone (§13.6) | ~~1~~ → **0** | the story ring now carries **two greyscale-surviving cues**: unseen = a thick (3px) gold ring + a bold title; seen = a thin (1px) neutral ring + regular title — width and weight, not just hue. Folded into the ring's `Semantics` label ("nouvelle"/"déjà vue"). | ✅ **A4b** |
| 26 | Unselected segments have no boundary | ~~2~~ → **0** | both **hand-rolled** segmented controls (not Material `SegmentedButton`) draw a border on the active segment only — so `segmentedButtonTheme` can't fix them; it's a widget change, not a ThemeData one. | ✅ **B7.13** (#683) — every segment has an edge (`borderStrong`; brand black when selected), and the moderation copy is gone: one `AdminSegmentedControl` |
| 27 | Reading paragraphs read one step small (§4) | ~~2 paragraph roles~~ → **0** | §4 declares `bodyLarge` "Default reading text", yet the salon description (`provider_detail_screen.dart`) and the empty-state body (`empty_state.dart`) rendered **`bodyMedium` (14)** — one step below the app's own doctrine. Raised from the OUTSIDE by web B8's census (which disproved "the app reads at 16px"). Both → `bodyLarge`; no density mode to split across (unlike web's HYBRID). Spec: [mobile-gold-reading.md](mobile-gold-reading.md) | ✅ **mobile A-series** |
| 28 | `gold` used as TEXT below the 4.5:1 floor | ~~1~~ → **0** | found darkening gold for row 23: `TeamRoleChip`'s « Propriétaire » renders `gold` as *text* (labelSmall, 11px) on a 12%-gold tint — **~3:1**, below the 4.5:1 text floor even at `#B5830A`. Row 3b closed gold as *state* (3:1, "not text") and the a11y contrast guideline covers 6 widgets but not this chip, so it slipped both. Fix: a darker gold-text token, or ink on the tint | ✅ **B7.1** (#683) — the label is ink on the gold tint, as on the web; the chip is in `contrast_test.dart` (2.79 → ink) |
| 29 | Every Material default string is ENGLISH (§17) | ~~the whole app~~ → **0** | **the row called this a screen-reader footnote — *"the barrier a screen reader announces is not ours to word"* — and that was the smallest part of it.** Measured: a French user typing `07/01/2026` in the booking date picker **booked 1 July**. `DefaultMaterialLocalizations.parseCompactDate` carries the comment *"Assumes US mm/dd/yyyy format"*, reads `inputParts[0]` as the month, is **not overridable by any parameter**, and is reachable from `booking_hub_screen.dart:743` — the consumer funnel. Silent, no error, hint reading `mm/dd/yyyy`. Also visible and unrecorded: **51 reachable `AppBar`s** saying "Back" (the highest-frequency English string in the product), the picker headline « Wed, Sep 27 », the month toggle « January 2026 », a weekday row reading **S M T W T F S starting Sunday** (structural, not a string), and the selection toolbar on **50** fields. **Two mechanisms the delegates do not reach.** iOS takes the toolbar from `CupertinoLocalizations` (`adaptive_text_selection_toolbar.dart:211`), so the Material delegate alone leaves Cut/Copy/Paste English on every iPhone — in an app importing zero Cupertino widgets; and `table_calendar` reads **`Intl.defaultLocale`**, never set anywhere, so the consumer booking calendar rendered « July 2026 » / « Mon Tue Wed » one widget below a French screen. Fixed by a seam (`core/utils/app_locale.dart`) the three roots **and `wrapApp`** call, because a line in `main()` is invisible to every test — which is how `goldenApp` passed `locale: fr_FR` for the entire life of the golden baseline while resolving to **`en_US`**. Two things measured rather than assumed: the plural `GlobalMaterialLocalizations.delegates` is mandatory (the singular pairing turns **8 of 11** assertions red, because `MaterialApp` always appends an English-only Cupertino delegate), and 24h time needed **no code** — French locale data forces it regardless of the device. Gated by `french_test.dart` (11 assertions, 6 mutations) | ✅ **A9** |
| 30 | Undo stops at the client boundary (§15) | **the server-backed destructions** | A6 shipped the product's first undo where the client owns the whole list (photos, before/afters, favourites — restoring the snapshot IS the same call that removed it). Cancelling a booking, revoking access and deleting an account cannot be undone without new service methods, so they keep the confirm-only rung. §15's reversible row is satisfied where it can be and honestly unmet where it can't | *needs backend work* |
| 31 | An error's association is weaker than the web's (§14) | **the platform** | measured in A7: Flutter does **not** fold `errorText` into the field's semantics label — it is a **child node**, so a screen reader reaches it *after* the input, not *with* it. `MergeSemantics` cannot merge it (a `TextField`'s node is a semantics boundary — the tree comes back byte-identical). There is no `aria-describedby` equivalent, and `SemanticsService` is the wrong tool (A6: `supportsAnnounce` is false on Android). §14 now states the limit rather than implying parity with the web | *platform limit — recorded, not fixable here* |
| 32 | Per-funnel §14 coverage is 6 of 17 (§20) | ~~11 screens~~ → **2, unrouted** | A7 claimed §20's behavioural row when exactly ONE such test existed, and the class of defect it was supposed to catch shipped four times in the same slice. Six of the 17 are genuinely covered and mutation-proven — the ones where a miss was dangerous. The other **11 rely on the unit + pin layer only**, and one of them is a trap worth naming: `client_detail_screen` is in the 17 because of `_NotesSection`'s rule, which has **no test** — the branch's two tag-sheet tests cover a different widget in the same file, so counting that screen as covered would have been arithmetic rather than coverage. (An earlier draft of this row did exactly that, and its totals came out right only because a second error cancelled the first.) **Also structurally uncoverable by any `FieldErrors`-based mechanism: the hand-rolled `errorText`** (`_TagSheet` holds a bare `String? _tagError` with no validator map), which is the exact shape that shipped dead in `invite_member_sheet` for months and again in A7. **B9.7 read it again on main: 11 were covered by then** (later slices had added tests without moving this row), and it added the rest that are routed — `_NotesSection`, the admin sign-in, the Pro sign-in, the staff form, the service form — and moved `_TagSheet` onto `FieldErrors`: its fault was cleared by any keystroke (rule 2 says ask again), its 10-tag limit was untested and **silent for a chip**, and a refused save left the sheet open saying nothing. The tests also found **the sheet overflowed at ten tags** (capped at 9/16 of the screen, its keyboard padding inside the cap), and that **the three e-mail sign-ins said a refused code under the form** where the web says it under the code — now one table (§14). Left: the client phone sign-in and its code screen, unrouted until SMS returns | ✅ **B9.7** — *2 left, waiting on SMS* |
| 33 | The framework ignores iOS Reduce Motion (§9.1) | **every framework-driven animation, on iOS only** | A8 made **our** code honour both flags, and it cannot make the framework do the same. `_animateToInternal`'s 5 % scale reads `SemanticsBinding.instance.disableAnimations`, which is fed by `kDisableAnimations` — a flag **no Darwin embedder sets**. `grep -rn "reduceMotion" packages/flutter/lib/` returns **0**. So on iOS, route transitions, `Hero` and every implicit `AnimatedX` still run at full speed for a user who asked their OS to stop movement, while the `repeat()`-driven and involuntary motion A8 owns correctly stops. There is no supported override: `disableAnimations` has no setter and `debugSemanticsDisableAnimations` is debug-only. The honest scope of §9.1 today is *"everything we animate ourselves, on both platforms; everything the framework animates, on Android"* | *platform limit — upstream, recorded not fixable here* |
| 34 | Eight status vocabularies, one of them English (§17, §18) | ~~8 maps · 3 spellings~~ → **0** | found while fixing row 29 and **recorded by neither register**. `admin/widgets/status_chip.dart` routed `confirmed`/`cancelled`/`noshow` through its *kind* switch — so the pill was the right colour — and fell through its label switch to `raw ?? '—'`, printing the **English enum** beside it; `pending` also rendered lowercase there against « En attente » everywhere else. Across the app `noShow` read three ways: « Absent » ×6, « Non présenté » ×2, the raw enum ×1. `web/components/StatusChip.tsx:55` documents the normalisation fix as one it mirrored **from** mobile — mobile never received it, a parity regression only web's own code recorded. Now one `core/utils/status_labels.dart` (§18: a domain fact lives in `core/`), with web's vocabulary since web had already settled it across all three surfaces. A mutation proved the gate incomplete on the way: restoring the `?? raw` fallback kept every assertion green, because they all test statuses the map knows — an unknown status now asserts « — » | ✅ **A9** |
| 35 | §17 had no typography rules, and no gate (§17.1, §20) | ~~no rule to break~~ → **0** | §17 was the only substantive section with **neither a typography rule nor a §20 row**, and the copy drifted exactly as that predicts: `Chargement...` in `availability_screen` beside `Chargement…` in `BrandLoader` — the same word, two spellings, one app. §17.1 now states two rules (`…`, `’`) and §20 gates them. Swept: **3** ellipsis sites, **89** escaped apostrophes across 37 files, **32** double-quoted strings that `dart analyze` then revealed had been double-quoted *only* to dodge the escape, and 33 test assertions in lockstep. **Guillemets « » and the narrow no-break space are deliberately NOT rules** — 0 NBSP across 85 eligible sites and guillemets in ~5 strings against 138 in doc comments, so both are *absent* rather than inconsistent. A9 fixed what the app contradicted itself about; inventing a convention across 85 invisible characters is a separate decision | ✅ **A9** |
| 36 | Strings are not externalized (PRD NFR-I18N-001) | **2540 literals, 0 externalized** | the PRD requires *"all user-facing strings externalized (even though V1 is French-only) to enable English/Nouchi later"*. Nothing in `docs/` has ever described how, and there is no `l10n.yaml`, no `.arb`, no `AppLocalizations`. **A9 deliberately did not close it**: FR-L10N-002 (English + Nouchi) is **V3**, externalising 2540 literals buys nothing until a second language is committed, and V1-scope discipline says do not build V3 speculatively. Recorded so the NFR is visibly unmet rather than quietly assumed | *deferred to the V3 language work — scope decision, not an oversight* |
| 37 | APK size was never measured, and no job checked it (ROADMAP Part 6, NFR-PERF-002) | ~~no number, no gate~~ → **22.68 MB / 30 MB** | NFR-PERF-002 sets **<30 MB** and PR-0 shipped it with **no measured number anywhere and no CI job checking it** — unfalsifiable since the day it was written. **⚠️ And this row was wrong twice before it was right.** A9 first recorded it as *"the Android release build produces no APK"*, on the evidence that `flutter build apk --release` ran Gradle to completion and then failed with *"failed to produce an .apk file"* — reproduced twice in CI, with and without `--analyze-size`. The release build was never broken: **this project has product flavors** (`consumer`, `pro` — `android/app/build.gradle.kts:49-61`), so Gradle correctly emits `app-consumer-release.apk` and `app-pro-release.apk`, while a flavourless `flutter build apk` looks for `app-release.apk`, which will never exist here. The command was wrong, not the build. Found by installing the Android SDK and reproducing locally — CI had shown the same message twice and I read it as a broken build rather than a wrong invocation. Now measured: **22.68 MB** (arm64, consumer, release), **7.3 MB under budget**, and gated in CI at 30 MB. Before/after, built from the same machine: **22.31 MB at `d8b5230`** → **22.68 MB at A9's head — the whole slice cost 0.37 MB**, which corrects one more A9 claim: the spec warned that `supportedLocales` does not tree-shake `flutter_localizations` and to expect "roughly the compiled equivalent of 2.3 MB of Dart". True of the source; the AOT compiler drops most of it, and dropping the dead `flutter_datetime_picker_plus` paid for part of the rest | ✅ **A9-fix** |
| 38 | Five **device-local** day boundaries in one function (§18) | ~~5~~ → **0** | `MockProService.getDashboardStats` built its today/week/month buckets with `DateTime(today.year, today.month, today.day)` and `today.weekday` — local midnight and the *device's* weekday, which §18 forbids outright. Invisible in Abidjan, where UTC+0 makes device and salon agree, and wrong in every other wave: a salon and its owner on opposite sides of midnight bucketed into different weeks. `salonDayBoundsUtc()` had existed since MP2 with **no caller here**. **The first fix was itself incomplete** — it routed all five through the salon-time helpers and omitted `tz:` on every one, so they fell back to `kSalonTz` and reproduced the exact property the violation had: right in Abidjan, wrong in every other wave. The salon's real timezone now comes from `MockData.providers`, the lookup this same file already used in `getJournalDay`. Neither this nor row 39 was caught by `salon_time_pin_test.dart`, which swept `.toLocal(`, `DateFormat(` and `'Africa/Abidjan'` — never the clock. **And CI could not have caught it either:** `ci.yml` sets `TZ: UTC` at the workflow level, precisely so date-boundary seeds are deterministic — which makes the runner's local midnight identical to Abidjan's, so every one of these five reads was correct on every CI run it ever made. The env var stays as hygiene; it was never the mechanism, and for the life of that workflow it was masking this row | ✅ **A10** |
| 39 | `pro_team.png` was pinned against the wrong half (§20.1) | ~~order on the wall clock~~ → **stable** | `_FixedRoster` has guarded this golden since it was written, overriding `expiresAt` so the printed expiry could not flip daily. It never touched the **row order** — and the roster sorts on `invitedAt` (`pro_team_provider.dart:223`), where **two of six members carry clock-relative values and four are absolute** (`mock_data.dart:695,730` vs `:675,685,708,718`). The picture would have reordered itself on **3, 10, 12, 17, 19 and 24 June 2026** — the dates on which `now − 2d` and `now − 9d` each cross the three June absolutes — **six** silent reorderings nobody would have traced to a clock. *(The first version of this row listed 1, 10 and 15 June: those are the absolutes' own values, not the dates the crossings happen. It also named three line numbers for four absolute seeds — `:675`'s owner was missing. A row whose whole point is "measured, not restated" had the arithmetic backwards.)* **A partial fix that made the golden look pinned**, which is the more dangerous failure: a golden with a guard reads as reviewed. The freeze makes it deterministic; the seed's mixed shape stays, because "invited 2 days ago, still pending" and "invited 9 days ago, now expired" are *inherently* relative and freezing them absolute would freeze the semantics too | ✅ **A10** |
| 40 | `earnings_screen` — a clipped tab label, an untokenised card, a bare empty state, and a first load that lied (§4, §12, §13) | ~~3~~ → **0** | invisible until A10 photographed the screen for the first time, and all four turned out to be one screen's worth of the same neglect. **① The `TabBar` was not `isScrollable`**, so each of four tabs got `W/4` and « Aujourd'hui » — 72.2dp of label in a 58.0dp share at 360, and 65.5 even at the 390 the golden was taken at — was **faded away without throwing** (`Tab` is `softWrap: false, overflow: fade`, `tabs.dart:183`). Now `isScrollable: true` + `TabAlignment.center`; §13.3 carries the rule. **② The total card** was a bare `Container(color: secondary)` — no radius, no elevation, no margin — reading as an unstyled band welded to the tab bar; it is a surface and now has surface tokens. **③ The empty state** was `Center(Text('Aucune transaction'))`: no icon, no title, no explanation, the four-states contract met in name only — now the shared `EmptyState`, and it matters far more than it did, because of ④. **④ The first load passed NO date bounds** while every tab tap passed them, so the screen opened on « Aujourd'hui » listing **every transaction the salon had ever taken** and only told the truth once the user touched a tab. A10's golden photographed precisely that — « dimanche 1 mars 2026 » under a tab labelled today, clock frozen to 11 March — and it read as data, not as a bug. `initState` now delegates to `_loadEarningsForTab(_tabController.index)`, so there is one definition of each bucket and it cannot drift from `onTap` again. Fixing ④ is what made ③ urgent: « Aujourd'hui » is correctly empty for most salons most of the time. **Two goldens now**, `pro_earnings` (what a salon sees on opening) and `pro_earnings_all` (tapped into takings) — the `pro_journal_day` argument, that one picture of an empty state is not a photograph of a screen | ✅ **A11 C4** |
| 41 | « 1 prestation(s) » — the parenthetical plural (§17) | ~~1 confirmed, unswept~~ → **12 defects · 2 goldens** | the journal's timeline row printed `1 prestation(s)`, and the mock's client name rendered as the literal « Client ». The `(s)` form is an English habit French does not use. **A13 swept it and the count was twelve, not one** — 7 literal `(s)`, 4 hard-coded plurals, and an n = 0 bug — plus a latent `== 1` and a gender `(e)`; and **two** committed goldens photographed them, not one. **Everything turns on n = 0**: French puts zero in the SINGULAR, and that is the only value where the four idioms the app had grown (`== 1`, `<= 1`, `> 1`, hard-coded) disagree — which is precisely why they coexisted unnoticed. `provider_list_screen.dart` was the only site in `lib/` that had it right; web has **zero** defects because every web site already uses `> 1` (the same parity asymmetry row 34 records). Now one `Formatters.count`/`Formatters.plural` over `Intl.plural` with an **explicit `locale: kAppLocale`** — load-bearing, because `Intl.getCurrentLocale()` falls back to `en_US` and English differs from French only at n = 0, so an unlocalised call is right at every value a casual test checks and wrong at the one this row is about. Pinned as §17.1's third rule; `invité(e)` named as an exception (gender, not count). **And the « Client » half was a real shipping defect, not a mock gap** — see row 74 | ✅ **A13** |
| 42 | `earnings_screen` queried with the **account** id, not the salon (R6, §18-adjacent) | ~~1~~ → **0** | `loadEarnings(authProvider.provider!.id)` at `:33` and `:79`. `ProAuthProvider.activeSalonId` documents the rule at its own declaration — *"screens use THIS (never `provider.id` — an account id is not a salon id)"* — and every other pro screen follows it (`pro_journal_screen:34`, `client_list_screen:43`, `appointment_list_screen:46,63,90,97,109`). So `getEarnings` filtered on an account id, matched nothing, and the screen showed **« 0 FCFA » and « Aucune transaction » for a salon with takings** — and a multi-salon owner's switch never reached it, because the account id does not change. **Found by the adversarial review of A10, from the golden A10 had just taken**: the picture showed the empty state, and `golden.dart`'s own warning is that *"a golden cannot tell you it photographed the wrong thing — it quietly becomes the new truth instead."* Fixed rather than recorded, because leaving it would have pinned it. The corrected baseline shows 5 000 FCFA and a real transaction row | ✅ **A10** |
| 43 | Frozen ids collide — six generators keyed on the clock (§18) | ~~6, latent~~ → **0** | the sweep routed six id generators through the seam: `'manual_${AppClock.now().millisecondsSinceEpoch}'` and five siblings in `mock_pro_service.dart:232,553,605`, `mock_pro_team_service.dart:112`, `mock_auth_service.dart` ×6, `mock_messaging_service.dart:55`. Under the live clock they advance between calls; **under a freeze they are constant**, so a frozen test that creates two manual bookings gets two appointments with the same id and `indexWhere((a) => a.id == …)` always resolves the first — accept/decline/arrive then act on the **wrong row**, silently. No test does this today, which is exactly why it is recorded: §18's new clause actively pushes future tests toward `freezeClock`. A counter or a seeded generator would close it; that is a mock-realism slice, not a clock one. **B9.6 measured twelve sites in six files, not six** — the auth mock alone held six (its session token, three client accounts, a member and the registration's two salon/account ids from one timestamp) — and **one had already bitten**: the team mock's invitation id, the very id `acceptInvitation` takes, so two invitations made under a freeze were one, and accepting the second accepted the first. Closed by `MockIds.next(prefix)`, a counter shared by the fakes (`mock_ids.dart`); `<prefix>_<n>` cannot meet a seeded id, which carries no underscore before its number. Gated by `mock_fidelity_test.dart` (two of each record under `freezeClock`, and the second invitation accepted) and a mutation that froze the counter | ✅ **B9.6** |
| 44 | The app told users they accepted documents that did not exist (§17) | ~~3 dead sentences · 0 on pro~~ → **0** | `login_screen.dart:188-198`, `phone_login_screen.dart:109-121` and `booking_confirmation_screen.dart:418-434` rendered « En continuant, vous acceptez nos conditions d'utilisation » as a plain `Text` — **no link, no route** — pointing at documents that existed in **no surface of the product**, and never naming privacy at all. **Pro registration had no consent copy whatsoever**, which is the sharper half: that funnel precedes a KYC identity upload and a public business listing. Three design specs (`app-auth-social.md:46`, `auth-social-email.md:313`, `web-auth-social.md:52`) describe a "CGU line" on these screens as though it were built; it was built as static text. Closed by `legal_consent_text.dart` — a `Wrap` of real buttons, **not** a `TextSpan` + `TapGestureRecognizer`, because a recognizer span has no semantics node and no box and would fail §13.2 and `tap_target_test` correctly | ✅ **L1** |
| 45 | « À propos » rendered a chevron it did not honour (§4, §12) | ~~1 inert row · 3 copies of the version~~ → **0** | `profile_screen.dart:130-134` had **no `onTap` at all** since PR-0 — a row that looks tappable and is not, on the screen where a store reviewer goes looking for a privacy policy — and printed « Version 1.0.0 » as a literal beside `AppConstants.appVersion`, with `pubspec.yaml` holding a third copy. **`ProfileScreen` had never had a widget test or a golden**, which is most of why. Now `/a-propos` in both routers, `SettingsTile` promoted out of the file, the version read once, and the screen's first test — pumped **signed out**, because a reviewer never signs in | ✅ **L1** |
| 46 | The deletion dialog promised an erasure the backend does not perform (§17) | ~~1~~ → **0** | « Vos rendez-vous, favoris et **avis seront supprimés** » was false before L1 and would have stayed false after it: the booking survives stripped of name/phone/notes because the salon needs it to reconcile takings, and the review survives without its author because the rating is an aggregate the salon earned. One transcription now spans three surfaces — the dialog, `openapi.yaml`'s `/me` `delete:`, and `/suppression-compte`. `components_feedback_a6_golden_test` reproduces the copy verbatim and moved in lockstep | ✅ **L1** |
| 47 | Raw `url_launcher` call sites, five behaviours, no seam | **9 across 5 files** | L1 collapsed the two that were genuinely duplicates — the byte-identical `wa.me` blocks in `profile_screen.dart` and `pro_subscription_screen.dart`, down to their duplicated failure copy — into `core/utils/external_link.dart`. **⚠️ The first version of this row said 8, and said `pro_subscription_screen` had been converted when it had not** — the file was not in the diff at all. Found by the adversarial review; the conversion is now real and the count measured (`grep -ro 'launchUrl(' lib/`). The other eight are **five different behaviours**: a navigation-app chooser that probes five map apps with `canLaunchUrl` and shows a picker (`helpers.dart:37-124`), `tel:`↔`wa.me` contact fallbacks (×3), and Mobile Money operator deep links (×2). One wrapper swallowing all five would erase the differences that matter. Three of them also omit `LaunchMode.externalApplication` (`provider_detail_screen.dart:626,667,992`), so they get a Custom Tab on Android while every other site gets the browser | *new — a seam slice, not a store-submission one* |
| 48 | The consumer erasure had no future-bookings gate; the provider one did | ~~1~~ → **0** | `ProviderAccountService` refuses to delete while pending or confirmed future bookings exist (T53) — *« nous ne voulons pas annuler d'office les réservations de vos clients »*. `UserErasureService` applies no such gate and cancels nothing, so a client with a confirmed slot tomorrow can delete: the row survives as `confirmed` with a NULL name and phone, `booking_notifier` resolves no recipient and the reminder silently no-ops, and `appointments_slot_unique` keeps the slot blocked. **Not a privacy leak — a salon-facing one**, and an asymmetry neither side documented. Found by L1's adversarial review. Cancelling on a user's behalf was a product decision, and the owner answered it: **the consumer is blocked too, and must cancel first**. `UserErasureService` now runs the same gate before its first step, so a refusal is never a half-erasure, and the route maps it to **409 `future_bookings`** exactly as `/me/provider` does. Both clients say what to do rather than « la suppression a échoué » — advice that was wrong, because retrying fails identically until the booking is cancelled. The mock refuses the same way, so the app behaves identically off-network. Gated on four cases: a confirmed booking tomorrow blocks, a **pending** one blocks, a **past or cancelled** one does not (a naive `status != cancelled` check would lock every account that ever booked), and a **bystander's** future booking does not | ✅ **L2** |
| 49 | `LegalConsentText` and `AboutScreen` are justified by a11y and asserted by none | ~~2~~ → **1** | `legal_consent_text.dart` rejects `TapGestureRecognizer` in its own docstring because a recognizer span has no semantics node and no 48px box — and `grep -rn LegalConsentText mobile/test` returned **nothing** until A11 put it in the width gate. `tap_target_test.dart` and `label_test.dart` are hand-maintained component inventories and neither gained an entry, so the counterfactual is argued against a test that would not have measured the widget either way. Two specific properties go unverified: that a screen reader receives **two separately-activatable link nodes** rather than one merged sentence (`Semantics(container: true)` leaves `explicitChildNodes` at `false`), and that the `Wrap` does not clip at 200% text on 375px — where `pro_register_screen` now adds a third instance inside a dense form. **A11 C2 answered the second of the two**: the widget is in `layout_test.dart`'s inventory and is **green at all six** width×scale configurations, 360 through 390 at 1× and 2× — the `Wrap` does what a `Wrap` is for. Recorded because a measured green is a result; the row stood open on an unmeasured suspicion, and the suspicion was wrong. **The semantics half is still unasserted** — nothing yet checks that a screen reader gets two separately-activatable link nodes rather than one merged sentence | *B7.12* (#683) — `LegalConsentText`'s two link nodes are asserted (`legal_consent_semantics_test.dart`); `AboutScreen` remains |
| 50 | Phone sign-in created a user it never registered | ~~1~~ → **0** | `MockAuthService.verifyOtp`'s `orElse` built a `User` and returned it **without `MockData.users.add`** — unlike the e-mail and social paths twenty lines below, which both do. So a phone sign-in on an unknown number produced a live session for an account that was not in the mock database: `deleteAccount`'s `removeWhere` was a no-op on it, and anything reading the user list could not see them. **Found by L2's gate asserting that a REFUSED deletion leaves the account intact** — it could not, because the account had never been there. A three-line orElse, wrong since the mock was written | ✅ **L2** |
| 51 | A gap written as `spacing:` was invisible to the literal firewall (§5) | ~~21~~ → **0** | the sweep scanned `SizedBox(…)` and `EdgeInsets.*` and §20 called it *complete*. `Wrap` has always had `spacing`/`runSpacing` and Flutter 3.27 put `spacing` on `Flex`, and neither was ever looked at — **21 raw literals across 11 files**. Nineteen were already the token's value (8, and one 4): invisible rather than wrong, and their conversion moved nothing. Two were not — `spacing: 10` on the booking hub's slot chips and `spacing: 6` on the appointment card's service pills — both off the 8pt grid §5's own header outlaws by name (*"10, 14, 18, 20 are not spacing values"*). Both to `spacingS`, because 8 is what the other nine wraps already used and because widening a chip grid is the wrong direction in a slice about a 360dp screen. Zero goldens moved *at the time*: neither changed site was inside any of the 26 pictures then — C7 has since photographed `appointment_card`'s wrap inside `consumer_my_bookings_w360_x2.png`, so the 6→8 value is **baselined, not verified against the old one**. Pinned by a sixth rule in `design_system_pin_test.dart` | ✅ **A11 C3a** |
| 52 | The OTP box clipped its own digits, on every device, at 1× | ~~2dp~~ → **0** | `Container(width: 50, height: 64)` around a `headlineMedium` `TextField`. §13.3 forbids a fixed height around text in writing — and this was not a clip *waiting* to happen: measured at the moment the height came off, the field wants **66.0dp at 1×** and had 64, and **99.0dp at 2×**. So ~2dp of every digit was cut, always, and 825 tests and 26 goldens were silent, because a fixed bound does not overflow — it clips. The **width** had no written rule to break at all, which is why it survived every gate: every bullet in §13.3 was vertical. §13.3 now carries the horizontal twin, and `OtpCodeRow` is in the `tap_target` and `text_scale` inventories | ✅ **A11 C3c** |
| 53 | `phone_login_screen` pushes a route the router does not declare | **1** | `phone_login_screen.dart:57` does `context.push('/verify-otp?phone=…')`, and neither `app_router.dart` nor `pro_router.dart` declares that path — it resolves to go_router's error page. **Doubly dead today**: `PhoneLoginScreen` is itself referenced nowhere in `lib/`, and both OTP screens are deliberately dormant (`app_router.dart:32-34`, `pro_router.dart:61-63` — kept for the phone-OTP revival, which the SMS decision puts behind WhatsApp + an African aggregator). So it cannot fire, and it is a live 404 the day it can. Found by A11 C3's census and **recorded rather than fixed**: wiring a dormant auth flow is a product decision, not a width fix | *new — decide with the phone-OTP revival* |
| 54 | Web's tab strips have mobile's defect and web's gate was standing on one of them | **5 strips · 1 live** | mobile's three clipping `TabBar`s are mirrored on web as five hand-rolled `<button>` strips, all **byte-identical** `flex gap-s border-b border-divider` with no `flex-wrap` and no `overflow-x`, so a `<button>` flex item's `min-width: auto` pushes the page sideways rather than clipping — the exact inversion of mobile, which clips silently. The census found two by reading; `grep -rn "flex gap-s border-b border-divider" web/components` returns all five in one line (C8d's correction). **This row's stated REASON was also wrong, and B9 measured it:** `type-overflow.spec.ts` did not run `PUBLIC_ROUTES` only — it already logged in, and one of its two authed tests stood on **`/pro/rendez-vous`, the page carrying the first strip, asserting a computed `line-height` and nothing else.** The gate existed and looked away. Measured in a browser rather than computed at 375: only strip #2 is live, **340px of 327** — 13px, not the ≈41 the arithmetic predicted — and the other four are latent. The « two surfaces, two answers » divergence is overstated too: `RevenusClient.tsx` is a `ChipButton` pill row, not this control. **Closed by B9** — one shared `<Tabs>` that WRAPS (a desktop has no swipe affordance, and A11 C4 recorded its scrollable strip putting « Tous » off-screen at 200%), plain buttons in a named `role="group"` rather than ARIA tabs, `min-h-12` for the 48px floor all five missed, and the authed routes promoted to matrix entries with `setup` steps. The web register carries the detail: WEB-SYSTEM §15 row 28. Full account: `web-b9-tabs.md` | ✅ **B9** |
| 55 | A `Tab`'s box is 46dp, under §13.2's floor — and the guideline passes | **0** | `_kTabHeight` is **46.0** (`tabs.dart:30`), a framework constant with no override short of `Tab(height:)` at every call site, and every tab in the app measures exactly that. A11 C4 put the first `TabBar` any a11y inventory has ever held into `tap_target_test` expecting a red, and `androidTapTargetGuideline` **passes in both scrollable and fixed mode** — it evaluates semantics nodes, not that box. Recorded because the arithmetic says it should fail and the measurement says it does not: the fix for a number that is already correct is nothing. Related, and still a genuine platform limit: a `Tab` cannot grow with the text scale, so `titleSmall` at 2× is 40dp inside 46 — it survives §13.3's 200% by 6dp and clips above ≈2.3× | ✅ **A11 C4** — *measured green* |
| 56 | `AppSearchBar` — two §13.3 defects in a widget no row had named | ~~2~~ → **0** | the home screen's third overflow, and the one nobody was looking for. `Text('Rechercher un salon…')` had no `Expanded`, no `maxLines`, no `overflow` — it wanted **277dp** at 200% and had 202, and ran off the side of the pill (75/60/45dp at 360/375/390). And `height: 48` was a fixed height around text, §13.3's *written* rule, with `bodyMedium` at 2× measuring 40dp inside 46 of usable box: it survives 200% by 6dp and clips above ≈2.3×. Now `Expanded` + a **declared** ellipsis — placeholder copy in a fixed-shape pill is the one place in A11 where an ellipsis is the right answer rather than the false fix — and `minHeight` | ✅ **A11 C5** |
| 57 | The text-scale gate measured a font and a width that do not ship | ~~2~~ → **0** | `text_scale_test` pumped `CompactAppointmentTile` at `SizedBox(width: 340)`, **wider than every width the tile is ever given** — home computes `(w × 0.86).clamp(280, 360)` → 309.6 at the floor, the salon page `(w × 0.75).clamp(260, 340)` → 270. Green about a configuration that does not exist: the same vacuity class §20 names, one level subtler than "unbounded". Narrowing it to 270 produced a 58dp overflow that **Roboto does not produce** — because the file also loaded no font, so it was measuring the placeholder square glyph C2 banned, in a second file nobody had checked. Both fixed together: `pumpAtTextScale` now pins the family and **refuses to run** unless `loadRealFonts()` has been called, so the fallback cannot return silently | ✅ **A11 C5** |
| 58 | A `Wrap` with `spaceBetween` shrink-wraps, and the gate cannot see it | ~~1~~ → **0** | `SectionHeading`'s first version rendered « Voir tout » snug against the title instead of at the right edge: a `Wrap` sizes to its content under loose constraints, so `spaceBetween` had no free space to distribute, where the `Row` it replaced defaulted to `mainAxisSize: max`. **The layout was correct and only the alignment was wrong**, so nothing in 838 tests objected — it was caught by looking at the regenerated `consumer_provider_detail.png`, which is the whole argument for §20.1's "look at every changed PNG" rule. Fixed with `SizedBox(width: double.infinity)` | ✅ **A11 C5** — *caught by the eye, not the gate* |
| 59 | `contentMaxWidth` was named in §10 and implemented on neither surface | ~~2 surfaces~~ → **0** | §10 has said *"text and forms never stretch past it"* since it was written. Mobile had **nothing** — 19 `static const double`s in `AppTheme`, all spacing/radius/icon. Web had `content: '720px'` hard-coded in `tailwind.config.ts`, under a comment admitting it stood in for §10. So the one dimension the design system names was prose on one surface and a literal on the other, agreeing by luck. C6 gave it an upstream: a fourth token family (`LAYOUT_KEYS`), `AppTheme.contentMaxWidth`, `ContentWidthCap` at the two phone roots, and the web config reading the generated value. Note what made the order forced — `tokens.mirror.test.ts` refuses any `AppTheme` scalar no family claims, so **the Dart constant could not exist until the web family did** | ✅ **A11 C6** |
| 60 | No test renders an app root, so anything wired there is unmeasurable | **1 structural gap** | `grep MyweliApp mobile/test/` returns only the docstring that quotes this grep. Every golden builds its own `MaterialApp` (`golden.dart`), every widget test goes through `wrapApp`, and **neither has a `builder:`** — so `MaterialApp.builder`, `ReduceMotionObserver`'s placement, and now `ContentWidthCap` are all invisible to the suite. It is why the spec's *"the unchanged golden suite is the no-regression proof"* was true and **vacuous** for C6: zero baselines moved because the cap is in no tree any of them photographs. Held today by source pins (the `motion_test` idiom) plus component tests, which is a proxy, not coverage. The real fix is a shell that renders at a device width — `test/a11y/` currently inherits `flutter_test`'s 800×600, wider than anything this product ships on — and that is its own slice, already filed in `mobile-a11-width.md` §8 | *new — the shell should pin a real width* ✅ **Closed by A12.** `pumpForA11y` now pins 360×1600, which converted `contrast`, `label` and `tap_target` in one edit; `feedback` and `motion` took per-test pins. **6 of 11 → 11 of 11.** It found three reds and **not one was a product bug**: `tap_target` pumped a four-label `TabBar` with `isScrollable: false` — a bar `lib/` has not had since C4, and one that overflows at 360 — and `motion` tapped `Offset(700, 400)` for "the right 65 %" of an 800dp surface, which at 360 is off-screen, so two assertions read 0.0 pages. A guideline asserted against a layout that cannot render is not a measurement. |
| 61 | A slice fixed fourteen defects and moved three pictures | ~~14 fixes / 3 baselines~~ → **5 new baselines** | the coverage arithmetic nobody had done. A11 closed fourteen layout defects and the entire golden suite moved **three** files *(the C7 figure; the slice finished at **eight**, six of them moved by one shared button label)* — and `consumer_home.png` moved **zero bytes** while C5 was rewriting two of its sections, because the golden pumps it **signed out** and both headings sit behind `isAuthenticated`. Five fixes were photographed by nothing at all; four more are the identity at 1×, so no picture in the repo could see them at any width. C7 added five baselines at the **360 floor**, three of them the repo's first at **200% text**. The lesson generalises past A11: **a suite of 26 pictures all taken at one width and one text scale is not coverage of a design system that defines a range and calls 200% a first-class input** | ✅ **A11 C7** |
| 62 | At 200% text, several labels break mid-word — and the gate permits it | ~~4 measured~~ → **4 fixed** | found by looking at C7's first 2× pictures, which is the whole argument for §20.1's review rule. « Salon Ex/cellence » · « Prom/o W… » · « Appel/er » · and a DATE broken as « 13/03/20 » / « 26 ». **C8 fixed the two that were unarguable** — a date and a control's label — and left the two « headings » to the slice that would decide whether a heading may break. **A13 closes them, and the row had one of them misfiled.** The story card is not a heading: `announcement_stories.dart` wraps it in `Semantics(button: true)` + `InkWell`, so its title IS the control's accessible name and §13.3's *"any control's label"* already forbade it. Only the salon header was ever the heading question, and §13.3 is amended: a salon's NAME may not break either, because it identifies the business a user is choosing. **Measured against the SDK's own Roboto, and the number that reframes the fix is 1.20×, not 2×**: the 64dp title box loses « Week‑End » just past 1.20×, « Nouveau » at 1.38× and « Dernière » at 1.43×. So all three titles break — swapping the U+2011 (a NON-BREAKING hyphen, which is why « Week‑End » is one token) for a breaking one fixes **one of three** — and a 1.3× branch, this file's own idiom, would arrive **late**. The card's width and height track the scale instead (`textScaledBound`, returning exactly 92.0 and 126.0 at 1×, so the 1× golden is byte-identical). `ringWidth` became an argument on the way: `Container` applies `decoration.padding` on top of the explicit `Padding`, so the ring was inset twice and **the title's width depended on whether the story had been seen** (64dp unseen, 72dp seen). The salon header **stacks above 1.6×** — shrinking the 72×72 logo cannot reach the contract point (measured at 56/48/40dp it still breaks, and deleting it outright only just clears), and `maxLines: 3` moves the assertion by zero while adding 72dp to a header with **zero slack at 2×**. Full account: `mobile-a13-copy-and-breaks.md`. **Since 2026-10-11 the stacking governs only a salon with no photo**: under a cover the name has the full padded row (312dp at 360, 284 verified) and holds to 2.11× without it — row 91, [salon-cover-photo.md](salon-cover-photo.md) | ✅ **A11 C8** for two · ✅ **A13** for two |
| 63 | **Nothing had ever run this app on a device.** Eleven design slices, 881 tests, 33 pictures — and the first `adb install` was C8 | **3 defects, first run** | A11's whole thesis is that one measured point is not a range. C8 tested the thesis against itself: a 360dp Android emulator (720×1600 @ 320dpi, xhdpi — the Tecno/Infinix class the PRD names) at 1× and 200% text found **three** overflows the suite could not, in about ten minutes. All three are `RenderFlex` overflows, and the striped « RIGHT OVERFLOWED BY » banner is **debug-only** — in the release build a user installs, the content is cut off at the edge and nothing is reported anywhere. The generalisation is row 61's, one level up: a golden is a picture of a tree the test built, and a device is the only instrument that renders the tree the product builds. `mobile-a11-width.md` §6.3 records the run as a numbered note, the convention `DEPLOYMENT.md` uses — no prior slice had one to copy | ✅ **A11 C8** |
| 64 | A shared control's label could not shrink, so it pushed the control off the screen | **2 labels, every button in both apps** | `AppButton` put its label in a `Row` as a **non-flex** child, and a Row lays those out with an unbounded main-axis constraint — so the `Text` measured its full intrinsic width and the Row overflowed rather than the label shrinking. At 360dp × 200%: « + Nouveau rendez-vous » **32px** past the edge, « Voir toutes les communes » **65px**. Both are `EmptyState` actions, i.e. the one control on an otherwise empty screen. Invisible to `expectNoUndeclaredTruncation`, which walks paragraphs: this paragraph is not truncated, it is drawn in full past its parent. The label is `Flexible` now, so it wraps between words — §13.3 permits that for a control and forbids a mid-word break, and `app_button_test.dart` measures both over every `actionText` in `lib/`. The one call site that then needed a bound (`InvitationCard`'s « Refuser », beside an `Expanded`) took six tests down instantly, which is why the assertion is left loud rather than absorbed by a `LayoutBuilder` — that cannot answer intrinsic queries, and `IntrinsicHeight` is used twice in `lib/` | ✅ **A11 C8** |
| 65 | The screens people **sign in on** were measured at no width | **2 screens × 3 widths** | `layout_test.dart` has nine subjects and neither login is among them; the goldens held a `consumer_login.png` and **nothing for the pro app at any width**. So the pro login's « Pas encore de compte ? » + « S'inscrire » — a centred `Row` holding a sentence and a `TextButton`, neither able to give way — ran **149px** past a 360dp screen at 200% text (134 at 375, 119 at 390). The overflow barely moves with the width, which is the signature of content with a fixed intrinsic width: not a layout that adapts badly, one that does not adapt. It is the last line of the first screen a pro ever sees and the only route from it to registration; `pro_register_screen.dart` held a byte-identical copy. Both are one `AuthSwitchPrompt` now — a `Wrap`, the same fix §13.3 already takes for headings, with the same load-bearing `SizedBox` (a Wrap shrink-wraps, so centring inside one centres nothing). `auth_layout_test.dart` measures three screens × {360,375,390} × {1×,2×} | ✅ **A11 C8** |
| 66 | A form dropdown is as wide as its longest option, whatever the screen is | **3 of 3 phone forms** | `DropdownButtonFormField` sizes its button to its **widest item's** intrinsic width unless told otherwise, so « Institut de manucure » pushed the « Type d'entreprise » field **79px** off a 360dp screen at 200% text — and every other phone dropdown in the app had the same latent defect, none of them setting `isExpanded`. Fixed at all three; held by a **discovered-not-listed** source pin in `design_system_pin_test.dart`, so the fourth dropdown written is the one it exists for. The admin console's bare `DropdownButton` is excluded on purpose and by the same reasoning as row 51's cap exclusion — §10 leaves that surface uncapped, and stretching a filter would fill the filter bar | ✅ **A11 C8** ⚠️ **Row 68 re-opened this widget and the two rows disagreed (A12).** Resolved here: row 66 is right about the DROPDOWN — §10 leaves admin uncapped and stretching a filter would fill the bar — and row 68 was right that something is wrong there, but named the wrong thing. Its « bare `DropdownButton` in an unbounded `Row` » is **bounded**: `admin_scaffold.dart:98` is a `Container(height: 64)` whose Row holds a `Spacer()`, which cannot exist under an unbounded main axis. The real defect is that **fixed `height: 64`** around a `headlineSmall` title — 64.0dp of line box at 2×, exactly at the boundary — and it is a §13.3 fixed-box case on a surface §10 excludes, so it stays open as admin work rather than phone work. |
| 67 | The adversarial review found **two regressions the slice itself introduced**, and six gates that could not fail | **2 + 6, all after green** | run once `flutter analyze` was 0 and 881 tests passed, which is the only time it is worth running. **`ContentWidthCap` made `MediaQuery` lie** — `MaterialApp` publishes the WINDOW size, the cap narrowed the tree, and nothing reconciled them: on a 1200dp window a screen under the cap read `size.width == 1200` inside a 720dp box. `story_viewer.dart` splits its prev/next zones at `size.width * 0.35` against a LOCAL tap x, so the back zone became **58%** of the visible story and a tap left of centre went backwards; `_FullScreenGallery` sized its image from `size` and overflowed its own dialog. **`SectionHeading` dropped 8dp on six headings** — the `_SectionCard` it replaced padded `vertical: spacingXS` *unconditionally*, outside its `InkWell`, and the extraction moved it inside the `onTap != null` branch; only 1 of 7 salon sections is tappable. C5 regenerated `consumer_provider_detail.png` in the same commit, so the loss was written into the baseline **as truth** — §20.1's named failure mode, caught by reading the diff rather than by any assertion. Six gates were vacuous: the cap's root pin read raw bytes and both roots carry the string in a comment as well as in code; `button.right <= 360` cannot fail because `EmptyState` centres in 296dp; the gutters test asserted about its own fixture; `didExceedMaxLines` is false whenever `maxLines` is null, so it passed the ellipsis fix it forbids; 18 auth tests had no assertion that the screen rendered; and `openEarningsAll` passed on the error branch, where a golden photographs immediately after | ✅ **A11 C8d** |
| 68 | Twelve screens still break at 360 × 200%, and one harness is why | ~~12 screens, 0 gated~~ → **20 swept, 18 fixed, 7 refuted** | the census `layout_test.dart` and `auth_layout_test.dart` do **not** cover — twelve subjects × the same shapes this slice has now fixed four times. The systemic cause is one line: **`pumpAtTextScale` never pinned a surface**, so every component test that claims 200% coverage ran on `flutter_test`'s **800×600** — wider than any phone sold. The repo therefore had 360dp coverage and 2× coverage that *never intersected* outside the gate's twelve subjects. Fixed in C8d (it now pins 360, and all 160 a11y tests still pass — strictly stricter, at no cost), which is what makes the twelve findable. Ranked by how early a user meets them: **booking confirmation**'s three money rows, unflexed, ~190px over on the screen immediately before payment · **`provider_list`**'s `CommunePill` + `Spacer` + count · the **pro dashboard**'s `_StatCard` header (« Aujourd'hui » needs 165dp of a 126dp tile) and its `childAspectRatio: 1.1` action grid, whose tile height is frozen at 144dp forever · the **reschedule** time picker's hard `80×48` box around `« 14:30 »`, which needs 80.4dp at 2× and **clips silently** · **service list**, **deposit settings**, the **booking hub**'s pinned « Total » bar, the legacy **service picker**, **availability**, and `NotificationTile`, whose `Expanded` title is crushed to ~30dp by an unflexed timestamp — a legibility defect no assertion in this repo can see, because the truncation *is* declared. Plus the **admin audit filter**, a bare `DropdownButton` in an unbounded `Row` inside a fixed 64dp bar, where `isExpanded` would assert rather than help. **Recorded, not fixed:** these are twelve screens outside A11's stated subjects, and thinning them into the end of this slice would be the hollow pass the full-depth rule forbids | *next — its own slice* ⚠️ **C8f — no longer a prediction.** The iOS run (`iPhone 13 mini`, a true 360×780pt surface) reproduced finding #3 **at the contract point**: at `accessibility-large`, which Flutter maps to **≈1.95×**, the pro dashboard shows Flutter's striped banner on three of its four `_StatCard`s — « Aujourd'hui » + calendar **16px** over, « En attente » + dot **2.6px**, « Aujourd'hui » + `$` **16px**; at ≈3.12× the same cards run **91px** and **31px**. The census derived that statically (« Aujourd'hui » wants ~165dp of a 126dp tile) and the device agrees. **And a thirteenth, which a horizontal census could not find:** `EmptyState` overflows **vertically by 3px** at 1.95× when its description wraps far enough — a shared component on every empty screen in both apps. Recorded, still not fixed, for the reason above. ✅ **A12 closes it, and corrects it.** The row was assembled by READING `lib/`, not sweeping it, and a balanced-paren sweep found **20** of the unflexed-row shape where this named 9, and **16** fixed boxes where it named 2. Four of its figures were also wrong, every one re-derived against `layout_test.dart`'s recorded 72.2dp and the device's 16px/2.6px: the `_StatCard` label wants **~141dp** not 165 (computed at the wrong font size — `bodySmall` is 12), booking confirmation is **~123px** over not ~190, `NotificationTile`'s title keeps **~86dp** not 30, and the 80×48 slot box **fits at 2×** (~72dp) and bites at ≈2.2×. The admin entry contradicted row 66 and its « unbounded Row » is bounded — see row 66. Final triage: 13 defects fixed from the sweep and **7 of shape 1's hits refuted** (rating rows, and blocks the matcher mis-attributed) — **the two do not sum to 20**, and the first draft said they did: two of the 13 hold a single `Text` and are shape-4 hits reassigned into shape 1's triage, which is this row's own error class committed inside its correction. Five more defects arrived after the sweep closed — two the device found in the salon grid (row 72), three the adversarial review found (`AppointmentCard`, `NotificationTile`, the booking-confirmation service row) — for **18 fixed**, and every one needed an instrument the sweep did not have. Full account: `mobile-a12-census.md` |
| 69 | Two defect classes no assertion in this repo could see | **2 rules, 2 primitives** | §13.3 said *"a box that contains text may not have a fixed height"* since A5 and nothing enforced it; and a FLEXED label starved by unflexed siblings spends its declared ellipsis on a squeeze it did not choose, which `expectNoUndeclaredTruncation` skips **by design**. So `NotificationTile`'s title was unreadable and the dashboard's `childAspectRatio` tile was frozen at 143.6dp at every text scale, both green. A12 adds **`expectNoLegibilityCrush`** — flexed **and** `didExceedMaxLines`, the second precondition being the whole design, since without it every framing fires on `CommunePill`'s correctly-narrow « Cocody » — and **`expectNoVerticalClip`**, one pump of `getMaxIntrinsicHeight(size.width) > size.height`, vertical only because the horizontal twin is true of nearly every sentence on a phone. Plus a `childAspectRatio` prohibition pin, red at 2. `kMinLegibleChars = 8` was **measured, not chosen**: report-only first, then set strictly between the worst defect (7 chars, the salon app bar) and the best legitimate (9, a review tile) — a **one-character margin**, recorded rather than smoothed over | ✅ **A12** |
| 70 | The gates had no gates | **6 self-tests** | every assertion in `_a11y.dart` runs across the width matrix, where green is the right answer and a useless one — a helper that cannot fail is indistinguishable from one that passes, and row 67 records six shipped in a single slice. A12's two primitives were **wrong three times between them** before `primitives_test.dart` existed: `_prefixWidth` measured a single line and called a `maxLines: 2` header a crush; `_isPainted` needed three attempts because `tester.allRenderObjects` walks everything LAID OUT and `DropdownButton` builds every item into an `IndexedStack` — `RenderIndexedStack` is not the marker, `RenderObject.paintsChild` is not overridden by `_RenderVisibility`, and the answer is both plus an **element** walk. Each false positive is now a permanent subject. **A fourth, the other way round (2026-11-27, row 100):** `_prefixFits` gave the prefix the paragraph's `maxLines` but not its ellipsis, so a label with an ellipsis and no `maxLines` was measured as if it wrapped, and every one passed. That was a false negative, which no false-positive subject could have caught. Its falsifier is a subject now | ✅ **A12** |
| 71 | The §5 spacing pin cannot see a compound name | **6 swept · 4 converted** | the sweep's regex was `\b(?:run)?[Ss]pacing: \d`, and `\b` cannot fire inside `crossAxisSpacing` — so a grid's gaps were invisible to a sweep §20 calls complete. A12 converted the dashboard's two in passing. **A13 closes it, and the obvious widening was a trap worth recording**: `[A-Za-z]*[Ss]pacing:` reds on **seven `letterSpacing:` lines** in this very corpus — the exact false positive the original `\b` existed to prevent, so that widening would "close" the gap by reintroducing the bug. The pattern names the compounds explicitly instead: `(?:\b(?:run)?|(?:cross|main)Axis)[Ss]pacing:\s*\d`, with `\s*` closing a wrapped-argument hole nothing exploits today. Red at **4**, all `10` — not on the scale at all — in `pro_photos_screen.dart` and `mock_image_picker_sheet.dart`, converted to `spacingSM`. **This row's own attribution was also wrong:** all four `10`s are in the corpus, and the `features/` pair are `12`, not `10`. And the sweep had **no non-empty corpus guard of its own** — it was borrowing the credibility of the `childAspectRatio` and animation pins from the same `group`, which is §21 row 67's failure mode; it has one now | ✅ **A13** |
| 72 | A fix that no test could execute, and the threshold that undid it | **1 screen, 2 defects, 55px** | A12 fixed the salon grid — `childAspectRatio: 0.75` → `ProviderCard.gridHeight` — and the device then showed « BOTTOM OVERFLOWED BY 55 PIXELS » on both cards at ≈1.95×, *after* the fix. **No test in the repo could have seen it**: `_isGrid` starts `false`, so `layout_test`'s salon-list subject and every other test measured the LIST branch, and the grid fix was never once executed by an assertion — the vacuity class §20 names, reached through a toggle rather than an empty state. The cause is two formulas in one file that disagreed: `gridHeight` is `142 + 68 × scale` (from the COMPACT image floor) while `_buildGridCard` decided compact with `maxH < 260`, a raw dp number; they cross at **≈1.74×**, above which the card drew the 180dp roomy image inside a box measured for the 110dp one. `compact` is now `maxH < carouselHeight(context)` — the roomy layout's own height — and the compact image takes what is LEFT after the text rather than `maxH × 0.56`. Fixing the height exposed a **second real defect** underneath, which the device had also shown and `expectNoLegibilityCrush` then reproduced: a 360dp two-column cell gives the salon's NAME 140dp, which holds 8 characters only to **1.90×** — under the ≈1.95× contract point, hence « Salon … » where a name should be. The crossing moves with the WIDTH (375dp holds to 2.00×, 390dp past it), so the rule is about the cell: `minGridCellWidth`, one column below it. **And the third instrument that was wrong first:** `text_scale_test` already guarded this class with `carouselHeight >= 260`, a proxy — which is exactly what let it through. See §13.3's new rule | ✅ **A12** |
| 73 | **Flutter's own date picker cannot show a date at 200% text** | **5 screens** | found on a device during A12's run, on the consumer booking flow: at `accessibility-large` (≈1.95×) on a 360×780pt iPhone, Material's `showDatePicker` calendar renders **20, 22, 23, 24, 25, 26 as a single digit** — « 2 21 2 2 2 2 2 ». Only 21 survives, because « 1 » is narrow. The user cannot tell one day from another on the screen where they choose their appointment. **It is not our widget and not our theme** — `AppTheme.datePickerTheme` sets colours, shape and elevation only, and never a `dayStyle` or a size. It is arithmetic: Material caps the dialog near 328dp, seven columns of ~46dp, and a two-digit day at ≈1.95× does not fit its cell. **More width is not available**, which is the fix §13.3 mandates everywhere else, so this needs a product decision rather than a layout change — an input-mode fallback above a text scale, or our own picker. Reachable from `booking_hub`, `pro_manual_booking`, `pro_journal` (×2) and `availability`. — **A14a closes it, and the row was accurate**, which is rare enough here to say: the day list, the theme's exoneration and all five call sites check out. Two things it did not contain, both measured by the gate before anything was built: the defect is **1.5dp** — « 20 » had **35.4dp and needed 36.9** — and it is **360-only at 2×**, since 375 and 390 both pass, so *"Material caps the dialog near 328dp"* reads as universal arithmetic when the dialog is also screen-relative. **The fix is not the full-screen route**, which buys ~0.9dp: it is owning the cell. `_WeekStrip`'s pill needs `max(32, scaledLine + spacingS)` = **48dp at 2×** against 46.9dp of column *because a circle must stay square*, so the day cell is a **rounded rectangle** that takes the column's full width and grows only downwards. Recorded rather than hidden, and the same trade `_WeekStrip` and WEB-SYSTEM row 7h already took: **seven 48dp targets need 336dp plus padding, which no 360dp phone has**, so §13.2's floor is unreachable horizontally for any month grid — height floored at 48, width grid-bound, the whole cell tappable. Gated by `expectTokensWhole` (shipped by A14a as `expectDayNumbersWhole`; A14b renamed it when the time picker needed the same predicate, and every reference here follows the symbol that exists), which exists because none of the three near-miss helpers could see this (the crush gate's 8-character floor is above a two-digit day; `expectNoMidWordBreak` skips the `maxLines: 1` paragraphs a day number is) and which is **proven falsifiable in three directions** per row 67. The first picker golden in the repo, at 1× and 2×. **Re-verified on the hardware that found it** — same iPhone 13 mini at `accessibility-large`: « 20 21 22 23 24 25 26 » | ✅ **A14a** |
| 74 | **Every app-originated booking showed the pro « Client » instead of a name** | **1 field · 3 screens · every booking** | found by row 41's own golden, and it is not a mock gap. `booking_service.dart:123` writes `'clientName': null` for **every** booking made through the consumer app — only the pro's manual-booking route supplies a name — so a salon saw the placeholder for the majority of its book. **The erasure pre-check came first and cleared**: `eraseUser` hard-deletes the identity row and there is no foreign key from `appointments.user_id`, so nothing resolves and no name can be resurrected. **But the fix is neither a `users` join nor `clientName`.** `appointment_card.dart:265` gates the « Réservé par votre salon » badge on `clientName != null`, so filling that field would have fired the badge on every booking and overloaded one field with two meanings; and `salon_clients.display_name` already holds the real name, written at booking time and already anonymised by erasure. So a **new `clientDisplayName`**, surfaced through the one hook both pro reads funnel through. **The erasure test then taught us the safety is THREEfold**: a draft asserting the field equals the anonymous label went red, because `anonymizeUser` also nulls `salon_clients.user_id` — so after erasure the booking cannot resolve to the client row at all. It **joins the off-day mask** (BACKEND.md T40/R4a): a name is contact data of a different kind but the same purpose, and an own-scope Collaborateur browsing days they do not work would otherwise rebuild the client base one date at a time. T40 now STATES that rule rather than leaving it inferred — before A13 there was no name to mask, so the mask's scope had never been decided, only observed | ✅ **A13** |
| 75 | **`table_calendar` is text-scale-blind, and one of its rows clips at 1×** | **3 call sites · 2 live** | found by A14a while deciding whether to reuse it. The package contains **zero** `MediaQuery`, `textScaler`, `maxLines` or `FittedBox` anywhere in its `lib/`: `rowHeight` is a fixed `52.0` and `daysOfWeekHeight` a fixed `16.0`, and `table_calendar_base.dart` sums them into a `SizedBox(height:)` — the exact fixed-box-around-text shape §13.3 forbids and row 69 built a gate for. `CalendarBuilders.prioritizedBuilder` **cannot save it**: the builder's result is inserted as the *child* of `SizedBox(height: rowHeight)`, and a child cannot make a `SizedBox` taller. Its cell is also **~39dp** after `cellMargin: EdgeInsets.all(6.0)` — **narrower than the ~46dp Material was already failing at**, so the row 73 defect is reproduced inside it. **And the weekday row clips at 1×, today**: `daysOfWeekHeight: 16.0` around a ~20dp line, on `date_time_selection_screen` (consumer funnel) and `appointment_calendar_view` (pro). Nothing has ever measured it — no golden, no a11y subject. The third site, `booking_journal_screen`, is `FeatureFlags`-dead. Not folded into A14a: replacing it reaches two more flows with their own states and event markers | ✅ **A14c** — all three converted, `table_calendar` gone from `pubspec.yaml`, and the weekday clip **measured at last**: « lun. » needed 20.0dp in a 16.0dp box, at **1×**, on all six configurations. The reason it escaped for so long is one line — Calendrier is `TabController` index 0, and both instruments aimed at the screen called `openProList(tester)` as their second statement, whose whole job is to tap away from it. Converting found three more the clip did not: the page had **no room for an honest calendar** (`rowHeight: 52.0` cannot overflow), the 40dp was **width** from triple-counted chrome (37.7dp a column against the 44.9 A14a requires, so « 15 » wrapped), and **pull-to-refresh was dead on quiet days** because `BrandRefresh`'s only scrollable was a `ListView` the empty branch replaced. Plus a salon with nothing booked **could not open its calendar at all** |
| 76 | **Nothing decides how far ahead — or how soon — a salon accepts bookings** | **the consumer funnel · both ends of the window** | *(body rewritten by A14d; the original framed it as « **2 screens**: `booking_hub_screen` over **365 days**; `date_time_selection_screen` over **90** », and **A14c deleted `date_time_selection_screen`** — `booking_horizons.dart:7` records « its 90 died with it » — so that half is moot. The row stayed open on its other half, which is the slice.)* **There is no server-side bookable-horizon rule at all** — re-verified 2026-07-31: a grep of `backend/` for `bookingHorizon|horizonDays|maxAdvance|advanceBooking|leadTime` returns nothing, and `slot_service.dart` holds no `Duration(days:)` bound anywhere, so **a client may request slots for any date in any year and the server will compute them**. A14a named the constants rather than reconciling them, because reconciliation is a product question and not a refactor. **Scoping the answer found the near end has the same defect**: `slot_service.dart:101-105` enforces a minimum notice as a bare `60`, with no constant, no setting and **no test**, duplicated independently in `mock_appointment_service.dart:358-361` as `Duration(hours: 1)` — so mobile's mock and the API agree only by coincidence. The window is unspecified at **both** ends, which is why A14d ships both | ✅ **A14d** — `bookingHorizonDays` (1..730, default 365) + `minimumNoticeMinutes` (0..10080, default 60) on `Availability`, enforced in `SlotService.availableSlots` for **client paths only**: the salon's own manual booking and its own reschedules stay exempt, because the salon owns its calendar. Both defaults preserve the previous behaviour exactly, so **no salon's calendar changed on the day it shipped** — the feature is the ability to change them. **The near end forced a restructure**: the rule was « for today, only starts ≥1h from now », computed as minutes past salon midnight and null on every other day — structurally incapable of a notice longer than a day, since a 48-hour salon must exclude tomorrow. One absolute instant says both, and the old 1h behaviour (which had no test in its life) is pinned first. **Four traps, each watched red**: the server's `replaceAvailability` allow-list and mobile's `toJson` both silently erase an unlisted field (proven — written 30/120, read back 365/60); `invalid_state` does **not** map to 409 on the booking route, so `beyond_horizon` would have shipped as a 400; and `SlotPicker.horizon` had existed since A14c with the docstring « A14d makes this per-salon » while **neither call site passed it** — a defaulted parameter no behavioural test can see, now pinned at the source. **An empty day gained four reasons** where it had one: beyond the horizon names the last bookable date, inside the notice names the delay, a full day says so, a past day says it has passed — each with a one-tap jump, none with a « Réessayer » that could never succeed. Web needed its missing FOURTH state first (`fetchSlots` collapsed every failure into `[]`, the same defect A14c fixed on mobile) and six French sentences stopped claiming someone had taken a slot that was never taken. Along the way: blocked dates were stored as the **UTC** calendar day of a salon-midnight instant, so a UTC+1 salon blocking the 15th closed the 14th — fixed ahead of A14e in its own PR, and the availability screen got its first golden and first layout subject |
| 77 | **Flutter's time picker does not clip — it refuses to scale, and no gate here can fail on it** | **6 call sites · 8 (site, route) pairs over 5 routes** | found by A14b while scoping the time half of A14, and it is a *different* defect from row 73 rather than its twin — borrowing row 73's framing would have been false. Four mechanisms, each verified against Flutter 3.38.6: (1) **`time_picker.dart:387` passes `textScaler: TextScaler.noScaling` to the hour and the minute as a LITERAL** — in dial mode those are `displayLarge`, 57sp on a 64dp line, inside a hard-coded 80dp box, so the dialog's largest text is byte-for-byte the same size at 100% and at 200%. **That is worse than a clip, because a clip is visible.** :528 does it to the separator and :2263 wraps input mode in `MediaQuery.withNoTextScaling`. (2) it **caps its own container at 1.1×** (`:2544-2552`, with Flutter's own comment admitting why), and to height only — portrait width stays the literal `310`. (3) its dial numbers *do* scale, to 2×, on rings a fixed **28dp** apart (`_kTimePickerInnerDialOffset`), and `dialTextStyle` is `bodyLarge` — **our** `bodyLarge`, wired at `app_theme.dart:212` — so 2× puts a **48dp line box on 28dp of radial gap**. Labels are painted centred on the ring (`:1082`), so the two boxes overlap by 20dp **at 12 and 6 o'clock**, where the radius is vertical — two earlier drafts said *"at every clock position"* (which treats a radial constant as vertical everywhere; at 3 and 9 the governing dimension is glyph width and the boxes do not meet) and estimated *"~4dp of painted ink"* (which read a 32sp font size as 32dp of ink — cap height is ≈0.71 em). **Whether the glyphs touch was never measured.** What is derivable is enough: the dial reserves 28dp of radial room for text occupying 48. (4) **no assertion in this repo can fail on any of it** — the dial is a `CustomPaint` inside `ExcludeSemantics` with `excludeFromSemantics: true`, and every helper in `_a11y.dart` walks `RenderParagraph`s, of which it has zero. And the theme cannot reach it: `hourMinuteSize` and `dialSize` are abstract getters on the private `_TimePickerDefaults` and appear **zero** times in `time_picker_theme.dart`, so unlike row 73's `dayStyle` this is not even *"reachable by doing the forbidden thing"* — the font is the only lever and it does nothing. — **A14b closes it.** Three house controls (leaf, range, combined), all six sites converted, **two** shipped error states deleted because the constraint became expressible: `weekly_hours_editor.dart:75`'s **bare silent `return`** (two modals, then the row simply did not change — indistinguishable from a cancel) and `availability_screen.dart:670-678`'s snackbar. A third, `pro_manual_booking`'s « … à venir. », is **kept and demoted to a drift backstop** — the spec claimed it would die and that was wrong, because the wall clock moves while the form is open. Gated by a new subject at {360,375,390}×{1×,2×} on all three controls (watched red against a fixed 24dp row) plus a source pin forbidding `TextScaler.noScaling` in `lib/` (watched red by planting one). Six goldens, and the pictures found two defects the gate could not: a date broken **mid-token** — « 11/03/2 » / « 026 » — and mismatched chip heights, both fixed with a `Wrap`. The adversarial review then found **five more the goldens could not**: an `hour: 24` from ceiling a minute component and carrying (silent — `TimeOfDay` has no assert, so « Confirmer » stayed live and `salonDateTime` rolled the booking to the next day), two closed-form `hourEnabled` predicates that marked an hour selectable when none of its minutes were, an off-grid start clamp, and an unsnapped lift in manual booking — plus a per-token vacuity hole that let the gate measure one paragraph while claiming two columns | ✅ **A14b** |
| 78 | **Blocking a week costs a week of round trips, and the destructive half is the unguarded one** | **1 screen · 2 write paths** | found while scoping A14e, and the register had no row for it because nobody had costed the gesture. `_showAddBlockedDateDialog` opens the picker, confirms, and writes — **once per day**. « Bloquer les fêtes » is fourteen full round trips, and each one is a `DELETE` of the salon's ENTIRE availability followed by a re-insert of four tables; « tous les dimanches d'août » is five, and a date RANGE cannot express it at all. Toggle is the only single mode that expresses both real jobs, and the only one that maps onto the model that exists — `blockedDates` is a list of days, not a rule. **The confirmation was on the wrong half**: adding always confirmed (A14a restored it deliberately, because the picker pops on first tap and the write is immediate and un-undoable) while removing wrote **immediately, with no dialog** — and unblocking is the direction that produces an unwanted booking. **The trap that made this a register row rather than a chore**: the picker's `firstDate` is the salon's today, so `_enabled` refuses every earlier day — a past blocked date **cannot** be in a selection. A multi-select returning the full set would therefore **delete every blocked date before today**, on the first save, with no error, and irrecoverably, because the server replaces the whole set. Invisible from the UI: past days never render in the picker, so nobody would see them go. So the picker returns a **delta**, and erasure stops being something to remember and becomes something the shape cannot express | ✅ **A14e** — `showMyweliMultiDatePicker` returning `({added, removed})`, one composer (`applyBlockedDaysDelta`) shared by the multi-select AND the per-card delete so they cannot drift, and **one confirm named by direction** — « Bloquer » / « Débloquer » / « Enregistrer » for a mixed change, with `isDestructive: false` on pure removal because opening your calendar destroys nothing. The erasure gate is watched red twice: once as a unit (`return fresh` reddens 4 of 6) and once end-to-end on what the SERVICE receives. A second mutation proves the pair is not one assertion wearing two hats — dropping the `removed` filter reddens a different test while the erasure one stays green. The save button is gated on the **delta**, never on `_selected.isEmpty`, which is the naive rule that makes « tout débloquer » unreachable |
| 79 | **An `AppBar` title ellipsizes, and at 200% text the bar has nothing left to give it** | **3 screens found in one session; the class is every title long enough to lose against its residual bar width** | found by the A14 device run (`mobile-a14-pickers.md` §35.3) on the `A11 360dp` simulator at `accessibility-large` ≈1.95×. « Dates à bloquer » renders « **Dat…** » the moment A14e's « Réinitialiser » action appears — which is precisely while the pro is mid-edit; « Tableau de bord » renders « **Tableau de b…** » beside its two icon actions; and « Nouveau rendez-vous » renders « **Nouveau rendez…** » with **no actions at all**. That third one is why this is a row and not a one-line fix: crowding is only half of it, and « move the action into the body » repairs one instance while leaving the other two. The scope is a **length** question rather than a structural one — « Disponibilité » and « Rendez-vous », on the same tap chain in the same session, fit at the same scale — so a rule has to say *which* titles are allowed to lose, not « app bars are broken ». Measured: the multi-picker's full title is **237dp** at 1.95×, its leading `IconButton` takes **69dp** including `titleSpacing`, and a `TextButton` reading « Réinitialiser » takes ~**150dp** — 456 into 360. §13.3 says text reflows rather than truncates and an `AppBar` title is the one place in the product that structurally cannot: Material wraps the title in a `DefaultTextStyle(softWrap: false, overflow: TextOverflow.ellipsis)` (`app_bar.dart` — it never sets `maxLines`, and a `softWrap: false` paragraph is single-line regardless) and the bar's height is fixed. The decision this needs is what the house rule *is* — a two-line bar at large scale, a `FittedBox`, shorter titles, or an accepted exception with a gate that pins which titles may clip. Nothing computes today: A11's §10 width gate walks `RenderParagraph`s for **overflow**, and an ellipsis is not overflow — the paragraph fits, having thrown the text away first. B11's web half already built the analogous **truncation** gate (`web-b11-reflow.md`), so the shape exists on the other surface | ✅ **A15** — [mobile-a15-appbar-titles.md](mobile-a15-appbar-titles.md). The rule is in §13.3: **280dp at the 1.34× clamp**, which is 360 minus a `leadingWidth: 48` — exactly what a `BackButton` occupies, so the 8dp it recovers were never painted in — and Material's 16dp of `titleSpacing` on each side. **`titleSpacing: 0` was built, photographed and rejected**: it buys 32dp and every title fits, but the gap applies whether or not a leading exists, so on a ROOT bar the title lands at x = 0 against a body that keeps its 16dp gutter — one screen with two gutters, on all 57 bars. And the 32dp were not comfort: at 312 the widest survivor cleared by **2.7dp**. **The scope estimate in this row was wrong in both directions and the corpus is now read out of `lib/` rather than counted by hand**: 56 title literals, not 63 — and the four that reach a bar through a picker's `helpText:` were missing from the hand count, including « Dates à bloquer », *this row's own headline example*. At the shipped budget **6 titles lost**, not 14: « Détails du rendez-vous » → « Détails », « Reporter le rendez-vous » → « Reporter », « Préférences de notification » → « Préférences », « Nouveau rendez-vous » → « Réservation », « Configurer mon profil » → « Configuration », « Horaires - {jour} » → the bare day name. **Three of those go the OTHER way on the row that opens them** — a `SettingsTile` or a button has the width to say « Préférences de notification » or « Nouvelle réservation », and a 280dp bar does not, so the long phrase moved to where the width is rather than being deleted. **The other half was never a length problem.** An action's label is scaled by the FULL system scaler while the title is clamped to 1.34× (`app_bar.dart:44`/`:1092`), so on an action-bearing bar the title is never the defect — « Réinitialiser » alone costs ~182dp of 280. Three text actions became `IconButton` + `tooltip:` (« Tout lire » ×2 → « Tout marquer comme lu », « Réinitialiser »), and the two titles this row photographed as crowded — « Dates à bloquer », « Tableau de bord » — **kept their copy**. **And one bar lost its action entirely**: « Salons & Barbiers » is 257dp and one icon action leaves 232, so the grid/list toggle moved into the results row — a control over the results belongs there anyway. It could not go in the commune row, which is already full: an `IconButton` there squeezed « Toutes les communes » to 110.8dp and reddened A12's own 8-character floor. That is the width gates catching the fix for the width gates. **A third species: a title that interpolates data promises a width it cannot keep.** The journal's « {Salon} — votre planning » fit for « Salon Excellence » and not for « Institut de Beauté Cocody Riviera », so the name moved into `_Header`'s Column and the bar says « Votre planning »; `availability_screen.dart`'s « Horaires - {jour} » became the bare day name (and took an ASCII hyphen with it — §17.1 would want « — », which is *wider*, so that repair alone would have made it worse). **Both were invisible to the corpus scan by construction** — the literal regex refuses `$`, so interpolation was the way out of every measurement in the slice. That is now its own pin. Gates: `expectAppBarTitleWhole` as a *scope* of `expectNoUndeclaredTruncation`'s predicate rather than a second one; the 15 matrix subjects are now **route-pushed** (`pumpPushedAtWidth`) because `home:` draws no leading and measured a bar 72dp wider than the product's; a corpus run over every title in `lib/`; and a `// clip-ok:` declaration with an orphan rule and a four-case fixture through the shipping scan, non-vacuous on a day when nothing declares one. New baseline `pro_journal_own_mode.png` — the T40 boundary had never been photographed. **And the device run found the gate's own blind spot, which is why row 79 could not have been closed without one.** The corpus ran every title on the widest bar it can get (pushed, action-less, 280dp) and read « Tableau de bord » (231.1dp) and « Dates à bloquer » (226.3dp) GREEN — while a phone at `accessibility-large` still rendered « Tableau de b… » and « Dates à bloqu… ». Two causes, both now closed: **the matrix gated only the 13 PUSHED subjects**, so the dashboard — a `go`-only root — was unpushed *and* ungated; and **a bar with a leading and one icon action has 232dp, not 280**, which nothing measured. The corpus now runs a **second pass beside a real icon action** for every title whose own `AppBar(` declares `actions:`, and the three root subjects are gated too. Four more titles fell out: « Tableau de bord » → « Accueil » (`/pro/profile` is reachable from that bar and nowhere else, so the action could not give), « Dates à bloquer » → « Jours bloqués » (which also stops naming one direction on a screen A14e made bidirectional), « Nouveau créneau » → « Nouveau », « Modifier le créneau » → « Modifier ». **Measured limit, stated rather than hidden**: rendering runs ~5% wide of a bare `TextPainter` — « Dates à bloquer » computes 226.3dp and paints ≈237 — so a margin under ~5% is a coincidence, not a pass; and the second pass renders ONE action, so two-action bars are held only by the matrix. Re-verified on the phone: all six bars whole. |
| 80 | **One screen hand-rolls the empty state the house already owns, and loses two of the three things it does** | ~~1~~ → **0** | found by the A14 device run on the pro **Calendrier** tab at ≈1.95×. `appointment_calendar_view.dart`'s `_emptyDay()` is a bare `Center(child: Column(...))` where `widgets/common/empty_state.dart` gives `EdgeInsets.all(spacingXL)` and `textAlign: TextAlign.center`. Both losses are visible together: « Aucun rendez-vous » wraps and line two (« vous ») sits **left-aligned under line one**, because a `Column`'s cross-axis centring centres the paragraph *box* and not its lines; and « pour vendredi 31 juillet 2026 » runs **edge to edge with ~3dp of inset** at 360dp, where a slightly longer date (« pour mercredi 30 septembre 2026 » is two glyphs more) would wrap against the bezel. **The third defect is NOT the shared widget's to fix**, and the first draft of this row wrongly implied it was: because the branch is a `SliverFillRemaining(hasScrollBody: false)` with no bottom padding, its last line is the **bottom of the scroll extent** and cannot be scrolled clear of the extended FAB — a FAB reserves ~56dp plus its 16dp margin that this scroll view never adds, and `EmptyState` has no FAB inset either. So the repair is two moves, not one, and the second has no stated contract behind it: §13 does not say what a scroll view owes a floating action button. Related: row 81 is the same screen's FAB | ✅ **B7.4** (#683) — the Calendrier and the Liste use `EmptyState`; `fabClearance` is the stated contract (§5, §13.3) |
| 81 | **The pro journal offers one action twice, and at 200% text the two controls merge** | ~~2~~ → **0** | found by the A14 device run at ≈1.95×. « Ma journée » and the **Calendrier** tab both render an empty state whose CTA pushes the new-appointment route **under** a `FloatingActionButton.extended` that pushes the same route. At default text scale they are far apart and the redundancy merely reads as generous; at 1.95× the empty state grows downwards and the FAB's top edge lands ~**3dp inside** the CTA's rectangle, so two `primary`-filled surfaces abut with no gap and read as a single broken control. The fix is to drop one, and which one is a product call: the FAB is the persistent affordance and the CTA is the discoverable one, they cannot both be right, and A11's rule about a phone at 200% does not decide it. Recorded with row 80, which is the same screen's other half | ✅ **B7.4** (#683, decision 25) — « Ma journée » keeps the floating « Nouveau » only; the three floating buttons say « Nouveau » |
| 82 | **A salon that is not yet online fails with « Une erreur est survenue. » — on both sides** | **2 write paths · every newly registered salon** | found by the A14 device run, and it is the state **every** salon starts in. A salon created through registration is `status: 'draft'`; `BookingService.book` and the pro's own `POST /providers/{id}/appointments` both refuse it with `provider_suspended` (409), which is correct. Neither surface has a sentence for that code, so both fall through to the generic snackbar: the consumer reaching a draft or suspended salon through a stale link or a favourite gets nothing to act on, and — worse — the pro filling in their **first ever** manual booking is told only that an error occurred, on a dashboard whose go-live card is meanwhile inviting them to « Complétez les étapes pour aller en ligne ». Two things need deciding together, which is why this is a row: the **copy** (« Votre salon n'est pas encore en ligne. » is not the same sentence a *suspended* salon should see), and the **code**, because `provider_suspended` currently names both a never-published draft and a banned salon and no client can tell them apart. A14d's `beyond_horizon`/`too_soon` mapping in `routes/appointments/index.dart` is the precedent for adding an explicit case rather than letting it fall to the default | *new — copy + a code split* 🟢 **Closed for the copy; the read stays open — [salon-state-and-refusals.md](salon-state-and-refusals.md).** **PR2 shipped the sentences on all four surfaces**, plus the way out: `conflictMessage` gained an `audience` discriminator (a closed two-value axis — which is *not* the thing its docstring argues against centralising), both mobile mappers gained the codes, and `bookingErrorCta` — twinned line-for-line on web and mobile — offers « Découvrir des salons » for these two refusals and **`null` for every other**, which is the guard that stops §12's « way out » becoming a button on every error. Shipped alongside, because they sat in the same switch and made the PR's own claim false otherwise: the pro's missing `slot_unavailable` (its likeliest refusal, whose screen comment already asserted what the copy denied) and mobile finally learning A14d's `beyond_horizon`/`too_soon`. §12 itself is amended — it demanded « a retry control » flatly, which this copy correctly disobeys. **Still open:** Decision C, the public read. **Shipped:** a draft salon now **owns its calendar** — `bookManual` refuses `suspended` only, so this row's worst case (the pro's first ever manual booking) **stops happening** rather than getting better copy; and the code **splits**, `draft` → `provider_not_published`, because `mobile/lib/models/provider.dart` has no `status` field and the client structurally cannot disambiguate. Four gates, two watched red, two mutations proving the pair is not one assertion twice. T51's mitigation is amended: it *was* the conflation (« booking refuses them like suspended ») and it contradicted T54's promise that a billing unpublish leaves the journal working. **PR1b cleared the first blocker on the public read:** the claim that closing it was safe had been **false** — four mobile pro surfaces, including the owner's pre-publish preview, read their own salon through the unauthenticated route while web read all four correctly; they now use `GET /me/provider`, pinned by `pro_reads_own_salon_test.dart`. That pin went red on three of four and **green on the worst one**, because the preview's public fetch lived inside the *shared* consumer screen and so named no forbidden token — a directory-scoped source pin is blind to a defect that crosses its boundary, and the preview is held behaviourally instead. **PR1c answered the product question and built it.** The relationship lives on the server, so the server hydrates it: a consumer's own appointment now carries the salon's identity, contact, address, deposit coordinates, artist/service names, booking window and **`providerStatus`**, and `/me/favorites` returns hydrated salons — both deliberately UNFILTERED on status, because those endpoints are authenticated and own the relationship, so they can serve a hidden salon's facts without giving an anonymous caller an enumeration oracle. That deleted web's per-salon fan-out, the favourites fan-out, `fetchBookingWindow` and its proxy route, and **six** provider reads from mobile's appointment detail — taking three live defects with them: « Numéro indisponible. » blaming a phone number for a salon-state problem, a deposit sheet opening with **no Mobile Money handle to pay to**, and a calendar export writing « Rendez-vous — le salon » at zero duration **while reporting success**. Three things the slice found that the plan had not: the pro « Avis » surfaces read the salon's own reviews through the *public* route (PR1b's miss one file over, invisible to its pin because the leak crossed a service rather than a directory — now `GET /me/provider/reviews`); that route has **no provider read at all**, so an unknown id returns `200 {items:[]}` and gating only the hidden case would make 404 mean « exists but hidden », the exact oracle T51 forbids; and `canReschedule` was quietly answering « is upcoming » at two other call sites, so folding the salon state into it would have taken the calendar entry away from a client whose salon shut down (split into `isUpcoming`). **PR1d closed the doors, and row 82 with them.** All four public reads serve `active` only through one primitive; **hidden and unknown answer identically**, which on the reviews route meant moving the UNKNOWN id to 404 as well — it returned `200 {items:[]}`, so a 404 covering only the hidden case would have meant « exists but hidden », the oracle T51 exists to prevent. Who is told WHICH state is the same anonymous-vs-relationship split PR1c drew: `/availability` flattens both into `provider_not_found` because it answers to anyone and takes an arbitrary id in a query string; the consumer reschedule names the state (409) because the caller owns the booking. That last one made a shipped comment TRUE — `appointment_detail_screen.dart` already claimed « the server refuses the move … hiding is a courtesy OVER the server gate, never instead of one », and there was no server gate. **Decision A is finally enforced on both salon-owned write paths:** `rescheduleByProvider` keeps working for a draft salon and now refuses a SUSPENDED one, which it never checked at all — the written rule (« a salon that has not published owns its calendar; a suspended one does not ») had been half true since PR1. Two client defects the closure would otherwise have manufactured are fixed in the same slice rather than recorded: mobile's funnel rendered **« Une erreur est survenue. »** beside a « Réessayer » that could never succeed — row 82's headline sentence, back, inside the funnel — and web's blamed the connection. **Residual, stated rather than hidden:** closed on the API, **≤5 min on the public page cache** (`revalidate` 3600 → 300; the funnel is `force-dynamic`, so only the marketing page lags). 🟢 |
| 83 | **A salon that authored its own opening hours stopped taking bookings, silently — in both engines** | **every salon that is not a fixture · every service · every open day** | found by the A14 device run (`mobile-a14-pickers.md` §35.1), and it is the defect that justifies driving a live round trip on hardware. `SlotService._openMinutes` enumerated each `weeklySchedule` entry's `startTime` and **discarded its `endTime`** — correct only when the template holds one entry per 30-minute step, which is what `seedProviders`' `_defaultWeeklySchedule` builds. But `draftSalonDocument` gives a fresh registration an **empty** `weeklySchedule`, so every salon authors its own hours — in the pro app's day editor **or the web dashboard's « Disponibilités »** (`web/lib/pro/availability.ts`'s `toApi`) — and both store one entry per range the owner enters, so « 09:00 – 18:00 » is *one*. Nothing forbids eighteen entries (the editor appends without a cap; the server checks only `start.isBefore(end)`), but nothing authors them, and outside the fixtures the shape never existed. Measured against the engine: one `09:00–18:00` entry → **1 slot** for a 30-minute service and **0** for a 60-minute one; a split day `09:00–12:00` + `14:00–18:00` — the most ordinary schedule there is — → **2** and **0**; eighteen half-hour entries → **18** and **17**, unchanged by the fix. The user-visible failure is « Aucun créneau ce jour-là » on every open day, forever, with no error on either side. **And it was in two engines**: `mock_appointment_service.dart` read the template the same way, invisible for the same reason (`MockData._generateTimeSlots` emits one entry per step) | ✅ **Closed by the A14 device run.** Both engines enumerate `[start, end)` in steps — strictly a superset, so a one-step entry still contributes exactly its own start and the fixtures' eighteen stay eighteen. Two red-first gates, each paired with a guard that was green throughout and stops the fix becoming « every day is open all day »: `slot_service_test.dart` (**red at `[540]`**) and `mock_open_hours_test.dart` (**red at `[540]`**, and `[540, 840]` on the split day). The app half was found not by the device but by the **adversarial review of the write-up** — the server fix alone would have made this row's ✅ true of one surface and false of the product |
| 84 | **One fact, three fallbacks — and an export that reports success while writing nothing** | **3 surfaces · every booking whose salon does not resolve** | found while deleting the fetches in row 82's PR1c. A booking's salon name had three different last-resort spellings depending on which file rendered it: « Salon » (`AppointmentCard.tsx:19`, `AppointmentDetailClient.tsx:196`), « MyWeli » (`web/lib/account/calendar.ts:20-22`) and « le salon » (`appointment_detail_screen.dart:399`). Nobody chose three; each was chosen once, locally, by someone who could not see the other two. Worse, the mobile calendar export built its event from a failed fetch — title « Rendez-vous — le salon », **zero duration**, no address — and then called `AppSnackBar.outcomeOn(..., success: 'Rendez-vous ajouté à votre calendrier')`. The user was told it worked. **The fallbacks are now unreachable** (the server sends the name), which is a fix by removal rather than by agreement: the three literals still sit in three files, and the next fact that degrades will acquire its own third spelling the same way. The rule this suggests, not yet written into §12: **a fallback is copy, and copy has one home** | *new — recorded, not fixed* 🟡 the paths are dead as of PR1c; the pattern that produced them is not |
| 85 | **`null` meant both « not asked » and « asked and failed » — so three screens flashed the ERROR state on frame 1, and one had no error state at all** | **3 consumer screens · every cold open** | found while writing row 82's landing states. The salon detail, the booking hub and the booking confirmation all schedule their fetch in a post-frame callback — they must, because the notifier notifies before its first await and notifying during build throws — so **build #1 saw `isLoading == false, selectedProvider == null` and rendered the failure**. One frame of a red error icon on every cold open of three screens, invisible in every test because none of them pumped a single frame without settling. The state machine had two values for three states. **Worse, on one of them there was no error state at all:** `booking_confirmation_screen.dart` mapped `p == null` unconditionally to a spinner, so a failed load span forever — on the screen immediately *before payment*, with `provider.error` and `provider.errorCode` both populated and both ignored. Same class as A14c's SlotPicker miss: a fourth state that was never written because nothing forced it. Fixed by a synchronous non-notifying `beginProviderLoad()` and a shared `SalonUnavailableView`; held by an assertion on the very first `pump()`, which is the only frame that can see it | *new — fixed in PR1d* 🟢 |
| 86 | **Two French words break mid-word at 200%, and `expectNoMidWordBreak` is applied BY NAME so neither was ever named** | **2 surfaces · the class is every unnamed label the helper does not cover** | found by the A15 device run on the `A11 360dp` simulator at `accessibility-large` ≈1.95×, walking the surfaces row 79 named. (a) `availability_screen.dart`'s **pause-hours rows** render « **Mard/i** », « **Merc/redi** », « **Jeud/i** », « **Vend/redi** », « **Sam/edi** » — five of seven day names split across two lines, in a row whose right half (« 13:00 – 14:00 » + a switch) is unflexed and takes its intrinsic width, so the day name is the only child that can give. (b) `MyweliMultiDatePicker`'s **discard dialog** titles « **Abandonne/r les modifi/cations ?** » — an `AlertDialog` title is a heading, and §13.3 lets a heading wrap, but never inside a word. **Why the suite is green about both**: §13.3 gives `expectNoMidWordBreak` a role exception — a date may not break, a heading may — so it is applied per named string rather than as a sweep, and nobody named a weekday or a dialog title. That is the same shape as row 79's own defect (a rule with no gate over its whole population), one level down: the helper exists, the corpus does not. A day name is a proper noun the pro is choosing between, which A13 already promoted into the « may not break » list — so (a) is a rule the document already contains and the code already violates. The fix for (a) is more width (flex the day name, or stack the row); for (b) it is `Wrap`-friendly copy or a shorter title — « Abandonner ? » is 13 glyphs and says the same thing | *new — found by the A15 device run, filed rather than absorbed: different rule, different gate* |
| 87 | **The same control wore three appearances depending on which screen you reached it from — and the brand mark was on one provider but not the other** | **3 screens × 2 platforms · every sign-in and sign-up surface** | raised by the owner, not by a gate, because no gate can see it: the two social buttons live on the consumer login, the pro login and the pro register screen, and **nothing has ever rendered them next to each other**. So Google was always an outlined white `AppButton` carrying the official « G », while Apple carried **no mark at all** on either platform and appeared black on the two login screens and **white** (`secondary`) on pro registration. On web they were not even the same kind of object — Google an iframe painted by Google's script at 320 × 40, Apple our `Button` at full container width. Three things the fix surfaced that the report did not ask about, each worse than the asymmetry. **(a) The Apple button had never rendered in any build.** `FeatureFlags.appleSignIn` was `bool.fromEnvironment('APPLE_SIGN_IN')` — default **false** — and `APPLE_SIGN_IN` was passed **nowhere**: not CI, not `DEPLOYMENT.md`, not a build script. App Store rule **4.8** requires Sign in with Apple wherever another third-party provider ships, so every iOS submission would have been rejectable, with the code present and correct the whole time. **(b) `pro_register_screen.dart:357` was a dead stub** — `onPressed: () {}` — so the button was visible, tappable, and silent, while the backend's register route had accepted an Apple identity since the slice landed. **(c) Web read « Se connecter avec Google » beside « Continuer avec Apple »**, because two of the three `renderButton` calls omitted `text` and GIS defaults to `signin_with`; a third omitted `locale: 'fr'`. Nothing failed — the copy was merely wrong, which is why it survived. **Why the suite was green about all of it:** `_showApple` requires `defaultTargetPlatform == TargetPlatform.iOS`, and `flutter test` hard-wires **android**, so no widget test and **no golden** could ever draw an Apple button; and the `components_buttons` golden's social specimen was `icon: Icons.g_mobiledata`, a Material glyph no screen uses — the sheet depicted a button that did not exist while the real one went unwatched | ✅ **Closed.** One control, two fills: same height, width, radius and icon gap, Google `secondary` (white), Apple `primary` (black), each carrying the vendor's own vector — `GoogleGLogo`, and Apple's via `AppleLogoPainter`, which `sign_in_with_apple` exports, so no trademark is redrawn and no asset is bundled. Both `ExcludeSemantics` (§13.4 — the label already names the provider). Two details that only a rendered pixel catches, both found in review before shipping: `AppleLogoPainter` **scales its path to the `Size` it is handed**, so a square box visibly fattens the apple (drawn at 25:31, matching the plugin's own button); and a `leading:` widget — unlike `icon:` — is **not** tinted by `foregroundColor`, so a hardcoded white mark would have vanished against the disabled `surfaceVariant` fill. It reads `IconTheme` instead, which `ButtonStyleButton` populates with the state-aware foreground. On **web the relationship inverts**: Google's button cannot be restyled and is the only source of the ID token the backend verifies, so **its preset is chosen first and Apple is built to match** — and matching means 40px, against `Button`'s pinned 48px floor. Resolved as the tap-target rule itself prescribes, **grow the target not the glyph**: a 48px `<button>` around a 40 × 320 painted `<span>`, so neither the floor nor its test is weakened. **Gates, where none existed:** `login_screen_test.dart` overrides the platform to iOS — the first time anything in this repo has rendered the Apple button — and asserts the two buttons are **the same size**, so a divergence in type or padding cannot quietly return; `social-buttons.test.ts` pins the shared GIS object and that **`text` is the only key allowed to vary**; and the golden's fake specimen is replaced by the real pair, enabled **and disabled**, which is the only artefact that can show a mark going invisible. 🟢 |
| 88 | **Four surfaces gave no touch feedback at all — the ripple painted behind the card it was inside** | **4 surfaces · every row on them** | found by the Flutter 3.44.9 upgrade, and by nothing else that could have. A `ListTile` paints its ink splash on its nearest `Material` ANCESTOR, so a coloured `Container`/`DecoratedBox` between the two hides it — the ripple renders **underneath the very surface the row sits on**. The commune picker, the salon picker, the notification-preferences card and the deposit-settings switch were all built that way, so tapping a row on any of them looked like nothing happened. **Nothing here could have caught it, and that is the point.** §12 asks for feedback on interaction, but the ripple is Material's own and no rule in this document claims it; a golden captures a *static* frame, so a splash that never paints looks the same as one that has not been triggered; and no a11y helper walks ink. It took Flutter shipping `list_tile.dart`'s `_findIntermediateWidget` assertion in 3.44 to name it. The defect had shipped since each surface was written | ✅ **Closed by the 3.44.9 upgrade.** `Material(type: MaterialType.transparency)` between the box and the tile: it paints nothing, so the surfaces are byte-identical (`pro_deposit_settings.png` is pixel-identical across the change) and the fix is provably inert — deliberately, so the SDK's own golden drift stayed attributable. **One of the four was invisible locally**: the deposit-settings switch renders only in a golden, and goldens skip on macOS, so that assertion would have fired first on Linux CI. Swept the rest by rendering every golden under `MYWELI_GOLDEN_LOCAL=1` — zero further sites. The general lesson has no gate yet and is recorded rather than claimed: **an interaction affordance that fails silently is invisible to a suite of static assertions** 🟢 |
| 89 | **The brand is spelled two ways, and the two collide one screen apart** | **44 strings · 2 surfaces · every legal document** | found by running the pro flavour on the iOS simulator (the first-run slice). The pro splash renders « **Myweli** Pro » in `displaySmall` — immediately after the user taps an icon whose `CFBundleDisplayName` is « **MyWeli** Pro ». Same word, two spellings, one screen apart, on the very first frame a salon owner ever sees. The canonical form is **MyWeli**, and it was never ambiguous: the brand lockup SVG draws it, `branding-integration.md` uses it 13:1, web's metadata uses it exclusively, and both app display names in `setup_flavours.rb` are `MyWeli` / `MyWeli Pro`. The product simply never applied its own answer — **24** user-visible strings in `mobile/lib/` said `Myweli`, including `AppConstants.appName` itself. **Why nothing caught it.** §7's microcopy rules govern tone, length and punctuation; **no rule in this document has ever said how the brand is spelled**, so there was nothing for a gate to enforce and nothing for a reviewer to cite. Goldens render a wrong spelling as faithfully as a right one — **and, measured, not one of the 24 strings appears in any golden at all**: regenerating the full set of 46 on Linux after the sweep produced **zero** changed pixels. Every site sits behind a state the sheet does not capture — a toggle that is off (the deposit explainer), an error path, a modal, a subscription flow, an admin screen. The slice was scoped expecting « the pro screens and the admin table will move »; they did not, and that is the more useful fact. And the two surfaces drifted *together*: the refusal sentences §21 row 82 deliberately twinned line-for-line on web and mobile carried the misspelling on **both** sides, so a cross-surface diff agreed with itself | ✅ **Swept, and the scope was larger than it looked.** 24 mobile strings + the web twins of those same sentences — fixing mobile alone would have broken row 82's twinning, making the surfaces disagree *inside an identical sentence*, which is worse than being consistently wrong. **Two sites were judged rather than swept.** `timed_cached_image.dart`'s `User-Agent: 'Myweli/1.0'` is machine-facing and **stays** — changing it splits log history for no reader. The Android notification **channel name** changed and the **id did not**: the backend pairs on `androidChannelId = 'myweli_default'` and the test pins the id, so a renamed channel updates in place rather than creating a second one. Identifiers (`MyweliMonthGrid`, `showMyweliDatePicker` — 82 of them) and comments (39) are out of scope: not user-visible. **The legal documents moved too, by owner decision** — `COMPANY.tradingName` and the CGU / mentions légales / politique de confidentialité prose. That was raised as a question rather than swept, because it is the name that goes on the RCCM and the company is not registered yet; the owner chose to align it. **§17 now states the spelling**, so the next occurrence has a rule to violate 🟢 |
| 90 | **The same widget failed two different ways, and the ugly one was the one users saw** | **1 widget · 2 branches · every seeded salon on the home screen** | found by running the consumer app on the simulator against the **live** backend — the first time in this product's history that has been done. `TimedCachedImage` has a network branch and an `asset:` branch. The network branch has always degraded to a `surface` card with `Icons.image_not_supported`. The asset branch had **no `errorBuilder` at all**, so a missing asset threw and Flutter's `ErrorWidget` rendered in its place: a red box, with the exception text drawn across the card, over the salon's own photo slot. It was live. The backend's seed hands out `asset:assets/images/salon1.jpg`, `salon2.jpg`, `barber1.jpg` and `nails1.jpg` — **four files that have never existed in this repository**, checked against all of git history and not merely the working tree. So the featured row of the consumer home screen rendered four red boxes against a real server, and had since the seed was written. **Why the whole suite was green.** Every widget test, every golden and every screen test runs on `MockData`, which points at `assets/images/providers/*_photo.png` — files that DO exist. The mock and the seed had silently diverged, and the half that carried the coverage was the half that was correct. The API-level funnel smoke talks to this exact server and never renders a pixel, so a string that is a valid `String` and an invalid asset sails through it. **The seam is a string convention across two packages** — the server writes `asset:<path>`, the widget resolves it against the Flutter bundle — and a convention with no compiler and no test is a convention that drifts | ✅ **Both halves closed, with the gate on the side that was wrong.** The seed now points at the four bundled photos (two of which, `beaute_divine` and `barber_shop_pro`, match their salon by name), and `backend/test/seed_assets_test.dart` **stats every `asset:` the seed emits against the app's tree** — watched red against the real defect, reporting `['assets/images/barber1.jpg']`. The durable fix is the widget's, though: the asset branch gained the `errorBuilder`, and both branches now render **one shared `_unavailable()`** instead of two ideas of failure. That is what stops the *next* stale path being user-visible, since a seed gate cannot cover an asset renamed out of `pubspec.yaml`. Pinned by `timed_cached_image_test.dart`, watched red (`Found 0 widgets with icon…`), with a companion test that a bundled asset still paints — otherwise "swallow everything into the placeholder" would pass. **Verified live**: the same screen, the same unfixed server, red boxes before and the placeholder after 🟢 |
| 91 | **The salon page never showed its cover photo — and its favourite heart was white on white** | **1 screen · 2 surfaces (the client salon page and the pro « Aperçu ») · every salon with a photo** | raised by the owner from the pro « Aperçu »: no background picture like on the website. Verified in the code before a line was written: `/pro/apercu` renders the SAME `ProviderDetailScreen` as `/provider/:id` (`preview: true`), and its `SliverAppBar` background was a plain `Container(color: secondary)` that **never read `imageUrls`** — while the website's Hero shows `imageUrls[0]` full-bleed with the logo ringed on it, and two specs (`gallery-set-cover.md` §1, the parity audit's row 2.9) said the app did too. Found in passing: the heart, when not a favourite, was painted `secondary` — **#FFFFFF on the white header, invisible until it turned red** — and the « Photos » thumbnails had no accessible name | ✅ **[salon-cover-photo.md](salon-cover-photo.md)** — two headers, chosen by `imageUrls[0]`. With a photo: a 224dp full-bleed cover (`TimedCachedImage`; a failed photo keeps its band, so nothing jumps), §19's scrim, white 90% pills ≥48dp for « Retour » and the heart, a status bar that goes light → dark from the one `_coverVisibility` that also drives the fade, the 64dp ringed logo bottom-left, and the name below at the full padded width — so **no A13 stacking under a cover** (2.11× verified). Without a photo: the header exactly as it was. « Photos » skips the cover and opens the viewer at each photo's true index. The heart is `textPrimary`. **Found in review and fixed:** the cover's light status bar **outlived it after back** — the home has no AppBar, so no region sits under the status bar and Flutter sends nothing (`MaterialApp` sends dark only when it builds its theme — at start-up, never on a route change); `DefaultStatusBarStyle`, the AppBars' dark style, now wraps both phone roots' `builder`, and the deepest region still wins. **32 mutations (36 runs) watched red on committed code** — the cover's geometry, viewer, scrim, fade and status bar, the strip's true indices, the preview's payload, both headers in `salon_header_test` and `layout_test`, the no-photo golden's control, and the status-bar default with its root pin (list: the spec, §8) — except the no-photo golden's sign-out, shown by its picture: a Mac render never matches the Linux baseline (3.59 % unmutated, 16.46 % mutated, red heart and appointments card on screen). **Goldens re-baselined on Linux** by `goldens.yml` (run 38185286424) and reviewed — `consumer_provider_detail`, `consumer_provider_detail_w360_x2`, new `consumer_provider_detail_no_photo` (§20.1). Left: the on-device trial |
| 92 | **A slow image's « Réessayer » sat on a still-spinning loader in literal black and white, and broke mid-word in a small tile** | **1 shared widget · every network image in both apps** | found by the App Store shoot on build 565 (« Maison Nala »: « Réessay / er » over the loader in an Avant/Après tile). Verified in the code before a line was written: `TimedCachedImage`'s timeout state laid a 25 % `Colors.black` scrim and a `Colors.white` `TextButton.icon` over the placeholder, which kept animating underneath — **three literal colours** (§2) and a control drawn over a live animation, in the one widget every image goes through. The same shoot found the client card's « Dernière » (« dimanch / e ») and its four stat tiles at different heights, and the home's stat cards at two | ✅ **[pro-screenshot-shoot-fixes.md](pro-screenshot-shoot-fixes.md)** — an opaque `surface` cover over the loader (the request keeps running; a late image still replaces it) and the retry in ink: « Réessayer » spelled out when the box is ≥ 200 × 72 dp, otherwise a 48 dp `IconButton` with the tooltip. **0 literal colours** left in the widget (3 on main). Guarded by `timed_cached_image_timeout_test.dart`: narrow, wide-but-short, roomy, 200 × 72 at 2× text, and a hit test proving the cover is **on** the loader, not merely present. **22 mutations on committed code, 19 red**; the 3 survivors are equivalent (dropping `stretch` where `IntrinsicHeight` and a filling `Column` already equalise the row), and their pre-fix forms — the plain `Row` — are red. **Found while proving the guards: two equal-height tests were vacuous.** One measured a salon whose figures were all « 0 », so both cards held the same text; the other compared only tiles whose tops matched, and unequal tiles in a plain `Row` are centred, so their tops differ too. Golden: `pro_dashboard_w360_x2` re-baselined on Linux (`goldens.yml` run 38332107792) and reviewed; the other 50 byte-identical |
| 93 | **A money amount was drawn broken inside its number — and the guard that forbids it could not see a number** | **3 surfaces (the Pro client card, the Pro home, the consumer visit summary) · every amount of six digits or more · 1 shared guard with 23 call sites** | found by the adversarial review run before build 569 was uploaded, then re-read in the code and **read off the engine** before a line was written. The client card's four tiles went 2 × 2 « above 1.1× » — a text-size constant measured on the label « Absences »; the home's stat cards were always two across. On 360dp « 180 000 » needs 64.7dp of a 60dp tile at 1.1× and is drawn « 180 00 » / « 0 FCFA »; « 1 250 000 » (71.5dp) does not fit that tile at the DEFAULT size; « 114 000 » needs 171dp of 126 at 2× on the home. `expectNoMidWordBreak` split on `\s`, and Dart's `\s` matches U+202F and U+00A0, so it measured « 180 » and « 000 » — the row-86 class again (a guard applied by name is only as good as what it is shown), one level down: it had been shown amounts and could not read them | ✅ **[amounts-that-fit.md](amounts-that-fit.md)** — §13.3's new rule: the widest shape in which every value stays whole, measured by `TextFit` (which resolves a style as `Text.build` does; its tests draw a string and compare). Client stats 4 → 2 → 1, home stat cards 2 → 1 all together, visit summary 2 → 1 with level rows. Nothing shrunk or abbreviated; the default look is unchanged where everything fits — **all 51 goldens byte-identical** on the layout change (run 38390654129). The guard: `unbreakableTokens` splits only where the engine may break, five instrument tests (the two falsifiers red on the old helper); of 23 call sites exactly one changed verdict, pinned with two more as known violations until the layouts measured, then un-pinned. Guards read the rendered paragraphs, never the helper: amounts of 0–9 digits × 360/393/430dp × four text sizes on each surface — whole, level, and the WIDEST shape that fits. Red first (12 of 45 client cases on the old strip). **39 mutations on committed code, 39 red** (6 guard, 7 formatter with row 94, 26 helper and layouts). *Not shown by any test:* the shape an iPhone takes (tests are Android/Roboto at 360–430dp; the store frames are SF Pro at 402pt) — checked on the simulator |
| 94 | **Every price carried a doubled gap before « FCFA », and a range printed its unit twice** | **both apps · every price · 40 call sites** | found while mapping row 93, and **observed**: `formatCurrency(180000)` was `180` U+202F `000` U+00A0 U+0020 `FCFA`. `NumberFormat.currency(symbol: '')` keeps the French pattern's no-break space where the symbol would be, and the code added its own. Visible in every screenshot (« 10 000  FCFA »); the web prints one space. `formatPriceRange` printed « 15 000 FCFA – 25 000 FCFA » under a doc comment that said otherwise. The tests asserted starts/ends/contains « rather than exact whitespace » — exactly where the defect was | ✅ **[amounts-that-fit.md](amounts-that-fit.md) §1.3** — a plain grouped-number pattern and ONE U+0020, kept plain on purpose (the thousands separator is glue, so that space is the only legal break of an amount). Digits and rounding unchanged (two patterns compared on 21 values). The range prints its unit once. Exact strings pinned, red first (`'0 FCFA'` vs `'0  FCFA'`); 7 mutations red. **Six goldens re-baselined on Linux** (run 38388637917), each compared old against new: only the gap narrows |
| 95 | **A client's phone number wrapped between its pairs; « dernière À l’instant »** | **1 header · from 1.1× on 360dp; 1 list row** | the review's sibling finding and one seen on the simulator while reshooting. The client card's header was a fixed row — avatar, name and number, « Appeler », « WhatsApp »: the number has 136dp there and needs 145 at 1.1× (« +225 07 00 00 » / « 00 01 »), against §13.3's own list. `formatRelative` returns « À l’instant » and « Hier » with a capital, and the clients list writes them after « dernière » | ✅ **[amounts-that-fit.md](amounts-that-fit.md) §11 Q3** (owner: yes) — three shapes by measured fit: actions beside the number, under it, then the number on the card's full width (one line up to 200 % on 360dp). Unchanged at the default size (132dp fits). 15 width × size cases, red first on the fixed row; a `midSentence` option for the two capitalised phrases. Part of row 93's 26 layout mutations |
| 96 | *The same class, registered — an unbreakable value in a box that does not grow* | ~~5~~ → **0** | mapped with row 93 (computed from the font tables, not rendered): the client card's **visit-history rows** (amount and status unflexed beside the date — the one part that showed at the DEFAULT size, a date ending on the amount, « 08:007 000 FCFA », was seen on the simulator and fixed with row 93; the squeeze at large text remains); the **earnings total** (headlineLarge: eight digits break above ≈1.8× at 360dp) and its transaction rows; the **manual-booking date field** (« 15/01/2026 » in a half-width field); the **appointment list and calendar** price lines; the **admin console** tables (fixed flex fractions, desktop). The new report-only sweep (`gluedTokenBreaks`, 19 gate subjects) examined glued text on 8 of them and found **0 broken with the gate's fixtures** — the defect needs larger amounts than the mocks carry | ✅ **B7.10** (#683) — the gate draws seven-digit amounts and the glued sweep asserts; each site seen: visit rows and the date/time row stack when they must, the console row takes two lines, the total steps down a size (owner's decision), the list and calendar lines held |
| 97 | **A view says what its provider holds — and ten screens' providers held the wrong thing** | **10 screens · the app, the Pro app, the console** | found by moving every async screen onto `AppAsyncView` (B9.8 F1, [hygiene-batch9.md](hygiene-batch9.md) §14), each read on main's code path before it was fixed. Four shapes. **An app-wide selection outliving its screen**: the way from booking A to B showed A — with « Envoyer l'acompte » and « Reporter » on A's id and « Annuler » on B's — until B answered; the console's salon page showed A's name and status with « Suspendre » acting on B, and a failed B left A on screen with no error at all. **One `error` for a load and the writes**: a refused « Ajouter un client » turned the whole client list into an error page. **One `isLoading` for two reads**: the carousel landing first left Home saying « Aucun salon trouvé » under a list on its way. **A failure taken for an answer**: lists that said their empty sentence (« Aucun avis », « Aucun rendez-vous pour <jour> »…) for a read that failed, an onboarding checklist that counted every failed read as « to do », preferences that showed their defaults as the server's. The rules that came out are §12.1's: a detail keyed to its id, a list's error its load's, a form only on a settled read. Held by 28 mutations, each watched red | ✅ **B9.8 F1** |
| 98 | **Titles are headings (§13.4) — the section titles are not yet** | **`SectionHeading` (every use) · the Pro login's « Vous êtes invité(e) »** | found while fixing the 3.47 regression (mobile-flutter-3.47-upgrade.md §3.1): `SectionHeading` marks no heading at all, and neither does the login screen's own « Vous êtes invité(e) » (`pro_login_screen.dart`), so a screen reader cannot jump between a screen's sections. Not a regression — they were never headings on any platform — and kept out of the toolchain PR on purpose; the app bar titles (60), the salon page's name and the three explicit headings were fixed there, each tested | *a follow-up: `headingLevel: 2` in `SectionHeading`, one test* |
| 99 | **An e-mail address was cut wherever the line ran out — and a sentence started it on a line already begun** | **5 sites · the sign-in, the Pro sign-in, the Android Pro sign-up, the address change (2 sentences), « Modifier le profil »'s row · measured at 200 % on 360dp · **+ 7 on « Équipe » (Pro), 2026-11-27** · **+ 2: the Pro « Profil » and the Android sign-up's E3, 2026-11-27** | seen in B16.3b's first Linux golden (`consumer_email_change_codes_w360_x2`: « à awa.kon » / « e.nouvelle@exemple. » / « ci. »), then **read off the engine** before a line was written (real font, 360dp × 2×, a 312 px line). The brief said a short address could be split too; the probe said no: a word that fits a line is moved to the next one whole (« awa@exemple.ci », 248 px, never cut). What breaks is any address wider than a line — ≈ 18 characters, most real ones — started after « à » and cut greedily; alone on a line it is still cut mid-word (« aminata.kone@exem » / « ple.ci. »). `expectNoMidWordBreak` saw it only because it was named; it cannot see the wrong seam nor where the address starts | ✅ **§13.3's two new lines** (#895, owner's approval 2026-11-27, the row included): `CodeSentTo` (the sentence, then the address on its own line, in ink, no period drawn, one semantics node with the sentence as it was) and `Formatters.breakableEmail` (U+200B before the « @ » and each « . » of the name part). Gate `expectEmailAddressOnItsOwnLine`; `unbreakableTokens` counts U+200B as a break. Red first on all five sites; 24 mutations red, the gate's four checks each held by a falsifier (a wrong drawing it must fail). *Not covered:* a name part or domain longer than a line still breaks inside. The website's two sign-ins (`LoginOptions.tsx`, `ProLoginOptions.tsx`), once listed here, have the same shape since #898 ([web-code-sent-to.md](web-code-sent-to.md), [WEB-SYSTEM.md](WEB-SYSTEM.md) §15 row 39). **Extended to « Équipe » in the Pro app** (2026-11-27, PR #905, [app-team-email-seams.md](app-team-email-seams.md); the website's « Équipe » is #902). Seven places, measured at 360 dp: the roster cut every address with « … », at 1× too, and showed « a… » at 200 %; the actions sheet's heading cut it; « Révoquer l’accès ? », the role step « Quel rôle pour {adresse} ? » and four snackbars broke it mid-word. Now the roster and the sheet draw it whole, the role chip under it. The roster's initial avatar is gone, because the first 200 % picture showed « @myweli.tes » / « t »: 192 dp could not hold a twelve-character domain. The two sentences draw through `EmailSentence`, and the snackbars drop the address, as on the website. The gate gains `within:` for a sheet or a dialog drawn over the row it was opened from. Red first, 14 then 2; 27 mutations, all red. **Extended to the Pro « Profil » and the Android sign-up's E3** (2026-11-27, PR #912, [app-pro-profile-email-seams.md](app-pro-profile-email-seams.md)), the last two app places #905 named. A member invited by e-mail has no name (the server's `createMemberAccount` stores none), so the Profil's title beside the role chip was the address: cut past ≈ 25 characters at 1×, and always at 200 % (« awa@exe… », 173 dp, where no domain fits). It was then drawn a second time under itself, broken mid-word (« retard@myweli.co » / « m »), and heard twice. E3's « Compte : {adresse} » broke mid-word at 200 % and began on « Compte : »'s line at 1×. Now the Profil draws the name if there is one, then the address, each on its own line, drawn and heard once, with the role chip under them, as on the website. E3 draws « Compte : » in secondary, then the address in ink through `EmailSentence`. Red first, 11; two 200 % goldens (`pro_profile_member_w360_x2`, `pro_sign_up_carried_w360_x2`); 12 mutations, all red |
| 100 | **The legibility sweep could not see an ellipsis with no `maxLines`, the commonest truncation shape, and three Pro screens still squeeze one below 8 characters (five before #905 and #912)** | **gate fixed · 0 new reds in the swept suite · 0 sites left** (5 before #905 and #912, 3 before PR #918; measured at 360 and 390 dp, 1× and 2×) | read off the Pro « Équipe » roster by PR #905: « a… » in 28 dp at 360 × 200 %, while the sweep in report mode said all 30 characters showed ([app-team-email-seams.md](app-team-email-seams.md) §2, §7). The guard was never the gap: the engine draws `Text(overflow: ellipsis)` with no `maxLines` on one line and reports `didExceedMaxLines`, which the gate's own comment denied. The gap was `_prefixFits`: it laid the prefix out with `maxLines: null` and no ellipsis, so the prefix wrapped and always « fit ». **The census:** on the `main` this was measured on (`b097e330`), `lib/` had 44 ellipsis call sites and 8 with no `maxLines`; since #905 (`c5e1d708`) 42 and 6, and since #912 (`45823c16`) 41 and 5. All are flexed, all are in the Pro app, and the a11y suite pumps **one** of them. Over the suite (664 tests; 686 with #905's and #912's), the corrected sweep finds **no new red**: the one site it newly sees, the Pro appointment list's client name, shows 9 of 12 characters at 360 × 2×, one above the floor. The other screens, measured with the corrected sweep in a throwaway probe (mock data, not committed): the **client card** (`client_detail_screen.dart:357`, `titleLarge`, in the header beside its actions and « MyWeli » badge): « Aïcha Koné » **5 of 10 at 360 × 1×**, 4 at 2×, 8 at 390 × 1×; the **client list** (`client_list_screen.dart:265`, beside its « MyWeli » and absence chips): « Koffi Yao » **0** at 360 × 2×, 2 at 390; « Aïcha Koné » 5 and 7; the **journal**'s row (`pro_journal_screen.dart:876`, beside its absence and deposit chips): « Jean Kouassi » **3** at 360 × 2×, 5 at 390; a member's **« Profil »** (`pro_profile_screen.dart:93`, beside `TeamRoleChip`): « Sonia Koné » **6** at 360 × 2×, 8 at 390, measured before #912, which puts the chip under the name and leaves the probe no such label on the screen; **« Équipe »** (`team_screen.dart:256`, beside the role chip): six addresses at **0–4** at 360 × 2× and 2–5 at 390, two drawn as « … » alone, measured before #905. Since #905 the roster and its actions sheet draw the address whole, and the probe finds no such label left on the screen. At 1× only the client card falls below the floor. The appointment detail's name (`pro_appointment_detail_screen.dart:121`) fits at all four settings. **With a real base the three were worse than the seeds showed** ([app-pro-client-name-legibility.md](app-pro-client-name-legibility.md) §2, 2026-11-28): the card cut every linked client's name at the DEFAULT size (77 dp at 360); a list row with « MyWeli », three absences and two tags overflowed by 111 dp at 360 × 2×, and a journal row with absences and a deposit by 83 dp, the name given 0 dp in both; the journal broke « 1 prest » / « ation » at 2×, and never said a booking had a deposit | *the gate:* ✅ **fixed** (the painter carries the paragraph's own ellipsis; a falsifier and its twin in `primitives_test.dart`, red first; two mutations red). *The screens:* « Équipe »'s two: ✅ **#905**; « Profil »: ✅ **#912**; the client card, the client list and the journal's row: ✅ **PR #918** (one PR, the owner's choice): each name on its own line, never cut, its chips under it; the card's avatar and the journal's time give way to a word too long for the line; the deposit heard « Acompte ». `pro_client_names_test.dart` holds the three as gate subjects at 360/375/390 × 1×/2× with a real base, red first (52 of 54) |
| 101 | **A count was drawn on a line apart from its noun, and a relative time apart from its unit** | ~~2 lines~~ → **0** · the client list's visits line, « Revenus »' chart summary (and its detail) · measured at 360/375/390 dp × 1×/2× | « … •01 · 12 » / « visites » on the client list at 2× on every width (9 rows of 9 at 360, 7 at 375, 3 at 390), seen in #918's golden `pro_client_list_w360_x2`; « dernière il y a 25 » / « min » at the **default** size on 360; « Réalisé sur la période : 12 345 678 FCFA · 1234 » / « rendez-vous » at 375 and 390 × 1×. « 12 » at a line's end says nothing, where « 180 000 » reads as money. A split at a plain space is a legal break and both halves fit their box, so neither `expectNoMidWordBreak` nor `expectNoGluedTokenBreaks` could fire; a throwaway probe over the 10 gate files (371 tests) found these two lines and no other count | ✅ **#928**, merged 2026-11-29 (`e0456793`) ([app-count-noun-glue.md](app-count-noun-glue.md), the owner's approval 2026-11-29, §5: 1a, 2a, 3): `Formatters.count` glues the count to its noun with U+00A0 (every count drawn through it, 34 calls in 19 files), `formatRelative` draws each relative phrase whole, and the client row builds its visits through `Formatters.count`. U+00A0 has a space's advance in Roboto, so only lines whose breaks move change. Gate `expectKeptTogether` (by name; four falsifiers in `primitives_test.dart`) and `count_noun_test.dart` at 360/375/390 × 1×/2×, red first (14 of 18); 8 mutations, all red; the probe re-run finds 0. §13.3 gains the rule. *Not covered:* long dates broken between their words, counts built by hand, the website (spec §7) |
| 102 | **Row 13 said no icon-only control was left unnamed; three screens, a picture and a slider were** | **client: the home's « Profil » button, each review photo · Pro: the seven day switches of « Pauses » (and of a collaborateur's own hours), the deposit's proof, the deposit slider** | the first is F8 of [consumer-store-packet.md](consumer-store-packet.md) §10; the rest found by running `labeledTapTargetGuideline` on every screen the layout tests draw, instead of on five widgets, and by reading the sources for what it cannot see. The slider was worse than silent: it said « 33% » for a 30 % deposit | ✅ **2026-12-04** — each has its name, and the slider says the deposit. The check now lives in `pumpAtWidth`: **18 tests red on the code before** (3 screens × 3 widths × 2 text sizes), 0 after; `control_names_test.dart` holds the five names. **Still open, the admin console only:** the KYC picture and the dispute's proof open on a tap with no name (`admin_kyc_detail_screen.dart`, `admin_detail_widgets.dart`). They are drawn by the browser, with a « Réessayer » inside them when they fail, so the name must not swallow that button |
| 103 | **« Journal » overflows its top bar at 200 % text in a narrow window** | **1 screen · 230 px at 840 dp × 200 %** (read on the Mac by B20.1's build, on the code before and after it; not re-measured since) | Flutter names the top bar's `Row`, `admin_scaffold.dart:130`; which child is too wide was not established (the action filter of `admin_audit_screen.dart` is the candidate). No test draws « Journal » at that size: the one to write pumps `/admin/audit` at 840 dp, 2×, and expects no exception | *a later console round* |

**Bold** slices are committed (the a11y tranche). *Italic* ones are specified and
scheduled for re-evaluation after it.

Rows **23–31** were not in the original audit. Each was found by *doing the work*:
23 and 24 by taking the pictures (PR-0.5), 25 and 26 by walking every bordered
control in A1, **27 from the outside** (web B8's reading-text census disproved
"the app reads at 16px"), **28 while fixing 3b's surfaceVariant gap** (the darkened gold exposed that the
owner chip uses it as *text*, not state), **29–30 while building A6's two
components** (the dialog's barrier speaks English; undo runs out of road where
the server owns the state), and **31 by writing A7's a11y gate against an
assumption instead of a measurement** — the error was supposed to be in the
field's semantics label, and it is a child node. Row **19's was wrong twice over** — its "1 caller" was dead code (the real number
of *working* field-anchored errors was **0**) and its "validation = a red toast"
described 4 live sites while missing the 22 silent disabled buttons that were the
actual pattern. Row **4's count was wrong** — the audit said ~128, but migrating it
found **~488** (it had never counted the pixel-identical on-grid literals). Row **15's
was wrong too** (3 → **9**), and row **16's counted the wrong thing entirely** — "4.8%
of `Text` have `maxLines`" measures a *proxy*; the executable check (pump at 2×) found
the real set. That is the register behaving as intended — it gets **more honest** as it
shrinks, not just shorter. A count is a hypothesis; the burn-down is the measurement,
and a rule you can run beats a number you counted once.

### The wrong fix for a fixed bound (A5)

Worth writing down, because it was wrong at **five of five** sites and every one of
them looked right — and because the failure mode is the burn-down's own: a *plausible*
fix that no gate contradicts.

The tempting one-liner for a bound that must track the font is
`height: MediaQuery.textScalerOf(context).scale(N)`. It is almost always wrong:

- **Only the text's share scales.** A 280px provider card is 180 image + 32 padding +
  68 text. `scale(280)` gives **560** at 200% for 332 of content — 41% dead space, and
  it drags the *image's* share up too. Scale the text share, add the constant back:
  `AppTheme.textScaledBound(constant:, text:)`.
- **It must not shrink.** Rows are `max(icon, line)` and **icons do not scale**, so the
  card's text block needs 60.4 at 0.85× — not `68 × 0.85 = 57.8`. A proportional bound
  under-provisions at *small* scales. Worse, `scale(280)` = 238 at Android "Small",
  under `provider_card`'s own `maxH < 260` compact threshold — so **reducing** your font
  size silently changed the card design. A fix that reaches across a file boundary into
  another widget's magic number is a fix you cannot see. Hence the `max`: 1× is a floor.
- **Growth can be super-linear.** `CompactAppointmentTile` goes 96 → **176** (2.25×) at
  200%, because the title wraps. *No* linear formula is safe there — which is why an
  intrinsic strip is the default and a computed bound is the exception, taken only when
  the list is long enough to need laziness, and always pinned by a test.
- **Check the box actually bounds text.** Three sites were *wrong targets*: a story tile
  (an image — scaling its height collapsed the artwork from 92:126 to 92:252), a
  highlight strip (an `Expanded` gradient already absorbed the growth; the label was
  never clipped), and a skeleton row (no text at all — the "fix" measured 52 at both 1×
  and 2×, i.e. a no-op). Row 15's tell — *same height at 1× and 2×* — has a
  false-positive mode: it also means "bounds no text."

The rule: **prefer intrinsic; compute a bound only under laziness; pin every computed
bound with a test that measures the real widget at 0.82× → 2×.** A measured constant
with a gate is fine. A measured constant without one rots the day someone adds a row.

---

## 22. Deferred

Decided, not forgotten:

- **Dark mode.** Zero references today; 4 `*Dark` tokens with 0 usages. **But every
  token in this document is role-named** (`textTertiary`, not `gray500`) precisely
  so that a dark theme is a *value swap*, not a rewrite. Don't add a token named
  after its color.
- **A brand font in the apps.** System fonts today, and `AppTheme.themeData(fontFamily:)` is the seam. The web chose **Hanken Grotesk** on 2026-11-02 (WEB-SYSTEM §3), not the Inter this line once named: if the apps ever take a font, it should be that one.
- **Real tablet/desktop layouts** for the apps (§10 is defensive, not adaptive).
- **The 52 flag-hidden V2/V3 color offenders** — allowlisted in the pin test with a
  comment, to be fixed if those screens are ever un-shelved.

---

*Supersedes `DESIGN-STANDARDS.md`. Web companion: [WEB-SYSTEM.md](WEB-SYSTEM.md).
Enforced by the `myweli-dev-guardrails` skill.*
