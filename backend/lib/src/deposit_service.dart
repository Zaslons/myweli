import 'access/capabilities.dart';
import 'access/membership_service.dart';
import 'appointments/appointment_repository.dart';
import 'storage/storage_service.dart';
import 'upload_verification_service.dart';

/// Outcome of a deposit operation; [data] is the response body on success.
typedef DepositResult = ({bool ok, String? error, Object? data});

/// [DepositService.submit]'s outcome, plus whether this was a **replay** — the
/// same key arriving twice because the first response was dropped.
///
/// The flag exists for the route, not for the client: the body is identical
/// either way, but a replay must not re-notify the salon about a justificatif
/// it has already been told about.
typedef DepositSubmitResult = ({
  bool ok,
  String? error,
  Object? data,
  bool replayed,
});

/// Consumer deposit flow (design: docs/design/consumer-deposit.md). Myweli holds
/// nothing: the client pays the salon directly and attaches a **private**
/// screenshot; the salon views it (signed-GET) and confirms by accepting the
/// booking. This service records the screenshot key on the booking and issues
/// short-lived signed view URLs to the two authorized parties.
class DepositService {
  DepositService(
    this._appointments,
    this._members,
    this._storage, {
    UploadVerificationService? verifier,
    DateTime Function()? clock,
  }) : _verifier = verifier ?? UploadVerificationService(storage: _storage),
       _now = clock ?? (() => DateTime.now().toUtc());

  final AppointmentRepository _appointments;
  final MembershipService _members;
  final StorageService _storage;

  /// Claim-time size check. R2 ignores a signed `content-length`, so the cap
  /// declared at signing time is advisory and this is where it actually holds.
  /// docs/design/backend-upload-size-verification.md.
  final UploadVerificationService _verifier;

  /// The server's present, which decides whether a booking's time has come
  /// ([submit]). The wall clock in production; a test chooses the instant, as
  /// with `BookingService`'s own clock. Never a value of the request: a
  /// client's clock is exactly what this rule does not trust.
  final DateTime Function() _now;

  static const _viewTtl = Duration(minutes: 5);

