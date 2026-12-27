/// L1 — the legal documents' single source of truth.
///
/// Four pages, one date, one company block. The date is here rather than in each
/// page because four documents that each carried their own would drift the first
/// time one was amended — and a privacy policy dated later than the practice it
/// describes is worse than an undated one.
///
/// **`COMPANY` is where the RCCM lands — but it is NOT the only edit.** MyWeli
/// is not registered yet (owner decision, docs/design/legal-l1.md §12), so
/// `registration` says so plainly rather than leaving a blank that reads as an
/// oversight. This file used to claim registration was "one edit" here; it is
/// not — most of the surfaces are hard-coded prose in other documents. **The
/// number is deliberately not written here**: the first version of this fix
/// said "six" in three files while the manifest said "five", which is the same
/// stale-count defect one level out. The list — and what each becomes — is
/// `infra/legal/registration-manifest.json`, and
/// `tests/registration-claim.test.ts` prints it as a checklist the moment
/// `registered` is flipped.
///
/// **`LEGAL_ROUTES` is half of a cross-surface contract.** `AppConfig.privacyUrl`
/// and its three siblings build these exact paths into the mobile binary. No mobile
/// test can reach the web, so this list and `mobile/lib/core/config/app_config.dart`
/// are reviewed together, in one PR. `tests/legal.test.tsx` pins the slugs, and
/// `tests/store-linked-pages.test.tsx` reads that Dart file against the same paths.
///
/// Consumed by: the four `app/*/page.tsx`, `components/SiteFooter.tsx`,
/// `app/sitemap.ts`, and `backend/lib/src/slug.dart`'s `reservedPublicSlugs`
/// (which must contain all four, or a salon can take `/cgu` and be shadowed by
/// the static route).

/// What `components/legal/LegalPage.tsx`'s `DocumentPage` shell needs to render
/// a document: the four below, and `/pro/suppression-compte`
/// (`lib/proAccountDeletion.ts`), which is not one of them and has no footer link.
export type DocumentRoute = {
  /// Absolute path, leading slash, no trailing slash.
  readonly slug: string;
  /// The page's `<h1>` — its core entity (WEB-SYSTEM §4).
  readonly h1: string;
  /// The `<title>`, which `defaultMetadata`'s template suffixes with « · MyWeli ».
  readonly title: string;
  readonly description: string;
};

/// A document's « Dernière mise à jour » and its JSON-LD `dateModified`.
export type DocumentDate = {
  readonly iso: string;
  readonly label: string;
};

export type LegalRoute = DocumentRoute & {
  /// Shown in the footer, where « Politique de confidentialité » is too long to
  /// sit beside three siblings on a 375px phone.
  readonly footerLabel: string;
};

export const LEGAL_ROUTES: readonly LegalRoute[] = [
  {
    slug: '/politique-confidentialite',
    h1: 'Politique de confidentialité',
    title: 'Politique de confidentialité',
    description:
      'Quelles données MyWeli traite, pourquoi, avec qui elles sont partagées, ' +
      'et comment les consulter, les exporter ou les supprimer.',
    footerLabel: 'Politique de confidentialité',
  },
  {
    slug: '/cgu',
    h1: 'Conditions générales d’utilisation',
    title: 'Conditions générales d’utilisation',
    description:
      'Les règles d’utilisation de MyWeli : le rôle d’intermédiaire, les ' +
      'acomptes, les annulations, les avis et les responsabilités de chacun.',
    footerLabel: 'Conditions d’utilisation',
  },
  {
    slug: '/mentions-legales',
    h1: 'Mentions légales',
    title: 'Mentions légales',
    description:
      'Éditeur, directeur de la publication, hébergeurs et propriété ' +
      'intellectuelle du service MyWeli.',
    footerLabel: 'Mentions légales',
  },
  {
    slug: '/suppression-compte',
    h1: 'Supprimer votre compte',
    title: 'Supprimer votre compte',
    description:
      'Comment supprimer votre compte MyWeli, et exactement ce qui est ' +
      'supprimé, anonymisé ou conservé.',
    footerLabel: 'Supprimer mon compte',
  },
] as const;

