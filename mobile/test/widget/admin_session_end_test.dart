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
import 'package:myweli/screens/admin/admin_dashboard_screen.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validation_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_session_watch.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/widgets/common/brand_loader.dart';

import '../support/admin_console.dart';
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

  // `MyweliAdminApp` runs on the real service, which no test can answer for.
  test('the console installs the watch above its router', () {
    final src = File('lib/main_admin.dart').readAsStringSync();
    final watch = src.indexOf('AdminSessionWatch(');
    expect(watch, greaterThan(0));
    expect(src.indexOf('MaterialApp.router('), greaterThan(watch));
  });
}