  /// The consumer attaches/replaces the deposit screenshot on their own pending
  /// booking. [key] must be one they just uploaded (`deposit/{userId}/…`).
  ///
  /// Refused, in this order (docs/design/deposit-proof-late-or-not-due.md
  /// §3.1): `not_found`, `forbidden`, `invalid_state`, `no_deposit_due`,
  /// `invalid_input`, then — after the replay of a lost answer, which is
  /// answered as sent — `appointment_passed`, then the size check.
  Future<DepositSubmitResult> submit(
    String userId,
    String appointmentId,
    Object? key,
  ) async {
    // Resolve identity/state first (a stranger gets 403 regardless of the key),
    // then validate the key belongs to the caller.
    final appt = await _appointments.byId(appointmentId);
    if (appt == null) {
      return (ok: false, error: 'not_found', data: null, replayed: false);
    }
    if (appt['userId'] != userId) {
      return (ok: false, error: 'forbidden', data: null, replayed: false);
    }
    if (appt['status'] != 'pending') {
      return (ok: false, error: 'invalid_state', data: null, replayed: false);
    }
    // **The rule the two screens already follow, held here too** (decision
    // 197: the app and the website offer the proof only where a deposit is
    // due and the booking's time is ahead). Until this, only they held it: a
    // window left open, a phone whose clock runs late or a direct call got a
    // proof recorded on a visit already past, the client told « Le salon
    // confirmera après vérification. » and the salon « Justificatif d’acompte
    // reçu ».
    //
    // Both rules read the ROW — the time and the deposit the server stored —
    // and the server's own clock. Nothing of the request is consulted.
    //
    // A date that cannot be read refuses, with the code of a booking that is
    // not in a state to take a proof: the column is `timestamptz NOT NULL`, so
    // production cannot hold one, and taking the proof on an unknown time is
    // the answer this rule exists to stop giving.
    final rawAt = appt['appointmentDate'];
    final at = rawAt is String ? DateTime.tryParse(rawAt)?.toUtc() : null;
    if (at == null) {
      return (ok: false, error: 'invalid_state', data: null, replayed: false);
    }
    // No deposit asked: there is nothing a proof would prove. Above the key
    // check and the replay on purpose — no screen reaches this, and on such a
    // booking every sending gets the one answer.
    final due = appt['depositAmount'];
    if (due is! num || due <= 0) {
      return (ok: false, error: 'no_deposit_due', data: null, replayed: false);
    }
    // The key the signer issued is a PENDING one; ownership is checked against
    // the path it will take after promotion.
    if (key is! String ||
        !key.startsWith('${kPendingPrefix}deposit/$userId/')) {
      return (ok: false, error: 'invalid_input', data: null, replayed: false);
    }

    // **A dropped response was unrecoverable.** Claiming DELETES the pending
    // source, so re-sending the same key made `verify` HEAD an object we
    // deleted ourselves — `upload_not_found`, a 400, for what is only a lost
    // reply. (Not even reliably: the promotion's delete is best-effort, so if
    // it had failed the replay quietly succeeded instead. Two behaviours for
    // one situation.) The app keeps the key across a failure, so this is its
    // retry path, and the only way out was « Retirer » and re-pick.
    //
    // The comparison is against the PROMOTED form, and that is not a detail:
    // the client only ever holds the pending key, so `key == stored` is a
    // condition that can never be true — a check written that way would be
    // dead code that looks like a fix.
    //
    // Safe to treat as done: the key is server-built from 128 crypto-random
    // bits under this caller's own prefix, so a match identifies exactly one
    // prior claim of theirs. It stays BELOW the status gate on purpose — a
    // replay arriving after the salon accepted is still `invalid_state`,
    // because re-confirming a key on a settled booking is a different act.
    final already = promotedKey(key);
    if (already != null && appt['depositScreenshotUrl'] == already) {
      return (ok: true, error: null, data: appt, replayed: true);
    }

    // **The booking's time has come: too late for a new proof.** Exactly at
    // the time counts as past, as on both screens, and there is no grace.
    //
    // BELOW the replay, and the order is the point: a proof recorded before
    // the time whose answer was lost WAS sent, so its second sending is
    // answered as sent — « too late » would be false. ABOVE the size check,
    // which is where an object leaves `pending/`: a refused image is never
    // promoted, and the lifecycle rule collects it with the rest.
    if (!_now().toUtc().isBefore(at)) {
      return (
        ok: false,
        error: 'appointment_passed',
        data: null,
        replayed: false,
      );
    }

    // **Captured BEFORE the update.** `InMemoryAppointmentRepository.update`
    // used to mutate and return the very map `byId` handed out, so reading the
    // column afterwards yielded the NEW key under the fake and the OLD one
    // under Postgres — a delete wired that way would target the object it just
    // promoted, and only in tests. Both twins now hand out copies
    // (docs/design/appointment-twin-update.md §5.4); reading first stays the
    // plainly right order.
    final prior = appt['depositScreenshotUrl'];

    // Ownership is proven above; size is not. Oversized is deleted and refused
    // — accepting it would attach a screenshot we pay to store indefinitely,
    // on the consumer-reachable payment path. Promotion moves it out of
    // `pending/` so what remains there is only ever an orphan.
    final v = await _verifier.verifyAndPromote([
      key,
    ], bucket: StorageBucket.deposit);
    if (!v.ok) {
      return (ok: false, error: v.error, data: null, replayed: false);
    }

    final promoted = v.keys.single;
    final updated = await _appointments.update(appointmentId, {
      // The PROMOTED key — recording the pending one would leave the object
      // under a prefix a lifecycle rule is about to expire.
      'depositScreenshotUrl': promoted,
    });

    // **The superseded object used to be abandoned**, and the cost was not the
    // storage. It sits at its promoted path, outside `pending/`, so no
    // lifecycle rule collects it — and `anonymizeUser` hands erasure only the
    // key each row *currently* holds, so a payment proof belonging to a real
    // person outlived `DELETE /me` with nothing left pointing at it.
    //
    // AFTER the row points at the new object, never before. The two failure
    // modes are not symmetric: delete-then-failed-update leaves a live booking
    // pointing at destroyed payment proof — which the salon and an admin can
    // both request for a dispute — while a failed delete leaves one orphan.
    //
    // Re-validated against the caller's own prefix rather than trusted,
    // because the column is bare `text` and the booking-time writer's verifier
    // is nullable: "always promoted" is a property of the two writers, not of
    // the schema. A value that does not match is skipped, not deleted and not
    // an error — the same posture erasure takes.
    if (updated != null &&
        prior is String &&
        prior.isNotEmpty &&
        prior != promoted &&
        prior.startsWith('deposit/$userId/')) {
      try {
        await _storage.deleteObject(key: prior, bucket: StorageBucket.deposit);
      } catch (_) {
        // Best-effort: one leaked object must not fail a recorded payment.
      }
    }
    return (ok: true, error: null, data: updated, replayed: false);
  }

