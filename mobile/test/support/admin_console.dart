/// The admin console's screens on a fake server — for the « Salons à
/// valider » widget, a11y and golden tests (B0.18,
/// docs/design/salon-go-live-approval.md §4, §8.2).
///
/// [FakeAdminServer] answers the console's routes the way the backend builds
/// them (test/support/admin_salon_validation_fixtures.dart), or — with
/// [FakeAdminServer.oldBackend] — the way TODAY's production server does: it
/// predates B0.18, so the new routes are dart_frog's plain-text 404, the
/// overview has no `providers.pendingValidation`, and « Lever la suspension »
/// answers the whole salon (`f36963a9:backend/routes/admin/providers/[id]/
/// restore.dart` → `_setStatus` → the stored provider, no `reason` key).
///
/// **B20.1** (docs/design/admin-salons-list-owner.md §8, « Console » item 0):
/// the Salons list is answered per query ([FakeAdminServer.providersFor],
/// [FakeAdminServer.providersResponder]) and its rows carry their `owner`;
/// « Trouver par e-mail » ([FakeAdminServer.lookup]); a server that does not
/// answer at all ([FakeAdminServer.offline], [FakeAdminServer.unreachable]);
/// the salon page's fixture has its validation view (`detail['provider_9']`);
/// « Clients » and « Journal » have their stores, routes and answers; and
/// the clipboard can be read, or told to refuse ([mockClipboard]).
///
/// **The client routes** (docs/design/admin-clients-page-erase.md §8.5) are
/// each explicit, a wrong verb included: the default answer to a path nobody
/// scripted is 404 `not_found`, which there means « the client is gone ».
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/router/admin_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_audit_provider.dart';
import 'package:myweli/providers/admin/admin_auth_provider.dart';
import 'package:myweli/providers/admin/admin_dashboard_provider.dart';
import 'package:myweli/providers/admin/admin_dispute_detail_provider.dart';
import 'package:myweli/providers/admin/admin_disputes_provider.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/providers/admin/admin_providers_provider.dart';
import 'package:myweli/providers/admin/admin_salon_validation_count_provider.dart';
import 'package:myweli/providers/admin/admin_salon_validation_detail_provider.dart';
import 'package:myweli/providers/admin/admin_salon_validations_provider.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/providers/admin/admin_users_provider.dart';
import 'package:myweli/screens/admin/admin_audit_screen.dart';
import 'package:myweli/screens/admin/admin_dashboard_screen.dart';
import 'package:myweli/screens/admin/admin_dispute_detail_screen.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/admin_providers_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validation_detail_screen.dart';
import 'package:myweli/screens/admin/admin_salon_validations_screen.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/admin_users_screen.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'admin_clients_fixtures.dart';
import 'admin_salon_validation_fixtures.dart';
import 'admin_salons_fixtures.dart';
import 'fonts.dart';
import 'pump_app.dart';
import 'surface.dart';

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// dart_frog's answer to a route it does not have — plain text, no `error`.
http.Response routeNotFound() => http.Response('Route not found', 404);

/// What one `GET /admin/providers` asked: the tab (`status`, null for
/// « Tous »), the search (`q`, `''` for none) and the page (1 when unsaid).
/// A record, so two equal queries are one key of
/// [FakeAdminServer.providersFor].
typedef ProvidersQuery = ({String? status, String q, int page});

/// The console's backend, scripted. Every field is the answer to one route;
/// [requests] records what the console asked, in order — each with its whole
/// web address (`url`) and its body.
class FakeAdminServer {
  FakeAdminServer({this.oldBackend = false});

  /// Today's production server: before B0.18. Older than B20.1's backend
  /// too: its Salons rows have no `owner` key.
  final bool oldBackend;

  final requests = <http.Request>[];

  /// Asked first, for EVERY request: an answer here wins over every field
  /// below; null lets the request through to them.
  http.Response? Function(http.Request request)? respond;

  /// Nothing answers, on any route: the client's call throws, as a browser
  /// with no network does. The console reads it as « Pas de connexion ».
  bool offline = false;

