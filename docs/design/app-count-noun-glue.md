# A count stays with its noun: « 12 visites », never « 12 » / « visites »

| | |
|---|---|
| **Status** | Merged 2026-11-29 (#928, `e0456793`; `main`'s tree is the tested head). Approved by the owner 2026-11-29: §5 as recommended (1a, 2a, 3); results in §6.1. Ships with the next Pro store build |
| **Owner** | Sadreddine Daher |
| **Last updated** | 2026-11-29 |
| **Module / phase** | `clients` (the client list) · `revenue` (« Revenus ») · the shared formatter (`Formatters`) · V1 |
| **Register row** | [SYSTEM.md](SYSTEM.md) §21: a new row 101, opened and closed by this change (§9) |
| **Rule** | [SYSTEM.md](SYSTEM.md) §13.3 « A value the user reads as one token … may not break » and « A token is what the ENGINE may not break — not what `\s` separates » |
| **Precedents** | [amounts-that-fit.md](amounts-that-fit.md) (French amounts grouped with U+202F, a no-break space, so « 180 000 » is one token) · `cancellation_policy.dart` (« moins de 24\u00a0h avant », already glued with U+00A0) |
| **Follows** | [app-pro-client-name-legibility.md](app-pro-client-name-legibility.md) §7: « The list's visits line splits a count from its noun at 2× » |
| **Governs** | `mobile/lib/core/utils/formatters.dart` (`Formatters.count`, `Formatters.formatRelative`) · `mobile/lib/screens/provider/clients/client_list_screen.dart` (`_ClientRow`) |
| **Skills checked** | `myweli-dev-guardrails` |

---

## 1. Goal & scope

In the Pro app's client list, each row has a grey line under the name:
« +225 07 •• •• •01 · 12 visites · dernière il y a 3 j ». At 200 % text the
line breaks between « 12 » and « visites ». You can see it in
`pro_client_list_w360_x2.png`, merged in #918:

> +225 07 •• •• •01 · 12
> visites · dernière il y a 3 j

« 12 » at the end of a line says nothing: 12 of what? The reader has to go
down a line to find out. The same line also splits a relative time from its
unit, and does so **at the default text size**: « dernière il y a 25 » /
« min » on a 360 dp phone.

**The goal:** a count and the noun it counts are read as one thing and drawn
on one line, at every text size and on every phone width we support. The same
holds for a relative time (« il y a 25 min »), which stands in for a date.

**In scope:** the client list's visits line, the formatter that builds every
« {n} {noun} » in the app (`Formatters.count`), and the one that builds
« il y a … » (`Formatters.formatRelative`). §2.4 measures the other Pro rows.

**Out of scope:** §7.

**The fix in one line:** a no-break space (U+00A0) between the count and its
noun. The engine never breaks a line at U+00A0, Roboto draws it exactly as
wide as a space, and the gates already treat it as glue (§2.5). The words do
not change.

## 2. Measured before building

**Setup.** `main` at `8c292a01` (#918 merged), Roboto (the real font), the
real `ClientListScreen` driven through a mock service. A throwaway probe (not
committed) read, for every painted paragraph, the line each character is drawn
on. Widths: §10's compact range, 360, 375 and 390 dp. Sizes: 1× and 2×, plus
1.3× and 1.5× to see the trend.

**Data.** Ten clients covering the shapes a real base has: 1, 2, 3, 4, 8, 12,
23 and 112 visits, and none; last visits 25 minutes ago, yesterday, 3, 5, 6,
12, 20 and 40 days ago, and never.

### 2.1 The visits line, today

The line's box is 272 dp at 360, 287 at 375, 302 at 390 (the row minus the
avatar, at every text size).

| Width × size | Count split from its noun | Unit split from its number |
|---|---|---|
| 360 × 1× | 0 of 9 rows | « il y a 25 » / « min » (also « 23 » / « h », « 59 » / « min ») |
| 360 × 2× | **9 of 9**: « · 12 » / « visites », « · 1 » / « visite », … | « il y a 25 » / « min » |
| 375 × 1× | 0 | 0 |
| 375 × 2× | **7 of 9** (the two « 1 visite » rows fit) | 0 |
| 390 × 1× | 0 | 0 |
| 390 × 2× | **3 of 9**: every count of two digits or more (12, 23, 112) | 0 |

At 1.5× on 320 dp (below the floor) « 112 » / « visites » splits too. The
masked number « +225 07 •• •• •01 » never breaks: it starts the line and is
178.9 dp at 2×, inside the narrowest box.

The golden's three clients (« Aïcha Koné » 12 visits, « Koffi Yao » 3,
« Tante Marie » 1) all split at 360 × 2×.

