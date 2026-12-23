import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/config/app_config.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_offer_card.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_card.dart';
import 'package:myweli/screens/admin/widgets/admin_request_card.dart';
import 'package:myweli/screens/admin/widgets/restore_outcome.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';

/// The salon's page, round 2
/// (docs/design/admin-salon-page-offer-payment.md §2.2–§2.10, §8 « Console »
/// item 4): the « Offre » and « Demande de mise en ligne » cards in every
/// state of the page's second read, the public page's link, the owner's
/// « KYC » row, the action bar and its reasons, « Salon introuvable ». The
/// owner's card is `admin_provider_detail_owner_test.dart`; the payment's
/// dialog is `admin_payment_dialog_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const page = '/admin/providers/provider_9';
  const viewPath = '/admin/salons/provider_9/validation';
  const paidPath = '/admin/providers/provider_9/subscription/paid';

  late FakeAdminServer server;

  Finder offerCard() => find.byType(AdminOfferCard);
  Finder requestCard() => find.byType(AdminRequestCard);
  Finder ownerCard() => find.byType(AdminOwnerCard);
  Finder within(Finder card, Finder f) =>
      find.descendant(of: card, matching: f);
  Finder button(String text) => find.widgetWithText(AppButton, text);
  Finder retry(Finder card) =>
      within(card, find.widgetWithText(TextButton, 'Réessayer'));

  void serveView(Map<String, dynamic> body) =>
      server.detail['provider_9'] = jsonResponse(body);

  /// [more] is laid over the salon of the page's first read.
  void salonIs(String status, {Map<String, dynamic> more = const {}}) =>
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'status': status,
        ...more,
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      });

  setUp(() {
    freezeClock(DateTime.parse(kOfferNow));
    server = FakeAdminServer();
    salonIs('active');
  });

  Future<ConsoleProviders> open(
    WidgetTester t, {
    bool settle = true,
    Future<void> Function(ConsoleProviders p)? before,
  }) => pumpConsole(t, server, location: page, settle: settle, before: before);

  /// A few frames, where a loader turns for as long as an answer is out.
  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  bool focused(WidgetTester t, Finder f) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null) return false;
    final root = t.element(f);
    var inside = identical(at, root);
    at.visitAncestorElements((e) {
      inside = inside || identical(e, root);
      return !inside;
    });
    return inside;
  }

  /// The words of [card], top to bottom.
  List<String> words(WidgetTester t, Finder card) => [
    for (final w in t.widgetList<Text>(within(card, find.byType(Text))))
      w.data!,
  ];

  group('the « Offre » card (§2.3)', () {
    for (final (name, offer, sentence, rows) in [
      (
        'a trial',
        trialOfferJson(),
        'Essai gratuit · Pro · jusqu’au 10 févr. 2027',
        ['10 févr. 2027', 'Aucun paiement enregistré', '17 févr. 2027'],
      ),
      (
        'paid',
        paidOfferJson(),
        'Offre Pro active · jusqu’au 30 juin 2027',
        ['10 févr. 2027', '30 juin 2027', '7 juil. 2027'],
      ),
      (
        'its grace',
        graceOfferJson(),
        'Période de grâce · Pro · jusqu’au 26 déc. 2026',
        ['19 déc. 2026', 'Aucun paiement enregistré', '26 déc. 2026'],
      ),
      (
        'expired',
        expiredOfferJson(),
        'Offre expirée',
        ['1 nov. 2026', 'Aucun paiement enregistré', '8 nov. 2026'],
      ),
      (
        'expired, unpublished for non-payment',
        unpublishedOfferJson(),
        'Offre expirée · salon dépublié pour impayé',
        ['1 nov. 2026', 'Aucun paiement enregistré', '8 nov. 2026'],
      ),
    ]) {
      testWidgets('$name: the sentence and the three dates', (t) async {
        serveView(salonPageValidationJson(offer: offer));
        await open(t);
        expect(words(t, offerCard()), [
          'Offre',
          sentence,
          'Fin de l’essai',
          rows[0],
          'Payé jusqu’au',
          rows[1],
          'Fin de la période de grâce',
          rows[2],
        ]);
      });
    }

    testWidgets('no offer: one sentence, no row', (t) async {
      serveView(salonPageValidationJson(offer: null));
      await open(t);
      expect(words(t, offerCard()), [
        'Offre',
        'Aucune offre : l’essai démarrera à la validation',
      ]);
    });

    testWidgets('an offer this build cannot read: so said, no row, no retry', (
      t,
    ) async {
      serveView(salonPageValidationJson(offer: unknownStatusOfferJson()));
      await open(t);
      expect(words(t, offerCard()), [
        'Offre',
        'Offre illisible par cette version de la console.',
      ]);
    });

    testWidgets('the dates are the salon’s time', (t) async {
      final body = salonPageValidationJson(
        offer: trialOfferJson()..['trialEndsAt'] = '2027-02-10T23:30:00.000Z',
      );
      (body['salon'] as Map)['timezone'] = 'Africa/Douala';
      serveView(body);
      await open(t);
      expect(within(offerCard(), find.text('11 févr. 2027')), findsOneWidget);
    });

    testWidgets('the review account’s salon: its line, and not a second', (
      t,
    ) async {
      salonIs('suspended');
      serveView(
        salonPageValidationJson(
          offer: paidOfferJson(),
          owner: {'reviewAccount': true},
        ),
      );
      await open(t);
      expect(
        within(
          offerCard(),
          find.text(
            'Salon du compte de revue des stores : sa date de paiement est '
            'réécrite chaque semaine.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(kOfferPaidSuspended), findsNothing);
    });
  });

  group('a paid offer on a salon that is not online (§2.9)', () {
    const approved = {'state': 'approved', 'wentLive': true};
    for (final (name, status, view, line) in [
      ('online', 'active', salonPageValidationJson, null),
      (
        'suspended',
        'suspended',
        salonPageValidationJson,
        'Le salon est suspendu : un paiement ne le remet pas en ligne. '
            'Commencez par lever la suspension.',
      ),
      (
        'a draft never validated',
        'draft',
        salonPageValidationJson,
        'Le salon n’est pas encore validé : un paiement ne le met pas en '
            'ligne. Ouvrez la demande.',
      ),
    ]) {
      testWidgets(name, (t) async {
        salonIs(status);
        serveView(view(offer: paidOfferJson()));
        await open(t);
        expect(
          words(t, offerCard()).length,
          line == null ? 8 : 9,
          reason: '${words(t, offerCard())}',
        );
        if (line != null) expect(words(t, offerCard()).last, line);
      });
    }

    for (final (name, validation, noOwner, line) in [
      (
        'refused',
        {'state': 'refused', 'wentLive': false},
        false,
        'Le salon n’est pas encore validé : un paiement ne le met pas en '
            'ligne. Ouvrez la demande.',
      ),
      (
        '« Validation à terminer »',
        {'state': 'approved', 'wentLive': false},
        false,
        'La validation n’est pas terminée : un paiement ne met pas le salon '
            'en ligne. Ouvrez la demande.',
      ),
      (
        'validated and taken live once',
        approved,
        false,
        'Le salon est encore hors ligne, bien que son offre soit payée. Son '
            'propriétaire peut le remettre en ligne depuis MyWeli Pro, si '
            'son profil est complet.',
      ),
      (
        'the same, with no owner',
        approved,
        true,
        'Le salon est encore hors ligne, bien que son offre soit payée.',
      ),
      (
        'a request’s state this build does not know',
        {'state': 'paused', 'wentLive': false},
        false,
        'Le salon est encore hors ligne, bien que son offre soit payée.',
      ),
    ]) {
      testWidgets('a draft, $name', (t) async {
        salonIs('draft');
        serveView({
          ...salonPageValidationJson(offer: paidOfferJson(), noOwner: noOwner),
          'validation': {...validationJson(), ...validation, 'decidedBy': null},
        });
        await open(t);
        expect(words(t, offerCard()).last, line);
      });
    }

    testWidgets('paid while suspended, then lifted into a draft: the line '
        'changes with the salon', (t) async {
      salonIs('suspended');
      serveView({
        ...salonPageValidationJson(offer: paidUnpublishedOfferJson()),
        'validation': {...validationJson(), ...approved, 'decidedBy': null},
      });
      server.restore = jsonResponse({'status': 'draft', 'reason': null});
      await open(t);
      expect(words(t, offerCard()).last, kOfferPaidSuspended);
      salonIs('draft');
      await t.tap(button('Lever la suspension'));
      await t.pumpAndSettle();
      expect(
        words(t, offerCard()).last,
        '$kOfferPaidOffline $kOfferPaidOfflineWayOut',
      );
    });
  });

  group('the « Demande de mise en ligne » card (§2.4)', () {
    for (final (label, body) in [
      ('En attente de validation', salonPageValidationJson()),
      (
        'Aucune demande de mise en ligne',
        {
          ...salonPageValidationJson(),
          'validation': null,
          'events': <Object>[],
        },
      ),
      (
        '—',
        {
          ...salonPageValidationJson(),
          'validation': {...validationJson(state: 'paused'), 'decidedBy': null},
        },
      ),
    ]) {
      testWidgets('« $label », and « Ouvrir la demande »', (t) async {
        serveView(body);
        await open(t);
        expect(words(t, requestCard()), [
          'Demande de mise en ligne',
          label,
          'Ouvrir la demande',
        ]);
      });
    }

    testWidgets('« Ouvrir la demande » opens it over the page, which reads '
        'the salon and its offer again on the way back', (t) async {
      await open(t);
      server.requests.clear();
      await t.ensureVisible(button('Ouvrir la demande'));
      await t.tap(button('Ouvrir la demande'));
      await t.pumpAndSettle();
      expect(offerCard(), findsNothing);
      expect(server.to(viewPath), hasLength(1), reason: 'the request’s page');
      server.requests.clear();
      serveView(salonPageValidationJson(offer: paidOfferJson()));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(server.to(page), hasLength(1));
      expect(server.to(viewPath), hasLength(1));
      expect(
        within(
          offerCard(),
          find.text(
            'Offre Pro active · jusqu’au 30 juin '
            '2027',
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('« Page publique » (§2.5)', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    late List<String> opened;
    var answers = true;

    setUp(() {
      opened = [];
      answers = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            opened.add('${(call.arguments as Map)['url']}');
            return answers;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    Finder profile() => find.byType(AdminProfileCard);

    testWidgets('an online salon with a slug: the link, under the card’s '
        'rows, and the address it opens', (t) async {
      salonIs('active', more: {'slug': 'salon-awa-2'});
      await open(t);
      expect(words(t, profile()).sublist(words(t, profile()).length - 2), [
        'Page publique',
        'Voir la page publique',
      ]);
      await t.tap(find.text('Voir la page publique'));
      await t.pumpAndSettle();
      expect(opened, ['${AppConfig.siteBaseUrl}/salon-awa-2']);
    });

    testWidgets('it is named with the salon and « nouvel onglet »', (t) async {
      final handle = t.ensureSemantics();
      salonIs('active', more: {'slug': 'salon-awa-2'});
      await open(t);
      expect(
        find.bySemanticsLabel(
          'Voir la page publique de Salon Suspendu, nouvel onglet',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the browser refuses: « Impossible d’ouvrir le lien. »', (
      t,
    ) async {
      answers = false;
      salonIs('active', more: {'slug': 'salon-awa-2'});
      await open(t);
      await t.tap(find.text('Voir la page publique'));
      await t.pumpAndSettle();
      expect(find.text('Impossible d’ouvrir le lien.'), findsOneWidget);
    });

    for (final (name, status, slug, value) in [
      ('no slug', 'active', null, '—'),
      ('a slug the website does not serve', 'active', 'Salon Awa/..', '—'),
      (
        'a draft with a slug',
        'draft',
        'salon-awa-2',
        'Aucune : le salon n’est pas en ligne.',
      ),
      (
        'suspended, with a slug',
        'suspended',
        'salon-awa-2',
        'Aucune : le salon n’est pas en ligne.',
      ),
    ]) {
      testWidgets('$name: « $value », no link', (t) async {
        salonIs(status, more: {'slug': slug});
        await open(t);
        expect(words(t, profile()).last, value);
        expect(find.text('Voir la page publique'), findsNothing);
      });
    }
  });

  group('the owner’s « KYC » row (§2.6)', () {
    for (final (count, status, value) in [
      (0, 'pending', 'aucun document'),
      (1, 'verified', '1 document · Vérifié'),
      (3, 'pending', '3 documents · En attente'),
    ]) {
      testWidgets('« $value », last, no link', (t) async {
        serveView(
          salonPageValidationJson(
            owner: {'kycDocCount': count, 'kycStatus': status},
          ),
        );
        await open(t);
        final said = words(t, ownerCard());
        expect(said[said.length - 2], 'KYC');
        expect(said.last.replaceAll('\u00A0', ' '), value);
        expect(find.textContaining('dossier KYC'), findsNothing);
      });
    }
  });

  group('the second read (§2.10)', () {
    testWidgets('out: skeletons in the three cards, « Marquer payé » '
        'disabled with no sentence, the salon and the rest of the bar '
        'there', (t) async {
      final answer = Completer<void>();
      server.hold(viewPath, answer.future);
      await open(t, settle: false);
      await frames(t);
      int bars(Finder card) =>
          within(card, find.byType(SkeletonBar)).evaluate().length;
      expect(bars(ownerCard()), 2);
      expect(bars(offerCard()), 2);
      expect(bars(requestCard()), 1);
      expect(t.widget<AppButton>(button('Marquer payé')).onPressed, isNull);
      expect(find.byType(AdminBarNote), findsNothing);
      expect(t.widget<AppButton>(button('Suspendre')).onPressed, isNotNull);
      answer.complete();
      await t.pumpAndSettle();
      expect(t.widget<AppButton>(button('Marquer payé')).onPressed, isNotNull);
    });

    testWidgets('failed: each card says its own; any « Réessayer » reads '
        'once, and the focus stays in its card', (t) async {
      server.detail['provider_9'] = jsonResponse({'error': 'internal'}, 500);
      await open(t);
      expect(
        within(ownerCard(), find.text('Propriétaire non chargé.')),
        findsOneWidget,
      );
      expect(
        within(offerCard(), find.text('Offre non chargée.')),
        findsOneWidget,
      );
      expect(
        within(requestCard(), find.text('Demande non chargée.')),
        findsOneWidget,
      );
      for (final card in [ownerCard(), offerCard(), requestCard()]) {
        server.requests.clear();
        Focus.of(
          t.element(within(retry(card), find.text('Réessayer'))),
        ).requestFocus();
        await t.pump();
        expect(focused(t, retry(card)), isTrue, reason: 'the scenario');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(server.requests.map((r) => r.url.path), [viewPath]);
        expect(focused(t, card), isTrue);
      }
      serveView(salonPageValidationJson());
      await t.tap(retry(offerCard()));
      await t.pumpAndSettle();
      expect(find.text('Réessayer'), findsNothing);
      expect(button('Ouvrir la demande'), findsOneWidget);
    });

    testWidgets('a server without the route: none of the three cards', (
      t,
    ) async {
      server.detail['provider_9'] = routeNotFound();
      await open(t);
      expect(find.text('Offre'), findsNothing);
      expect(find.text('Demande de mise en ligne'), findsNothing);
      expect(find.byType(AdminProfileCard), findsOneWidget);
    });
  });

  group('« Marquer payé », and why it is disabled (§2.8)', () {
    const older =
        'Le serveur ne gère pas encore l’enregistrement des paiements depuis '
        'cette page.';
    final review = {'reviewAccount': true};
    for (final (name, response, sentence)
        in <(String, http.Response Function(), String?)>[
          (
            'the read failed',
            () => jsonResponse({'error': 'internal'}, 500),
            'Offre non chargée : aucun paiement ne peut être enregistré.',
          ),
          ('a server without the route', routeNotFound, older),
          (
            'a server from before `nextPaymentFrom`',
            () => jsonResponse(
              salonPageValidationJson(offer: olderServerOfferJson()),
            ),
            older,
          ),
          (
            'an unreadable offer',
            () => jsonResponse(
              salonPageValidationJson(offer: unknownStatusOfferJson()),
            ),
            'Offre illisible par cette version de la console.',
          ),
          (
            'no offer',
            () => jsonResponse(salonPageValidationJson(offer: null)),
            'Ce salon n’a pas encore d’offre : son essai démarrera quand '
                'MyWeli validera sa mise en ligne.',
          ),
          (
            'no offer, no owner',
            () => jsonResponse(
              salonPageValidationJson(offer: null, noOwner: true),
            ),
            'Ce salon n’a ni offre ni propriétaire : aucun paiement à '
                'enregistrer.',
          ),
          (
            'the review account',
            () => jsonResponse(salonPageValidationJson(owner: review)),
            'Salon du compte de revue des stores : aucun paiement à '
                'enregistrer.',
          ),
          (
            'no owner',
            () => jsonResponse(salonPageValidationJson(noOwner: true)),
            'Ce salon n’a pas de propriétaire : aucun paiement à enregistrer.',
          ),
          ('a trial', () => jsonResponse(salonPageValidationJson()), null),
          (
            'expired and unpublished',
            () => jsonResponse(
              salonPageValidationJson(offer: unpublishedOfferJson()),
            ),
            null,
          ),
          (
            'never asked to go live',
            () => jsonResponse({
              ...salonPageValidationJson(),
              'validation': null,
              'events': <Object>[],
            }),
            null,
          ),
        ]) {
      testWidgets(
        '$name: ${sentence == null ? 'enabled' : 'disabled, and '
                  'the bar says why'}',
        (t) async {
          server.detail['provider_9'] = response();
          await open(t);
          final pay = t.widget<AppButton>(button('Marquer payé'));
          expect(pay.onPressed == null, sentence != null);
          final note = within(
            find.byType(AdminActionBar),
            find.byType(AdminBarNote),
          );
          if (sentence == null) {
            expect(note, findsNothing);
          } else {
            expect(within(note, find.text(sentence)), findsOneWidget);
            expect(within(note, find.byType(Icon)), findsOneWidget);
            expect(
              t.getBottomLeft(note).dy,
              lessThanOrEqualTo(t.getTopLeft(button('Marquer payé')).dy),
            );
          }
        },
      );
    }

    testWidgets('the reason leaves the buttons where they are', (t) async {
      final p = await open(t);
      final before = t.getTopLeft(button('Marquer payé'));
      expect(find.byType(AdminBarNote), findsNothing, reason: 'the scenario');
      serveView(salonPageValidationJson(offer: null));
      await p.providerDetail.retryView();
      await t.pumpAndSettle();
      expect(find.byType(AdminBarNote), findsOneWidget);
      expect(t.getTopLeft(button('Marquer payé')), before);
    });

    for (final status in ['suspended', 'draft']) {
      testWidgets('a $status salon may pay', (t) async {
        salonIs(status);
        await open(t);
        expect(
          t.widget<AppButton>(button('Marquer payé')).onPressed,
          isNotNull,
        );
      });
    }
  });

  group('the loader is on the button pressed (§2.8)', () {
    for (final (label, status, path, dialog) in [
      ('Mettre en avant', 'active', '$page/feature', null),
      ('Suspendre', 'active', '$page/suspend', 'Suspendre'),
      ('Lever la suspension', 'suspended', '$page/restore', null),
    ]) {
      testWidgets('« $label »', (t) async {
        final answer = Completer<void>();
        server.hold(path, answer.future);
        salonIs(status);
        await open(t);
        final at = t
            .widgetList<AppButton>(
              within(find.byType(AdminActionBar), find.byType(AppButton)),
            )
            .toList()
            .indexWhere((b) => b.text == label);
        await t.tap(button(label));
        await frames(t);
        if (dialog != null) {
          await t.tap(find.widgetWithText(TextButton, dialog).last);
          await frames(t);
        }
        final buttons = t
            .widgetList<AppButton>(
              within(find.byType(AdminActionBar), find.byType(AppButton)),
            )
            .toList();
        expect(
          [for (final b in buttons) b.isLoading],
          [for (var i = 0; i < 3; i++) i == at],
        );
        expect(buttons.map((b) => b.onPressed), everyElement(isNull));
        expect(
          within(find.byType(AdminActionBar), find.byType(BrandLoader)),
          findsOneWidget,
        );
        answer.complete();
        await t.pumpAndSettle();
      });
    }

    testWidgets('« Mettre en avant » refused: the bar says why', (t) async {
      server.feature = jsonResponse({'error': 'forbidden'}, 403);
      await open(t);
      await t.tap(button('Mettre en avant'));
      await t.pumpAndSettle();
      expect(find.text('Action non autorisée.'), findsOneWidget);
      expect(find.text('Échec'), findsNothing);
    });

    testWidgets(
      '« Ouvrir un litige » refused: the dialog says why, and stays',
      (t) async {
        server.providerDetail['provider_9'] = jsonResponse({
          ...suspendedSalonRow(),
          'status': 'active',
          'bookings': salonBookingsJson(
            upcoming: [],
            past: [
              bookingJson(
                id: 'apt_1',
                at: '2026-12-20T10:00:00.000Z',
                status: 'completed',
                client: bookingClientJson(),
              ),
            ],
          ),
        });
        server.respond = (r) => r.url.path == '/admin/disputes'
            ? jsonResponse({'error': 'forbidden'}, 403)
            : null;
        await open(t);
        final button = iconButtonNamed(
          'Ouvrir un litige pour le rendez-vous du 20 déc. 2026 à 10:00',
        );
        await t.ensureVisible(button);
        await t.tap(button);
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), 'Absence contestée');
        await t.pump();
        await t.tap(find.widgetWithText(AppButton, 'Ouvrir'));
        await t.pumpAndSettle();
        expect(server.to('/admin/disputes'), hasLength(1));
        expect(
          within(find.byType(FormDialog), find.text('Action non autorisée.')),
          findsOneWidget,
        );
        expect(find.text('Absence contestée'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets('a lift that failed with no sentence of its own says the '
        'generic one', (t) async {
      await open(t);
      showRestoreOutcome(
        ScaffoldMessenger.of(t.element(offerCard())),
        ok: false,
        outcome: null,
        error: null,
      );
      await t.pumpAndSettle();
      expect(find.text(kGenericErrorMessage), findsOneWidget);
    });
  });

  group('a date in doubt (§2.10 « The doubt’s line »)', () {
    /// The page after a payment that got no answer, whose dialog was closed.
    Future<void> doubt(WidgetTester t, {Map<String, dynamic>? view}) async {
      serveView(view ?? salonPageValidationJson(offer: paidOfferJson()));
      final p = await open(t);
      server.unreachable.addAll([paidPath, viewPath]);
      await p.providerDetail.markPaid(const SalonId('provider_9'), months: 1);
      await t.pumpAndSettle();
      server.unreachable.clear();
      server.requests.clear();
      expect(
        within(offerCard(), find.text(kOfferDateInDoubt)),
        findsOneWidget,
        reason: 'the scenario',
      );
      expect(
        t.widget<AppButton>(button('Marquer payé')).onPressed,
        isNotNull,
        reason: 'the server’s guard protects',
      );
    }

    Finder again() => within(
      offerCard(),
      find.byWidgetPredicate((w) => w is AppButton && w.text == 'Réessayer'),
    );

    Future<void> pressAgain(WidgetTester t) async {
      Focus.of(t.element(find.text('Réessayer'))).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
    }

    testWidgets('its « Réessayer » is busy while it reads; the same date '
        'changes the line; the focus stays in the card', (t) async {
      await doubt(t);
      final handle = t.ensureSemantics();
      await t.pump();
      expect(
        t
            .getSemantics(find.text(kOfferDateInDoubt))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
        reason: 'heard when it appears and when its wording changes',
      );
      handle.dispose();
      final answer = Completer<void>();
      server.hold(viewPath, answer.future);
      await pressAgain(t);
      await frames(t);
      expect(t.widget<AppButton>(again()).isLoading, isTrue);
      expect(focused(t, offerCard()), isTrue);
      answer.complete();
      await t.pumpAndSettle();
      expect(server.to(viewPath), hasLength(1));
      expect(
        within(offerCard(), find.text(kOfferDateReadSame)),
        findsOneWidget,
      );
      expect(t.widget<AppButton>(again()).isLoading, isFalse);
      expect(focused(t, offerCard()), isTrue);
    });

    testWidgets('a failed read leaves the line and gives the button back', (
      t,
    ) async {
      await doubt(t);
      server.unreachable.add(viewPath);
      await pressAgain(t);
      await t.pumpAndSettle();
      expect(find.text(kOfferDateInDoubt), findsOneWidget);
      expect(t.widget<AppButton>(again()).onPressed, isNotNull);
      expect(t.widget<AppButton>(again()).isLoading, isFalse);
    });

    testWidgets('another date, and the payment had put the salon back online: '
        'the salon is read again, and never said offline meanwhile', (t) async {
      Map<String, dynamic> view(Object offer) => {
        ...salonPageValidationJson(offer: offer),
        'validation': validationJson(state: 'approved', wentLive: true),
      };
      salonIs('draft');
      await doubt(t, view: view(unpublishedOfferJson()));
      serveView(view(paidOfferJson()));
      salonIs('active');
      final salon = Completer<void>();
      server.hold(page, salon.future);
      await pressAgain(t);
      await t.pumpAndSettle();
      expect(within(offerCard(), find.text('30 juin 2027')), findsOneWidget);
      expect(find.textContaining('encore hors ligne'), findsNothing);
      expect(server.to(page), hasLength(1));
      salon.complete();
      await t.pumpAndSettle();
      expect(find.text('Suspendre'), findsOneWidget);
      expect(find.textContaining('encore hors ligne'), findsNothing);
    });

    testWidgets('another date takes the line away; the focus goes to the '
        'card', (t) async {
      await doubt(t);
      serveView(
        salonPageValidationJson(
          offer: paidOfferJson(paidUntil: '2027-07-30T00:00:00.000Z'),
        ),
      );
      await pressAgain(t);
      await t.pumpAndSettle();
      expect(again(), findsNothing);
      expect(find.text(kOfferDateInDoubt), findsNothing);
      expect(within(offerCard(), find.text('30 juil. 2027')), findsOneWidget);
      expect(focused(t, offerCard()), isTrue);
    });
  });

  group('the page itself (§2.10)', () {
    testWidgets('a salon that does not exist: « Salon introuvable », « Voir '
        'les salons », no « Réessayer »', (t) async {
      server.providerDetail.clear();
      server.detail.clear();
      await open(t);
      expect(find.text('Salon introuvable'), findsOneWidget);
      expect(find.text('Aucun salon ne correspond à ce lien.'), findsOneWidget);
      expect(find.text('Réessayer'), findsNothing);
      await t.tap(button('Voir les salons'));
      await t.pumpAndSettle();
      expect(server.to('/admin/providers'), isNotEmpty);
    });

    testWidgets('it replaces a page already drawn', (t) async {
      final p = await open(t);
      expect(offerCard(), findsOneWidget);
      server.providerDetail.clear();
      await p.providerDetail.load(const SalonId('provider_9'));
      await t.pumpAndSettle();
      expect(offerCard(), findsNothing);
      expect(find.text('Salon introuvable'), findsOneWidget);
    });

    testWidgets('any other failure keeps « Réessayer »', (t) async {
      server.providerDetail['provider_9'] = jsonResponse({
        'error': 'internal_error',
      }, 500);
      await open(t);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(button('Réessayer'), findsOneWidget);
    });

    testWidgets('after another salon’s failed read, the first frame is the '
        'skeleton, never that error', (t) async {
      server.unreachable.add('/admin/providers/provider_1');
      await open(
        t,
        settle: false,
        before: (p) => p.providerDetail.load(const SalonId('provider_1')),
      );
      expect(find.text('Chargement impossible'), findsNothing);
      expect(find.byType(SkeletonDetail), findsOneWidget);
      await t.pumpAndSettle();
      expect(offerCard(), findsOneWidget);
    });

    testWidgets('after another salon that does not exist: the skeleton too', (
      t,
    ) async {
      await open(
        t,
        settle: false,
        before: (p) => p.providerDetail.load(const SalonId('provider_404')),
      );
      expect(find.text('Salon introuvable'), findsNothing);
      expect(find.byType(SkeletonDetail), findsOneWidget);
      await t.pumpAndSettle();
    });
  });

  test('a paid line needs a readable paid offer', () {
    expect(
      offerPaidOfflineLine(
        offer: null,
        salonStatus: 'draft',
        validation: null,
        hasOwner: true,
      ),
      isNull,
    );
  });
}