  /// The paths (`/admin/providers`, …) nothing answers on, while the others
  /// do. A path stays cut until it is removed.
  final unreachable = <String>{};

  /// One answer per tab (`?state=`).
  final queue = <String, http.Response>{
    'pending': jsonResponse(queuePage()),
    'refused': jsonResponse(queuePage(items: [], total: 0)),
    'approved': jsonResponse(queuePage(items: [], total: 0)),
  };

  /// The sidebar's count (`?state=pending&pageSize=1`).
  http.Response count = jsonResponse(queuePage(total: 3));

  /// `GET /admin/salons/{id}/validation`, per id. `provider_9` is the salon
  /// page's fixture ([suspendedSalonRow]): the page reads its « Propriétaire »
  /// card from this route (B20.1 §2.9).
  final detail = <String, http.Response>{
    'provider_1': jsonResponse(detailJson()),
    'provider_9': jsonResponse(salonPageValidationJson()),
  };

  http.Response approve = jsonResponse({
    'salonStatus': 'active',
    'validation': validationJson(
      state: 'approved',
      wentLive: true,
      decidedAt: '2026-11-12T10:00:00.000Z',
    ),
  });

  http.Response refuse = jsonResponse({
    'validation': validationJson(
      state: 'refused',
      decidedAt: '2026-11-12T10:00:00.000Z',
      refusal: {'code': 'photos', 'note': null, 'final': false},
    ),
  });

  /// `POST /admin/providers/{id}/restore` — B0.18's `{status, reason}`.
  http.Response restore = jsonResponse({'status': 'active', 'reason': null});

  /// `GET /admin/providers` (the salons list): the answer to every query
  /// that [providersResponder] and [providersFor] leave unanswered. Its one
  /// row carries its `owner`, except on [oldBackend].
  late http.Response providers = jsonResponse(
    providersPage(
      items: [suspendedSalonRow(owner: oldBackend ? kNoOwnerKey : kUsualOwner)],
    ),
  );

  /// `GET /admin/providers`, per query: one tab, one search, one page.
  final providersFor = <ProvidersQuery, http.Response>{};

  /// `GET /admin/providers`, computed: asked before [providersFor]; null
  /// falls through to it, then to [providers].
  http.Response? Function(ProvidersQuery query)? providersResponder;

  /// The query a `GET /admin/providers` carried in its web address.
  static ProvidersQuery queryOf(Uri url) => (
    status: url.queryParameters['status'],
    q: url.queryParameters['q'] ?? '',
    page: int.tryParse(url.queryParameters['page'] ?? '') ?? 1,
  );

  /// Every query the Salons list asked, in order.
  List<ProvidersQuery> get providersQueries => [
    for (final r in to('/admin/providers')) queryOf(r.url),
  ];

  /// `POST /admin/provider-accounts/lookup` (« Trouver par e-mail »). For
  /// « no account »: `jsonResponse({'error': 'not_found'}, 404)`.
  http.Response lookup = jsonResponse(lookupJson());

  /// The JSON bodies « Trouver par e-mail » sent, in order.
  List<Map<String, dynamic>> get lookupBodies => [
    for (final r in to(kLookupPath)) bodyOf(r),
  ];

  /// `GET /admin/users` (« Clients »), whatever the tab and the search.
  http.Response users = jsonResponse(clientsPage());

  /// `GET /admin/users/{id}` (a client's page), per id: an id with no answer
  /// here does not exist (404 `not_found`).
  final clientDetail = <String, http.Response>{
    'user_1': jsonResponse(clientDetailJson()),
  };

  /// `POST /admin/users/lookup` (« Trouver un client par e-mail »).
  http.Response clientLookup = jsonResponse(clientLookupJson());

  /// `POST /admin/users/{id}/ban`; null answers the client of the path,
  /// banned. [clientDetail] is not moved by it, nor by the two below: a test
  /// that reads the page after a write scripts it.
  http.Response? ban;

