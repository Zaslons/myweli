import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validation_detail_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validations_screen.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/fonts.dart';

/// The way between a salon's page and its request's
/// (docs/design/admin-salon-page-offer-payment.md §2.4, §5.2 « Navigation »,
/// §8 « Console » items 4 and 9): each opens the other over itself, or goes
/// back to it when it is the page underneath; the page left reads itself
/// again; a decision goes back to the salon's page it was taken over.
void main() {
  setUpAll(loadRealFonts);

  const queue = '/admin/salon-validations';
  const salons = '/admin/providers';
  String request(String id) => '$queue/$id';
  String salon(String id) => '$salons/$id';
  String view(String id) => '/admin/salons/$id/validation';

  late FakeAdminServer server;

  /// Two salons of one owner: `provider_1`, « Salon A », and `provider_2`,
  /// « Salon B ».
  setUp(() {
    server = FakeAdminServer();
    for (final (id, name, other, otherName) in [
      ('provider_1', 'Salon A', 'provider_2', 'Salon B'),
      ('provider_2', 'Salon B', 'provider_1', 'Salon A'),
    ]) {
      server.detail[id] = jsonResponse(
        detailJson(
          id: id,
          name: name,
          owner: {
            'otherSalons': [
              {'id': other, 'name': otherName, 'status': 'draft'},
            ],
          },
        ),
      );
      server.providerDetail[id] = jsonResponse({
        ...suspendedSalonRow(id: id),
        'name': name,
        'status': 'draft',
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      });
    }
  });

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// The one under « Statut du salon »: the decision bar comes after it.
  Finder toSalon() => find.text('Ouvrir la fiche du salon').first;
  Finder toRequest() => find.text('Ouvrir la demande');
  Finder back() => find.byTooltip('Retour');

  Future<void> open(WidgetTester t, String base, [String? over]) async {
    await pumpConsole(t, server, location: base);
    if (over == null) return;
    unawaited(GoRouter.of(t.element(find.byType(Navigator).first)).push(over));
    await t.pumpAndSettle();
  }

  group('« Ouvrir la demande »', () {
    testWidgets('opens the request over the salon’s page', (t) async {
      await open(t, salons, salon('provider_1'));
      await press(t, toRequest());
      expect(openPages(t), [
        salons,
        salon('provider_1'),
        request('provider_1'),
      ]);
    });

    testWidgets('goes back to it when it is underneath, and it reads itself '
        'again', (t) async {
      await open(t, queue, request('provider_1'));
      await press(t, toSalon());
      expect(openPages(t), [queue, request('provider_1'), salon('provider_1')]);
      server.requests.clear();
      await press(t, toRequest());
      expect(openPages(t), [queue, request('provider_1')]);
      expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);
      expect(
        [for (final r in server.requests) r.url.path],
        [view('provider_1')],
        reason: 'the request’s one read, and none for the page left',
      );
    });

    testWidgets('…also when it is the first page of the console (the admin '
        'e-mail’s link)', (t) async {
      await open(t, request('provider_1'));
      await press(t, toSalon());
      await press(t, toRequest());
      expect(openPages(t), [request('provider_1')]);
    });
  });

  group('« Ouvrir la fiche du salon »', () {
    testWidgets('goes back to the salon’s page when it is underneath, and it '
        'reads itself again', (t) async {
      await open(t, salons, salon('provider_1'));
      await press(t, toRequest());
      server.requests.clear();
      await press(t, toSalon());
      expect(openPages(t), [salons, salon('provider_1')]);
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
      expect(
        {for (final r in server.requests) r.url.path},
        {salon('provider_1'), view('provider_1')},
      );
      expect(server.requests, hasLength(2));
    });

    testWidgets('the decision bar’s own does the same', (t) async {
      server.detail['provider_1'] = jsonResponse(
        detailJson(name: 'Salon A', salonStatus: 'suspended'),
      );
      await open(t, salons, salon('provider_1'));
      await press(t, toRequest());
      expect(find.text('Ouvrir la fiche du salon'), findsNWidgets(2));
      await press(t, find.text('Ouvrir la fiche du salon').last);
      expect(openPages(t), [salons, salon('provider_1')]);
    });

    testWidgets('an id written encoded or not is the same page', (t) async {
      // The Salons list writes it as it is; these links encode it.
      const id = 'salon+1';
      server.detail[id] = server.detail['provider_1']!;
      server.providerDetail[id] = server.providerDetail['provider_1']!;
      await open(t, salons, salon(id));
      await press(t, toRequest());
      expect(openPages(t), hasLength(3));
      await press(t, toSalon());
      expect(openPages(t), hasLength(2));
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
    });
  });

  testWidgets('request A, salon B, request B: « Retour » twice draws request '
      'A, not its skeleton', (t) async {
    await open(t, queue, request('provider_1'));
    await press(t, find.text('Salon B'));
    await press(t, toRequest());
    expect(openPages(t), [
      queue,
      request('provider_1'),
      salon('provider_2'),
      request('provider_2'),
    ]);
    await t.tap(back());
    await t.pumpAndSettle();
    expect(openPages(t), hasLength(3));
    expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
    await t.tap(back());
    // Frames, not a settled page: a skeleton with no end never settles.
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(openPages(t), [queue, request('provider_1')]);
    expect(find.byType(SkeletonDetail), findsNothing);
    expect(find.text('Salon A'), findsOneWidget, reason: 'its first card');
    expect(find.text('Salon B'), findsOneWidget, reason: 'the other salon');
  });

  group('a decision', () {
    Future<void> refuse(WidgetTester t) async {
      await press(t, find.text('Refuser'));
      await press(t, find.text('Photos insuffisantes'));
      await press(t, find.widgetWithText(TextButton, 'Refuser'));
    }

    for (final (name, decide, said) in [
      (
        '« Valider la mise en ligne »',
        (WidgetTester t) => press(t, find.text('Valider la mise en ligne')),
        'Salon validé : il est en ligne.',
      ),
      ('« Refuser »', refuse, 'Mise en ligne refusée'),
    ]) {
      testWidgets('$name over the salon’s page goes back to it, which reads '
          'itself again and shows the bar', (t) async {
        await open(t, salons, salon('provider_1'));
        await press(t, toRequest());
        server.requests.clear();
        await decide(t);
        expect(openPages(t), [salons, salon('provider_1')]);
        expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
        expect(find.text(said), findsOneWidget);
        expect(server.to(salon('provider_1')), hasLength(1));
      });

      testWidgets('$name from the queue leaves for the queue', (t) async {
        await open(t, queue, request('provider_1'));
        await decide(t);
        expect(openPages(t), [queue]);
        expect(find.byType(AdminSalonValidationsScreen), findsOneWidget);
        expect(find.text(said), findsOneWidget);
      });
    }

    testWidgets('over ANOTHER salon’s page leaves for the queue', (t) async {
      await open(t, salon('provider_2'), request('provider_1'));
      await press(t, find.text('Valider la mise en ligne'));
      expect(openPages(t), [queue]);
    });

    testWidgets('answered once another page is over the request: said there, '
        'and the admin stays there', (t) async {
      await open(t, queue, request('provider_1'));
      final gate = Completer<void>();
      server.hold('${view('provider_1')}/approve', gate.future);
      await t.tap(find.text('Valider la mise en ligne'));
      await t.pump();
      await t.ensureVisible(toSalon());
      await t.tap(toSalon());
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      gate.complete();
      await t.pumpAndSettle();
      expect(openPages(t).last, salon('provider_1'));
      expect(find.text('Salon validé : il est en ligne.'), findsOneWidget);
    });
  });

  group('the link under « Statut du salon »', () {
    for (final (name, body) in [
      ('a pending request', detailJson()),
      ('a salon that never asked', detailJson(neverAsked: true)),
      (
        'validated and live, with no decision bar',
        detailJson(
          salonStatus: 'active',
          validation: validationJson(state: 'approved', wentLive: true),
        ),
      ),
    ]) {
      for (final size in [kConsoleWide, kConsoleNarrow]) {
        testWidgets('$name, ${size.width.toInt()} dp: under the status, over '
            'the offer', (t) async {
          server.detail['provider_1'] = jsonResponse(body);
          await pumpConsole(
            t,
            server,
            location: request('provider_1'),
            size: size,
          );
          expect(find.text('Ouvrir la fiche du salon'), findsOneWidget);
          final y = t.getCenter(toSalon()).dy;
          expect(y, greaterThan(t.getCenter(find.text('Statut du salon')).dy));
          expect(y, lessThan(t.getCenter(find.text('Offre')).dy));
        });
      }
    }
  });

  group('the request’s « Offre » line (§2.3)', () {
    for (final (offer, sentence) in [
      (null, 'Aucune offre : l’essai démarrera à la validation'),
      (trialOfferJson(), 'Essai gratuit · Pro · jusqu’au 10 févr. 2027'),
      (paidOfferJson(), 'Offre Pro active · jusqu’au 30 juin 2027'),
      (graceOfferJson(), 'Période de grâce · Pro · jusqu’au 26 déc. 2026'),
      (expiredOfferJson(), 'Offre expirée'),
      (unpublishedOfferJson(), 'Offre expirée · salon dépublié pour impayé'),
      (
        paidUnpublishedOfferJson(),
        'Offre Pro active · jusqu’au 30 juin 2027 · salon dépublié pour '
            'impayé',
      ),
      (
        unknownStatusOfferJson(),
        'Offre illisible par cette version de la console.',
      ),
    ]) {
      testWidgets('« $sentence »', (t) async {
        server.detail['provider_1'] = jsonResponse(detailJson(offer: offer));
        await open(t, request('provider_1'));
        expect(find.text(sentence), findsOneWidget);
        expect(find.text('Salon dépublié'), findsNothing);
      });
    }
  });

  testWidgets('an address that goes from one salon’s page to another’s reads '
      'the other', (t) async {
    await open(t, salon('provider_1'));
    expect(find.text('Salon A'), findsWidgets, reason: 'the scenario');
    t.element(find.byType(AdminProviderDetailScreen)).go(salon('provider_2'));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Salon B'), findsWidgets);
    expect(find.byType(SkeletonDetail), findsNothing);
    expect(server.to(salon('provider_2')), hasLength(1));
  });

  testWidgets('« Suspendre ce salon ? » acts on the salon it was asked about, '
      'also when the page has gone to another', (t) async {
    await open(t, salon('provider_1'));
    await t.tap(find.text('Suspendre'));
    await t.pumpAndSettle();
    expect(find.text('Suspendre ce salon ?'), findsOneWidget);
    t.element(find.byType(AdminProviderDetailScreen)).go(salon('provider_2'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Suspendre').last);
    await t.pumpAndSettle();
    expect(server.to('${salon('provider_1')}/suspend'), hasLength(1));
    expect(server.to('${salon('provider_2')}/suspend'), isEmpty);
  });
}
