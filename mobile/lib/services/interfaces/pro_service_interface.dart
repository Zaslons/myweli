import 'package:equatable/equatable.dart';

import '../../core/utils/salon_id.dart';
import '../../models/api_response.dart';
import '../../models/appointment.dart';
import '../../models/availability.dart';
import '../../models/before_after_pair.dart';
import '../../models/journal_day.dart';
import '../../models/payment.dart';
import '../../models/pro_membership.dart';
import '../../models/provider.dart';
import '../../models/revenue_analytics.dart';
import '../../models/review_summary.dart';
import '../../models/salon_membership_info.dart';
import '../../models/salon_validation.dart';
import '../../models/service.dart';

// Dashboard stats model. The revenue fields are NULLABLE: the server
// field-gates them away for callers without `finances.view` (module `access`
// R1/R4) — absence is a valid state, not an error.
class DashboardStats {
  final int todayAppointments;
  final int pendingRequests;
  final double? todayRevenue;
  final double? weekRevenue;
  final double? monthRevenue;
  final int totalAppointments;

  const DashboardStats({
    required this.todayAppointments,
    required this.pendingRequests,
    required this.totalAppointments,
    this.todayRevenue,
    this.weekRevenue,
    this.monthRevenue,
  });

  bool get hasRevenue => todayRevenue != null;

  factory DashboardStats.fromJson(Map<String, dynamic> json) => DashboardStats(
    todayAppointments: (json['todayAppointments'] as num).toInt(),
    pendingRequests: (json['pendingRequests'] as num).toInt(),
    todayRevenue: (json['todayRevenue'] as num?)?.toDouble(),
    weekRevenue: (json['weekRevenue'] as num?)?.toDouble(),
    monthRevenue: (json['monthRevenue'] as num?)?.toDouble(),
    totalAppointments: (json['totalAppointments'] as num).toInt(),
  );
}

/// GET /me/provider (team access R4b): the acting salon + the caller's
/// membership — how the app learns WHO it is inside the salon.
class MyProviderInfo {
  const MyProviderInfo({
    required this.salon,
    required this.membership,
    this.validation,
    this.validationSent = false,
  }) : assert(
         validation == null || validationSent,
         'a validation is always a sent key',
       );

  final Provider salon;
  final ProMembership membership;

  /// The fourth top-level key (B0.18 — docs/design/salon-go-live-approval.md
  /// §3.5): where the salon stands with MyWeli's validation, null while it
  /// never asked. The full view (`offerLive`, the refusal's note) only for a
  /// `salon.publish` holder.
  final SalonValidation? validation;

  /// The server sent the `validation` key. False on a server from before
  /// B0.18 (a rollback): the app keeps today's screens (decision 136 item 10;
  /// [readSalonValidationKey]).
  final bool validationSent;

  /// The same read with [salon] or [membership] replaced — the validation
  /// kept as it came.
  MyProviderInfo copyWith({Provider? salon, ProMembership? membership}) =>
      MyProviderInfo(
        salon: salon ?? this.salon,
        membership: membership ?? this.membership,
        validation: validation,
        validationSent: validationSent,
      );
}

/// What `POST /providers/{id}/publish` answered when it succeeded (B0.18 —
/// docs/design/salon-go-live-approval.md §3.1, openapi publish):
///
/// - **200, live** ([PublishOutcome.live]): the salon is online — it already
///   was, or a validated salon came back (the republish). The only answer
///   that may say « 🎉 Votre profil est en ligne ! ».
/// - **202, a request** ([PublishOutcome.requested]): recorded, or already
///   waiting, or the admin's validation finishing. The salon stays `draft`
///   until MyWeli decides. Its body's `validation` is `pending` (or
///   `approved` not yet live), `refused` when MyWeli refused at that very
///   moment, or `null` when the request vanished (the owner's account
///   erased).
/// - **202 with a body this build cannot read**
///   ([PublishOutcome.requestedUnread]): the request IS recorded; the screen
///   re-reads the state.
class PublishOutcome extends Equatable {
  const PublishOutcome.live()
    : isLive = true,
      validationRead = false,
      validation = null;

