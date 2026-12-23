// Outbound-messaging vocabulary, mirroring the app's `models/messaging.dart`
// field-for-field (names match the Dart enums' `.name`). Design:
// docs/design/messaging-notifications.md.

/// Channel a message is sent over. WhatsApp is the default; SMS is the fallback.
enum MessageChannel { whatsApp, sms }

/// Delivery state — `queued` on insert, advanced by the provider + status webhook.
enum DeliveryStatus { queued, sent, delivered, failed }

/// Operational (always allowed) vs marketing (requires explicit opt-in — ARTCI /
/// WhatsApp policy).
enum MessageCategory { transactional, promotional }

/// The FR-NOTIF-001 events. Each maps to an approved WhatsApp Business template.
enum MessageTemplate {
  bookingConfirmed,
  depositReceived,
  reminder24h,
  reminder2h,
  bookingAccepted,
  bookingDeclined,
  rescheduled,
  cancelled,
  refund,
  rebookReminder; // promotional (FR-NOTIF-003)

  /// Only the rebook nudge is promotional; everything else is transactional.
  MessageCategory get category => this == MessageTemplate.rebookReminder
      ? MessageCategory.promotional
      : MessageCategory.transactional;

  static MessageTemplate? tryParse(String name) {
    for (final t in MessageTemplate.values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// Maps a Twilio `MessageStatus` (delivery-status webhook) to a [DeliveryStatus]
/// — null = ignore an unrecognised value.
DeliveryStatus? mapTwilioStatus(String status) => switch (status) {
  'queued' || 'accepted' || 'scheduled' => DeliveryStatus.queued,
  'sending' || 'sent' => DeliveryStatus.sent,
  'delivered' || 'read' => DeliveryStatus.delivered,
  'failed' || 'undelivered' => DeliveryStatus.failed,
  _ => null,
};

/// The parameter a caller passes with a refusal when the refused booking had a
/// deposit **and** a stored proof. Then, and only then, the refusal says where
/// to turn for the deposit.
const String kDepositProofParam = 'depositProof';

/// The one value of [kDepositProofParam] that counts.
const String kDepositProofSent = 'yes';

/// Renders the French body for a [template] from its [params] — mirrors the app's
/// `renderTemplate` (and the approved WhatsApp templates the BSP registers).
/// Missing params render empty rather than throwing.
///
/// **Each text says only what MyWeli knows** (decision 421,
/// docs/design/booking-notices-true-sentences.md). A deposit is between the
/// client and the salon: the server never learns that money arrived, and
/// refunds none. Three of these texts used to say otherwise.
///
/// **Word for word the app's copy.** Both are pinned to
/// `docs/design/fixtures/booking-notices.json`, each by its own test suite.
String renderTemplate(MessageTemplate template, Map<String, String> params) {
  String p(String key) => params[key] ?? '';
  switch (template) {
    case MessageTemplate.bookingConfirmed:
      // Sent when the salon accepts. Accepting checks nothing about a deposit
      // (`ProAppointmentService.accept`), so the amount is not printed: it
      // read as money received, at a salon that asks for none included.
      return 'Votre réservation chez ${p('provider')} le ${p('date')} à '
          '${p('time')} est confirmée. À bientôt !';
    case MessageTemplate.depositReceived:
      // Sent when the client attaches a proof, which only a `pending` booking
      // takes. A screenshot was stored and the salon told: nothing was
      // received by MyWeli, and nobody has checked yet. The second sentence
      // is the booking page's own, in that state (`depositState`).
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
      // No promise: MyWeli holds no deposit and gives none back (CGU §4). The
      // second sentence is the booking page's « Voyez directement avec le
      // salon… », and is said only when there is a deposit to speak of.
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
      // No route sends this one, and none may: MyWeli refunds nothing
      // (`test/booking_notices_test.dart` keeps it unsent).
      return 'Remboursement de ${p('amount')} effectué pour votre rendez-vous '
          'chez ${p('provider')}.';
    case MessageTemplate.rebookReminder:
      return 'Cela fait ${p('weeks')} semaines depuis votre visite chez '
          '${p('provider')}. Réserver à nouveau ?';
  }
}
