import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/dart_source.dart';

/// Two things the console's Clients pages must not do, read in the source
/// (docs/design/admin-clients-page-erase.md §5.2, §6, §8.5 item 12).
///
/// - **No call to an untyped method** of the admin service: `users`,
///   `userDetail`, `banUser`, `unbanUser` give back a map, and lose what the
///   server refused with. The service has none of them; this says so to
///   whoever adds one back for a screen.
/// - **No store with a field for a password.** It lives in the erase dialog's
///   text controller and in one argument of one call: a store outlives its
///   page. The session's own store has none either.
///
/// Comments are stripped first. It cannot see a password kept under another
/// name, or inside a value of another type.
void main() {
  final root = Directory.current.path.endsWith('mobile') ? '' : 'mobile/';

  Map<String, String> sources(String folder) => {
    for (final file in Directory(
      '$root$folder',
    ).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart'))
        file.path: stripDartComments(file.readAsStringSync()),
  };

  final stores = sources('lib/providers/admin');
  final screens = sources('lib/screens/admin');

  test('both folders are found, with their files', () {
    expect(stores.length, greaterThan(10));
    expect(screens.length, greaterThan(20));
  });

  test('no screen and no store calls an untyped method for the clients', () {
    final untyped = RegExp(
      r'[?!]?\.\s*(?:users|userDetail|banUser|unbanUser)\s*\(',
    );
    expect(
      [
        for (final MapEntry(key: path, value: code) in {
          ...stores,
          ...screens,
        }.entries)
          for (final call in untyped.allMatches(code)) '$path: ${call[0]}',
      ],
      isEmpty,
      reason: 'use `clients`, `clientDetail`, `banClient`, `unbanClient`',
    );
  });

  /// What a class declares itself: the text one brace deep and outside
  /// parentheses, which leaves out bodies and parameters. An enum's values
  /// are not fields.
  String members(String code) {
    final out = StringBuffer();
    var braces = 0;
    var parens = 0;
    final text = code.replaceAll(RegExp(r'\benum\s+\w+\s*\{[^}]*\}'), '');
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '}') braces--;
      if (c == ')') parens--;
      if (braces == 1 && parens == 0) out.write(c);
      if (c == '{') braces++;
      if (c == '(') parens++;
    }
    expect((braces, parens), (0, 0), reason: 'a file this does not read');
    return out.toString();
  }

  test('no store of the console has a member named after a password', () {
    final named = RegExp(r'\w*password\w*', caseSensitive: false);
    var seen = 0;
    for (final MapEntry(key: path, value: code) in stores.entries) {
      final declared = members(code);
      seen += declared.length;
      expect(
        [for (final m in named.allMatches(declared)) m[0]],
        isEmpty,
        reason: '$path: a password is an argument, never kept',
      );
    }
    expect(seen, greaterThan(5000), reason: 'the members were read');
  });
}
