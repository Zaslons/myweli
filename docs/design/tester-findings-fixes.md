# What the closed test's testers found: three fixes — design spec

| | |
|---|---|
| **Status** | **Approved (2026-12-14)**: « Yes, as recommended » (decision 332); built in the same PR, merged as #982 (`7f38ee39`). In MyWeli Pro's build 956, on the closed test since 2026-12-15 16:45 UTC (§9); not seen on a phone yet (§10) |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-22 (§9: iPhone build 960). Also 2026-12-15 (§9 and §10: build 956) |
| **PRD ref / phase** | Pro sign-up (B0.17), shared forms, legal pages · V1 |
| **ROADMAP entry** | `docs/roadmap/entries/2026-12-14-tester-findings-fixes.md` (added with the build) |
| **Skills checked** | myweli-dev-guardrails ✓ · myweli-verification-guardrails (before any « done ») |

## 1. Goal & scope

Testers Community's feedback report on MyWeli Pro's closed test (build 794, read
2026-12-14) lists four findings. One is the store description, which the ASO
report covers ([play-store-forms.md](play-store-forms.md) §1, decision 152). The
other three are in the app, and each was checked against the code before this
spec:

| # | What testers saw | What the code does (main `c22bf43f`) |
|---|---|---|
| A | « Téléphone du salon » counts letters as digits; the error misleads | `PhoneNumberField` filters nothing, and its « x/10 » counter counts every character after separators are stripped (`phone_number_field.dart:140–151`). « 07a7… » reaches 10/10, then the submit check says « Le numéro doit comporter 10 chiffres après +225. » |
| B | The keyboard covers « Choisir une commune » | The sheet is a modal bottom sheet (`isScrollControlled: true`) at up to 75 % of the screen, with nothing that lifts it above the keyboard (`commune_picker_sheet.dart:40–46`, `:174–189`) |
| C | « Politique de confidentialité » leaves the app for the browser | By design: every link calls `openExternalUrl`, `LaunchMode.externalApplication` (`external_link.dart:51`) |

None of the three was reproduced on a phone: each is read from the code.

