import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../core/access/account_scope.dart';
import '../core/access/pro_access_guard.dart';
import '../core/access/pro_salon_scope.dart';
import '../core/access/salon_state_refresh.dart';
import '../core/constants/failure_messages.dart';
import '../core/constants/unnamed_salon.dart';
import '../core/di/dependency_injection.dart';
import '../core/router/pro_router.dart';
import '../core/utils/salon_go_live.dart';
import '../core/utils/salon_id.dart';
import '../models/api_response.dart';
import '../models/pro_membership.dart';
import '../models/pro_sign_up_fields.dart';
import '../models/provider.dart';
import '../models/provider_login_result.dart';
import '../models/provider_session.dart';
import '../models/provider_sign_up_result.dart';
import '../models/provider_user.dart';
import '../models/salon_facts.dart';
import '../models/salon_market.dart';
import '../models/salon_membership_info.dart';
import '../models/salon_validation.dart';
import '../models/team_invitation.dart';
import '../models/team_member.dart';
import '../services/interfaces/auth_service_interface.dart';
import '../services/interfaces/pro_service_interface.dart';

/// Why a salon switch did not happen ([ProAuthProvider.switchSalonOutcome]):
/// no answer — the network, or a body that could not be read — or the
/// server's refusal (revoked there, salon gone; a 5xx too).
enum SalonSwitchOutcome { switched, offline, refused }

class ProAuthProvider extends ChangeNotifier implements SalonStateRefresh {
  final AuthServiceInterface _authService = serviceLocator.authService;

  ProviderUser? _provider;
  bool _isLoading = false;
  String? _error;

  ProviderUser? get provider => _provider;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isAuthenticated => _provider != null;

  /// The account's number: it moves at every change of WHO is signed in
  /// ([_setProvider]). **Whatever waits — for the server, for the phone's
  /// storage — takes it before waiting and compares it after, and writes
  /// nothing once it has moved**: no field, no cached copy, no sign-out, no
  /// navigation, no question under the next person's name. Salons share
  /// phones, so one person signing in right after another is the normal case
  /// (docs/design/pro-account-scope.md §12).
  int get account => _account;
  int _account = 0;

  /// Whether someone else came in since [asked] — [account], read before an
  /// `await`. **What a screen says once the server answered is for the person
  /// who asked**: signed in, wherever she is; or signed out with nobody after
  /// her — then she is the one looking at the sign-in, and must not believe
  /// done what was refused (docs/design/pro-account-scope.md §13.2).
  bool someoneElseSince(int asked) =>
      _account != asked && (_provider != null || _account != asked + 1);

  // ---- Membership (team access R4b) ----------------------------------------

  /// The acting membership from GET /me/provider — cached in the persisted
  /// session for instant cold-start shaping, refreshed each start. UI gating
  /// only; the server recomputes every decision (T38).
  ProMembership? _membership;
  ProMembership? get membership => _membership;

  TeamRole get role => _membership?.role ?? TeamRole.owner;
  bool get isStaff => _membership?.role == TeamRole.staff;

  // ---- Salon market facts (multi-pays MP2) ----------------------------------

  /// The acting salon's payload from GET /me/provider — the carrier of its
  /// server-derived market facts (multi-pays-end-version.md §3–5). Refreshed
  /// with the membership on every probe AND on every salon switch. Live only:
  /// null after a cold start whose refresh failed.
  Provider? _activeSalon;
  Provider? get activeSalon => _activeSalon;

  /// The salon's market facts — from the live payload, or restored from the
  /// session at cold start (docs/design/pro-app-salon-not-loaded.md §3.1).
  SalonMarket? _market;

  /// [_market] while it is the facts of the salon the session ACTS in — never
  /// another's: after an R6 fallback whose refetch failed, the facts are
  /// still the lost selection's, and its clock is not this salon's.
  SalonMarket? get _actingMarket {
    final market = _market;
    return market != null && market.salonId == activeSalonId ? market : null;
  }

  /// The acting salon's market facts are known. A known salon whose
  /// [salonTimezone] is null IS on Abidjan — the server's own default; an
  /// unknown one is never guessed (pro-app-salon-not-loaded.md §2).
  bool get salonKnown => _actingMarket != null;

  /// Signed in, off the rejoin gate (which holds a session with no salon on
  /// purpose and shows no hour), and the salon unknown: no Pro page may
  /// render — `ProSalonGate` stands in for them (§3.2).
  bool get needsSalon => isAuthenticated && !_rejoinPending && !salonKnown;

  /// The stored session is not read yet, or the membership refresh is out
  /// (the cold start's, a sign-in's, « Réessayer »): the gate waits rather
  /// than says it failed. A guard probe is not counted — with the gate up no
  /// page is built, so nothing can start one.
  bool get salonLoading => !sessionRestored || _membershipRefresh != null;

  /// IANA timezone every pro time-display/day-boundary call site passes into
  /// the salon_time helpers. Null → the Abidjan fallback, which is right only
  /// for a KNOWN salon ([salonKnown]); `ProSalonGate` keeps every page off
  /// screen otherwise.
  String? get salonTimezone => _actingMarket?.timezone;

  /// ISO-4217 currency every pro money call site passes into the formatters.
  String? get salonCurrency => _actingMarket?.currency;

  String? get salonCountryCode => _actingMarket?.countryCode;
  String? get salonAreaId => _actingMarket?.areaId;

  // ---- The salon's go-live state (B0.18) -------------------------------------

  /// Where [_activeSalon] stands with MyWeli's validation: the fourth key of
  /// the SAME GET /me/provider answer, taken with it in [_applyShape] (B0.18 —
  /// docs/design/salon-go-live-approval.md §3.5, §6.2). Live only, NEVER
  /// cached: a state the server has moved since would outlive a restart, and
  /// §6.2 wants the unknown state at an offline cold start (the card then
  /// keeps its draft subtitle).
  SalonValidation? _validation;

  /// The server sent the `validation` key (false on a server from before
  /// B0.18 — decision 136 item 10).
  bool _validationSent = false;

  /// The salon the session ACTS in, as its last live read answered it — never
  /// another's: after an R6 fallback whose refetch failed, [_activeSalon] is
  /// still the lost selection's (as [_actingMarket] guards its facts).
  Provider? get _actingSalon {
    final salon = _activeSalon;
    return salon != null && salon.id == activeSalonId ? salon : null;
  }

  /// The acting salon's validation, as the last live read answered it; null
  /// while that salon never asked, on a server from before B0.18, and while
  /// no live read has answered for it.
  SalonValidation? get salonValidation =>
      _actingSalon == null ? null : _validation;

