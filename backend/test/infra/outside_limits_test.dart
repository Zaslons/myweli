import 'dart:io';

import 'package:myweli_backend/src/net/outside_limits.dart';
import 'package:test/test.dart';

/// The numbers of docs/design/network-time-limits.md §3, and the one rule that
/// ties them together: **whoever waits gives up last**. The phone's numbers are
/// read from the app itself, so nobody can make the server wait longer than
/// the person without a test saying so.
void main() {
  final root = Directory.current.path.endsWith('backend') ? '..' : '.';
  final app = File(
    '$root/mobile/lib/core/net/network_limits.dart',
  ).readAsStringSync();

  Duration phone(String name) {
    final m = RegExp(
      'const Duration $name = Duration\\(seconds: (\\d+)\\);',
    ).firstMatch(app);
    expect(m, isNotNull, reason: '$name in the app’s network_limits.dart');
    return Duration(seconds: int.parse(m!.group(1)!));
  }

  test('the table of the spec', () {
    expect(kSignInKeysLimit, const Duration(seconds: 5));
    expect(kEmailLimit, const Duration(seconds: 10));
    expect(kStorageCallLimit, const Duration(seconds: 5));
    expect(kStorageRequestLimit, const Duration(seconds: 10));
    expect(kSendLimit, const Duration(seconds: 10));
    expect(kRebuildWait, const Duration(seconds: 2));
  });

  test('a booking with its deposit screenshot, an invitation with its e-mail: '
      'said before the phone asks again', () {
    final keyed = phone('kKeyedSaveLimit');
    expect(kStorageRequestLimit, lessThan(keyed));
    expect(kEmailLimit, lessThan(keyed));
  });

  test('the longest chain a save waits for ends before the phone gives up', () {
    final save = phone('kSaveLimit');
    // « Valider » in the console: the rebuild, the push, the e-mail.
    expect(kRebuildWait + kSendLimit + kEmailLimit, lessThan(save));
    // Deleting a Pro account: Apple, the rebuild, the documents, the notice.
    expect(
      kSignInKeysLimit + kRebuildWait + kStorageRequestLimit + kEmailLimit,
      lessThan(save),
    );
    // A sign-in: the keys, then Apple's exchange.
    expect(kSignInKeysLimit * 2, lessThan(save));
  });

  // What the limits themselves cannot see: a new outside call without one.
  test('nobody else opens a client', () {
    final opens = RegExp(r'\b(http\.Client|IOClient|HttpClient)\(');
    // A line that only speaks of one is not one.
    String code(String s) =>
        s.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
    expect(opens.hasMatch(code('final c = http.Client();')), isTrue);
    expect(opens.hasMatch(code('  /// like `http.Client()`')), isFalse);

    final found = [
      for (final dir in ['lib', 'routes'])
        for (final f in Directory(
          '$root/backend/$dir',
        ).listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              opens.hasMatch(code(f.readAsStringSync())))
            f.uri.pathSegments.last,
    ];
    expect(found.toSet(), {
      'outside_limits.dart', // the one place
      'site_rebuild_notifier.dart', // waits 2 s, on purpose without cutting
    });
  });
}
