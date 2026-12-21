import '../auth/demo_seam.dart';
import '../auth/provider_auth_repository.dart';
import 'membership_repository.dart';

/// A salon's owner as the admin console reads it
/// (docs/design/admin-salons-list-owner.md §3.1, §3.2): the active owner row
/// linked to an account, and that account when it still exists.
///
/// A salon has no e-mail of its own. The address an admin writes to is the
/// owner account's.
class SalonOwnerContact {
  const SalonOwnerContact({required this.member, required this.account});

  /// The active owner row. Its `accountId` is never null:
  /// [MembershipRepository.activeOwnersOf] returns linked rows only.
  final Member member;

  /// The owner's account, or null when the row outlived it.
  final ProviderAccount? account;

  String get accountId => member.accountId!;

  /// The owner's address, or null. Always through [Member.emailOrNull]: the
  /// owner row of a phone-registered account holds a phone number in its
  /// e-mail column.
  String? get email => member.emailOrNull ?? account?.email;

  /// The contact number typed at sign-up, or null. It is the account's, not
  /// the salon's, and nobody verified it (decision 142). A team member's bare
  /// account holds `''`, which is no number.
  String? get phone {
    final p = account?.phoneNumber;
    return p == null || p.isEmpty ? null : p;
  }

  /// Whether the address is the stores' review account. It marks the row on
  /// the admin's lists and refuses nothing, so it is not one of the demo
  /// locks (`test/demo/demo_locks_inventory_test.dart`).
  bool get reviewAccount => isDemoIdentity(email ?? '');

  /// The `owner` object of the admin list. Built key by key, never from
  /// `Member.toJson` (it prints the raw e-mail column) nor from the
  /// account's own JSON.
  Map<String, dynamic> toAdminJson() => {
    'accountId': accountId,
    'email': email,
    'phone': phone,
    'reviewAccount': reviewAccount,
  };
}

/// The one reader of « this salon's owner » behind the admin's Salons list,
/// the validation queue and the request's page. Two round trips whatever the
/// number of salons: the owner rows, then their accounts.
class SalonOwnerContacts {
  SalonOwnerContacts(this._members, this._accounts);

  final MembershipRepository _members;
  final ProviderAuthRepository _accounts;

  /// The owner of each salon in [providerIds]. A salon with no active owner
  /// is absent. No ids, no query; no owner, no account read.
  Future<Map<String, SalonOwnerContact>> of(
    Iterable<String> providerIds,
  ) async {
    final ids = providerIds.toSet();
    if (ids.isEmpty) return const {};
    final owners = await _members.activeOwnersOf(ids);
    if (owners.isEmpty) return const {};
    final accounts = await _accounts.accountsByIds({
      for (final m in owners.values) m.accountId!,
    });
    return {
      for (final e in owners.entries)
        e.key: SalonOwnerContact(
          member: e.value,
          account: accounts[e.value.accountId],
        ),
    };
  }
}