  /// The acting salon's go-live state (`goLiveState`, the website's
  /// derivation) — what the home card's subtitle follows (decision 136 item
  /// 1). Null = not known: no live read answered for the acting salon yet (an
  /// offline cold start, a sign-in still out, an R6 fallback whose refetch
  /// failed). Every switch replaces it with the new salon's
  /// ([switchSalonOutcome] takes the whole shape); every way out of the
  /// session clears it.
  GoLiveState? get salonGoLiveState {
    final salon = _actingSalon;
    if (salon == null) return null;
    return goLiveState(
      status: salon.status,
      validationSent: _validationSent,
      validation: _validation,
    );
  }

  /// Takes the shape GET /me/provider answered — the membership, the salon,
  /// its market facts — then caches it for the next cold start. The ONE
  /// place a /me answer lands, so no path can take the salon and forget its
  /// facts.
  Future<void> _takeShape(MyProviderInfo info) async {
    _applyShape(info);
    await _cacheShape();
  }

  /// The fields alone, with no await: no frame sees the membership of one
  /// salon with the facts of another.
  void _applyShape(MyProviderInfo info) {
    _membership = info.membership;
    _activeSalon = info.salon;
    _market = SalonMarket.of(info.salon);
    // With the salon it describes, replaced whole: a read with no
    // `validation` key (a server from before B0.18) or a `null` one (never
    // asked) must not keep the previous salon's.
    _validation = info.validation;
    _validationSent = info.validationSent;
  }

  /// What the session forgets of the acting salon's go-live state — with
  /// [_activeSalon], wherever that is dropped.
  void _clearValidation() {
    _validation = null;
    _validationSent = false;
  }

  /// One write after the other: each read-modify-writes the same session
  /// blob, and two in flight at once would lose one of them. None once the
  /// account has changed: the blob is the next one's, and so are its writes.
  Future<void> _cacheShape() async {
    final account = _account;
    await _authService.cacheProviderMembership(_membership);
    if (account != _account) return;
    await _authService.cacheProviderSalonMarket(_market);
    if (account != _account) return;
    _keptFacts = _activeSalon == null ? null : SalonFacts.of(_activeSalon!);
    await _authService.cacheProviderSalonFacts(_keptFacts);
  }

  /// The copy of the acting salon's « Profil » facts the session keeps
  /// (B8.3) — restored at cold start, replaced by every live read.
  SalonFacts? _keptFacts;

  /// What « Profil » shows of the acting salon: the live salon, else the copy
  /// kept from the last read — for THAT salon only, never one the session has
  /// since moved away from (docs/design/product-questions-batch8.md §2.3).
  SalonFacts? get salonFacts {
    final live = _activeSalon;
    if (live != null) return SalonFacts.of(live);
    final kept = _keptFacts;
    return kept != null && kept.salonId == activeSalonId ? kept : null;
  }

  /// « Réessayer » on the gate: one more GET /me/provider. Notifies at the
  /// start (the gate shows the wait) and at the end — a failed refresh
  /// notifies nothing on its own.
  Future<void> retrySalon() async {
    final refresh = refreshMembership();
    notifyListeners();
    await refresh;
    notifyListeners();
  }

  // ---- Multi-salons (team access R6) ----------------------------------------

  /// The salon the user SWITCHED to (« Mes salons »), null = the default.
  /// Persisted in the session (cold-start continuity) and revalidated by
  /// every `?salonId=` request server-side (T55).
  SalonId? _selectedSalonId;
  SalonId? get selectedSalonId => _selectedSalonId;

  /// « Mes salons » — the switcher payload (loaded at start + on demand).
  List<SalonMembershipInfo> _salons = const [];
  List<SalonMembershipInfo> get salons => _salons;
  bool get hasMultipleSalons => _salons.length > 1;

  /// Whether deleting this account removes a salon. The server removes every
  /// salon the account OWNS — its linked salon and each active owner
  /// membership (`provider_account_service.dart` deleteAccount) — and nothing
  /// of a salon where it is only a member. Not the role in the salon on
  /// screen: an owner looking at a salon they only manage still owns theirs.
  /// docs/design/pro-app-batch7.md §2.3 (B7.3).
  bool get ownsASalon =>
      (_provider?.providerId?.isNotEmpty ?? false) ||
      _salons.any((s) => s.isOwner);

  bool _loadingSalons = false;

  /// The load out, done — what [rereadMySalons] waits for.
  Future<void>? _salonsLoad;

  /// A join landed while a load was out ([acceptInvitation]): that load may
  /// have been answered before the join, so one more runs after it.
  bool _salonsAgain = false;

  /// Refresh « Mes salons » (best-effort — the switcher opens on cached
  /// data and refreshes in place). Each row carries its salon's go-live
  /// state (B0.18).
  Future<void> loadMySalons() async {
    if (_provider == null || _loadingSalons) return;
    final account = _account;
    _loadingSalons = true;
    final done = Completer<void>();
    _salonsLoad = done.future;
    try {
      final res = await serviceLocator.proService.getMySalons();
      if (account == _account && res.success && res.data != null) {
        _salons = res.data!.items;
        notifyListeners();
      }
    } catch (_) {
      /* keep the cached list */
    } finally {
      done.complete();
      if (account == _account) {
        _loadingSalons = false;
        _salonsLoad = null;
        if (_salonsAgain) {
          _salonsAgain = false;
          unawaited(loadMySalons());
        }
      }
    }
  }

  /// Switch the acting salon: validate against the server (the membership
  /// there becomes the new shape), persist the selection, and RESET every
  /// per-salon provider so no stale cross-salon data lingers. False = the
  /// switch did not happen — the caller stays on the current salon and the
  /// list refreshes; [switchSalonOutcome] says why.
  Future<bool> switchSalon(SalonId salonId) async =>
      await switchSalonOutcome(salonId) == SalonSwitchOutcome.switched;

