import '../../../core/utils/client_labels.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/admin_client.dart';

/// Audit action codes → French labels (admin audit log). The map also drives the
/// action-filter dropdown. Design: docs/design/admin-console-ui.md §3.
///
/// **Every code the backend appends to the ADMIN log has a label here** —
/// `auditActionLabel` falls back to the raw code, which is how
/// `subscription.paid`, `user.erase`, `demo.snapshot` and
/// `admin.password_changed` reached the screen in English until B0.18
/// (salon-go-live-approval.md §4.4). Pinned by
/// test/unit/validation_labels_test.dart against the backend's writers.
const Map<String, String> kAuditActions = {
  'kyc.approve': 'KYC approuvé',
  'kyc.reject': 'KYC rejeté',
  'review.hide': 'Avis masqué',
  'review.restore': 'Avis restauré',
  'review.dismiss_reports': 'Signalements ignorés',
  'provider.suspend': 'Salon suspendu',
  // B0.18: a lift no longer always puts the salon back online (§3.4).
  'provider.restore': 'Suspension levée',
  'provider.feature': 'Mise en avant',
  'subscription.paid': 'Abonnement marqué payé',
  // B0.18 — salon-go-live-approval.md §4.4. « Validé », never « vérifié »:
  // that word is KYC's.
  'salon.approve': 'Salon validé',
  'salon.refuse': 'Mise en ligne refusée',
  'user.ban': 'Client banni',
  'user.unban': 'Client réactivé',
  'user.erase': 'Compte client effacé',
  // B0.25's server half — admin-pro-account-erase.md §4.1.
  'provider_account.erase': 'Compte Pro effacé',
  // B0.24 — deleted-owner-salon-purge.md §6.7: the system purges a deleted
  // owner's salon 90 days after its clock starts (decision 153).
  'salon.purge': 'Salon purgé',
  'dispute.open': 'Litige ouvert',
  'dispute.resolve': 'Litige résolu',
  'client_floor.set': 'Version minimale modifiée',
  'demo.snapshot': 'Instantané de la démo',
  'admin.password_changed': 'Mot de passe admin modifié',
  // F3 — backend-session-end.md §3.2: an admin's sign-out ends their session.
  'admin.logout': 'Déconnexion admin',
};

/// What a line of « Journal » says was done: the action's label, then
///
/// - for a payment, the months it recorded (docs/design/
///   admin-salon-page-offer-payment.md §2.12, §3.5);
/// - for a client's erase, why (docs/design/admin-clients-page-erase.md
///   §2.13): the case of the client's request, or a test account.
///
/// A line whose months, reason or case cannot be read says the label alone: an
/// erase older than its two reasons holds free text, or nothing.
String auditEntryLabel(Map<String, dynamic> entry) {
  final label = auditActionLabel(entry['action'] as String?);
  final metadata = switch (entry['metadata']) {
    final Map<dynamic, dynamic> map => map,
    _ => const <dynamic, dynamic>{},
  };
  final detail = switch (entry['action']) {
    'subscription.paid' => switch (metadata['months']) {
      final int months => Formatters.count(months, 'mois', 'mois'),
      _ => null,
    },
    kAuditClientErased => switch ((_eraseReason(entry), metadata['caseRef'])) {
      (EraseReason.supportRequest, final String caseRef)
          when caseRef.isNotEmpty =>
        ClientLabels.erasedOnRequest(caseRef),
      (EraseReason.testAccount, _) => ClientLabels.erasedTestAccount,
      _ => null,
    },
    _ => null,
  };
  return detail == null ? label : '$label · $detail';
}

/// The « Motif » of a line, whole; « — » without one, and for a client's erase
/// whose reason is a code: [auditEntryLabel] says it in words.
String auditEntryReason(Map<String, dynamic> entry) =>
    _eraseReason(entry) == null ? '${entry['reason'] ?? '—'}' : '—';

/// The client a line is about, whose page it can open; null for a line about
/// anything else, and for an erase, whose client has no page.
ClientId? auditEntryClient(Map<String, dynamic> entry) =>
    switch ((entry['targetType'], entry['targetId'])) {
      ('user', final String id)
          when id.isNotEmpty && entry['action'] != kAuditClientErased =>
        ClientId(id),
      _ => null,
    };

/// A client's erase, whose reason is one of [EraseReason]'s codes.
const kAuditClientErased = 'user.erase';

EraseReason? _eraseReason(Map<String, dynamic> entry) =>
    entry['action'] == kAuditClientErased
    ? EraseReason.values.where((r) => r.code == entry['reason']).firstOrNull
    : null;

/// French label for an audit action code (falls back to the raw code).
String auditActionLabel(String? code) => kAuditActions[code] ?? (code ?? '—');