### 2.2 Where the visits line is built

`_ClientRow` builds the count itself:
`'${client.visits} visite${client.visits > 1 ? 's' : ''}'`, a plain space.
It is right about French plurals (« 0 visite » never shows: the part is
skipped at 0), but it is one of the hand-built idioms that `Formatters.count`
was written to replace (its own docstring names `client_list_screen`).

The relative time comes from `Formatters.formatRelative(…, midSentence: true)`:
« à l’instant », « il y a 25 min », « il y a 5 h », « hier », « il y a 3 j »,
else a date « 27/02/2026 ». Plain spaces throughout. The date form has no
space and never breaks; the relative forms break at any of their three or four
spaces.

### 2.3 Why a price may break before its unit and a count may not

§13.3 says a price is broken when its NUMBER is, and « 180 000 » / « FCFA » is
not a break. The count is different, for two reasons:

- **« 180 000 » reads on its own; « 12 » does not.** Every amount in the app
  is in FCFA, and a figure in a money column reads as money. A count names
  nothing without its noun: in « … •01 · 12 », 12 could be the number's end.
- **Width.** An amount can have nine digits, and gluing its unit would cost a
  column ([amounts-that-fit.md](amounts-that-fit.md)). A count and its noun
  are short: « 112 visites » is 119.3 dp at 2×; the narrowest box we measured
  is 232 dp (320 dp phone).

### 2.4 The other Pro rows that build « {n} {noun} »

`Formatters.count` has 33 calls in 18 files: 7 Pro screens, 6 console
screens, the date and time pickers, the appointment card, the revenue wording
and the rebooking message template. Most draw the count at the start of its
own `Text` (« 2 prestations », « 3 services »), where it can only split if the
box is narrower than the phrase.

To find the ones that do split, the probe was hooked into the legibility sweep
and the full a11y gate suites were run (10 files, 371 tests, all green): every
painted paragraph on every subject, every « {digits} {word} » checked for the
two halves on different lines. Prices (« 000 » / « FCFA ») set aside, it found
**two lines**:

1. **The client list's visits line** (§2.1).
2. **« Revenus »' chart summary**, `revenue_screen.dart:583`, through
   `Formatters.count`: « Réalisé sur la période : 12 345 678 FCFA · 1234 » /
   « rendez-vous », on « Revenus » and on a revenue detail, **at 375 and
   390 × 1×** and at 360, 375 and 390 × 2× (the gate's large figures,
   `revenueLargeJson`).

It also found long dates broken between their words (« vendredi 13 » /
« mars 2026 à 10:30 » on the appointment list at 2×). That is a different
question (where may a long date break?), listed in §7.

Hand-built counts outside `Formatters.count` in the Pro app: the absence chips
(« 2 absences », one line, cannot split), the appointment list's
« · 2 absences » (unflexed, one line), the trial banner's « Essai gratuit —
12 jours restants » and the availability screen's labels (« 45 min »,
« 3 mois »). None of those were on a swept screen; §7.

### 2.5 The guards and the engine agree on U+00A0

Dart's `\s` matches U+00A0, U+2007 and U+202F, the characters whose job is to
forbid a break. The guards were fixed for this on 2026-10-13 and read right:

- `unbreakableTokens` (`test/a11y/_a11y.dart`) splits on `_kBreakOpportunity`,
  which lists the breaking spaces one by one and leaves U+00A0 out. So
  « 12\u00a0visites » is one token. A trailing U+00A0 is trimmed
  (`_kTrailingGlue`), as the engine lets it hang past the edge.
- `expectNoGluedTokenBreaks` examines every paragraph holding a `_kGlue`
  character (U+00A0 is one) and fails if a glued token is wider than its box.
  After the fix it examines the visits line and « Revenus »' summary, so it is
  the check that the glue never makes a token too wide to fit.
- `TextFit.tokens` (`lib/core/utils/text_fit.dart`) uses the same breaking-space
  class, so a layout that measures its strings sees a glued count as one token.
- **The engine**, read off the probe with the real style: « 12\u00a0visites »
  and « il\u00a0y\u00a0a\u00a025\u00a0min » are never broken (§3), and
  U+00A0 has exactly a space's advance in Roboto (« 12 visites » is 54.74 dp at
  12 sp either way; same at 14 and 16 sp). So a line whose breaks do not move
  draws the same pixels.