  const PublishOutcome.requested(this.validation)
    : isLive = false,
      validationRead = true;

  const PublishOutcome.requestedUnread()
    : isLive = false,
      validationRead = false,
      validation = null;

  /// A 200: the salon is online.
  final bool isLive;

  /// A 202 whose body was read ([validation] is then the server's word,
  /// `null` included).
  final bool validationRead;

  /// The 202's `validation` — null on a 200, on an unreadable body, and when
  /// the request vanished.
  final SalonValidation? validation;

  /// Whether to say « Demande envoyée. Nous vous préviendrons de la
  /// décision. » (decision 136 item 7, as the website —
  /// `AujourdhuiClient.onPublished`): for a request now waiting (pending, or
  /// the validation finishing) and for a body that could not be read (the
  /// request is recorded) — never for a refusal MyWeli decided at that very
  /// moment, nor for a request that vanished (`null`). Those just show the
  /// state.
  bool get saysRequestSent {
    if (isLive) return false;
    if (!validationRead) return true;
    final v = validation;
    return v != null && v.state != SalonValidationState.refused;
  }

  @override
  List<Object?> get props => [isLive, validationRead, validation];
}

// Earnings data model
class EarningsData {
  final double totalEarnings;

  /// The salon's ISO-4217 currency (multi-pays MP1 stamp; XOF/XAF display
  /// as « FCFA »). Null on pre-MP1 payloads → the caller falls back to the
  /// active salon's currency.
  final String? currency;
  final List<EarningsTransaction> transactions;

  const EarningsData({
    required this.totalEarnings,
    required this.transactions,
    this.currency,
  });

