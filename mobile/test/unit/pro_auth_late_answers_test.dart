import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/access/pro_access_guard.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/main_pro.dart' show proPushHandler;
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/pro_membership.dart';
import 'package:myweli/models/pro_sign_up_fields.dart';
import 'package:myweli/models/provider.dart';
import 'package:myweli/models/provider_login_result.dart';
import 'package:myweli/models/provider_sign_up_result.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/models/salon_facts.dart';
import 'package:myweli/models/salon_market.dart';
import 'package:myweli/models/salon_membership_info.dart';
import 'package:myweli/models/team_invitation.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/services/interfaces/auth_service_interface.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/interfaces/pro_team_service_interface.dart';
import 'package:myweli/services/mock/mock_data.dart';

/// docs/design/pro-account-scope.md §12 — **what Awa's session asked belongs
/// to Awa.** Salons share phones: she signs out while an answer is still on
/// its way, and Binta signs in. The late answer writes nothing, asks nothing,
/// signs nobody out and goes nowhere, and Binta's own read starts at once.
///
/// The twin of `pro_late_answers_test.dart` (the stores), for the session
/// itself.

// ---- Two people, two salons -------------------------------------------------

const _salonA = SalonId('salon-a');
const _salonA2 = SalonId('salon-a2');
const _salonB = SalonId('salon-b');
const _salonB2 = SalonId('salon-b2');

ProviderUser _person(String id) => ProviderUser(
  id: id,
  phoneNumber: '',
  businessName: '',
  businessType: BusinessType.other,
  email: '$id@myweli.test',
  createdAt: DateTime.utc(2026),
);

/// Managers: no salon of their own, so the membership alone says where they
/// work — as for anyone a salon invited.
final _awa = _person('awa');
final _binta = _person('binta');

Provider _salon(SalonId id, String timezone) => MockData.providers.first
    .copyWith(id: id, name: 'Le salon $id', timezone: timezone);

/// GET /me/provider's 200.
ApiResponse<MyProviderInfo> _in(
  SalonId id, {
  TeamRole role = TeamRole.manager,
}) {
  final salon = _salon(
    id,
    id == _salonB ? 'Africa/Libreville' : 'Africa/Abidjan',
  );
  return ApiResponse.success(
    MyProviderInfo(
      salon: salon,
      membership: ProMembership(
        role: role,
        capabilities: const {ProCap.clientsView},
        salonId: salon.id,
        salonName: salon.name,
      ),
      validationSent: true,
    ),
  );
}

final _revoked = ApiResponse<MyProviderInfo>.error(
  'Votre accès à ce salon a été retiré.',
  code: 'not_a_member',
);
final _forbidden = ApiResponse<MyProviderInfo>.error('Non', code: 'forbidden');
final _offline = ApiResponse<MyProviderInfo>.error('Non', code: 'network');

TeamInvitation _card(SalonId id) => TeamInvitation(
  id: 'card-$id',
  providerId: id,
  salonName: 'Le salon $id',
  role: TeamRole.manager,
  roleLabel: 'Manager',
  expiresAt: null,
);

SalonMembershipInfo _row(SalonId id) => SalonMembershipInfo(
  salonId: id,
  salonName: 'Le salon $id',
  role: TeamRole.manager,
  salonStatus: 'active',
  verified: true,
);

final _joined = TeamMember(
  id: 'row',
  providerId: _salonA2,
  email: 'awa@myweli.test',
  role: TeamRole.manager,
  status: TeamMemberStatus.active,
  invitedAt: DateTime.utc(2026),
);

// ---- The network and the phone, each call holdable --------------------------

class _Hold {
  _Hold(this._op, this._left);
  final String _op;
  int _left;
  final _reached = Completer<void>();
  final _release = Completer<void>();

  /// The call was made (and answered, server-side): its answer is on its way.
  Future<void> get reached => _reached.future.timeout(
    const Duration(seconds: 2),
    onTimeout: () => fail('the scenario: $_op was never asked'),
  );

  void release() => _release.complete();
}

/// Every call made, in order, and under whose session.
class _World {
  _World(this.auth);
  final _Auth auth;

  final asked = <String>[];

  /// What was written to the phone's stored session, and into whose.
  final written = <String>[];
  final _holds = <_Hold>[];

  /// The [nth] call of [op] from now on is answered, then kept on its way.
  _Hold hold(String op, {int nth = 1}) {
    final h = _Hold(op, nth);
    _holds.add(h);
    return h;
  }

  Future<void> pass(String op) async {
    for (final h in [..._holds]) {
      if (h._op != op || --h._left > 0) continue;
      _holds.remove(h);
      h._reached.complete();
      await h._release.future;
    }
  }