What the guards do **not** see: a count split from its noun by a plain space.
That is a legal break for the engine, so neither `expectNoMidWordBreak` nor the
glued sweep can fire on today's code. §6 adds a by-name check for it.

## 3. Candidates, measured

Same probe, each candidate laid out with the real paragraph's style, text
scaler and width. `_` marks U+00A0.

- **C1**: glue the count to its noun only.
- **C2**: C1, and glue a relative time's number to its unit (« 25_min »).
- **C3**: C1, and glue the whole relative time (« il_y_a_25_min »).

| Width × size | C1 | C2 | C3 |
|---|---|---|---|
| 360 × 1× | « … · 1_visite · dernière il y a 25 » / « min » | « … dernière il y a » / « 25_min » | « … · 1_visite · dernière » / « il_y_a_25_min » |
| 360 × 2× | « …01 · » / « 12_visites · dernière il y a » / « 3 j » | « …01 · » / « 12_visites · dernière il y a » / « 3_j » | « …01 · » / « 12_visites · dernière » / « il_y_a_3_j » |
| 390 × 2× | « …01 · » / « 12_visites · dernière il y a 3 » / « j » | « …01 · » / « 12_visites · dernière il y a » / « 3_j » | « …01 · » / « 12_visites · dernière » / « il_y_a_3_j » |

- **C1** keeps every count whole, at every width and size. It leaves the
  relative time to split from its unit, at the default size on 360.
- **C2** keeps « 25 min » whole, but leaves « il y a » hanging at a line's end.
- **C3** draws the relative time whole, as its date form already is. It is
  132.1 dp at 2× (« il y a 25 min », the longest), inside the narrowest box
  (232 dp at 320).

**The cost** is height at 2×. Gluing removes a break, so a row whose line
ended « … · 12 » now ends « … · » and the rest moves down. At 360 × 2×,
« Aïcha Koné »'s line goes from 2 lines to 3. « Koffi Yao » stays at 3,
« Tante Marie » at 2. At 1× no row on 360, 375 or 390 gains a line.

## 4. The shape (proposed: C3, with the glue in the formatters)

### 4.1 What a salon reads

The same words. What changes is only where a line may end.

| Width × size | « Aïcha Koné » (12 visits, 3 days ago) |
|---|---|
| 360, 375, 390 × 1× | « +225 07 •• •• •01 · 12 visites · dernière il y a 3 j » (unchanged) |
| 360, 375, 390 × 2× | « +225 07 •• •• •01 · » / « 12 visites · dernière » / « il y a 3 j » |

The line may still end on a « · », as it already does today at 1.3× and 1.5×
(« … •01 · 12 visites · » / « dernière il y a 3 j »). That keeps the masked
number whole on the first line and starts the next line on a word.

### 4.2 In the code

- **`Formatters.count`** returns `'$n\u00a0$one'` / `'$n\u00a0$other'`. Every
  count the apps draw is glued, so the next screen gets it right without
  knowing the rule (decision 1).
