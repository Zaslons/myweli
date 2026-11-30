import 'package:postgres/postgres.dart';

/// How long a sign-in code's row outlives its expiry before the nightly prune
/// deletes it (B2, decision 293, docs/design/consumer-privacy-truth.md §3.3).
///
/// **A day, not zero.** The first code typed after it expires still finds its
/// row and answers « code expiré » rather than « no code » (that answer
/// deletes the row itself, `postgres_auth_repository.dart`). And nothing
/// needs it longer: the resend budget treats an expired row as absent
/// (`postgres_auth_repository.dart`, `_requestOtpIn`; the Pro twin the same),
/// and the e-mail send budget never reads these tables. With the 03:30 UTC
/// tick, a row is gone at most about two days after it expires — the « au plus
/// tard deux jours » the privacy policy says.
const kExpiredCodeGrace = Duration(days: 1);

/// Every table that holds a one-time sign-in code, keyed by the address or the
/// number it was sent to: the client's phone codes, the client's e-mail codes
/// (sign-in and address change both), the Pro's e-mail codes. A row keeps
/// the address or number in clear beside the code's hash, and before B2 none
/// was ever deleted unless that address signed in again.
const kSignInCodeTables = [
  'otp_codes',
  'email_otp_codes',
  'provider_email_otp_codes',
];

/// A prune statement's ceiling, as the other housekeeping statements have.
const kExpiredCodeQueryTimeout = Duration(seconds: 5);

/// Deletes the sign-in code rows expired more than a grace ago.
///
/// Postgres only, like the rate-limit prune: the in-memory twins are dev and
/// CI, emptied by a restart. One statement per table — they hold one row per
/// address, so they stay small — and the count is their sum.
///
/// **Safe against a concurrent request for the same address.** A request
/// upserts the row with a fresh `expires_at`; under READ COMMITTED the DELETE
/// re-checks its `WHERE` on the row it waits for, so a row renewed meanwhile
/// no longer matches, and a row deleted first is simply inserted again.
class PostgresExpiredCodePrune {
  PostgresExpiredCodePrune(this._pool, {DateTime Function()? clock})
    : _now = clock ?? (() => DateTime.now().toUtc());

  final Pool<void> _pool;
  final DateTime Function() _now;

  Future<int> prune(Duration grace) async {
    final cutoff = _now().toUtc().subtract(grace);
    var total = 0;
    for (final table in kSignInCodeTables) {
      final r = await _pool.execute(
        Sql.named('DELETE FROM $table WHERE expires_at < @cutoff:timestamptz'),
        parameters: {'cutoff': cutoff},
        timeout: kExpiredCodeQueryTimeout,
      );
      total += r.affectedRows;
    }
    return total;
  }
}
