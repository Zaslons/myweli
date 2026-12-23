import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/router/admin_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/screens/admin/admin_dashboard_screen.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/admin_providers_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validation_detail_screen.dart';
import 'package:myweli/screens/admin/admin_users_screen.dart';
import 'package:myweli/screens/admin/widgets/account_lookup_dialog.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_card.dart';
import 'package:myweli/screens/admin/widgets/admin_session_watch.dart';
import 'package:myweli/screens/admin/widgets/payment_dialog.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// F3 in the admin console, on its REAL router and screens
/// (docs/design/backend-session-end.md §17): a session that ended goes to the
/// login, which says why and leads back to the same page.
class _Server extends FakeAdminServer {
  /// The session is over: every call and its refresh are refused.
  bool refusing = false;
  Completer<http.Response>? holdLogout;

  @override
  MockClient get client => MockClient((r) async {
    requests.add(r);
    if (r.url.path == '/admin/auth/logout') {
      return holdLogout?.future ?? http.Response('', 204);
    }
    if (refusing && r.url.path != '/admin/auth/login') {
      return jsonResponse({'error': 'unauthorized'}, 401);
    }
    return http.Response.fromStream(await super.client.send(_copy(r)));
  });

  http.Request _copy(http.Request r) => http.Request(r.method, r.url)
    ..headers.addAll(r.headers)
    ..bodyBytes = r.bodyBytes;
}

