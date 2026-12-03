import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/router/admin_router.dart';
import 'package:myweli/core/router/app_router.dart';
import 'package:myweli/core/router/pro_router.dart';
import 'package:myweli/core/utils/booking_error_cta.dart';
import 'package:myweli/providers/admin/admin_auth_provider.dart';
import 'package:myweli/screens/provider/android/pro_android_extensions.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';

import '../support/dart_source.dart';
import '../support/secure_storage.dart';

/// Every route a screen pushes exists in the router of every app that can
/// reach that screen (docs/design/salon-location-map.md §8).
///
/// **Why this exists.** On 2026-08-22 (#491) the consumer map route was
/// renamed `/favorites` → `/carte`. Two screens kept pushing `/favorites` —
/// the salon page's « Voir sur la carte » and the one in Mes rendez-vous — and
/// for seven weeks both landed on go_router's « Page Not Found ». Nothing in
/// the suite read the target of a `push`. The salon page is also the pro
/// « Aperçu », whose router has no map at all.
///
/// **What it reads.** The code of `lib/` with comments blanked (string-aware:
/// the `//` of `'https://…'` is not a comment), then every argument of a
/// `.push(` / `.go(` / `.pushReplacement(` / `.replace(` — and `*Named(` —
/// that is not a `Navigator` call, plus every relative `Uri(path: …)`. Inside
/// those it takes every string literal starting with `/`: both branches of a
/// ternary, the default of a `??`, and the `returnTo` nested in an
/// interpolation. The path is the text before `?`; an interpolation is a
/// wildcard segment that only a `:param` can match.
///
/// **And every other path literal, wherever it is written ([scanPaths]).**
/// Until 2026-12-03 that was all it read, and « Découvrir des salons » went to
/// `/` — the website's home, copied with its twin — for four months: the call
/// was `context.go(cta.href)`, with no literal in it, and the path was a
/// constant three folders away (docs/design/salon-state-and-refusals.md §10).
/// So a path is read where it is WRITTEN — a constant, an enum, a `switch` arm,
/// a `return` —, in every file the app reaches. Under `lib/services/` a path is
/// the server's, except a `route:`.
///
/// **Against what.** The REAL routers (`AppRouter.router`, `ProRouter.router`,
/// `createAdminRouter`), walked — nested routes composed — not re-parsed. An
/// app reaches a file when its entry point imports it, transitively.
///
/// **What it cannot see.** A path put together at run time, or sent by the
/// server: the notifications' are read from the backend that writes them, below.
/// And a runtime branch: `ProviderDetailScreen` is
/// imported by the pro app for the owner « Aperçu », where every consumer
/// navigation is behind `widget.preview`. Those are [_exempt], one by one,
/// each with its reason, and an exemption that no longer matches anything
/// fails — so the table cannot quietly outlive the code. The `/carte` one is
/// held behaviourally by `salon_location_map_test.dart` (preview → the
/// map-app picker, the router never moves).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final source = {
    for (final f
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')))
      f.path.replaceAll(r'\', '/'): blankComments(f.readAsStringSync()),
  };

  final entries = {
    'consumer': 'lib/main.dart',
    'pro': 'lib/main_pro.dart',
    // The Android Pro app (pro-android-signup.md §5.1, P10): the iOS app's
    // wiring plus the fenced extensions, with its own router.
    'pro_android': 'lib/main_pro_android.dart',
    'admin': 'lib/main_admin.dart',
  };

  // Built inside the test zone: the admin router's auth provider opens an
  // HTTP client, which `flutter test` only allows there.
  late final Map<String, GoRouter> routers;
  setUpAll(() {
    routers = {
      'consumer': AppRouter.router,
      'pro': ProRouter.router,
      'pro_android': ProRouter.build(
        proAndroidExtensionsFor(TargetPlatform.android),
      ),
      'admin': createAdminRouter(AdminAuthProvider()),
    };
  });

  final reach = {
    for (final e in entries.entries) e.key: reachable(e.value, source),
  };
  final navs = {
    for (final e in source.entries) e.key: scanNavigations(e.value),
  };
  final paths = {
    for (final e in source.entries)
      e.key: scanPaths(e.value, service: e.key.startsWith('lib/services/')),
  };

  /// `app · file · path` for every path that does not resolve and is not
  /// exempt; [used] collects the exemptions that matched.
  Set<String> offenders(Set<String> used) {
    final out = <String>{};
    for (final app in entries.keys) {
      final templates = routeTemplates(routers[app]!);
      final names = routeNames(routers[app]!);
      for (final file in reach[app]!.toList()..sort()) {
        for (final nav in [...navs[file]!, ...paths[file]!]) {
          final ok = nav.isName
              ? names.contains(nav.target)
              : resolves(nav.target, templates);
          if (ok) continue;
          final shown = nav.shown;
          // The Android app runs the iOS app's screens: the same excuses.
          final excused = _exempt[app == 'pro_android' ? 'pro' : app];
          if (excused?[file]?.containsKey(shown) ?? false) {
            used.add('$app · $file · $shown');
            continue;
          }
          out.add('$app · $file · $shown');
        }
      }
    }
    return out;
  }

  group('the scanner (positive controls)', () {
    test('it finds /favorites — the target that went dead', () {
      final found = scanNavigations(
        blankComments(
          r"onTap: () => context.push('/favorites?providerId=${p.id}'),",
        ),
      );
      expect(found.map((n) => n.target), ['/favorites']);
      expect(
        resolves('/favorites', routeTemplates(AppRouter.router)),
        isFalse,
        reason: 'the consumer router no longer has it — and must say so',
      );
      expect(resolves('/carte', routeTemplates(AppRouter.router)), isTrue);
    });

    test('a comment is not code — even one that quotes a push', () {
      final src = blankComments('''
// context.push('/nowhere');
/* context.go('/nowhere-either'); */
/// Was `context.push('/favorites')`.
final u = 'https://example.com/a'; // context.go('/trailing')
''');
      expect(scanNavigations(src), isEmpty);
      // …and the URL survived: `//` inside a string is not a comment.
      expect(src, contains("'https://example.com/a'"));
    });

    test('ternaries, ?? defaults and nested returnTo are all read', () {
      final found = scanNavigations(
        blankComments(r"""
context.go(auth.isStaff ? '/pro/staff' : (widget.returnTo ?? '/pro/dashboard'));
context.go('/login?returnTo=${Uri.encodeComponent('/carte')}');
context.push(
  '/pro/clients/$id',
);
context.push(Uri(path: '/booking/confirm', queryParameters: qs).toString());
final returnUrl = Uri(path: '/booking', queryParameters: {'a': 'b'});
final api = Uri(scheme: 'https', host: 'x', path: '/not-a-route');
"""),
      ).map((n) => n.shown);
      expect(
        found,
        unorderedEquals([
          '/pro/staff',
          '/pro/dashboard',
          '/carte',
          '/login',
          '/pro/clients/{}',
          '/booking/confirm',
          '/booking/confirm', // the Uri inside the push, read once each way
          '/booking',
        ]),
      );
    });

    test('Navigator calls and API Uris are not routes', () {
      final found = scanNavigations(
        blankComments('''
Navigator.of(context).push(MaterialPageRoute(builder: (_) => X('/a')));
Navigator.push(context, MaterialPageRoute(builder: (_) => X('/b')));
final u = _uri('/providers').replace(queryParameters: {'page': '1'});
'''),
      );
      expect(found, isEmpty);
    });

    test('a named navigation is checked against route names', () {
      final found = scanNavigations(blankComments("context.goNamed('carte');"));
      expect(found.single.isName, isTrue);
      expect(routeNames(AppRouter.router), contains('carte'));
      expect(routeNames(AppRouter.router), isNot(contains('favorites')));
    });

    test('an interpolated segment matches a :param, never a literal', () {
      final t = routeTemplates(AppRouter.router);
      expect(resolves('/appointment/\u0000', t), isTrue);
      expect(resolves('/provider/\u0000', t), isTrue);
      expect(resolves('/profile/\u0000', t), isFalse);
      expect(resolves('/profile/edit', t), isTrue, reason: 'a nested route');
    });
  });

  group('a path away from its navigation (positive controls)', () {
    List<String> read(String code, {bool service = false}) => [
      for (final n in scanPaths(blankComments(code), service: service)) n.shown,
    ];

    test('the constant « Découvrir des salons » read, and the call that went '
        'there', () {
      const cta = '''
const kDiscoverSalonsCta = BookingErrorCta(
  label: 'Découvrir des salons',
  href: '/',
);
''';
      const call = 'onAction: () => context.go(gone.cta.href),';
      expect(read(cta), ['/']);
      expect(
        [...scanNavigations(cta), ...scanNavigations(call)],
        isEmpty,
        reason: 'the blind spot: neither half is a call with a path in it',
      );
      for (final app in entries.keys) {
        expect(
          resolves('/', routeTemplates(routers[app]!)),
          isFalse,
          reason: '$app has no « / »',
        );
      }
    });

    test('an enum, a switch arm, a return, a map, a default', () {
      expect(
        read(r'''
enum Tab { a(Icons.home, 'Accueil', '/home'); }
String to(Axis x) => switch (x) { Axis.a => '/pro/x/$id', _ => '/pro/y?q=1' };
String f() { return '/bookings'; }
const m = {'key': '/carte'};
String g([String at = '/providers']) => at;
'''),
        ['/home', '/pro/x/{}', '/pro/y', '/bookings', '/carte', '/providers'],
      );
    });

    test('a question about a path is not a destination, nor is a comment, the '
        'rest of a URL, or the server’s', () {
      expect(
        read(r'''
if (here.startsWith('/login') || r.contains('/x') || r.endsWith('/y')) {}
final name = source.split('/').last; final i = loc.lastIndexOf('/');
/// Was `href: '/'`.
final tiles = 'https://tiles.example/$style'
    '/{z}/{x}/{y}.png';
final api = Uri(scheme: 'https', host: 'x', path: '/v1');
final c = RefreshingHttpClient(refreshPath: '/auth/refresh');
'''),
        isEmpty,
      );
    });

    test('in a service a path is the server’s, except a `route:`', () {
      const code = '''
final res = await _client.get(_uri('/me/favorites'));
final n = AppNotification(route: '/bookings');
''';
      expect(read(code, service: true), ['/bookings']);
      expect(read(code), ['/me/favorites', '/bookings']);
    });

    test('a path ending with « / » is the beginning of a page’s', () {
      final t = routeTemplates(AppRouter.router);
      expect(resolves('/appointment/', t), isTrue);
      expect(resolves('/appointments/', t), isFalse);
      expect(resolves('/pro/', t), isFalse);
      expect(resolves('/', t), isFalse, reason: 'the beginning of them all');
    });
  });

  group('the corpus is real', () {
    test('each app reaches its screens and pushes routes', () {
      expect(source.length, greaterThan(100));
      int count(String app) =>
          reach[app]!.fold(0, (n, f) => n + navs[f]!.length);
      // Measured 2026-10-12: 50 · 68 · 7 navigations, over 205 · 236 · 68
      // reachable files. A scanner that lost a call shape drops below these.
      // 2026-11-24: the client's 13 ways into the sign-in became ONE helper
      // (`openSignIn`, consumer-signin-push.md §2.1) — 39 now, so its floor
      // moved from 40 to 35.
      expect(count('consumer'), greaterThan(35));
      expect(count('pro'), greaterThan(55));
      expect(count('pro_android'), greaterThanOrEqualTo(count('pro')));
      expect(count('admin'), greaterThan(5));
      // …and the paths written away from a call: the tab bar's four, the
      // console's menu, the « Configuration » steps, the way out of a salon
      // that is gone.
      for (final (file, path) in [
        ('lib/widgets/common/consumer_bottom_nav.dart', '/home'),
        ('lib/core/utils/booking_error_cta.dart', kDiscoverSalonsCta.href),
        (
          'lib/screens/provider/onboarding/pro_onboarding_screen.dart',
          '/pro/photos',
        ),
        ('lib/screens/admin/widgets/admin_scaffold.dart', '/admin/disputes'),
        ('lib/services/mock/mock_notification_service.dart', '/bookings'),
      ]) {
        expect(paths[file]!.map((n) => n.shown), contains(path), reason: file);
        expect(
          navs[file]!.map((n) => n.shown),
          isNot(contains(path)),
          reason: 'CONTROL: only the second reading sees it in $file',
        );
      }
      expect(reach['consumer'], contains('lib/screens/map/map_screen.dart'));
      expect(reach['pro'], isNot(contains('lib/screens/map/map_screen.dart')));
      expect(
        reach['pro'],
        contains('lib/screens/providers/provider_detail_screen.dart'),
        reason: 'the « Aperçu » — the reason this test reads per app',
      );
    });

    test('each entry point is the one its router belongs to', () {
      expect(source['lib/main.dart'], contains('AppRouter.router'));
      expect(source['lib/main_pro.dart'], contains('ProRouter.router'));
      // It hands over to main_pro.dart's runProApp, which installs the
      // router with its extensions.
      expect(source['lib/main_pro_android.dart'], contains('runProApp('));
      expect(source['lib/main_admin.dart'], contains('createAdminRouter('));
      final mains = source.entries
          .where(
            (e) => RegExp(
              r'^(?:Future<void>|void)\s+main\(',
              multiLine: true,
            ).hasMatch(e.value),
          )
          .map((e) => e.key)
          .toSet();
      expect(mains, entries.values.toSet());
    });

    test('the Android router holds the sign-up; the iOS one does not '
        '(pro-android-signup.md §8.1, P10)', () {
      expect(
        routeTemplates(routers['pro_android']!),
        contains('/pro/register'),
      );
      expect(
        routeTemplates(ProRouter.router),
        isNot(contains('/pro/register')),
      );
      expect(
        resolves('/pro/register', routeTemplates(routers['pro']!)),
        isFalse,
        reason: 'CONTROL: the iOS app has no sign-up',
      );
    });

    test('the routers are read whole, nested routes included', () {
      expect(
        routeTemplates(AppRouter.router),
        containsAll(['/carte', '/profile/data']),
      );
      expect(routeTemplates(ProRouter.router), contains('/pro/apercu'));
      expect(routeTemplates(ProRouter.router), isNot(contains('/carte')));
    });
  });

  // « Salons à valider » (B0.18 — salon-go-live-approval.md §4.1, §8.2).
  // The sidebar's entry is `context.go(item.path)` — a variable the scanner
  // cannot read — and the request is opened from an e-mail, which no screen
  // pushes: so both are asserted here, the e-mail's link read from the
  // backend that builds it.
  test('the console registers « Salons à valider » and the request the '
      'admin e-mail links to', () {
    final admin = routeTemplates(routers['admin']!);
    expect(resolves('/admin/salon-validations', admin), isTrue);
    expect(resolves('/admin/salon-validations/\u0000', admin), isTrue);
    expect(
      resolves('/admin/salon-validations', routeTemplates(ProRouter.router)),
      isFalse,
      reason: 'CONTROL: a router without it says so',
    );

    final emails = stripDartComments(
      File(
        '../backend/lib/src/email/salon_validation_emails.dart',
      ).readAsStringSync(),
    );
    final link = RegExp(
      r"'https://admin\.myweli\.com/#(/admin/[a-z-]+/)'\s*'\$\{Uri\.encodeComponent\(providerId\)\}'",
    ).firstMatch(emails);
    expect(link, isNotNull, reason: 'the backend builds the link here');
    expect(link!.group(1), '/admin/salon-validations/');
    expect(resolves('${link.group(1)}\u0000', admin), isTrue);
  });

  // A notification's route is the server's: the feed opens it as it came
  // (`NotificationsList`), a tapped push when its prefix is allowed. No path of
  // `lib/` is involved, so the backend's own are read where it writes them.
  test('the pages the server’s notifications open exist in the app that '
      'receives them', () {
    for (final (file, app, routes) in [
      (
        'messaging/booking_notifier.dart',
        'consumer',
        {'/appointment/{}', '/bookings'},
      ),
      (
        'messaging/salon_notifier.dart',
        'pro',
        {'/pro/appointment/{}', '/pro/appointments'},
      ),
      ('validation/salon_decision_notifier.dart', 'pro', {'/pro/onboarding'}),
    ]) {
      final written = scanPaths(
        blankComments(File('../backend/lib/src/$file').readAsStringSync()),
        service: false,
      );
      expect({for (final n in written) n.shown}, routes, reason: file);
      for (final n in written) {
        expect(
          resolves(n.target, routeTemplates(routers[app]!)),
          isTrue,
          reason: '$file sends ${n.shown}, which the $app app does not have',
        );
      }
    }
  });

  // …and the demo's, which no server writes: MyWeli Pro's was the client's
  // feed, and every row of it opened `/bookings`.
  test(
    'the demo’s notifications open a page of the app that shows them',
    () async {
      stubSecureStorage();
      setupDependencyInjection(); // the mocks, wired as a demo build wires them
      for (final (app, feed) in [
        ('consumer', serviceLocator.notificationService),
        ('pro', serviceLocator.proNotificationService),
      ]) {
        expect(feed, isA<MockNotificationService>(), reason: 'the scenario');
        final rows = (await feed.getNotifications()).data!;
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(
            resolves(row.route!, routeTemplates(routers[app]!)),
            isTrue,
            reason: '« ${row.title} » opens ${row.route}, not a page of $app',
          );
        }
      }
    },
  );

  test('every pushed route exists in every app that can push it', () {
    final used = <String>{};
    expect(
      offenders(used),
      isEmpty,
      reason:
          'the app reaches a path it does not register — go_router shows '
          '« Page Not Found ». Register the route, fix the path, or — only '
          'for a branch the app can never take — add it to _exempt with the '
          'reason.',
    );
  });

  test('no exemption outlives the code it excused', () {
    final used = <String>{};
    offenders(used);
    final declared = {
      for (final MapEntry(key: app, value: files) in _exempt.entries)
        for (final MapEntry(key: file, value: paths) in files.entries)
          for (final path in paths.keys) '$app · $file · $path',
    };
    expect(declared.difference(used), isEmpty);
  });
}

