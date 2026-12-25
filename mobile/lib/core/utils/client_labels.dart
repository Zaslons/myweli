import '../../models/admin_client.dart';
import 'formatters.dart';
import 'salon_time.dart';
import 'status_labels.dart';

/// The admin console's words for a client account
/// (docs/design/admin-clients-page-erase.md §2.16). A sentence that words a
/// server's code is `AdminService.clientSentenceFor`'s.
abstract final class ClientLabels {
  static const unnamed = 'Client sans nom';

  static const noPhone = 'Pas de téléphone';

  /// Under a phone number nobody proved.
  static const phoneUnverified = 'Numéro non vérifié';

  /// Under a client's number, on their page, when [others] other client
  /// accounts carry exactly that number
  /// (docs/design/phone-number-one-account.md §3.4, decision 434); null when
  /// none does: nothing is said then. Also what a screen reader hears of a
  /// row of the list ([alsoOnMark] alone would not say what is on them).
  ///
  /// The count is glued to the word after it (SYSTEM.md §13.3): a line can
  /// end before « comptes », never between « 2 » and « autres ».
  static String? phoneAlsoOn(int others) {
    if (others <= 0) return null;
    final accounts = Formatters.count(
      others,
      'autre compte client',
      'autres comptes clients',
    );
    return 'Ce numéro figure aussi sur $accounts.';
  }

  /// In a row of the list, under a number [others] other client accounts
  /// carry too (docs/design/admin-clients-shared-number-in-list.md §3.2,
  /// decision 454): « Aussi sur 1 autre compte », « Aussi sur 2 autres
  /// comptes ». Null when none does. Words only, in the grey of
  /// [phoneUnverified]; not a control (decision 455).
  static String? alsoOnMark(int others) {
    if (others <= 0) return null;
    final accounts = Formatters.count(others, 'autre compte', 'autres comptes');
    return 'Aussi sur $accounts';
  }

  /// The way from that sentence to the Clients list searched on the number,
  /// and what a screen reader hears of it: « ces comptes » alone does not say
  /// which. The heard words begin with the words on screen, as « Voir le
  /// litige … » does: someone who speaks to their computer says what they
  /// see.
  static const seePhoneAccounts = 'Voir ces comptes';
  static const seePhoneAccountsHeard =
      '$seePhoneAccounts qui ont le même numéro';

  /// Whether an account's address is proven.
  static const emailVerified = 'Adresse vérifiée';
  static const emailNotVerified = 'Adresse non vérifiée';

  /// The list's tabs, in the words the console shows (the fourth: decision
  /// 456). The screen gives each tab its label by a `switch`, so that a tab
  /// without a label does not compile.
  static const tabAll = 'Tous';
  static const tabActive = 'Actifs';
  static const tabBanned = 'Bannis';
  static const tabSharedPhone = 'Numéro partagé';

  /// The list's empty states, by tab. « Actifs » and « Bannis » have no
  /// sentence under their title; « Numéro partagé » has one (decision 458).
  static const emptyAllTitle = 'Aucun client';
  static const emptyAllText = 'Aucun client n’est encore inscrit.';
  static const emptyActive = 'Aucun client actif';
  static const emptyBanned = 'Aucun client banni';
  static const emptySharedPhone = 'Aucun numéro partagé';
  static const emptySharedPhoneText =
      'Aucun numéro ne figure sur plusieurs comptes clients.';

  /// « Numéro partagé » against a server that does not narrow the list to
  /// the shared numbers: it answered rows that are not (decision 459;
  /// `AdminUsersProvider`, which says when). In the words of
  /// [lookupOlderServer].
  static const sharedPhoneOlderServer =
      'Le serveur ne gère pas encore cette liste.';

  /// Under « Aucun résultat ».
  static String emptySearch(String query) =>
      'Aucun client ne correspond à « $query ».';

  /// « Trouver par e-mail », on the clients' list.
  static const lookupTitle = 'Trouver un client par e-mail';
  static const lookupNone = 'Aucun compte client à cette adresse.';
  static const lookupOlderServer =
      'Le serveur ne gère pas encore cette recherche.';
  static const openPage = 'Ouvrir la fiche';