  /// A short-lived signed view URL for the booking's screenshot, for the two
  /// parties to the payment: the booking's consumer and its salon. Anyone
  /// else gets `forbidden`, **an admin included**.
  ///
  /// It used to answer any admin's token for any booking, with no dispute and
  /// no record, while the privacy policy says our team sees a proof « en cas de
  /// litige » and the contract says only the two parties may read it. No screen
  /// of ours asked that way; an admin's session could. Our team now reads a
  /// proof from a dispute only, through [disputeProofUrl].
  /// docs/design/deposit-proof-admin-access.md.
  Future<DepositResult> screenshotUrl(
    String appointmentId, {
    required String sub,
    required String role,
  }) async {
    final appt = await _appointments.byId(appointmentId);
    if (appt == null) return (ok: false, error: 'not_found', data: null);

    final bool authorized;
    if (role == 'provider') {
      // Module `access` R1: the booking's salon journal is the boundary.
      authorized = await _members.can(
        sub,
        appt['providerId'] as String? ?? '',
        Cap.journalViewAll,
      );
    } else if (role == 'user') {
      authorized = appt['userId'] == sub;
    } else {
      // Deny by default. An admin's token lands here: the dispute's page is
      // its one road to a proof.
      authorized = false;
    }
    if (!authorized) return (ok: false, error: 'forbidden', data: null);
    return _presignOwnProof(appt);
  }

  /// The proof of a booking under dispute, for the dispute's page. **Only
  /// `DisputeService.detail` calls it**, after it has read the dispute: the
  /// dispute is the permission (its opening is audited, with the admin and
  /// the reason), and `/admin/*` already refuses everyone but an admin. It
  /// takes no role on purpose, so no other caller can make itself one.
  /// A source guard pins the single caller (test/deposit_proof_access_test.dart).
  ///
  /// A resolved dispute keeps its proof: the case stays complete if a client
  /// or a salon comes back (decision 331).
  Future<DepositResult> disputeProofUrl(String appointmentId) async {
    final appt = await _appointments.byId(appointmentId);
    if (appt == null) return (ok: false, error: 'not_found', data: null);
    return _presignOwnProof(appt);
  }

  /// The last check both roads share, then the signed URL.
  DepositResult _presignOwnProof(Map<String, dynamic> appt) {
    final key = appt['depositScreenshotUrl'];
    if (key is! String || key.isEmpty) {
      return (ok: false, error: 'not_found', data: null);
    }
    // **Authorization is about the APPOINTMENT; this is about the KEY.**
    // Every check before this answers "may you see this booking's proof", and
    // none of them answers "is this the booking's own proof" — so the moment
    // any write path stores a foreign key, both roads would presign it. Both
    // writers now guarantee `deposit/{userId}/…`, and this makes that a
    // property the READ enforces rather than one it assumes, which is the same
    // posture erasure already takes (`UserErasureService` skips any object
    // outside the user's own prefix).
    //
    // A manual salon booking has a null `userId` and never carries a proof, so
    // it exits at the empty-key check above and never reaches this.
    final owner = appt['userId'];
    if (owner is! String || !key.startsWith('deposit/$owner/')) {
      return (ok: false, error: 'not_found', data: null);
    }
    return (
      ok: true,
      error: null,
      data: {
        'url': _storage.presignGet(
          key: key,
          bucket: StorageBucket.deposit,
          ttl: _viewTtl,
        ),
      },
    );
  }
}