/// Navigations an app's import graph reaches but a runtime branch never
/// takes — `app → file → shown path → why`. Keep it short; every line is a
/// promise this test cannot check by itself.
const _exempt = <String, Map<String, Map<String, String>>>{
  'consumer': {
    'lib/core/push/push_message_handler.dart': {
      '/pro/': 'kProRoutePrefixes — MyWeli Pro’s list, in the file both share',
    },
    'lib/services/mock/mock_notification_service.dart': {
      '/pro/appointments':
          'the salon’s demo feed, MyWeli Pro’s; held below, « the demo’s '
          'notifications open »',
    },
  },
  'pro': {
    'lib/core/push/push_message_handler.dart': {
      '/appointment/': 'kConsumerRoutePrefixes — the client app’s list',
      '/bookings': 'the same',
      '/notifications': 'the same',
    },
    'lib/services/mock/mock_notification_service.dart': {
      '/bookings':
          'the client’s demo feed; held below, « the demo’s notifications '
          'open »',
    },
    // The way out of a salon that is gone, for a client. Pro reaches it through
    // the salon page, whose « Aperçu » is seeded from /me/provider and never
    // without its salon.
    'lib/core/utils/booking_error_cta.dart': {
      '/home':
          '« Découvrir des salons » — held by discover_salons_test.dart, on '
          'Pro’s own routes',
    },
    // The owner « Aperçu » (/pro/apercu → ProviderDetailScreen(preview: true)).
    'lib/screens/providers/provider_detail_screen.dart': {
      '/bookings':
          '« Voir tout » of « Vos rendez-vous ici » — the whole card is '
          '`if (!widget.preview)` (salon-rating-new-and-visits-card.md §2.3)',
      '/appointment/{}':
          'the visit tiles — same `if (!widget.preview)`; the preview shows no card',
      '/booking':
          '« Réserver » and « Réserver à nouveau » — the preview’s CTA is disabled',
      '/carte':
          '« Voir sur la carte » — `_openOnMap` opens the map-app picker when '
          '`widget.preview`; held by salon_location_map_test.dart',
      '/provider/{}/avis':
          '« Voir les N avis » — `if (!widget.preview && …)`: the preview '
          'embeds no review and Pro has no reviews route '
          '(salon-team-and-reviews.md §2.3); held by salon_preview_test.dart',
    },
    // The client's sign-in helper, reached through the salon page's heart
    // (`heart_after_sign_in.dart`), which the « Aperçu » never shows:
    // `if (!widget.preview) _favoriteAction()`. Pro's router has no
    // `/login` (consumer-signin-push.md §8).
    'lib/core/auth/open_sign_in.dart': {
      '/login':
          'the favourite heart — `if (!widget.preview) _favoriteAction()` — '
          'and a guest\'s « Signaler » (`report_review_flow.dart`), whose '
          '`onReport` is null in the preview (salon-team-and-reviews.md §2.6)',
      '/home': '`safeReturnTo`, which only the client’s sign-in asks',
    },
    // ProSplashScreen reads one constant, `SplashScreen.animationWidth`; the
    // consumer splash itself is never built in the pro app.
    'lib/screens/splash/splash_screen.dart': {
      '/home': 'constant-only import (SplashScreen.animationWidth)',
    },
  },
};