  /// The client's page: the ways to sign in that work for the account, in this
  /// order, or that there is none. A way this build does not know is not said.
  static String signInMethods(List<String> methods) {
    const names = {
      'google': 'Google',
      'apple': 'Apple',
      'email': 'Code par e-mail',
      'phone': 'Numéro vérifié',
    };
    final known = [
      for (final MapEntry(key: way, value: name) in names.entries)
        if (methods.contains(way)) name,
    ];
    return known.isEmpty
        ? 'Aucun moyen de connexion vérifié'
        : known.join(' · ');
  }

  /// What the page says of a ban, a line each; empty when there was none.
  ///
  /// The account's status and the audit log can disagree, after a change made
  /// in the database: a banned client whose last ban found was lifted has a
  /// ban nobody can date; an active one whose last ban was never lifted still
  /// had it.
  static List<String> suspension({
    required bool banned,
    required AdminSuspension? last,
  }) {
    final at = last?.at;
    final lifted = last?.liftedAt;
    if (last == null || at == null || (banned && lifted != null)) {
      return [if (banned) 'Date et motif non disponibles.'];
    }
    return [
      lifted == null
          ? 'Banni le ${day(at)}.'
          : 'Banni le ${day(at)}, réactivé le ${day(lifted)}.',
      switch (last.reason) {
        final reason? => 'Motif : $reason',
        null => 'Aucun motif écrit.',
      },
    ];
  }

  /// A banned client with bookings to come.
  static const cannotCancelWhileBanned =
      'Ce client ne peut pas annuler ses rendez-vous à venir tant qu’il est '
      'banni. Réactivez le compte pour qu’il puisse le faire.';

  /// The client does not exist: the page's state, and its way out.
  static const goneTitle = 'Client introuvable';
  static const goneText = 'Aucun client ne correspond à ce lien.';
  static const goneAction = 'Voir les clients';

  /// The bar, when the client went while their page was open.
  static const goneBar = 'Ce client n’existe plus.';

  /// Above a page that stays when it could not be read again; the failure's
  /// own sentence follows it.
  static const pageNotRefreshed = 'La fiche n’a pas été mise à jour.';

  /// The page's actions, and why « Effacer le compte » is disabled.
  static const erase = 'Effacer le compte';
  static const ban = 'Bannir';
  static const unban = 'Réactiver';
  static const eraseNoAddress =
      'Pas d’adresse e-mail sur ce compte : l’effacement ne peut pas être '
      'confirmé ici.';
  static const eraseUnderway = 'Un effacement de ce compte est en cours.';

  /// « Effacer le compte »'s dialog: the question, what goes and what stays,
  /// and what a banned client's erase does not keep.
  static String eraseTitle(String? name) => _isUnnamed(name)
      ? 'Effacer ce compte ?'
      : 'Effacer le compte ${Formatters.de(name!)} ?';
  static const eraseEffect =
      'L’effacement est définitif. Le profil, les connexions, les favoris et '
      'les captures d’acompte sont supprimés. Les rendez-vous et les avis '
      'restent, sans son nom.';
  static const eraseBanned =
      'Ce client est banni. Rien n’est gardé pour l’empêcher de créer un '
      'nouveau compte.';

  /// Its fields, each with what is said under it.
  static const eraseSupportRequest = 'Demande vérifiée du client';
  static const eraseTestAccount = 'Compte de test de MyWeli';
  static const eraseCase = 'Numéro de dossier (obligatoire)';
  static const eraseCaseHint = 'MWC-XXXXXX';
  static const eraseCaseFault =
      'Numéro attendu : MWC- suivi de 6 lettres ou chiffres.';
  static const eraseAddress = 'Adresse e-mail du compte (obligatoire)';
  static const eraseAddressMissing =
      'Saisissez l’adresse du compte, en entier.';
  static const erasePassword = 'Votre mot de passe admin (obligatoire)';
  static const eraseSubmit = 'Effacer définitivement';

