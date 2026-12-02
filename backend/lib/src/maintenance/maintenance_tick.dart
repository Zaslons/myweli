/// The daily housekeeping (`POST /internal/cron/maintenance`, job
/// `myweli-maintenance` at 03:30 UTC): two security prunes, the kept answers'
/// prune, the demo-salon reset and, since B0.24, the salon purge. They rode
/// the subscriptions cron until a fourth arrived — the rule its comment set —
/// and moved here together
/// (docs/design/infra-cron-maintenance.md). Since B2 two more prunes run
/// with the first three: the message log and the expired sign-in codes
/// (docs/design/consumer-privacy-truth.md §3.1, §3.3). Since F3 the dead
/// refresh-token rows go with them (docs/design/backend-session-end.md §3.4).
///
/// **The tasks are handed in, not looked up**, so the order, the counts and the
/// failures are testable without a database or a clock. The composition root
/// (`dependencies.dart`) builds it with the real ones and their windows.
class MaintenanceTick {
  MaintenanceTick({
    required this.pruneThrottle,
    required this.pruneRateLimits,
    required this.pruneIdempotency,
    required this.pruneOutboundMessages,
    required this.pruneExpiredCodes,
    required this.pruneRefreshTokens,
    required this.demoReset,
    required this.salonPurge,
  });

  /// `admin_login_throttle` (migration 0035). **A security parameter**, not
  /// housekeeping: the prune is what gives a lockout counter its decay
  /// (docs/design/backend-admin-login-throttle.md).
  final Future<int?> Function() pruneThrottle;

  /// `identity_rate_limits` (0034): every new client address writes a row
  /// since the per-IP auth buckets, so without this the table only grows
  /// (docs/design/infra-cloudflare-front-door.md §4). `null` = the prune
  /// failed and said so on one line.
  final Future<int?> Function() pruneRateLimits;

  /// `idempotency_keys` (0040): 24 h is a promise of
  /// docs/design/write-idempotency.md §6 — the kept answers may hold what a
  /// booking answered. `null` = the prune failed and said so on one line.
  final Future<int?> Function() pruneIdempotency;

  /// `outbound_messages` (0015): a message we tried to send is kept 90 days —
  /// the privacy policy's promise (B2, decision 291). `null` = the prune
  /// failed and said so on one line.
  final Future<int?> Function() pruneOutboundMessages;

  /// The three sign-in code tables, a day after each code expires: the policy
  /// says « au plus tard deux jours » (B2, decision 293). `null` = the prune
  /// failed and said so on one line.
  final Future<int?> Function() pruneExpiredCodes;

  /// The three refresh-token tables (F3, decision 312): unrotated tokens past
  /// their idle limit, rotated rows an idle limit after their rotation, and
  /// every row of a session past its absolute limit, in bounded batches.
  /// `null` = the prune failed and said so on one line
  /// (`refresh_tokens_prune_failed`).
  final Future<int?> Function() pruneRefreshTokens;

  /// The demo-salon reset (T69), due-gated to every 7th night inside its
  /// service (docs/design/demo-reset-cadence.md): a no-op six nights out of
  /// seven. Answers WHY it did not run — `not_due`,
  /// `no_snapshot`, `refused:not_demo_owned`, `refused:bad_snapshot` (a
  /// snapshot its writers cannot take, refused before anything is written,
  /// docs/design/demo-reset-restore.md §5.1) — or `ran` (B6.9). A throw is
  /// left to escape — a 500 the cron alert sees, exactly as when it rode the
  /// subscriptions cron.
  final Future<String> Function(DateTime now) demoReset;

  /// The purge of a deleted owner's salon (B0.24,
  /// docs/design/deleted-owner-salon-purge.md §6.3): **last**, so a failure
  /// never stops the four above. Its tripwire throws on a wrong predicate,
  /// and the throw is left to escape — a 500 the cron alert sees.
  final Future<Map<String, Object?>> Function(DateTime now) salonPurge;

  /// Runs them all, the prunes first and the purge last, and answers each count as it came: **a prune nobody can see
  /// is the shape this repo keeps finding**, so every outcome is in the
  /// response, not only in a log.
  Future<Map<String, Object?>> run(DateTime now) async {
    final throttle = await pruneThrottle();
    final windows = await pruneRateLimits();
    final keys = await pruneIdempotency();
    // B2's two, with the prunes and BEFORE the demo reset and the purge,
    // which throw on purpose: a night that trips them still keeps the
    // policy's « 90 jours » and « deux jours ».
    final messages = await pruneOutboundMessages();
    final codes = await pruneExpiredCodes();
    // F3: before the two that throw, for the same reason.
    final sessions = await pruneRefreshTokens();
    final demo = await demoReset(now);
    final purge = await salonPurge(now);
    return {
      'throttleRowsPruned': throttle,
      'rateLimitWindowsPruned': windows,
      'idempotencyKeysPruned': keys,
      'outboundMessagesPruned': messages,
      'expiredCodesPruned': codes,
      'refreshTokensPruned': sessions,
      'demoReset': demo,
      'salonPurge': purge,
    };
  }
}
