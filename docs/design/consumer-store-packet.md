# B3 — the client app's store packet (App Store and Google Play)

| | |
|---|---|
| **Module** | Store release, MyWeli (client) `com.myweli.app`. Docs: a new `app-store-forms-client.md`, [play-store-forms.md](play-store-forms.md) §8 rewritten. Code: the client iOS target drops iPad (decision 162). Tests: guards like Pro's |
| **Status** | **Merged 2026-12-01 (#946, `38269fe9`). Approved 2026-12-01: the owner answered §12's nine questions « Approve as recommended », decisions 297–305.** Written the same day on the owner's « Start B3 », with « Spec, then two PRs », « iPhone only » (decision 162) and « 0.0.x, rename the record » (decision 163). Read once by an independent reviewer told to refute it: 2 blockers, 13 should-fix and about 20 nits, all taken in or answered (§14). **Decision 297 (the phone step) and 301 (a client review account) each needed their own spec first;** both are live (2026-12-03 and 2026-12-04). **PR 1, the App Store packet, is built (2026-12-04, §15):** [app-store-forms-client.md](app-store-forms-client.md). **PR 2, Play's, is built the same day (§16).** Both merged on 2026-12-04 (#973, `df69583f`; #974, `b19f93ce`), with the policy before them (#972, `2781956c`). **The App Store half is typed in and submitted (2026-12-27):** [app-store-forms-client.md](app-store-forms-client.md) §11. Google Play's half is not typed |
| **Owner** | the project owner: the answers (§12), each merge, and every console entry (later, Track C) |
| **Last updated** | 2026-12-04 |
| **PRD ref / phase** | Store release of the V1 client app · V1 |
| **BACKLOG item** | B0.10 (MyWeli, client); audit [consumer-app-release-audit.md](consumer-app-release-audit.md) §7 row B3; gaps 4 and 5 (label half) |
| **ROADMAP entry** | [2026-12-01-consumer-store-packet-spec.md](../roadmap/entries/2026-12-01-consumer-store-packet-spec.md) |
| **Skills checked** | myweli-dev-guardrails, myweli-verification-guardrails · [app-store-forms.md](app-store-forms.md) (Pro's packet, the model) · [play-store-forms.md](play-store-forms.md) · [mobile-store-submission.md](mobile-store-submission.md) · [SYSTEM.md](SYSTEM.md) §13 |
| **Related** | [consumer-privacy-truth.md](consumer-privacy-truth.md) (B2, the policy these labels must agree with) · [backend-demo-review-account.md](backend-demo-review-account.md) · [consumer-location.md](consumer-location.md) (A6) · [android-play-release.md](android-play-release.md) |

OBSERVED = read in the code at `main` `df72a975` (2026-12-01). INFERRED = reasoned from it. UNVERIFIED =
not checkable from the repository; §11 says who can check. `m/` = `mobile/lib/`, `be/` =
`backend/lib/src/`.

## 0. In one paragraph

The client app has no store packet: App Store Connect holds an empty « MyWeli » record at « 1.0 »,
and Play's §8 holds texts from 2026-08-28 that are now wrong in four known places. B3 writes both
packets from the binary as it is today: the listing texts, the category, the age-rating answers,
the App Store privacy label and Play's Data safety, the review notes, and Play's sign-in details.
Each answer gets its evidence.

**Reading the binary turned up one blocker for the store answers:** the phone number the app
requires at sign-in reaches no one. The app says « Le salon l’utilise pour vous contacter », but a
salon never receives an app client's number. §12 Q1 asks how to resolve that before the review
notes are final. It also turned up nine defects outside B3 (§10), listed for the owner.

Two PRs follow this spec: the App Store packet, with the iPhone-only change and its guards, then the
Play packet with its guards. Nothing is typed into a console here: that is Track C, after decision
164's salons.

## 1. Goal & scope

**In:**
- `docs/design/app-store-forms-client.md`, the App Store packet:
  - the record and version;
  - the listing (name, subtitle, promotional text, description, keywords);
  - the URLs and category;
  - the age-rating questionnaire;
  - the privacy label;
  - the App Review Information fields and the review notes in English;
  - compliance and availability;
  - the IPA reads before an upload (Pro's §11.3, adapted).
- [play-store-forms.md](play-store-forms.md) §8 rewritten as the Play packet:
  - the listing (decision 113: the App Store's text);
  - Data safety;
  - the sign-in details;
  - IARC;
  - the other « Contenu de l'application » declarations;
  - the location answer.
- **iPhone only** (decision 162): `ios/tool/setup_flavours.rb` writes `TARGETED_DEVICE_FAMILY = 1` for
  the client too, its test and the docs that say « 1,2 » follow (§4.7).
- **Guards** like Pro's (§9).

**Out:**
- the phone step's fix (§12 Q1: its own spec, whichever way it goes);
- a client review account and its salon (§12 Q5, Q6: their own spec if chosen);
- screenshots (B4);
- building, uploading and the device pass (Track C);
- every console entry (the owner's, later);
- the store order and Play's closed test (decision 161);
- the salons gate (decision 164);
- the defects of §10.

## 2. What is already decided

| Decision | What it fixes here |
|---|---|
| 162 (2026-12-01) | iPhone only for the first release: no 13-inch iPad screenshots |
| 163 (2026-12-01) | the first release is 0.0.x from the shared pubspec; the record's « 1.0 » is renamed to the binary's version, as Pro's was (app-store-forms §3). **Replaced on 2026-12-26 by decision 462:** each app carries its own number, and the client's first release is 0.0.1 ([store-version-per-app.md](store-version-per-app.md)) |
| 51 | the client app goes to the stores only once salons are public; 164 says how many |
| 108 | Pro is offered in every country possible; the client's availability is §12 Q7 |
| 113 | Play's description is the App Store's published text, word for word |
| 144 | « Search History » is declared on Pro's label; the client's search is §4.5 |
| 150 | the trader form is answered for both apps (« Oui », `https://myweli.com/cgu`) |
| 206 | the phone step says « Sans numéro, la connexion est annulée. » before « Fermer » |
| 272 (A6) | the client declares approximate location only (`ACCESS_COARSE_LOCATION`) |
| 291–296 (B2) | the privacy policy says what the client app does; the labels must agree with it |

## 3. The binary, as the forms need it

Read on `main` `df72a975` by a reader told to cite every line, then checked by a second reader told
to refute it. The full inventory is in the session's notes; the facts below are the ones the answers
rest on.

### 3.1 What leaves the phone, and to whom

| Data | Where in the app | Sent to | Linked to the account | Kept |
|---|---|---|---|---|
| Name | Google or Apple sign-in, « Modifier le profil » (`m/screens/profile/edit_profile_screen.dart:136-139`) | API | yes | until deletion. **Public** as a review's author |
| E-mail | the sign-in (Google, Apple — possibly a relay address — or a 6-digit code) | API; Resend for the code | yes | until deletion; codes pruned within about two days (B2) |
| Google or Apple account id; the Google photo's link | the social sign-in | API | yes | until deletion (the policy names both, `politique-confidentialite/page.tsx:125-126,135`) |
| Phone | **mandatory step after any sign-in** when the account has none (`m/screens/auth/login_screen.dart:111-118,509-558`) | API | yes | until deletion. No SMS, no code. **The salon a client books reads it, on that booking,** until 30 days after it (decision 297, live since 2026-12-03 on the server and the Pro website; MyWeli Pro with its next build): §3.5 |
| Profile photo | `edit_profile_screen.dart:95-115` | R2 public bucket | yes | until replaced or deleted (B2) |
| Review rating, text, ≤3 photos | after a completed booking (`m/widgets/review/submit_review_sheet.dart:24,128`) | API, R2 public | yes | public; anonymised at deletion |
| Booking: salon, services, staff, time, notes | the booking flow; the app sends service ids, **the server computes the price** (`m/services/api/api_appointment_service.dart:77`) | API | yes | the salon sees it; created `pending` until the salon accepts (`be/appointments/booking_service.dart:308`); notes erased at deletion, the booking kept anonymised |
| Deposit proof (a screenshot of a Mobile Money transfer) | only when the salon asks (`api_appointment_service.dart:104-180`) | R2 private | yes | until deletion or the salon's purge |
| Report of a review, optional reason | sign-in first (`m/widgets/review/report_review_flow.dart:24-52`) | API | yes | until deletion |
| Favourites, notification preferences, read flags | Profil, « Actu » | API | yes | until deletion |
| Push token (FCM) | only when signed in **and** notifications allowed (`m/core/push/push_registration.dart:70-120`) | API; Firebase | yes | until logout, unregistration or deletion |
| Firebase installation id | at launch, before sign-in (auto-init on, an SDK default) | Firebase | no | Firebase's (INFERRED, §10 F6) |
| Search text, category, commune | the search (`m/services/api/api_provider_service.dart:60-84`); **no Authorization header**: the search uses the unauthenticated client (`m/core/di/dependency_injection.dart:114`) | API | no | not stored by the server; Google Cloud's request logs keep the URL 30 days |
| Position | « Près de moi », the map | **nowhere**: the nearest commune is chosen on the phone (`m/providers/locality_provider.dart:99-115`), and the service ignores coordinates (`api_provider_service.dart:143-151`); only the commune's name leaves, in `?commune=` | — | the commune, 30 days in the request logs. CARTO sees the map's area and the IP (B2 P7) |
| Crashes, hangs | automatic | Sentry | **from Dart:** no `setUser`, and `beforeSend` strips user, breadcrumbs, request and extras (`m/core/observability/error_reporting.dart:144-191`). **Native crashes and app hangs** pass through Sentry's native SDKs, not `beforeSend`; they may carry an installation id (INFERRED, §11) | Sentry's retention |

### 3.2 What the binary does not do

- **No tracking.** There is no ad, analytics or attribution SDK, and no IDFA or AAID. There is no ATT
  prompt, and `NSPrivacyTracking = false` (`ios/Runner/PrivacyInfo.xcprivacy:33-38`).
  - Firebase Analytics is off in the client's `GoogleService-Info.plist` (`:23-26`).
  - The client APK of 2026-11-27 carries no AD_ID permission and no measurement classes. That was a
    local build, so the submitted AAB is read again (§7.2).
- **No user-to-user messages, no web view** (links open outside, `m/core/utils/external_link.dart:51`),
  and no in-app purchase.
- **No payment in the app.** A deposit goes from the client to the salon by Mobile Money, outside the
  app. The app opens a Wave link (`m/core/utils/mobile_money.dart:7-13`, a format its own comment
  calls unconfirmed, §10 F7) or copies a number.

### 3.3 Permissions

- **iOS:**
  - location when in use, on « Près de moi » or the map's button. `NSLocationAlwaysAndWhenInUse…` is
    present on purpose and never requested (`Info.plist:64-65`; `setup_flavours.rb:100-108`);
  - camera and photos, for the avatar, a review photo and the deposit proof;
  - calendar for « Ajouter au calendrier », write-only from iOS 17, with the full-access string kept
    for older systems (`Info.plist:56-59`);
  - notifications, after a booking or from Préférences.

  The purpose strings are the client's own since A1.
- **Android:**
  - declared by the app: `INTERNET`, `ACCESS_COARSE_LOCATION`, `POST_NOTIFICATIONS`;
  - added by libraries: `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `VIBRATE` and c2dm. `USE_BIOMETRIC` /
    `USE_FINGERPRINT` came with them until 2026-12-04 (§10 F5). CI compares the built APK with this
    list (`tool/verify_android_permissions.sh`).

### 3.4 Content, navigation and sign-in

- **Reviews:**
  - they come only after a completed booking, and are public in the app and on the web, showing the
    author's name;
  - they can be reported (sign-in first), and our team hides them after the fact;
  - the CGU set the review rules (`web/app/cgu/page.tsx:78-84`);
  - there is no blocking, and no messaging between users to block; salons cannot reply.
- **Navigation:**
  - the tabs are « Accueil », « Carte », « Rendez-vous » and « Actu »
    (`m/widgets/common/consumer_bottom_nav.dart:23-27`);
  - **Profil is an icon, not a tab:** the person icon at the top right of Accueil
    (`m/screens/home/home_screen.dart:129-149`), with no label (§10 F8).
- **Signed out:** the app is usable signed out (`m/screens/splash/splash_screen.dart:74`). Sign-in
  opens only for booking, favourites, bookings, notifications, the profile and a report.
- **Sign-in methods:** « Continuer avec Google », « Continuer avec Apple » (iOS only) and an e-mail
  code. Phone sign-in is off: `AUTH_METHODS=google,apple,email` in the production manifest
  (`infra/gcp/service.yaml:127-128`).
- **The review account, since 2026-12-04** (decision 301; there was none when this was written):
  `revue.client@myweli.test` signs in with a fixed code ([client-review-account.md](client-review-account.md)
  §16). The texts for both stores are in its §9.3.
- **Account deletion:** Profil → « Supprimer mon compte », then type `SUPPRIMER`
  (`m/screens/profile/profile_screen.dart:236`). A future booking blocks it (409 `future_bookings`).

### 3.5 The phone step — a blocker for the store answers, lifted on 2026-12-03

**Since the server's deploy of decision 297** ([client-phone-for-salon.md](client-phone-for-salon.md) §16.6), the salon
a client books reads the number they gave, on that booking, on the MyWeli Pro website. So the reason the app gives
is true there, and will be in MyWeli Pro with its next build (PR B). The policy says it, and F2 is closed. The
notes of §4.6 may now say why the number is asked. What follows is the state this section found.

- **What the app says:** the app requires a phone number after any sign-in, favourites and a report
  included. It explains: « Le salon l’utilise pour vous contacter au sujet de vos rendez-vous. »
  (`login_screen.dart:519`). Without one, the sign-in is cancelled (`:526`).
- **What reached a salon: nothing.**
  - A booking from the app stores `clientPhone: null` (`be/appointments/booking_service.dart:315`).
  - The salon's client card copies the number only when it is **verified**
    (`be/clients/clients_service.dart:459-473`, the T49 bar), and so does its view (`migrations.dart:642`).
  - The only path that verifies a number is the phone-code sign-in, which is off (§3.4). SMS waits
    for the company's registration.
- **So the reason shown was false,** and so was any « we collect only what your bookings need ».
  Under 5.1.1, required data must serve the app's function. A reviewer who asks why the number is
  required has no true answer. §12 Q1 decides (its spec: [client-phone-for-salon.md](client-phone-for-salon.md),
  approved 2026-12-03, decisions 317–321); the notes and labels below describe the app as it is,
  and PR 1 does not merge its notes before Q1 is settled.

## 4. The App Store packet — `app-store-forms-client.md`

### 4.1 The record

- **The record:** « MyWeli », `com.myweli.app`, created before 2026-10-05, version « 1.0 », « Prepare
  for Submission » (app-store-forms §3). Its Apple ID (adamId) is recorded nowhere: the owner reads it
  at the first console step (UNVERIFIED).
- **The version:** decision 163 renames « 1.0 » to the version of the binary submitted. App Store
  Connect offers a version only the builds of the same number. Today that is 0.0.2 (`pubspec.yaml:4`),
  or whatever the pubspec reads at the build.
  **Since 2026-12-26 (decision 462) that number is 0.0.1**, the client app's own line of
  `mobile/store_versions.yaml`: a store build no longer takes its version from the pubspec
  ([store-version-per-app.md](store-version-per-app.md)).
- **The language:** French primary, as Pro (`CFBundleLocalizations = [fr]`).

### 4.2 The listing

Proposed texts, counted. The owner approves them (§12 Q2). Every claim is checked in the code, and the
typography follows Pro's published texts (a plain space before « : »).

| Field | Limit | Proposed | Count |
|---|---|---|---|
| Name | 30 | `MyWeli` (the record's) | 6 |
| Subtitle | 30 | `Réservez votre salon de beauté` | 30 |
| Promotional text | 170 | `Coiffure, barbier, onglerie, spa, massage : trouvez un salon à Abidjan, choisissez un créneau et envoyez votre demande en quelques secondes, sans appel.` | 152 |
| Keywords | 100 bytes | `coiffure,tresses,locks,barbier,onglerie,ongles,manucure,spa,massage,coiffeur,rendez-vous,Abidjan` | 96 bytes |

The keywords repeat no word of the name or subtitle, which Apple already indexes, and name no
competitor.

**Description** (953 characters; plain text):

```
Trouvez un salon de beauté à Abidjan — coiffure, barbier, onglerie, spa, massage — et demandez votre rendez-vous en quelques secondes, sans appel.

RÉSERVEZ QUAND VOUS VOULEZ
Les créneaux affichés sont ceux du salon, en temps réel. Choisissez vos prestations, la personne qui s’occupera de vous si vous le souhaitez, et votre horaire. Le salon confirme votre demande, et vous en êtes prévenu.

COMPAREZ AVANT DE CHOISIR
Photos, réalisations avant/après, avis de clients venus au salon, équipe, tarifs en FCFA et position sur la carte : chaque salon se présente.

SUIVEZ VOS RENDEZ-VOUS
Vos réservations, leurs rappels et l’historique de vos visites, au même endroit. Reportez ou annulez selon les règles du salon.

PAYEZ COMME D’HABITUDE
Si le salon demande un acompte, vous le réglez directement au salon par Mobile Money, puis vous joignez la preuve dans l’app. MyWeli ne détient jamais votre argent.

SANS PUBLICITÉ
Aucune publicité, aucun profilage.
```

**Each claim against the code:**
- **« À Abidjan »:** the communes are Abidjan's (`m/providers/locality_provider.dart:89`). When another
  city is added, the text changes with it.
- **The five categories:** `m/core/constants/salon_categories.dart:50-84`.
- **« Demandez », « Le salon confirme … vous en êtes prévenu »:** a booking is created `pending`
  (`booking_service.dart:308`). The app says « en attente de confirmation du salon »
  (`m/screens/booking/booking_confirmation_screen.dart:184`), and the server notifies the acceptance
  (`backend/routes/appointments/[id]/accept.dart`, `bookingConfirmed`; this said `bookingAccepted`, which nothing sends).
- **« Les créneaux … en temps réel » and choosing a staff member:** the booking hub, A5.
- **« Avant/après »:** `provider_detail_screen.dart:991-995`, when the salon has pairs, hence
  « chaque salon se présente » and not « en entier ».
- **« Avis de clients venus au salon »:** a review needs a completed booking.
- **« Équipe »:** A5.
- **« Rappels »:** the server's 24 h and 2 h reminders (`messaging_models.dart:19-20`), as a push and
  in the « Actu » feed (`be/messaging/booking_notifier.dart:82`).
- **« Reportez ou annulez selon les règles du salon »:** `m/screens/appointments/reschedule_screen.dart`,
  and the cancel sentence (A1).
- **« La preuve dans l'app »:** the deposit upload.

**Not in it:**
- **The 2026-08-28 text's « Vous êtes un salon ? Téléchargez MyWeli Pro… »:**
  - it was false, since MyWeli Pro on iPhone creates no account;
  - a link from the client listing to salon sign-up is the shape Apple refused for Pro under 3.1.1
    (app-review-round-2).
- **« Nous ne collectons que ce qu'il faut pour vos rendez-vous »:** not true while §3.5 stands.
- **« Notre politique … sur myweli.com »:** the policy has its own field, and the marketing URL is
  left empty on purpose (§4.3).

### 4.3 URLs and category

| Field | Value | Why |
|---|---|---|
| Support URL | `https://myweli.com/support` | opened by Profil → « Aide & Support » (`m/screens/profile/profile_screen.dart:121`); one of the five pages without a salon link |
| Privacy policy URL | `https://myweli.com/politique-confidentialite` | linked in Profil → « À propos » (`m/screens/profile/about_screen.dart:87`) and the sign-in consent (`m/widgets/common/legal_consent_text.dart:60`) |
| Marketing URL | **empty** | as Pro (decision of 2026-10-13): the home page leads to the salons' sign-up in one tap |
| Primary category | **Lifestyle** (« Style de vie ») | §12 Q3. Apple has no « Beauty »; the booking apps of the trade sit here (INFERRED, §11) |
| Secondary category | none | « Health & Fitness » would claim health |

### 4.4 Age rating

The questionnaire as Pro's §6 records it, plus the two descriptors due by 2027-01-12.

| Question | Answer | Why |
|---|---|---|
| Parental Controls · Age Assurance | No | — |
| Unrestricted Web Access | No | no web view; links open in Safari |
| **User-Generated Content** | **Yes** | public reviews with text and photos |
| Social Media (both questions) | No | no feed; reviews sit on a salon's page |
| Messaging and Chat | No | none between users |
| Advertising | No | none |
| **Shared Location** (new) | **No** | the client's position is never sent, so it is shared with no one |
| **Dating and Relationships** (new) | No | — |
| Medical or Treatment Information · Health or Wellness Topics | None · No | « Massage & bien-être » is a service a salon sells; the app gives no advice |
| Mature themes, sexuality, violence, gambling, loot boxes, contests | None / No | — |
| Made for Kids | No | — |
| Age Categories and Override | Not Applicable | the CGU and the policy set no minimum age (as Pro) |

Expected rating: 4+ (INFERRED: Apple computes it). User-generated content may raise it, and that
is accepted.

### 4.5 The privacy label

*2026-12-04: **[app-store-forms-client.md](app-store-forms-client.md) §5 replaces this section.** The review of PR 1 read what
Google's, Firebase's and Sentry's own libraries declare inside the app, which this section never did. Four types are added
and « Coarse Location » becomes linked (decision 328, answered « Yes, as recommended » on 2026-12-04).*

**The principles are Pro's** (app-store-forms §7):
- « collect » = sent off the phone and kept beyond the request;
- processors count;
- no tracking anywhere;
- every purpose is « App Functionality ».

« Do you or your third-party partners collect data from this app? » → **Yes**.

**Linked to the user:**

| Apple type | Collected | Purpose | What |
|---|---|---|---|
| Contact Info → Name | yes | App Functionality | the account's name, public on reviews |
| Contact Info → Email Address | yes | App Functionality | the sign-in address (a relay address with Apple) |
| Contact Info → Phone Number | yes | App Functionality | the mandatory phone step (§3.5) |
| Financial Info → Other Financial Info | yes | App Functionality | the deposit proof's content: a Mobile Money transfer, with its number and amount. Pro declared its ID images' content the same way, on top of Photos (app-store-forms §7.1) |
| User Content → Photos or Videos | yes | App Functionality | the profile photo, review photos, the deposit proof |
| User Content → Other User Content | yes | App Functionality | review text and rating, booking notes, a report's reason |
| Identifiers → User ID | yes | App Functionality | the account id, also public on reviews (§10 F4); the Google or Apple account id |
| Identifiers → Device ID | yes | App Functionality | the FCM token (`device_tokens`); Firebase's installation id (§10 F6) |
| Purchases → Purchase History | yes | App Functionality | each booking: salon, services, price, deposit, kept linked |

**Not linked:**

| Apple type | Collected | Purpose | What |
|---|---|---|---|
| Location → Coarse Location | yes (decision 300) | App Functionality | the commune chosen from the position stays 30 days in the request logs, without the account; CARTO receives the map's area |
| Search History | yes | App Functionality | the search text, 30 days in the request logs, sent without the account (§3.1) |
| Diagnostics → Crash Data | yes | App Functionality | Sentry. « Not linked » rests on Pro's reasoning: `beforeSend` and no `setUser`. It holds for events from Dart; native events are UNVERIFIED (§3.1, §11). The same holds for Pro's published label |
| Diagnostics → Performance Data | yes | App Functionality | Sentry's app-hang events, same reasoning |

**Not declared, each with its reason:**
- **Precise Location:** coordinates never leave the phone (§3.1).
- **Physical Address:** not asked.
- **Payment Info:** no card and no account. The Mobile Money transfer is declared as Other Financial
  Info.
- **Product Interaction:** favourites and read flags are features, not usage analytics (INFERRED;
  Pro answered the same).
- **Health, Fitness, Contacts, Emails or Text Messages, Audio, Gameplay, Customer Support, Browsing
  History, Advertising Data, Other Usage Data, Sensitive Info, Other Diagnostic Data:** none.

**Purchase History, here and on Pro:**
- **Here:** the client books paid services. The booking keeps the client's id even after deletion
  (anonymised), and the price the server computes sits on it.
- **Pro (app-store-forms §7.3):** it answered « no » because the app sends ids and the server computes
  the price. But by its own rule that data about the salon's clients counts, Pro arguably owes it too
  (§10 F9).

### 4.6 App Review Information and the review notes (English, ≤ 4,000 bytes)

| Field | Answer | Why |
|---|---|---|
| Sign-in required | **checked**, with the client review account (decision 301) | Pro checked it, with its demo account (app-store-forms §8) |
| User name, password | the review account's address and fixed code (decision 301) | — |
| Contact (name, phone, e-mail) | the owner's, as Pro | — |
| Notes | below | — |

**Draft, replaced on 2026-12-04 by [app-store-forms-client.md](app-store-forms-client.md) §6,** which is the one to paste:
it has [client-review-account.md](client-review-account.md) §9.3's paragraphs where this one has brackets.

```
MyWeli is a booking app for beauty salons in Abidjan, Côte d'Ivoire (hair, barber, nails, spa, massage). The app is in French.

NO ACCOUNT NEEDED TO BROWSE
Open the app: salons, services, prices in FCFA, team, reviews and the map are all visible signed out. The tabs are « Accueil », « Carte », « Rendez-vous » and « Actu »; the profile is the person icon at the top right of « Accueil ».

SIGN-IN (to book, keep favourites, see bookings)
[Q5: the review account's steps.] Or use « Continuer avec Apple » or « Continuer avec Google ». After the first sign-in the app asks for a phone number (« Votre numéro de téléphone »). Enter any valid number: for Côte d'Ivoire, +225 then 10 digits; tap the flag to choose another country. No SMS is sent and no code is asked. [Q1: why the number is asked.]

BOOKING
Open a salon, choose a service and a time, then send the request. It stays « en attente de confirmation du salon » until the salon accepts it in its own app. [Q6: which salon to book at.]

PAYMENTS
MyWeli sells nothing in the app. Some salons ask for a deposit for the service, paid outside the app directly to the salon by Mobile Money; MyWeli never handles the money. The client may attach a screenshot of the transfer as proof. These are physical services used in the salon (guideline 3.1.3(e)).

USER CONTENT
Reviews come only from clients whose booking was completed. Each review has « Signaler »; MyWeli's team reviews reports and hides reviews that break the rules in our terms (myweli.com/cgu). There is no messaging between users, so there is nothing to block. Clients reach us from Profil > « Aide & Support ».

LOCATION
Location is asked only when the client taps « Près de moi » or the map's location button. It stays on the phone: the app picks the nearest commune itself and sends only the commune's name.

ACCOUNT DELETION
Profil (the person icon) > « Supprimer mon compte », then type SUPPRIMER to confirm. Future bookings must be cancelled first. Also at https://myweli.com/suppression-compte.
```

### 4.7 iPhone only (decision 162)

- **The change:** `ios/tool/setup_flavours.rb`'s table gives the client `device_family: '1'`. That one
  value covers the six configurations that build `com.myweli.app`: Debug, Profile and Release, plus
  their « -consumer » twins (`setup_flavours.rb:185,226`). The script then regenerates `project.pbxproj`.
- **The text that follows it:**
  - the script's header, « Consumer keeps '1,2' » (`setup_flavours.rb:71`);
  - `ios_store_readiness_test`'s test name and its `'1,2'` expectation (`:220,235`);
  - `mobile-ios-flavours.md:174`;
  - `mobile-store-submission.md:250`.
- **The IPA read:** `UIDeviceFamily => [1]`.
- **Not changed:** the shared `Info.plist` keeps its iPad orientations, harmless for an iPhone-only app
  (Pro ships the same file). App Review may still run the app on an iPad in compatibility mode
  (INFERRED): one iPhone column, nothing to do.

### 4.8 Compliance, price, availability

- **Export compliance:** `ITSAppUsesNonExemptEncryption = false` (shared).
- **Content rights:** « Yes », as Pro.
- **Price:** free.
- **DSA trader status:** the account's, already declared (app-store-forms §9.1), read for this app in
  the console (UNVERIFIED).
- **Availability:** §12 Q7.

### 4.9 The IPA reads before an upload

Pro's §11.3, adapted: the same reads that caught real defects on Pro, each with the value that fails it.

| Read | Expected | Fails on |
|---|---|---|
| `CFBundleIdentifier` | `com.myweli.app` | `com.myweli.pro` |
| `CFBundleShortVersionString` | the record's version | anything else (App Store Connect refuses the build for the version) |
| `CFBundleName` / display name | « MyWeli » | « MyWeli Pro » |
| `CFBundleDevelopmentRegion`, `CFBundleLocalizations`, the `.lproj` folders | `fr` | `en` alone, or a missing `fr.lproj` |
| `UIDeviceFamily` | `[1]` | `[1, 2]` |
| Purpose strings | the client's | « galerie de votre établissement », or Pro's location string |
| `NSLocationAlwaysAndWhenInUseUsageDescription` | present, the client's text | missing (Apple flags the reference) |
| Calendar strings | both, the client's | missing |
| `ITSAppUsesNonExemptEncryption` | `false` | missing or `true` |
| The client's Google URL scheme | the consumer `REVERSED_CLIENT_ID` | Pro's |
| Entitlements | `aps-environment = production`, Sign in with Apple | `development`, or no Apple sign-in |
| `PrivacyInfo.xcprivacy` | present | missing |
| DK picker classes | 0 | any |
| The binary's links | exactly the five pages of §9.1, no `/pro` | any other page of `myweli.com` |
| The entry point | the client's strings in `App.framework` | Pro's strings (« Espace Pro ») |
| The icon | the client's | Pro's |
| Sentry symbols | uploaded | missing |

## 5. The Play packet — play-store-forms §8 rewritten

### 5.1 Listing

| Field | Limit | Proposed | Count |
|---|---|---|---|
| Name | 30 | `MyWeli — Beauté & rendez-vous` (2026-08-28's) | 29 |
| Short description | 80 | `Coiffure, barbier, onglerie, spa, massage : réservez votre salon à Abidjan.` | 75 |
| Full description | 4,000 | §4.2's, word for word (decision 113) | 953 |
| Category | — | **Beauté** (« Beauty ») | — |
| Contact | — | support@myweli.com, `https://myweli.com/support` (as Pro) | — |

### 5.2 Data safety

The principles are Pro's §4:
- processors (Google Cloud, Firebase, Sentry, Resend, Cloudflare, CARTO) are « collected », not
  « shared »;
- the salon a client books with receives the booking at the client's own request, which Play
  exempts from « shared »;
- nothing is sold;
- no data serves advertising, personalisation or developer communications;
- no data is processed ephemerally only.

**The general answers:**
- encrypted in transit: yes;
- deletion: yes, in the app (Profil → « Supprimer mon compte ») and at
  `https://myweli.com/suppression-compte`;
- account creation: « Nom d'utilisateur et autre authentification » and « OAuth », as Pro (§4).
  Android offers Google and an e-mail code; Apple is iOS only.

**What is collected:**

| Play type | Required? | Purposes | What |
|---|---|---|---|
| Personal info → Name | required | App functionality · Account management | §4.5 |
| Personal info → Email address | required | App functionality · Account management | §4.5 |
| Personal info → User IDs | required | App functionality · Account management | §4.5 |
| Personal info → Phone number | required | App functionality · Account management | the phone step (§3.5) |
| Financial info → Purchase history | required | App functionality | the bookings |
| Financial info → Other financial info | optional | App functionality | the deposit proof's content (§4.5) |
| Location → Approximate location | optional | App functionality | decision 300, as §4.5 |
| Photos and videos → Photos | optional | App functionality | avatar, review photos, deposit proof |
| App activity → In-app search history | optional | App functionality | §4.5 |
| App activity → Other user-generated content | optional | App functionality | reviews, notes, report reasons |
| App info and performance → Crash logs · Diagnostics | required | **Analytics** · App functionality | Sentry. Play's §4 already classes crashes as « Analyses » |
| Device or other IDs | **required** | App functionality | the FCM token; Firebase's installation id, created at launch (§10 F6), as Pro's « Obligatoire » |

**Not collected:** precise location, contacts, messages, audio, files, calendar (the app writes to it,
and nothing leaves), health, web history.

### 5.3 Sign-in details (English, ≤ 500 characters)

**Google's rule** (play-store-forms §2): credentials that always work, from anywhere, reusable, with
no one-time code. The e-mail code is a one-time code. Whether Play's reviewers use their own Google
account is UNVERIFIED. So this field depends on §12 Q5.

**Draft, replaced on 2026-12-04 by [play-store-forms.md](play-store-forms.md) §8.2,** which uses
client-review-account §9.3's text:

```
Browsing needs no account. To book: tap « Se connecter », enter [review address] under e-mail, then the code [fixed code]. Next, at « Votre numéro de téléphone », enter any valid number (+225 then 10 digits; tap the flag for another country). No SMS is sent. A booking stays « en attente de confirmation du salon » until the salon accepts it.
```

### 5.4 The other declarations

| Declaration | Answer | Why |
|---|---|---|
| Privacy policy | `https://myweli.com/politique-confidentialite` | also linked in the app (Profil → « À propos ») |
| Ads | No | no ad SDK |
| Advertising ID | No | no AD_ID in the merged manifest (re-read on the submitted AAB) |
| Target audience | **18 and over**; not for children | §12 Q8 |
| News · Government · Health · COVID-19 | No | — |
| **Financial features** | **None of the list** | no payment processed; a deposit goes from client to salon outside the app (Pro's answer) |
| **Content rating (IARC)** | Category « Utilitaire, productivité, communication ou autre », as Pro. Users interact or share content: **Yes** (public reviews, moderated after the fact, a completed booking first). Shares the user's location with others: **No**. Digital purchases: **No**. Violence, sexuality, language, substances, gambling: **No** | expected « Tout public » / PEGI 3, with « Interaction entre utilisateurs » (INFERRED, as Pro) |
| **Precise location declaration** (due 2027-01-27) | **None due** | the client has no `ACCESS_FINE_LOCATION` (A6); `tool/verify_android_location.sh` reads every PR's APK. The submitted AAB is read again |
| Trader status | answered (decision 150) | waits in the app's publishing overview |
| Closed test | decision 161 | **12 testers × 14 days, required** for each new app on a personal account (play-store-forms §6; Google's help, INFERRED to apply per app) |

## 6. What each PR changes

**PR 1 — the App Store packet:**
- `docs/design/app-store-forms-client.md` (§4);
- `ios/tool/setup_flavours.rb`, its regenerated `project.pbxproj`, and the texts of §4.7;
- `mobile-store-submission.md` §4's client label replaced by a link;
- the guards of §9.1.

It does not paste-mark its notes before §12 Q1 is settled.

**PR 2 — the Play packet:**
- `play-store-forms.md` §8 (§5), its date line and summary;
- the guards of §9.2.

Each has its own roadmap entry, a records follow-up, and the owner's merge. Neither deploys anything
(`mobile/` changes reach people only with a build).

## 7. Rollout

1. This spec: independent review (done, §14), the owner's answers (§12), merge.
2. **Two specs of their own, each on the owner's word:**
   - decision 297: the salon sees the phone the client gave, on that client's bookings, marked not
     verified (backend, MyWeli Pro, the policy's sentence);
   - decision 301: a client review account with a fixed code, through Pro's demo seam (backend, a
     deploy). *Its spec, with the texts for both stores: [client-review-account.md](client-review-account.md).
     In production since 2026-12-04.*

   And the policy's coarse-location sentence (decision 300), in a web text PR with the legal date. *Written
   2026-12-04, « Votre position »: « Dans l’application, « Près de moi » cherche sur votre téléphone la commune
   la plus proche. Comme une commune que vous choisissez dans la liste, son nom figure ensuite dans l’adresse de
   vos recherches, sans rien qui désigne votre compte, et reste 30 jours dans les journaux de requêtes décrits plus
   haut. » Pinned whole in `web/tests/legal.test.tsx`, with what makes it true in the app's code. Two more sentences came from
   the reviews of the packets (§15.1, §16.1; decision 328): « Vos favoris — les salons que vous gardez en favori, liés à votre
   compte et effacés avec lui. », and, under « Votre connexion », « Si vous vous connectez avec Google, Google reçoit aussi votre
   adresse IP, et peut s’en servir pour estimer votre région, contre la fraude. »*
3. PR 1, then PR 2, each reviewed and merged on the owner's word.
4. **Later, Track C, on the owner's « yes » at each step:**
   - after decision 164's salons, the client IPA and AAB built from `main`;
   - the reads of §4.9 and §7.2;
   - the device passes;
   - the console entries from these packets;
   - submission.

### 7.2 The AAB reads (Pro's step 5, adapted)

- **Package and code:** package `com.myweli.app`, the TLS line, the R8 marker, `proguard.map`, 16 KB
  pages, `libapp.so` without its debug section.
- **Permissions:** `tool/verify_android_permissions.sh` on an APK made from the AAB: our list and no
  other, so no `ACCESS_FINE_LOCATION`, no `AD_ID` and no `USE_BIOMETRIC` (§10 F5).
- **Sentry:** symbols and mapping uploaded.
  *Added 2026-12-22, before the first store build of this app:* alert `1425724` no longer has its
  « latest release » condition. With it, only one of the two apps can send a « new problem » e-mail
  ([observability-error-reporting.md](observability-error-reporting.md) §8.3).
  *2026-12-27: no longer a condition of the Android build, on the owner's « Yes, go ahead »; the change
  itself is still owed ([client-android-play-release.md](client-android-play-release.md) §9).*

## 8. Edge cases the packets must not miss

- **An Apple relay e-mail:** a client signing in with Apple may give one. The label's « Email Address »
  covers it.
- **The phone step blocks every sign-in** until a number is given, favourites and reports included
  (§3.5).
- **Reviews are visible signed out:** user-generated content is reachable without an account.
- **A booking is a request:** it stays pending until the salon accepts. A reviewer must not read that
  as broken, and the notes say so.
- **The deposit:** some salons have none, so the review path must not depend on a deposit.
- **The FCM token exists only after the permission is granted.** Firebase's installation id exists
  earlier (§10 F6). Device ID is declared either way.
- **A number a reviewer types reaches no one today.** If Q1 makes salons see the number, the notes
  must give a number that reaches no real person.

## 9. Guards (each watched red on the committed code before its PR merges)

Each guard is listed with what it cannot see.

### 9.1 PR 1

- **The listing guard** (`app_store_forms_client_test.dart`, new):
  - **checks:**
    - each field within its limit: name 30, subtitle 30, promotional text 170, keywords 100 bytes,
      description 4,000;
    - no Markdown in what is pasted;
    - no keyword repeats a word of the name or subtitle;
    - the categories named in the description are `salon_categories.dart`'s;
    - « Abidjan » holds while `locality_provider.dart` lists Abidjan alone.
  - **cannot see:** whether any other claim is true. Those are §4.2's evidence list, read again by
    each PR that changes a listed screen.
- **The review notes** (`app_review_notes_test.dart`, extended):
  - **checks:**
    - the client block exists under « coller tel quel » and weighs ≤ 4,000 bytes;
    - every « label » it quotes is a literal of the **file that shows it**: the buttons and the phone
      step in `login_screen.dart`, « Supprimer mon compte » and `SUPPRIMER` in `profile_screen.dart`,
      « Signaler » in the review widgets, the tabs in `consumer_bottom_nav.dart`, « en attente de
      confirmation du salon » in `booking_confirmation_screen.dart`;
    - the +225 digit count is `phone_numbering.dart`'s.
  - **cannot see:** platform gating (the Apple button is iOS only, and the notes are iOS's), and the
    server's answers (« no SMS », the 409).
- **The label rests on code — pins:**
  - the search service is built on the unauthenticated client (`dependency_injection.dart:114`);
  - the provider service sends no coordinate (`api_provider_service.dart:143-151`);
  - `PrivacyInfo.xcprivacy` keeps `NSPrivacyTracking = false`.

  A change to any of these turns the guard red, and the label's « not linked » or « not collected »
  rows are re-read with it.
- **iPhone only:** `ios_store_readiness_test` expects `1` for every client configuration.
- **A client `site_links` pin** (`consumer_site_links_test.dart`, new, Pro's shape):
  - **checks:** the import closure of `lib/main.dart` opens exactly the five pages
    (`/politique-confidentialite`, `/cgu`, `/mentions-legales`, `/suppression-compte`, `/support`),
    plus `tel:`, `wa.me`, the map apps, the Wave link and the store update URL, counted by call site;
  - **cannot see:** the binary, which §4.9's scan of the IPA covers.

### 9.2 PR 2

- **The Play forms test** (`play_store_forms_test.dart`, a client group):
  - **checks:**
    - the full description equals the App Store packet's (decision 113);
    - the name ≤ 30 and the short description ≤ 80;
    - the sign-in details ≤ 500 characters, and every label they quote is a literal of the file that
      shows it;
    - every App Store label row has its Play row, and the reverse.
  - **cannot see:** the console. The owner's entry is read back by hand, as for Pro.

## 10. Found while reading the binary — outside B3, for the owner

None is fixed here, and each is recorded so it is not lost. The labels above already declare what
these do. The phone step, the largest, is §3.5 and §12 Q1.

- **F1. « en cas de litige » is narrower than the code.** The policy says our team sees a deposit
  proof in a dispute (`web/app/politique-confidentialite/page.tsx:151-152`), but any admin token can
  read any proof (`be/deposit_service.dart:156-210`). Fix the access (a dispute only) or the sentence.
  **The owner chose the access** (2026-12-04, « Yes, start them »): its spec is
  [deposit-proof-admin-access.md](deposit-proof-admin-access.md). **Built 2026-12-14** (spec §11): the
  address answers an admin 403, and a dispute's page keeps the proof. **Live 2026-12-14** (revision
  `myweli-api-00072-pph`): the policy's sentence is now true as written.
- **F2. The salon's client card and the phone (policy).** The policy says the card holds your phone,
  but it holds it only when verified (§3.5). Q1's answer changes this sentence either way.
  **Closed 2026-12-03** (#962, decision 320): the policy now says when a card holds a number.
- **F3. A session survives « Déconnexion » — security, not only retention.**
  - Refresh tokens have no expiry (no `expires_at`, `migrations.dart:40-47`) and no nightly delete.
  - The client's logout only clears the phone (`m/services/api/api_auth_service.dart:375-378`); the
    server has no logout route (`backend/routes/auth/`).
  - So a refresh token copied before the logout stays valid until it is used. Rotation and reuse
    detection limit the damage, not the lifetime.
  - **Fixed since 2026-12-02** ([backend-session-end.md](backend-session-end.md)): the server, the website
    and the admin console are live; the two apps' sign-out ships with their next builds.
- **F4. The public review record carries `userId` and `appointmentId`.** That is B2 §10's « Public
  review ids », already filed. Review photo URLs carry the user id too (`be/upload_signing_service.dart:182`).
- **F5. `USE_BIOMETRIC` / `USE_FINGERPRINT` in the merged manifests of both apps.** The likely source
  (INFERRED) is `google_sign_in_android` pulling `androidx.credentials`, which brings
  `androidx.biometric`. The app uses no biometrics. Removing them with `tools:node="remove"` needs a
  Google sign-in test on a device afterwards.
  - **Removed 2026-12-04** (decision 305), in both apps. The source was the one INFERRED: Gradle names
    `androidx.credentials:credentials:1.6.0`, which `google_sign_in_android` brings.
  - **Read before removing,** on the release APKs of 2026-11-27: R8 drops all 83 `androidx.biometric`
    classes. The only code left that names Android's own fingerprint classes is
    `flutter_secure_storage`, which keeps the session. It calls them only when a key is locked behind a
    fingerprint, and our settings never do that (its default, and a test refuses any other).
  - **Guards:** the source manifest, and CI's read of the built APK against a full list, both ways
    ([`verify_android_permissions.sh`](../../tool/verify_android_permissions.sh)): the next library to
    bring a permission is refused, whatever it is.
  - **Still to do on a phone,** with each app's next Android build: sign in with Google, close the app,
    open it again and still be signed in.
  - **2026-12-15, in a store build:** MyWeli Pro's AAB 956 asks for 9 permissions, neither of these
    two among them (794 asked for 11); Play's bundle page lists 10, its own `CHECK_LICENSE` added
    ([android-play-release.md](android-play-release.md) §11). The Google sign-in above, on a phone
    with that build, is not done yet.
- **F6. Firebase creates an installation id at launch,** before sign-in or the notification
  permission (auto-init is on, an SDK default, INFERRED). It is declared as Device ID either way.
  Turning auto-init off until the permission is granted would match « only when notifications are
  allowed ».
- **F7. The Wave link's format is unconfirmed by its own code comment** (`m/core/utils/mobile_money.dart:4-6`).
  Clients tap it from the deposit sheet. A row for the device pass.
- **F8. The Profil button has no label.** It is an icon-only `InkWell` with no tooltip or `Semantics`
  (`m/screens/home/home_screen.dart:129-149`). SYSTEM.md §13 requires a tooltip on icon-only
  controls; a screen-reader user hears nothing, and a reviewer may not find the profile.
  **Fixed 2026-12-04** (decision 305), with four more controls of the same kind that the check found
  ([SYSTEM.md](SYSTEM.md) §21 row 102). It ships with each app's next build.
- **F9. Pro's label and « Purchase History ».** By Pro's own rule (its clients' data counts), Pro
  arguably owes Purchase History for the bookings a salon enters (§4.5).

- **F10. The map asks before iOS does, with a way out** (found by the review of PR 1, 2026-12-04). The banner « Voir les salons
  autour de vous ? » has « Activer » and « Plus tard » (`m/screens/map/map_screen.dart:706-715`). Apple's guidelines want a
  message shown before the system's question to have one button, which opens it (INFERRED, from memory: read the page before
  deciding), and App Review has refused apps for a « Not now » there (5.1.1(iv)). Decision 329 asks.
  *Answered « Yes, as recommended » on 2026-12-04, Apple's page read, and built: « Continuer » alone on iPhone, shown once
  ([consumer-location.md](consumer-location.md) §16).*

## 11. Not verified — and how each would be checked

| Item | How |
|---|---|
| The client record's adamId and current state | App Store Connect, the owner |
| The age rating Apple computes | the questionnaire, at entry |
| Whether Play's reviewers would sign in with their own Google account | Play's help, or a first review; §12 Q5 avoids depending on it |
| What Sentry's native SDKs put in a crash or hang event (an installation id?) | a native crash on a test build, read in Sentry |
| Sentry's region | Sentry's project settings |
| The submitted binaries' permissions and SDKs | §4.9 and §7.2, on the real artifacts |
| Whether Lifestyle is where the trade's booking apps sit | their store pages, at entry |
| The DSA status for this app | App Store Connect |
| That the closed test applies to this app too | Play's console, at the app's publishing overview |

## 12. Questions for the owner (each with a recommendation)

**Answered 2026-12-01: « Approve as recommended »** — decisions 297 (Q1, (a)), 298 (Q2), 299 (Q3), 300
(Q4, (a)), 301 (Q5, (a)), 302 (Q6, (a)), 303 (Q7), 304 (Q8), 305 (Q9).

1. **The phone step (§3.5) — blocking.** The app requires a number « so the salon can contact you »,
   but no salon receives it.
   - **(a)** The salon sees the number the client gave, on that client's bookings only, marked as not
     verified. Client cards keep the verified bar (T49). Its own spec: backend, MyWeli Pro, and the
     policy's F2 sentence.
   - **(b)** The number becomes optional until SMS can verify it. The step's text says why it is asked,
     the label marks Phone optional, and the policy follows.
   - **(c)** Keep it required and change only the text. There is no true reason to give, so this is
     not recommended.

   *Recommended: (a).* The salon needs a way to reach a client who is late or absent, a phone call is
   the way in Côte d'Ivoire, and it makes the step's sentence true.
2. **The listing texts (§4.2, §5.1)?** Approve them as written, without the « Vous êtes un salon ? »
   line. *Recommended: approve as written.*
3. **The App Store category?** *Recommended: Lifestyle, no secondary.*
4. **Location on the labels:**
   - **(a)** Declare « Coarse Location » / « Approximate location », not linked. The commune chosen
     from the position stays 30 days in the request logs, and CARTO sees the map's area. The policy
     then needs one sentence: the commune chosen near you is in the logged address. That is a web
     text PR with the legal date.
   - **(b)** Declare none, since no coordinate is ever sent.

   *Recommended: (a),* the cautious answer, consistent with B2's P7.
5. **Review credentials:**
   - **(a)** A client review account with a fixed code, through Pro's demo seam
     (`backend-demo-review-account.md`): its own spec, a backend slice and a deploy. It meets Google's
     rule (reusable, no one-time code) and Apple's « Sign-in required ».
   - **(b)** No account: Apple reviewers use Sign in with Apple, and Play reviewers their own Google
     account (UNVERIFIED that they will).

   *Recommended: (a).*
6. **Which salon does a reviewer book at?**
   - **(a)** A real public salon. The notes ask the reviewer to cancel the request, and the owner warns
     the salon during the review.
   - **(b)** A review salon seen only by the review account: its own spec, visibility by account.
   - **(c)** A public MyWeli demo salon: gap 2's « invented salon », shown to real clients. Not
     recommended.

   *Recommended: (a),* once decision 164's salons are public.
7. **App Store availability?** Every country possible, as Pro (decision 108), or Côte d'Ivoire only?
   *Recommended: as Pro.* The salons are all in Abidjan, and the listing says so.
8. **Play's target audience?** *Recommended: 18 and over, as Pro.* It keeps the app out of the
   Families policy, and the CGU set no minimum age either way.
9. **The defects of §10?** *Recommended: file F1, F3, F5 and F8 as their own small PRs after B3:*
   - F1 the deposit access or its sentence;
   - F3 session expiry and a logout route — security, first;
   - F5 the Android manifest;
   - F8 the Profil button's label.

   F2 follows Q1, F4 is already filed, F6 and F7 go to the device pass, and F9 to Pro's label.

## 13. Definition of done

- [x] The owner's answers (§12), recorded as decisions 297–305; this spec → Approved (2026-12-01).
- [x] Decision 297's spec and PR merged (done 2026-12-03), and 301's review account deployed (done
      2026-12-04), before PR 1's notes are marked paste-ready; decision 300's policy sentence live
      before the label is entered (done 2026-12-04, #972).
- [x] PR 1: the packet, iPhone only, §9.1's guards each watched red; analyze 0; reviewed; merged (#973).
- [x] PR 2: §8 rewritten, §9.2's guards watched red; reviewed; merged (#974).
- [x] mobile-store-submission §4 (PR 1) and the audit's B3 row, gap 4's packet half and gap 5's label half
      (PR 1, then PR 2) updated.
- [x] Feature branches and PRs; CI green; no attribution line.

## 14. Independent review (2026-12-01)

One reader, told to refute this spec, checked every claim against the code and against Pro's
packets.
- **Blocker 1 — the phone step's reason is false:** §3.5, §12 Q1. It was §10 F2 in the first draft,
  understated as a policy sentence.
- **Blocker 2 — the notes said nothing of user content (1.2):** §4.6's USER CONTENT and LOCATION
  sections.
- **Should-fix, all taken:**
  - **The texts:**
    - a booking is a request (the listing and the notes);
    - where Profil is, and typing `SUPPRIMER` to delete;
    - the App Review Information fields.
  - **The labels:**
    - Sentry's « not linked » is INFERRED for native events;
    - the deposit proof's content declared as Other Financial Info;
    - the policy sentence Q4 (a) needs;
    - Device IDs required on Play;
    - Play's account-creation vocabulary.
  - **The closed test:** required, not « probably ».
  - **Review credentials:** Q5 is made conditional on Google's rule.
  - **iPhone only:** the full list of texts to update.
  - **The guards:** each names what it cannot see; the label pins on the code; the notes' labels
    matched to the file that shows them; §4.9 restored to Pro's full list, each row with its failing
    value.
  - **F3:** raised to a security finding.
- **Nits, taken:**
  - the subtitle « de beauté »;
  - « à Abidjan »;
  - « se présente » without « en entier »;
  - the policy sentence dropped from the description;
  - reminders also in the feed;
  - the calendar strings;
  - Health or Wellness Topics;
  - the IARC category and PEGI 3;
  - the privacy-policy row;
  - the flag tap;
  - the six configurations.
- **Answered, not taken:**
  - **`AUTH_METHODS`:** « only visible in CI » — it is in the production manifest,
    `service.yaml:127-128`.
  - **The no-break space before « : »:** Pro's published texts use a plain space (21 times, none
    no-break), and the listing follows them.
- **Added from the review's « other »:** F7 (Wave), F8 (the Profil button), F9 (Pro's Purchase
  History).

## 15. As built — PR 1, the App Store packet (2026-12-04)

On the owner's « Merge, then B3 ». Branch `feat/app-store-packet-client`.

- **The packet:** [app-store-forms-client.md](app-store-forms-client.md), in French like Pro's. The texts of §4.2 are
  unchanged, counted by a script. The notes are §4.6 with client-review-account §9.3's three paragraphs.
- **iPhone only (§4.7):** the six client configurations are `1`; the project file was regenerated by the script, and those six
  lines are the only ones that moved.
- **The guards (§9.1):** `app_store_forms_client_test.dart` (21 tests), `consumer_site_links_test.dart` (10),
  `ios_store_readiness_test.dart`. The labels quoted to both stores are in one list, `test/support/client_labels.dart`.

**Where the build differs from this spec:**

| This spec | Built |
|---|---|
| the notes are « coller tel quel » | they wait for a name: `<SALON>`, the salon of decision 302. One blank, counted by the test, with 1,100 bytes to spare |
| the notes' guard goes in `app_review_notes_test.dart` | it is in the new file, with the rest of this packet. Pro's test reads Pro's document |
| the +225 digit count is pinned | the notes no longer say it: the review account has a number already |
| « It stays on the phone » (location) | « The coordinates never leave the phone »: the map's area does, with the tiles |
| the IPA scan's shape | a script, run on two real unsigned builds: it accepts the client's, and refuses Pro's, a truncated file, and a sixth page of the site |
| `app_store_forms_client_test` lists | two more checks: the script's words against the code, and no six-digit number anywhere in the packet (the review account's code) |

### 15.1 What an independent review changed (2026-12-04)

Read by a reviewer told to refute it, on their own copy: one blocker, seven to fix, about fifteen small ones. Each was checked again in the code
or on the built app before it was fixed.

| Found | Now |
|---|---|
| **Blocker for the label.** It said « nothing » for types that Google Sign-In, Firebase and Sentry declare in files the app carries, and « not linked » for a location Google links. Apple asks for the practices of « third-party partners whose code you integrate » | the label has them (§5.1, §5.2 of the packet), a table says where each comes from (§5.4), and a third script reads them in the IPA and refuses a type the label does not have. It was run on the built app: it accepts this label and refuses the first one |
| « Product Interaction: no » against the packet's own rule on the request logs | declared, not linked: the salons opened and the app's launches are in the same logs |
| The notes: location is also asked from the map's banner, and from outside Abidjan the map opens on an empty place | said, with the way round it |
| The notes: « cancelled after a few hours » is false for a booking made in California's morning | « by the next morning in Abidjan at the latest », tied to the server's hours |
| A salon that asks for a deposit leaves a reviewer with « Payer l'acompte » and nothing else | the salon must ask for none: said to the owner and in the notes. *Since decision 416 (2026-12-23) the booking is made first and the deposit asked after; the rule stays, for the booking it would leave that salon* |
| §9's first block stopped halfway in the Mac's Terminal: zsh knows no comment, and an apostrophe in one opened a quote | no comment in a pasted block, held by a test; a missing file says so. Pro's §11.3 had the same line, and is corrected |
| Two buttons could be renamed with every test green: the same word is also the title of a dialog | each label is looked for on its own button or field |
| A header added in the shared HTTP layer was invisible to the « not linked » test | the test reads the request where it leaves the app |

**A second review,** of these corrections and of PR 2, the same day:

| Found | Now |
|---|---|
| The favourites, kept with the account, were declared in neither store, nor named in the policy | « Other Usage Data » is ours too, and the policy says « Vos favoris » (#972). With them, the notifications marked read |
| « Other Data Types: Google and Firebase only » forgot the server's fingerprint of the IP address | said |
| A booking made for the same day is not cancelled by the task: it takes only what is still to come | the notes ask for a later day, at 9:00 or after |
| The libraries' script read the file's own « tracking » and not each type's, nor the domains, and refused a short IPA without saying why | it reads the three, and says how many files it read |
| Decision 328 mixed what our server keeps with what the libraries declare, and did not say what the public page would show | it asks about the libraries alone, and says it |

**Not taken:** nothing. **Left for the owner:** decisions 328 (the label) and 329 (the map's banner), both answered
« Yes, as recommended » the same day.

## 16. As built — PR 2, the Play packet (2026-12-04)

Branch `feat/play-packet-client`, on top of PR 1: its description and its label are read from PR 1's packet.

- **[play-store-forms.md](play-store-forms.md) §8 is rewritten** from §5, with the French names the console uses (read there for Pro),
  and the AAB's reads (§7.2). The 2026-08-28 texts are gone.
- **The guards (§9.2):** nine tests in `play_store_forms_test.dart`. The description is the App Store's, word for word; the limits
  and the counts; the labels quoted to Google, in the file that shows them; the account, and no code; the two labels row by row,
  both ways but one; what is required and why; one blank, the salon.

**Where the build differs from this spec:**

| This spec | Built |
|---|---|
| Crash logs · Diagnostics: « Analytics · App functionality » | « Analyses » alone, as Pro's form in the console says since 2026-10-28. Google's own definition of Analytics names crashes |
| the sign-in text of §5.3 | client-review-account §9.3's: the review account already has a number, so no step asks for one |
| « support page (as Pro) » | the support page, but Pro's field has the home page. The client's keeps the approved one |
| « every App Store label row has its Play row, and the reverse » | but for « Other Data Types »: our part and Firebase's are in two other rows, and the rest is what Google's sign-in library declares on iPhone. On Android the sign-in goes through the phone's own Google services, and no page of Google's says the app collects it (UNVERIFIED: none was found) |
| — | « Interactions avec l'appli » for the request logs and « Autres actions » for the favourites, as on the App Store (§15.1) |
| « App functionality » alone for the search and the location | with « Analyses » and « Prévention des fraudes, sécurité et conformité »: the policy says the request logs serve diagnosis and security |
| the sign-in text names no salon | it waits for `<SALON>`, like Apple's, and asks for a later day |

### 16.1 The second review (2026-12-04)

Found here, and fixed: « before typing anything, public salons » would have made the recommended answer to decision 161 impossible,
since Data safety is due from the closed test; the Play text sent a reviewer to any salon; the purposes and the favourites above;
Pro's own form says « no » to facts declared here, and now has a dated note; §8.7 forgot two of Pro's reads.