  /// Refused by bookings to come, and none is left by the time the server
  /// lists them: the last one's hour passed during the request. Nothing is
  /// left to cancel, so a second try is all there is to say (decision 422).
  static const eraseBlockedBookingJustPassed =
      'Effacement refusé : un rendez-vous était encore à venir à l’instant. '
      'Confirmez de nouveau.';

  /// Refused by bookings to come. [banned]: the client cannot cancel them.
  /// A [total] of 0 has its own sentence: [eraseBlockedBookingJustPassed].
  static String eraseBlockedByBookings(int total, {required bool banned}) =>
      total <= 0
      ? eraseBlockedBookingJustPassed
      : _blockedByBookings(total, banned);

  static String _blockedByBookings(int total, bool banned) => [
    'Effacement refusé : $total rendez-vous à venir.',
    if (banned)
      cannotCancelWhileBanned
    else if (total == 1)
      'Le client peut l’annuler.'
    else
      'Le client peut les annuler.',
    if (total == 1)
      'Le salon peut seulement le refuser s’il ne l’a pas encore confirmé.'
    else
      'Le salon peut seulement refuser ceux qu’il n’a pas encore confirmés.',
  ].join(' ');

  /// Refused by open disputes. A refusal always has one, so [count] 0, a list
  /// nobody can read, reads as one.
  static String eraseBlockedByDisputes(int count) => count <= 1
      ? 'Effacement refusé : un litige est en cours. Résolvez-le d’abord : '
            'l’effacement supprime la preuve d’acompte.'
      : 'Effacement refusé : $count litiges sont en cours. Résolvez-les '
            'd’abord : l’effacement supprime la preuve d’acompte.';

  /// No answer: the account read again is still there; then, not read.
  static const eraseNotSeen =
      'Pas de réponse, et le compte existe encore. L’effacement est peut-être '
      'en cours : attendez une minute, puis confirmez de nouveau. C’est sans '
      'risque.';
  static const eraseUnanswered =
      'Pas de réponse. Le compte est peut-être effacé. Vous pouvez confirmer '
      'de nouveau : c’est sans risque.';

  /// The bars on the list, once the account is gone.
  static const eraseDone = 'Compte effacé';
  static const eraseFoundGone = 'Ce compte n’existe plus : il est effacé.';

  /// The bars once the client's page was left. No name: they say which page
  /// they are about.
  static const leftEraseDone =
      'L’effacement demandé depuis la fiche que vous avez quittée a abouti.';
  static const leftEraseRefused =
      'L’effacement demandé depuis la fiche que vous avez quittée n’a pas '
      'abouti : rouvrez cette fiche.';
  static const leftEraseUnanswered =
      'L’effacement demandé depuis la fiche que vous avez quittée est resté '
      'sans réponse : cherchez le compte pour vérifier.';

  /// The bars at the sign-in that follows an erase whose session ended.
  static const lateEraseDone =
      'Un effacement envoyé juste avant la fin de la session précédente a '
      'abouti.';
  static const lateEraseRefused =
      'Un effacement envoyé juste avant la fin de la session précédente n’a '
      'pas abouti.';
  static const lateEraseUnanswered =
      'Un effacement envoyé juste avant la fin de la session précédente est '
      'resté sans réponse : cherchez le compte pour vérifier.';

  /// « Journal »: why a client was erased, after the action's own words.
  static String erasedOnRequest(String caseRef) =>
      'Demande vérifiée, dossier $caseRef';
  static const erasedTestAccount = 'Compte de test';

  /// « Journal »: the way from a line to its client, and what a screen reader
  /// hears of it, which names the line: every one would have the same name.
  static const openClientPage = 'Ouvrir la fiche du client';
  static String openClientPageOf(String date, String time) =>
      '$openClientPage, ligne du $date à $time';

  /// Inside any dialog, while the page is read again after a write that got no
  /// answer.
  static const checking = 'Pas de réponse : vérification en cours…';

  static bool _isUnnamed(String? name) => name?.trim().isEmpty ?? true;

