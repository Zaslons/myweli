/// What the app says when something fails (docs/design/app-failure-messages.md
/// §8, the owner's words of 2026-10-21). Two sentences, the same on the web
/// (`NO_CONNECTION_MESSAGE` and `GENERIC_ERROR_MESSAGE` in
/// `web/lib/api/network.ts`), and since 2026-12-22 a third for a save nobody
/// can vouch for ([kMaybeSavedMessage]).
library;

/// Nothing answered — no network, the connection dropped. The ONLY sentence
/// for it: « Connexion au serveur impossible » is retired.
const kNoConnectionMessage = 'Pas de connexion. Réessayez.';

/// A save without a key that got no answer in time: the server may have done
/// it, so « Réessayez » alone would be a lie, and a second try could be
/// refused for something that worked (docs/design/network-time-limits.md
/// §4.2, decision 385). A save under a key never says it: the app asks again
/// by itself, and that replays.
const kMaybeSavedMessage =
    'Pas de réponse. C’est peut-être enregistré : vérifiez avant de '
    'réessayer.';

/// Something answered that the app cannot use, a refusal whose code has no
/// sentence of its own, or an exception. Never « Erreur » alone, never an
/// exception's text, never the server's own `message`.
const kGenericErrorMessage = 'Une erreur est survenue. Réessayez.';

/// What the person reads when the server ended the session — what happened,
/// then what to do (SYSTEM.md §17). « Expiré » is the usual case; a session
/// revoked, or an account deleted elsewhere, gets it too: the person has one
/// thing to do either way. docs/design/consumer-account-scope.md §7.
const String kSessionEndedMessage = 'Votre session a expiré. Reconnectez-vous.';

/// A sign-in with no Pro account (`provider_not_found`) — the API mapping,
/// the mock and [ProAuthProvider] after the last invitation is declined say
/// the same sentence. It never points to a sign-up, and nothing else on the
/// login screen does: the app neither signs a business up nor links to where
/// one signs up (App Store 3.1.1, refused twice). The hint serves an invited
/// employee who signed in with another address.
/// docs/design/pro-app-login-only.md §4.2 · docs/design/app-review-round-2.md §4.
const kNoProAccountMessage =
    '$kNoProAccountAtAddress Si votre salon '
    'vous a invité, connectez-vous avec l’adresse qui a reçu l’invitation.';

/// The first sentence of [kNoProAccountMessage], alone: what the admin
/// console's « Trouver par e-mail » says when no Pro account holds the
/// address (docs/design/admin-salons-list-owner.md §2.8, §2.10). One
/// definition, so the two cannot drift apart.
const kNoProAccountAtAddress =
    'Aucun compte MyWeli Pro n’est associé à cette adresse.';

/// A Google (or Apple) sign-in whose verified address belongs to a Pro
/// account linked to ANOTHER Google account (Apple ID): `409
/// social_link_taken`, never relinked (B16.4, decision 284). The code is the
/// same on both routes; the sentence names the button that was used, and
/// points to the way in that still works, the e-mail code — one tap away on
/// the sign-in and the Android sign-up alike. The API service and the mock
/// say the same sentence. docs/design/auth-store-twins.md §5.6.
const kGoogleLinkTakenMessage =
    'Votre compte MyWeli Pro est relié à un autre compte Google. '
    'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';

/// [kGoogleLinkTakenMessage]'s Apple twin.
const kAppleLinkTakenMessage =
    'Votre compte MyWeli Pro est relié à un autre identifiant Apple. '
    'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';

/// « Continuer avec Apple » failed on the device with iOS error 1000
/// (`AuthorizationErrorCode.unknown`), before any request — usually a phone
/// with no Apple Account signed in, an inference the error itself cannot
/// confirm, so the sentence asks to CHECK rather than names the cause. Every
/// other Apple failure keeps « Connexion Apple impossible. ».
/// docs/design/apple-signin-error-1000.md §2.3 (B0.14, owner's choice A).
const kAppleAccountCheckMessage =
    'Connexion Apple impossible sur cet appareil. Vérifiez dans Réglages '
    'qu’un compte Apple est connecté, puis réessayez.';

/// An address change whose new address another account has PROVEN
/// (`email_taken`, B16.3 — docs/design/account-email-change.md §5.4). Said
/// only after the right code (decision 262), so only the inbox's owner hears
/// it, and that code still signs them in: the second sentence says how. The
/// API mapping and the mock say the same words.
const kEmailTakenMessage =
    'Cette adresse est déjà celle d’un autre compte MyWeli. Pour l’utiliser, '
    'connectez-vous avec elle.';
