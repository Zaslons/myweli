import 'dart:convert';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/admin/admin_kyc_service.dart'
    show AdminResult;
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/email/email_provider.dart';
import 'package:myweli_backend/src/email/send_budget.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/push/push_provider.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:myweli_backend/src/salon_provisioning_service.dart';
import 'package:myweli_backend/src/site/site_rebuild_notifier.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/subscription/subscription_scheduler.dart';
import 'package:myweli_backend/src/validation/salon_decision_notifier.dart';
import 'package:myweli_backend/src/validation/salon_validation_repository.dart';
import 'package:myweli_backend/src/validation/salon_validation_service.dart';
import 'package:test/test.dart';

class _MockPush extends Mock implements PushService {}

/// Records what it was asked to do, so a call site can be observed.
class _RecordingNotifier implements SiteRebuildNotifier {
  final reasons = <String>[];
  @override
  Future<void> requestRebuild(String reason) async => reasons.add(reason);
}

class _RecordingEmail implements EmailProvider {
  final List<({String to, String subject})> sent = [];

  @override
  Future<EmailSendResult> send({
    required String to,
    required String subject,
    required String text,
    required EmailClass classification,
    String? html,
  }) async {
    sent.add((to: to, subject: subject));
    return (ok: true, providerMessageId: 'm1', error: null);
  }
}

