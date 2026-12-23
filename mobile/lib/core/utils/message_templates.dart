import '../../models/messaging.dart';
import 'formatters.dart';

/// The parameter passed with a refusal when the refused booking had a deposit
/// **and** a stored proof — the server's `kDepositProofParam`.
const String kDepositProofParam = 'depositProof';

/// The one value of [kDepositProofParam] that counts.
const String kDepositProofSent = 'yes';

/// Renders the French body for a [template] from its [params]. These mirror the
/// approved WhatsApp Business templates the backend will register; missing
/// params render as an empty string rather than throwing.
///
/// **Word for word the server's `renderTemplate`**
/// (`backend/lib/src/messaging/messaging_models.dart`). Both are pinned to
/// `docs/design/fixtures/booking-notices.json`, each by its own test suite, so
/// one cannot change without the other.
///
/// **Each text says only what MyWeli knows** (decision 421,
/// docs/design/booking-notices-true-sentences.md): a deposit is between the
/// client and the salon. A confirmation does not say money was received, a
/// proof attached is a proof sent, and a refusal promises no refund.
String renderTemplate(MessageTemplate template, Map<String, String> params) {
  String p(String key) => params[key] ?? '';
  switch (template) {
    case MessageTemplate.bookingConfirmed:
      return 'Votre réservation chez ${p('provider')} le ${p('date')} à '
          '${p('time')} est confirmée. À bientôt !';
    case MessageTemplate.depositReceived:
      return 'Votre justificatif d’acompte de ${p('deposit')} est transmis à '
          '${p('provider')}. Le salon confirmera après vérification.';
    case MessageTemplate.reminder24h:
      return 'Rappel : rendez-vous chez ${p('provider')} demain à ${p('time')}.';
    case MessageTemplate.reminder2h:
      return 'Rappel : votre rendez-vous chez ${p('provider')} est dans 2 h '
          '(${p('time')}).';
    case MessageTemplate.bookingAccepted:
      return '${p('provider')} a accepté votre rendez-vous du ${p('date')} à '
          '${p('time')}.';
    case MessageTemplate.bookingDeclined:
      final declined =
          '${p('provider')} ne peut pas honorer le créneau du ${p('date')}.';
      return params[kDepositProofParam] == kDepositProofSent
          ? '$declined Pour votre acompte, voyez directement avec le '
                'salon\u00a0: MyWeli ne détient aucun acompte.'
          : declined;
    case MessageTemplate.rescheduled:
      return 'Votre rendez-vous chez ${p('provider')} est reporté au '
          '${p('date')} à ${p('time')}.';
    case MessageTemplate.cancelled:
      return 'Votre rendez-vous chez ${p('provider')} du ${p('date')} a été '
          'annulé.';
    case MessageTemplate.refund:
      return 'Remboursement de ${p('amount')} effectué pour votre rendez-vous '
          'chez ${p('provider')}.';
    case MessageTemplate.rebookReminder:
      // A13. `weeks` arrives as a string from the params map, so the plural
      // goes through the same CLDR rule as everywhere else once it is parsed —
      // and an unparseable value falls back to the plural, which is what the
      // template did before.
      final weeks = int.tryParse(p('weeks'));
      return 'Cela fait '
          '${weeks == null ? '${p('weeks')} semaines' : Formatters.count(weeks, 'semaine', 'semaines')} '
          'depuis votre visite chez ${p('provider')}. Réserver à nouveau ?';
  }
}
