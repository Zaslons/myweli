import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/validators.dart';
import '../../models/api_response.dart';
import '../../models/appointment.dart';
import '../../models/email_change_request.dart';
import '../../models/pro_membership.dart';
import '../../models/pro_sign_up_fields.dart';
import '../../models/provider_login_result.dart';
import '../../models/provider_sign_up_result.dart';
import '../../models/provider_user.dart';
import '../../models/salon_facts.dart';
import '../../models/salon_market.dart';
import '../../models/session.dart';
import '../../models/team_invitation.dart';
import '../../models/team_member.dart';
import '../../models/user.dart';
import '../interfaces/auth_service_interface.dart';
import '../interfaces/session_store.dart';
import 'mock_data.dart';
import 'mock_ids.dart';
import 'mock_locality_service.dart';

/// Per-phone OTP state the mock uses to emulate real SMS-OTP behaviour: a code
/// with an expiry, a wrong-attempt budget, and a resend budget.
class _OtpState {
  _OtpState({
    required this.code,
    required this.expiresAt,
    required this.attemptsLeft,
    required this.resendsLeft,
  });

  final String code;
  final DateTime expiresAt;
  int attemptsLeft;
  int resendsLeft;
}

class MockAuthService implements AuthServiceInterface {
  MockAuthService({Duration? otpValidity, SessionStore? sessionStore})
    : _otpValidity = otpValidity ?? AppConstants.otpValidity,
      _sessionStore = sessionStore ?? InMemorySessionStore();

  /// Demo code (no real SMS) — surfaced only in debug builds.
  static const String demoOtp = '123456';

  final Duration _otpValidity;
  final SessionStore _sessionStore;
  User? _currentUser;
  ProviderUser? _currentProvider;
  final Map<String, _OtpState> _otpStates = {};
  final Map<String, _OtpState> _emailOtpStates = {}; // lowercased email

  Future<void> _persistSession(User user) async {
    final session = Session(token: MockIds.next('mock_${user.id}'), user: user);
    await _sessionStore.save(jsonEncode(session.toJson()));
  }

  @override
  Future<ApiResponse<String>> sendOtp(String phoneNumber) async {
    await Future.delayed(AppConstants.mockDelay);

    final existing = _otpStates[phoneNumber];
    if (existing != null && existing.resendsLeft <= 0) {
      return ApiResponse.error(
        'Trop de demandes de code. Réessayez plus tard.',
        code: 'otp_resend_limit',
      );
    }
    final resendsLeft = existing == null
        ? AppConstants.otpMaxResends
        : existing.resendsLeft - 1;
    _otpStates[phoneNumber] = _OtpState(
      code: demoOtp,
      expiresAt: AppClock.now().add(_otpValidity),
      attemptsLeft: AppConstants.otpMaxAttempts,
      resendsLeft: resendsLeft,
    );

    return ApiResponse.success(demoOtp, message: 'Code OTP envoyé avec succès');
  }

  @override
  Future<ApiResponse<User>> verifyOtp(String phoneNumber, String otp) async {
    await Future.delayed(AppConstants.mockDelay);

    final state = _otpStates[phoneNumber];
    if (state == null) {
      return ApiResponse.error(
        'Aucun code actif. Demandez un nouveau code.',
        code: 'otp_none',
      );
    }
    if (AppClock.now().isAfter(state.expiresAt)) {
      _otpStates.remove(phoneNumber);
      return ApiResponse.error(
        'Code expiré. Demandez un nouveau code.',
        code: 'otp_expired',
      );
    }
    if (state.attemptsLeft <= 0) {
      return ApiResponse.error(
        'Trop de tentatives. Demandez un nouveau code.',
        code: 'otp_locked',
      );
    }
    if (state.code != otp) {
      state.attemptsLeft -= 1;
      if (state.attemptsLeft <= 0) {
        return ApiResponse.error(
          'Trop de tentatives. Demandez un nouveau code.',
          code: 'otp_locked',
        );
      }
      final n = state.attemptsLeft;
      return ApiResponse.error(
        'Code incorrect. $n ${n == 1 ? 'essai restant' : 'essais restants'}.',
        code: 'otp_invalid',
      );
    }

    final user = MockData.users.firstWhere(
      (u) => u.phoneNumber == phoneNumber,
      orElse: () {
        // **This path never registered the user it created**, unlike the e-mail
        // and social ones twenty lines below, which both `MockData.users.add`.
        // So a phone sign-in on an unknown number produced a live session for
        // an account that was not in the mock database: `deleteAccount`'s
        // `removeWhere` was a no-op on it, and any screen reading the user list
        // could not see them. Found by L2's gate asserting that a REFUSED
        // deletion leaves the account intact — it could not, because the
        // account was never there.
        final created = User(
          id: MockIds.next('user'),
          phoneNumber: phoneNumber,
          createdAt: AppClock.now(),
        );
        MockData.users.add(created);
        return created;
      },
    );
    _currentUser = user;
    _otpStates.remove(phoneNumber);
    await _persistSession(user);

    return ApiResponse.success(user, message: 'Connexion réussie');
  }