/// R2a — the pricing pivot's server core (team-access-r2a-offers.md):
/// state boundaries, the one-trial rule, seats, markPaid + republish, the
/// legacy bridge, the scheduler's idempotent warnings + gated enforcement.
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late InMemoryProviderAuthRepository auth;
  late InMemoryMembershipRepository memberships;
  late InMemorySalonSubscriptionRepository subs;
  late InMemoryAuditLogRepository audit;
  late InMemoryProvidersRepository providers;
  late MembershipService memberService;
  late _RecordingNotifier rebuild;
  late InMemorySalonValidationRepository validations;
  DateTime now = DateTime.utc(2026, 7, 11, 12);

  SalonSubscriptionService service() => SalonSubscriptionService(
    subs,
    memberService,
    memberships,
    providers,
    auth,
    clock: () => now,
    rebuild: rebuild,
    validations: validations,
  );

  setUp(() {
    auth = InMemoryProviderAuthRepository(tokens: tokens, echoDevCode: true);
    memberships = InMemoryMembershipRepository();
    audit = InMemoryAuditLogRepository();
    subs = InMemorySalonSubscriptionRepository(audit: audit);
    providers = InMemoryProvidersRepository();
    memberService = MembershipService(memberships, auth);
    rebuild = _RecordingNotifier();
    validations = InMemorySalonValidationRepository(
      providers: providers,
      members: memberships,
    );
    now = DateTime.utc(2026, 7, 11, 12);
  });

  /// B0.18: validated by MyWeli and taken live through the validation's own
  /// single-winner steps (the salon must be a draft with an active owner).
  Future<void> validatedLive(String id) async {
    await validations.submit(id, now);
    await validations.decide(
      id,
      from: 'pending',
      to: 'approved',
      adminId: 'admin_1',
    );
    expect(await validations.goLive(id, at: now), GoLiveOutcome.live);
  }

  Future<String> registerOwner({String providerId = 'p1'}) async {
    final reg = await auth.register(
      businessName: 'X',
      businessType: 'salon',
      phoneNumber: '+2250500000041',
      email: 'owner@x.pro',
      authProvider: 'google',
      googleSub: 'sub-own',
      providerId: providerId,
    );
    final id = reg.provider!.id;
    await memberships.ensureOwner(
      providerId: providerId,
      accountId: id,
      email: 'owner@x.pro',
    );
    return id;
  }

  group('chooseOffer + state derivation', () {
    test(
      'first choice starts the ONE trial; switches keep the clock',
      () async {
        final owner = await registerOwner();
        final r = await service().chooseOffer(owner, 'p1', 'pro');
        expect(r.ok, isTrue);
        expect(r.data!['status'], 'trial');
        expect(r.data!['tier'], 'pro');
        final firstEnd = r.data!['trialEndsAt'];

        // Ten days later, switch to business: same clock, more seats.
        now = now.add(const Duration(days: 10));
        final switched = await service().chooseOffer(owner, 'p1', 'business');
        expect(switched.ok, isTrue);
        expect(switched.data!['tier'], 'business');
        expect(switched.data!['trialEndsAt'], firstEnd);
        expect((switched.data!['seats'] as Map)['cap'], 15);
      },
    );

    test('invalid tier → invalid_tier; non-owner → forbidden', () async {
      final owner = await registerOwner();
      expect(
        (await service().chooseOffer(owner, 'p1', 'gold')).error,
        'invalid_tier',
      );
      expect(
        (await service().chooseOffer('ghost', 'p1', 'pro')).error,
        'forbidden',
      );
    });

    test('the full lifecycle: trial → grace → expired; re-choice after '
        'expiry → trial_used', () async {
      final owner = await registerOwner();
      await service().chooseOffer(owner, 'p1', 'pro');

      now = now.add(const Duration(days: 89));
      expect((await service().stateFor('p1'))!['status'], 'trial');

      now = now.add(const Duration(days: 2)); // past trialEnd (+90d)
      expect((await service().stateFor('p1'))!['status'], 'grace');

      now = now.add(const Duration(days: 7)); // past grace
      expect((await service().stateFor('p1'))!['status'], 'expired');

      final again = await service().chooseOffer(owner, 'p1', 'business');
      expect(again.ok, isFalse);
      expect(again.error, 'trial_used');
    });

    test('seats count invited + active members, owner included', () async {
      final owner = await registerOwner();
      await service().chooseOffer(owner, 'p1', 'pro');
      final state = await service().stateFor('p1');
      expect((state!['seats'] as Map)['used'], 1); // the owner row
      expect((state['seats'] as Map)['cap'], 5);
    });

    test(
      'no offer chosen → stateFor null + hasLiveOffer false (setup state)',
      () async {
        await registerOwner();
        expect(await service().stateFor('p1'), isNull);
        expect(await service().hasLiveOffer('p1'), isFalse);
      },
    );
  });

  group('markPaid', () {
    /// A publish-ready salon owned by [owner], still a draft, with no offer.
    Future<String> readySalon(String owner) async {
      final salon = await providers.createSalon(
        name: 'Salon X',
        category: 'salon',
        phoneNumber: '+22500',
      );
      final id = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: owner,
        email: 'owner@x.pro',
      );
      await providers.updateProfile(id, {
        'description': 'desc',
        'address': 'Cocody',
        'commune': 'Cocody',
        'latitude': 5.3,
        'longitude': -4.0,
        'imageUrls': ['a', 'b', 'c'],
        'services': [
          {'id': 's1', 'name': 'A', 'active': true},
          {'id': 's2', 'name': 'B', 'active': true},
          {'id': 's3', 'name': 'C', 'active': true},
        ],
        'availability': {
          'weeklySchedule': {
            '0': [
              {'startTime': '09:00', 'endTime': '18:00'},
            ],
          },
        },
      });
      return id;
    }

    /// A validated, complete salon taken offline for non-payment, one warning
    /// already sent: the only kind a payment puts back online.
    Future<String> unpublishedSalon() async {
      final owner = await registerOwner();
      final id = await readySalon(owner);
      await service().chooseOffer(owner, id, 'pro');
      await validatedLive(id);
      await providers.setStatus(id, 'draft');
      await subs.update(id, unpublishedAt: now);
      await subs.markNoticeIfNew(id, 'grace');
      return id;
    }

    test("counts from the trial's end, then from the paid-until date; "
        'reopens notices; republishes a billing-unpublished salon when the '
        'gate passes', () async {
      final owner = await registerOwner();
      final realId = await readySalon(owner);
      await service().chooseOffer(owner, realId, 'pro');
      final trialEndsAt = now.add(const Duration(days: 90));
      // Validated and live (B0.18 §3.4: « Marquer payé » republishes only
      // such a salon), then unpublished for non-payment.
      await validatedLive(realId);
      await providers.setStatus(realId, 'draft');
      await subs.update(realId, unpublishedAt: now);
      await subs.markNoticeIfNew(realId, 'grace');

      final r = await service().markPaid(realId, adminId: 'admin_1', months: 2);
      expect(r.ok, isTrue);
      expect(r.data!['status'], 'paid');
      expect(r.data!['unpublishedForBilling'], isFalse);
      final doc = await providers.byId(realId);
      expect(doc!['status'], 'active');
      expect(
        rebuild.reasons,
        ['salon.republished'],
        reason:
            'the slug re-entered the prebuilt set — without this fire the '
            'republished salon keeps 404ing until an unrelated deploy',
      );
      // The notice cycle reopened.
      expect(await subs.markNoticeIfNew(realId, 'grace'), isTrue);

      final first = trialEndsAt.add(const Duration(days: 60));
      expect((await subs.byProvider(realId))!.paidUntil, first);
      await service().markPaid(realId, adminId: 'admin_1', months: 1);
      expect(
        (await subs.byProvider(realId))!.paidUntil,
        first.add(const Duration(days: 30)),
      );
    });

    test('markPaid on an unpublished salon whose gate FAILS asks for NO '
        'rebuild — it stays draft', () async {
      // The mutation this catches: the fire hoisted out of the gate check
      // but still inside the unpublishedAt branch — every test with a
      // publish-ready salon stays green while an incomplete salon would
      // trigger a build for a page that stays 404.
      final owner = await registerOwner();
      final salon = await providers.createSalon(
        name: 'Salon Z',
        category: 'salon',
        phoneNumber: '+22502',
      );
      final id = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: owner,
        email: 'owner@x.pro',
      );
      await service().chooseOffer(owner, id, 'pro');
      // Validated and live once, then billing-unpublished — and INCOMPLETE:
      // the bare createSalon doc fails the publish gate (no description, no
      // photos, no schedule). Validated, so the gate is what holds it.
      await validatedLive(id);
      await providers.setStatus(id, 'draft');
      await subs.update(id, unpublishedAt: now);

      final r = await service().markPaid(id, adminId: 'admin_1', months: 1);
      expect(r.ok, isTrue);
      expect((await providers.byId(id))!['status'], 'draft');
      expect(rebuild.reasons, isEmpty);
    });

    test('markPaid with nothing unpublished asks for NO rebuild', () async {
      final owner = await registerOwner();
      await service().chooseOffer(owner, 'p1', 'pro');
      final r = await service().markPaid('p1', adminId: 'admin_1', months: 1);
      expect(r.ok, isTrue);
      expect(
        rebuild.reasons,
        isEmpty,
        reason: 'the set did not change, so nothing needs rebuilding',
      );
    });

    /// The lines of the Journal, oldest first.
    Future<List<Map<String, dynamic>>> lines() async =>
        (await audit.list(pageSize: 100)).items.reversed.toList();

    /// docs/design/admin-salon-page-offer-payment.md §3.2 (decision 359): the
    /// worked examples, row by row. The trial runs from 2026-11-25 to
    /// 2027-02-23.
    group('where paid months start', () {
      final trialEndsAt = DateTime.utc(2027, 2, 23, 9);

      Future<void> offer(String id, {DateTime? paidUntil}) async {
        await subs.create(
          providerId: id,
          tier: 'pro',
          trialEndsAt: trialEndsAt,
        );
        if (paidUntil != null) await subs.update(id, paidUntil: paidUntil);
      }

      for (final (row, today, paidUntil, months, from, until) in [
        (
          'A — trial, day 10, never paid',
          DateTime.utc(2026, 12, 5, 9),
          null,
          3,
          trialEndsAt,
          DateTime.utc(2027, 5, 24, 9),
        ),
        (
          'B — trial, day 80, never paid',
          DateTime.utc(2027, 2, 13, 9),
          null,
          1,
          trialEndsAt,
          DateTime.utc(2027, 3, 25, 9),
        ),
        (
          'C — already paid, 20 days left',
          DateTime.utc(2027, 6, 10, 9),
          DateTime.utc(2027, 6, 30, 9),
          3,
          DateTime.utc(2027, 6, 30, 9),
          DateTime.utc(2027, 9, 28, 9),
        ),
        (
          'D — in grace: from today',
          DateTime.utc(2027, 2, 26, 9),
          null,
          1,
          DateTime.utc(2027, 2, 26, 9),
          DateTime.utc(2027, 3, 28, 9),
        ),
        (
          'E — expired: from today',
          DateTime.utc(2027, 4, 10, 9),
          null,
          6,
          DateTime.utc(2027, 4, 10, 9),
          DateTime.utc(2027, 10, 7, 9),
        ),
        (
          "H — paid until a date before the trial's end",
          DateTime.utc(2026, 12, 20, 9),
          DateTime.utc(2027, 1, 4, 9),
          1,
          trialEndsAt,
          DateTime.utc(2027, 3, 25, 9),
        ),
      ]) {
        test('$row: nextPaymentFrom, then $months × 30 days', () async {
          now = today;
          await offer('p1', paidUntil: paidUntil);
          expect(
            (await service().stateFor('p1'))!['nextPaymentFrom'],
            from.toIso8601String(),
          );

          final r = await service().markPaid(
            'p1',
            adminId: 'admin_1',
            months: months,
          );
          expect(r.ok, isTrue);
          expect(r.data!['paidUntil'], until.toIso8601String());
          expect(r.data!['status'], 'paid');
          expect(r.data!['trialEndsAt'], trialEndsAt.toIso8601String());
          expect(
            r.data!['nextPaymentFrom'],
            until.toIso8601String(),
            reason: 'a next payment counts from the date just written',
          );
          expect((await subs.byProvider('p1'))!.paidUntil, until);
        });
      }

      test('F — unpublished for non-payment, validated, complete: from today, '
          'and back online', () async {
        now = DateTime.utc(2027, 4, 10, 9);
        final id = await readySalon(await registerOwner());
        await offer(id);
        await validatedLive(id);
        await providers.setStatus(id, 'draft');
        await subs.update(id, unpublishedAt: now);

        final r = await service().markPaid(id, adminId: 'admin_1', months: 6);
        expect(
          r.data!['paidUntil'],
          DateTime.utc(2027, 10, 7, 9).toIso8601String(),
        );
        expect(r.data!['unpublishedForBilling'], isFalse);
        expect((await providers.byId(id))!['status'], 'active');
        expect(rebuild.reasons, ['salon.republished']);
      });

      test('G — suspended: the same dates; the salon stays suspended and '
          'the unpublished mark stays', () async {
        now = DateTime.utc(2027, 4, 10, 9);
        final id = await readySalon(await registerOwner());
        await offer(id);
        await validatedLive(id);
        await providers.setStatus(id, 'draft');
        await subs.update(id, unpublishedAt: now);
        await providers.setStatus(id, 'suspended');

        final r = await service().markPaid(id, adminId: 'admin_1', months: 6);
        expect(
          r.data!['paidUntil'],
          DateTime.utc(2027, 10, 7, 9).toIso8601String(),
        );
        expect(r.data!['unpublishedForBilling'], isTrue);
        expect((await providers.byId(id))!['status'], 'suspended');
        expect(rebuild.reasons, isEmpty);
      });

      test('12 months are 360 days', () async {
        now = DateTime.utc(2026, 12, 5, 9);
        await offer('p1');
        await service().markPaid('p1', adminId: 'admin_1', months: 12);
        expect(
          (await subs.byProvider('p1'))!.paidUntil!.difference(trialEndsAt),
          const Duration(days: 360),
        );
      });

      // The console's unit test reads the same file: the date its dialog
      // shows before the click is the date this service writes.
      group('the shared table '
          '(docs/design/fixtures/subscription-paid-until.json)', () {
        final rows =
            ((jsonDecode(
                          File(
                            '../docs/design/fixtures/'
                            'subscription-paid-until.json',
                          ).readAsStringSync(),
                        )
                        as Map<String, dynamic>)['rows']
                    as List)
                .cast<Map<String, dynamic>>();

        test('holds every duration the console offers — an emptied file '
            'cannot pass', () {
          expect(
            rows.map((r) => r['months']).toSet(),
            containsAll(<int>[1, 3, 6, 12]),
          );
        });

        for (final row in rows) {
          test('${row['nextPaymentFrom']} + ${row['months']} months', () async {
            final from = DateTime.parse(row['nextPaymentFrom'] as String);
            now = from.subtract(const Duration(days: 10));
            await subs.create(providerId: 'p1', tier: 'pro', trialEndsAt: from);
            expect(
              (await service().stateFor('p1'))!['nextPaymentFrom'],
              row['nextPaymentFrom'],
            );
            final r = await service().markPaid(
              'p1',
              adminId: 'admin_1',
              months: row['months'] as int,
            );
            expect(r.data!['paidUntil'], row['paidUntil']);
          });
        }
      });
    });

    /// §3.1 (decision 360): the caller says which date its page showed.
    group('expectedPaidUntil', () {
      // As the server stores it: microseconds, which a browser's date drops.
      final stored = DateTime.utc(2027, 1, 4, 9, 12, 44, 301, 456);

      Future<void> offer({DateTime? paidUntil}) async {
        await subs.create(
          providerId: 'p1',
          tier: 'pro',
          trialEndsAt: now.add(const Duration(days: 90)),
        );
        if (paidUntil != null) await subs.update('p1', paidUntil: paidUntil);
        await subs.markNoticeIfNew('p1', 'grace');
      }

      Future<({bool ok, String? error, Map<String, dynamic>? data})> pay(
        ({String? value})? expected,
      ) => service().markPaid(
        'p1',
        adminId: 'admin_1',
        months: 1,
        expectedPaidUntil: expected,
      );

      for (final (what, date, expected) in [
        ('equal to the stored date', stored, '2027-01-04T09:12:44.301456Z'),
        ('equal to the millisecond', stored, '2027-01-04T09:12:44.301Z'),
        (
          'the same instant in another offset',
          stored,
          '2027-01-04T10:12:44.301+01:00',
        ),
        ('null, nothing stored', null, null),
      ]) {
        test('$what → recorded', () async {
          await offer(paidUntil: date);
          final r = await pay((value: expected));
          expect(r.ok, isTrue, reason: '${r.error}');
          expect((await subs.byProvider('p1'))!.paidUntil, isNot(date));
          expect(await lines(), hasLength(1));
        });
      }

      for (final date in [null, stored]) {
        test('absent → recorded whatever the stored date ($date)', () async {
          await offer(paidUntil: date);
          expect((await pay(null)).ok, isTrue);
          expect(await lines(), hasLength(1));
        });
      }

      for (final (what, date, expected, error) in [
        ('null, a date stored', stored, null, 'paid_until_changed'),
        (
          'another date',
          stored,
          '2026-12-05T09:12:44.301Z',
          'paid_until_changed',
        ),
        (
          'one millisecond away',
          stored,
          '2027-01-04T09:12:44.302Z',
          'paid_until_changed',
        ),
        (
          'a date, nothing stored',
          null,
          '2027-01-04T09:12:44.301Z',
          'paid_until_changed',
        ),
        ('not a date-time', stored, 'hier', 'invalid_input'),
        ('empty', null, '', 'invalid_input'),
        ('a day with no time', stored, '2027-01-04', 'invalid_input'),
        (
          'a time with no offset',
          stored,
          '2027-01-04T09:12:44.301',
          'invalid_input',
        ),
      ]) {
        test('$what → $error, and nothing is written', () async {
          await offer(paidUntil: date);
          final r = await pay((value: expected));
          expect(r.ok, isFalse);
          expect(r.error, error);
          expect(r.data, isNull);
          expect((await subs.byProvider('p1'))!.paidUntil, date);
          expect(
            await subs.markNoticeIfNew('p1', 'grace'),
            isFalse,
            reason: 'the warnings are not cleared',
          );
          expect(await lines(), isEmpty);
        });
      }

      test('the same request sent twice: the second is refused, one payment '
          'and one line', () async {
        await offer();
        expect((await pay((value: null))).ok, isTrue);
        final once = (await subs.byProvider('p1'))!.paidUntil;
        expect((await pay((value: null))).error, 'paid_until_changed');
        expect((await subs.byProvider('p1'))!.paidUntil, once);
        expect(await lines(), hasLength(1));
      });
    });

    /// On a salon a payment would put back online, so « stays offline » and
    /// « no rebuild asked » can fail.
    group('a refusal writes nothing and leaves the salon offline', () {
      Future<void> refused(
        String error, {
        int months = 1,
        String? note,
        ({String? value})? expectedPaidUntil,
      }) async {
        final id = await unpublishedSalon();
        final r = await service().markPaid(
          id,
          adminId: 'admin_1',
          months: months,
          note: note,
          expectedPaidUntil: expectedPaidUntil,
        );
        expect(r.error, error);
        final row = (await subs.byProvider(id))!;
        expect(row.paidUntil, isNull);
        expect(row.unpublishedAt, now);
        expect(await subs.markNoticeIfNew(id, 'grace'), isFalse);
        expect(await lines(), isEmpty);
        expect((await providers.byId(id))!['status'], 'draft');
        expect(rebuild.reasons, isEmpty);
      }

      for (final months in [0, -1, 25]) {
        test('$months months → invalid_input', () async {
          await refused('invalid_input', months: months);
        });
      }

      test('a date that is no longer the stored one → paid_until_changed', () {
        return refused(
          'paid_until_changed',
          expectedPaidUntil: (value: '2026-12-05T09:12:44.301Z'),
        );
      });

      test('an expected date that is not one → invalid_input', () {
        return refused('invalid_input', expectedPaidUntil: (value: 'hier'));
      });

      test('a note too long → note_too_long', () {
        return refused(
          'note_too_long',
          note: 'a' * (SalonSubscriptionService.maxNoteCodePoints + 1),
        );
      });

      test('an unknown salon → not_found', () async {
        final r = await service().markPaid(
          'nope',
          adminId: 'admin_1',
          months: 2,
        );
        expect(r.error, 'not_found');
        expect(await lines(), isEmpty);
      });

      test('a salon with no offer row → no_offer, whatever date the caller '
          'expects', () async {
        final id = await readySalon(await registerOwner());
        for (final expected in <({String? value})?>[null, (value: null)]) {
          final r = await service().markPaid(
            id,
            adminId: 'admin_1',
            months: 2,
            expectedPaidUntil: expected,
          );
          expect(r.error, 'no_offer');
        }
        expect(await subs.byProvider(id), isNull);
        expect(await lines(), isEmpty);
      });
    });

    group('the note', () {
      setUp(
        () => subs.create(
          providerId: 'p1',
          tier: 'pro',
          trialEndsAt: now.add(const Duration(days: 90)),
        ),
      );

      Future<({bool ok, String? error, Map<String, dynamic>? data})> pay(
        String? note,
      ) => service().markPaid('p1', adminId: 'admin_1', months: 1, note: note);

      test('trimmed', () async {
        await pay('  Wave, reçu 4821 \n');
        expect((await lines()).single['reason'], 'Wave, reçu 4821');
      });

      for (final note in [null, '', '  \n ']) {
        test('blank (${jsonEncode(note)}) → null', () async {
          expect((await pay(note)).ok, isTrue);
          expect((await lines()).single['reason'], isNull);
        });
      }

      test('500 code points are kept — counted as people see them, not in '
          'UTF-16 units, and after trimming', () async {
        final note = '💇' * SalonSubscriptionService.maxNoteCodePoints;
        expect((await pay('  $note  ')).ok, isTrue);
        expect((await lines()).single['reason'], note);
      });

      test('501 → note_too_long, and nothing is written', () async {
        await subs.markNoticeIfNew('p1', 'grace');
        final r = await pay(
          'é' * (SalonSubscriptionService.maxNoteCodePoints + 1),
        );
        expect(r.error, 'note_too_long');
        expect((await subs.byProvider('p1'))!.paidUntil, isNull);
        expect(await subs.markNoticeIfNew('p1', 'grace'), isFalse);
        expect(await lines(), isEmpty);
      });

      test('the limit is 500, and the one a refusal of a request uses', () {
        expect(SalonSubscriptionService.maxNoteCodePoints, 500);
        expect(
          SalonSubscriptionService.maxNoteCodePoints,
          SalonValidationService.maxNoteCodePoints,
        );
      });
    });

    test('the audit row: who, which salon, the months, the three dates and '
        'the note — one row per payment', () async {
      now = DateTime.utc(2026, 12, 5, 9);
      final trialEndsAt = DateTime.utc(2027, 2, 23, 9);
      await subs.create(
        providerId: 'p1',
        tier: 'pro',
        trialEndsAt: trialEndsAt,
      );
      await service().markPaid(
        'p1',
        adminId: 'admin_1',
        months: 3,
        note: 'Wave',
      );
      await service().markPaid('p1', adminId: 'admin_2', months: 1);

      final [first, second] = await lines();
      expect(first['actorAdminId'], 'admin_1');
      expect(first['action'], 'subscription.paid');
      expect(first['targetType'], 'provider');
      expect(first['targetId'], 'p1');
      expect(first['reason'], 'Wave');
      expect(first['metadata'], {
        'months': 3,
        'paidFrom': '2027-02-23T09:00:00.000Z',
        'paidUntilBefore': null,
        'paidUntilAfter': '2027-05-24T09:00:00.000Z',
      });
      expect(second['actorAdminId'], 'admin_2');
      expect(second['reason'], isNull);
      expect(second['metadata'], {
        'months': 1,
        'paidFrom': '2027-05-24T09:00:00.000Z',
        'paidUntilBefore': '2027-05-24T09:00:00.000Z',
        'paidUntilAfter': '2027-06-23T09:00:00.000Z',
      });
    });

    /// §5.1 step 7: putting the salon back online comes after the payment's
    /// write, and outside it. The admin gets an error, reads the date again
    /// and finds the payment.
    test('the salon cannot be put back online: it throws, the payment and its '
        'line stay, and a later payment puts it back', () async {
      final broken = providers = _BrokenStatusSwap();
      validations = InMemorySalonValidationRepository(
        providers: providers,
        members: memberships,
      );
      final id = await unpublishedSalon();
      final paidUntil = now.add(const Duration(days: 90 + 30));

      broken.fails = true;
      Future<({bool ok, String? error, Map<String, dynamic>? data})> pay() =>
          service().markPaid(
            id,
            adminId: 'admin_1',
            months: 1,
            expectedPaidUntil: (value: null),
          );
      await expectLater(pay(), throwsStateError);
      expect((await subs.byProvider(id))!.paidUntil, paidUntil);
      expect(await lines(), hasLength(1));
      expect((await providers.byId(id))!['status'], 'draft');
      expect(
        (await subs.byProvider(id))!.unpublishedAt,
        now,
        reason: 'without the mark, no later payment would republish the salon',
      );
      expect(rebuild.reasons, isEmpty);

      broken.fails = false;
      expect((await pay()).error, 'paid_until_changed');
      expect((await subs.byProvider(id))!.paidUntil, paidUntil);
      expect(await lines(), hasLength(1));

      final next = await service().markPaid(id, adminId: 'admin_1', months: 1);
      expect(next.ok, isTrue, reason: '${next.error}');
      expect((await providers.byId(id))!['status'], 'active');
      expect(rebuild.reasons, ['salon.republished']);
    });

    /// §5.1 step 6: another payment lands between this one's read and its
    /// write.
    group('the lost race', () {
      late _RacingPayments racing;
      final trialEndsAt = DateTime.utc(2027, 2, 23, 9);

      setUp(() async {
        now = DateTime.utc(2026, 12, 5, 9);
        subs = racing = _RacingPayments(audit);
        await subs.create(
          providerId: 'p1',
          tier: 'pro',
          trialEndsAt: trialEndsAt,
        );
      });

      Future<List<Map<String, dynamic>>> linesOf(String adminId) async => [
        for (final l in await lines())
          if (l['actorAdminId'] == adminId) l,
      ];

      test('an expected date sent → paid_until_changed: one change of date, '
          "one line, both the other payment's", () async {
        racing.losses = 1;
        final r = await service().markPaid(
          'p1',
          adminId: 'admin_1',
          months: 1,
          expectedPaidUntil: (value: null),
        );
        expect(r.error, 'paid_until_changed');
        expect(
          (await subs.byProvider('p1'))!.paidUntil,
          trialEndsAt.add(const Duration(days: 30)),
        );
        expect(await linesOf('admin_1'), isEmpty);
        expect(await linesOf('admin_other'), hasLength(1));
      });

      for (final losses in [1, 2]) {
        test('no expected date, $losses lost → recorded once, on top of the '
            "other payments' date, and the line says so", () async {
          racing.losses = losses;
          final r = await service().markPaid(
            'p1',
            adminId: 'admin_1',
            months: 3,
          );
          expect(r.ok, isTrue, reason: '${r.error}');
          final before = trialEndsAt.add(Duration(days: 30 * losses));
          final after = before.add(const Duration(days: 90));
          expect(r.data!['paidUntil'], after.toIso8601String());
          expect((await subs.byProvider('p1'))!.paidUntil, after);
          expect((await linesOf('admin_1')).single['metadata'], {
            'months': 3,
            'paidFrom': before.toIso8601String(),
            'paidUntilBefore': before.toIso8601String(),
            'paidUntilAfter': after.toIso8601String(),
          });
          expect(await linesOf('admin_other'), hasLength(losses));
        });
      }

      test('no expected date, three lost → paid_until_changed after three '
          'attempts, and nothing written by this request', () async {
        racing.losses = 100;
        final r = await service().markPaid('p1', adminId: 'admin_1', months: 3);
        expect(r.error, 'paid_until_changed');
        expect(racing.attempts, 3);
        expect(await linesOf('admin_1'), isEmpty);
        expect(
          (await subs.byProvider('p1'))!.paidUntil,
          trialEndsAt.add(const Duration(days: 90)),
          reason: 'the three other payments, and only them',
        );
      });
    });
  });

  group('legacy /me/subscription bridge', () {
    test(
      'a salon on trial maps to the OLD shape (tier pro, status trial)',
      () async {
        final owner = await registerOwner();
        await service().chooseOffer(owner, 'p1', 'business');
        final legacy = await service().legacySubscriptionFor(owner);
        expect(legacy!.tier, 'pro'); // business maps into the legacy enum
        expect(legacy.status, 'trial');
        expect(legacy.trialDaysLeft, 90);
      },
    );

    test('expired salon → free', () async {
      final owner = await registerOwner();
      await service().chooseOffer(owner, 'p1', 'pro');
      now = now.add(const Duration(days: 100));
      expect((await service().legacySubscriptionFor(owner))!.tier, 'free');
    });

    test('R6: an explicit salonId reflects THAT salon; per-salon clocks '
        'stay independent', () async {
      final owner = await registerOwner();
      await service().chooseOffer(owner, 'p1', 'pro');
      // A second owned salon, offer chosen 0 days ago vs p1's later state.
      await memberships.ensureOwner(
        providerId: 'p2',
        accountId: owner,
        email: 'owner@x.pro',
      );
      now = now.add(const Duration(days: 100)); // p1's trial expires
      await service().chooseOffer(owner, 'p2', 'business');

      // The fallback (scalar p1) reads the EXPIRED salon…
      expect((await service().legacySubscriptionFor(owner))!.tier, 'free');
      // …the explicit selection reads p2's fresh trial.
      final p2 = await service().legacySubscriptionFor(owner, salonId: 'p2');
      expect(p2!.tier, 'pro');
      expect(p2.status, 'trial');
      // A forged selection → null (the route 403s).
      expect(
        await service().legacySubscriptionFor(owner, salonId: 'p_forged'),
        isNull,
      );
    });

    test('no salon → the old account-age derivation', () async {
      // The repo stamps createdAt with the REAL clock — align the service's.
      now = DateTime.now().toUtc();
      final bare = await auth.register(
        businessName: 'Y',
        businessType: 'salon',
        phoneNumber: '+2250500000042',
        email: 'y@x.pro',
        authProvider: 'google',
        googleSub: 'sub-y',
      );
      final legacy = await service().legacySubscriptionFor(bare.provider!.id);
      expect(legacy!.status, 'trial'); // fresh account age
    });
  });

  group('scheduler', () {
    late _RecordingEmail email;
    late _MockPush push;

    SubscriptionScheduler scheduler({bool enforce = false}) =>
        SubscriptionScheduler(
          subs,
          memberships,
          providers,
          email,
          push,
          enforce: enforce,
          rebuild: rebuild,
          validations: validations,
        );

    setUp(() {
      email = _RecordingEmail();
      push = _MockPush();
      when(
        () => push.sendToUser(
          any(),
          title: any(named: 'title'),
          body: any(named: 'body'),
          data: any(named: 'data'),
        ),
      ).thenAnswer((_) async => 1);
    });

    Future<String> liveSalon() async {
      final owner = await registerOwner();
      final salon = await providers.createSalon(
        name: 'Salon X',
        category: 'salon',
        phoneNumber: '+22500',
      );
      final id = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: owner,
        email: 'owner@x.pro',
      );
      // Live through MyWeli's validation (R10: notices only reach validated
      // salons that went live).
      await validatedLive(id);
      await service().chooseOffer(owner, id, 'pro');
      return id;
    }

    test('warnings fire once per kind (J-14 → J-7 → J-1 → grace)', () async {
      await liveSalon();
      now = now.add(const Duration(days: 80)); // 10 days left → J-14 window
      var r = await scheduler().tick(now);
      expect(r.notices, 1);
      expect(email.sent.single.subject, contains('14 jours'));

      // Same day again → idempotent.
      r = await scheduler().tick(now);
      expect(r.notices, 0);

      now = now.add(const Duration(days: 5)); // 5 left → J-7
      expect((await scheduler().tick(now)).notices, 1);
      now = now.add(const Duration(days: 5)); // past end → grace
      expect((await scheduler().tick(now)).notices, 1);
      expect(email.sent.last.subject, contains('grâce'));
    });

    test(
      'enforcement OFF: past grace → warnings only, salon stays live',
      () async {
        final id = await liveSalon();
        now = now.add(const Duration(days: 100)); // way past grace
        final r = await scheduler().tick(now);
        expect(r.unpublished, 0);
        expect((await providers.byId(id))!['status'], 'active');
        expect(
          rebuild.reasons,
          isEmpty,
          reason: 'nothing was unpublished, so nothing needs rebuilding',
        );
      },
    );

    test('enforcement ON: past grace → unpublished (draft) + notice; '
        'idempotent on the next tick', () async {
      final id = await liveSalon();
      now = now.add(const Duration(days: 100));
      final r = await scheduler(enforce: true).tick(now);
      expect(r.unpublished, 1);
      expect((await providers.byId(id))!['status'], 'draft');
      expect(email.sent.last.subject, contains('plus visible'));
      expect(
        rebuild.reasons,
        ['salon.unpublished'],
        reason:
            'the slug left the prebuilt set — without this the stale page '
            'keeps serving a salon that is no longer live',
      );

      final again = await scheduler(enforce: true).tick(now);
      expect(again.unpublished, 0);
      expect(again.notices, 0);
      expect(rebuild.reasons, hasLength(1), reason: 'idempotent tick');
    });

    test('TWO expired salons in one tick → exactly ONE rebuild', () async {
      // Once per tick, not per salon: firing inside the loop would lean on
      // the notifier cooldown to coalesce, semantics this fire must not
      // depend on.
      final a = await liveSalon();
      // A second owner, registered directly: `registerOwner` hardcodes the
      // email and googleSub, and a second call collides with the first.
      final regB = await auth.register(
        businessName: 'Y',
        businessType: 'salon',
        phoneNumber: '+2250500000042',
        email: 'owner2@x.pro',
        authProvider: 'google',
        googleSub: 'sub-own2',
        providerId: 'p2',
      );
      final owner2 = regB.provider!.id;
      final salon2 = await providers.createSalon(
        name: 'Salon Y',
        category: 'salon',
        phoneNumber: '+22501',
      );
      final b = salon2['id'] as String;
      await memberships.ensureOwner(
        providerId: b,
        accountId: owner2,
        email: 'owner2@x.pro',
      );
      await validatedLive(b);
      await service().chooseOffer(owner2, b, 'pro');

      now = now.add(const Duration(days: 100));
      final r = await scheduler(enforce: true).tick(now);
      expect(r.unpublished, 2);
      expect((await providers.byId(a))!['status'], 'draft');
      expect((await providers.byId(b))!['status'], 'draft');
      expect(rebuild.reasons, ['salon.unpublished']);
    });
  });

  group('createIfAbsent (in-memory)', () {
    test('creates when absent; NEVER replaces an existing row', () async {
      final t1 = now.add(const Duration(days: 90));
      final created = await subs.createIfAbsent(
        providerId: 'px',
        tier: 'pro',
        trialEndsAt: t1,
      );
      expect(created.tier, 'pro');
      expect(created.trialEndsAt, t1);
      await subs.update('px', paidUntil: now.add(const Duration(days: 30)));

      // A second writer with different values gets the FIRST row back —
      // tier, clock and paid coverage all intact.
      final again = await subs.createIfAbsent(
        providerId: 'px',
        tier: 'reseau',
        trialEndsAt: now.add(const Duration(days: 400)),
      );
      expect(again.tier, 'pro');
      expect(again.trialEndsAt, t1);
      expect(again.paidUntil, now.add(const Duration(days: 30)));
      final stored = (await subs.byProvider('px'))!;
      expect(stored.tier, 'pro');
      expect(stored.trialEndsAt, t1);
      expect(await subs.all(), hasLength(1));
    });
  });

  /// The companion path (docs/design/pro-companion-path.md §3.1, §8), moved
  /// by B0.18 (docs/design/salon-go-live-approval.md §3.6): a salon's ONE
  /// trial starts when MyWeli VALIDATES it if no offer row exists — no longer
  /// at the owner's request (`publish`), which mints nothing.
  group('the validation starts the trial (B0.18 — was: publish)', () {
    late String owner;

    SalonProvisioningService provisioning() => SalonProvisioningService(
      providers,
      auth,
      memberships,
      subscriptions: service(),
      rebuild: rebuild,
      validations: validations,
      clock: () => now,
    );

    SalonValidationService validation() => SalonValidationService(
      validations,
      providers,
      service(),
      memberships,
      auth,
      InMemoryAuditLogRepository(),
      notice: SalonDecisionNotifier(
        memberships,
        providers,
        PushService(LogPushProvider(), InMemoryDeviceTokenRepository()),
        InMemoryNotificationsRepository(),
        email: _RecordingEmail(),
      ),
      rebuild: rebuild,
      clock: () => now,
    );

    /// The owner's request, then MyWeli's validation.
    Future<AdminResult> validate(String id) async {
      final asked = await provisioning().publish(id);
      expect(asked.accepted, isTrue, reason: '${asked.error} ${asked.data}');
      return validation().approve(id, from: 'pending', adminId: 'admin_1');
    }

    const completeProfile = <String, dynamic>{
      'description': 'desc',
      'address': 'Cocody',
      'commune': 'Cocody',
      'latitude': 5.3,
      'longitude': -4.0,
      'imageUrls': ['a', 'b', 'c'],
      'services': [
        {'id': 's1', 'name': 'A', 'active': true},
        {'id': 's2', 'name': 'B', 'active': true},
        {'id': 's3', 'name': 'C', 'active': true},
      ],
      'availability': {
        'weeklySchedule': {
          '0': [
            {'startTime': '09:00', 'endTime': '18:00'},
          ],
        },
      },
    };

    /// A draft salon owned by [ownerId] — publish-ready unless
    /// [complete] is false.
    Future<String> ownedSalon(
      String ownerId, {
      bool complete = true,
      String email = 'owner@x.pro',
    }) async {
      final salon = await providers.createSalon(
        name: 'Salon X',
        category: 'salon',
        phoneNumber: '+22500',
      );
      final id = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: ownerId,
        email: email,
      );
      if (complete) await providers.updateProfile(id, completeProfile);
      return id;
    }

    setUp(() async {
      owner = await registerOwner();
    });

    test(
      'the REQUEST mints nothing; the validation, days later, starts ONE '
      'trial on pro for 90 days FROM THE VALIDATION, and one rebuild',
      () async {
        final id = await ownedSalon(owner);
        final asked = await provisioning().publish(id);
        expect(asked.accepted, isTrue);
        expect(await subs.byProvider(id), isNull, reason: 'no trial at submit');
        expect(rebuild.reasons, isEmpty, reason: 'no rebuild on a 202');

        now = now.add(const Duration(days: 5)); // the admin decides later
        final r = await validation().approve(
          id,
          from: 'pending',
          adminId: 'admin_1',
        );
        expect(r.ok, isTrue, reason: '${r.error} ${r.data}');
        expect((await providers.byId(id))!['status'], 'active');
        final row = (await subs.byProvider(id))!;
        expect(row.tier, 'pro');
        expect(row.trialEndsAt, now.add(const Duration(days: 90)));
        expect((await service().stateFor(id))!['status'], 'trial');
        expect(rebuild.reasons, ['salon.approved']);
      },
    );

    test('a second validation is refused: no second trial, no second '
        'rebuild', () async {
      final id = await ownedSalon(owner);
      expect((await validate(id)).ok, isTrue);
      final firstEnd = (await subs.byProvider(id))!.trialEndsAt;

      now = now.add(const Duration(days: 10));
      final again = await validation().approve(
        id,
        from: 'pending',
        adminId: 'admin_1',
      );
      expect(again.error, 'validation_not_pending');
      final finish = await validation().approve(
        id,
        from: 'approved',
        adminId: 'admin_1',
      );
      expect(finish.error, 'validation_not_pending');
      expect((await subs.byProvider(id))!.trialEndsAt, firstEnd);
      expect(rebuild.reasons, hasLength(1));
    });

    test('no offer row + INCOMPLETE → incomplete WITHOUT `offer`, and no '
        'trial is minted', () async {
      final id = await ownedSalon(owner, complete: false);
      final r = await provisioning().publish(id);
      expect(r.ok, isFalse);
      expect(r.error, 'incomplete');
      final missing = (r.data! as Map)['missing'] as List;
      expect(missing, containsAll(['profile', 'services', 'photos']));
      expect(
        missing,
        isNot(contains('offer')),
        reason:
            'the app may not send a setup salon anywhere to choose — the '
            'trial starts at the validation, so `offer` is not a missing step',
      );
      expect(
        await subs.byProvider(id),
        isNull,
        reason: 'minting a trial still takes a complete salon',
      );
      expect(rebuild.reasons, isEmpty);
    });

    test('a salon that became INCOMPLETE while waiting → the validation '
        'answers incomplete; no trial, still draft', () async {
      final id = await ownedSalon(owner);
      expect((await provisioning().publish(id)).accepted, isTrue);
      await providers.updateProfile(id, {'imageUrls': <String>[]});

      final r = await validation().approve(
        id,
        from: 'pending',
        adminId: 'admin_1',
      );
      expect(r.error, 'incomplete');
      expect((r.data! as Map)['missing'], ['photos']);
      expect(await subs.byProvider(id), isNull);
      expect((await validations.get(id))!.state, 'pending');
      expect((await providers.byId(id))!['status'], 'draft');
    });

    test('an EXPIRED offer → incomplete [offer] at the request AND at the '
        'validation; never a second trial', () async {
      final id = await ownedSalon(owner);
      await service().chooseOffer(owner, id, 'business');
      final before = (await subs.byProvider(id))!;

      now = now.add(const Duration(days: 100)); // past trial + grace
      final r = await provisioning().publish(id);
      expect(r.ok, isFalse);
      expect(r.error, 'incomplete');
      expect((r.data! as Map)['missing'], ['offer']);

      // A request recorded before the offer lapsed: the admin is told too.
      await validations.submit(id, now);
      final v = await validation().approve(
        id,
        from: 'pending',
        adminId: 'admin_1',
      );
      expect(v.error, 'incomplete');
      expect((v.data! as Map)['missing'], ['offer']);

      final after = (await subs.byProvider(id))!;
      expect(after.tier, 'business');
      expect(after.trialEndsAt, before.trialEndsAt, reason: 'one trial');
      expect((await providers.byId(id))!['status'], 'draft');
      expect(rebuild.reasons, isEmpty);
    });

    test('Q2 « As today »: an offer chosen on the website FIRST starts the '
        'clock then, and the validation keeps it — tier and clock', () async {
      final id = await ownedSalon(owner);
      await service().chooseOffer(owner, id, 'business');
      final chosen = (await subs.byProvider(id))!;

      now = now.add(const Duration(days: 3));
      final r = await validate(id);
      expect(r.ok, isTrue);
      final row = (await subs.byProvider(id))!;
      expect(row.tier, 'business');
      expect(row.trialEndsAt, chosen.trialEndsAt);
    });

    test("a Réseau owner's SECOND salon starts on reseau — derived at the "
        'validation', () async {
      final first = await ownedSalon(owner);
      await service().chooseOffer(owner, first, 'reseau');
      final second = await ownedSalon(owner);

      final r = await validate(second);
      expect(r.ok, isTrue);
      final row = (await subs.byProvider(second))!;
      expect(row.tier, 'reseau');
      expect(row.trialEndsAt, now.add(const Duration(days: 90)));
    });

    test('the Réseau tier is derived when the admin VALIDATES, not when the '
        'owner asked: a Réseau offer that lapsed in between → pro', () async {
      final first = await ownedSalon(owner);
      await service().chooseOffer(owner, first, 'reseau');
      final second = await ownedSalon(owner);
      expect((await provisioning().publish(second)).accepted, isTrue);

      now = now.add(const Duration(days: 100)); // first's offer expired
      final r = await validation().approve(
        second,
        from: 'pending',
        adminId: 'admin_1',
      );
      expect(r.ok, isTrue, reason: '${r.error}');
      expect((await subs.byProvider(second))!.tier, 'pro');
    });

    test('…and a live NON-Réseau offer elsewhere → pro', () async {
      final first = await ownedSalon(owner);
      await service().chooseOffer(owner, first, 'business');
      final second = await ownedSalon(owner);

      await validate(second);
      expect((await subs.byProvider(second))!.tier, 'pro');
    });

    test(
      "…and ANOTHER account's live Réseau → pro (no cross-account read)",
      () async {
        final reg = await auth.register(
          businessName: 'Y',
          businessType: 'salon',
          phoneNumber: '+2250500000042',
          email: 'owner2@x.pro',
          authProvider: 'google',
          googleSub: 'sub-own2',
        );
        final owner2 = reg.provider!.id;
        final theirs = await ownedSalon(owner2, email: 'owner2@x.pro');
        await service().chooseOffer(owner2, theirs, 'reseau');
        final mine = await ownedSalon(owner);

        await validate(mine);
        expect((await subs.byProvider(mine))!.tier, 'pro');
      },
    );

    test('…and a Réseau salon the owner only MANAGES → pro (owned, not '
        'joined)', () async {
      final reg = await auth.register(
        businessName: 'Y',
        businessType: 'salon',
        phoneNumber: '+2250500000042',
        email: 'owner2@x.pro',
        authProvider: 'google',
        googleSub: 'sub-own2',
      );
      final owner2 = reg.provider!.id;
      final theirs = await ownedSalon(owner2, email: 'owner2@x.pro');
      await service().chooseOffer(owner2, theirs, 'reseau');
      final inv = await memberships.invite(
        providerId: theirs,
        email: 'owner@x.pro',
        role: 'manager',
        // The WALL clock: activate refuses an invitation whose window has
        // closed, and it reads real time — this file's `now` is in July.
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
      );
      expect(
        await memberships.activate(inv!.id, owner),
        isNotNull,
        reason:
            'setup: the owner must be an ACTIVE manager of the Réseau '
            'salon, or this test passes whatever _defaultTierFor does',
      );
      final mine = await ownedSalon(owner);

      await validate(mine);
      expect((await subs.byProvider(mine))!.tier, 'pro');
    });

    test("…and a Réseau salon linked ONLY by the account's scalar (a legacy "
        'owner with no membership row there) → reseau', () async {
      // Owned = the scalar link ∪ active owner rows — this pins the scalar
      // half, which every test above reaches through a membership row.
      final sibling = await providers.createSalon(
        name: 'Salon Historique',
        category: 'salon',
        phoneNumber: '+22501',
      );
      final siblingId = sibling['id'] as String;
      final reg = await auth.register(
        businessName: 'Z',
        businessType: 'salon',
        phoneNumber: '+2250500000043',
        email: 'legacy@x.pro',
        authProvider: 'google',
        googleSub: 'sub-legacy',
        providerId: siblingId,
      );
      final legacy = reg.provider!.id;
      await subs.create(
        providerId: siblingId,
        tier: 'reseau',
        trialEndsAt: now.add(const Duration(days: 90)),
      );
      expect(
        await memberships.listForProvider(siblingId),
        isEmpty,
        reason: 'the scalar is the only link',
      );
      final second = await ownedSalon(legacy, email: 'legacy@x.pro');

      final r = await validate(second);
      expect(r.ok, isTrue);
      expect((await subs.byProvider(second))!.tier, 'reseau');
    });

    test('…and a live Réseau salon whose owner row was REVOKED → pro '
        '(active owner rows only)', () async {
      final first = await ownedSalon(owner);
      await service().chooseOffer(owner, first, 'reseau');
      final ownerRow = (await memberships.listForProvider(
        first,
      )).singleWhere((m) => m.role == 'owner');
      await memberships.revoke(ownerRow.id);
      final second = await ownedSalon(owner);

      await validate(second);
      expect((await subs.byProvider(second))!.tier, 'pro');
    });

    test('an ALREADY-ACTIVE salon asking again: answered live, NO trial '
        'minted, no rebuild — the request is not where trials start '
        'any more', () async {
      final id = await ownedSalon(owner);
      await providers.setStatus(id, 'active');

      final r = await provisioning().publish(id);
      expect(r.ok, isTrue);
      expect(r.accepted, isFalse, reason: 'live: the 200, not the 202');
      expect(await subs.byProvider(id), isNull);
      expect((await providers.byId(id))!['status'], 'active');
      expect(rebuild.reasons, isEmpty);
    });

    test('A SUSPENDED salon with no offer row → provider_suspended: no '
        'trial, no request, still suspended, no rebuild', () async {
      // T17: only the audited admin restore lifts a suspension.
      final id = await ownedSalon(owner);
      await providers.setStatus(id, 'suspended');

      final r = await provisioning().publish(id);
      expect(r.ok, isFalse);
      expect(r.error, 'provider_suspended');
      expect(
        await subs.byProvider(id),
        isNull,
        reason: 'a suspended salon writes no billing state',
      );
      expect(await validations.get(id), isNull, reason: 'nor a request');
      expect((await providers.byId(id))!['status'], 'suspended');
      expect(rebuild.reasons, isEmpty);
    });

    test('…and with a LIVE offer → refused too (the pre-companion '
        'un-suspend)', () async {
      final id = await ownedSalon(owner);
      await service().chooseOffer(owner, id, 'pro');
      await providers.setStatus(id, 'suspended');

      final r = await provisioning().publish(id);
      expect(r.error, 'provider_suspended');
      expect((await providers.byId(id))!['status'], 'suspended');
      expect(rebuild.reasons, isEmpty);
    });

    test('THE DEMO SALON: its lock answers BEFORE anything — no request, no '
        'row, still draft, no rebuild', () async {
      // T69: the demo salon can never be pending, so the validation never
      // meets it — which is why the validation needs no lock of its own.
      final id = await ownedSalon('acc-demo', email: kDemoProviderEmail);
      expect(await subs.byProvider(id), isNull);

      final r = await provisioning().publish(id);
      expect(r.ok, isFalse);
      expect(r.error, 'demo_account_locked');
      expect(await validations.get(id), isNull, reason: 'never pending');
      expect(await subs.byProvider(id), isNull, reason: 'no trial minted');
      expect((await providers.byId(id))!['status'], 'draft');
      expect(rebuild.reasons, isEmpty);
    });

    test('insert-if-absent under a race: a web choice that lands between '
        "the validation's read and its insert keeps its tier", () async {
      final racing = _RacingSubscriptions();
      subs = racing;
      final id = await ownedSalon(owner);
      racing.racer = (
        tier: 'business',
        trialEndsAt: now.add(const Duration(days: 90)),
      );

      final r = await validate(id);
      expect(r.ok, isTrue, reason: '${r.error}');
      expect((await subs.byProvider(id))!.tier, 'business');
    });

    test('…and the row that won is RE-CHECKED: a non-live winner keeps the '
        'salon draft — validated, « Validation à terminer »', () async {
      // Not reachable through today's writers (a new row is always a fresh
      // trial) — which is exactly why the re-check needs its own test: a
      // validation that assumed its insert won would go live on a row it
      // never wrote.
      final racing = _RacingSubscriptions();
      subs = racing;
      final id = await ownedSalon(owner);
      racing.racer = (
        tier: 'pro',
        trialEndsAt: now.subtract(const Duration(days: 30)),
      );

      final r = await validate(id);
      expect(r.ok, isFalse);
      expect((r.data! as Map)['missing'], ['offer']);
      expect((await providers.byId(id))!['status'], 'draft');
      final v = (await validations.get(id))!;
      expect(v.state, 'approved');
      expect(v.wentLive, isFalse);
      expect(rebuild.reasons, isEmpty);
    });
  });

  /// T69 (docs/design/pro-companion-path.md §3.2): the demo credential is
  /// public and the web dashboard accepts it.
  group('THE DEMO SALON CANNOT CHOOSE OR SWITCH ITS OFFER', () {
    Future<String> demoSalon() async {
      final salon = await providers.createSalon(
        name: 'Salon Démo MyWeli',
        category: 'salon',
        phoneNumber: '+2250700000100',
      );
      final id = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: 'acc-demo',
        email: kDemoProviderEmail,
      );
      return id;
    }

    test('a first choice → demo_account_locked, no row written', () async {
      final id = await demoSalon();
      final r = await service().chooseOffer('acc-demo', id, 'reseau');
      expect(r.ok, isFalse);
      expect(r.error, 'demo_account_locked');
      expect(await subs.byProvider(id), isNull);
    });

    test('a switch → demo_account_locked, the tier stays', () async {
      final id = await demoSalon();
      await subs.create(
        providerId: id,
        tier: 'pro',
        trialEndsAt: now.add(const Duration(days: 90)),
      );
      final r = await service().chooseOffer('acc-demo', id, 'reseau');
      expect(r.error, 'demo_account_locked');
      expect((await subs.byProvider(id))!.tier, 'pro');
    });

    test('the capability check still answers first for a stranger', () async {
      final id = await demoSalon();
      final r = await service().chooseOffer('ghost', id, 'pro');
      expect(r.error, 'forbidden');
    });

    test('an ordinary owner is not caught by the lock', () async {
      final owner = await registerOwner();
      final r = await service().chooseOffer(owner, 'p1', 'reseau');
      expect(r.ok, isTrue);
    });
  });
}