  /// `POST /admin/users/{id}/unban`; null answers the client of the path,
  /// active, its suspension lifted.
  http.Response? unban;

  /// `DELETE /admin/users/{id}/erase`: 204, no body.
  http.Response erase = http.Response('', 204);

  /// `POST /admin/disputes`.
  http.Response openDispute = jsonResponse({'id': 'd1', 'status': 'open'});

  /// `GET /admin/disputes`, whatever the filter.
  http.Response disputes = jsonResponse({'items': <Object>[], 'total': 0});

  /// `GET /admin/disputes/{id}`, per id.
  final disputeDetail = <String, http.Response>{
    'd1': jsonResponse(disputeDetailJson()),
  };

  List<Map<String, dynamic>> _bodies(String method, RegExp path) => [
    for (final r in requests)
      if (r.method == method && path.hasMatch(r.url.path)) bodyOf(r),
  ];

  /// The JSON bodies each client write sent, in order.
  List<Map<String, dynamic>> get banBodies =>
      _bodies('POST', RegExp(r'^/admin/users/[^/]+/ban$'));
  List<Map<String, dynamic>> get eraseBodies =>
      _bodies('DELETE', RegExp(r'^/admin/users/[^/]+/erase$'));
  List<Map<String, dynamic>> get disputeBodies =>
      _bodies('POST', RegExp(r'^/admin/disputes$'));

  /// The JSON bodies the client lookup sent, in order.
  List<Map<String, dynamic>> get clientLookupBodies => [
    for (final r in to(kClientLookupPath)) bodyOf(r),
  ];

  /// `GET /admin/audit` (« Journal »), for every page [auditFor] leaves
  /// unanswered.
  http.Response audit = jsonResponse(auditPage());

  /// `GET /admin/audit`, per `page`.
  final auditFor = <int, http.Response>{};

  /// `GET /admin/providers/{id}` (a salon's page), per id, as [detail] is:
  /// an id with no answer here does not exist (404 `not_found`).
  final providerDetail = <String, http.Response>{
    'provider_9': jsonResponse({
      ...suspendedSalonRow(),
      'bookings': salonBookingsJson(),
      'recentAppointments': <Object>[],
    }),
  };

  /// `POST /admin/providers/{id}/suspend`; null answers the salon of the
  /// path, suspended.
  http.Response? suspend;

  /// `POST /admin/providers/{id}/feature`; null answers the salon of the
  /// path with the `featured` that was asked for.
  http.Response? feature;

  /// `POST /admin/providers/{id}/subscription/paid`: the offer after the
  /// payment. [detail] and [providerDetail] are not moved by it: a test that
  /// reads the page after a payment scripts them.
  http.Response paid = jsonResponse(paidOfferJson());

  /// The JSON bodies the payments sent, in order.
  List<Map<String, dynamic>> get paidBodies => [
    for (final r in requests)
      if (r.url.path.endsWith('/subscription/paid')) bodyOf(r),
  ];

  /// `GET /admin/analytics/overview`.
  http.Response? overview;

  /// Holds the next answer to [path] until completed — a request still out.
  final _held = <String, Future<void>>{};
  void hold(String path, Future<void> until) => _held[path] = until;

