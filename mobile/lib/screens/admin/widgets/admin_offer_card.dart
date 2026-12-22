import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/offer_labels.dart';
import '../../../models/admin_salon_offer.dart';
import '../../../models/admin_salon_validation.dart';
import '../../../models/salon_subscription.dart' show SalonOfferStatus;
import '../../../models/salon_validation.dart';
import '../../../providers/admin/admin_payment_outcome.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/inline_feedback.dart';
import 'admin_detail_widgets.dart';
import 'admin_read_card.dart';

const kOfferCardTitle = 'Offre';
const kOfferNotLoaded = 'Offre non chargée.';

/// The paid-until date shown may no longer be the server's.
const kOfferDateInDoubt =
    'Date à vérifier : un paiement a peut-être été enregistré.';

/// The date was read again, and is the one the lost payment carried.
const kOfferDateReadSame =
    'La date n’a pas changé : le dernier paiement, resté sans réponse, '
    'n’apparaît pas.';

const kOfferReviewAccount =
    'Salon du compte de revue des stores : sa date de paiement est réécrite '
    'chaque semaine.';

/// A paid offer on a salon that is not online (§2.9).
const kOfferPaidSuspended =
    'Le salon est suspendu : un paiement ne le remet pas en ligne. Commencez '
    'par lever la suspension.';
const kOfferPaidNotValidated =
    'Le salon n’est pas encore validé : un paiement ne le met pas en ligne. '
    'Ouvrez la demande.';
const kOfferPaidFinishing =
    'La validation n’est pas terminée : un paiement ne met pas le salon en '
    'ligne. Ouvrez la demande.';
const kOfferPaidOffline =
    'Le salon est encore hors ligne, bien que son offre soit payée.';
const kOfferPaidOfflineWayOut =
    'Son propriétaire peut le remettre en ligne depuis MyWeli Pro, si son '
    'profil est complet.';

/// Which line stands under a paid offer while the salon is not online, or
/// null: the offer is not paid, or the salon is online (§2.9).
///
/// A salon validated and taken live once has a line that names no cause: the
/// page does not know it. Its way out is the owner's, so it is said only when
/// there is an owner, and when the request's state is one this build knows.
String? offerPaidOfflineLine({
  required AdminSalonOffer? offer,
  required String salonStatus,
  required SalonValidation? validation,
  required bool hasOwner,
}) {
  if (offer == null ||
      !offer.isReadable ||
      offer.status != SalonOfferStatus.paid ||
      salonStatus == 'active') {
    return null;
  }
  if (salonStatus == 'suspended') return kOfferPaidSuspended;
  if (salonStatus != 'draft') return kOfferPaidOffline;
  return switch (validation?.state) {
    null ||
    SalonValidationState.pending ||
    SalonValidationState.refused => kOfferPaidNotValidated,
    SalonValidationState.approved when !validation!.wentLive =>
      kOfferPaidFinishing,
    SalonValidationState.approved when hasOwner =>
      '$kOfferPaidOffline $kOfferPaidOfflineWayOut',
    SalonValidationState.approved ||
    SalonValidationState.unknown => kOfferPaidOffline,
  };
}

/// « Offre », on a salon's page
/// (docs/design/admin-salon-page-offer-payment.md §2.3; SYSTEM.md §11.2): the
/// offer in one sentence ([OfferLabels.sentence]), its three dates, and at
/// most one line under them — the date in doubt, else the review account's,
/// else why a paid salon is not online.
///
/// The doubt's line keeps its « Réessayer » in place while it reads: that
/// read is quiet, and the button's loader ([busy]) is the only sign of it.
class AdminOfferCard extends StatelessWidget {
  const AdminOfferCard({
    super.key,
    required this.read,
    required this.salonStatus,
    this.statusOutdated = false,
    this.offer,
    this.timezone,
    this.validation,
    this.owner,
    this.doubt,
    this.busy = false,
    this.onRetry,
    this.focusNode,
  });

  final AdminSalonViewRead read;

  /// The salon's own status (`active`, `draft`, `suspended`), from the page's
  /// first read.
  final String salonStatus;

  /// [salonStatus] is from before a payment that put the salon back online:
  /// the line about a paid salon that is offline waits for the next read.
  final bool statusOutdated;

  /// Null once [read] is `loaded`: the salon has no offer.
  final AdminSalonOffer? offer;

  /// The salon's, for the dates.
  final String? timezone;
  final SalonValidation? validation;
  final ValidationOwner? owner;

  final OfferDoubt? doubt;

  /// The read [onRetry] starts is out.
  final bool busy;
  final VoidCallback? onRetry;

  /// Where the page sends the focus when « Marquer payé » cannot take it.
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => AdminReadCard(
    title: kOfferCardTitle,
    read: read,
    skeleton: const [0.8, 0.55],
    failed: kOfferNotLoaded,
    onRetry: onRetry,
    focusNode: focusNode,
    content: _content,
  );

  List<Widget> _content(KeepCardFocus keepFocus) {
    final offer = this.offer;
    return [
      Text(
        OfferLabels.sentence(offer, tz: timezone),
        style: AdminProfileCard.valueStyle,
      ),
      if (offer != null && offer.isReadable)
        for (final (label, value) in OfferLabels.rows(offer, tz: timezone)) ...[
          const SizedBox(height: AppTheme.spacingSM),
          AdminCardRow(
            label: label,
            child: Text(value, style: AdminProfileCard.valueStyle),
          ),
        ],
      ?_line(offer, keepFocus),
    ];
  }

  Widget? _line(AdminSalonOffer? offer, KeepCardFocus keepFocus) {
    if (doubt case final doubt?) {
      return _DoubtLine(
        message: doubt.readSame ? kOfferDateReadSame : kOfferDateInDoubt,
        busy: busy,
        onRetry: switch (onRetry) {
          final retry? => keepFocus(retry),
          null => null,
        },
      );
    }
    final text = offer != null && (owner?.reviewAccount ?? false)
        ? kOfferReviewAccount
        : statusOutdated
        ? null
        : offerPaidOfflineLine(
            offer: offer,
            salonStatus: salonStatus,
            validation: validation,
            hasOwner: owner != null,
          );
    return text == null
        ? null
        : AdminBarNote(icon: Icons.info_outline, text: text);
  }
}

/// The doubt, heard when it appears and when its wording changes, over the
/// button that reads the date again.
class _DoubtLine extends StatelessWidget {
  const _DoubtLine({
    required this.message,
    required this.busy,
    required this.onRetry,
  });

  final String message;
  final bool busy;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InlineFeedback(message, kind: SnackKind.info),
      if (onRetry != null)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AppButton(
            text: kReadCardRetry,
            type: AppButtonType.text,
            isFullWidth: false,
            isLoading: busy,
            onPressed: onRetry,
          ),
        ),
    ],
  );
}