  /// Strict, as #630's rule asks: the server always sends `totalEarnings`
  /// and the `transactions` list, so a body without them throws — read as
  /// `unreadable` by the service — rather than standing for a salon that
  /// earned nothing (docs/design/pro-app-batch7.md §2.8, B7.8).
  factory EarningsData.fromJson(Map<String, dynamic> json) => EarningsData(
    totalEarnings: (json['totalEarnings'] as num).toDouble(),
    currency: json['currency'] as String?,
    transactions: (json['transactions'] as List)
        .map((e) => EarningsTransaction.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class EarningsTransaction {
  final String id;
  final String appointmentId;
  final double amount;
  final DateTime date;
  final String status; // 'pending', 'completed', 'cancelled'

  /// The booking's stamped currency, as the server sends it on each row
  /// (`provider_earnings_service.dart`; appointment-currency-stamp.md §5.3).
  /// Null on an older payload: the caller falls back to [EarningsData]'s.
  final String? currency;

  const EarningsTransaction({
    required this.id,
    required this.appointmentId,
    required this.amount,
    required this.date,
    required this.status,
    this.currency,
  });

  factory EarningsTransaction.fromJson(Map<String, dynamic> json) =>
      EarningsTransaction(
        id: json['id'] as String,
        appointmentId: json['appointmentId'] as String,
        amount: (json['amount'] as num).toDouble(),
        date: DateTime.parse(json['date'] as String),
        status: json['status'] as String,
        currency: json['currency'] as String?,
      );
}

abstract class ProServiceInterface {
  /// The acting identity (team access R4b): the salon + the caller's
  /// membership from GET /me/provider. A revoked member surfaces the
  /// machine code `not_a_member`. R6: [salonId] selects among the caller's
  /// ACTIVE memberships — an invalid selection surfaces `forbidden` (a
  /// per-salon denial, NEVER the sign-out signal).
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId});

  /// The salon's OWN « Avis », resolved by account (`GET /me/provider/reviews`).
  ///
  /// **Not `reviewService.getProviderReviews`**, which is the CONSUMER service
  /// and sends no token at all — the pro app was reading its own reviews
  /// through the anonymous public route, taking the salon id from the client.
  /// That is PR1b's defect one file over, and it survived PR1b's source pin
  /// because it crossed a *service* boundary rather than a directory one. The
  /// public route stops serving a salon that is `draft` or `suspended`
  /// (Decision C), and a draft salon can hold reviews — T53 erasure and T54
  /// billing unpublish both write `status → draft` over a salon with history.
  /// A page of the salon's reviews WITH the whole salon's card
  /// (docs/design/salon-reviews-summary.md).
  Future<ApiResponse<MyReviews>> getMyReviews({int page, int pageSize});

  /// The salon reports a review of its own salon (B6.6 — App Store 1.2,
  /// docs/design/backend-integrity-batch6.md §2.6): the same moderation
  /// queue as a client's report, marked « Signalé par le salon ». The salon
  /// is the session's (R6 selection honoured); the server refuses a member
  /// without `profile.manage` and a review of another salon.
  Future<ApiResponse<void>> reportSalonReview(
    String reviewId, {
    String? reason,
  });

  /// « Mes salons » (module `access` R6 — GET /me/salons): every salon the
  /// account belongs to (owned first) + the server-computed add gate.
  Future<ApiResponse<MySalonsResult>> getMySalons();

  // Dashboard
  Future<ApiResponse<DashboardStats>> getDashboardStats(SalonId providerId);

  // Appointments
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  });

  /// One booking of the salon that is open, with the number its client gave
  /// ([Appointment.clientContact]) — the only read that carries it, and each
  /// one is recorded on the server (docs/design/client-phone-for-salon.md
  /// §3.1). Codes: `not_found`, and `forbidden` for another salon's booking or,
  /// for a Collaborateur, a colleague's.
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId);
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId);
  Future<ApiResponse<bool>> rejectAppointment(
    String appointmentId,
    String? reason,
  );
  Future<ApiResponse<bool>> markAppointmentComplete(String appointmentId);
  Future<ApiResponse<bool>> markNoShow(String appointmentId);

  /// « Client arrivé » — confirmed → arrived (module journal J1b). Same-day,
  /// confirmed-only, idempotent (guarded server-side).
  Future<ApiResponse<bool>> markArrived(String appointmentId);

  /// Delete the signed-in provider ACCOUNT (audit 11.5 — AUTH-004 for pros).
  /// Self-scoped server-side; future pending/confirmed bookings → the
  /// `future_bookings` error code (settle the agenda first); the shared App
  /// Review demo account → `demo_account_locked` (nothing is deleted, the
  /// session stays valid — docs/design/demo-account-deletion-lock.md). On
  /// success the salon is unpublished and every session dies.
  Future<ApiResponse<void>> deleteProviderAccount();

  /// Ask MyWeli to put the salon online (B0.18 —
  /// docs/design/salon-go-live-approval.md §3.1): a REQUEST, not a
  /// publication. The server re-checks the go-live gate, then answers by the
  /// validation's state — see [PublishOutcome] for the 200 (live) and the
  /// 202 (a request). No trial starts here: without an earlier offer choice
  /// on the website, the salon's one trial starts when MyWeli validates it.
  ///
  /// Refusals, by code: `incomplete` (the gate's other steps),
  /// `offer_required` (the gate's `offer`: an expired offer row, or a
  /// validated salon that went live once and has no live offer to come back
  /// on), `validation_refused_final` (MyWeli refused it for a final reason —
  /// asking again changes nothing), `demo_account_locked`,
  /// `provider_suspended`, `forbidden`.
  Future<ApiResponse<PublishOutcome>> publishSalon(SalonId providerId);

  /// Update the salon's editable public profile (pro-salon-lifecycle L2 —
  /// the app twin of web 7.3e-i): name/description/address/city/commune/
  /// phone/whatsapp/category + the PAIRED map pin (latitude+longitude).
  /// Returns the updated listing.
  Future<ApiResponse<Provider>> updateSalonProfile(
    SalonId providerId,
    Map<String, dynamic> changes,
  );

  /// The salon's whole day as one payload (module journal J1) — hours,
  /// artists, and every booking (all statuses) for [date].
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  );
  Future<ApiResponse<bool>> rescheduleAppointment(
    String appointmentId,
    DateTime newDateTime,
  );

  /// Create a walk-in / phone booking entered by the pro (no app account).
  /// Confirmed immediately, no online deposit. [sendSmsInvite] requests a
  /// confirmation SMS with an app link (handled by the notifications backend).
  Future<ApiResponse<Appointment>> createManualBooking({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? clientName,
    String? clientPhone,
    String? notes,
    String? artistId,
    bool sendSmsInvite = false,

    /// One per submission (docs/design/write-idempotency.md §4).
    String? idempotencyKey,
  });

  // Services
  Future<ApiResponse<List<Service>>> getProviderServices(SalonId providerId);
  Future<ApiResponse<Service>> createService(
    SalonId providerId,
    Map<String, dynamic> serviceData, {

    /// One per submission (docs/design/write-idempotency.md §4).
    String? idempotencyKey,
  });
  Future<ApiResponse<Service>> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  );
  Future<ApiResponse<bool>> deleteService(String serviceId);

  /// Enable/disable a service (`active`). A disabled service is hidden from
  /// booking and rejected server-side.
  Future<ApiResponse<bool>> setServiceActive(String serviceId, bool active);

  // Gallery photos
  Future<ApiResponse<List<String>>> getGalleryPhotos(SalonId providerId);
  Future<ApiResponse<List<String>>> updateGalleryPhotos(
    SalonId providerId,
    List<String> imageUrls,
  );

  // Before/after showcase (FR-DISC-006)
  Future<ApiResponse<List<BeforeAfterPair>>> getBeforeAfters(
    SalonId providerId,
  );
  Future<ApiResponse<List<BeforeAfterPair>>> updateBeforeAfters(
    SalonId providerId,
    List<BeforeAfterPair> pairs,
  );

  // Availability
  Future<ApiResponse<Availability>> getProviderAvailability(SalonId providerId);
  Future<ApiResponse<Availability>> updateAvailability(
    SalonId providerId,
    Availability availability,
  );

  // Earnings
  Future<ApiResponse<EarningsData>> getEarnings(
    SalonId providerId, {
    DateTime? startDate,
    DateTime? endDate,
  });

  // Revenue analytics (docs/design/pro-revenue-analytics.md §7.1, §7.2) —
  // owner-only (`finances.view`, checked by the server); a refusal is
  // `forbidden`. The server owns every figure; these only fetch.
  Future<ApiResponse<RevenueAnalytics>> getRevenueAnalytics(
    SalonId providerId,
    RevenueQuery query,
  );

  /// One page of the bookings behind a figure. Pass the figures' own
  /// [asOf], so « À clôturer » lists exactly the bookings the banner counted.
  Future<ApiResponse<RevenueLedgerPage>> getRevenueLedger(
    SalonId providerId,
    RevenueQuery query, {
    RevenueLedgerStatus status = RevenueLedgerStatus.completed,
    int page = 1,
    int pageSize = 20,
    DateTime? asOf,
  });

  // Deposit policy
  Future<ApiResponse<DepositPolicy>> getDepositPolicy(SalonId providerId);
  Future<ApiResponse<DepositPolicy>> updateDepositPolicy(
    SalonId providerId, {
    required bool depositRequired,
    required double depositPercentage,
    required int cancellationWindowHours,
    String? mobileMoneyOperator,
    String? mobileMoneyNumber,
  });

  /// A short-lived signed URL to view a booking's deposit screenshot (the salon
  /// is authorized to see proof for its own bookings).
  Future<ApiResponse<String>> depositScreenshotUrl(String appointmentId);
}