  /// [switchSalon], saying why it did not happen — the picker names the
  /// network (docs/design/web-pro-no-connection-copy.md §5).
  Future<SalonSwitchOutcome> switchSalonOutcome(SalonId salonId) async {
    if (_provider == null) return SalonSwitchOutcome.refused;
    if (salonId == activeSalonId) return SalonSwitchOutcome.switched;
    final account = _account;
    _isLoading = true;
    notifyListeners();
    try {
      final res = await serviceLocator.proService.getMyProvider(
        salonId: salonId,
      );
      if (account != _account) return SalonSwitchOutcome.refused;
      if (res.success && res.data != null) {
        // The selection and the salon's shape move together, before any
        // await — a frame between them would see the new salon with the old
        // salon's clock.
        _selectedSalonId = salonId;
        _applyShape(res.data!);
        await _authService.setSelectedProviderSalon(salonId);
        if (account != _account) return SalonSwitchOutcome.refused;
        await _cacheShape();
        if (account != _account) return SalonSwitchOutcome.refused;
        ProSalonScope.resetAll();
        return SalonSwitchOutcome.switched;
      }
      // A per-salon denial (uniform 403) — likely revoked there since the
      // list loaded — or no answer at all. Refresh the list; the session
      // stays intact.
      await loadMySalons();
      return res.code == 'network'
          ? SalonSwitchOutcome.offline
          : SalonSwitchOutcome.refused;
    } catch (_) {
      // An answer that could not be read (the probe's decode threw): nothing
      // usable came back, as the web's unreadable 2xx — and choosing again
      // is safe, the selection is only persisted once the probe succeeds.
      return SalonSwitchOutcome.offline;
    } finally {
      if (account == _account) _isLoading = false;
      notifyListeners();
    }
  }

  /// Drop the selection back to the default salon (used when the selected
  /// salon refuses the session mid-flight).
  Future<void> _clearSalonSelection() async {
    _selectedSalonId = null;
    try {
      await _authService.setSelectedProviderSalon(null);
    } catch (_) {
      /* best-effort */
    }
  }

  /// The salon the session acts in: the switched-to salon first (R6), then
  /// the owner's linked salon, else the membership's. Screens use THIS
  /// (never `provider.id` — an account id is not a salon id). The services
  /// that read the salon from the session resolve it by the same function
  /// (docs/design/services-acting-salon.md).
  SalonId? get activeSalonId => resolveActingSalonId(
    selected: _selectedSalonId,
    linked: _provider?.providerId,
    membership: _membership?.salonId,
  );

  /// The acting salon's name: the membership's (cached in the session, so
  /// known at cold start; the salon payload arrives in the same response, so
  /// it never knows a name the membership doesn't). The account's
  /// `businessName` is a sign-up copy of its DEFAULT salon, so it answers
  /// only while that salon is the acting one — never after a switch
  /// (docs/design/r6-salon-fact-reads.md §2.3).
  ///
  /// [salonName] is for a sentence (« … l'accès à votre salon »); a title
  /// reads [knownSalonName] and writes « Salon » itself (unnamed_salon.dart).
  String get salonName => salonNameOr(knownSalonName, kUnnamedOwnSalon);

  /// The acting salon's name, or null when none is known.
  String? get knownSalonName {
    final fromMembership = _membership?.salonName;
    if (fromMembership != null && fromMembership.isNotEmpty) {
      return fromMembership;
    }
    final actingInDefault = _selectedSalonId == null && activeSalonId != null;
    final business = actingInDefault ? _provider?.businessName : null;
    return (business == null || business.isEmpty) ? null : business;
  }

  /// Capability gate. Fallback without a membership (legacy session /
  /// offline first frame): a linked OWNER account stays owner-shaped; a bare
  /// member gets the minimal surface until the fetch lands.
  bool can(String capability) =>
      _membership?.can(capability) ?? (_provider?.providerId != null);

  /// The refresh in flight, shared: a second caller joins it rather than
  /// returning early, so [completeRejoin] can wait for one started before the
  /// accept before it asks again. Shared by ONE account: the next one's
  /// starts its own ([_setProvider] drops this one).
  Future<void>? _membershipRefresh;

  /// Fetch + cache the membership. On `not_a_member` (revoked — R4a) the
  /// rejoin rule decides between « Invitations » and the « accès retiré »
  /// sign-out ([_onNotAMember]). R6: a `forbidden` on a SELECTED salon is a
  /// per-salon denial — the selection silently falls back to the default
  /// salon, never a sign-out. B0.18: the answer brings the acting salon's
  /// go-live state too ([salonGoLiveState]). An answer that comes after they
  /// switched salon is about the one they left: it changes nothing, the switch
  /// has read the new one.
  Future<void> refreshMembership() {
    if (_provider == null) return Future<void>.value();
    final account = _account;
    return _membershipRefresh ??= _refreshMembership().whenComplete(() {
      if (account == _account) _membershipRefresh = null;
    });
  }

  /// [refreshMembership] AFTER any refresh already out (B0.18 — a submit,
  /// [SalonStateRefresh]): joining that one would take an answer the server
  /// may have given BEFORE the change the caller just made, and the home
  /// card would keep the old state.
  @override
  Future<void> rereadMembership() async {
    final account = _account;
    final out = _membershipRefresh;
    if (out != null) await out;
    if (account == _account) await refreshMembership();
  }

  /// [loadMySalons] AFTER any load already out, for the same reason
  /// ([rereadMembership]): today's guard returns at once while one is out.
  @override
  Future<void> rereadMySalons() async {
    final account = _account;
    final out = _salonsLoad;
    if (out != null) await out;
    if (account == _account) await loadMySalons();
  }

  Future<void> _refreshMembership() async {
    final account = _account;
    final selected = _selectedSalonId;
    try {
      var res = await serviceLocator.proService.getMyProvider();
      if (account != _account || selected != _selectedSalonId) return;
      if (!res.success && res.code == 'forbidden' && _selectedSalonId != null) {
        await _clearSalonSelection();
        if (account != _account) return;
        // The lost salon's stores go with it, whatever the refetch answers
        // (B7.14 — docs/design/pro-app-batch7.md §2.14). Here, not inside
        // `_clearSalonSelection`: the rejoin gate calls that after its
        // awaits, and a reset there would empty the cards it seeded (S9).
        ProSalonScope.resetAll();
        res = await serviceLocator.proService.getMyProvider();
        if (account != _account || _selectedSalonId != null) return;
      }
      if (res.success && res.data != null) {
        await _takeShape(res.data!);
        notifyListeners();
      } else if (res.code == 'not_a_member') {
        await _onNotAMember();
      }
      // Network/other failures: keep the cached shape — server still guards.
    } catch (_) {
      /* keep the cached shape */
    }
  }

  bool _probing = false;