  String? get who => auth.signedIn?.id;

  /// What the server answers each account: in order, the last one again.
  /// `null` = the call throws.
  final me = <String, List<ApiResponse<MyProviderInfo>?>>{};
  final cards = <String, List<TeamInvitation>>{};
  final rows = <String, List<SalonMembershipInfo>>{};
}

T _next<T>(List<T> answers) =>
    answers.length > 1 ? answers.removeAt(0) : answers.single;

/// The phone's side of a session: what it keeps beside the account, and
/// nothing when signed out.
class _Auth extends Mock implements AuthServiceInterface {
  late _World world;

  ProviderUser? signedIn;
  ProMembership? membership;
  SalonMarket? market;
  SalonFacts? facts;
  SalonId? selected;

  /// Who the next sign-in is.
  late ProviderUser next;

  void _open(ProviderUser user) {
    signedIn = user;
    membership = null;
    market = null;
    facts = null;
    selected = null;
  }

  @override
  Stream<void> get providerSessionEnded => const Stream.empty();

  /// The next look at the stored session throws (a Keystore that will not
  /// decrypt).
  bool unreadable = false;

  @override
  Future<ProviderUser?> getCurrentProvider() async {
    final stored = signedIn;
    final breaks = unreadable;
    unreadable = false;
    await world.pass('current');
    if (breaks) throw StateError('keystore');
    return stored;
  }

  /// The next sign-in is the 202 bridge: no account, an invitation waiting.
  bool invited = false;

  @override
  Future<ProviderLoginResult> signInProviderWithGoogle() async {
    if (invited) {
      return ProviderLoginResult.invited([
        _card(_salonA),
      ], const GoogleInvitationProof('id'));
    }
    _open(next);
    return ProviderLoginResult.signedIn(next);
  }

  @override
  Future<ApiResponse<ProviderUser>> acceptProviderInvitation(
    String invitationId,
    InvitationProof proof,
  ) async {
    _open(next);
    return ApiResponse.success(next);
  }

  @override
  Future<ProviderSignUpResult> signUpProviderWithGoogle(
    ProSignUpFields fields,
  ) async {
    _open(next);
    return ProviderSignUpCreated(next);
  }

  /// The phone's storage will not forget the session: the sign-out fails.
  bool keepsSession = false;

  @override
  Future<void> logoutProvider() async {
    if (keepsSession) throw StateError('keystore');
    signedIn = null;
  }

  Future<void> _keep(String op, void Function() write) async {
    world.written.add('${world.who}: $op');
    if (signedIn != null) write();
    await world.pass(op);
  }

  @override
  Future<void> cacheProviderMembership(ProMembership? m) =>
      _keep('keep membership', () => membership = m);
  @override
  Future<void> cacheProviderSalonMarket(SalonMarket? m) =>
      _keep('keep market', () => market = m);
  @override
  Future<void> cacheProviderSalonFacts(SalonFacts? f) =>
      _keep('keep facts', () => facts = f);
  @override
  Future<void> setSelectedProviderSalon(SalonId? id) =>
      _keep('keep selection', () => selected = id);

  Future<T> _kept<T>(String op, T value) async {
    await world.pass(op);
    return value;
  }

  @override
  Future<ProMembership?> getCachedProviderMembership() =>
      _kept('kept membership', membership);
  @override
  Future<SalonMarket?> getCachedProviderSalonMarket() =>
      _kept('kept market', market);
  @override
  Future<SalonFacts?> getCachedProviderSalonFacts() =>
      _kept('kept facts', facts);
  @override
  Future<SalonId?> getSelectedProviderSalon() =>
      _kept('kept selection', selected);
}

class _Pro extends Mock implements ProServiceInterface {
  late _World world;

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    world.asked.add('${world.who}: me');
    final answer = _next(world.me[world.who]!);
    await world.pass('${world.who}: me');
    if (answer == null) throw StateError('unreadable');
    return answer;
  }

  @override
  Future<ApiResponse<MySalonsResult>> getMySalons() async {
    world.asked.add('${world.who}: salons');
    final items = world.rows[world.who]!;
    await world.pass('${world.who}: salons');
    return ApiResponse.success(
      MySalonsResult(items: items, canAddSalon: false),
    );
  }
}

class _Team extends Mock implements ProTeamServiceInterface {
  late _World world;

  @override
  Future<ApiResponse<List<TeamInvitation>>> getMyInvitations() async {
    world.asked.add('${world.who}: cards');
    final cards = world.cards[world.who] ?? const <TeamInvitation>[];
    await world.pass('${world.who}: cards');
    return ApiResponse.success(cards);
  }
}