  // ---- Auth overhaul (docs/design/app-auth-social.md) ----------------------

  @override
  Future<ApiResponse<User>> signInWithGoogle() async {
    await Future.delayed(AppConstants.mockDelay);
    return _socialLogin(email: 'mock.google@myweli.test', provider: 'google');
  }

  @override
  Future<ApiResponse<User>> signInWithApple() async {
    await Future.delayed(AppConstants.mockDelay);
    return _socialLogin(email: 'mock.apple@myweli.test', provider: 'apple');
  }

  /// The account each mock identity is linked to — the server's `google_sub`
  /// and `apple_sub`, one fixed identity per provider here.
  final Map<String, String> _linkedTo = {};

  /// The server's order (account-email-change.md §5.1, decision 260): by the
  /// link first — an account that changed its address keeps its Google or
  /// Apple sign-in, and its own unproven address is proven; then the account
  /// that PROVED the address, which gets the link; else the address is taken
  /// from an unproven holder and an account created. A first login has NO
  /// phone, so the mandatory contact-phone step runs on mocks as in
  /// production.
  Future<ApiResponse<User>> _socialLogin({
    required String email,
    required String provider,
  }) async {
    final linked = _linkedTo[provider];
    final byLink = linked == null
        ? -1
        : MockData.users.indexWhere((u) => u.id == linked);
    late User user;
    if (byLink != -1) {
      user = MockData.users[byLink];
      if (user.email?.toLowerCase() == email && !user.emailVerified) {
        user = user.copyWith(emailVerified: true);
        MockData.users[byLink] = user;
      }
    } else {
      user = MockData.users.firstWhere(
        (u) => u.email?.toLowerCase() == email && u.emailVerified,
        orElse: () {
          _takeUnproven(email);
          final created = User(
            id: MockIds.next('user'),
            email: email,
            emailVerified: true,
            authProvider: provider,
            createdAt: AppClock.now(),
          );
          MockData.users.add(created);
          return created;
        },
      );
      _linkedTo[provider] = user.id;
    }
    _currentUser = user;
    await _persistSession(user);
    return ApiResponse.success(user, message: 'Connexion réussie');
  }

  /// Any account holding [key] UNPROVEN loses it (decision 260): an address
  /// belongs to whoever proved it.
  void _takeUnproven(String key) {
    for (var i = 0; i < MockData.users.length; i++) {
      final u = MockData.users[i];
      if (u.email?.toLowerCase() == key && !u.emailVerified) {
        MockData.users[i] = _withoutEmail(u);
        if (_currentUser?.id == u.id) _currentUser = MockData.users[i];
      }
    }
  }

  /// `copyWith` cannot null a field.
  static User _withoutEmail(User u) => User(
    id: u.id,
    phoneNumber: u.phoneNumber,
    phoneVerified: u.phoneVerified,
    name: u.name,
    authProvider: u.authProvider,
    avatarUrl: u.avatarUrl,
    createdAt: u.createdAt,
  );

  @override
  Future<ApiResponse<String>> requestEmailOtp(String email) async {
    await Future.delayed(AppConstants.mockDelay);
    return _issueEmailCode(email.trim().toLowerCase());
  }