export function legalRoute(slug: string): LegalRoute {
  const found = LEGAL_ROUTES.find((r) => r.slug === slug);
  if (!found) throw new Error(`unknown legal route: ${slug}`);
  return found;
}

/// One date for all four documents.
///
/// `iso` feeds `dateModified` in the JSON-LD; `label` is what a human reads.
/// Written out rather than formatted at render time, because a page rendered at
/// build time and a page rendered on request must not disagree — and because a
/// legal document's date is a claim, not a timestamp.
///
/// **Bumped 2026-08-22**: the cookies section named Google as « la seule chose
/// qui ne vienne pas de nous », which was not true — « Continuer avec Apple »
/// loads a script from `appleid.cdn-apple.com` on the same terms. Apple is now
/// described rather than counted. Found by an audit, not by the page changing.
///
/// **Bumped 2026-08-21**: the cookies section now describes a page that only
/// contacts Google once the visitor chooses Google. It also repairs a breach of
/// the rule below — the 2026-08-20 rewrite of that same section (g_state named,
/// mobile added as a third Sentry surface, Termii disclosed, Twilio removed)
/// shipped WITHOUT bumping this constant, so for two days the page carried a
/// « Dernière mise à jour » and a JSON-LD `dateModified` that predated its own
/// substance. That is precisely the concealment reading this rule exists to
/// avoid, committed by the very change that wrote the rule down.
///
/// **Bumped 2026-08-18** for a substantive correction to the privacy policy: two
/// claims in « Ce que nous ne faisons pas » had become false and were replaced
/// by a « Journaux techniques et rapports d'erreur » section. The shared date
/// means the other three documents now show a date on which they did not
/// change — the accepted cost of one date. The alternative is worse: a privacy
/// policy whose substance moved while its date stood still is the version a
/// regulator reads as concealment.
///
/// **Bumped 2026-10-21**: a deleted salon owner's salon loses its numbers and
/// its address (docs/design/backend-integrity-batch6.md §2.3, decision 17) —
/// said in the privacy policy and on « Supprimer votre compte ».
///
/// **Bumped 2026-10-26** (BACKLOG B0.4, decision 3): every API call goes
/// through Cloudflare since 2026-10-07, so Google Cloud's request logs carry
/// Cloudflare's address, not the visitor's — the policy said the opposite;
/// the processors' « protection au moins équivalente » (App Store 5.1.1(i));
/// each app's export path; and Cloudflare's second role in the hosts below.
///
/// **Bumped 2026-11-13** (BACKLOG B0.18, website 4b, #785): the CGU's §7 says
/// MyWeli validates every salon before it goes live (salon-go-live-approval.md
/// §6.4, Q7). That PR moved the date and the manifest but left this note out;
/// B0.23 writes it.
///
/// **Bumped 2026-11-14** (BACKLOG B0.23, decision 143,
/// docs/design/web-privacy-pro-deletion.md): the privacy policy tells a Pro the
/// truth about deletion — « Profil → Compte » on the web, « Aide & Support » for
/// whoever cannot sign in, the verification documents named in full and a
/// replaced one erased, a deleted owner's salon kept and hidden with no limit
/// set, its photos still reachable, MyWeli's decision log and the salon team's
/// action log. **This date is the merge day** (that spec, §4): if the PR merges
/// later, `iso`, `label` and the manifest's `legalUpdatedAtWhenPending` are set
/// again, together, in its last commit.
///
/// **Bumped 2026-11-30** (BACKLOG B0.24, decisions 153–158,
/// docs/design/deleted-owner-salon-purge.md §10 step 6): « Conservation » now
/// gives a deleted owner's salon a limit — it and its photos are deleted 90
/// days after the owner's deletion, the written reasons of our decisions by
/// then; the team log goes with the salon and its search text after 90 days;
/// and a client's bookings, reviews and card go with a deleted salon. True
/// since production runs the purge (`SALON_PURGE_MODE=execute`, 2026-11-29).
/// **This date is the merge day**: if the PR merges later, `iso`, `label` and
/// the manifest's `legalUpdatedAtWhenPending` are set again, together, in its
/// last commit. B2 (the consumer-app audit) also changes the policy: whichever
/// merges second rebases and sets the date again.
///
/// **Bumped 2026-12-01** (BACKLOG B0.10, B2w, decisions 291–295,
/// docs/design/consumer-privacy-truth.md §4): the policy says what MyWeli does
/// with a client's data — the search text in the request logs, a client's own
/// profile photo and the old one erased, sign-in codes erased within two days,
/// Apple's token, what a review shows, the notification history, no message
/// logged while sending is off and 90 days once on, CARTO seeing the map's
/// area; `/suppression-compte` names the profile photos, Apple, what goes with
/// a deleted salon, the message log, the salon's notes and our team's
/// decisions. True since B2-api's deploy (2026-11-30, that spec §14.3).
/// **This date is the merge day**: if the PR merges later, `iso`, `label` and
/// the manifest's `legalUpdatedAtWhenPending` are set again, together, in its
/// last commit.
///
/// **Bumped 2026-12-03** (BACKLOG B0.10, decisions 297 and 317–321,
/// docs/design/client-phone-for-salon.md §3.6): the policy says that the salon
/// a client books sees their name and the number on their account, on that
/// booking, until 30 days after it; what a client card may hold; that salons are
/// among those who receive data. `/suppression-compte` says that what a salon
/// typed itself stays with it. **The server sends the number only from an image
/// built on this commit or later**, so the policy is online before the first
/// one leaves. **This date is the merge day**: if the PR merges later, `iso`,
/// `label` and the manifest's `legalUpdatedAtWhenPending` are set again,
/// together, in its last commit.
///
/// **Bumped 2026-12-04** (BACKLOG B0.10, decision 300,
/// docs/design/consumer-store-packet.md §12 Q4): « Votre position » says that
/// the commune « Près de moi » found is in the logged address of the searches.
/// The client app's two store forms declare an approximate location for that
/// reason, so this sentence is online before they are filled in. Two more, found
/// while reviewing those forms (decision 328): the favourites, which the forms
/// declare too, and what Google says its sign-in does with an IP address
/// (developers.google.com/identity/sign-in/ios/app-privacy). **This date is
/// the merge day,** under the same rule as above.
///
/// **Bumped 2026-12-23** (BACKLOG B20.3, decisions 394 and 411,
/// docs/design/admin-clients-page-erase.md §11 question 16 and §9 step 6): the
/// policy says that a deletion made by our support waits while a « réclamation »
/// is open on one of the person's bookings, so « une seule condition » is now
/// said of a deletion the person makes themself; it names what our team can see
/// of a client's account; `/suppression-compte` says that the written record of
/// a « réclamation » stays. True since the server that applies the wait and
/// sends that page went live (2026-12-23), and online before the console that
/// uses them is deployed. **This date is the merge day**: if the PR merges
/// later, `iso`, `label` and the manifest's `legalUpdatedAtWhenPending` are set
/// again, together, in its last commit.
///
/// **Bumped 2026-12-27** (BACKLOG B12.19, decision 474,
/// docs/design/salon-sees-booking-note.md §5): the policy says that the salon
/// reads the notes on a booking, which its screens now show, and that a note may
/// be about health. **This date is the merge day too**: set the three again,
/// together, if the PR merges later.
export const LEGAL_UPDATED_AT = {
  iso: '2026-12-27',
  label: '27 décembre 2026',
} as const;

export const COMPANY = {
  tradingName: 'MyWeli',
  /// No RCCM yet — the honest statement, not a blank.
  registration:
    'société en cours d’immatriculation au Registre du Commerce et du Crédit ' +
    'Mobilier de Côte d’Ivoire',
  /// Filled at registration; until then the page says so rather than inventing.
  pendingFacts: [
    'numéro RCCM',
    'siège social',
    'capital social',
    'numéro de compte contribuable',
    'représentant légal',
  ],
  /// Mentions légales name the host; ours are three, in two jurisdictions.
  hosts: [
    'Google Cloud — serveurs applicatifs et base de données, Paris (France)',
    'Vercel Inc. — site web, États-Unis',
    'Cloudflare Inc. — stockage des fichiers (R2) et passage des appels à l’API',
  ],
} as const;