void main() {
  setUpAll(loadRealFonts);

  const request = '/admin/salon-validations/provider_1';
  late _Server server;
  late InMemorySessionStore store;
  late GoRouter router;

  Future<ConsoleProviders> open(WidgetTester t, String at) async {
    server = _Server();
    store = await signedInStore();
    final p = ConsoleProviders(server, store);
    await p.auth.restore();
    router = createAdminRouter(p.auth);
    addTearDown(router.dispose);
    pinSurface(t, size: const Size(1400, 900));
    await t.pumpWidget(
      wrapApp(
        providers: p.list(),
        routerConfig: router,
        theme: AppTheme.themeData(fontFamily: kRealFont),
        // Above every route, as `main_admin.dart` has it above the app.
        builder: (_, child) => AdminSessionWatch(child: child!),
      ),
    );
    await t.pumpAndSettle();
    router.go(at);
    await t.pumpAndSettle();
    return p;
  }

  /// A few frames, where something on screen turns for as long as an answer
  /// is out and `pumpAndSettle` would wait for ever.
  Future<void> settleFrames(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Finder signOut() => find.ancestor(
    of: find.byTooltip('Déconnexion'),
    matching: find.byType(IconButton),
  );

  testWidgets('the server ends it: the login, why, and back to the same page '
      'once signed in', (t) async {
    final p = await open(t, request);
    expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);

    server.refusing = true;
    await p.dashboard.load(); // any action of any page
    await t.pumpAndSettle();

    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(find.byType(AdminSalonValidationDetailScreen), findsNothing);
    expect(find.text(kSessionEndedMessage), findsOneWidget);

    server.refusing = false;
    await t.enterText(find.byType(TextField).first, 'admin@myweli.com');
    await t.enterText(find.byType(TextField).last, 'secret');
    await t.tap(find.text('Se connecter'));
    await t.pumpAndSettle();

    expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);
    expect(find.text(kSessionEndedMessage), findsNothing);
  });

  // How a request is really opened: the row's page is pushed over the list,
  // and the address stays the list's.
  testWidgets('a page opened from its list: back to that page, not the list', (
    t,
  ) async {
    final p = await open(t, '/admin/salon-validations');
    await t.tap(find.text('Beauté Divine').first);
    await t.pumpAndSettle();
    expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/admin/salon-validations',
      reason: 'the scenario: the list is still the address',
    );

    server.refusing = true;
    await p.dashboard.load();
    await t.pumpAndSettle();
    expect(find.byType(AdminLoginScreen), findsOneWidget);

    server.refusing = false;
    expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
    await t.pumpAndSettle();

    final screen = t.widget<AdminSalonValidationDetailScreen>(
      find.byType(AdminSalonValidationDetailScreen),
    );
    expect(screen.id, 'provider_1');
  });

  testWidgets('the refused action’s own snackbar does not follow to the '
      'login: one sentence', (t) async {
    final p = await open(t, request);
    ScaffoldMessenger.of(
      t.element(find.byType(AdminSalonValidationDetailScreen)),
    ).showSnackBar(const SnackBar(content: Text('Veuillez vous reconnecter.')));
    await t.pump();
    expect(find.text('Veuillez vous reconnecter.'), findsOneWidget);

    server.refusing = true;
    await p.dashboard.load();
    await t.pumpAndSettle();

    expect(find.text(kSessionEndedMessage), findsOneWidget);
    expect(find.text('Veuillez vous reconnecter.'), findsNothing);
  });

  testWidgets('with a dialog open, the dialog goes too', (t) async {
    final p = await open(t, request);
    await t.tap(find.text('Refuser'));
    await t.pumpAndSettle();
    expect(find.text('Refuser la mise en ligne'), findsOneWidget);

    server.refusing = true;
    await p.dashboard.load();
    await t.pumpAndSettle();

    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(find.text('Refuser la mise en ligne'), findsNothing);
    expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
  });

  testWidgets('another tab signed out: coming back to this one leaves its '
      'page, with no click', (t) async {
    await open(t, request);
    await store.clear(); // the tabs share it
    expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);
    final before = server.requests.length;

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pumpAndSettle();

    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(find.text(kSessionEndedMessage), findsOneWidget);
    expect(server.requests, hasLength(before), reason: 'nothing was asked');
  });

  testWidgets('« Déconnexion » says it is working, once, then the login with '
      'nothing to explain', (t) async {
    await open(t, '/admin/dashboard');
    expect(find.byType(AdminDashboardScreen), findsOneWidget);
    server.holdLogout = Completer();
    await t.tap(signOut());
    await t.pump();

    expect(
      find.descendant(of: signOut(), matching: find.byType(BrandLoader)),
      findsOneWidget,
    );
    expect(t.widget<IconButton>(signOut()).onPressed, isNull);
    await t.tap(signOut(), warnIfMissed: false);
    await t.pump();
    expect(server.to('/admin/auth/logout'), hasLength(1));

    server.holdLogout!.complete(http.Response('', 204));
    await t.pumpAndSettle();
    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(find.text(kSessionEndedMessage), findsNothing);
    expect(await store.read(), isNull);
  });

  // B20.1 — docs/design/admin-salons-list-owner.md §6, §8 « Console » item
  // 9: the Salons list and a salon's page hold owners' addresses and phones
  // in stores that outlive their screens. Read on the real router, through
  // the real screens, on both ways out.
  group('the Salons list and the salon’s page hold nothing once the session '
      'ended', () {
    /// The list, then one of its salons opened over it: both stores full.
    Future<ConsoleProviders> filled(WidgetTester t) async {
      final p = await open(t, '/admin/providers');
      expect(find.byType(AdminProvidersScreen), findsOneWidget);
      await t.tap(find.text('Salon Suspendu'));
      await t.pumpAndSettle();
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);

      expect(p.providers.items.single['owner'], isNotNull, reason: 'scenario');
      expect(p.providerDetail.provider, isNotNull);
      expect(p.providerDetail.viewRead, AdminSalonViewRead.loaded);
      expect(p.providerDetail.owner!.email, 'awa@example.com');
      // …and the page draws it: the « Propriétaire » card (§2.9).
      expect(
        find.descendant(
          of: find.byType(AdminOwnerCard),
          matching: drawnEmail('awa@example.com'),
        ),
        findsOneWidget,
        reason: 'the scenario: the owner is on screen',
      );
      return p;
    }

    void holdNothing(ConsoleProviders p) {
      expect(p.providers.items, isEmpty);
      expect(p.providers.total, 0);
      expect(p.providerDetail.id, isNull);
      expect(p.providerDetail.provider, isNull);
      expect(p.providerDetail.owner, isNull);
      expect(p.providerDetail.viewRead, AdminSalonViewRead.idle);
      // Nor does the screen: no card, no address, no phone.
      expect(find.byType(AdminOwnerCard), findsNothing);
      expect(drawnEmail('awa@example.com'), findsNothing);
      expect(find.textContaining('+225'), findsNothing);
    }

    testWidgets('the server ends it', (t) async {
      final p = await filled(t);

      server.refusing = true;
      await p.dashboard.load(); // any action of any page
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.text(kSessionEndedMessage), findsOneWidget);
      holdNothing(p);
      expect(find.text('Salon Suspendu'), findsNothing);
    });

    testWidgets('« Déconnexion »', (t) async {
      final p = await filled(t);

      await t.tap(signOut());
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.text(kSessionEndedMessage), findsNothing);
      holdNothing(p);
    });

    testWidgets('another tab signed out: on coming back to this one', (
      t,
    ) async {
      final p = await filled(t);
      await store.clear();

      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      holdNothing(p);
    });

    testWidgets('signed in again, the page it left asks for its salon and '
        'its owner again: nothing is shown from the session before', (t) async {
      final p = await filled(t);
      server.refusing = true;
      await p.dashboard.load();
      await t.pumpAndSettle();
      holdNothing(p);

      server.refusing = false;
      const salon = '/admin/providers/provider_9';
      const owner = '/admin/salons/provider_9/validation';
      final salonReads = server.to(salon).length;
      final ownerReads = server.to(owner).length;
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      await t.pumpAndSettle();

      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
      expect(server.to(salon).length, greaterThan(salonReads));
      expect(server.to(owner).length, greaterThan(ownerReads));
      expect(p.providerDetail.viewRead, AdminSalonViewRead.loaded);
      expect(p.providerDetail.owner!.email, 'awa@example.com');
      // The list is not on screen (the page was opened over it): nobody
      // asked for it, and it holds none of the last session's rows.
      expect(p.providers.items, isEmpty);
    });
  });

  // docs/design/admin-salon-page-offer-payment.md §2.7 « The session ends
  // under the dialog »: a payment that may have been recorded is not lost
  // without a word.
  group('« Marquer payé » and the session’s end', () {
    const page = '/admin/providers/provider_9';
    const paidPath = '$page/subscription/paid';

    Future<ConsoleProviders> withDialog(WidgetTester t) async {
      final p = await open(t, page);
      await t.tap(find.text('Marquer payé'));
      await t.pumpAndSettle();
      expect(
        find.text(kPaymentDialogTitle),
        findsOneWidget,
        reason: 'scenario',
      );
      return p;
    }

    testWidgets('under the open dialog: it goes with its page, and nothing is '
        'said of a payment', (t) async {
      final p = await withDialog(t);
      server.refusing = true;
      await p.dashboard.load();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.byType(FormDialog), findsNothing);
      expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
      expect(p.providerDetail.latePayment, isNull);
    });

    testWidgets('the payment is what the server refuses, for the session: '
        'nothing at the login but why, and the page says it afterwards', (
      t,
    ) async {
      final p = await withDialog(t);
      await t.tap(find.text('1 mois'));
      await t.pump();
      server.refusing = true;
      await t.tap(
        find.descendant(
          of: find.byType(FormDialog),
          matching: find.byType(AppButton),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.byType(FormDialog), findsNothing);
      expect(find.textContaining('paiement'), findsNothing);

      server.refusing = false;
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      await t.pump();
      await settleFrames(t);
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(
        find.text(
          'Un paiement envoyé juste avant la fin de la session précédente '
          'n’a pas été enregistré.',
        ),
        findsOneWidget,
      );
      await t.pumpAndSettle();
    });

    for (final (name, script, sentence) in [
      (
        'recorded',
        () => server.paid = jsonResponse(paidOfferJson()),
        'Un paiement envoyé juste avant la fin de la session précédente a '
            'été enregistré.',
      ),
      (
        'refused',
        () => server.paid = jsonResponse({'error': 'paid_until_changed'}, 409),
        'Un paiement envoyé juste avant la fin de la session précédente n’a '
            'pas été enregistré.',
      ),
      (
        'no answer',
        () => server.unreachable.add(paidPath),
        'Un paiement envoyé juste avant la fin de la session précédente est '
            'resté sans réponse : vérifiez la date dans la carte « Offre ».',
      ),
    ]) {
      testWidgets('under a dialog whose payment is out, $name: the dialog '
          'goes although it refuses to be dismissed; the page says it, once, '
          'when it is opened again', (t) async {
        final p = await withDialog(t);
        script();
        final answer = Completer<void>();
        server.hold(paidPath, answer.future);
        await t.tap(find.text('1 mois'));
        await t.pump();
        await t.tap(
          find.descendant(
            of: find.byType(FormDialog),
            matching: find.byType(AppButton),
          ),
        );
        await settleFrames(t);
        expect(server.to(paidPath), isNotEmpty, reason: 'the scenario');

        server.refusing = true;
        await p.dashboard.load();
        await t.pumpAndSettle();
        expect(find.byType(AdminLoginScreen), findsOneWidget);
        expect(find.byType(FormDialog), findsNothing);

        answer.complete();
        await t.pumpAndSettle();
        expect(find.byType(AdminLoginScreen), findsOneWidget);
        expect(find.textContaining('paiement'), findsNothing);
        expect(p.providerDetail.offer, isNull);

        server.refusing = false;
        expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
        await t.pump();
        await settleFrames(t);
        // The login has slid out: until then its scaffold draws the bar too.
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
        expect(find.text(sentence), findsOneWidget);
        await t.pumpAndSettle(const Duration(seconds: 1));

        router.go('/admin/providers');
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
        router.go(page);
        await t.pumpAndSettle();
        expect(find.text(sentence), findsNothing);
      });
    }
  });

  // Decision 356 (2026-12-22): « Salons à valider » and a request's page
  // hold the same contact — each row's owner address, the request's owner
  // card — in stores that outlive their screens just as long. Round 1
  // emptied the Salons list and the salon's page only (the spec's §12 named
  // the gap); these two are emptied the same way.
  group('« Salons à valider » and a request’s page hold nothing once the '
      'session ended', () {
    const queue = '/admin/salon-validations';
    const view = '/admin/salons/provider_1/validation';

    /// The queue, then one of its requests opened over it: both stores full.
    Future<ConsoleProviders> filled(WidgetTester t) async {
      final p = await open(t, queue);
      await t.tap(find.text('Beauté Divine').first);
      await t.pumpAndSettle();
      expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);

      expect(
        p.queue.items.single.ownerContact,
        'awa@example.com',
        reason: 'the scenario',
      );
      expect(p.detail.id, 'provider_1');
      expect(p.detail.detail!.owner!.email, 'awa@example.com');
      expect(
        drawnEmail('awa@example.com'),
        findsWidgets,
        reason: 'the scenario: the owner is on screen',
      );
      return p;
    }

    void holdNothing(ConsoleProviders p) {
      expect(p.queue.items, isEmpty);
      expect(p.queue.total, 0);
      expect(p.queue.page, 1);
      expect(p.queue.tab, SalonValidationState.pending);
      expect(p.queue.isLoading, isFalse);
      expect(p.queue.error, isNull);
      expect(p.detail.id, isNull);
      expect(p.detail.detail, isNull);
      expect(p.detail.isLoading, isFalse);
      expect(p.detail.error, isNull);
      expect(p.detail.actionError, isNull);
      expect(p.detail.acting, isFalse);
      // Nor does the screen.
      expect(drawnEmail('awa@example.com'), findsNothing);
      expect(find.textContaining('+225'), findsNothing);
    }

    testWidgets('the server ends it', (t) async {
      final p = await filled(t);

      server.refusing = true;
      await p.dashboard.load(); // any action of any page
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.text(kSessionEndedMessage), findsOneWidget);
      holdNothing(p);
      expect(find.text('Beauté Divine'), findsNothing);
    });

    testWidgets('« Déconnexion »', (t) async {
      final p = await filled(t);

      await t.tap(signOut());
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      holdNothing(p);
    });

    testWidgets('another tab signed out: on coming back to this one', (
      t,
    ) async {
      final p = await filled(t);
      await store.clear();

      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      holdNothing(p);
    });

    // SYSTEM.md §12.1: nothing asked yet is the loading shape. A queue
    // emptied under its own page must not say there is no request while the
    // login comes in over it.
    testWidgets('the queue’s page, emptied under the admin’s eyes, never '
        'says « Aucun salon en attente. »', (t) async {
      final p = await open(t, queue);
      expect(find.text('Beauté Divine'), findsWidgets, reason: 'the scenario');

      unawaited(p.auth.logout());
      var frames = 0;
      while (find.byType(AdminLoginScreen).evaluate().isEmpty ||
          t.binding.hasScheduledFrame) {
        await t.pump(const Duration(milliseconds: 16));
        expect(find.text('Aucun salon en attente.'), findsNothing);
        expect(find.text('Beauté Divine'), findsNothing);
        if (++frames > 120) fail('the login never settled');
      }
      expect(frames, greaterThan(1), reason: 'the scenario: a transition');
      expect(find.byType(AdminLoginScreen), findsOneWidget);
    });

    testWidgets('the tab and the page it was on go too: the next session '
        'starts on « En attente », page 1', (t) async {
      final p = await filled(t);
      p.queue.setTab(SalonValidationState.refused);
      await t.pumpAndSettle();
      expect(p.queue.tab, SalonValidationState.refused, reason: 'scenario');

      await p.auth.logout();
      await t.pumpAndSettle();
      holdNothing(p);
    });

    testWidgets('signed in again, the request’s page asks for its request '
        'again: nothing is shown from the session before', (t) async {
      final p = await filled(t);
      server.refusing = true;
      await p.dashboard.load();
      await t.pumpAndSettle();
      holdNothing(p);

      server.refusing = false;
      final reads = server.to(view).length;
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      await t.pumpAndSettle();

      expect(find.byType(AdminSalonValidationDetailScreen), findsOneWidget);
      expect(server.to(view).length, greaterThan(reads));
      expect(p.detail.detail!.owner!.email, 'awa@example.com');
      // The queue is not on screen (the request was opened over it): nobody
      // asked for it, and it holds none of the last session's rows.
      expect(p.queue.items, isEmpty);
    });

    testWidgets('the queue’s answer that lands after the session ended is '
        'nobody’s', (t) async {
      final p = await open(t, queue);
      final answer = Completer<void>();
      server.hold(queue, answer.future);
      unawaited(p.queue.load());
      await t.pump();
      expect(p.queue.isLoading, isTrue, reason: 'the scenario: a read is out');

      await p.auth.logout();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);

      answer.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      holdNothing(p);
    });

    testWidgets('the request’s answer that lands after the session ended is '
        'nobody’s', (t) async {
      final p = await filled(t);
      final answer = Completer<void>();
      server.hold(view, answer.future);
      unawaited(p.detail.load(const SalonId('provider_1')));
      await t.pump();
      expect(p.detail.isLoading, isTrue, reason: 'the scenario: a read is out');

      await p.auth.logout();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);

      answer.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      holdNothing(p);
    });

    testWidgets('a decision whose answer lands after the session ended '
        'writes nothing and asks nothing more — no re-read, no count', (
      t,
    ) async {
      final p = await filled(t);
      final answer = Completer<void>();
      server.hold('$view/approve', answer.future);
      final decided = p.detail.approve(const SalonId('provider_1'));
      await t.pump();
      expect(p.detail.acting, isTrue, reason: 'the scenario: it is out');

      await p.auth.logout();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      holdNothing(p);
      final asked = server.requests.length;

      answer.complete();
      expect(await decided, isFalse, reason: 'nobody is there to be told');
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      holdNothing(p);
      expect(
        server.requests,
        hasLength(asked),
        reason: 'no request leaves once the session is over',
      );
    });

    // The decision did reach the server. Its answer is the old session's and
    // is not written; but a page that shows that same request in a new
    // session would go on showing it undecided. It reads the request again.
    testWidgets('signed in again on the same request while its decision is '
        'still out: when the answer lands, the page reads its request again '
        'and takes nothing from the answer', (t) async {
      final p = await filled(t);
      final answer = Completer<void>();
      server.hold('$view/approve', answer.future);
      final decided = p.detail.approve(const SalonId('provider_1'));
      await t.pump();

      await p.auth.logout();
      await t.pumpAndSettle();
      holdNothing(p);
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      await settleFrames(t);
      expect(p.detail.id, 'provider_1', reason: 'the scenario: same page');
      expect(p.detail.acting, isTrue, reason: 'a decision on it is out');
      expect(p.detail.detail!.validation!.state, SalonValidationState.pending);
      final reads = server.to(view).length;
      final counts = server.requests.length;
      // What the server holds by now: the decision did reach it.
      server.detail['provider_1'] = jsonResponse(
        detailJson(
          salonStatus: 'active',
          validation: validationJson(state: 'approved', wentLive: true),
        ),
      );
      final reread = Completer<void>();
      server.hold(view, reread.future);

      answer.complete();
      expect(await decided, isFalse, reason: 'the old session’s answer');
      await t.pump();
      // Before the re-read answers: nothing of the old answer is on the page.
      expect(p.detail.detail!.validation!.state, SalonValidationState.pending);
      expect(p.queue.items, isEmpty);
      reread.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(p.detail.acting, isFalse);
      expect(server.to(view).length, greaterThan(reads));
      expect(p.detail.detail!.validation!.state, SalonValidationState.approved);
      // …and that read is all: the old answer moved no queue and no count.
      expect(server.requests.length - counts, server.to(view).length - reads);
    });

    // One decision is sent at a time: a second one waits for the first's
    // answer. If the session ends while it waits, it belongs to the session
    // that pressed it — a sign-in in between does not make it this one's.
    testWidgets('a decision that was WAITING behind another when the session '
        'ended is never sent — not even once someone is signed in again', (
      t,
    ) async {
      final p = await filled(t);
      const other = SalonId('provider_2');
      const otherApprove = '/admin/salons/provider_2/validation/approve';
      server.detail['provider_2'] = jsonResponse(
        detailJson(id: 'provider_2', name: 'Salon Deux'),
      );
      final answer = Completer<void>();
      server.hold('$view/approve', answer.future);
      final first = p.detail.approve(const SalonId('provider_1'));
      await t.pump();
      await p.detail.load(other);
      final second = p.detail.approve(other);
      await t.pump();
      expect(p.detail.acting, isTrue, reason: 'the scenario: it waits');
      expect(server.to(otherApprove), isEmpty, reason: 'the scenario');

      await p.auth.logout();
      await t.pumpAndSettle();
      holdNothing(p);
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      // (Not `pumpAndSettle`: the page it comes back to is the first
      // request's, whose decision is still out — its button turns.)
      await settleFrames(t);
      await p.detail.load(other);
      expect(p.detail.detail, isNotNull, reason: 'the scenario: it is ready');
      final firstReads = server.to(view).length;
      final queueReads = server.to(queue).length;

      answer.complete();
      expect(await first, isFalse);
      expect(await second, isFalse);
      await settleFrames(t);
      expect(t.takeException(), isNull);
      expect(server.to(otherApprove), isEmpty);
      // The first one's late answer asks for nothing either: its request is
      // not the one on this page any more.
      expect(server.to(view), hasLength(firstReads));
      // (The queue's route is the sidebar count's too.)
      expect(server.to(queue), hasLength(queueReads));
      // …and the page it was pressed on does not go on saying it is busy.
      expect(p.detail.id, other);
      expect(p.detail.acting, isFalse);
    });
  });

  // B20.1 §2.8, §5.2, §8 « Console » items 7 and 9: « Trouver par e-mail »
  // keeps the address typed and the account found in the dialog alone. When
  // the session ends under it, the dialog goes with its page, and nothing of
  // either is left — on screen, or to come back after a new sign-in.
  group('« Trouver par e-mail » closes when the session ends, and nothing of '
      'it remains', () {
    const address = 'awa@example.com';
    const created = 'Compte créé le 12 nov. 2026';

    /// The Salons list, the dialog over it, and an account found in it.
    Future<ConsoleProviders> found(WidgetTester t) async {
      final p = await open(t, '/admin/providers');
      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byType(FormDialog),
          matching: find.byType(TextField),
        ),
        address,
      );
      await t.tap(find.text('Rechercher'));
      await t.pumpAndSettle();
      expect(find.text(created), findsOneWidget, reason: 'the scenario');
      expect(find.text('Institut Plateau'), findsOneWidget);
      return p;
    }

    void nothingRemains() {
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.byType(FormDialog), findsNothing);
      expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
      expect(find.text(created), findsNothing);
      expect(find.text('Institut Plateau'), findsNothing);
      expect(find.text(address), findsNothing);
      expect(find.byType(AdminProvidersScreen), findsNothing);
    }

    testWidgets('the server ends it', (t) async {
      final p = await found(t);

      server.refusing = true;
      await p.dashboard.load(); // any action of any page
      await t.pumpAndSettle();

      nothingRemains();
      expect(find.text(kSessionEndedMessage), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('signed out under it (the dialog covers « Déconnexion »: '
        'the sign-out of another page’s action)', (t) async {
      final p = await found(t);

      await p.auth.logout();
      await t.pumpAndSettle();

      nothingRemains();
      expect(find.text(kSessionEndedMessage), findsNothing);
    });

    testWidgets('another tab signed out: on coming back to this one', (
      t,
    ) async {
      await found(t);
      await store.clear();

      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();

      nothingRemains();
    });

    testWidgets('« Déconnexion », the dialog closed first: the login, and '
        'nothing of the account', (t) async {
      await found(t);
      await t.tap(find.text('Fermer'));
      await t.pumpAndSettle();

      await t.tap(signOut());
      await t.pumpAndSettle();

      nothingRemains();
    });

    testWidgets('signed in again: the list, no dialog; opened again, the '
        'dialog is empty and asks nothing', (t) async {
      final p = await found(t);
      server.refusing = true;
      await p.dashboard.load();
      await t.pumpAndSettle();
      nothingRemains();

      server.refusing = false;
      final asked = server.to(kLookupPath).length;
      expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
      await t.pumpAndSettle();

      expect(find.byType(AdminProvidersScreen), findsOneWidget);
      expect(find.byType(FormDialog), findsNothing);
      expect(find.text(created), findsNothing);

      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      final field = t.widget<TextField>(
        find.descendant(
          of: find.byType(FormDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, isEmpty);
      expect(find.text(created), findsNothing);
      expect(server.to(kLookupPath), hasLength(asked));
    });

    testWidgets('an answer that lands after the session ended shows '
        'nowhere, and breaks nothing', (t) async {
      final p = await open(t, '/admin/providers');
      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      final answer = Completer<void>();
      server.hold(kLookupPath, answer.future);
      await t.enterText(
        find.descendant(
          of: find.byType(FormDialog),
          matching: find.byType(TextField),
        ),
        address,
      );
      await t.tap(find.text('Rechercher'));
      await t.pump();
      // (This file's server records a request twice: once as it arrives,
      // once as it is passed on.)
      expect(server.to(kLookupPath), isNotEmpty, reason: 'the scenario');

      await p.auth.logout();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.byType(FormDialog), findsNothing);

      answer.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      nothingRemains();
    });
  });

  // docs/design/admin-clients-page-erase.md §2.3, §2.14: the clients' lookup
  // goes the same way, and the list of clients is asked again after signing in.
  testWidgets('« Trouver un client par e-mail » closes when the session ends, '
      'nothing of the account stays, and signing in leads back to the list', (
    t,
  ) async {
    const created = 'Compte créé le 12 nov. 2026';
    final p = await open(t, '/admin/users');
    await t.tap(find.text(kFindByEmail));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(
        of: find.byType(FormDialog),
        matching: find.byType(TextField),
      ),
      kClientEmail,
    );
    await t.tap(find.text('Rechercher'));
    await t.pumpAndSettle();
    expect(find.text(created), findsOneWidget, reason: 'the scenario');

    server.refusing = true;
    await p.dashboard.load(); // any action of any page
    await t.pumpAndSettle();
    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(find.text(kSessionEndedMessage), findsOneWidget);
    expect(find.byType(FormDialog), findsNothing);
    expect(find.text(created), findsNothing);
    expect(p.users.items, isEmpty);

    server.refusing = false;
    expect(await p.auth.login('admin@myweli.com', 'secret'), isTrue);
    await t.pumpAndSettle();
    expect(find.byType(AdminUsersScreen), findsOneWidget);
    expect(find.byType(FormDialog), findsNothing);
    expect(drawnEmail(kClientEmail), findsOneWidget);
  });

  // `MyweliAdminApp` runs on the real service, which no test can answer for.
  test('the console installs the watch above its router', () {
    final src = File('lib/main_admin.dart').readAsStringSync();
    final watch = src.indexOf('AdminSessionWatch(');
    expect(watch, greaterThan(0));
    expect(src.indexOf('MaterialApp.router('), greaterThan(watch));
  });
}
