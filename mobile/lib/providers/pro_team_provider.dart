import 'package:flutter/foundation.dart';

import '../core/access/pro_salon_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/submission_key.dart';
import '../models/api_response.dart';
import '../models/team_invitation.dart';
import '../models/team_member.dart';
import '../services/interfaces/pro_team_service_interface.dart';

/// Drives the Équipe screen (owner roster + invite/role/revoke/resend) and
/// the signed-in identity's pending invitations (module `access` R3).
/// Mutations update the row in place from the returned member.
class ProTeamProvider extends ChangeNotifier implements SalonScoped {
  ProTeamServiceInterface get _service => serviceLocator.proTeamService;

  /// One Idempotency-Key per invitation submission
  /// (docs/design/write-idempotency.md §4).
  final SubmissionKey _inviteKey = SubmissionKey();

  // ---- Owner roster ---------------------------------------------------------

  List<TeamMember> _members = const [];
  bool _isLoading = false;
  String? _error;

  /// Owner pinned first (defensive client-side sort).
  List<TeamMember> get members => _members;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Invite (the sheet's own error surface).
  bool _isInviting = false;
  String? _inviteError;
  String? _inviteErrorCode;

  bool get isInviting => _isInviting;
  String? get inviteError => _inviteError;
  String? get inviteErrorCode => _inviteErrorCode;

  // Row actions (role change / revoke / resend).
  String? _actionError;
  String? _actionErrorCode;

  String? get actionError => _actionError;
  String? get actionErrorCode => _actionErrorCode;

  Future<void> load() async {
    final scope = _scope;
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final res = await _service.getMembers();
      if (scope != _scope) return;
      if (res.success && res.data != null) {
        _members = _sorted(res.data!);
      } else {
        _error = res.error ?? 'Erreur lors du chargement';
      }
    } catch (e) {
      if (scope != _scope) return;
      _error = kGenericErrorMessage;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<TeamMember?> invite({
    required String email,
    required TeamRole role,
    String? artistId,
  }) async {
    final scope = _scope;
    _isInviting = true;
    _inviteError = null;
    _inviteErrorCode = null;
    notifyListeners();
    try {
      final res = await _service.inviteMember(
        email: email,
        role: role,
        artistId: artistId,
        idempotencyKey: _inviteKey.forForm({
          'email': email,
          'role': role.name,
          'artistId': artistId,
        }),
      );
      if (scope != _scope) return null;
      if (res.success && res.data != null) {
        _inviteKey.settle();
        // Replace by id: inviting a revoked or expired address again returns
        // the SAME row (docs/design/backend-team-reinvite.md), which an
        // append would show twice until the next reload.
        final row = res.data!;
        _members = _sorted([
          for (final m in _members)
            if (m.id != row.id) m,
          row,
        ]);
        return row;
      }
      _inviteError = res.error ?? 'Invitation impossible.';
      _inviteErrorCode = res.code;
      return null;
    } catch (e) {
      if (scope != _scope) return null;
      _inviteError = kGenericErrorMessage;
      return null;
    } finally {
      if (scope == _scope) {
        _isInviting = false;
        notifyListeners();
      }
    }
  }

  /// Clears the invite error surface (reopening the sheet).
  void resetInviteState() {
    _inviteError = null;
    _inviteErrorCode = null;
    notifyListeners();
  }

  Future<bool> changeRole(
    String memberId, {
    required TeamRole role,
    String? artistId,
  }) => _memberAction(
    () => _service.changeRole(memberId, role: role, artistId: artistId),
  );

  Future<bool> revoke(String memberId) =>
      _memberAction(() => _service.revokeMember(memberId));

  Future<bool> resend(String memberId) =>
      _memberAction(() => _service.resendInvitation(memberId));

  Future<bool> _memberAction(
    Future<ApiResponse<TeamMember>> Function() run,
  ) async {
    final scope = _scope;
    _actionError = null;
    _actionErrorCode = null;
    notifyListeners();
    try {
      final res = await run();
      if (scope != _scope) return res.success;
      if (res.success && res.data != null) {
        final updated = res.data!;
        _members = _sorted([
          for (final m in _members) m.id == updated.id ? updated : m,
        ]);
        notifyListeners();
        return true;
      }
      _actionError = res.error ?? 'Action impossible.';
      _actionErrorCode = res.code;
      notifyListeners();
      return false;
    } catch (e) {
      if (scope != _scope) return false;
      _actionError = kGenericErrorMessage;
      notifyListeners();
      return false;
    }
  }

  // ---- The invitee side (authed) --------------------------------------------

  List<TeamInvitation> _myInvitations = const [];
  bool _invitationsLoading = false;
  bool _invitationsAsked = false;

  List<TeamInvitation> get myInvitations => _myInvitations;
  int get invitationCount => _myInvitations.length;
  bool get invitationsLoading => _invitationsLoading;

  /// Whether the list was asked for since the last salon reset. A switch
  /// empties it ([resetForSalonSwitch]) without anything reading it again —
  /// the « Accueil » / « Journée » card reads it whenever this is false, so
  /// it follows the reset itself, not a salon id that changes before it
  /// (pro-app-batch7.md §2.6, B7.6).
  bool get invitationsAsked => _invitationsAsked;

  /// The list's failed read — silent for the cards and the badge, which
  /// simply do not show; said on « Mes invitations », which said « Aucune
  /// invitation en attente » for a list it never read (B9.8).
  String? get invitationsError => _invitationsError;
  String? _invitationsError;

  Future<void> loadMyInvitations() async {
    final scope = _scope;
    _invitationsAsked = true;
    _invitationsLoading = true;
    _invitationsError = null;
    notifyListeners();
    try {
      final res = await _service.getMyInvitations();
      if (scope != _scope) return;
      if (res.success && res.data != null) {
        _myInvitations = res.data!;
      } else {
        _invitationsError = res.error ?? kGenericErrorMessage;
      }
    } catch (_) {
      if (scope != _scope) return;
      // Silent for the badge — it simply doesn't show.
      _invitationsError = kGenericErrorMessage;
    } finally {
      if (scope == _scope) {
        _invitationsLoading = false;
        notifyListeners();
      }
    }
  }

  /// The rejoin gate's cards (docs/design/pro-rejoin-gate.md §4 S1): the list
  /// `ProAuthProvider` fetched to decide on the gate, so the screen opens on
  /// it — no entry spinner, and no empty first frame to misread as « no
  /// invitation left ». Called from the gate's `initState`, which is why it
  /// does not notify: a notify inside a build is an error, and the build that
  /// follows reads the list anyway.
  void seedMyInvitations(List<TeamInvitation> cards) {
    _myInvitations = List.unmodifiable(cards);
    _invitationsAsked = true;
    _invitationsLoading = false;
    _actionError = null;
    _actionErrorCode = null;
  }

  /// Accept under the current session; the card disappears on success.
  Future<TeamMember?> acceptMyInvitation(String invitationId) async {
    final scope = _scope;
    _actionError = null;
    _actionErrorCode = null;
    try {
      final res = await _service.acceptInvitation(invitationId);
      // She did join, whichever salon she is in by now: « impossible à
      // accepter » was false. What the answer is worth to the session is the
      // session's to say (`ProAuthProvider.acceptInvitation`).
      if (scope != _scope) return res.data;
      if (res.success && res.data != null) {
        _myInvitations = _myInvitations
            .where((i) => i.id != invitationId)
            .toList(growable: false);
        notifyListeners();
        return res.data;
      }
      _actionError = res.error ?? 'Invitation impossible à accepter.';
      _actionErrorCode = res.code;
      if (res.code == 'invitation_expired' || res.code == 'not_found') {
        _myInvitations = _myInvitations
            .where((i) => i.id != invitationId)
            .toList(growable: false);
      }
      notifyListeners();
      return null;
    } catch (e) {
      if (scope != _scope) return null;
      _actionError = kGenericErrorMessage;
      notifyListeners();
      return null;
    }
  }

  Future<bool> declineMyInvitation(String invitationId) async {
    final scope = _scope;
    _actionError = null;
    _actionErrorCode = null;
    try {
      final res = await _service.declineInvitation(invitationId);
      if (scope != _scope) return res.success;
      if (res.success) {
        _myInvitations = _myInvitations
            .where((i) => i.id != invitationId)
            .toList(growable: false);
        notifyListeners();
        return true;
      }
      _actionError = res.error ?? 'Refus impossible.';
      _actionErrorCode = res.code;
      notifyListeners();
      return false;
    } catch (e) {
      if (scope != _scope) return false;
      _actionError = kGenericErrorMessage;
      notifyListeners();
      return false;
    }
  }

  static List<TeamMember> _sorted(List<TeamMember> rows) {
    final list = List<TeamMember>.from(rows);
    list.sort((a, b) {
      if (a.isOwner != b.isOwner) return a.isOwner ? -1 : 1;
      return a.invitedAt.compareTo(b.invitedAt);
    });
    return list;
  }

  /// R6 multi-salons: drop the previous salon's data on a switch.
  /// Which salon this state belongs to — moved by [resetForSalonSwitch]
  /// only. A read or a write takes it before it awaits and writes nothing
  /// when it moved meanwhile: its answer is the previous salon's, or the
  /// previous account's (docs/design/pro-account-scope.md §2.2).
  int _scope = 0;

  @override
  void resetForSalonSwitch() {
    _scope++;
    _members = const [];
    _isLoading = false;
    _error = null;
    _isInviting = false;
    _inviteError = null;
    _inviteErrorCode = null;
    _actionError = null;
    _actionErrorCode = null;
    _myInvitations = const [];
    _invitationsLoading = false;
    _invitationsAsked = false;
    _invitationsError = null;
    notifyListeners();
  }
}