  /// [hold], for the next request [matches] accepts: one page of a list, one
  /// tab — a late answer among others that come in time.
  final _heldWhere = <(bool Function(http.Request), Future<void>)>[];
  void holdWhere(bool Function(http.Request r) matches, Future<void> until) =>
      _heldWhere.add((matches, until));

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    final held = _held.remove(r.url.path);
    if (held != null) await held;
    final at = _heldWhere.indexWhere((h) => h.$1(r));
    if (at >= 0) await _heldWhere.removeAt(at).$2;
    // Read when the answer is due, not when the request left: a connection
    // can drop while a request is out.
    if (offline || unreachable.contains(r.url.path)) {
      throw http.ClientException('no connection (scripted)', r.url);
    }
    return respond?.call(r) ?? _answer(r);
  });

  http.Response _answer(http.Request r) {
    final path = r.url.path;
    if (path == kLookupPath) {
      if (r.method != 'POST') {
        return jsonResponse({'error': 'method_not_allowed'}, 405);
      }
      return lookup;
    }
    final client = _clientAnswer(r);
    if (client != null) return client;
    if (path == '/admin/audit') {
      final page = int.tryParse(r.url.queryParameters['page'] ?? '') ?? 1;
      return auditFor[page] ?? audit;
    }
    final newRoute =
        path == '/admin/salon-validations' || path.startsWith('/admin/salons/');
    if (oldBackend && newRoute) return routeNotFound();
    if (path == '/admin/salon-validations') {
      if (r.url.queryParameters['pageSize'] == '1') return count;
      return queue[r.url.queryParameters['state']] ?? routeNotFound();
    }
    final validation = RegExp(
      r'^/admin/salons/([^/]+)/validation(?:/(approve|refuse))?$',
    ).firstMatch(path);
    if (validation != null) {
      final id = Uri.decodeComponent(validation.group(1)!);
      return switch (validation.group(2)) {
        'approve' => approve,
        'refuse' => refuse,
        _ => detail[id] ?? jsonResponse({'error': 'not_found'}, 404),
      };
    }
    if (RegExp(r'^/admin/providers/[^/]+/restore$').hasMatch(path)) {
      if (oldBackend) {
        return jsonResponse({...suspendedSalonRow(), 'status': 'active'});
      }
      return restore;
    }
    final action = RegExp(
      r'^/admin/providers/([^/]+)/(suspend|feature|subscription/paid)$',
    ).firstMatch(path);
    if (action != null) {
      final id = Uri.decodeComponent(action.group(1)!);
      return switch (action.group(2)) {
        'suspend' => suspend ?? jsonResponse(suspendedSalonRow(id: id)),
        'feature' =>
          feature ??
              jsonResponse({
                ...suspendedSalonRow(id: id),
                'featured': bodyOf(r)['featured'],
              }),
        _ => paid,
      };
    }
    if (path == '/admin/auth/login') {
      return jsonResponse({'accessToken': 'tok', 'refreshToken': 'r'});
    }
    if (path == '/admin/providers') {
      final query = queryOf(r.url);
      return providersResponder?.call(query) ??
          providersFor[query] ??
          providers;
    }
    final salon = RegExp(r'^/admin/providers/([^/]+)$').firstMatch(path);
    if (salon != null) {
      return providerDetail[Uri.decodeComponent(salon.group(1)!)] ??
          jsonResponse({'error': 'not_found'}, 404);
    }
    if (path == '/admin/analytics/overview') {
      return overview ??
          jsonResponse({
            'providers': {
              'active': 4,
              'suspended': 1,
              if (!oldBackend) 'pendingValidation': 3,
            },
            'verification': {'pending': 2, 'verified': 5},
            'users': {'active': 10, 'banned': 0},
            'bookings': {'total': 20, 'completed': 12},
            'guardrails': {'noShowRate': 0.1, 'cancellationRate': 0.05},
            'disputes': {'open': 1},
            'reportedReviews': 0,
          });
    }
    return jsonResponse({'error': 'not_found'}, 404);
  }

  /// The client routes and the disputes'; null for any other path.
  http.Response? _clientAnswer(http.Request r) {
    final path = r.url.path;
    http.Response only(String method, http.Response Function() answer) =>
        r.method == method
        ? answer()
        : jsonResponse({'error': 'method_not_allowed'}, 405);
    http.Response missing() => jsonResponse({'error': 'not_found'}, 404);

    if (path == '/admin/users') return only('GET', () => users);
    if (path == kClientLookupPath) return only('POST', () => clientLookup);
    if (path == '/admin/disputes') {
      return r.method == 'POST' ? openDispute : only('GET', () => disputes);
    }
    final one = RegExp(
      r'^/admin/(users|disputes)/([^/]+)(?:/(ban|unban|erase))?$',
    ).firstMatch(path);
    if (one == null) return null;
    final id = Uri.decodeComponent(one.group(2)!);
    if (one.group(1) == 'disputes') {
      return one.group(3) == null
          ? only('GET', () => disputeDetail[id] ?? missing())
          : null;
    }
    return switch (one.group(3)) {
      'ban' => only(
        'POST',
        () => ban ?? jsonResponse(clientStatusJson(id: id)),
      ),
      'unban' => only(
        'POST',
        () => unban ?? jsonResponse(clientStatusJson(id: id, status: 'active')),
      ),
      'erase' => only('DELETE', () => erase),
      _ => only('GET', () => clientDetail[id] ?? missing()),
    };
  }

  /// The requests to [path], in order.
  List<http.Request> to(String path) => [
    for (final r in requests)
      if (r.url.path == path) r,
  ];

  /// Every web address the console asked, whole — path AND query — in order:
  /// what a host's request log would hold (B20.1 §2.6, §6: no address of a
  /// person may be in one).
  List<Uri> get uris => [for (final r in requests) r.url];

  /// A request's JSON body; empty for a request that sent none.
  static Map<String, dynamic> bodyOf(http.Request r) => r.body.isEmpty
      ? const <String, dynamic>{}
      : (jsonDecode(r.body) as Map).cast<String, dynamic>();
}