/// One navigation target: a path (or a route name, [isName]) as written,
/// interpolations as `\u0000`.
class Nav {
  Nav(this.target, {this.isName = false});
  final String target;
  final bool isName;

  /// The target as a person reads it — `/appointment/{}`.
  String get shown => target.replaceAll('\u0000', '{}');

  @override
  String toString() => shown;
}

/// Every route template of [router] — nested paths composed onto their
/// parent's.
List<String> routeTemplates(GoRouter router) {
  final out = <String>[];
  void walk(List<RouteBase> routes, String parent) {
    for (final route in routes) {
      var here = parent;
      if (route is GoRoute) {
        here = route.path.startsWith('/')
            ? route.path
            : '${parent == '/' ? '' : parent}/${route.path}';
        out.add(here);
      }
      walk(route.routes, here);
    }
  }

  walk(router.configuration.routes, '');
  return out;
}

Set<String> routeNames(GoRouter router) {
  final out = <String>{};
  void walk(List<RouteBase> routes) {
    for (final route in routes) {
      if (route is GoRoute && route.name != null) out.add(route.name!);
      walk(route.routes);
    }
  }

  walk(router.configuration.routes);
  return out;
}

/// Does [path] (`\u0000` = an interpolation) land on one of [templates]?
/// A `:param` takes any non-empty segment; an interpolated segment matches a
/// `:param` only — `/profile/$x` is not `/profile/edit` just because it
/// might be.
///
/// A path ending with `/` is the beginning of one (`/appointment/`, the routes
/// a push may open): some template must continue it. `/` alone is not — it
/// begins them all, and is the page go_router's own error page sends to.
bool resolves(String path, Iterable<String> templates) {
  if (path.length > 1 && path.endsWith('/')) {
    return templates.any((t) => t.startsWith(path));
  }
  final segments = path.split('/');
  for (final t in templates) {
    final ts = t.split('/');
    if (ts.length != segments.length) continue;
    var ok = true;
    for (var k = 0; k < ts.length && ok; k++) {
      if (ts[k].startsWith(':')) {
        ok = segments[k].isNotEmpty;
      } else {
        ok = segments[k] == ts[k];
      }
    }
    if (ok) return true;
  }
  return false;
}