  /// « Bannir »: the question, what it does, and the reason's rule.
  static String banTitle(String? name) =>
      _isUnnamed(name) ? 'Bannir ce client ?' : 'Bannir ${name!.trim()} ?';
  static const banEffect =
      'Le client est déconnecté de tous ses appareils et ne peut plus se '
      'connecter ni réserver.';
  static const banReason = 'Motif (facultatif)';
  static const banReasonRules =
      'Gardé dans le Journal, sans durée fixée, même si le compte est effacé. '
      'N’y écrivez ni nom, ni adresse, ni numéro.';

  /// What a ban does to the bookings to come; [upcoming] null: a server that
  /// does not say how many.
  static String banBookings(int? upcoming) => switch (upcoming) {
    null =>
      'Ses rendez-vous à venir restent dans l’agenda des salons, et il ne '
          'pourra plus les annuler.',
    0 => noUpcoming,
    1 =>
      'Il a 1 rendez-vous à venir, qui reste dans l’agenda du salon et qu’il '
          'ne pourra plus annuler.',
    _ =>
      'Il a $upcoming rendez-vous à venir : ils restent dans l’agenda des '
          'salons, et il ne pourra plus les annuler.',
  };

  /// « Réactiver »: the question and what it does.
  static String unbanTitle(String? name) => _isUnnamed(name)
      ? 'Réactiver ce client ?'
      : 'Réactiver ${name!.trim()} ?';
  static const unbanEffect =
      'Le client peut de nouveau se connecter et réserver. Il devra se '
      'reconnecter.';

  /// What a reactivation gives back on the bookings to come; null when the
  /// server does not say how many.
  static String? unbanBookings(int? upcoming) => switch (upcoming) {
    null => null,
    0 => noUpcoming,
    1 => 'Il a 1 rendez-vous à venir : il pourra de nouveau l’annuler.',
    _ =>
      'Il a $upcoming rendez-vous à venir : il pourra de nouveau les '
          'annuler.',
  };

  /// The bars on the client's own page, then those after no answer.
  static const banned = 'Client banni';
  static const unbanned = 'Client réactivé';
  static const foundBanned = 'Pas de réponse, mais le client est bien banni.';
  static const foundUnbanned =
      'Pas de réponse, mais le client est bien réactivé.';

  /// Inside the dialog: no answer, and the page read again shows the old
  /// status.
  static const statusNotSeen =
      'Pas de réponse, et le changement n’apparaît pas sur la fiche. Vous '
      'pouvez confirmer de nouveau : c’est sans risque.';

  /// The bars once the client's page was left: another client's may be the one
  /// in front, so each names whom it is about ([nameOr]).
  static String leftBanned(String name) => '$name : client banni.';
  static String leftUnbanned(String name) => '$name : client réactivé.';
  static String leftStatusRefused(String name) =>
      '$name : l’état du compte n’a pas été modifié. Rouvrez sa fiche.';
  static String leftStatusUnanswered(String name) =>
      'Pas de réponse pour $name : c’est peut-être enregistré. Vérifiez sur '
      'sa fiche.';

  /// The bookings card, on a client's page and on a salon's.
  static const bookings = 'Rendez-vous';
  static String upcoming(int total) => 'À venir ($total)';
  static String past(int total) => 'Passés ou annulés ($total)';
  static const noUpcoming = 'Aucun rendez-vous à venir.';
  static const noPast = 'Aucun rendez-vous passé.';
  static String firstOf(int shown, int total) =>
      'Les $shown premiers sur $total.';
  static String lastOf(int shown, int total) =>
      'Les $shown derniers sur $total.';
  static const bookingsOlderServer =
      'Le serveur ne donne pas encore cette liste.';

  /// What a client's page counts as its bookings.
  static const bookingsAbout =
      'Rendez-vous pris avec ce compte. Ceux qu’un salon a saisis lui-même n’y '
      'figurent pas.';

  /// Who a salon's booking is for, when it is not an account that exists.
  static const walkIn = 'Client sans compte';
  static const erased = 'Compte effacé';

