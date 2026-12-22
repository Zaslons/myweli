/// The bodies of the routes the Salons list, « Trouver par e-mail », « Clients »
/// and « Journal » read, as the backend builds them (B20.1 —
/// docs/design/admin-salons-list-owner.md §3.1, §2.8;
/// `AdminProviderService.list`, `AdminProviderAccountService.lookup`).
///
/// No real person's address or number: `example.com`, `.test`, and made-up
/// numbers (§6).
library;

/// The marker for « this row has no `owner` key » — a server older than
/// B20.1's backend. `owner: null` is another answer: no active owner.
const Object kNoOwnerKey = _Marker('no owner key');

/// The marker for « the usual owner »: [ownerJson] with its defaults.
const Object kUsualOwner = _Marker('the usual owner');

class _Marker {
  const _Marker(this.what);
  final String what;
}

/// A row's `owner` (the contract's `AdminSalonOwnerContact`). All four keys
/// are always sent; [email] and [phone] may be null.
Map<String, dynamic> ownerJson({
  String accountId = 'acc_1',
  String? email = 'awa@example.com',
  String? phone = '+2250707070707',
  bool reviewAccount = false,
}) => {
  'accountId': accountId,
  'email': email,
  'phone': phone,
  'reviewAccount': reviewAccount,
};

/// An Apple « Masquer mon adresse e-mail » address — made up, and not one
/// Apple would make (its own are ten random characters).
const kRelayAddress = 'relaistest01@privaterelay.appleid.com';

/// A long address, for the layout tests: three seams in its name part.
const kLongAddress = 'aminata.kouassi.traore.institut@example-salon.test';

/// One row of `GET /admin/providers`: the salon document as stored, plus
/// `owner`. [owner] is a map ([ownerJson]; by default the usual one), `null`
/// for a salon with no active owner, or [kNoOwnerKey] for a row without the
/// key. [name] and
/// [phoneNumber] may be null: a draft that has neither yet.
Map<String, dynamic> salonRow({
  String id = 'provider_1',
  String? name = 'Beauté Divine',
  String status = 'active',
  String? commune = 'Cocody',
  String? phoneNumber = '+2250707070707',
  bool featured = false,
  double rating = 4.5,
  Object? owner = kUsualOwner,
}) => {
  'id': id,
  'name': ?name,
  'commune': ?commune,
  'status': status,
  'featured': featured,
  'rating': rating,
  'phoneNumber': ?phoneNumber,
  if (!identical(owner, kNoOwnerKey))
    'owner': identical(owner, kUsualOwner) ? ownerJson() : owner,
};

/// A page of `GET /admin/providers`. [total] defaults to the rows given.
Map<String, dynamic> providersPage({
  List<Map<String, dynamic>>? items,
  int? total,
  int page = 1,
}) {
  final rows = items ?? [salonRow()];
  return {
    'items': rows,
    'page': page,
    'pageSize': 50,
    'total': total ?? rows.length,
  };
}

/// [count] rows, ids `provider_{from}`…, each with its own owner: a full
/// page, for the pager.
List<Map<String, dynamic>> salonRows(int count, {int from = 1}) => [
  for (var i = from; i < from + count; i++)
    salonRow(
      id: 'provider_$i',
      name: 'Salon $i',
      owner: ownerJson(accountId: 'acc_$i', email: 'owner$i@example.com'),
    ),
];

/// Made-up numbers for [ownerCaseRows], as stored: an owner's, a salon's own
/// that differs, and three more so every number on the page is drawn once.
const kCaseOwnerPhone = '+2250707070707';
const kCaseSalonPhone = '+2250505050505';
const kCaseRelayPhone = '+2250101010101';
const kCaseReviewPhone = '+2250909090909';
const kCaseLonePhone = '+2250303030303';

/// A salon's name long enough to wrap in its column.
const kLongSalonName =
    'Institut de beauté et de bien-être Les Jardins de Cocody';