class _Push extends Fake implements PushRegistration {
  @override
  Future<void> registerIfGranted() async {}
  @override
  Future<void> unregister() async {}
}

class _SalonStore implements SalonScoped {
  int resets = 0;
  @override
  void resetForSalonSwitch() => resets++;
}

// ---- The cases ---------------------------------------------------------------

/// What happened on the phone before the late answer lands.
enum _Then {
  nobody('nobody signed in after her'),
  signedIn('Binta is signed in, in the other of her salons'),
  signingIn('Binta is signing in, her own read still out'),
  onGate('Binta is held on « Invitations » herself');

  const _Then(this.label);
  final String label;
}

/// One way for Awa's session to have something on its way when she signs out.
class _Case {
  const _Case(
    this.name,
    this.start, {
    required this.held,
    this.nth = 1,
    this.me,
    this.cards,
    this.elsewhere = false,
    this.onGate = false,
    this.says,
  });

  final String name;
  final Future<Object?> Function(ProAuthProvider pro, _World world) start;

  /// The call kept on its way: the [nth] of this name once [start] ran.
  final String held;
  final int nth;

  /// What the server answers Awa from [start] on.
  final List<ApiResponse<MyProviderInfo>?> Function()? me;
  final List<TeamInvitation> Function()? cards;

  /// She had switched to another of her salons (R6).
  final bool elsewhere;

  /// She is held on « Invitations » (the rejoin gate).
  final bool onGate;

  /// What the screen that asked is told — it may act on it.
  final Object? says;
}

/// The two reads that take a /me answer in the same way: the shared one and
/// the 403 guard's.
List<_Case> _reads(
  String name,
  Future<Object?> Function(ProAuthProvider, _World) start,
) => [
  _Case('$name, a salon', start, held: 'awa: me', me: () => [_in(_salonA2)]),
  _Case('$name, « plus membre »', start, held: 'awa: me', me: () => [_revoked]),
  _Case(
    '$name, « plus membre » and invited again',
    start,
    held: 'awa: me',
    me: () => [_revoked],
    cards: () => [_card(_salonA2)],
  ),

  _Case(
    '$name, the salon switched to refused',
    start,
    held: 'awa: me',
    me: () => [_forbidden, _in(_salonA)],
    elsewhere: true,
  ),
  _Case(
    '$name, the selection being dropped',
    start,
    held: 'keep selection',
    me: () => [_forbidden, _in(_salonA)],
    elsewhere: true,
  ),
  _Case(
    '$name, the default salon asked after the selection',
    start,
    held: 'awa: me',
    nth: 2,
    me: () => [_forbidden, _in(_salonA)],
    elsewhere: true,
  ),
  // Not the facts: nothing is written after them.
  for (final kept in ['membership', 'market'])
    _Case(
      '$name, the answer being kept ($kept)',
      start,
      held: 'keep $kept',
      me: () => [_in(_salonA2)],
    ),
  // « Plus membre »: the decision (pro-rejoin-gate.md §2).
  _Case(
    '$name, the invitations asked, one waiting',
    start,
    held: 'awa: cards',
    me: () => [_revoked],
    cards: () => [_card(_salonA2)],
  ),
  _Case(
    '$name, the invitations asked, none',
    start,
    held: 'awa: cards',
    me: () => [_revoked],
  ),
  _Case(
    '$name, asked once more before the sign-out, still refused',
    start,
    held: 'awa: me',
    nth: 2,
    me: () => [_revoked, _revoked],
  ),
  _Case(
    '$name, asked once more before the sign-out, a salon',
    start,
    held: 'awa: me',
    nth: 2,
    me: () => [_revoked, _in(_salonA2)],
  ),
  for (final kept in ['membership', 'market', 'facts'])
    _Case(
      '$name, the salon that came back being kept ($kept)',
      start,
      held: 'keep $kept',
      me: () => [_revoked, _in(_salonA2)],
    ),
  for (final kept in ['membership', 'market', 'facts', 'selection'])
    _Case(
      '$name, the gate opening ($kept)',
      start,
      held: 'keep $kept',
      me: () => [_revoked],
      cards: () => [_card(_salonA2)],
    ),
];