  /// The three counts, each a piece of one line.
  static List<String> counts(AdminBookingCounts counts) => [
    'Terminés : ${counts.completed}',
    'Annulés : ${counts.cancelled}',
    'Absences : ${counts.noShow}',
  ];
  static const countsAbout = 'Annulés par le client ou par le salon.';

  /// A booking's dispute. [disputeOpen] is also the bar once one is opened.
  static const disputeOpen = 'Litige ouvert';
  static const disputeResolved = 'Litige résolu';
  static const seeDispute = 'Voir le litige';
  static const openDispute = 'Ouvrir un litige';
  static String openDisputes(int count) => 'Litiges en cours : $count';

  /// The booking named in « Ouvrir un litige »'s dialog: [when] is
  /// [bookingWhen]'s; [who], the salon or the client, is left out when nobody
  /// knows. In pieces, between which a narrow line may break.
  static List<String> disputeBooking(String when, String? who) => [
    'Rendez-vous du',
    who == null ? when : '$when ·',
    ?who,
  ];
  static const disputeReason = 'Motif du litige (obligatoire)';
  static const disputeReasonRequired = 'Saisissez le motif du litige.';
  static const disputeSubmit = 'Ouvrir';

  /// No answer, and the booking read again: the bar, then what the dialog
  /// says.
  static const disputeFoundOpen =
      'Pas de réponse, mais le litige est bien ouvert.';
  static const disputeNotSeen =
      'Pas de réponse, et le litige n’apparaît pas. Vous pouvez confirmer de '
      'nouveau : il ne sera pas ouvert deux fois.';

  /// The bars once the booking's page was left.
  static String leftDisputeOpened(String when) =>
      'Litige ouvert pour le rendez-vous du $when.';
  static String leftDisputeRefused(String when) =>
      'Le litige du rendez-vous du $when n’a pas été ouvert : revenez au '
      'rendez-vous pour réessayer.';
  static String leftDisputeUnanswered(String when) =>
      'Pas de réponse pour le litige du rendez-vous du $when : il est '
      'peut-être ouvert. Vérifiez avant de réessayer.';

  /// What a screen reader hears of « Voir le litige » and of « Ouvrir un
  /// litige », which each name their booking by [bookingWhen].
  static String seeDisputeOf(String when) =>
      'Voir le litige du rendez-vous du $when';
  static String openDisputeOf(String when) =>
      'Ouvrir un litige pour le rendez-vous du $when';

  /// What a screen reader hears of a booking. A part that is missing is not
  /// said.
  static String bookingSentence({
    required String when,
    String? status,
    String? price,
    String? who,
    String? dispute,
  }) => [
    'Rendez-vous du $when',
    ?status,
    ?price,
    ?who,
    ?dispute,
  ].map((part) => '$part.').join(' ');

  /// The page cannot erase: the server predates the checks an erase needs.
  static const eraseOlderServer =
      'Le serveur ne gère pas encore l’effacement depuis cette page.';

  /// A client's name, or [unnamed] when there is none to show.
  static String nameOr(String? name) {
    final shown = name?.trim() ?? '';
    return shown.isEmpty ? unnamed : shown;
  }

  /// What a screen reader hears of a row of the list:
  /// « Awa Koné. Inscrit le 12 nov. 2026. Actif. ». A date the server did not
  /// send, or a status this build does not know, is not said.
  static String rowSentence(AdminClient client) => [
    nameOr(client.name),
    if (client.createdAt case final at?) 'Inscrit le ${day(at)}',
    ?StatusLabels.ofRaw(client.status),
  ].map((part) => '$part.').join(' ');

  /// A booking's date and hour, « 12 nov. 2026 à 09:00 », in its salon's own
  /// time zone; none, or an unknown one, reads in Abidjan's.
  static String bookingWhen(DateTime at, {String? tz}) {
    final local = toSalonTime(at, tz: tz);
    return '${Formatters.formatDateCompact(local)} à '
        '${Formatters.formatTime(local)}';
  }

  /// A sign-up's or a suspension's day, « 12 nov. 2026 », in Abidjan's time.
  static String day(DateTime at) =>
      Formatters.formatDateCompact(toSalonTime(at));
}