/// The files [entry] imports, transitively (`import`/`export`/`part`, relative
/// or `package:myweli/`). [source] is comment-blanked.
Set<String> reachable(String entry, Map<String, String> source) {
  final directive = RegExp(
    r'^\s*(?:import|export|part)\s+([^;]+);',
    multiLine: true,
  );
  final uri = RegExp(r"""['"]([^'"]+\.dart)['"]""");
  final seen = {entry};
  final todo = [entry];
  while (todo.isNotEmpty) {
    final file = todo.removeLast();
    final dir = file.substring(0, file.lastIndexOf('/'));
    for (final d in directive.allMatches(source[file] ?? '')) {
      for (final u in uri.allMatches(d.group(1)!)) {
        final target = _resolve(dir, u.group(1)!);
        if (target != null && source.containsKey(target) && seen.add(target)) {
          todo.add(target);
        }
      }
    }
  }
  return seen;
}

String? _resolve(String dir, String uri) {
  if (uri.startsWith('package:myweli/')) {
    return 'lib/${uri.substring('package:myweli/'.length)}';
  }
  if (uri.contains(':')) return null; // dart:, other packages
  final parts = [...dir.split('/'), ...uri.split('/')];
  final out = <String>[];
  for (final p in parts) {
    if (p == '..') {
      out.removeLast();
    } else if (p != '.' && p.isNotEmpty) {
      out.add(p);
    }
  }
  return out.join('/');
}

