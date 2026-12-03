import '../appointments/appointment_lifecycle_service.dart';
import '../appointments/appointment_repository.dart';
import '../auth/auth_repository.dart';
import '../auth/demo_client_seam.dart';
import '../messaging/salon_notifier.dart';
import '../privacy/user_erasure_service.dart';

/// How long a booking of the review account lives when nobody cancels it
/// (decision 324).
const Duration kDemoBookingLife = Duration(hours: 3);

/// The store-review account of the client app: its sign-in, and the bookings
/// it leaves behind. Design: docs/design/client-review-account.md §5 (T90).
class DemoClientService {
  DemoClientService(
    this._seam,
    this._auth,
    this._erasure,
    this._appointments,
    this._lifecycle,
    this._salons,
  );

  final DemoClientSeam _seam;
  final AuthRepository _auth;
  final UserErasureService _erasure;
  final AppointmentRepository _appointments;
  final AppointmentLifecycleService _lifecycle;
  final SalonNotifier _salons;

  /// `POST /auth/email/otp/verify` for [kDemoClientEmail], and the ONLY way in:
  /// a code the repository made never opens this address.
  ///
  /// The account is put back first, or made: each reviewer starts from the same
  /// profile, whatever the one before typed, and a deleted account is there
  /// again. Then a real code is minted and consumed at once, so everything after
  /// it is the production path (sessions, rotation, a ban).
  Future<OtpVerifyResult> signIn({
    required String email,
    required String otp,
  }) async {
    if (!_seam.allows(email: email, otp: otp)) {
      return (ok: false, error: 'otp_invalid', user: null, tokens: null);
    }
    final photo = await _auth.putAccount(
      id: kDemoClientId,
      email: kDemoClientEmail,
      name: kDemoClientName,
      phone: kDemoClientPhone,
    );
    await _erasure.eraseReplacedAvatar(
      userId: kDemoClientId,
      before: photo,
      after: null,
    );
    final minted = await _auth.requestEmailOtp(kDemoClientEmail);
    if (!minted.ok) {
      return (ok: false, error: minted.error, user: null, tokens: null);
    }
    // No delivery was attempted.
    await _auth.refundEmailOtpResend(kDemoClientEmail);
    return _auth.verifyEmailOtp(kDemoClientEmail, minted.code!);
  }

  /// Cancels what a reviewer left at a real salon: a booking still to come, made
  /// more than [kDemoBookingLife] ago. Between 7:00 and 21:00 only, because the
  /// salon is told, as when any client cancels (Côte d'Ivoire is UTC). Answers
  /// how many.
  ///
  /// **Whether or not the code is set:** a closed account's bookings must still
  /// go.
  Future<int> cancelForgotten(DateTime now) async {
    final at = now.toUtc();
    if (at.hour < 7 || at.hour >= 21) return 0;
    var cancelled = 0;
    for (final status in const ['pending', 'confirmed']) {
      for (final booking in await _appointments.listForUser(
        kDemoClientId,
        status: status,
      )) {
        final date = DateTime.tryParse('${booking['appointmentDate']}');
        final made = DateTime.tryParse('${booking['createdAt']}');
        if (date == null || made == null) continue;
        if (!date.isAfter(at) ||
            !made.isBefore(at.subtract(kDemoBookingLife))) {
          continue;
        }
        final r = await _lifecycle.cancel(
          booking['id'] as String,
          kDemoClientId,
        );
        if (!r.ok) continue;
        cancelled++;
        // Awaited: after a cron's answer the instance may be given no CPU.
        await _salons.notify(r.appointment, SalonEvent.clientCancelled);
      }
    }
    return cancelled;
  }
}