/// The Salons list with every case of §2.3 that draws a contact, for the
/// layout test and the golden (§8 « Console » items 10 and 12):
///
/// 1. `provider_9`, suspended: a long address ([kLongAddress]), the owner's
///    phone, and the salon's own, which differs (« Salon : … »);
/// 2. `provider_2`, under a long name: an Apple relay address with its mark;
///    the salon's phone is the owner's, so it shows once;
/// 3. `provider_3`, a draft: the store-review account, with no address —
///    « Pas d’e-mail », its phone, its mark, « Copier le numéro »;
/// 4. `provider_4`, a draft with no name, no commune and no active owner:
///    the salon's phone alone.
List<Map<String, dynamic>> ownerCaseRows() => [
  salonRow(
    id: 'provider_9',
    name: 'Salon Suspendu',
    status: 'suspended',
    commune: 'Plateau',
    phoneNumber: kCaseSalonPhone,
    owner: ownerJson(email: kLongAddress, phone: kCaseOwnerPhone),
  ),
  salonRow(
    id: 'provider_2',
    name: kLongSalonName,
    commune: 'Yopougon',
    phoneNumber: kCaseRelayPhone,
    featured: true,
    owner: ownerJson(
      accountId: 'acc_2',
      email: kRelayAddress,
      phone: kCaseRelayPhone,
    ),
  ),
  salonRow(
    id: 'provider_3',
    name: 'Chez Fatou',
    status: 'draft',
    phoneNumber: null,
    owner: ownerJson(
      accountId: 'acc_3',
      email: null,
      phone: kCaseReviewPhone,
      reviewAccount: true,
    ),
  ),
  salonRow(
    id: 'provider_4',
    name: null,
    status: 'draft',
    commune: null,
    phoneNumber: kCaseLonePhone,
    owner: null,
  ),
];

/// What « Trouver par e-mail » finds, for the same two tests: a salon with a
/// long name and its pill, an owned salon whose record is gone, and another
/// access (the owner row of the salon listed is left out, §2.8).
Map<String, dynamic> lookupCasesJson() => lookupJson(
  email: kLongAddress,
  ownedSalons: [
    {'id': 'provider_9', 'name': kLongSalonName, 'status': 'suspended'},
    {'id': 'provider_404', 'name': null, 'status': null},
  ],
  memberships: [
    lookupMembership(providerId: 'provider_9', salonName: kLongSalonName),
    lookupMembership(
      providerId: 'provider_7',
      salonName: 'Coiffure Internationale du Plateau',
      role: 'staff',
      status: 'invited',
    ),
  ],
);

/// `POST /admin/provider-accounts/lookup`, 200: an account that owns one live
/// salon, and is also a manager elsewhere. Its `memberships` hold EVERY row,
/// the owner row of the owned salon included, as the server sends them
/// (§2.8: « Autres accès » subtracts it).
Map<String, dynamic> lookupJson({
  String accountId = 'acc_1',
  String email = 'awa@example.com',
  String createdAt = '2026-11-12T09:00:00.000Z',
  List<Map<String, dynamic>>? ownedSalons,
  List<Map<String, dynamic>>? memberships,
}) => {
  'accountId': accountId,
  'email': email,
  'createdAt': createdAt,
  'ownedSalons':
      ownedSalons ??
      [
        {'id': 'provider_1', 'name': 'Beauté Divine', 'status': 'active'},
      ],
  'memberships':
      memberships ??
      [
        lookupMembership(),
        lookupMembership(
          providerId: 'provider_7',
          salonName: 'Institut Plateau',
          role: 'manager',
        ),
      ],
};

/// One row of the lookup's `memberships`.
Map<String, dynamic> lookupMembership({
  String providerId = 'provider_1',
  String? salonName = 'Beauté Divine',
  String role = 'owner',
  String status = 'active',
}) => {
  'providerId': providerId,
  'salonName': salonName,
  'role': role,
  'status': status,
};

/// One row of `GET /admin/users`.
Map<String, dynamic> userRow({
  String id = 'user_1',
  String name = 'Mariam Bamba',
  String phoneNumber = '+2250500000101',
  String status = 'active',
}) => {'id': id, 'name': name, 'phoneNumber': phoneNumber, 'status': status};

/// A page of `GET /admin/users`.
Map<String, dynamic> usersPage({
  List<Map<String, dynamic>>? items,
  int? total,
  int page = 1,
}) {
  final rows = items ?? [userRow()];
  return {
    'items': rows,
    'page': page,
    'pageSize': 50,
    'total': total ?? rows.length,
  };
}

/// One entry of `GET /admin/audit`.
Map<String, dynamic> auditEntry({
  String id = 'audit_1',
  String action = 'provider.suspend',
  String targetType = 'provider',
  String targetId = 'provider_9',
  String? reason = 'Signalements répétés',
  String createdAt = '2026-11-12T09:00:00.000Z',
  Map<String, dynamic> metadata = const {},
}) => {
  'id': id,
  'actorAdminId': 'admin_1',
  'action': action,
  'targetType': targetType,
  'targetId': targetId,
  'reason': reason,
  'metadata': metadata,
  'createdAt': createdAt,
};

/// A page of `GET /admin/audit`. [total] defaults to the entries given; give
/// more than 50 for a « Suivant ».
Map<String, dynamic> auditPage({
  List<Map<String, dynamic>>? items,
  int? total,
  int page = 1,
}) {
  final rows = items ?? [auditEntry()];
  return {
    'items': rows,
    'page': page,
    'pageSize': 50,
    'total': total ?? rows.length,
  };
}