/// `POST` here: « Trouver par e-mail ».
const kLookupPath = '/admin/provider-accounts/lookup';

/// `POST` here: « Trouver un client par e-mail ».
const kClientLookupPath = '/admin/users/lookup';

/// A suspended salon as the admin providers list returns it. [owner] as in
/// [salonRow]; by default the row has NO `owner` key, which is also what
/// `GET /admin/providers/{id}` (the salon's page) answers: only the list
/// carries the owner (B20.1 §3.1).
Map<String, dynamic> suspendedSalonRow({
  String id = 'provider_9',
  Object? owner = kNoOwnerKey,
}) => {
  'id': id,
  'name': 'Salon Suspendu',
  'commune': 'Plateau',
  'status': 'suspended',
  'featured': false,
  'rating': 4.5,
  'phoneNumber': '+2250707070707',
  if (!identical(owner, kNoOwnerKey))
    'owner': identical(owner, kUsualOwner) ? ownerJson() : owner,
};

/// `GET /admin/salons/provider_9/validation`: the validation view of the
/// salon page's fixture ([suspendedSalonRow]) — the same salon, and the owner
/// the Salons list shows for it. [owner], [noOwner] and [offer] as in
/// [detailJson].
Map<String, dynamic> salonPageValidationJson({
  Map<String, dynamic>? owner,
  bool noOwner = false,
  Object? offer = kUsualOffer,
}) {
  final base = detailJson(
    id: 'provider_9',
    name: 'Salon Suspendu',
    salonStatus: 'suspended',
    owner: owner,
    noOwner: noOwner,
    offer: offer,
  );
  return {
    ...base,
    'salon': {...base['salon'] as Map<String, dynamic>, 'commune': 'Plateau'},
  };
}

/// The providers a console screen reads, each on [server].
class ConsoleProviders {
  ConsoleProviders(FakeAdminServer server, InMemorySessionStore store)
    : service = AdminService(
        client: server.client,
        baseUrl: 'http://x',
        store: store,
      ) {
    // First: the Salons and the Clients lists, a salon's and a client's page,
    // the queue and a request's page hear the session's end from it. Not
    // `main_admin.dart`'s wiring to the letter: there the stores are made
    // on first use, and the sidebar's count is given the session too. That
    // file's own wiring is read by test/infra/admin_session_end_guard_test.
    auth = AdminAuthProvider(service: service);
    count = AdminSalonValidationCountProvider(service: service);
    queue = AdminSalonValidationsProvider(service: service, auth: auth);
    detail = AdminSalonValidationDetailProvider(
      service: service,
      queue: queue,
      count: count,
      auth: auth,
    );
    providers = AdminProvidersProvider(
      service: service,
      validationCount: count,
      auth: auth,
    );
    providerDetail = AdminProviderDetailProvider(
      service: service,
      validationCount: count,
      auth: auth,
    );
    dashboard = AdminDashboardProvider(service: service);
    disputes = AdminDisputesProvider(service: service);
    disputeDetail = AdminDisputeDetailProvider(service: service);
    users = AdminUsersProvider(service: service, auth: auth);
    userDetail = AdminUserDetailProvider(service: service, auth: auth);
    audit = AdminAuditProvider(service: service);
  }

