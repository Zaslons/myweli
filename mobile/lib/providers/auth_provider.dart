import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/access/account_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../models/api_response.dart';
import '../models/email_change_request.dart';
import '../models/user.dart';
import '../services/interfaces/auth_service_interface.dart';
import '../services/interfaces/image_upload_service_interface.dart';

/// What « Supprimer mon compte » came to, for the person who asked. [refusal]:
/// why the account is still there; null once it is deleted. [signedOut]:
/// whether that is what signed her out — she may have left before the answer.
typedef AccountDeletion = ({String? refusal, bool signedOut});

class AuthProvider extends ChangeNotifier {
  final AuthServiceInterface _authService = serviceLocator.authService;
  // Resolved lazily so constructing AuthProvider doesn't require the upload
  // service to be registered (only uploadAvatar needs it).
  ImageUploadServiceInterface get _uploadService =>
      serviceLocator.avatarImageUploadService;

  User? _user;
  bool _isLoading = false;
  bool _isUploadingAvatar = false;
  double _avatarProgress = 0;
  String? _error;
  String? _otpErrorCode;
  String? _updateErrorCode;

  User? get user => _user;
  bool get isLoading => _isLoading;
  bool get isUploadingAvatar => _isUploadingAvatar;
  double get avatarProgress => _avatarProgress;
  String? get error => _error;

  /// Machine-readable code for the last OTP failure (e.g. `otp_locked`,
  /// `otp_expired`), so the OTP screen can render the right state.
  String? get otpErrorCode => _otpErrorCode;

  /// Machine-readable code for the last failed [updateUser] (e.g.
  /// `invalid_phone`), so a form can put a field's fault under the field
  /// (SYSTEM.md §14 rule 1) rather than in the form-level slot.
  String? get updateErrorCode => _updateErrorCode;
  bool get isAuthenticated => _user != null;

  /// The session's number: it moves at every change of WHO is signed in
  /// ([_setUser]) — a sign-out, a sign-in, the same person in again. Read
  /// before an `await`, compared after: is what the stores hold still what was
  /// asked for?
  int get account => _account;
  int _account = 0;

  /// The person's number: it moves when somebody ELSE signs in than the last
  /// person who was. Not at a sign-out: she is still the one looking. **And
  /// not when she signs in again**: the server can end her session under the
  /// page she is on, and she comes back to that page — where what she asked
  /// for before is still hers (docs/design/consumer-account-scope.md §12.0).
  int get person => _person;
  int _person = 0;
  String? _lastIn;

  /// Whether someone else came in since [asked] — [person], read before an
  /// `await` on the server. **What a screen does with an answer is for the
  /// person who asked**: signed in, wherever she is; or signed out with nobody
  /// after her — then she must not believe done what was refused.
  bool someoneElseSince(int asked) => _person != asked;

  /// Moves once per sign-in the person made here (Google, Apple, a code) —
  /// never for the session restored at launch. What listens to it reloads the
  /// account's data on screens that stayed open under the sign-in, which `go`
  /// used to hide by rebuilding everything (consumer-signin-push.md §2.3).
  int get signInSerial => _signInSerial;
  int _signInSerial = 0;

  AuthProvider() {
    _sessionEnds = _authService.sessionEnded.listen((_) => _onSessionEnded());
    _loadCurrentUser();
  }

  late final StreamSubscription<void> _sessionEnds;

  @override
  void dispose() {
    _sessionEnds.cancel();
    super.dispose();
  }

  /// **Every change of WHO is signed in goes through here** (B9.13 —
  /// docs/design/consumer-account-scope.md §2.2). When the account's id
  /// changes — A → nobody, nobody → B — every account-scoped store is reset
  /// in this same synchronous block, before the caller's `notifyListeners`:
  /// no frame sees the new account with the old one's bookings. The same
  /// account (a profile edit) resets nothing.
  void _setUser(User? next) {
    final changed = next?.id != _user?.id;
    _user = next;
    if (!changed) return;
    _account++;
    if (next != null && next.id != _lastIn) {
      _lastIn = next.id;
      _person++;
    }
    // What was out under the previous account is no longer anybody's: its
    // end changes none of these ([_account]), so they start afresh here.
    _isLoading = false;
    _isUploadingAvatar = false;
    _avatarProgress = 0;
    _deletingAccount = false;
    _endedWhileLeaving = false;
    _updateErrorCode = null;
    _emailDevCode = null;
    _emailChange = null;
    _emailChangeErrorCode = null;
    _sessionEndedNotice = false;
    AccountScope.resetAll();
  }

