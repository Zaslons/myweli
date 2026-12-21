/// A salon's owner on the admin's Salons list (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.3, §3.1, §5.2): the typed reader
/// of a row's `owner`, the contract's `AdminSalonOwnerContact`.
///
/// **A salon has no e-mail of its own.** The address is its owner account's,
/// and the row says one of THREE things about it, which the reader keeps
/// apart because the screen words each differently:
///
/// - the key is **absent** — a server older than B20.1's backend:
///   [AdminSalonOwnerUnknown], « — ». Never « sans propriétaire »: absent
///   means unknown;
/// - the key is **null** — no active owner linked to an account:
///   [AdminSalonOwnerNone], « sans propriétaire »;
/// - the key holds the **owner**: [AdminSalonOwnerContact].
///
/// **A value this build cannot read is unknown, never « no owner »** and
/// never a half-read owner: a row that says « Pas d’e-mail » over an address
/// the console failed to parse states something false about a person.
library;

import 'package:equatable/equatable.dart';

/// The ending of an Apple « Masquer mon adresse e-mail » address (§2.3, the
/// mark « Relais Apple »). Not a key of the contract: nothing is stored about
/// it, the console tests the address (§3.1).
const kAppleRelayDomain = '@privaterelay.appleid.com';

/// Whether [email] is an Apple private-relay address: it ends in
/// [kAppleRelayDomain], whatever its case. Shared by the list's row and the
/// salon page's card, which reads its address from another model
/// (`ValidationOwner`).
bool isAppleRelayAddress(String? email) =>
    email != null && email.toLowerCase().endsWith(kAppleRelayDomain);

/// The fewest digits the shorter of two numbers must hold for one to be read
/// as the other's local form ([samePhoneNumber]). With fewer, « 07 » would be
/// « the same » as every number that ends in 07.
const kSamePhoneMinDigits = 8;

/// Whether [a] and [b] are one phone number written two ways (§2.3): digits
/// only, one ends with the other, and the shorter has at least
/// [kSamePhoneMinDigits] digits. So `+225 07 07 07 07 07` and
/// `07 07 07 07 07` are one number, and the salon's phone shows once.
///
/// Two numbers with the very same digits are the same whatever their length:
/// the line shows « only when it differs ». A number with no digit at all is
/// the same as nothing.
bool samePhoneNumber(String? a, String? b) {
  final x = _digits(a);
  final y = _digits(b);
  if (x.isEmpty || y.isEmpty) return false;
  if (x == y) return true;
  final (shorter, longer) = x.length <= y.length ? (x, y) : (y, x);
  return shorter.length >= kSamePhoneMinDigits && longer.endsWith(shorter);
}

String _digits(String? raw) => raw?.replaceAll(RegExp('[^0-9]'), '') ?? '';

/// What a Salons-list row says about the salon's owner. Sealed: a screen
/// switches over the three cases and the compiler holds it to all of them.
sealed class AdminSalonOwner extends Equatable {
  const AdminSalonOwner();

  /// The row has no `owner` key, or a value this build cannot read.
  static const AdminSalonOwner unknown = AdminSalonOwnerUnknown();

  /// The row's `owner` is null.
  static const AdminSalonOwner none = AdminSalonOwnerNone();

  /// Reads one row of `GET /admin/providers` — the salon document, plus
  /// `owner` on a server that has B20.1.
  factory AdminSalonOwner.ofRow(Map<String, dynamic> row) =>
      row.containsKey('owner') ? AdminSalonOwner.read(row['owner']) : unknown;

  /// Reads the VALUE of a row's `owner` key (the key being there).
  ///
  /// Read to the letter of the contract: `accountId` a non-empty string,
  /// `email` and `phone` each present as a string or null, `reviewAccount` a
  /// boolean (false when the key is missing). Anything else is [unknown].
  factory AdminSalonOwner.read(Object? raw) {
    if (raw == null) return none;
    if (raw is! Map) return unknown;
    final accountId = raw['accountId'];
    if (accountId is! String || accountId.isEmpty) return unknown;
    if (!raw.containsKey('email') || !raw.containsKey('phone')) return unknown;
    final email = raw['email'];
    final phone = raw['phone'];
    final review = raw['reviewAccount'] ?? false;
    if (email is! String? || phone is! String? || review is! bool) {
      return unknown;
    }
    return AdminSalonOwnerContact(
      accountId: accountId,
      email: _orNull(email),
      phone: _orNull(phone),
      reviewAccount: review,
    );
  }

  /// False for a row of a server older than B20.1's backend (« — »).
  bool get isKnown => this is! AdminSalonOwnerUnknown;

  /// The owner, when the row holds one.
  AdminSalonOwnerContact? get contact => switch (this) {
    final AdminSalonOwnerContact c => c,
    AdminSalonOwnerUnknown() || AdminSalonOwnerNone() => null,
  };
}

/// The server could not hand out a blank contact (it turns `''` into null,
/// §3.1); read the same way here, so a blank never draws an empty line.
String? _orNull(String? value) =>
    (value == null || value.trim().isEmpty) ? null : value;

/// Absent: a server older than B20.1's backend. « — »; heard as
/// « Propriétaire : non disponible. ».
final class AdminSalonOwnerUnknown extends AdminSalonOwner {
  const AdminSalonOwnerUnknown();

  @override
  List<Object?> get props => const [];
}

/// Null: the salon has no active owner linked to an account.
/// « sans propriétaire ».
final class AdminSalonOwnerNone extends AdminSalonOwner {
  const AdminSalonOwnerNone();

  @override
  List<Object?> get props => const [];
}

/// The salon's active owner: the account, and the contact the team writes to
/// **about the account or the salon** — nothing else (§6).
final class AdminSalonOwnerContact extends AdminSalonOwner {
  const AdminSalonOwnerContact({
    required this.accountId,
    required this.reviewAccount,
    this.email,
    this.phone,
  });

  final String accountId;

  /// The owner row's address, else the account's. Null for an owner who
  /// signed up with a phone and gave no address: « Pas d’e-mail ».
  final String? email;

  /// The contact number typed at sign-up: the account's, not the salon's,
  /// and never verified (decision 142). Null when the account holds none.
  final String? phone;

  /// The address is the stores' review account (« Compte de revue »).
  /// Computed by the server: the console holds no copy of that address.
  final bool reviewAccount;

  /// « Relais Apple ».
  bool get isAppleRelay => isAppleRelayAddress(email);

  @override
  List<Object?> get props => [accountId, email, phone, reviewAccount];
}