  final AdminService service;
  late final AdminSalonValidationCountProvider count;
  late final AdminSalonValidationsProvider queue;
  late final AdminSalonValidationDetailProvider detail;
  late final AdminProvidersProvider providers;
  late final AdminProviderDetailProvider providerDetail;
  late final AdminDashboardProvider dashboard;
  late final AdminDisputesProvider disputes;
  late final AdminDisputeDetailProvider disputeDetail;
  late final AdminUsersProvider users;
  late final AdminUserDetailProvider userDetail;
  late final AdminAuditProvider audit;
  late final AdminAuthProvider auth;

  /// [withCount] false leaves the count provider out of the tree — a
  /// console (or a test) built without it: the sidebar must still render.
  List<SingleChildWidget> list({bool withCount = true}) => [
    ChangeNotifierProvider.value(value: auth),
    if (withCount) ChangeNotifierProvider.value(value: count),
    ChangeNotifierProvider.value(value: queue),
    ChangeNotifierProvider.value(value: detail),
    ChangeNotifierProvider.value(value: providers),
    ChangeNotifierProvider.value(value: providerDetail),
    ChangeNotifierProvider.value(value: dashboard),
    ChangeNotifierProvider.value(value: disputes),
    ChangeNotifierProvider.value(value: disputeDetail),
    ChangeNotifierProvider.value(value: users),
    ChangeNotifierProvider.value(value: userDetail),
    ChangeNotifierProvider.value(value: audit),
  ];
}

/// A session the console's client reads its bearer from.
Future<InMemorySessionStore> signedInStore() async {
  final store = InMemorySessionStore();
  await store.save(jsonEncode({'token': 'tok', 'refreshToken': 'r'}));
  return store;
}