  /// A « Déconnexion » or a deletion is under way: it clears the session
  /// itself, so a refusal heard meanwhile is that same way out (§3) — unless
  /// it fails: a deletion whose own request was the one refused leaves no
  /// session behind it, and then [_endedWhileLeaving] ends the account.
  bool get _leaving => _signingOut || _deletingAccount;
  bool _endedWhileLeaving = false;

  bool _sessionEndedNotice = false;

  /// True ONCE after the server ended the session (§2.5): the root's
  /// `SessionEndedNotice` says it, then it is spent.
  bool consumeSessionEndedNotice() {
    final notice = _sessionEndedNotice;
    _sessionEndedNotice = false;
    return notice;
  }

  /// The server refused to renew the session (`AuthServiceInterface
  /// .sessionEnded`): the account ends here, as a sign-out ends it — minus the
  /// device unregistration, which needs the session that is gone.
  void _onSessionEnded() {
    if (_user == null) return;
    if (_leaving) {
      _endedWhileLeaving = true;
      return;
    }
    _setUser(null);
    _error = null;
    _sessionEndedNotice = true;
    notifyListeners();
  }

  /// The end of a « Déconnexion » or a deletion, whatever it answered: one
  /// that left the account signed in while the server ended its session
  /// ends it now, with the notice. The caller notifies.
  void _doneLeaving() {
    if (!_endedWhileLeaving) return;
    _setUser(null);
    _sessionEndedNotice = true;
  }