final _navCall = RegExp(
  r'\.(push|go|pushReplacement|replace|pushNamed|goNamed|pushReplacementNamed|replaceNamed)\s*(?:<[^<>()]*>)?\s*\(',
);
final _navigatorReceiver = RegExp(
  r'\bNavigator(?:\s*\.\s*of\s*\([^()]*\))?\s*$',
);
final _relativeUri = RegExp(r'(?<![\w.])Uri\s*\(');

/// The navigations in [code] (comment-blanked).
List<Nav> scanNavigations(String code) {
  final out = <Nav>[];
  for (final m in _navCall.allMatches(code)) {
    final before = code.substring(max(0, m.start - 80), m.start);
    if (_navigatorReceiver.hasMatch(before)) continue;
    final open = m.end - 1;
    final args = code.substring(open + 1, _closeParen(code, open));
    if (m.group(1)!.endsWith('Named')) {
      final first = RegExp(r'''^\s*['"]''').hasMatch(args)
          ? stringLiterals(args).firstOrNull
          : null;
      if (first != null) out.add(Nav(first, isName: true));
      continue;
    }
    for (final s in stringLiterals(args)) {
      if (s.startsWith('/')) out.add(Nav(_pathOf(s)));
    }
  }
  // An app location built as a relative Uri, then pushed as a string.
  for (final m in _relativeUri.allMatches(code)) {
    final open = m.end - 1;
    final args = code.substring(open + 1, _closeParen(code, open));
    if (RegExp(r'\b(?:scheme|host)\s*:').hasMatch(args)) continue;
    final path = RegExp(r'''\bpath\s*:\s*(?=['"])''').firstMatch(args);
    if (path == null) continue;
    final s = stringLiterals(args.substring(path.end)).firstOrNull;
    if (s != null && s.startsWith('/')) out.add(Nav(_pathOf(s)));
  }
  return out;
}