/// The console's routes this slice touches, on the real screens; any other
/// place is a labelled stub, so a navigation is visible in the tree.
GoRouter consoleRouter(String location) => GoRouter(
  initialLocation: location,
  routes: [
    GoRoute(
      path: '/admin/dashboard',
      builder: (_, _) => const AdminDashboardScreen(),
    ),
    GoRoute(
      path: '/admin/salon-validations',
      builder: (_, _) => const AdminSalonValidationsScreen(),
    ),
    GoRoute(
      path: '/admin/salon-validations/:id',
      builder: (_, state) => AdminSalonValidationDetailScreen(
        id: SalonId(state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: '/admin/providers',
      builder: (_, _) => const AdminProvidersScreen(),
    ),
    GoRoute(
      path: '/admin/providers/:id',
      builder: (_, state) =>
          AdminProviderDetailScreen(id: SalonId(state.pathParameters['id']!)),
    ),
    GoRoute(path: '/admin/users', builder: (_, _) => const AdminUsersScreen()),
    GoRoute(
      path: '/admin/users/:id',
      builder: (_, state) =>
          AdminUserDetailScreen(id: ClientId(state.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/admin/disputes/:id',
      builder: (_, state) =>
          AdminDisputeDetailScreen(id: state.pathParameters['id']!),
    ),
    GoRoute(path: '/admin/audit', builder: (_, _) => const AdminAuditScreen()),
    GoRoute(
      path: '/admin/kyc/:id',
      builder: (_, state) =>
          Scaffold(body: Text('KYC ${state.pathParameters['id']}')),
    ),
  ],
);

/// The pages the console has open, bottom to top, by their paths: a page
/// opened over another adds one, « Retour » takes one.
List<String> openPages(WidgetTester tester) {
  final shown = GoRouter.of(
    tester.element(find.byType(Navigator).first),
  ).routerDelegate.currentConfiguration;
  return [
    for (final match in shown.matches)
      match is ImperativeRouteMatch ? match.matches.uri.path : shown.uri.path,
  ];
}

/// The icon button a screen reader hears as [name]: its icon carries the name,
/// its tooltip being shorter.
Finder iconButtonNamed(String name) => find.ancestor(
  of: find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == name),
  matching: find.byType(IconButton),
);

/// The system clipboard, scripted ([mockClipboard]).
class FakeClipboard {
  /// What the clipboard holds: the last text written, null before any.
  String? text;

  /// Every text written, in order.
  final writes = <String>[];

  /// The next writes FAIL, as a browser that refuses the clipboard does:
  /// `Clipboard.setData` throws, and nothing is written.
  bool refuse = false;
}

/// Puts a [FakeClipboard] behind `Clipboard.setData` / `getData` for this
/// test, and takes it away at the end. A test reads what a « Copier » wrote
/// — the RAW value, to the character — and can make the write fail (B20.1
/// §2.3: « La copie a échoué. Réessayez. »).
FakeClipboard mockClipboard(WidgetTester tester) {
  final clipboard = FakeClipboard();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        if (clipboard.refuse) {
          throw PlatformException(
            code: 'clipboard_refused',
            message: 'the clipboard refused the write (scripted)',
          );
        }
        final text = (call.arguments as Map)['text'] as String;
        clipboard
          ..text = text
          ..writes.add(text);
        return null;
      case 'Clipboard.getData':
        return clipboard.text == null ? null : {'text': clipboard.text};
      case 'Clipboard.hasStrings':
        return {'value': clipboard.text?.isNotEmpty ?? false};
      default:
        return null; // a sound, a haptic: nothing to answer
    }
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return clipboard;
}

/// The console's desktop window, and a narrow one: the `expanded` class's
/// floor (SYSTEM.md §10 — the console lives at ≥ 840dp).
const Size kConsoleWide = Size(1440, 1600);
const Size kConsoleNarrow = Size(840, 1600);

/// Pumps [location] on [server], on the real theme and font, at [size] and
/// the OS text [scale]. Returns the providers, to read and to drive.
Future<ConsoleProviders> pumpConsole(
  WidgetTester tester,
  FakeAdminServer server, {
  required String location,
  Size size = const Size(1400, 900),
  double scale = 1.0,
  bool withCount = true,
  bool settle = true,
  Future<void> Function(ConsoleProviders p)? before,
}) async {
  expect(
    realFontsLoaded,
    isTrue,
    reason: 'the console has a fixed 240dp sidebar: call loadRealFonts()',
  );
  final store = await signedInStore();
  final p = ConsoleProviders(server, store);
  if (before != null) await before(p);
  pinSurface(tester, size: size, scale: scale);
  final router = consoleRouter(location);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    wrapApp(
      providers: p.list(withCount: withCount),
      routerConfig: router,
      theme: AppTheme.consoleTheme(fontFamily: kRealFont),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return p;
}

/// The console on its own router ([createAdminRouter]), signed in and at
/// [location]: once the session ends it shows the sign-in page, which
/// [pumpConsole]'s router never does.
Future<(ConsoleProviders, GoRouter)> pumpRoutedConsole(
  WidgetTester tester,
  FakeAdminServer server, {
  required String location,
  Size size = const Size(1400, 1100),
}) async {
  expect(realFontsLoaded, isTrue, reason: 'call loadRealFonts()');
  final p = ConsoleProviders(server, await signedInStore());
  await p.auth.restore();
  final router = createAdminRouter(p.auth);
  addTearDown(router.dispose);
  pinSurface(tester, size: size);
  await tester.pumpWidget(
    wrapApp(
      providers: p.list(),
      routerConfig: router,
      theme: AppTheme.consoleTheme(fontFamily: kRealFont),
    ),
  );
  await tester.pumpAndSettle();
  router.go(location);
  await tester.pumpAndSettle();
  return (p, router);
}
