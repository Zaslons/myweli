import '../appointments/appointment_lifecycle_service.dart';
import '../appointments/appointment_repository.dart';
import '../auth/auth_repository.dart';
import '../auth/demo_client_seam.dart';
import '../messaging/salon_notifier.dart';
import '../privacy/user_erasure_service.dart';

/// How long a booking of the review account lives when nobody cancels it
/// (decision 324).
const Duration kDemoBookingLife = Duration(hours: 3);

/// How many one tick of the reminders task cancels at most.
const int kDemoCancelsPerTick = 20;

/// The store-review account of the client app: its sign-in, and the bookings
/// it leaves behind. Design: docs/design/client-review-account.md §5 (T90).
class DemoClientService {
  DemoClientService(
    this._seam,
    this._auth,
    this._erasure,
    this._appointments,
    this._lifecycle,
    this._salons, {
    void Function(String) log = print,
  }) : _log = log;

  final DemoClientSeam _seam;
  final AuthRepository _auth;
  final UserErasureService _erasure;
  final AppointmentRepository _appointments;
  final AppointmentLifecycleService _lifecycle;
  final SalonNotifier _salons;
  final void Function(String) _log;

  /// `POST /auth/email/otp/verify` for [kDemoClientEmail], and the ONLY way in: no
  /// code is ever made for this address.
  ///
  /// The account is put back, or made: each reviewer starts from the same
  /// profile, whatever the one before typed, and a deleted account is there
  /// again. Its session is an ordinary one (rotation, sign-out, a ban).
  Future<OtpVerifyResult> signIn({
    required String email,
    required String otp,
  }) async {
    if (!_seam.allows(email: email, otp: otp)) {
      return (ok: false, error: 'otp_invalid', user: null, tokens: null);
    }
    final r = await _auth.loginReserved(
      id: kDemoClientId,
      email: kDemoClientEmail,
      name: kDemoClientName,
      phone: kDemoClientPhone,
    );
    await _erasure.eraseReplacedAvatar(
      userId: kDemoClientId,
      before: r.replacedPhoto,
      after: null,
    );
    return r.login;
  }

  /// Cancels what a reviewer left at a real salon: a booking still to come, made
  /// more than [kDemoBookingLife] ago. Between 7:00 and 21:00 only, because the
  /// salon is told, as when any client cancels (Côte d'Ivoire is UTC). Answers
  /// how many.
  ///
  /// **[kDemoCancelsPerTick] at a time:** each one waits for its notices, and the
  /// reminders task has three minutes. The next tick takes the rest.
  ///
  /// **Whether or not the code is set:** a closed account's bookings must still
  /// go.
  Future<int> cancelForgotten(DateTime now) async {
    final at = now.toUtc();
    if (at.hour < 7 || at.hour >= 21) return 0;
    final forgotten = [
      for (final status in const ['pending', 'confirmed'])
        for (final booking in await _appointments.listForUser(
          kDemoClientId,
          status: status,
        ))
          if (_forgotten(booking, at)) booking['id'] as String,
    ];
    var cancelled = 0;
    for (final id in forgotten.take(kDemoCancelsPerTick)) {
      try {
        final r = await _lifecycle.cancel(id, kDemoClientId);
        if (!r.ok) continue;
        cancelled++;
        // Awaited: after a cron's answer the instance may be given no CPU.
        await _salons.notify(r.appointment, SalonEvent.clientCancelled);
      } catch (e) {
        // One booking never keeps the others at their salons.
        _log('demo_client_booking outcome=failed error=${e.runtimeType}');
      }
    }
    return cancelled;
  }

  static bool _forgotten(Map<String, dynamic> booking, DateTime at) {
    final date = DateTime.tryParse('${booking['appointmentDate']}');
    final made = DateTime.tryParse('${booking['createdAt']}');
    return date != null &&
        made != null &&
        date.isAfter(at) &&
        made.isBefore(at.subtract(kDemoBookingLife));
  }
}