/// Simulates another request (a web choice) inserting the row between the
/// validation's `stateFor` read and its `createIfAbsent` — the window the
/// insert-if-absent write exists for.
class _RacingSubscriptions extends InMemorySalonSubscriptionRepository {
  ({String tier, DateTime trialEndsAt})? racer;

  @override
  Future<SalonSubscriptionRow> createIfAbsent({
    required String providerId,
    required String tier,
    required DateTime trialEndsAt,
  }) async {
    final r = racer;
    if (r != null) {
      await create(
        providerId: providerId,
        tier: r.tier,
        trialEndsAt: r.trialEndsAt,
      );
    }
    return super.createIfAbsent(
      providerId: providerId,
      tier: tier,
      trialEndsAt: trialEndsAt,
    );
  }
}

/// Another admin's payment of one month lands between a payment's read and
/// its write, [losses] times.
class _RacingPayments extends InMemorySalonSubscriptionRepository {
  _RacingPayments(InMemoryAuditLogRepository audit) : super(audit: audit);

  int losses = 0;
  int attempts = 0;

  @override
  Future<SalonSubscriptionRow?> recordPayment(
    String providerId, {
    required DateTime? readPaidUntil,
    required DateTime paidUntil,
    required AuditEntry audit,
  }) async {
    attempts++;
    if (losses > 0) {
      losses--;
      final row = (await byProvider(providerId))!;
      await super.recordPayment(
        providerId,
        readPaidUntil: row.paidUntil,
        paidUntil: (row.paidUntil ?? row.trialEndsAt).add(
          const Duration(days: 30),
        ),
        audit: (
          actorAdminId: 'admin_other',
          action: 'subscription.paid',
          targetType: 'provider',
          targetId: providerId,
          reason: null,
          metadata: const {'months': 1},
        ),
      );
    }
    return super.recordPayment(
      providerId,
      readPaidUntil: readPaidUntil,
      paidUntil: paidUntil,
      audit: audit,
    );
  }
}

/// A salon store whose status change fails while [fails] is set.
class _BrokenStatusSwap extends InMemoryProvidersRepository {
  bool fails = false;

  @override
  Future<Map<String, dynamic>?> compareAndSetStatus(
    String providerId, {
    required String from,
    required String to,
  }) async {
    if (fails) throw StateError('the store is down');
    return super.compareAndSetStatus(providerId, from: from, to: to);
  }
}