  /// The ProAccessGuard handler: a forbidden response somewhere probes the
  /// membership ONCE — an active member (capability miss) sees nothing; a
  /// revoked member goes through the rejoin rule (§5.3, no dead-end
  /// screens). Stands down while the rejoin gate holds the session or an
  /// accept is in flight: a 403 then is the lost salon's, already handled —
  /// or one answered BEFORE the accept, which must not undo it (C2).
  Future<void> checkMembershipAlive() async {
    if (_provider == null || _probing || _rejoinPending || _accepting) return;
    final account = _account;
    _probing = true;
    var fellBack = false;
    try {
      var res = await serviceLocator.proService.getMyProvider();
      if (account != _account) return;
      if (!res.success && res.code == 'forbidden' && _selectedSalonId != null) {
        // R6: revoked from the SELECTED salon only — fall back to the
        // default salon and reshape; the session survives.
        await _clearSalonSelection();
        if (account != _account) return;
        fellBack = true;
        // Whatever the refetch answers (B7.14): a failed one used to keep
        // the lost salon's stores, shown under the default salon's name.
        ProSalonScope.resetAll();
        res = await serviceLocator.proService.getMyProvider();
        if (account != _account) return;
        if (res.success && res.data != null) {
          await loadMySalons();
          if (account != _account) return;
        }
      }
      if (res.code == 'not_a_member') {
        await _onNotAMember();
      } else if (res.success && res.data != null) {
        await _takeShape(res.data!);
        notifyListeners();
        fellBack = false; // notified
      }
    } catch (_) {
      /* transient — the next action retries */
    } finally {
      if (account == _account) _probing = false;
      // The selection fell back and the default salon did not answer: the
      // session now acts in a salon it does not know — the gate must learn
      // it, though nothing else changed on screen.
      if (fellBack) notifyListeners();
    }
  }

  String? _revokedNotice;

  /// One-shot: the revoked salon's name for the login banner.
  String? consumeRevokedNotice() {
    final notice = _revokedNotice;
    _revokedNotice = null;
    return notice;
  }

  bool _sessionEndedNotice = false;

  /// True ONCE after the server ended the Pro session: the sign-in says
  /// « Votre session a expiré. Reconnectez-vous. » (pro-account-scope.md
  /// §2.3, Q2 = a), then it is spent.
  bool consumeSessionEndedNotice() {
    final notice = _sessionEndedNotice;
    _sessionEndedNotice = false;
    return notice;
  }

  /// [notice] is the salon named by the login banner — taken by the caller
  /// BEFORE anything is nulled (C1: a second answer computing it afterwards
  /// renamed it « votre salon »).
  Future<void> _signOutRevoked(String notice) async {
    _revokedNotice = notice;
    _membership = null;
    _activeSalon = null;
    _clearValidation();
    _keptFacts = null;
    await logout();
    _router.go('/pro/login');
  }

  // ---- The rejoin gate (docs/design/pro-rejoin-gate.md) ---------------------
  //
  // A former member re-invited used to be signed out by the very sign-in the
  // invitation e-mail asked for. On `not_a_member`, while the session is
  // still live, the pending invitations are asked for first: one or more →
  // « Invitations » in a locked mode, the session kept and the lost salon's
  // context dropped; none, or the question fails → today's sign-out (fail
  // closed). One decision point for all three paths — sign-in, cold start,
  // mid-session.

  bool _rejoinPending = false;

  /// The session is held on « Invitations » (§3): signed in, no salon.
  /// Nothing of the lost salon is reachable, and notification taps wait.
  bool get rejoinPending => _rejoinPending;

  List<TeamInvitation> _rejoinInvitations = const [];

  /// The cards the gate opens on — the list the decision already fetched.
  List<TeamInvitation> get rejoinInvitations => _rejoinInvitations;

  String? _rejoinNotice;
  String? _rejoinLostSalon;

  /// The salon whose access was lost, for the gate's banner — null when none
  /// is known: a sign-in from nothing has no membership, and « ce salon »
  /// above ANOTHER salon's card would read as that salon (§3).
  String? get rejoinRevokedSalon => _rejoinLostSalon;

  /// « Rejoindre » in flight — through [completeRejoin].
  bool _accepting = false;

  /// The not_a_member decision in flight. Single-flight (C1): the cold-start
  /// refresh and a guard probe can both answer not_a_member; they make ONE
  /// check, and the banner keeps the name taken by the first.
  Future<void>? _revokedCheck;

  Future<void> _onNotAMember() {
    final account = _account;
    return _revokedCheck ??= _decideOnRevoked().whenComplete(() {
      if (account == _account) _revokedCheck = null;
    });
  }

  Future<void> _decideOnRevoked() async {
    final account = _account;
    // Live session only; and while the gate holds it or an accept runs, a
    // not_a_member is the lost salon's, or older than the accept (C2).
    if (_provider == null || _rejoinPending || _accepting) return;
    final notice = salonName;
    final lostSalon = _membership?.salonName;
    final cards = await _invitationsOrNone();
    if (account != _account || _rejoinPending || _accepting) return;
    if (cards.isNotEmpty) {
      await _enterRejoin(cards, notice: notice, lostSalon: lostSalon);
      return;
    }
    // An empty (or failed) list may be an accept that just made the row
    // active — the reason it is no longer pending. Ask once more before
    // ending a session that may have a salon after all.
    if (await _membershipCameBack()) return;
    if (account != _account || _rejoinPending || _accepting) return;
    await _signOutRevoked(notice);
  }

  /// GET /me/provider/invitations — empty on ANY failure (offline, 401,
  /// 5xx): in doubt, no session without a salon is kept (§2.3, fail closed).
  Future<List<TeamInvitation>> _invitationsOrNone() async {
    try {
      final res = await serviceLocator.proTeamService.getMyInvitations();
      return res.success ? (res.data ?? const []) : const [];
    } catch (_) {
      return const [];
    }
  }

