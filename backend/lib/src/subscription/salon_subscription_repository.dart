/// The salon's offer row (pricing pivot — docs/design/team-access-r2a-offers.md).
/// A SEPARATE store by design: the public provider payload serializes the
/// whole `data` blob, so billing state must never live there.
library;

import '../admin/audit_log_repository.dart';

class SalonSubscriptionRow {
  SalonSubscriptionRow({
    required this.providerId,
    required this.tier,
    required this.trialEndsAt,
    required this.chosenAt,
    this.paidUntil,
    this.unpublishedAt,
  });

  final String providerId;

  /// `pro` | `business` | `reseau` (see [salonTiers]).
  final String tier;

  /// The ONE trial per salon: set when the row is created — at the first
  /// `chooseOffer`, or when MyWeli validates the salon if no offer was ever
  /// chosen (`startDefaultTrial`, B0.18 §3.6) — and never reset.
  final DateTime trialEndsAt;

  /// Manual billing (« Nous contacter ») — extended only by the audited
  /// admin action ([SalonSubscriptionRepository.recordPayment]).
  final DateTime? paidUntil;

  /// Set when the enforcement cron unpublished the salon for non-payment;
  /// cleared on republish.
  final DateTime? unpublishedAt;

  final DateTime chosenAt;

  SalonSubscriptionRow copyWith({
    String? tier,
    DateTime? paidUntil,
    DateTime? unpublishedAt,
    bool clearUnpublished = false,
  }) => SalonSubscriptionRow(
    providerId: providerId,
    tier: tier ?? this.tier,
    trialEndsAt: trialEndsAt,
    chosenAt: chosenAt,
    paidUntil: paidUntil ?? this.paidUntil,
    unpublishedAt: clearUnpublished
        ? null
        : (unpublishedAt ?? this.unpublishedAt),
  );
}

abstract interface class SalonSubscriptionRepository {
  Future<SalonSubscriptionRow?> byProvider(String providerId);

  /// First offer choice: creates the row and starts the ONE trial.
  Future<SalonSubscriptionRow> create({
    required String providerId,
    required String tier,
    required DateTime trialEndsAt,
  });

  /// Insert-if-absent: creates the row only when the salon has none, and
  /// returns whichever row now exists — an existing one is NEVER replaced
  /// (not its tier, not its clock). The validation-time trial start writes
  /// through this, so a web choice that lands first keeps its tier and a
  /// racing validation cannot overwrite it, which [create]'s Postgres upsert
  /// would. Design: docs/design/pro-companion-path.md §3.1.
  Future<SalonSubscriptionRow> createIfAbsent({
    required String providerId,
    required String tier,
    required DateTime trialEndsAt,
  });

  /// Tier switch / unpublish bookkeeping, and the demo salon's paid coverage.
  /// Unconditional: a payment goes through [recordPayment].
  Future<SalonSubscriptionRow?> update(
    String providerId, {
    String? tier,
    DateTime? paidUntil,
    DateTime? unpublishedAt,
    bool clearUnpublished = false,
  });

  /// Every row (the daily cron walk — salon counts stay small pre-launch;
  /// paginate when they don't).
  Future<List<SalonSubscriptionRow>> all();

  /// Warning idempotency: true exactly once per (provider, kind).
  Future<bool> markNoticeIfNew(String providerId, String kind);

  /// Records one payment: the new date, the reopened warning cycle and the
  /// Journal line, or nothing. Null when the row's paid-until date is no
  /// longer [readPaidUntil] (somebody else wrote it), or when the row is gone.
  ///
  /// [readPaidUntil] is the date exactly as this store returned it.
  Future<SalonSubscriptionRow?> recordPayment(
    String providerId, {
    required DateTime? readPaidUntil,
    required DateTime paidUntil,
    required AuditEntry audit,
  });

  /// A payment opens a new cycle — its warnings may fire again later.
  Future<void> clearNotices(String providerId);
}

class InMemorySalonSubscriptionRepository
    implements SalonSubscriptionRepository {
  /// [audit] is the audit log a payment's line goes to. A store built without
  /// one refuses to record a payment ([recordPayment]).
  InMemorySalonSubscriptionRepository({InMemoryAuditLogRepository? audit})
    : _audit = audit;

  final InMemoryAuditLogRepository? _audit;
  final Map<String, SalonSubscriptionRow> _rows = {};
  final Set<String> _notices = {};

  @override
  Future<SalonSubscriptionRow?> byProvider(String providerId) async =>
      _rows[providerId];

  @override
  Future<SalonSubscriptionRow> create({
    required String providerId,
    required String tier,
    required DateTime trialEndsAt,
  }) async {
    final row = SalonSubscriptionRow(
      providerId: providerId,
      tier: tier,
      trialEndsAt: trialEndsAt,
      chosenAt: DateTime.now().toUtc(),
    );
    _rows[providerId] = row;
    return row;
  }

  @override
  Future<SalonSubscriptionRow> createIfAbsent({
    required String providerId,
    required String tier,
    required DateTime trialEndsAt,
  }) async => _rows.putIfAbsent(
    providerId,
    () => SalonSubscriptionRow(
      providerId: providerId,
      tier: tier,
      trialEndsAt: trialEndsAt,
      chosenAt: DateTime.now().toUtc(),
    ),
  );

  @override
  Future<SalonSubscriptionRow?> update(
    String providerId, {
    String? tier,
    DateTime? paidUntil,
    DateTime? unpublishedAt,
    bool clearUnpublished = false,
  }) async {
    final row = _rows[providerId];
    if (row == null) return null;
    final next = row.copyWith(
      tier: tier,
      paidUntil: paidUntil,
      unpublishedAt: unpublishedAt,
      clearUnpublished: clearUnpublished,
    );
    _rows[providerId] = next;
    return next;
  }

  @override
  Future<List<SalonSubscriptionRow>> all() async => _rows.values.toList();

  @override
  Future<bool> markNoticeIfNew(String providerId, String kind) async =>
      _notices.add('$providerId/$kind');

  @override
  Future<SalonSubscriptionRow?> recordPayment(
    String providerId, {
    required DateTime? readPaidUntil,
    required DateTime paidUntil,
    required AuditEntry audit,
  }) async {
    final log = _audit;
    if (log == null) {
      throw StateError('recordPayment needs the audit log its line goes to');
    }
    final row = _rows[providerId];
    if (row == null ||
        row.paidUntil?.microsecondsSinceEpoch !=
            readPaidUntil?.microsecondsSinceEpoch) {
      return null;
    }
    // The line first: if it throws, nothing else is written. And no `await`
    // from the check to the last write, so no other call lands in between.
    log.appendNow(audit);
    _notices.removeWhere((k) => k.startsWith('$providerId/'));
    return _rows[providerId] = row.copyWith(paidUntil: paidUntil);
  }

  @override
  Future<void> clearNotices(String providerId) async =>
      _notices.removeWhere((k) => k.startsWith('$providerId/'));
}