  /// One code per address, shared by the sign-in and the address change, as
  /// on the server (`email_otp_codes`; account-email-change.md §3.1).
  ApiResponse<String> _issueEmailCode(String key) {
    final existing = _emailOtpStates[key];
    final expired =
        existing != null && AppClock.now().isAfter(existing.expiresAt);
    if (existing != null && !expired && existing.resendsLeft <= 0) {
      return ApiResponse.error(
        'Trop de demandes de code. Réessayez plus tard.',
        code: 'otp_resend_limit',
      );
    }
    final resendsLeft = (existing == null || expired)
        ? AppConstants.otpMaxResends
        : existing.resendsLeft - 1;
    _emailOtpStates[key] = _OtpState(
      code: demoOtp,
      expiresAt: AppClock.now().add(_otpValidity),
      attemptsLeft: AppConstants.otpMaxAttempts,
      resendsLeft: resendsLeft,
    );
    return ApiResponse.success(demoOtp, message: 'Code envoyé par e-mail');
  }

  @override
  Future<ApiResponse<User>> verifyEmailOtp(String email, String code) async {
    await Future.delayed(AppConstants.mockDelay);
    final key = email.trim().toLowerCase();
    final refused = _checkEmailCode<User>(key, code);
    if (refused != null) return refused;
    _emailOtpStates.remove(key);
    // Inbox proven → find the account that PROVED it, else take it from an
    // unproven holder and create one (decision 260); a fresh account has no
    // phone (the mandatory phone step follows).
    final user = MockData.users.firstWhere(
      (u) => u.email?.toLowerCase() == key && u.emailVerified,
      orElse: () {
        _takeUnproven(key);
        final created = User(
          id: MockIds.next('user'),
          email: key,
          emailVerified: true,
          authProvider: 'email',
          createdAt: AppClock.now(),
        );
        MockData.users.add(created);
        return created;
      },
    );
    _currentUser = user;
    await _persistSession(user);
    return ApiResponse.success(user, message: 'Connexion réussie');
  }

  /// [key]'s code checked, NOT consumed: null when [code] is right, else the
  /// refusal — a wrong code spends an attempt. [prefix] names the current
  /// address's code (`current_`, decision 265).
  ApiResponse<T>? _checkEmailCode<T>(
    String key,
    String code, {
    String prefix = '',
  }) {
    final state = _emailOtpStates[key];
    if (state == null) {
      return ApiResponse.error(
        'Aucun code actif. Demandez un nouveau code.',
        code: '${prefix}otp_none',
      );
    }
    if (AppClock.now().isAfter(state.expiresAt)) {
      _emailOtpStates.remove(key);
      return ApiResponse.error(
        'Code expiré. Demandez un nouveau code.',
        code: '${prefix}otp_expired',
      );
    }
    if (state.attemptsLeft <= 0 || state.code != code) {
      state.attemptsLeft -= 1;
      final locked = state.attemptsLeft <= 0;
      return ApiResponse.error(
        locked
            ? 'Trop de tentatives. Demandez un nouveau code.'
            : 'Code incorrect.',
        code: locked ? '${prefix}otp_locked' : '${prefix}otp_invalid',
      );
    }
    return null;
  }

  // ---- The address change (B16.3 — docs/design/account-email-change.md) ----

  /// Decision 265's test, as the server's (`emailIsOnlySignIn`): a proven
  /// address and no Google or Apple link.
  bool _emailIsOnlySignIn(User user) =>
      user.email != null &&
      user.emailVerified &&
      !_linkedTo.containsValue(user.id);

  @override
  Future<ApiResponse<EmailChangeRequest>> requestEmailChange(
    String email,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final user = _currentUser;
    if (user == null) return ApiResponse.error('Utilisateur non connecté');
    final key = email.trim().toLowerCase();
    if (Validators.email(key) != null) {
      return ApiResponse.error('E-mail invalide.', code: 'invalid_email');
    }
    if (user.email?.toLowerCase() == key && user.emailVerified) {
      return ApiResponse.error(
        'C’est déjà votre adresse.',
        code: 'email_unchanged',
      );
    }
    final sent = _issueEmailCode(key);
    if (!sent.success) return ApiResponse.error(sent.error!, code: sent.code);
    final second = _emailIsOnlySignIn(user);
    // Its resend budget spent is no refusal: a live code already sits in
    // that inbox (the server's 202, `currentCodeSent: true`).
    if (second) _issueEmailCode(user.email!.toLowerCase());
    return ApiResponse.success(
      EmailChangeRequest(
        expiresInSeconds: _otpValidity.inSeconds,
        currentCodeSent: second,
        devCode: demoOtp,
        currentDevCode: second ? demoOtp : null,
      ),
    );
  }