final _askedOf = RegExp(
  r'\.(?:startsWith|endsWith|contains|split|indexOf|lastIndexOf)\s*\(\s*$',
);
final _refreshPath = RegExp(r'\brefreshPath\s*[:=]\s*$', caseSensitive: false);
final _afterALiteral = RegExp(r'''['"]\s*$''');
final _routeValue = RegExp(r'\broute\s*:\s*$');

/// Every path literal of [code] (comment-blanked), wherever it is written.
///
/// Not a path to a page: what a string method is asked about
/// (`here.startsWith('/login')`), the rest of a literal begun just before, the
/// `path:` of a Uri with a host, the server's session path (`refreshPath`). In
/// a [service] a path is the server's, unless it is a `route:`.
List<Nav> scanPaths(String code, {required bool service}) {
  // The arguments of every Uri that names a host.
  final elsewhere = [
    for (final m in _relativeUri.allMatches(code))
      if ((m.end, _closeParen(code, m.end - 1)) case (final from, final to)
          when RegExp(
            r'\b(?:scheme|host)\s*:',
          ).hasMatch(code.substring(from, to)))
        (from, to),
  ];
  final found = <(int, String)>[];
  _DartWalker(
    code,
    onString: (start, text) => found.add((start, text)),
  ).code(0);
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final (at, text) in found)
      if (text.startsWith('/') &&
          _isAPage(code.substring(max(0, at - 80), at), service: service) &&
          !elsewhere.any((u) => u.$1 <= at && at < u.$2))
        Nav(_pathOf(text)),
  ];
}