- **`Formatters.formatRelative`** returns its relative forms glued:
  « à\u00a0l’instant », « il\u00a0y\u00a0a\u00a025\u00a0min »,
  « il\u00a0y\u00a0a\u00a05\u00a0h », « il\u00a0y\u00a0a\u00a03\u00a0j »
  (and « À\u00a0l’instant » at a sentence's start). « hier » and the date are
  one word already (decision 2).
- **`_ClientRow`** builds the visits part with
  `Formatters.count(client.visits, 'visite', 'visites')`, still only when
  `visits > 0`. « dernière » is joined to the relative time by a plain space:
  « dernière » / « il y a 3 j » is a legal break, like « dernière » /
  « 27/02/2026 » today.
- No other screen is edited. « Revenus »' summary is fixed by the formatter.

The escape `\u00a0` is written as an escape in the Dart source, never as the
raw character (a raw U+00A0 is invisible in review). The Dart sources are
checked byte by byte after editing.

### 4.3 What a screen reader hears

The semantics label carries the U+00A0. TalkBack and VoiceOver read a
no-break space as a space, so « 12 visites » is heard as today. This is
expected behaviour of both readers, **not checked on a device** in this
change.

## 5. Decisions (approved 2026-11-29: 1a, 2a, 3)

1. **Where the count's glue lives.**
   - **(a) In `Formatters.count` (recommended).** Every count the three apps
     draw, 33 calls in 18 files (Pro, console, the shared pickers, the
     appointment card, the rebooking message). Fixes both measured lines,
     including « Revenus », and every future one. Lines whose breaks do not
     move draw the same pixels (§2.5). Cost: tests that read a count with a
     plain space have to read it with U+00A0. A grep finds about 34 such
     strings in 16 test files; the suite run gives the real number. The
     rebooking WhatsApp message then holds « 3\u00a0semaines », which reads
     the same.
   - (b) Only on the two lines measured: the client list and « Revenus »'
     summary, with a glued copy of the count for those two. Smaller, but the
     next count drawn mid-line splits again.
2. **The relative time on the same line.**
   - **(a) C3, glued whole in `formatRelative` (recommended).** It stands in
     for a date, and §13.3 says a date may not break; its date form never
     does. Three callers: the client list, the notes on the client card, the
     notification tile. All draw it as a timestamp.
   - (b) C2: only the number to its unit (« 25 min »). « il y a » may end a
     line.
   - (c) C1: leave it. « 25 » / « min » stays, at the default size on 360.
3. **The rule in SYSTEM.md §13.3** (recommended: add it, in this PR). Under
   « May not break », after the price:

   > A count and the noun it counts, and a relative time (« 12 visites »,
   > « il y a 25 min »). « 12 » at a line's end says nothing, where
   > « 180 000 » reads as money. `Formatters.count` and `formatRelative` glue
   > them with U+00A0; a count drawn in a sentence goes through
   > `Formatters.count`.

## 6. Tests: red first, on the code before the change

- **A new by-name check, `expectKeptTogether(tester, phrase, at)`**
  (`test/a11y/_a11y.dart`). It finds every painted paragraph that draws
  [phrase], comparing U+00A0 as a space, and fails unless every character of
  the phrase is on one line. It fails, too, if no paragraph draws the phrase,
  so it never passes on nothing. By name, like `expectNoMidWordBreak`: a
  heading may wrap.
- **The client list**, a new file `test/a11y/count_noun_test.dart`, one
  `testWidgets` per width and size (360, 375, 390 × 1×, 2×), with §2's base:
  each row's « {n} visite(s) » and relative time kept together, plus
  `expectNoGluedTokenBreaks` and the overflow check. Red today: 360 × 1×
  (« il y a 25 min »), every width at 2× (§2.1).
- **« Revenus »**, same file, the large figures at the same six sizes:
  « 1234 rendez-vous » kept together. Red today: 375 and 390 × 1×, every
  width at 2×.
- **Unit:** `Formatters.count(17, 'visite', 'visites')` is
  `'17\u00a0visites'` (`plural_test.dart`), and `formatRelative`'s forms are
  glued (`formatters_test.dart`). Red today.
- **Mutations, on committed code**, each read off the run:
  `Formatters.count` back to a plain space; `_ClientRow` back to its own
  string; `formatRelative` back to plain spaces; `formatRelative` gluing only
  the unit (C2); `expectKeptTogether` returning without checking. Each must
  turn something red, and the spec records what.
- **The suite:** every test reading a count or a relative time with a plain
  space is updated to U+00A0 (decision 1a). Full `flutter test` and
  `flutter analyze` green.
- **Goldens**, drawn on Linux with `gh workflow run goldens.yml`, every
  changed picture looked at. Expected: `pro_client_list_w360_x2` (each row
  re-broken as in §4.1). Any other picture that changes must be one where a
  count or a relative time crossed a line's end; all others byte-identical.

### 6.1 What the run said (2026-11-29, on `main` 640b98ac)

- **Red first**, on the code before the change (commit « red first »):
  `count_noun_test.dart` **14 of 18** red, as §2 measured: the list at
  360 × 1× (« il y a 25 » / « min ») and at every width at 2× (« 12 » /
  « visites »), « Revenus » and its detail at 375 and 390 × 1× and at every
  width at 2× (« 1234 » / « rendez-vous »). The unit tests: 9 red. The test's
  base is §2's, with « 23 visits, 23 hours ago » in place of « 6 days ago »,
  so the « h » form is drawn too.
- **The instrument**, four tests in `primitives_test.dart`: it fails on
  « Client · 12 » / « visites » (the falsifier), passes when U+00A0 glues
  them (the twin, and the engine's half of the claim: it moves « 12 visites »
  to the next line whole), fails when the phrase is not on screen, and does
  not read « 2 visites » inside « 12 visites ».
- **Eight mutations, on committed code, all red:**

  | Mutation | Red |
  |---|---|
  | `Formatters.count` back to a plain space | 13 of 18 subjects (every one that splits today; the list at 1× never did) + 4 unit tests |
  | `_ClientRow` back to its own string | the list at 2×, three widths |
  | `formatRelative` back to plain spaces | the list at 360 × 1× and at 2× + 5 unit tests + `client_screens_test` |
  | `formatRelative` gluing only the unit (C2) | the same 4 subjects (« il y a » / « 25 min ») + 5 unit tests |
  | `expectKeptTogether` returning at once | the falsifier, the vacuity check, the longer-number check |
  | its word boundary removed | the longer-number check |
  | U+00A0 no longer read as a space | all 18 subjects (« not on screen ») + the twin |
  | its line test never firing | the falsifier |

- **The suite:** 15 strings in 7 test files read a count or a relative time
  with a plain space (the estimate was about 34 in 16; most of those draw
  through hand-built strings, not the formatter). They read U+00A0 now. Full
  `flutter test`: 4,796 passed, 115 skipped (the goldens, drawn on Linux only), after the change and on `main` 640b98ac; `flutter analyze`: 0.
  The golden tests' own count strings (« 1 salon », « 50 salons sur 64 »)
  are hand-built, so unchanged.
- **Goldens**, drawn on Linux (`goldens.yml`, run 46313248472): **4 of 115**
  changed, each looked at, the other 111 byte-identical.
  `pro_client_list_w360_x2` is §4.1 exactly: « +225 07 •• •• •01 · » /
  « 12 visites · dernière » / « il y a 3 j »; « Aïcha Koné »'s row gains a
  line, « Koffi Yao » and « Tante Marie » keep theirs. `pro_revenus`,
  `pro_revenus_detail` and `pro_revenus_w360_x2` change in the chart summary
  only, the second line of §2.4: « … FCFA · 48 » / « rendez-vous » becomes
  « … FCFA · » / « 48 rendez-vous », at 1× too with the golden's ordinary
  figures; the number of lines does not move.
- **The sweep, again:** §2.4's probe (not committed) over the same 10 gate
  files, on the fixed code: **0** counts split from their noun (41 before,
  prices aside). The 117 prices broken before their « FCFA » are the same
  117, a legal break (§2.3). What is left is §7's long dates.

## 7. Not covered: follow-ups

- **Long dates broken between their words:** « vendredi 13 » / « mars 2026 à
  10:30 » (the Pro appointment list, 360 to 390 × 2×), « pour mercredi 11 » /
  « mars 2026 » (the calendar), « 1er – 25 » / « oct. 2026 » (« Revenus »'
  comparison). A long date is wider than a line at 2×, so « keep it whole »
  cannot be the rule. Where it may break is its own decision, like the e-mail
  seams ([app-team-email-seams.md](app-team-email-seams.md)).
- **Counts built by hand**, not through `Formatters.count`: the trial banner
  (« Essai gratuit — 12 jours restants ») and the availability screen's labels
  (« 45 min », « 3 mois ») can wrap and were not measured; nor « Revenus »'
  « 617 rdv · panier … » on its rows and « … · 12 rdv » in the chart's list
  form (the swept rows draw the count first, where it did not split). The
  consumer search's « 1 salon » and the map's « 50 salons sur 64 » are
  hand-built too. The absence chips and « · 2 absences » are one line and
  cannot split. Moving them onto the helper is a later pass.
- **The website** (`web/`) has its own formatter and was not measured.

## 8. What does not change

The words, the order, the colours, the row's tap target. No API, data or
security change. Performance: one character per count. `TextFit` now measures
a glued count as one token; on « Revenus » the KPI tile caption
« 56 absences · … » is measured that way, and its widest token stays the
amount in `headlineSmall`, so the grid's shape should not move. The Revenus
gate subjects and goldens check that. The change ships with the next Pro store
build, which is the owner's to make. No flag.

## 9. Docs touched in the PR

- [SYSTEM.md](SYSTEM.md) §13.3 (decision 3) and §21: row 101, « A count was
  drawn on a line apart from its noun », 2 lines (§2.4) → 0.
- [app-pro-client-name-legibility.md](app-pro-client-name-legibility.md) §7:
  the visits line's follow-up points here.
- [README.md](README.md): this spec in the index.
- A roadmap entry in `docs/roadmap/entries/` once merged.