  Future<void> _loadCurrentUser() async {
    _isLoading = true;
    notifyListeners();

    try {
      _setUser(await _authService.getCurrentUser());
      _error = null;
      if (_user != null) _syncPush();
    } catch (e) {
      _error = kGenericErrorMessage;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Best-effort: register this device's push token if permission is already
  /// granted. Never throws into the auth flow.
  void _syncPush() {
    try {
      unawaited(serviceLocator.pushRegistration.registerIfGranted());
    } catch (_) {
      /* best-effort */
    }
  }

  Future<bool> sendOtp(String phoneNumber) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await _authService.sendOtp(phoneNumber);
      if (response.success) {
        _error = null;
        _otpErrorCode = null;
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de l’envoi du code';
        _otpErrorCode = response.code;
        return false;
      }
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> verifyOtp(String phoneNumber, String otp) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await _authService.verifyOtp(phoneNumber, otp);
      if (response.success && response.data != null) {
        _setUser(response.data);
        _error = null;
        _otpErrorCode = null;
        _signInSerial++;
        _syncPush();
        return true;
      } else {
        _error = response.error ?? 'Code OTP invalide';
        _otpErrorCode = response.code;
        return false;
      }
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ---- Auth overhaul (docs/design/app-auth-social.md) ----------------------

  /// devCode returned by the last email-OTP request (dev backends only) so the
  /// code screen can hint it — mirrors the web flow.
  String? _emailDevCode;
  String? get emailDevCode => _emailDevCode;

  /// Shared login handling: Google/Apple/email all land here. A user-cancelled
  /// sheet (`cancelled`) fails silently (no error banner).
  Future<bool> _login(Future<ApiResponse<User>> Function() run) async {
    _isLoading = true;
    _error = null;
    _otpErrorCode = null;
    notifyListeners();
    try {
      final response = await run();
      if (response.success && response.data != null) {
        _setUser(response.data);
        _error = null;
        _otpErrorCode = null;
        _signInSerial++;
        _syncPush();
        return true;
      }
      _otpErrorCode = response.code;
      _error = _otpErrorCode == 'cancelled'
          ? null
          : (response.error ?? 'Connexion impossible.');
      return false;
    } catch (e) {
      _error = kGenericErrorMessage;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithGoogle() => _login(_authService.signInWithGoogle);

  Future<bool> signInWithApple() => _login(_authService.signInWithApple);

  Future<bool> requestEmailOtp(String email) async {
    _isLoading = true;
    _error = null;
    // A new attempt: the last one's code would place this one's sentence
    // (sign_in_refusal.dart), so it goes with it, as on ProAuthProvider.
    _otpErrorCode = null;
    notifyListeners();
    try {
      final response = await _authService.requestEmailOtp(email);
      if (response.success) {
        _emailDevCode = (response.data?.isNotEmpty ?? false)
            ? response.data
            : null;
        _otpErrorCode = null;
        return true;
      }
      _error = response.error ?? 'Envoi du code impossible.';
      _otpErrorCode = response.code;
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
      _login(() => _authService.verifyEmailOtp(email, code));

  /// « Déconnexion » is under way. It can take a few seconds on a bad network
  /// (the server ends the session first): its button says so, and is not
  /// tapped twice.
  bool get isSigningOut => _signingOut;
  bool _signingOut = false;

  /// One sign-out at a time, for whoever asks: a second one would run on under
  /// the next person, and end their session.
  Future<void> logout() =>
      _logout ??= _signOut().whenComplete(() => _logout = null);
  Future<void>? _logout;

  Future<void> _signOut() async {
    _isLoading = true;
    _signingOut = true;
    notifyListeners();

    try {
      // Unregister this device first — the call needs the live session.
      try {
        await serviceLocator.pushRegistration.unregister();
      } catch (_) {
        /* best-effort */
      }
      await _authService.logout();
      _setUser(null);
      _error = null;
    } catch (e) {
      // Still signed in: the account keeps its data too.
      _error = kGenericErrorMessage;
    } finally {
      _signingOut = false;
      _isLoading = false;
      _doneLeaving();
      notifyListeners();
    }
  }

  /// « Supprimer mon compte » is under way: its row says so and is not tapped
  /// twice — here rather than on « Profil », which may be closed and opened
  /// again meanwhile. « Déconnexion » stays open all along: a slow request
  /// holds nobody in.
  bool get isDeletingAccount => _deletingAccount;
  bool _deletingAccount = false;

  /// Permanently deletes the signed-in account, and signs it out.
  ///
  /// Null: there is nothing to do with the answer. Someone else is signed in
  /// by then, who asked for nothing and is neither signed out nor spoken to —
  /// or it is already being asked. Signed out meanwhile and nobody after her,
  /// she is told what it came to: refused, her account is still there
  /// (docs/design/consumer-account-scope.md §12.1).
  ///
  /// The refusal is the caller's to say, never [error]: the sign-in form
  /// shows that one, and the person may be there.
  Future<AccountDeletion?> deleteAccount() async {
    if (_deletingAccount) return null;
    final account = _account;
    final asked = _person;
    final id = _user?.id;
    _deletingAccount = true;
    notifyListeners();

    ApiResponse<void> answer;
    try {
      answer = await _authService.deleteAccount();
    } catch (e) {
      answer = ApiResponse.error(kGenericErrorMessage);
    }
    // A « Déconnexion » asked meanwhile ends first. Nobody signs in before it
    // does; left running, it would end the next person's session. And the last
    // word is then about the account, not about the sign-out.
    await _logout;

    final stillIn = id != null && _user?.id == id;
    if (account == _account) {
      _deletingAccount = false;
      if (answer.success) {
        _setUser(null);
        _error = null;
      }
      _doneLeaving();
      notifyListeners();
    } else if (answer.success && stillIn) {
      // She signed in again before the server deleted the account: that
      // session went with it too — whatever the phone's storage says.
      await logout();
      if (_user?.id == id) {
        _setUser(null);
        notifyListeners();
      }
    }
    if (someoneElseSince(asked)) return null;
    return (
      refusal: answer.success
          ? null
          : answer.error ?? 'Erreur lors de la suppression',
      signedOut: answer.success && stillIn,
    );
  }

  /// Uploads a new avatar through the image pipeline, then saves it on the
  /// user. Returns true on success.
  Future<bool> uploadAvatar(String source) async {
    final account = _account;
    final id = _user?.id;
    _isUploadingAvatar = true;
    _avatarProgress = 0;
    _error = null;
    notifyListeners();
    try {
      final res = await _uploadService.uploadImage(
        source: source,
        onProgress: (p) {
          if (account != _account) return;
          _avatarProgress = p;
          notifyListeners();
        },
      );
      // Signed out — or another account in — while the file went up: the
      // photo was A's, and saving it now would put it on B's profile (§1). A
      // signed in again: it is still theirs.
      if (_user?.id != id) return false;
      if (!res.success || res.data == null) {
        _error = res.error ?? 'Échec de l’envoi';
        return false;
      }
      return await updateUser(avatarUrl: res.data);
    } catch (e) {
      if (account == _account) _error = kGenericErrorMessage;
      return false;
    } finally {
      if (account == _account) {
        _isUploadingAvatar = false;
        notifyListeners();
      }
    }
  }

  /// The account as the server has it now, for a screen about to show it back
  /// (« Confirmer », decision 319). **Quiet:** a failure leaves what the phone
  /// has and says nothing, and no button elsewhere is busy for it. An answer for
  /// an account that has changed meanwhile is nobody's.
  Future<void> refreshUser() async {
    if (_user == null) return;
    final account = _account;
    try {
      final response = await _authService.refreshCurrentUser();
      final user = response.data;
      if (!response.success || user == null || account != _account) return;
      _setUser(user);
      notifyListeners();
    } catch (_) {
      // What the phone has is what it shows.
    }
  }

  Future<bool> updateUser({
    String? name,
    String? avatarUrl,
    String? phone,
  }) async {
    final account = _account;
    final id = _user?.id;
    _isLoading = true;
    _error = null;
    _updateErrorCode = null;
    notifyListeners();

    try {
      final response = await _authService.updateUser(
        name: name,
        avatarUrl: avatarUrl,
        phone: phone,
      );
      // The account changed while the edit was out: its answer is the
      // previous account's — taking it would sign A back in under B.
      if (_user?.id != id) return false;
      if (response.success && response.data != null) {
        _setUser(response.data);
        _error = null;
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la mise à jour';
        _updateErrorCode = response.code;
        return false;
      }
    } catch (e) {
      if (account == _account) _error = kGenericErrorMessage;
      return false;
    } finally {
      // The next person's button is theirs: not freed by this end.
      if (account == _account) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  // ---- The address change (B16.3 — docs/design/account-email-change.md) ----

  EmailChangeRequest? _emailChange;
  String? _emailChangeErrorCode;

  /// The last [requestEmailChange] the server accepted: whether the current
  /// address got a code too (decision 265), and the dev codes. Gone with the
  /// account (`_setUser`).
  EmailChangeRequest? get emailChange => _emailChange;

  /// The machine code of the last refused [requestEmailChange] or
  /// [confirmEmailChange], so « Changer d’adresse e-mail » puts each refusal
  /// under its field (SYSTEM.md §14) — `null` after a success.
  String? get emailChangeErrorCode => _emailChangeErrorCode;

  /// Step 1: a code to [email] (and to the current address, decision 265).
  /// True when sent. An answer that arrives once another account is signed
  /// in — or none — is the previous account's: it is dropped, and false.
  Future<bool> requestEmailChange(String email) => _emailChangeStep(
    () => _authService.requestEmailChange(email),
    (data) => _emailChange = data,
  );

  /// Step 2: proves the codes and makes [email] the account's address. True
  /// when done; the account is then the server's answer.
  Future<bool> confirmEmailChange(
    String email,
    String code, {
    String? currentCode,
  }) => _emailChangeStep(
    () =>
        _authService.confirmEmailChange(email, code, currentCode: currentCode),
    (user) {
      _setUser(user);
      _emailChange = null;
    },
  );

  Future<bool> _emailChangeStep<T>(
    Future<ApiResponse<T>> Function() run,
    void Function(T data) adopt,
  ) async {
    final id = _user?.id;
    if (id == null) return false;
    final account = _account;
    _isLoading = true;
    _error = null;
    _emailChangeErrorCode = null;
    notifyListeners();
    try {
      final response = await run();
      // The account changed while the request was out: its answer is the
      // previous account's — taking it would put A's address on B, or sign A
      // back in under B (the guard of [updateUser]).
      if (_user?.id != id) return false;
      final data = response.data;
      if (response.success && data != null) {
        adopt(data);
        _error = null;
        return true;
      }
      _error = response.error ?? kGenericErrorMessage;
      _emailChangeErrorCode = response.code;
      return false;
    } catch (e) {
      if (account == _account) _error = kGenericErrorMessage;
      return false;
    } finally {
      if (account == _account) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }
}