bool _isAPage(String before, {required bool service}) => service
    ? _routeValue.hasMatch(before)
    : !_askedOf.hasMatch(before) &&
          !_refreshPath.hasMatch(before) &&
          !_afterALiteral.hasMatch(before);

String _pathOf(String literal) {
  final cut = literal.indexOf(RegExp(r'[?#]'));
  return cut < 0 ? literal : literal.substring(0, cut);
}

/// [src] with every comment replaced by spaces — same length, newlines kept.
/// String-aware, interpolations included.
String blankComments(String src) {
  final out = src.split('');
  _DartWalker(
    src,
    onComment: (from, to) {
      for (var k = from; k < to; k++) {
        if (out[k] != '\n') out[k] = ' ';
      }
    },
  ).code(0);
  return out.join();
}

/// The static text of every string literal in [code], nested ones (inside
/// `${…}`) included; each interpolation is `\u0000`.
List<String> stringLiterals(String code) {
  final found = <(int, String)>[];
  _DartWalker(
    code,
    onString: (start, text) => found.add((start, text)),
  ).code(0);
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final f in found) f.$2];
}

/// The index of the `)` closing the `(` at [open] — strings skipped.
int _closeParen(String code, int open) {
  var depth = 0;
  var i = open;
  final walker = _DartWalker(code);
  while (i < code.length) {
    final c = code[i];
    if (c == "'" || c == '"') {
      i = walker.string(i, raw: false);
      continue;
    }
    if (c == 'r' &&
        i + 1 < code.length &&
        (code[i + 1] == "'" || code[i + 1] == '"') &&
        !_DartWalker._ident(code[i - 1])) {
      i = walker.string(i + 1, raw: true);
      continue;
    }
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return i;
    i++;
  }
  return code.length;
}

