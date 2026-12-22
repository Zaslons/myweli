/// What « Trouver par e-mail » reads (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.8, §3.6): the answer of
/// `POST /admin/provider-accounts/lookup`, the contract's
/// `AdminProviderAccountLookup` (docs/api/openapi.yaml), built by
/// `AdminProviderAccountService.lookup` on the server.
///
/// The Pro account behind ONE exact address. No name, no phone, no KYC: the
/// server sends none, and the dialog shows none.
library;

import 'package:equatable/equatable.dart';

import '../core/utils/salon_id.dart';
import 'team_member.dart';

/// Why a lookup gave no account — what the dialog words (§2.8), read from
/// the answer's **code**. Never from the service's sentence: it answers
/// « Introuvable. », « Données invalides. » and « Une erreur est survenue. »,
/// and none of them is the dialog's (§3.6).
enum AdminLookupFailure {
  /// 404 `not_found`: no Pro account at that address.
  notFound,

  /// 400 `invalid_input`: the server refuses the address. A fault of the
  /// field, shown under it (SYSTEM.md §14).
  invalidInput,

  /// Nothing answered: `kNoConnectionMessage`.
  noConnection,

  /// Anything else — a 5xx, an answer this build cannot read, a 404 that is
  /// not the server's JSON `not_found`: `kGenericErrorMessage`.
  other;

  /// The failure a failed answer's [code] stands for (`ApiResponse.code`).
  static AdminLookupFailure ofCode(String? code) => switch (code) {
    'not_found' => notFound,
    'invalid_input' => invalidInput,
    'network' => noConnection,
    _ => other,
  };
}

/// The account, its salons and its accesses.
class AdminProviderAccountLookup extends Equatable {
  const AdminProviderAccountLookup({
    required this.accountId,
    required this.email,
    required this.createdAt,
    required this.ownedSalons,
    required this.memberships,
  });

  final String accountId;

  /// The address STORED on the account, which can be written in another case
  /// than the one typed (the match ignores case).
  final String email;

  /// « Compte créé le … ».
  final DateTime createdAt;

  /// « Salons dont ce compte est propriétaire »: the account's linked salon,
  /// plus every salon where it holds an active owner row.
  final List<AdminLookupOwnedSalon> ownedSalons;

  /// EVERY membership row of the account, any status — the active owner rows
  /// of [ownedSalons] included. The dialog draws [otherAccesses], not this.
  final List<AdminLookupMembership> memberships;

  /// « Autres accès » (§2.8): [memberships] **minus the active owner rows of
  /// the salons already listed** as owned. Without the subtraction every
  /// owned salon would show twice, the second time with the ACCESS's status
  /// (« Actif ») where the first shows the salon's.
  ///
  /// What stays: an access to a salon the account does not own, an
  /// invitation, a removed access — a removed owner row of a salon it still
  /// owns through its account link included.
  List<AdminLookupMembership> get otherAccesses {
    final owned = {for (final s in ownedSalons) s.id};
    return List.unmodifiable([
      for (final m in memberships)
        if (!(m.isActiveOwner && owned.contains(m.providerId))) m,
    ]);
  }

  /// Strict where the contract is: an answer with no account id, no address
  /// or no readable date throws, and the service answers `bad_response` —
  /// never half an account on screen.
  factory AdminProviderAccountLookup.fromJson(Map<String, dynamic> json) =>
      AdminProviderAccountLookup(
        accountId: json['accountId'] as String,
        email: json['email'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        ownedSalons: List.unmodifiable([
          for (final s in json['ownedSalons'] as List)
            AdminLookupOwnedSalon.fromJson((s as Map).cast<String, dynamic>()),
        ]),
        memberships: List.unmodifiable([
          for (final m in json['memberships'] as List)
            AdminLookupMembership.fromJson((m as Map).cast<String, dynamic>()),
        ]),
      );

  @override
  List<Object?> get props => [
    accountId,
    email,
    createdAt,
    ownedSalons,
    memberships,
  ];
}

/// A salon the account owns.
class AdminLookupOwnedSalon extends Equatable {
  const AdminLookupOwnedSalon({required this.id, this.name, this.status});

  final SalonId id;

  /// Null when the salon's record is gone; possibly empty for a draft with
  /// no name yet (drawn « Salon », `salonNameOr`).
  final String? name;

  /// `draft` · `active` · `suspended`; null only when the record is gone.
  final String? status;

  /// The salon's record is gone (the server gives no status): « Salon
  /// introuvable », and the line cannot be pressed.
  bool get isGone => status == null;

  factory AdminLookupOwnedSalon.fromJson(Map<String, dynamic> json) =>
      AdminLookupOwnedSalon(
        id: SalonId(json['id'] as String),
        name: json['name'] as String?,
        status: json['status'] as String?,
      );

  @override
  List<Object?> get props => [id, name, status];
}

/// One access of the account to a salon: a row of the salon's team.
class AdminLookupMembership extends Equatable {
  const AdminLookupMembership({
    required this.providerId,
    required this.role,
    required this.status,
    this.salonName,
  });

  final SalonId providerId;

  /// Null only when the salon's record is gone.
  final String? salonName;

  /// The role, in the app's words through `teamRoleLabel`. A role this build
  /// does not know reads as the least one, as everywhere (`teamRoleFrom`).
  final TeamRole role;

  /// The ACCESS's state, not the salon's. Null for a state this build does
  /// not know: it is never worded as one of the three it is not.
  final TeamMemberStatus? status;

  /// The row that makes the account an owner of its salon — the rows
  /// [AdminProviderAccountLookup.otherAccesses] leaves out.
  bool get isActiveOwner =>
      role == TeamRole.owner && status == TeamMemberStatus.active;

  /// The access in words (§2.8, §2.10).
  String get accessLabel => adminAccessLabel(status);

  factory AdminLookupMembership.fromJson(Map<String, dynamic> json) =>
      AdminLookupMembership(
        providerId: SalonId(json['providerId'] as String),
        salonName: json['salonName'] as String?,
        role: teamRoleFrom(json['role'] as String?),
        status: _statusFrom(json['status']),
      );

  @override
  List<Object?> get props => [providerId, salonName, role, status];
}

TeamMemberStatus? _statusFrom(Object? raw) {
  for (final s in TeamMemberStatus.values) {
    if (s.name == raw) return s;
  }
  return null;
}

/// An access's state in the console's words (§2.10): « Actif »,
/// « Invitation en attente », « Accès retiré ». A state this build does not
/// know is « — », never the wire value (SYSTEM.md §17).
String adminAccessLabel(TeamMemberStatus? status) => switch (status) {
  TeamMemberStatus.active => 'Actif',
  TeamMemberStatus.invited => 'Invitation en attente',
  TeamMemberStatus.revoked => 'Accès retiré',
  null => '—',
};