  @override
  Future<ApiResponse<User>> confirmEmailChange(
    String email,
    String code, {
    String? currentCode,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    final user = _currentUser;
    if (user == null) return ApiResponse.error('Utilisateur non connecté');
    final key = email.trim().toLowerCase();
    if (user.email?.toLowerCase() == key && user.emailVerified) {
      return ApiResponse.error(
        'C’est déjà votre adresse.',
        code: 'email_unchanged',
      );
    }
    // The server's order (§8.4): the new code first, so « taken » is said
    // only to whoever holds the inbox (decision 262).
    final refused = _checkEmailCode<User>(key, code);
    if (refused != null) return refused;
    final takenByAnother = MockData.users.any(
      (u) =>
          u.id != user.id && u.email?.toLowerCase() == key && u.emailVerified,
    );
    if (takenByAnother) {
      // Nothing consumed: the code still signs its owner in.
      return ApiResponse.error(kEmailTakenMessage, code: 'email_taken');
    }
    final current = user.email?.toLowerCase();
    if (_emailIsOnlySignIn(user)) {
      if (currentCode == null) {
        return ApiResponse.error(
          'Aucun code actif. Demandez un nouveau code.',
          code: 'current_otp_none',
        );
      }
      final refusedCurrent = _checkEmailCode<User>(
        current!,
        currentCode,
        prefix: 'current_',
      );
      if (refusedCurrent != null) return refusedCurrent;
      _emailOtpStates.remove(current);
    }
    _emailOtpStates.remove(key);
    _takeUnproven(key);
    final updated = user.copyWith(email: key, emailVerified: true);
    _currentUser = updated;
    final index = MockData.users.indexWhere((u) => u.id == updated.id);
    if (index != -1) MockData.users[index] = updated;
    await _persistSession(updated);
    return ApiResponse.success(updated);
  }

  @override
  Future<void> logout() async {
    await Future.delayed(const Duration(milliseconds: 100));
    _currentUser = null;
    await _sessionStore.clear();
  }

  final _sessionEnded = StreamController<void>.broadcast();

  @override
  Stream<void> get sessionEnded => _sessionEnded.stream;

  /// What a refused refresh does to the real service (`RefreshingHttpClient`
  /// clears the stored session and says so): the session ends without a
  /// sign-out. The doubles fail the way the server does (B9.6) — the demo has
  /// no server to refuse anything, so only a test calls this.
  /// docs/design/consumer-account-scope.md §2.4.
  @visibleForTesting
  Future<void> expireSession() async {
    _currentUser = null;
    await _sessionStore.clear();
    _sessionEnded.add(null);
  }

  final _providerSessionEnded = StreamController<void>.broadcast();

  @override
  Stream<void> get providerSessionEnded => _providerSessionEnded.stream;

  /// [expireSession] for the provider session.
  @visibleForTesting
  Future<void> expireProviderSession() async {
    _currentProvider = null;
    _cachedMembership = null;
    _cachedSalonMarket = null;
    _cachedSalonFacts = null;
    _selectedSalonId = null;
    _providerSessionEnded.add(null);
  }

  @override
  Future<User?> getCurrentUser() async {
    await Future.delayed(const Duration(milliseconds: 50));
    if (_currentUser != null) return _currentUser;

    final raw = await _sessionStore.read();
    if (raw == null) return null;
    try {
      final session = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (session.isExpired(AppClock.now())) {
        await _sessionStore.clear();
        return null;
      }
      _currentUser = session.user;
      return _currentUser;
    } catch (_) {
      await _sessionStore.clear();
      return null;
    }
  }

  @override
  Future<ApiResponse<User>> refreshCurrentUser() async {
    final user = await getCurrentUser();
    return user == null
        ? ApiResponse.error('Utilisateur non connecté')
        : ApiResponse.success(user);
  }

  @override
  Future<ApiResponse<User>> updateUser({
    String? name,
    String? avatarUrl,
    String? phone,
  }) async {
    await Future.delayed(AppConstants.mockDelay);

    if (_currentUser == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }

    var updatedUser = _currentUser!.copyWith(
      name: (name != null && name.isNotEmpty) ? name : _currentUser!.name,
      avatarUrl: avatarUrl ?? _currentUser!.avatarUrl,
    );
    if (phone != null && phone != _currentUser!.phoneNumber) {
      // Contact phone: unverified until proven via SMS later. copyWith can't
      // null a field, so rebuild for the clear case.
      updatedUser = phone.isEmpty
          ? User(
              id: updatedUser.id,
              name: updatedUser.name,
              email: updatedUser.email,
              emailVerified: updatedUser.emailVerified,
              authProvider: updatedUser.authProvider,
              avatarUrl: updatedUser.avatarUrl,
              createdAt: updatedUser.createdAt,
            )
          : updatedUser.copyWith(phoneNumber: phone, phoneVerified: false);
    }

    _currentUser = updatedUser;

    final index = MockData.users.indexWhere((u) => u.id == _currentUser!.id);
    if (index != -1) {
      MockData.users[index] = updatedUser;
    }
    await _persistSession(updatedUser);

    return ApiResponse.success(updatedUser);
  }

  @override
  Future<ApiResponse<void>> deleteAccount() async {
    await Future.delayed(AppConstants.mockDelay);

    final user = _currentUser;
    if (user == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }

    // L2 — settle the agenda first, exactly as the API does (409
    // `future_bookings`). The mock refuses the same way so the app behaves
    // identically off-network: a mock that only ever succeeds would let this
    // whole flow ship untested against its own failure mode.
    final now = AppClock.now();
    final hasFuture = MockData.appointments.any(
      (a) =>
          a.userId == user.id &&
          (a.status == AppointmentStatus.confirmed ||
              a.status == AppointmentStatus.pending) &&
          a.appointmentDate.isAfter(now),
    );
    if (hasFuture) {
      return ApiResponse.error(
        'Annulez vos rendez-vous à venir avant de supprimer votre compte.',
        code: 'future_bookings',
      );
    }

    MockData.users.removeWhere((u) => u.id == user.id);
    _otpStates.remove(user.phoneNumber);
    _currentUser = null;
    await _sessionStore.clear();

    return ApiResponse.success(null, message: 'Compte supprimé');
  }

  // ---- Pro auth overhaul (docs/design/pro-auth-social.md) -------------------

  /// Mock salon Google identity — LOGIN-ONLY (no auto-create).
  static const String mockProGoogleEmail = 'mock.google@salon.test';

  /// The identity Google's sheet answers with, here. [mockProGoogleEmail] by
  /// default, which has a seeded invitation, so its sign-in and its Android
  /// sign-up both meet the 202 bridge; a test or a mock build sets a fresh
  /// address to reach the no-account answer (docs/design/pro-android-signup.md
  /// §5.2, « A settable Google e-mail »).
  String proGoogleEmail = mockProGoogleEmail;

  /// Mock salon Apple identity — the twin of [mockProGoogleEmail]. It was an
  /// inline literal in `signInProviderWithApple` until registration needed the
  /// same value in two places.
  static const String mockProAppleEmail = 'mock.apple@salon.test';

  /// The salon Apple identity [signInProviderWithApple] signs in — settable,
  /// as [proGoogleEmail] is, so a test or a mock build can reach the Apple
  /// answers too.
  String proAppleEmail = mockProAppleEmail;

  /// The mock's stand-in for « a Pro account linked to ANOTHER Google account
  /// (Apple ID) »: the mock keeps no links, so a Google or Apple sign-in with
  /// this address answers what the server does for that account, `409
  /// social_link_taken`, and the sign-up stops at its check (B16.4,
  /// decision 284; docs/design/auth-store-twins.md §5.6). Set it as
  /// [proGoogleEmail] or [proAppleEmail] to see the refusal.
  static const String mockProLinkedElsewhereEmail = 'relie.ailleurs@salon.test';

  final Map<String, String> _providerEmailOtpStore = {}; // email -> otp

  ProviderUser? _providerByEmail(String email) {
    final key = email.trim().toLowerCase();
    for (final p in MockData.providerUsers) {
      if (p.email?.toLowerCase() == key) return p;
    }
    return null;
  }

  /// Unexpired invitee cards for a verified email (the mock 202 bridge).
  List<TeamInvitation> _pendingInvitationsFor(String email) {
    final cards =
        MockData.teamInvitations[email.toLowerCase()] ??
        const <TeamInvitation>[];
    return cards
        .where(
          (c) => c.expiresAt == null || c.expiresAt!.isAfter(AppClock.now()),
        )
        .toList();
  }

  /// Three-way login (team access R3): account → signed in · pending
  /// invitations → invited (with the proof to accept) · else not found.
  ProviderLoginResult _providerLogin(
    String email,
    InvitationProof? proof, {
    String? linkTaken,
  }) {
    // [linkTaken] is the Google or Apple call's sentence: only those routes
    // can meet an account linked elsewhere.
    if (linkTaken != null &&
        email.trim().toLowerCase() == mockProLinkedElsewhereEmail) {
      return ProviderLoginResult.failure(linkTaken, code: 'social_link_taken');
    }
    final account = _providerByEmail(email);
    if (account != null) {
      _currentProvider = account;
      return ProviderLoginResult.signedIn(account);
    }
    if (proof != null) {
      final invitations = _pendingInvitationsFor(email);
      if (invitations.isNotEmpty) {
        return ProviderLoginResult.invited(invitations, proof);
      }
    }
    return const ProviderLoginResult.failure(
      kNoProAccountMessage,
      code: 'provider_not_found',
    );
  }

  @override
  Future<ProviderLoginResult> signInProviderWithGoogle() async {
    await Future.delayed(AppConstants.mockDelay);
    return _providerLogin(
      proGoogleEmail,
      const GoogleInvitationProof('mock-google-id-token'),
      linkTaken: kGoogleLinkTakenMessage,
    );
  }

  @override
  Future<ProviderLoginResult> signInProviderWithApple() async {
    await Future.delayed(AppConstants.mockDelay);
    // No 202 bridge on the Apple route (contract) — never `.invited`.
    return _providerLogin(
      proAppleEmail,
      null,
      linkTaken: kAppleLinkTakenMessage,
    );
  }

  @override
  Future<ApiResponse<String>> requestProviderEmailOtp(String email) async {
    await Future.delayed(AppConstants.mockDelay);
    _providerEmailOtpStore[email.trim().toLowerCase()] = demoOtp;
    return ApiResponse.success(demoOtp, message: 'Code envoyé par e-mail');
  }

  @override
  Future<ProviderLoginResult> verifyProviderEmailOtp(
    String email,
    String code,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final key = email.trim().toLowerCase();
    if (_providerEmailOtpStore[key] != code) {
      return const ProviderLoginResult.failure(
        'Code incorrect.',
        code: 'otp_invalid',
      );
    }
    // LOGIN-ONLY; a correct code with no salon stays unconsumed, for the
    // invitation ACCEPT (the 202 bridge never consumes it).
    final res = _providerLogin(key, EmailOtpInvitationProof(key, code));
    if (res.signedIn) _providerEmailOtpStore.remove(key);
    return res;
  }

  /// Resolve + check the invitation proof; returns the proven email or null.
  /// The email code is validated WITHOUT being consumed (accept consumes it
  /// on success — mirrors the backend, T37).
  String? _provenEmail(InvitationProof proof) => switch (proof) {
    GoogleInvitationProof() => proGoogleEmail,
    EmailOtpInvitationProof(:final email, :final code) =>
      _providerEmailOtpStore[email.trim().toLowerCase()] == code
          ? email.trim().toLowerCase()
          : null,
  };

  @override
  Future<ApiResponse<ProviderUser>> acceptProviderInvitation(
    String invitationId,
    InvitationProof proof,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final email = _provenEmail(proof);
    if (email == null) {
      return ApiResponse.error('Code incorrect.', code: 'otp_invalid');
    }
    final cards = MockData.teamInvitations[email] ?? const <TeamInvitation>[];
    TeamInvitation? card;
    for (final c in cards) {
      if (c.id == invitationId) card = c;
    }
    if (card == null) {
      return ApiResponse.error('Invitation introuvable.', code: 'not_found');
    }
    if (card.expiresAt != null && card.expiresAt!.isBefore(AppClock.now())) {
      return ApiResponse.error(
        'Cette invitation a expiré. Demandez au salon de la renvoyer.',
        code: 'invitation_expired',
      );
    }

    // Existing account signs in; otherwise a BARE member account is created
    // (no business fields, no salon — the provisioning guard holds).
    var account = _providerByEmail(email);
    if (account == null) {
      account = ProviderUser(
        id: MockIds.next('member'),
        phoneNumber: '',
        businessName: '',
        businessType: BusinessType.other,
        email: email,
        createdAt: AppClock.now(),
      );
      MockData.providerUsers.add(account);
    }
    _currentProvider = account;
    _providerEmailOtpStore.remove(email);

    // Activate the roster row (when this salon's roster is modeled).
    final i = MockData.teamMembers.indexWhere((m) => m.id == invitationId);
    if (i != -1) {
      MockData.teamMembers[i] = MockData.teamMembers[i].copyWith(
        status: TeamMemberStatus.active,
        accountId: account.id,
        acceptedAt: AppClock.now(),
      );
    }
    MockData.teamInvitations[email]?.removeWhere((c) => c.id == invitationId);
    return ApiResponse.success(account, message: 'Invitation acceptée');
  }

  @override
  Future<ApiResponse<bool>> declineProviderInvitation(
    String invitationId,
    InvitationProof proof,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final email = _provenEmail(proof);
    if (email == null) {
      return ApiResponse.error('Code incorrect.', code: 'otp_invalid');
    }
    final cards = MockData.teamInvitations[email];
    final exists = cards?.any((c) => c.id == invitationId) ?? false;
    if (!exists) {
      return ApiResponse.error('Invitation introuvable.', code: 'not_found');
    }
    // The probe never consumes the code — another invitation stays acceptable.
    cards!.removeWhere((c) => c.id == invitationId);
    MockData.teamMembers.removeWhere((m) => m.id == invitationId);
    return ApiResponse.success(true);
  }

  // ---- Android sign-up (docs/design/pro-android-signup.md §2.1, §5.2) -------
  //
  // The real service's shape: the sign-in check with the identity first, then
  // register with the same proof on `provider_not_found` only. Sentences come
  // from the shared table and the sign-in's own — no sign-up copy here (§5.2).

  @override
  Future<ProviderSignUpResult> signUpProviderWithGoogle(
    ProSignUpFields fields,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    const proof = GoogleInvitationProof('mock-google-id-token');
    return _signUpWith(
      _providerLogin(proGoogleEmail, proof, linkTaken: kGoogleLinkTakenMessage),
      proof,
      fields,
    );
  }

  @override
  Future<ProviderSignUpResult> signUpProviderWithEmail(
    String email,
    String code,
    ProSignUpFields fields,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final key = email.trim().toLowerCase();
    if (_providerEmailOtpStore[key] != code) {
      return const ProviderSignUpFailure(
        'Code incorrect.',
        code: 'otp_invalid',
        stage: ProSignUpStage.check,
      );
    }
    final proof = EmailOtpInvitationProof(key, code);
    final login = _providerLogin(key, proof);
    // A sign-in consumes the code; a 404 or a 202 leaves it usable.
    if (login.signedIn) _providerEmailOtpStore.remove(key);
    return _signUpWith(login, proof, fields);
  }

  Future<ProviderSignUpResult> _signUpWith(
    ProviderLoginResult login,
    InvitationProof proof,
    ProSignUpFields fields,
  ) async {
    final provider = login.provider;
    if (provider != null) return ProviderSignUpSignedIn(provider);
    final held = login.proof;
    if (login.hasInvitations && held != null) {
      return ProviderSignUpInvited(login.invitations, held);
    }
    if (login.code != 'provider_not_found') {
      return ProviderSignUpFailure(
        login.error ?? kGenericErrorMessage,
        code: login.code,
        stage: ProSignUpStage.check,
      );
    }
    // A second call, with its own latency — as on the server.
    return registerProvider(proof, fields);
  }

  @override
  Future<ProviderSignUpResult> registerProvider(
    InvitationProof proof,
    ProSignUpFields fields,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    return _register(proof, fields);
  }

  /// `POST /auth/provider/register`, the server's order: the salon's fields
  /// first (so their faults leave the code usable), then the identity, then
  /// the account with its DRAFT salon and OWNER link (salon provisioning).
  ProviderSignUpResult _register(
    InvitationProof proof,
    ProSignUpFields fields,
  ) {
    ProviderSignUpFailure refused(String message, String code) =>
        ProviderSignUpFailure(
          message,
          code: code,
          stage: ProSignUpStage.register,
        );
    final name = fields.businessName.trim();
    if (name.isEmpty || name.runes.length > _maxBusinessNameChars) {
      return refused('Numéro ou code invalide.', 'invalid_input');
    }
    if (Validators.phoneNumber(fields.phoneNumber) != null) {
      return refused('Numéro ou code invalide.', 'invalid_phone');
    }
    final areaId = fields.areaId;
    if (areaId != null && !MockLocalityService.areaIds.contains(areaId)) {
      return refused(kGenericErrorMessage, 'invalid_area');
    }
    final email = _provenEmail(proof);
    if (email == null) return refused('Code incorrect.', 'otp_invalid');
    if (_providerByEmail(email) != null) {
      return refused(
        'Un compte existe déjà pour ce numéro. Connectez-vous.',
        'provider_exists',
      );
    }
    _providerEmailOtpStore.remove(email);
    // A run-time salon reads `draft` until MyWeli's validation
    // (`MockData.salonStatusOf`): never live from here.
    final salonId = SalonId(MockIds.next('provider_reg'));
    MockData.providers.add(
      MockData.newSalon(
        id: salonId,
        name: name,
        businessType: fields.businessType,
        phoneNumber: fields.phoneNumber,
        address: fields.address,
      ),
    );
    final account = ProviderUser(
      id: MockIds.next('provider'),
      phoneNumber: fields.phoneNumber,
      businessName: name,
      businessType: fields.businessType,
      email: email,
      address: fields.address,
      createdAt: AppClock.now(),
      providerId: salonId,
    );
    MockData.providerUsers.add(account);
    _currentProvider = account;
    return ProviderSignUpCreated(account);
  }

  /// The server's cap (`SalonProvisioningService.maxBusinessNameChars`), in
  /// code points as it counts them.
  static const int _maxBusinessNameChars = 120;

  ProMembership? _cachedMembership;

  @override
  Future<void> cacheProviderMembership(ProMembership? membership) async {
    if (_currentProvider == null) return;
    _cachedMembership = membership;
  }

  @override
  Future<ProMembership?> getCachedProviderMembership() async =>
      _cachedMembership;

  SalonMarket? _cachedSalonMarket;

  @override
  Future<void> cacheProviderSalonMarket(SalonMarket? market) async {
    if (_currentProvider == null) return;
    _cachedSalonMarket = market;
  }

  @override
  Future<SalonMarket?> getCachedProviderSalonMarket() async =>
      _cachedSalonMarket;

  SalonFacts? _cachedSalonFacts;

  @override
  Future<void> cacheProviderSalonFacts(SalonFacts? facts) async {
    if (_currentProvider == null) return;
    _cachedSalonFacts = facts;
  }

  @override
  Future<SalonFacts?> getCachedProviderSalonFacts() async => _cachedSalonFacts;

  /// R6: the mock's in-memory salon selection (persistence-parity with the
  /// API session store for the life of the process).
  SalonId? _selectedSalonId;

  @override
  Future<void> setSelectedProviderSalon(SalonId? salonId) async {
    if (_currentProvider == null) return;
    _selectedSalonId = salonId;
  }

  @override
  Future<SalonId?> getSelectedProviderSalon() async => _selectedSalonId;

  @override
  Future<ProviderUser?> getCurrentProvider() async {
    await Future.delayed(const Duration(milliseconds: 50));
    return _currentProvider;
  }

  @override
  Future<void> logoutProvider() async {
    _cachedMembership = null;
    _cachedSalonMarket = null;
    _cachedSalonFacts = null;
    _selectedSalonId = null;
    await Future.delayed(const Duration(milliseconds: 100));
    _currentProvider = null;
  }
}