/// A just-enough Dart lexer: comments, strings (single, double, triple, raw)
/// and `${…}` / `$name` interpolations, which contain code.
class _DartWalker {
  _DartWalker(this.s, {this.onComment, this.onString});

  final String s;
  final void Function(int from, int to)? onComment;
  final void Function(int start, String text)? onString;

  static bool _ident(String c) => RegExp(r'[A-Za-z0-9_]').hasMatch(c);
  static bool _identStart(String c) => RegExp(r'[A-Za-z_]').hasMatch(c);

  /// Code from [i] to the end — or, [interpolation], past the `}` closing
  /// it. Returns where it stopped.
  int code(int i, {bool interpolation = false}) {
    var depth = 0;
    while (i < s.length) {
      final c = s[i];
      if (s.startsWith('//', i)) {
        final nl = s.indexOf('\n', i);
        final end = nl < 0 ? s.length : nl;
        onComment?.call(i, end);
        i = end;
      } else if (s.startsWith('/*', i)) {
        var d = 1;
        var j = i + 2;
        while (j < s.length && d > 0) {
          if (s.startsWith('/*', j)) {
            d++;
            j += 2;
          } else if (s.startsWith('*/', j)) {
            d--;
            j += 2;
          } else {
            j++;
          }
        }
        onComment?.call(i, j);
        i = j;
      } else if (c == "'" || c == '"') {
        i = string(i, raw: false);
      } else if (c == 'r' &&
          i + 1 < s.length &&
          (s[i + 1] == "'" || s[i + 1] == '"') &&
          (i == 0 || !_ident(s[i - 1]))) {
        i = string(i + 1, raw: true);
      } else if (c == '{') {
        depth++;
        i++;
      } else if (c == '}') {
        if (interpolation && depth == 0) return i + 1;
        depth--;
        i++;
      } else {
        i++;
      }
    }
    return i;
  }

  /// The literal whose opening quote is at [i]; returns the index past it.
  int string(int i, {required bool raw}) {
    final start = i;
    final q = s[i];
    final close = s.startsWith(q * 3, i) ? q * 3 : q;
    i += close.length;
    final text = StringBuffer();
    while (i < s.length) {
      if (s.startsWith(close, i)) {
        onString?.call(start, text.toString());
        return i + close.length;
      }
      final c = s[i];
      if (close.length == 1 && c == '\n') break; // unterminated
      if (!raw && c == r'\') {
        text.write(s.substring(i, min(i + 2, s.length)));
        i += 2;
        continue;
      }
      if (!raw && c == r'$' && i + 1 < s.length) {
        if (s[i + 1] == '{') {
          text.write('\u0000');
          i = code(i + 2, interpolation: true);
          continue;
        }
        if (_identStart(s[i + 1])) {
          text.write('\u0000');
          i++;
          while (i < s.length && _ident(s[i])) {
            i++;
          }
          continue;
        }
      }
      text.write(c);
      i++;
    }
    onString?.call(start, text.toString());
    return i;
  }
}
