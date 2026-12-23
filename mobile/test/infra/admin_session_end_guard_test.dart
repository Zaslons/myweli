import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/dart_source.dart';

/// Every store of the admin console either hears the session's end, or is on
/// the list of those that do not yet.
///
/// ## Why
///
/// The console's stores are app-wide and outlive their screens. What a store
/// read in one session — owners' addresses and phones, among other things —
/// stays in memory behind the sign-in until something empties it
/// (docs/design/admin-salons-list-owner.md §6, §12). Round 1 emptied the
/// Salons list and a salon's page; decision 356 added « Salons à valider »
/// and a request's page; the Clients list and a client's page followed
/// (docs/design/admin-clients-page-erase.md §6.9). The others are a named
/// limit, and a sentence in a
/// spec is not a mechanism: this is.
///
/// ## What it holds
///
/// - **A new store decides.** A store wired in `lib/main_admin.dart` that is
///   on neither list below fails here, the day it is added — whatever its
///   name and however it is made (a block body, `.value`, a named
///   constructor): every `ChangeNotifierProvider` there must be one of the
///   stores this test finds, or the session itself.
/// - **The wiring is real.** The widget tests build their stores in
///   `test/support/admin_console.dart`, not in `main_admin.dart`: a store
///   that lost its `auth:` there would empty in every test and never in the
///   console. Each store of `emptied` must be given `auth:` in
///   `main_admin.dart` and must listen to it in its own file.
/// - **A store that starts to be emptied changes list.** A store of `notYet`
///   that is given `auth:` fails here until it is moved to `emptied`.
///
/// ## What it cannot see
///
/// - That a store's `clear()` empties every field: that is each store's own
///   test (`test/unit/admin_session_end_test.dart`,
///   `test/widget/admin_session_end_test.dart`).
/// - A new store put straight on `notYet`: nothing here refuses it. It is a
///   line of this file in a diff, for whoever reviews it.
/// - A store given to the tree by something other than a
///   `ChangeNotifierProvider` in `main_admin.dart` (a plain `Provider`, a
///   store a screen makes for itself).
///
/// Comments are stripped first, so a store named in a comment is not found.
void main() {
  final root = Directory.current.path.endsWith('mobile') ? '' : 'mobile/';
  final wiring = stripDartComments(
    File('${root}lib/main_admin.dart').readAsStringSync(),
  );

  /// Emptied when the session ends, and the file each lives in.
  const emptied = {
    'AdminSalonValidationCountProvider':
        'admin_salon_validation_count_provider.dart',
    'AdminSalonValidationsProvider': 'admin_salon_validations_provider.dart',
    'AdminSalonValidationDetailProvider':
        'admin_salon_validation_detail_provider.dart',
    'AdminProvidersProvider': 'admin_providers_provider.dart',
    'AdminProviderDetailProvider': 'admin_provider_detail_provider.dart',
    'AdminUsersProvider': 'admin_users_provider.dart',
    'AdminUserDetailProvider': 'admin_user_detail_provider.dart',
  };

  /// NOT emptied yet: what each holds stays in memory after sign-out, until
  /// the tab is closed or the store reads again (the spec's §12).
  const notYet = {
    'AdminDashboardProvider',
    'AdminClientVersionProvider',
    'AdminKycProvider',
    'AdminModerationProvider',
    'AdminDisputesProvider',
    'AdminDisputeDetailProvider',
    'AdminAuditProvider',
  };

  /// Each store `main_admin.dart` makes, with the text of its arguments.
  /// The auth provider is the session itself, not one of its stores.
  Map<String, String> stores() {
    final made = RegExp(r'=>\s*(Admin\w+Provider)\(');
    final found = <String, String>{};
    for (final m in made.allMatches(wiring)) {
      final name = m.group(1)!;
      if (name == 'AdminAuthProvider') continue;
      var depth = 1;
      var i = m.end;
      while (depth > 0) {
        final c = wiring[i++];
        if (c == '(') depth++;
        if (c == ')') depth--;
      }
      expect(found.containsKey(name), isFalse, reason: '$name is made twice');
      found[name] = wiring.substring(m.end, i - 1);
    }
    return found;
  }

  test('every store the console makes is on one list, and one only', () {
    final found = stores().keys.toSet();
    expect(
      emptied.keys.toSet().intersection(notYet),
      isEmpty,
      reason: 'a store is emptied or it is not',
    );
    expect(
      found.difference({...emptied.keys, ...notYet}),
      isEmpty,
      reason:
          'a new store: give it `auth:` and a `clear()` and add it to '
          '`emptied`, or add it to `notYet` — and to the spec’s §12',
    );
    expect(
      {...emptied.keys, ...notYet}.difference(found),
      isEmpty,
      reason: 'a store on a list is no longer made in main_admin.dart',
    );
  });

  // The list above is found by its usual shape (`=> AdminXProvider(`). A
  // store made any other way would be on no list and seen by no test: each
  // `ChangeNotifierProvider` must be one of those found, or the session.
  test('every ChangeNotifierProvider of main_admin.dart is one of the '
      'stores found, or the session itself', () {
    final providers = RegExp(r'\bChangeNotifierProvider\b').allMatches(wiring);
    expect(
      RegExp(r'=>\s*AdminAuthProvider\(').allMatches(wiring),
      hasLength(1),
      reason: 'the scenario: the session is made once, in the usual shape',
    );
    expect(
      providers,
      hasLength(stores().length + 1),
      reason:
          'a store is made in a shape this test does not read (a block '
          'body, `.value`, a named constructor, another name): write it '
          'as `create: (ctx) => AdminXProvider(…)`',
    );
  });

  test('each store that is emptied is given the session in main_admin.dart, '
      'and listens to it', () {
    final found = stores();
    for (final MapEntry(key: name, value: file) in emptied.entries) {
      expect(
        found[name],
        contains(RegExp(r'\bauth:\s*\w+\.read<AdminAuthProvider>\(\)')),
        reason: '$name is not given `auth:` in main_admin.dart',
      );
      final source = stripDartComments(
        File('${root}lib/providers/admin/$file').readAsStringSync(),
      );
      expect(
        source,
        anyOf(
          contains(RegExp(r'AdminSessionEnd\(auth,\s*clear\)')),
          contains('auth?.addListener('),
        ),
        reason: '$name ($file) does not listen to the session',
      );
    }
  });

  test('a store on the « not yet » list is not given the session: once it '
      'is, it moves to the other list', () {
    final found = stores();
    for (final name in notYet) {
      expect(
        found[name],
        isNot(contains('auth:')),
        reason: '$name is given `auth:` — move it to `emptied`',
      );
    }
  });
}