**In scope:** the three shared pieces (`PhoneNumberField`,
`showCommunePicker`, the opening of our site's pages), so each fix reaches
every screen that uses them, in both apps.

**Out of scope:** the description (ASO report, next); the report's general
ideas (an onboarding tour, a feedback button, more languages); showing the
policy as text inside the app, a search in it, or a notice when it changes
(§2.3 says why).

## 2. UX & flows

### 2.1 Fix A — a phone number takes digits only

**Where:** the shared field, 10 uses — Pro sign-up (« Téléphone du salon »),
the salon profile (two), deposit settings, a client card, the client list's
new client, manual booking, the two sign-in screens and the client
profile.

- **Typing:** the number part accepts digits, spaces and the separators the
  number already tolerates (`- ( ) .`), and a `+` only as the first character.
  Any other key does nothing. The keyboard stays the phone keypad.
- **Pasting or autofill:** letters and other characters are dropped, the rest
  is kept. « +225 07 07 12 34 56 » still works: the field drops its own
  calling code, as today (`PhoneNumbering.compose`).
- **The counter** « x/10 » then counts digits only, since nothing else can
  be typed any more (separators were never counted). A `+` is the one
  exception: « +33… » pasted under +225 keeps its `+`, the counter counts it
  as today, and the submit says the number must have 10 digits after +225.
- **The error** is unchanged, and now agrees with the counter: on submit,
  « Le numéro doit comporter 10 chiffres après +225. » (SYSTEM.md §14 rules 2
  and 4). The server still checks every number.
- **States:** empty → no counter change, the submit says « Saisissez un
  numéro de téléphone. »; 1–9 digits → « x/10 », the submit message above;
  10 digits → valid. Disabled (the walk-in checkbox) → unchanged.
- **Other countries:** the same filter; the counter only shows where the
  table knows the length, as today.

### 2.2 Fix B — the commune list stays above the keyboard

**Where:** one sheet, five uses — Pro sign-up, the salon profile; in the
client app, home, the salon list and the map.

- Tapping « Rechercher une commune » opens the keyboard; **the sheet rises
  and sits on top of it**. The search field and the list stay visible; the
  list scrolls in the space left.
- **Height:** keyboard closed → unchanged (up to 75 % of the screen).
  Keyboard open → the space between the status bar and the keyboard, at most.
- **Hiding the keyboard:** dragging the list hides it; Android's back hides
  it first, then closes the sheet, as today.
- **Edge cases:** a short phone or 200 % text — the search field stays
  visible, the list scrolls; the « Près de moi » and « Toutes les communes »
  rows stay reachable by scrolling; « Aucune commune trouvée » shows above
  the keyboard.

### 2.3 Fix C — our site's pages open inside the app

**Where:** the « À propos » screen (both apps): Politique de confidentialité,
Conditions d'utilisation, Mentions légales, Suppression de compte; the two
links of the consent line (« … vous acceptez nos Conditions d'utilisation
et notre Politique de confidentialité ») under Pro sign-up, the two sign-in
screens and the booking confirmation; « Aide & Support » in Profil (both
apps). Five myweli.com pages in all (decision 332).

- **Behaviour:** the page opens in a browser tab **over the app**: a Chrome
  Custom Tab on Android, Safari's view on iPhone (`LaunchMode.inAppBrowserView`).
  Its ✕ (Android) or « OK » (iPhone) returns to the same screen, as it was
  left: a half-filled sign-up keeps its fields.
- **Fallback:** on Android, `url_launcher` itself falls back from the tab
  to its own web view (no browser at all); if the in-app open still fails,
  the system browser is tried, as today; if that fails too, today's message
  « Impossible d'ouvrir le lien. ».
- **A phone whose browser has no tab support** (read in
  `url_launcher_android` 6.3.30, not seen on a phone): the tab is an ordinary
  « view » intent with extras, so that browser opens the page itself, outside
  the app, as today. No manifest change is needed: Android's package
  visibility limits what an app can *list*, not the intent it starts.
- **Unchanged:** links to other apps stay outside — WhatsApp, a phone call,
  maps, the stores, Mobile Money.
- **The icon** `open_in_new` on « À propos » stays: it still opens a web page.
- **Why not the policy as text in the app:** two copies drift, and the web
  page is the one the stores and the consent link point to. A search and a
  change notice are not asked for by Google or Apple; not now.
- **Apple:** Safari's view is Apple's own way to show a web page in an app;
  nothing changes for the Pro app's sign-in-only rule (3.1.1).

## 3. API & contract

None. No backend change; the server keeps validating phone numbers.

## 4. Data model

None.

## 5. Architecture & patterns

- A: an input formatter inside `PhoneNumberField` (one place, 10 fields),
  `PhoneCharactersFormatter`.
- B: the sheet pads itself by the keyboard's height and bounds its height by
  the space above it; `keyboardDismissBehavior: onDrag` on the list.
- C: one helper beside `openExternalUrl` in `core/utils/external_link.dart`,
  `openSitePage`, for our site's pages; the seven call sites of the five
  pages use it. The admin console's links to files stay on
  `openExternalUrl`.

## 6. Security & authz

No change. The in-app tab is the system browser's own process: the app
cannot read the page, its cookies or what is typed in it. No new permission.

## 7. Performance

None measurable: a formatter per keystroke, one padding, one launch mode.

## 8. Testing plan

Each guard is watched red before it counts (verification guardrails §2, §11):

- A: typing letters into the field leaves only digits; pasting a number with
  letters keeps its digits and its leading `+`; a `+` after a digit is
  refused; the
  counter shows 10/10 only for ten digits. Mutations: remove the formatter;
  let a `+` through anywhere.
- B: with a keyboard of 300 px on a small screen, the search field and the
  list sit above the keyboard and the sheet's edge below the status bar;
  dragging the list hides it. Mutations: remove the padding; remove
  `useSafeArea` (the route then removes the status bar's padding, and the
  lifted sheet climbs under it — found while building); remove the drag.
- C: each of the five pages opens with `inAppBrowserView`; when it fails, the
  browser is tried, then the sentence; no code opens one of the five in the
  browser (a source scan, comments stripped); a phone link stays external
  (the existing `call_phone_test`). Mutations: the old mode; no fallback;
  one call site put back on `openExternalUrl`.
- `flutter analyze` 0; the full suite; the goldens on Linux — no image should
  change (nothing is drawn differently without a keyboard).

## 9. Rollout & scope discipline

One PR (this spec + the code + a roadmap entry), merged on the owner's word.
It ships in the next app builds: the next Android build of MyWeli Pro on the
closed test, then production ([android-play-release.md](android-play-release.md)
step 10), and the next iPhone builds. Production access's « what changed »
answer lists these three fixes only once they are in that build.

*2026-12-15:* the first build with them is MyWeli Pro's 956, built from
`f11276df` and approved on the closed track at 16:45 UTC
([android-play-release.md](android-play-release.md) §11). So production's
build carries them. No iPhone build has been made since. *(2026-12-18: iPhone
build 960 carries them too, in TestFlight, [app-store-forms.md](app-store-forms.md)
§11.5.)*

## 10. Definition of done

The three behaviours above, the tests watched red, analyze 0, CI green, the
roadmap entry, and on a phone with the next Android build: letters refused in
« Téléphone du salon », the commune list above the keyboard, the policy in a
tab over the app.

*2026-12-15:* the three gestures on a phone are still to do, on the Galaxy,
which runs 956. The device pass's rows 1 and 2 do not reach them.

## 11. Open questions

- **Q1 (decision 332).** Which pages open inside the app? *Recommended: all
  five of our site's pages* (confidentialité, CGU, mentions légales,
  suppression de compte, support): one simple rule, our site inside, other
  apps outside. The alternative is the three legal pages only. ✅
  **Answered (2026-12-14): « Yes, as recommended »**: all five.
