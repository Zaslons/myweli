import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/screens/admin/widgets/client_erase.dart';
import 'package:myweli/screens/admin/widgets/client_status_dialog.dart';
import 'package:myweli/screens/admin/widgets/dispute_dialog.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';

/// Every bar that ends a ban, a reactivation, an erase or a dispute, with its
/// sentence and its kind, which sets its colour, its icon and its time on
/// screen: docs/design/admin-clients-page-erase.md §2.16 « The kind of each
/// bar », line by line. The other bars of that list are the pages' own:
/// « Liste mise à jour » is `admin_users_screen_test.dart`'s, and the copies
/// are `admin_owner_contact_test.dart`'s.
void main() {
  const name = 'Awa Koné';
  const when = '12 janv. 2027 à 09:00';
  const ban = ClientStatusMove.ban;
  const unban = ClientStatusMove.unban;

  (String, SnackKind)? status(
    ClientStatusOutcome outcome,
    ClientStatusMove move, {
    bool left = false,
  }) => clientStatusBar(outcome, move: move, name: name, left: left);
  (String, SnackKind)? dispute(
    DisputeOpenOutcome outcome, {
    bool left = false,
  }) => disputeBar(outcome, when: when, left: left);

  const refusedStatus = StatusRefused('forbidden', 'Action non autorisée.');
  const refusedDispute = DisputeRefused('Introuvable.');
  const refusedErase = EraseRefused(
    EraseField.password,
    'wrong_password',
    'Mot de passe incorrect.',
  );

  final bars = <String, List<((String, SnackKind)?, SnackKind, String)>>{
    'S37': [
      (
        status(const StatusClientGone(), ban),
        SnackKind.error,
        'Ce client n’existe plus.',
      ),
    ],
    'S49': [
      (dispute(const DisputeOpened('d1')), SnackKind.success, 'Litige ouvert'),
    ],
    'S58': [
      (status(const StatusChanged(), ban), SnackKind.success, 'Client banni'),
      (
        status(const StatusChanged(), unban),
        SnackKind.success,
        'Client réactivé',
      ),
    ],
    'S59': [
      (
        status(const StatusFoundChanged(), ban),
        SnackKind.info,
        'Pas de réponse, mais le client est bien banni.',
      ),
      (
        status(const StatusFoundChanged(), unban),
        SnackKind.info,
        'Pas de réponse, mais le client est bien réactivé.',
      ),
    ],
    'S81': [
      (
        clientEraseBar(const EraseDone(), left: false),
        SnackKind.success,
        'Compte effacé',
      ),
    ],
    'S82': [
      (
        clientEraseBar(const EraseFoundGone(), left: false),
        SnackKind.info,
        'Ce compte n’existe plus : il est effacé.',
      ),
    ],
    'S83': [
      (
        lateEraseBar(AdminActionResult.done),
        SnackKind.info,
        'Un effacement envoyé juste avant la fin de la session précédente a '
            'abouti.',
      ),
      (
        lateEraseBar(AdminActionResult.refused),
        SnackKind.error,
        'Un effacement envoyé juste avant la fin de la session précédente n’a '
            'pas abouti.',
      ),
      (
        lateEraseBar(AdminActionResult.unanswered),
        SnackKind.error,
        'Un effacement envoyé juste avant la fin de la session précédente est '
            'resté sans réponse : cherchez le compte pour vérifier.',
      ),
    ],
    'S95': [
      (
        status(const StatusChanged(), ban, left: true),
        SnackKind.success,
        'Awa Koné : client banni.',
      ),
      (
        status(const StatusChanged(), unban, left: true),
        SnackKind.success,
        'Awa Koné : client réactivé.',
      ),
      for (final move in ClientStatusMove.values) ...[
        (
          status(refusedStatus, move, left: true),
          SnackKind.error,
          'Awa Koné : l’état du compte n’a pas été modifié. Rouvrez sa fiche.',
        ),
        (
          status(const StatusUnanswered(), move, left: true),
          SnackKind.error,
          'Pas de réponse pour Awa Koné : c’est peut-être enregistré. '
              'Vérifiez sur sa fiche.',
        ),
      ],
    ],
    'S96': [
      (
        clientEraseBar(const EraseDone(), left: true),
        SnackKind.success,
        'L’effacement demandé depuis la fiche que vous avez quittée a abouti.',
      ),
      (
        clientEraseBar(refusedErase, left: true),
        SnackKind.error,
        'L’effacement demandé depuis la fiche que vous avez quittée n’a pas '
            'abouti : rouvrez cette fiche.',
      ),
      (
        clientEraseBar(const EraseUnanswered(), left: true),
        SnackKind.error,
        'L’effacement demandé depuis la fiche que vous avez quittée est resté '
            'sans réponse : cherchez le compte pour vérifier.',
      ),
    ],
    'S98': [
      (
        dispute(const DisputeFoundOpen('d1')),
        SnackKind.info,
        'Pas de réponse, mais le litige est bien ouvert.',
      ),
    ],
    'S107': [
      (
        dispute(const DisputeOpened('d1'), left: true),
        SnackKind.success,
        'Litige ouvert pour le rendez-vous du $when.',
      ),
      (
        dispute(refusedDispute, left: true),
        SnackKind.error,
        'Le litige du rendez-vous du $when n’a pas été ouvert : revenez au '
            'rendez-vous pour réessayer.',
      ),
      (
        dispute(const DisputeUnanswered(), left: true),
        SnackKind.error,
        'Pas de réponse pour le litige du rendez-vous du $when : il est '
            'peut-être ouvert. Vérifiez avant de réessayer.',
      ),
    ],
  };

  for (final MapEntry(key: id, value: rows) in bars.entries) {
    test('$id: its words and its kind', () {
      for (final (bar, kind, words) in rows) {
        expect(bar, (words, kind));
      }
    });
  }

  test('said inside their dialog, never by a bar: S59’s third sentence, S60, '
      'S98’s second, and every refusal', () {
    for (final move in ClientStatusMove.values) {
      expect(status(const StatusNotSeen(), move), isNull);
      expect(status(const StatusUnanswered(), move), isNull);
      expect(status(refusedStatus, move), isNull);
    }
    expect(dispute(const DisputeNotSeen()), isNull);
    expect(dispute(const DisputeUnanswered()), isNull);
    expect(dispute(refusedDispute), isNull);
    expect(dispute(const DisputeAlreadyOpen('d1')), isNull);
    for (final outcome in const [
      refusedErase,
      EraseNotSeen(),
      EraseUnanswered(),
      EraseBlockedByBookings([], 0),
      EraseBlockedByDisputes([]),
    ]) {
      expect(clientEraseBar(outcome, left: false), isNull);
    }
  });
}