  /// The re-check before a sign-out (§2.4): a 200 means a membership exists
  /// again — the app takes its shape in place, as the R6 fallback does.
  /// False too once the account it was asked for has changed.
  Future<bool> _membershipCameBack() async {
    final account = _account;
    try {
      final res = await serviceLocator.proService.getMyProvider();
      if (account != _account || !res.success || res.data == null) return false;
      await _takeShape(res.data!);
      if (account != _account) return false;
      ProSalonScope.resetAll();
      unawaited(loadMySalons());
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Gate entry (§2.2): the session is kept, the lost salon is not — its
  /// membership, its cached shape, its selection and every per-salon store
  /// go now, BEFORE the gate seeds its cards (the reset empties them too).
  ///
  /// The stores are reset in the same synchronous block that raises
  /// [rejoinPending], before the first await: the storage writes below are
  /// platform-channel round trips on a phone, and a splash whose spin ends
  /// inside them reads [rejoinPending] and opens the gate (S9) — whose seed
  /// a reset arriving after it would empty, leaving a spinner.
  Future<void> _enterRejoin(
    List<TeamInvitation> cards, {
    required String notice,
    String? lostSalon,
  }) async {
    final account = _account;
    _rejoinPending = true;
    _rejoinInvitations = List.unmodifiable(cards);
    _rejoinNotice = notice;
    _rejoinLostSalon = (lostSalon?.isNotEmpty ?? false) ? lostSalon : null;
    _membership = null;
    _activeSalon = null;
    _clearValidation();
    _market = null;
    _keptFacts = null;
    _salons = const [];
    _salonsAgain = false;
    // No store's reset reloads anything, so the selection cleared just
    // below (after an await) is not read in between.
    ProSalonScope.resetAll();
    try {
      await _authService.cacheProviderMembership(null);
      if (account != _account) return;
      await _authService.cacheProviderSalonMarket(null);
      if (account != _account) return;
      await _authService.cacheProviderSalonFacts(null);
    } catch (_) {
      /* best-effort — the next refresh overwrites it */
    }
    if (account != _account) return;
    await _clearSalonSelection();
    if (account != _account) return;
    notifyListeners();
    _router.go('/pro/invitations');
  }

  /// « Déconnexion » on the gate (§4 S8): today's sign-out, the banner naming
  /// the lost salon. Plain — no re-check: the person asked to leave.
  Future<void> signOutRevoked() => _signOutRevoked(_rejoinNotice ?? salonName);

  /// The gate's last card is gone — declined (S6), or refused as expired or
  /// withdrawn (S3). The sign-out this calls for is decided on an EMPTY
  /// list, so GET /me/provider is asked once first (§2.4): a card can be
  /// gone because it was accepted — on the web, on another device, or by a
  /// first « Rejoindre » whose answer was lost — and then the person enters
  /// that salon instead of being told her access was withdrawn. True =
  /// entered a salon; false = signed out with the banner (or the session had
  /// already ended).
  Future<bool> leaveEmptiedRejoin() async {
    if (_provider == null || !_rejoinPending) return false;
    final account = _account;
    // Taken before anything is nulled (C1).
    final notice = _rejoinNotice ?? salonName;
    final cameBack = await _membershipCameBack();
    if (account != _account || !_rejoinPending) return false;
    if (cameBack) {
      _landInJoinedSalon(staff: isStaff);
      return true;
    }
    await _signOutRevoked(notice);
    return false;
  }

  /// The gate's session died under it: a refresh the server refused clears
  /// the stored session, and every answer on the gate then fails the same
  /// way (`unauthorized`). It ends as an expired session ends — the
  /// sign-in, WITHOUT the « accès retiré » banner: no access was withdrawn
  /// this time, and signing in again brings the gate back if it still holds.
  ///
  /// Only when the STORED session is really gone: a 401 alone is not that —
  /// RefreshingHttpClient ends a session on the server's refusal only, and
  /// signing out on less would throw a valid one away. True = signed out;
  /// false = the session still stands (the screen says « Une erreur est
  /// survenue. Réessayez. »).
  Future<bool> endExpiredRejoin() async {
    if (_provider == null || !_rejoinPending) return true;
    final account = _account;
    if (await _authService.getCurrentProvider() != null) return false;
    if (account != _account) return true;
    await logout();
    _router.go('/pro/login');
    return true;
  }

  /// « Rejoindre » on the gate (S2). [accept] is the accept call (the team
  /// store's, which drops the card on a refusal); while it runs and while the
  /// app takes the joined salon's shape, the membership checks stand down —
  /// a not_a_member answered before the accept must not sign out the person
  /// who just joined (C2). [onAccepted] fires between the two: the screen's
  /// full-screen loader. Null = refused; the gate stays.
  ///
  /// The session can end while the accept is out — the server answers with
  /// the token the request was sent under, so the join still stands. Then
  /// the member comes back but nothing navigates: a signed-out session is
  /// never routed into a salon (review findings 2, 9, 15). Not null in that
  /// case: null reads as a refusal, and a gate with no card left would start
  /// a second sign-out.
  Future<TeamMember?> acceptRejoin(
    Future<TeamMember?> Function() accept, {
    VoidCallback? onAccepted,
  }) async {
    if (!_rejoinPending || _accepting) return null;
    final account = _account;
    _accepting = true;
    try {
      final joined = await accept();
      if (joined == null) return null;
      if (account != _account || !_rejoinPending) return joined;
      onAccepted?.call();
      await completeRejoin(joinedRole: joined.role);
      return joined;
    } finally {
      if (account == _account) _accepting = false;
    }
  }

  /// An invitation accepted from inside a salon — Profil → Invitations, the
  /// « Accueil » and « Journée » card: the account belongs to one more salon,
  /// so « Mes salons » reloads. Before, only the rejoin gate's way out did,
  /// and the switcher missed the joined salon until its next load
  /// (docs/design/pro-app-batch7.md §2.6, B7.6).
  Future<TeamMember?> acceptInvitation(
    Future<TeamMember?> Function() accept,
  ) async {
    final account = _account;
    final joined = await accept();
    if (joined != null && account == _account) {
      // A load already out keeps its place; this one runs after it.
      if (_loadingSalons) {
        _salonsAgain = true;
      } else {
        unawaited(loadMySalons());
      }
    }
    return joined;
  }

  /// Leaves the gate into the joined salon: a refresh started before the
  /// accept is let land (its not_a_member is ignored), a fresh one gives the
  /// new shape, and the router goes to that salon's shell — the staff shell
  /// or the dashboard; [joinedRole] decides when the refresh failed. The
  /// gate is lifted only then, after the `go`, so a notification tap held
  /// meanwhile replays above the new shell rather than above the gate, whose
  /// `go` would drop it (S10). No per-salon reset here: the entry did it, and
  /// a reset now would empty the cards under a gate still on screen (C2).
  ///
  /// Only from a live gate, and again once the answers are back: a session
  /// that ended meanwhile (a sign-out) stays where its sign-out sent it.
  Future<void> completeRejoin({TeamRole? joinedRole}) async {
    if (_provider == null || !_rejoinPending) return;
    final account = _account;
    final inFlight = _membershipRefresh;
    if (inFlight != null) await inFlight;
    if (account != _account) return;
    await refreshMembership();
    if (account != _account || !_rejoinPending) return;
    final staff = _membership == null ? joinedRole == TeamRole.staff : isStaff;
    _landInJoinedSalon(staff: staff);
  }

  /// Off the gate into the salon the session now belongs to: lifted first
  /// without a notify, the router in the salon's shell, THEN the notify — a
  /// held notification tap replays above the shell, not above the gate (S10).
  void _landInJoinedSalon({required bool staff}) {
    _clearRejoin();
    unawaited(loadMySalons());
    _router.go(staff ? '/pro/staff' : '/pro/dashboard');
    notifyListeners();
  }

  void _clearRejoin() {
    _rejoinPending = false;
    _rejoinInvitations = const [];
    _rejoinNotice = null;
    _rejoinLostSalon = null;
  }

  /// [router] — where the session navigates on its own (a sign-out, the
  /// gate); the app's [ProRouter.router] unless a test passes its own.
  ProAuthProvider({GoRouter? router}) : _routerOverride = router {
    // The global 403 seam (access §5.3): forbidden responses anywhere in the
    // pro surfaces trigger ONE membership probe — revoked members sign out.
    ProAccessGuard.onForbidden = checkMembershipAlive;
    _sessionEnds = _authService.providerSessionEnded.listen(
      (_) => _onSessionEnded(),
    );
    ready = loadCurrentProvider();
  }

  late final StreamSubscription<void> _sessionEnds;

  @override
  void dispose() {
    _sessionEnds.cancel();
    super.dispose();
  }

  /// **Every change of WHO is signed in goes through here** (B9.14 —
  /// docs/design/pro-account-scope.md §2.1). When the account's id changes
  /// — the restore, each sign-in, each way out — every salon store and every
  /// account store is reset in this same synchronous block, before the
  /// caller notifies: no frame shows the receptionist the owner's figures.
  /// Another account is another salon, or another role in the same one. The
  /// same account (a membership refresh, a salon switch) resets nothing
  /// here; a switch resets the salon stores itself.
  ///
  /// It also moves the account number ([_account]), and forgets what the
  /// session held of the previous account — here rather than at the
  /// sign-out, which can fail and leave the sign-in on screen all the same:
  ///
  /// - its salon, its role there, its choice of salon, its gate;
  /// - what it still has out: those answers write nothing any more, and the
  ///   next account's own reads start at once instead of joining them.
  void _setProvider(ProviderUser? next) {
    final changed = next?.id != _provider?.id;
    _provider = next;
    if (!changed) return;
    _account++;
    _membership = null;
    _activeSalon = null;
    _clearValidation();
    _market = null;
    _keptFacts = null;
    _selectedSalonId = null;
    _salons = const [];
    _clearRejoin();
    _membershipRefresh = null;
    _loadingSalons = false;
    _salonsLoad = null;
    _salonsAgain = false;
    _probing = false;
    _revokedCheck = null;
    _accepting = false;
    _deletingAccount = false;
    _sessionEndedNotice = false;
    ProSalonScope.resetAll();
    AccountScope.resetAll();
  }

  /// A « Déconnexion » is under way: it clears the session itself, so a
  /// refusal heard meanwhile is that same way out — unless it fails, and
  /// then [_doneLeaving] ends the account all the same (consumer twin:
  /// `AuthProvider`, consumer-account-scope.md §11).
  bool _leaving = false;
  bool _endedWhileLeaving = false;

  /// The server refused to renew the Pro session
  /// (`AuthServiceInterface.providerSessionEnded`): out, to the sign-in,
  /// with the sentence. `logout` tries to unregister the device too — that
  /// needs the session that is gone, and is best-effort already.
  void _onSessionEnded() {
    if (_provider == null) return;
    if (_leaving) {
      _endedWhileLeaving = true;
      return;
    }
    unawaited(_endSession());
  }

  Future<void> _endSession() async {
    await logout();
    if (_provider != null) return; // the sign-out failed: _doneLeaving ends it
    _sessionEndedNotice = true;
    _router.go('/pro/login');
    notifyListeners();
  }

  /// The end of a « Déconnexion », whatever it answered. The caller
  /// notifies.
  void _doneLeaving() {
    _leaving = false;
    final ended = _endedWhileLeaving;
    _endedWhileLeaving = false;
    if (ended && _provider != null) {
      _setProvider(null);
      _sessionEndedNotice = true;
      _router.go('/pro/login');
    }
  }

  final GoRouter? _routerOverride;
  GoRouter get _router => _routerOverride ?? ProRouter.router;

  /// The constructor's session load — restore, then the live membership
  /// refresh. **What the Pro splash awaits**, rather than starting a load of
  /// its own: `main_pro.dart` builds this provider and then awaits the version
  /// gate (up to 1.5 s) before `runApp`, so a fast load has usually finished
  /// before the splash exists, and a second call would run it all again
  /// (docs/design/pro-open-animation.md §5).
  ///
  /// Never completes with an error: the load catches its own failures.
  late final Future<void> ready;

  final Completer<void> _restored = Completer<void>();

  /// Completes once the stored session, the cached membership and the salon
  /// selection have been read — local storage only, BEFORE the live refresh.
  /// From here [isAuthenticated] and [isStaff] answer from the stored session,
  /// which is what the splash routes on when the network is too slow to wait
  /// for (pro-open-animation.md §2.3). Once, for the constructor's load.
  Future<void> get restored => _restored.future;

  /// [restored], synchronously: before it, « signed out » only means « not
  /// read yet », and `ProSalonGate` waits rather than let a page build.
  bool get sessionRestored => _restored.isCompleted;

  void _markRestored() {
    if (!_restored.isCompleted) _restored.complete();
  }

  Future<void>? _loading;

  /// Restores the stored session, then refreshes the membership live — for
  /// an explicit reload; the cold start is [ready]. Concurrent callers share
  /// the load in flight: a second, parallel load would fire duplicate
  /// authenticated requests, exactly when the access token tends to be
  /// expired (docs/design/session-refresh.md).
  Future<void> loadCurrentProvider() =>
      _loading ??= _loadCurrentProvider().whenComplete(() {
        _loading = null;
      });

  Future<void> _loadCurrentProvider() async {
    var account = _account;
    _isLoading = true;
    notifyListeners();

    try {
      final stored = await _authService.getCurrentProvider();
      if (account != _account) return;
      _setProvider(stored);
      account = _account;
      _error = null;
      if (_provider != null) {
        // Instant shaping from the cached membership + the R6 selection,
        // then a live refresh (which also catches an offline revocation —
        // R4b — and validates the selection, falling back on a 403).
        // One by one: the phone's storage can fail at any of them, and what
        // was read before it stands.
        final membership = await _authService.getCachedProviderMembership();
        if (account != _account) return;
        _membership = membership;
        // The salon's clock with it — so a refresh that fails below still
        // leaves the salon known (pro-app-salon-not-loaded.md §3.1).
        final market = await _authService.getCachedProviderSalonMarket();
        if (account != _account) return;
        _market = market;
        // And what « Profil » shows of it, for an offline card (B8.3).
        final keptFacts = await _authService.getCachedProviderSalonFacts();
        if (account != _account) return;
        _keptFacts = keptFacts;
        final selected = await _authService.getSelectedProviderSalon();
        if (account != _account) return;
        _selectedSalonId = selected;
        _markRestored();
        // The stored shape is read: the first frame may take it now, before
        // the refresh below — the salon's clock included.
        notifyListeners();
        _syncPush();
        await refreshMembership();
        if (account != _account) return;
        unawaited(loadMySalons());
      }
    } catch (e) {
      if (account == _account) _error = kGenericErrorMessage;
    } finally {
      // Signed out, or the restore itself failed: there is nothing more the
      // stored session can say, so it counts as restored.
      _markRestored();
      if (account == _account) _isLoading = false;
      notifyListeners();
    }
  }

  // ---- Pro auth overhaul (docs/design/pro-auth-social.md) -------------------

  /// devCode from the last email-OTP request (dev backends only).
  String? _emailDevCode;
  String? get emailDevCode => _emailDevCode;

  /// Machine code of the last auth failure (e.g. `provider_not_found` → the
  /// login screen offers « Créer un compte »).
  String? _errorCode;
  String? get errorCode => _errorCode;

  // ---- Team access R3: the login invitation bridge --------------------------

  /// Pending invitations surfaced by the last login attempt (the 202
  /// bridge) + the identity proof to accept/decline them. Memory only —
  /// never persisted (short-lived credential).
  List<TeamInvitation> _pendingInvitations = const [];
  InvitationProof? _invitationProof;

  List<TeamInvitation> get pendingInvitations => _pendingInvitations;
  bool get hasPendingInvitations => _pendingInvitations.isNotEmpty;

  /// What every way in does once the server signed [user] in: the account,
  /// its push registration, its salon, « Mes salons ». False when it is no
  /// longer the one signed in by the time its salon answered — the read ended
  /// the session (S11), or the person left: whoever is signed in now did not
  /// come in by this call, and the wait on screen may be theirs.
  Future<bool> _enter(ProviderUser user) async {
    _setProvider(user);
    final account = _account;
    _syncPush();
    await refreshMembership();
    if (account != _account) return false;
    unawaited(loadMySalons());
    return true;
  }

  /// Login handling for the three bridged sign-ins: signed in → true;
  /// invitations → false with [pendingInvitations] set (the screen shows
  /// the « Invitations » step); failure → false with error/errorCode.
  /// Signed in but revoked with nothing pending → false with neither: the
  /// refresh ended the session and left [consumeRevokedNotice] (S11).
  Future<bool> _bridgedLogin(Future<ProviderLoginResult> Function() run) async {
    var mine = true;
    _isLoading = true;
    _error = null;
    _errorCode = null;
    _pendingInvitations = const [];
    _invitationProof = null;
    notifyListeners();
    try {
      final result = await run();
      if (result.signedIn) return mine = await _enter(result.provider!);
      if (result.hasInvitations) {
        _pendingInvitations = result.invitations;
        _invitationProof = result.proof;
        return false;
      }
      _errorCode = result.code;
      _error = _errorCode == 'cancelled'
          ? null
          : (result.error?.isNotEmpty ?? false
                ? result.error
                : 'Connexion impossible.');
      return false;
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      if (mine) _isLoading = false;
      notifyListeners();
    }
  }

  /// « Rejoindre » from the login step — accepts under the retained proof;
  /// success = authenticated (the session was persisted service-side).
  Future<bool> acceptPendingInvitation(String invitationId) async {
    final proof = _invitationProof;
    if (proof == null) return false;
    var mine = true;
    _isLoading = true;
    _error = null;
    _errorCode = null;
    notifyListeners();
    try {
      final response = await _authService.acceptProviderInvitation(
        invitationId,
        proof,
      );
      if (response.success && response.data != null) {
        _pendingInvitations = const [];
        _invitationProof = null;
        return mine = await _enter(response.data!);
      }
      _error = response.error ?? 'Invitation impossible à accepter.';
      _errorCode = response.code;
      return false;
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      if (mine) _isLoading = false;
      notifyListeners();
    }
  }

  /// « Refuser » from the login step — removes the card in place; an empty
  /// list falls back to today's « Créer un compte » messaging.
  Future<bool> declinePendingInvitation(String invitationId) async {
    final proof = _invitationProof;
    if (proof == null) return false;
    _isLoading = true;
    _error = null;
    _errorCode = null;
    notifyListeners();
    try {
      final response = await _authService.declineProviderInvitation(
        invitationId,
        proof,
      );
      if (!response.success) {
        _error = response.error ?? 'Refus impossible.';
        _errorCode = response.code;
        return false;
      }
      _pendingInvitations = _pendingInvitations
          .where((i) => i.id != invitationId)
          .toList(growable: false);
      if (_pendingInvitations.isEmpty) {
        _invitationProof = null;
        _errorCode = 'provider_not_found';
        _error = kNoProAccountMessage;
      }
      return true;
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// The sign-in's reset when Android's sign-up page comes back
  /// (docs/design/pro-android-signup.md §2.2): its last refusal forgotten.
  /// Not the held invitations, not the session notices.
  void clearFeedback() {
    if (_error == null && _errorCode == null) return;
    _error = null;
    _errorCode = null;
    notifyListeners();
  }

  /// Back/« Changer d'e-mail » from the invitations step — and Back from
  /// Android's sign-up, which drops what its check surfaced (§2.4 row 1).
  void clearPendingInvitations() {
    _pendingInvitations = const [];
    _invitationProof = null;
    _error = null;
    _errorCode = null;
    notifyListeners();
  }

  Future<bool> signInWithGoogle() =>
      _bridgedLogin(_authService.signInProviderWithGoogle);

  Future<bool> signInWithApple() =>
      _bridgedLogin(_authService.signInProviderWithApple);

  Future<bool> requestEmailOtp(String email) async {
    _isLoading = true;
    _error = null;
    _errorCode = null;
    notifyListeners();
    try {
      final response = await _authService.requestProviderEmailOtp(email);
      if (response.success) {
        _emailDevCode = (response.data?.isNotEmpty ?? false)
            ? response.data
            : null;
        return true;
      }
      _error = response.error ?? 'Envoi du code impossible.';
      _errorCode = response.code;
      return false;
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> verifyEmailOtp(String email, String code) =>
      _bridgedLogin(() => _authService.verifyProviderEmailOtp(email, code));

  // ---- B0.17: Android's sign-up (docs/design/pro-android-signup.md §2.5) ---
  //
  // Only the fenced Android screen calls these (`pro_login_only_test` pins
  // it), so the iOS program drops them. The outcome goes back to that screen,
  // which words it: a sign-up never writes the sign-in's `error`.

  /// « Continuer avec Google » on the sign-up: the sign-in check with that
  /// identity, then register (§2.1).
  Future<ProviderSignUpResult> signUpSalonWithGoogle(ProSignUpFields fields) =>
      _signUp(() => _authService.signUpProviderWithGoogle(fields));

  /// « Créer mon compte » with an e-mail code: the verify, then register.
  Future<ProviderSignUpResult> signUpSalonWithEmail(
    String email,
    String code,
    ProSignUpFields fields,
  ) => _signUp(() => _authService.signUpProviderWithEmail(email, code, fields));

  /// S4's « Créer plutôt mon propre salon »: register only, with the proof
  /// the check's 202 left here — or [proof], a new code for that same
  /// identity once the held one is spent (§2.5 S4, « with the held proof or
  /// a new code »). Its 201 drops the held invitations, which stay pending on
  /// the server; its refusals keep them, so the choice can be made again.
  Future<ProviderSignUpResult> createOwnSalonInstead(
    ProSignUpFields fields, {
    InvitationProof? proof,
  }) {
    final held = proof ?? _invitationProof;
    if (held == null) {
      return Future.value(
        const ProviderSignUpFailure(
          kGenericErrorMessage,
          stage: ProSignUpStage.register,
        ),
      );
    }
    return _signUp(
      () => _authService.registerProvider(held, fields),
      keepHeld: true,
    );
  }

  /// One sign-up call. [keepHeld] is register-only: it starts on what the
  /// last check left; a check replaces it (the 202 bridge's rule).
  ///
  /// Created or signed in: a sign-in's success steps — the sign-in's
  /// feedback cleared, then [_enter]. A refresh that ended the session (S3b)
  /// is [ProviderSignUpEnded], not a success.
  Future<ProviderSignUpResult> _signUp(
    Future<ProviderSignUpResult> Function() run, {
    bool keepHeld = false,
  }) async {
    var mine = true;
    _isLoading = true;
    if (!keepHeld) {
      _pendingInvitations = const [];
      _invitationProof = null;
    }
    notifyListeners();
    try {
      final result = await run();
      switch (result) {
        case ProviderSignUpCreated(:final provider) ||
            ProviderSignUpSignedIn(:final provider):
          _error = null;
          _errorCode = null;
          _pendingInvitations = const [];
          _invitationProof = null;
          mine = await _enter(provider);
          return mine ? result : const ProviderSignUpEnded();
        case ProviderSignUpInvited(:final invitations, :final proof):
          _error = null;
          _errorCode = null;
          _pendingInvitations = invitations;
          _invitationProof = proof;
          return result;
        case ProviderSignUpFailure() || ProviderSignUpEnded():
          return result;
      }
    } catch (_) {
      // In doubt, the answer may have been lost after the account was made
      // (S12): register's stage lets a later 200 land as created.
      return const ProviderSignUpFailure(
        kGenericErrorMessage,
        stage: ProSignUpStage.register,
      );
    } finally {
      if (mine) _isLoading = false;
      notifyListeners();
    }
  }

  /// Best-effort: register this device under the provider session if push
  /// permission is already granted. Never throws into the auth flow.
  void _syncPush() {
    try {
      unawaited(serviceLocator.proPushRegistration.registerIfGranted());
    } catch (_) {
      /* best-effort */
    }
  }

  /// « Déconnexion » is under way. It can take a few seconds on a bad network
  /// (the server ends the session first): its button says so, and is not
  /// tapped twice.
  bool get isSigningOut => _signingOut;
  bool _signingOut = false;

  /// One at a time: a refused session, the rejoin gate and the button can each
  /// ask for it, and a second one would act on whoever signed in after the
  /// first.
  Future<void> logout() =>
      _logout ??= _signOut().whenComplete(() => _logout = null);
  Future<void>? _logout;

  /// « Supprimer mon compte » is under way: its button says so and is not
  /// tapped twice — here rather than on « Profil », which may be closed and
  /// opened again meanwhile. « Déconnexion » stays open all along: a slow
  /// request holds nobody in.
  bool get isDeletingAccount => _deletingAccount;
  bool _deletingAccount = false;

  /// Deletes the signed-in account, then signs it out. The server's answer —
  /// a refusal leaves the person signed in, for the screen to say why — or
  /// null when there is nothing to do with it any more: someone else is
  /// signed in, who asked for nothing and is neither signed out nor spoken to;
  /// or she had already left, and it is done. Left and REFUSED, she is told:
  /// her account is still there (docs/design/pro-account-scope.md §13.1).
  Future<ApiResponse<void>?> deleteAccount() async {
    if (_provider == null || _deletingAccount) return null;
    final account = _account;
    _deletingAccount = true;
    notifyListeners();
    try {
      final answer = await serviceLocator.proService.deleteProviderAccount();
      if (someoneElseSince(account)) return null;
      if (!answer.success) return answer;
      if (account != _account) return null;
      await logout();
      return answer;
    } catch (_) {
      return someoneElseSince(account)
          ? null
          : ApiResponse.error(kGenericErrorMessage);
    } finally {
      if (account == _account) {
        _deletingAccount = false;
        notifyListeners();
      }
    }
  }

  Future<void> _signOut() async {
    _isLoading = true;
    _leaving = true;
    _signingOut = true;
    notifyListeners();

    try {
      // Unregister this device first — the call needs the live provider session.
      try {
        await serviceLocator.proPushRegistration.unregister();
      } catch (_) {
        /* best-effort */
      }
      await _authService.logoutProvider();
      _setProvider(null);
      _error = null;
    } catch (e) {
      // Still signed in: the account keeps its salon too.
      _error = kGenericErrorMessage;
    } finally {
      _doneLeaving();
      _signingOut = false;
      _isLoading = false;
      notifyListeners();
    }
  }
}