final _cases = [
  ..._reads('the shared read', (pro, _) => pro.refreshMembership()),
  ..._reads('the 403 guard', (pro, _) => pro.checkMembershipAlive()),
  _Case(
    'the shared read, unreadable',
    (pro, _) => pro.refreshMembership(),
    held: 'awa: me',
    me: () => [null],
  ),
  _Case(
    'the 403 guard, « Mes salons » after a fallback',
    (pro, _) => pro.checkMembershipAlive(),
    held: 'awa: salons',
    me: () => [_forbidden, _in(_salonA)],
    elsewhere: true,
  ),
  _Case('« Mes salons »', (pro, _) => pro.loadMySalons(), held: 'awa: salons'),
  _Case('« Mes salons », one more wanted after it', (pro, _) async {
    final out = pro.loadMySalons();
    await pro.acceptInvitation(() async => _joined);
    return out;
  }, held: 'awa: salons'),
  _Case(
    'the read after a submit, the one before it still out',
    (pro, _) {
      unawaited(pro.refreshMembership());
      return pro.rereadMembership();
    },
    held: 'awa: me',
    me: () => [_in(_salonA2)],
  ),
  _Case('« Mes salons » after a submit, the load before it still out', (
    pro,
    _,
  ) {
    unawaited(pro.loadMySalons());
    return pro.rereadMySalons();
  }, held: 'awa: salons'),
  _Case(
    'an invitation accepted from inside a salon',
    (pro, world) => pro.acceptInvitation(() async {
      await world.pass('accept');
      return _joined;
    }),
    held: 'accept',
  ),
  // « Mes salons » → another salon. Never « switched »: the picker would
  // close a page of whoever is signed in now.
  for (final (what, answer, says) in [
    ('taken', () => _in(_salonA2), SalonSwitchOutcome.refused),
    ('refused', () => _forbidden, SalonSwitchOutcome.refused),
    ('offline', () => _offline, SalonSwitchOutcome.refused),
    ('unreadable', () => null, SalonSwitchOutcome.offline),
  ])
    _Case(
      'a switch, $what',
      (pro, _) => pro.switchSalonOutcome(_salonA2),
      held: 'awa: me',
      me: () => [answer()],
      says: says,
    ),
  for (final kept in ['selection', 'membership', 'market', 'facts'])
    _Case(
      'a switch being kept ($kept)',
      (pro, _) => pro.switchSalonOutcome(_salonA2),
      held: 'keep $kept',
      me: () => [_in(_salonA2)],
      says: SalonSwitchOutcome.refused,
    ),
  _Case(
    'a switch refused, « Mes salons » asked after it',
    (pro, _) => pro.switchSalonOutcome(_salonA2),
    held: 'awa: salons',
    me: () => [_forbidden],
    says: SalonSwitchOutcome.refused,
  ),
  // On « Invitations ».
  _Case(
    'on the gate, « Rejoindre »',
    (pro, world) => pro.acceptRejoin(() async {
      await world.pass('accept');
      return _joined;
    }),
    held: 'accept',
    me: () => [_in(_salonA2)],
    onGate: true,
    says: _joined,
  ),
  _Case(
    'on the gate, the joined salon asked',
    (pro, _) => pro.acceptRejoin(() async => _joined),
    held: 'awa: me',
    me: () => [_in(_salonA2)],
    onGate: true,
    says: _joined,
  ),
  _Case(
    'on the gate, « Rejoindre » waiting for a read from before it',
    (pro, _) {
      unawaited(pro.refreshMembership());
      return pro.acceptRejoin(() async => _joined);
    },
    held: 'awa: me',
    me: () => [_revoked, _in(_salonA2)],
    onGate: true,
    says: _joined,
  ),
  _Case(
    'on the gate, the last card gone, a salon',
    (pro, _) => pro.leaveEmptiedRejoin(),
    held: 'awa: me',
    me: () => [_in(_salonA2)],
    onGate: true,
    says: false,
  ),
  _Case(
    'on the gate, the last card gone, still refused',
    (pro, _) => pro.leaveEmptiedRejoin(),
    held: 'awa: me',
    me: () => [_revoked],
    onGate: true,
    says: false,
  ),
  _Case(
    'on the gate, the stored session looked for, and gone',
    (pro, world) {
      world.auth.signedIn = null; // the server refused to renew it
      return pro.endExpiredRejoin();
    },
    held: 'current',
    onGate: true,
    says: true,
  ),
  // The session read again from the phone.
  _Case('a reload, the phone\'s storage failing', (pro, world) {
    world.auth.unreadable = true;
    return pro.loadCurrentProvider();
  }, held: 'current'),
  for (final stored in [
    'current',
    'kept membership',
    'kept market',
    'kept facts',
    'kept selection',
    'awa: me',
  ])
    _Case(
      'a reload, at « $stored »',
      (pro, _) => pro.loadCurrentProvider(),
      held: stored,
      me: () => [_in(_salonA2)],
    ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _World world;
  late _Auth auth;
  late _SalonStore salonStore;
  late GoRouter router;

  // The locator takes each service once: a test starts from a new world, not
  // from new services.
  final pro = _Pro();
  final team = _Team();
  setUpAll(() {
    auth = _Auth();
    serviceLocator
      ..authService = auth
      ..proService = pro
      ..proTeamService = team
      ..proPushRegistration = _Push();
  });

  setUp(() {
    auth
      ..signedIn = null
      ..keepsSession = false;
    world = _World(auth);
    auth.world = world;
    pro.world = world;
    team.world = world;
    world
      ..me['awa'] = [_in(_salonA)]
      ..me['binta'] = [_in(_salonB, role: TeamRole.reception)]
      ..rows['awa'] = [_row(_salonA), _row(_salonA2)]
      ..rows['binta'] = [_row(_salonB)];
    ProSalonScope.clear();
    AccountScope.clear();
    salonStore = ProSalonScope.track(_SalonStore());
    router = GoRouter(
      initialLocation: '/pro/start',
      routes: [
        GoRoute(path: '/pro/:page', builder: (_, _) => const SizedBox()),
        GoRoute(
          path: '/pro/appointment/:id',
          builder: (_, _) => const SizedBox(),
        ),
      ],
    );
  });

  tearDown(() => ProAccessGuard.onForbidden = null);

  Future<ProAuthProvider> start() async {
    final pro = ProAuthProvider(router: router);
    await pro.ready;
    return pro;
  }

  Future<bool> signIn(ProAuthProvider pro, ProviderUser who) {
    auth.next = who;
    return pro.signInWithGoogle();
  }

  /// [signIn], at once: it waits for nobody else's answer, and asks what a
  /// sign-in asks.
  Future<void> signInAtOnce(
    ProAuthProvider pro,
    ProviderUser who, {
    List<String> asking = const ['me', 'salons'],
  }) async {
    final before = world.asked.length;
    final ok = await signIn(pro, who).timeout(
      const Duration(seconds: 2),
      onTimeout: () => fail('${who.id}\'s sign-in waits for another\'s answer'),
    );
    expect(ok, isTrue, reason: '${who.id} signs in');
    await pumpEventQueue();
    expect(world.asked.sublist(before), [
      for (final a in asking) '${who.id}: $a',
    ]);
  }

  /// A former member of a salon that invited her again (the rejoin gate).
  Future<void> signInOnGate(ProAuthProvider pro, ProviderUser who) async {
    world
      ..me[who.id] = [_revoked]
      ..cards[who.id] = [_card(_salonB)];
    await signInAtOnce(pro, who, asking: ['me', 'cards', 'salons']);
    expect(pro.rejoinPending, isTrue, reason: '${who.id}\'s gate');
    expect(pro.rejoinInvitations.single.providerId, _salonB);
  }

  /// All there is to see of the session, on the screen and on the phone —
  /// and what it asked and reset on the way.
  Map<String, Object?> picture(ProAuthProvider pro) => {
    'account': pro.provider?.id,
    'loading': pro.isLoading,
    'salonLoading': pro.salonLoading,
    'error': pro.error,
    'membership': pro.membership,
    'salon': pro.activeSalon?.id,
    'acting': pro.activeSalonId,
    'known': pro.salonKnown,
    'timezone': pro.salonTimezone,
    'state': pro.salonGoLiveState,
    'facts': pro.salonFacts,
    'selected': pro.selectedSalonId,
    'salons': [for (final s in pro.salons) s.salonId],
    'gate': pro.rejoinPending,
    'cards': [for (final c in pro.rejoinInvitations) c.id],
    'lost': pro.rejoinRevokedSalon,
    'location': router.routeInformationProvider.value.uri.path,
    'resets': salonStore.resets,
    'asked': [...world.asked],
    'written': [...world.written],
    'kept membership': auth.membership,
    'kept market': auth.market,
    'kept facts': auth.facts,
    'kept selection': auth.selected,
  };

  /// What [pro] no longer shows as [before] did.
  Map<String, String> changed(
    ProAuthProvider pro,
    Map<String, Object?> before,
  ) => {
    for (final MapEntry(:key, :value) in picture(pro).entries)
      if (!equals(before[key]).matches(value, {}))
        key: '${before[key]} → $value',
  };

  /// Awa, signed in as [c] wants her.
  Future<ProAuthProvider> awaAt(_Case c) async {
    final pro = await start();
    await signInAtOnce(pro, _awa);
    if (c.elsewhere) {
      world.me['awa'] = [_in(_salonA2)];
      expect(await pro.switchSalon(_salonA2), isTrue, reason: 'the scenario');
    }
    if (c.onGate) {
      world
        ..me['awa'] = [_revoked]
        ..cards['awa'] = [_card(_salonA2)];
      await pro.checkMembershipAlive();
      expect(pro.rejoinPending, isTrue, reason: 'the scenario');
    }
    final me = c.me;
    if (me != null) world.me['awa'] = me();
    final cards = c.cards;
    if (cards != null) world.cards['awa'] = cards();
    return pro;
  }

  group(
    'Awa signs out while her answer is on its way — it changes nothing:',
    () {
      for (final c in _cases) {
        for (final then in _Then.values) {
          test('${c.name} — ${then.label}', () async {
            final pro = await awaAt(c);
            final answer = world.hold(c.held, nth: c.nth);
            final asked = c.start(pro, world);
            await answer.reached;

            await pro.logout();
            router.go('/pro/login');
            _Hold? bintas;
            Future<bool>? signingIn;
            switch (then) {
              case _Then.nobody:
                break;
              case _Then.signedIn:
                await signInAtOnce(pro, _binta);
                world.me['binta'] = [_in(_salonB2)];
                expect(await pro.switchSalon(_salonB2), isTrue);
                router.go('/pro/dashboard');
              case _Then.signingIn:
                bintas = world.hold('binta: me');
                signingIn = signIn(pro, _binta);
                await bintas.reached;
              case _Then.onGate:
                await signInOnGate(pro, _binta);
            }
            final before = picture(pro);

            answer.release();
            final said = await asked;
            await pumpEventQueue();

            expect(changed(pro, before), isEmpty);
            expect(pro.consumeRevokedNotice(), isNull);
            if (c.says != null) expect(said, c.says);

            if (bintas == null) return;
            bintas.release();
            expect(await signingIn, isTrue);
            await pumpEventQueue();
            expect(pro.isLoading, isFalse);
            expect(pro.membership?.salonId, _salonB);
            expect(auth.membership?.salonId, _salonB);
            expect([for (final s in pro.salons) s.salonId], [_salonB]);
          });
        }
      }
    },
  );

  group('Binta\'s own:', () {
    test('her read starts at once, and takes her salon', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      final awas = world.hold('awa: me');
      final asked = pro.refreshMembership();
      await awas.reached;
      await pro.logout();
      await signInAtOnce(pro, _binta);

      expect(pro.activeSalonId, _salonB);
      expect(pro.salonTimezone, 'Africa/Libreville');
      expect(pro.salonLoading, isFalse);
      awas.release();
      await asked;
    });

    test('« Mes salons » too', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      final awas = world.hold('awa: salons');
      final asked = pro.loadMySalons();
      await awas.reached;
      await pro.logout();

      await signInAtOnce(pro, _binta);

      expect([for (final s in pro.salons) s.salonId], [_salonB]);
      awas.release();
      await asked;
    });

    test('a 403 is looked into, though Awa\'s guard is still asking', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      final awas = world.hold('awa: me');
      final asked = pro.checkMembershipAlive();
      await awas.reached;
      await pro.logout();
      await signInAtOnce(pro, _binta);
      world
        ..me['binta'] = [_revoked]
        ..cards['binta'] = [_card(_salonB)];

      await pro.checkMembershipAlive();

      expect(pro.rejoinPending, isTrue);
      awas.release();
      await asked;
    });

    test('her « plus membre » is decided, though Awa\'s is still being '
        'decided', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      world.me['awa'] = [_revoked];
      final awas = world.hold('awa: cards');
      final asked = pro.refreshMembership();
      await awas.reached;
      await pro.logout();

      await signInOnGate(pro, _binta);

      awas.release();
      await asked;
    });

    // « Rejoindre » stands the membership checks down while it runs; Awa's
    // must not stand Binta's down.
    test('her « plus membre » is decided, though Awa\'s « Rejoindre » is '
        'still out', () async {
      final pro = await awaAt(_gateCase);
      final awas = world.hold('accept');
      final asked = pro.acceptRejoin(() async {
        await world.pass('accept');
        return _joined;
      });
      await awas.reached;
      await pro.logout();

      await signInOnGate(pro, _binta);

      awas.release();
      await asked;
    });

    test('her gate stays hers: Awa\'s late « Rejoindre » does not lift it, '
        'nor let a second one of hers through', () async {
      final pro = await awaAt(_gateCase);
      final awas = world.hold('accept');
      var entering = false;
      final asked = pro.acceptRejoin(() async {
        await world.pass('accept');
        return _joined;
      }, onAccepted: () => entering = true);
      await awas.reached;
      await pro.logout();
      await signInOnGate(pro, _binta);
      final bintas = world.hold('binta accepts');
      final hers = pro.acceptRejoin(() async {
        await world.pass('binta accepts');
        return null;
      });
      await bintas.reached;
      final before = picture(pro);

      awas.release();
      final member = await asked;
      await pumpEventQueue();

      expect(member, _joined, reason: 'she did join: not a refusal');
      expect(entering, isFalse);
      expect(changed(pro, before), isEmpty);
      expect(
        await pro.acceptRejoin(() async => fail('two at once')),
        isNull,
        reason: 'Binta\'s « Rejoindre » is still out',
      );
      bintas.release();
      await hers;
    });

    // The other way round: Awa's late answer ends hers, not the one Binta has
    // out — two at once is what each of these is there to prevent.
    test(
      'her 403 is looked into once, Awa\'s guard ending meanwhile',
      () async {
        final pro = await start();
        await signInAtOnce(pro, _awa);
        final awas = world.hold('awa: me');
        final asked = pro.checkMembershipAlive();
        await awas.reached;
        await pro.logout();
        await signInAtOnce(pro, _binta);
        final bintas = world.hold('binta: me');
        final hers = pro.checkMembershipAlive();
        await bintas.reached;
        final before = [...world.asked];

        awas.release();
        await asked;
        await pro.checkMembershipAlive();

        expect(world.asked, before);
        bintas.release();
        await hers;
      },
    );

    test(
      '« Mes salons » is asked once, Awa\'s load ending meanwhile',
      () async {
        final pro = await start();
        await signInAtOnce(pro, _awa);
        final awas = world.hold('awa: salons');
        final asked = pro.loadMySalons();
        await awas.reached;
        await pro.logout();
        await signInAtOnce(pro, _binta);
        final bintas = world.hold('binta: salons');
        final hers = pro.loadMySalons();
        await bintas.reached;
        final before = [...world.asked];

        awas.release();
        await asked;
        await pro.loadMySalons();

        expect(world.asked, before);
        bintas.release();
        await hers;
      },
    );

    test('her « plus membre » is decided once, Awa\'s decision ending '
        'meanwhile', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      world.me['awa'] = [_revoked];
      final awas = world.hold('awa: cards');
      final asked = pro.refreshMembership();
      await awas.reached;
      await pro.logout();
      await signInAtOnce(pro, _binta);
      world.me['binta'] = [_revoked];
      final bintas = world.hold('binta: cards');
      final hers = pro.checkMembershipAlive();
      await bintas.reached;

      awas.release();
      await asked;
      final again = pro.refreshMembership();
      await pumpEventQueue();

      expect(world.asked.where((a) => a == 'binta: cards'), hasLength(1));
      bintas.release();
      await hers;
      await again;
    });

    test(
      'her « Mes salons » after a submit waits for no load of Awa\'s',
      () async {
        final pro = await start();
        await signInAtOnce(pro, _awa);
        final awas = world.hold('awa: salons');
        final asked = pro.loadMySalons();
        await awas.reached;
        await pro.logout();
        final bintas = world.hold('binta: me');
        final signingIn = signIn(pro, _binta);
        await bintas.reached;

        await pro.rereadMySalons().timeout(
          const Duration(seconds: 2),
          onTimeout: () => fail('it waits for Awa\'s'),
        );

        expect([for (final s in pro.salons) s.salonId], [_salonB]);
        bintas.release();
        await signingIn;
        awas.release();
        await asked;
      },
    );

    test('Awa herself, signed in again, gets a read of her own', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      world.me['awa'] = [_in(_salonA2), _in(_salonA)];
      final first = world.hold('awa: me');
      final asked = pro.refreshMembership();
      await first.reached;
      await pro.logout();

      await signInAtOnce(pro, _awa);
      expect(pro.membership?.salonId, _salonA);
      first.release();
      await asked;

      expect(pro.membership?.salonId, _salonA);
    });
  });

  // The sign-out's button goes to the sign-in whatever the sign-out answered,
  // so the next person can come in over an account that never left.
  group('a sign-out that failed, and Binta signs in over Awa:', () {
    test('nothing of Awa\'s salon is hers', () async {
      final pro = await start();
      await signInAtOnce(pro, _awa);
      world.me['awa'] = [_in(_salonA2)];
      expect(await pro.switchSalon(_salonA2), isTrue);
      auth.keepsSession = true;
      await pro.logout();
      expect(pro.provider, _awa, reason: 'the scenario');
      final bintas = world.hold('binta: me');

      final signingIn = signIn(pro, _binta);
      await bintas.reached;

      expect(pro.membership, isNull);
      expect(pro.activeSalon, isNull);
      expect(pro.salonKnown, isFalse);
      expect(pro.salonFacts, isNull);
      expect(pro.salonGoLiveState, isNull);
      expect(pro.selectedSalonId, isNull);
      expect(pro.salons, isEmpty);
      bintas.release();
      expect(await signingIn, isTrue);
      expect(pro.activeSalonId, _salonB);
    });

    test('nor her « Invitations »', () async {
      final pro = await awaAt(_gateCase);
      auth.keepsSession = true;
      await pro.logout();
      expect(pro.rejoinPending, isTrue, reason: 'the scenario');

      await signInAtOnce(pro, _binta);

      expect(pro.rejoinPending, isFalse);
      expect(pro.rejoinInvitations, isEmpty);
      expect(pro.rejoinRevokedSalon, isNull);
    });
  });

  // A salon push switches salon first (R6), and asks the server for it.
  group('a notification Awa tapped, her salon\'s answer still out:', () {
    List<String> pages() => [
      for (final m in router.routerDelegate.currentConfiguration.matches)
        m.matchedLocation,
    ];

    /// On « Accueil », the app's router on screen and the app's own handler.
    Future<(ProAuthProvider, Future<void> Function())> awaHome(
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final pro = (await tester.runAsync(start))!;
      await tester.runAsync(() => signInAtOnce(pro, _awa));
      router.go('/pro/dashboard');
      await tester.pumpAndSettle();
      final handler = proPushHandler(pro, router: router);
      return (
        pro,
        () => handler.handleData({
          'providerId': _salonA2.toString(),
          'route': '/pro/appointment/a1?salon=$_salonA2',
        }),
      );
    }

    for (final (what, answer) in [
      ('taken', _in(_salonA2)),
      ('refused', _forbidden),
    ]) {
      for (final next in [null, _binta]) {
        testWidgets('$what, ${next?.id ?? 'nobody'} signed in after her — it '
            'opens nothing', (tester) async {
          final (pro, tap) = await awaHome(tester);
          world.me['awa'] = [answer];
          final awas = world.hold('awa: me');
          late Future<void> tapped;
          await tester.runAsync(() async {
            tapped = tap();
            await awas.reached;
            await pro.logout();
            router.go('/pro/login');
            if (next == null) return;
            await signInAtOnce(pro, next);
            router.go('/pro/staff');
          });
          await tester.pumpAndSettle();
          final before = pages();

          await tester.runAsync(() async {
            awas.release();
            await tapped;
          });
          await tester.pumpAndSettle();

          expect(before, [next == null ? '/pro/login' : '/pro/staff']);
          expect(pages(), before);
        });
      }
    }

    testWidgets('CONTROL — she is still there: it opens', (tester) async {
      final (_, tap) = await awaHome(tester);
      world.me['awa'] = [_in(_salonA2)];

      await tester.runAsync(tap);
      await tester.pumpAndSettle();

      expect(pages(), ['/pro/dashboard', '/pro/appointment/a1']);
    });
  });

  group('a sign-in whose read outlives its account signs nobody in:', () {
    for (final (name, enter)
        in <(String, Future<bool> Function(ProAuthProvider))>[
          ('Google', (pro) => pro.signInWithGoogle()),
          (
            'an invitation accepted there',
            (pro) => pro.acceptPendingInvitation('card'),
          ),
          (
            'Android\'s sign-up',
            (pro) async =>
                await pro.signUpSalonWithGoogle(
                      const ProSignUpFields(
                        businessName: 'Salon',
                        businessType: BusinessType.salon,
                        phoneNumber: '+2250707010101',
                        address: 'Rue 12',
                      ),
                    )
                    is! ProviderSignUpEnded,
          ),
        ]) {
      for (final then in _Then.values) {
        test('$name — ${then.label}', () async {
          final pro = await start();
          if (name.startsWith('an invitation')) {
            await _leaveProof(pro, auth);
          }
          auth.next = _awa;
          final awas = world.hold('awa: me');
          final entered = enter(pro);
          await awas.reached;

          await pro.logout();
          _Hold? bintas;
          Future<bool>? signingIn;
          if (then == _Then.signedIn) await signInAtOnce(pro, _binta);
          if (then == _Then.onGate) await signInOnGate(pro, _binta);
          if (then == _Then.signingIn) {
            bintas = world.hold('binta: me');
            signingIn = signIn(pro, _binta);
            await bintas.reached;
          }
          final before = picture(pro);

          awas.release();
          expect(await entered, isFalse);
          await pumpEventQueue();

          expect(changed(pro, before), isEmpty);
          bintas?.release();
          if (signingIn != null) expect(await signingIn, isTrue);
        });
      }
    }
  });
}

final _gateCase = _Case(
  'on the gate',
  (_, _) async => null,
  held: '',
  onGate: true,
);

/// The sign-in's 202: an invitation waiting, and the proof to accept it.
Future<void> _leaveProof(ProAuthProvider pro, _Auth auth) async {
  auth.invited = true;
  await pro.signInWithGoogle();
  auth.invited = false;
  expect(pro.hasPendingInvitations, isTrue, reason: 'the scenario');
}
