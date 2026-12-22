import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_salon_offer.dart';
import 'package:myweli/providers/admin/admin_payment_outcome.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';

import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';

/// « Marquer payé », on the store's side
/// (docs/design/admin-salon-page-offer-payment.md §2.7, §2.10, §5.2): one
/// awaited call, whose outcome says everything the dialog and the bar need.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const id = SalonId('provider_9');
  const other = SalonId('provider_1');
  const salonPath = '/admin/providers/provider_9';
  const viewPath = '/admin/salons/provider_9/validation';
  const paidPath = '$salonPath/subscription/paid';
  const july = '2027-07-30T00:00:00.000Z';

  late FakeAdminServer server;
  late ConsoleProviders c;
  late AdminProviderDetailProvider p;

  void serve(Object? offer, {bool noOwner = false}) =>
      server.detail['provider_9'] = jsonResponse(
        salonPageValidationJson(offer: offer, noOwner: noOwner),
      );

  void salonIs(String status) =>
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'status': status,
        'recentAppointments': <Object>[],
      });

  http.Response refusal(String code, [int status = 409]) =>
      jsonResponse({'error': code}, status);

  setUp(() async {
    server = FakeAdminServer();
    salonIs('active');
    server.providerDetail['provider_1'] = jsonResponse({
      ...suspendedSalonRow(id: 'provider_1'),
      'name': 'Autre salon',
      'recentAppointments': <Object>[],
    });
    serve(paidOfferJson());
    c = ConsoleProviders(server, await signedInStore());
    p = c.providerDetail;
    await c.auth.restore();
    await p.load(id);
    await pumpEventQueue();
    expect(p.paymentBlock, isNull, reason: 'the scenario');
    server.requests.clear();
  });

  Future<AdminPaymentOutcome> pay({int months = 1, String? note}) =>
      p.markPaid(id, months: months, note: note);

  /// Nothing answers the payment; the rest does.
  void dropPayment() => server.unreachable.add(paidPath);

  /// A payment that got no answer, and whose date read the same: in doubt.
  Future<void> leaveDoubt() async {
    dropPayment();
    expect(await pay(), isA<PaymentNotSeen>());
    server.unreachable.clear();
    server.requests.clear();
  }

  group('recorded (step 6)', () {
    test('the date held is sent as the server wrote it', () async {
      // Neither is what a DateTime of the same instant writes: its offset, or
      // in a browser its microseconds, would be another string.
      for (final date in [kMicrosecondDate, '2027-06-30T18:45:12+00:00']) {
        serve(paidOfferJson(paidUntil: date));
        await p.load(id);
        await pumpEventQueue();
        await pay(months: 6, note: 'Wave');
        expect(server.paidBodies.last, {
          'months': 6,
          'reason': 'Wave',
          'expectedPaidUntil': date,
        });
        await pumpEventQueue();
      }
    });

    test('the answer is the offer, and never enters the salon', () async {
      server.paid = jsonResponse(paidOfferJson(paidUntil: july));
      final before = p.provider;
      server.hold(salonPath, Completer<void>().future);
      server.hold(viewPath, Completer<void>().future);
      final outcome = await pay() as PaymentRecorded;
      expect(outcome.closesDialog, isTrue);
      expect(outcome.salon, AdminPaidSalon.online);
      expect(outcome.offer.paidUntilRaw, july);
      expect(p.offer, outcome.offer);
      expect(p.provider, before, reason: 'its status is still the salon’s');
      expect(p.provider!['status'], 'active');
      expect(p.offerInDoubt, isNull);
      expect(p.acting, isNull);
    });

    test('both reads and the count are asked again', () async {
      await pay();
      await pumpEventQueue();
      expect(server.requests.map((r) => r.url.path), [
        paidPath,
        ...{'/admin/salon-validations', salonPath, viewPath},
      ]);
    });

    test('a second read that left before the payment does not bring the old '
        'date back', () async {
      server.paid = jsonResponse(paidOfferJson(paidUntil: july));
      final early = Completer<void>();
      final late = Completer<void>();
      server.hold(viewPath, early.future);
      unawaited(p.retryView());
      await pumpEventQueue();
      server.hold(viewPath, late.future);
      await pay();
      early.complete();
      await pumpEventQueue();
      expect(p.offer!.paidUntilRaw, july);
      expect(p.viewBusy, isTrue, reason: 'the later read is out');
      serve(paidOfferJson(paidUntil: july));
      late.complete();
      await pumpEventQueue();
      expect(p.offer!.paidUntilRaw, july);
      expect(p.viewBusy, isFalse);
    });

    test('back online, or not online', () async {
      salonIs('draft');
      serve(unpublishedOfferJson());
      await p.load(id);
      await pumpEventQueue();
      expect((await pay() as PaymentRecorded).salon, AdminPaidSalon.backOnline);
      await p.load(id);
      await pumpEventQueue();
      server.paid = jsonResponse(paidUnpublishedOfferJson());
      expect((await pay() as PaymentRecorded).salon, AdminPaidSalon.offline);
    });
  });

  group('the date had changed (step 7), nothing in doubt', () {
    setUp(() => server.paid = refusal('paid_until_changed'));

    test('the new date is read inside the same call', () async {
      final read = Completer<void>();
      server.hold(viewPath, read.future);
      serve(paidOfferJson(paidUntil: july));
      var done = false;
      final call = pay().whenComplete(() => done = true);
      await pumpEventQueue();
      expect(done, isFalse);
      expect(p.acting, AdminSalonAction.pay);
      expect(p.paymentUnconfirmed, isFalse, reason: 'it was answered');
      read.complete();
      final outcome = await call;
      expect(outcome, isA<PaymentDateChanged>());
      expect(outcome.closesDialog, isFalse);
      expect(p.offer!.paidUntilRaw, july);
      expect(p.offerInDoubt, isNull);

      // Confirming again sends the date then shown.
      await pay();
      expect(server.paidBodies.last['expectedPaidUntil'], july);
    });

    test('the read fails: the old offer stays, its date in doubt — and that '
        'is no payment in doubt', () async {
      server.unreachable.add(viewPath);
      for (var i = 0; i < 2; i++) {
        final outcome = await pay() as PaymentDateUnread;
        expect(outcome.inDoubt, isFalse);
        expect(outcome.closesDialog, isFalse);
        expect(p.offerInDoubt!.cause, OfferDoubtCause.unreadDate);
      }
      expect(p.offer!.paidUntilRaw, '2027-06-30T00:00:00.000Z');
      server.unreachable.clear();
      serve(paidOfferJson(paidUntil: july));
      await p.retryView();
      expect(p.offerInDoubt, isNull);
    });

    test('the offer can no longer be paid: closes on that state', () async {
      serve(null, noOwner: true);
      final outcome = await pay() as PaymentNotPayable;
      expect(outcome.block, AdminPaymentBlock.noOfferNoOwner);
      expect(outcome.inDoubt, isFalse);
      expect(outcome.closesDialog, isTrue);
    });
  });

  group('no answer (step 8)', () {
    setUp(dropPayment);

    test('the date is read again in the same call, and the store says it '
        'meanwhile', () async {
      final read = Completer<void>();
      server.hold(viewPath, read.future);
      final call = pay();
      await pumpEventQueue();
      expect(p.paymentUnconfirmed, isTrue);
      expect(p.offerInDoubt!.readSame, isFalse);
      expect(p.acting, AdminSalonAction.pay);
      read.complete();
      expect(await call, isA<PaymentNotSeen>());
      expect(p.paymentUnconfirmed, isFalse);
      expect(p.acting, isNull);
    });

    test('another date: a payment was recorded; the dialog closes', () async {
      serve(paidOfferJson(paidUntil: july));
      final outcome = await pay() as PaymentFoundRecorded;
      expect(outcome.closesDialog, isTrue);
      expect(outcome.paidUntil, DateTime.parse(july));
      expect(p.offerInDoubt, isNull);
      await pumpEventQueue();
      expect(server.to(salonPath), hasLength(1), reason: 'maybe back online');
    });

    test('the same date: the dialog stays, the doubt too', () async {
      final outcome = await pay();
      expect(outcome, isA<PaymentNotSeen>());
      expect(outcome.closesDialog, isFalse);
      expect(p.offerInDoubt!.paidUntil, '2027-06-30T00:00:00.000Z');
      expect(p.offerInDoubt!.readSame, isTrue);
    });

    test('the read fails too: the dialog stays, the doubt too', () async {
      server.unreachable.add(viewPath);
      final outcome = await pay();
      expect(outcome, isA<PaymentUnanswered>());
      expect(outcome.closesDialog, isFalse);
      expect(p.offerInDoubt!.readSame, isFalse);
    });

    test('the offer can no longer be paid: closes, still in doubt', () async {
      serve(paidOfferJson(), noOwner: true);
      final outcome = await pay() as PaymentNotPayable;
      expect(outcome.block, AdminPaymentBlock.noOwner);
      expect(outcome.inDoubt, isTrue);
    });

    test('a 500 and an unreadable 200 are no answer either', () async {
      server.unreachable.clear();
      for (final answer in [
        refusal('internal_error', 500),
        http.Response('', 200),
      ]) {
        server.paid = answer;
        expect(await pay(), isA<PaymentNotSeen>());
      }
    });
  });

  group('a payment in doubt', () {
    setUp(leaveDoubt);

    test('then a refusal of the date, also from a dialog opened since: it '
        'was recorded, never « nothing was »', () async {
      server.paid = refusal('paid_until_changed');
      serve(paidOfferJson(paidUntil: july));
      expect(await pay(), isA<PaymentFoundRecorded>());
      expect(p.offerInDoubt, isNull);
    });

    test('then a refusal whose new date cannot be read: still that payment, '
        'and no longer « the same date »', () async {
      server
        ..paid = refusal('paid_until_changed')
        ..unreachable.add(viewPath);
      expect((await pay() as PaymentDateUnread).inDoubt, isTrue);
      expect(p.offerInDoubt!.cause, OfferDoubtCause.lostPayment);
      expect(p.offerInDoubt!.readSame, isFalse);
    });

    test('a read with the same date keeps it, a failed one leaves it, '
        'another date ends it', () async {
      final read = Completer<void>();
      server.hold(viewPath, read.future);
      final again = p.retryView();
      expect(p.viewBusy, isTrue);
      expect(p.viewRead, AdminSalonViewRead.loaded, reason: 'no skeleton');
      read.complete();
      await again;
      expect(p.viewBusy, isFalse);
      expect(p.offerInDoubt, isNotNull);

      server.unreachable.add(viewPath);
      await p.retryView();
      expect(p.offerInDoubt, isNotNull);
      expect(p.viewBusy, isFalse);

      server.unreachable.clear();
      serve(paidOfferJson(paidUntil: july));
      await p.retryView();
      expect(p.offerInDoubt, isNull);
    });

    test('a recorded payment ends it', () async {
      await pay();
      expect(p.offerInDoubt, isNull);
    });

    test('another refusal leaves it', () async {
      server.paid = refusal('note_too_long', 400);
      await pay();
      expect(p.offerInDoubt, isNotNull);
    });

    test('another salon ends it', () async {
      await p.load(other);
      expect(p.offerInDoubt, isNull);
    });

    test('and so does the session’s end', () async {
      p.clear();
      expect(p.offerInDoubt, isNull);
    });
  });

  group('refused (steps 9 and 10)', () {
    for (final (code, status) in [
      ('invalid_input', 400),
      ('invalid_body', 400),
      ('note_too_long', 400),
      ('forbidden', 403),
    ]) {
      test('$code: the dialog says it; nothing is read again', () async {
        server.paid = refusal(code, status);
        final outcome = await pay() as PaymentRefused;
        expect((outcome.code, outcome.closesDialog), (code, false));
        expect(p.offerInDoubt, isNull);
        await pumpEventQueue();
        expect(server.requests, hasLength(1));
      });
    }

    test('no offer after all: closes; the offer goes, both reads '
        'again', () async {
      server
        ..paid = refusal('no_offer')
        ..unreachable.addAll([salonPath, viewPath]);
      final outcome = await pay();
      expect(outcome, isA<PaymentNoOffer>());
      expect(outcome.closesDialog, isTrue);
      await pumpEventQueue();
      expect(p.offer, isNull);
      expect(p.paymentBlock, AdminPaymentBlock.noOffer);
      expect(server.to(salonPath), hasLength(1));
      expect(server.to(viewPath), hasLength(1));
    });

    test('the salon is gone: closes; it is let go of, whatever the read '
        'after says', () async {
      server
        ..paid = refusal('not_found', 404)
        ..unreachable.addAll([salonPath, viewPath]);
      final outcome = await pay();
      expect(outcome, isA<PaymentSalonGone>());
      expect(outcome.closesDialog, isTrue);
      expect((p.provider, p.offer, p.owner), (null, null, null));
      expect(p.errorCode, 'not_found');
      await pumpEventQueue();
      expect(p.errorCode, 'not_found');
      expect(server.to(salonPath), hasLength(1));
    });
  });

  group('what cannot be paid sends nothing', () {
    final cases = <(String, AdminPaymentBlock, void Function())>[
      ('no offer', AdminPaymentBlock.noOffer, () => serve(null)),
      (
        'no offer and no owner',
        AdminPaymentBlock.noOfferNoOwner,
        () => serve(null, noOwner: true),
      ),
      (
        'an older server',
        AdminPaymentBlock.olderServer,
        () => serve(olderServerOfferJson()),
      ),
      (
        'an unknown status',
        AdminPaymentBlock.unreadable,
        () => serve(unknownStatusOfferJson()),
      ),
      (
        'no owner',
        AdminPaymentBlock.noOwner,
        () => serve(paidOfferJson(), noOwner: true),
      ),
      (
        'the stores’ review account',
        AdminPaymentBlock.reviewAccount,
        () => server.detail['provider_9'] = jsonResponse(
          salonPageValidationJson(owner: {'reviewAccount': true}),
        ),
      ),
      (
        'a server without the route',
        AdminPaymentBlock.olderServer,
        () => server.detail['provider_9'] = routeNotFound(),
      ),
      (
        'a failed read',
        AdminPaymentBlock.readFailed,
        () => server.unreachable.add(viewPath),
      ),
    ];
    for (final (what, block, script) in cases) {
      test(what, () async {
        script();
        p.clear();
        await p.load(id);
        await pumpEventQueue();
        expect(p.paymentBlock, block);
        final outcome = await pay() as PaymentNotPayable;
        expect((outcome.block, outcome.inDoubt), (block, false));
        expect(server.paidBodies, isEmpty);
      });
    }

    test('while the offer is being read', () async {
      p.clear();
      expect(p.paymentBlock, AdminPaymentBlock.reading);
      server.hold(viewPath, Completer<void>().future);
      unawaited(p.load(id));
      expect(p.paymentBlock, AdminPaymentBlock.reading);
    });

    test('any other state of an offer can be paid', () async {
      for (final offer in [
        trialOfferJson(),
        paidOfferJson(),
        graceOfferJson(),
        expiredOfferJson(),
        unpublishedOfferJson(),
        paidUnpublishedOfferJson(),
      ]) {
        serve(offer);
        await p.retryView();
        expect(p.paymentBlock, isNull, reason: '$offer');
      }
    });
  });

  group('the salon was left while the payment was out', () {
    for (final (what, script, result) in [
      ('recorded', () {}, AdminPaymentResult.recorded),
      (
        'refused',
        () => server.paid = refusal('paid_until_changed'),
        AdminPaymentResult.refused,
      ),
      ('no answer', dropPayment, AdminPaymentResult.unanswered),
      (
        'gone',
        () => server.paid = refusal('not_found', 404),
        AdminPaymentResult.refused,
      ),
    ]) {
      test('$what: said, and written nowhere', () async {
        script();
        final out = Completer<void>();
        server.hold(paidPath, out.future);
        final call = pay();
        await pumpEventQueue();
        await p.load(other);
        await pumpEventQueue();
        expect(p.acting, isNull, reason: 'the other salon’s bar');
        final (salon, offer) = (p.provider, p.offer);
        server.requests.clear();
        out.complete();
        expect((await call).whenLeft, result);
        await pumpEventQueue();
        expect(p.id, other);
        expect(p.provider, same(salon));
        expect(p.offer, same(offer));
        expect(p.offerInDoubt, isNull);
        expect(p.errorCode, isNull);
        expect(
          server.requests.where(
            (r) => r.url.path != '/admin/salon-validations',
          ),
          isEmpty,
          reason: 'no read of a salon nobody looks at',
        );
      });
    }

    for (final (code, status) in [
      ('paid_until_changed', 409),
      ('forbidden', 403),
    ]) {
      test('$code, with an earlier payment in doubt: that one may have been '
          'recorded, so it is « no answer »', () async {
        await leaveDoubt();
        server.paid = refusal(code, status);
        final out = Completer<void>();
        server.hold(paidPath, out.future);
        final call = pay();
        await pumpEventQueue();
        await p.load(other);
        out.complete();
        expect((await call).whenLeft, AdminPaymentResult.unanswered);
      });
    }

    test('the same, left during the read after the refusal', () async {
      await leaveDoubt();
      server.paid = refusal('paid_until_changed');
      final read = Completer<void>();
      server.hold(viewPath, read.future);
      final call = pay();
      await pumpEventQueue();
      await p.load(other);
      read.complete();
      expect((await call).whenLeft, AdminPaymentResult.unanswered);
    });

    /// A payment out on [id], and its page opened again after [other]'s.
    Future<(Future<AdminPaymentOutcome>, Completer<void>)> leaveAndComeBack({
      Future<void> Function()? meanwhile,
    }) async {
      final out = Completer<void>();
      server.hold(paidPath, out.future);
      final call = pay();
      await pumpEventQueue();
      await (meanwhile?.call() ?? p.load(other));
      await pumpEventQueue();
      expect(p.acting, isNull, reason: 'the other salon’s bar');
      await p.load(id);
      await pumpEventQueue();
      expect(p.paymentBlock, isNull, reason: 'the scenario');
      return (call, out);
    }

    test('and opened again: its bar is busy until that payment ends, and a '
        'second one sends nothing', () async {
      final (call, out) = await leaveAndComeBack();
      expect(p.acting, AdminSalonAction.pay);
      final second = await pay();
      expect(second.whenLeft, AdminPaymentResult.unanswered);
      expect(second, isNot(isA<PaymentDateChanged>()));
      expect(server.paidBodies, hasLength(1));

      server.paid = jsonResponse(paidOfferJson(paidUntil: july));
      serve(paidOfferJson(paidUntil: july));
      var told = 0;
      p.addListener(() => told++);
      out.complete();
      expect(await call, isA<PaymentRecorded>());
      expect(p.acting, isNull);
      expect(told, greaterThan(0));
      expect(p.offer!.paidUntilRaw, july);
    });

    test('and opened again, then lost: in doubt, and « la date est relue » '
        'is not left behind for the next payment', () async {
      final (call, out) = await leaveAndComeBack();
      dropPayment();
      out.complete();
      expect(await call, isA<PaymentNotSeen>());
      expect(p.offerInDoubt!.cause, OfferDoubtCause.lostPayment);
      expect(p.paymentUnconfirmed, isFalse);
      expect(p.acting, isNull);

      server.unreachable.clear();
      final next = Completer<void>();
      server.hold(paidPath, next.future);
      final again = pay();
      await pumpEventQueue();
      expect(p.paymentUnconfirmed, isFalse);
      next.complete();
      await again;
    });

    test('and opened again in the next session: busy too, and its date is '
        'read again once the payment ends', () async {
      final (call, out) = await leaveAndComeBack(
        meanwhile: () async {
          await c.auth.logout();
          await c.auth.login('admin@example.com', 'x');
        },
      );
      expect(p.acting, AdminSalonAction.pay);
      serve(paidOfferJson(paidUntil: july));
      out.complete();
      expect(await call, isA<PaymentSessionEnded>());
      await pumpEventQueue();
      expect(p.acting, isNull);
      expect(p.latePayment, (id: id, result: AdminPaymentResult.recorded));
      expect(p.offer!.paidUntilRaw, july);
    });

    test('left during the read after it: no answer, and no doubt on the '
        'other salon', () async {
      dropPayment();
      final read = Completer<void>();
      server.hold(viewPath, read.future);
      final call = pay();
      await pumpEventQueue();
      await p.load(other);
      expect(p.paymentUnconfirmed, isFalse);
      read.complete();
      expect((await call).whenLeft, AdminPaymentResult.unanswered);
      expect(p.offerInDoubt, isNull);
    });
  });

  group('the session ended while the payment was out', () {
    for (final (what, script, result) in [
      ('recorded', () {}, AdminPaymentResult.recorded),
      (
        'refused',
        () => server.paid = refusal('forbidden', 403),
        AdminPaymentResult.refused,
      ),
      ('no answer', dropPayment, AdminPaymentResult.unanswered),
    ]) {
      test('$what: one notice, for that salon, told once', () async {
        script();
        final out = Completer<void>();
        server.hold(paidPath, out.future);
        final call = pay();
        await pumpEventQueue();
        server.requests.clear();
        await c.auth.logout();
        server.requests.clear();
        out.complete();
        expect(await call, isA<PaymentSessionEnded>());
        await pumpEventQueue();
        expect(p.latePayment, (id: id, result: result));
        expect((p.id, p.provider, p.offer), (null, null, null));
        expect(p.offerInDoubt, isNull);
        expect(server.requests, isEmpty, reason: 'nothing for a session over');

        p.clear();
        expect(p.latePayment, isNotNull, reason: 'the one thing kept');
        expect(p.takeLatePayment(other), isNull);
        expect(p.takeLatePayment(id), result);
        expect(p.takeLatePayment(id), isNull);
      });
    }

    test('refused with an earlier payment in doubt: no answer, never « not '
        'recorded »', () async {
      await leaveDoubt();
      server.paid = refusal('paid_until_changed');
      final out = Completer<void>();
      server.hold(paidPath, out.future);
      final call = pay();
      await pumpEventQueue();
      await c.auth.logout();
      out.complete();
      await call;
      expect(p.latePayment, (id: id, result: AdminPaymentResult.unanswered));
    });

    test('the payment’s own 401 ends it: refused, and said on coming '
        'back', () async {
      server.respond = (r) =>
          r.url.path == paidPath || r.url.path == '/admin/auth/refresh'
          ? jsonResponse({'error': 'unauthorized'}, 401)
          : null;
      expect(await pay(), isA<PaymentSessionEnded>());
      await pumpEventQueue();
      expect(c.auth.sessionExpired, isTrue, reason: 'the scenario');
      expect(p.id, isNull);
      expect(p.latePayment, (id: id, result: AdminPaymentResult.refused));
    });

    test('CONTROL: a 401 with the session alive is a refusal in the '
        'dialog', () async {
      server.respond = (r) => switch (r.url.path) {
        paidPath => jsonResponse({'error': 'unauthorized'}, 401),
        '/admin/auth/refresh' => http.Response(
          jsonEncode({'accessToken': 'a2', 'refreshToken': 'r2'}),
          200,
        ),
        _ => null,
      };
      expect((await pay() as PaymentRefused).code, 'unauthorized');
      expect(p.latePayment, isNull);
    });

    test('a store disposed with its payment out tells nobody', () async {
      final out = Completer<void>();
      server.hold(paidPath, out.future);
      final gone = AdminProviderDetailProvider(service: c.service);
      await gone.load(id);
      await pumpEventQueue();
      final call = gone.markPaid(id, months: 1);
      await pumpEventQueue();
      gone.dispose();
      out.complete();
      expect(await call, isA<PaymentSessionEnded>());
    });
  });
}
