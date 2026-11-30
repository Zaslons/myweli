import 'dart:io';

import 'package:test/test.dart';

/// B2's review (docs/design/consumer-privacy-truth.md §14): `PATCH /me` now
/// ERASES the photo a save replaces, so the Postgres write must never put a
/// replaced url back.
///
/// `updateUser` reads the row, then writes it. It used to write
/// `avatar_url = <the value it read>` on every save, so a name save that
/// raced a photo change wrote the REPLACED url back — harmless while nothing
/// was erased, a profile pointing at a deleted object since. The race needs
/// two transactions interleaved between a read and a write inside one call,
/// which no test here can schedule; so the statement itself is pinned: the
/// photo is written only when given, from the row otherwise.
void main() {
  final root = Directory.current.path.endsWith('backend')
      ? Directory.current.path
      : '${Directory.current.path}/backend';
  final code = File('$root/lib/src/db/postgres_auth_repository.dart')
      .readAsStringSync()
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  test('the photo is written from the row when the save names none', () {
    expect(code, contains("'avatar_url = COALESCE(@a:text, avatar_url), '"));
    expect(code, contains("'a': avatarUrl,"));
    expect(code, isNot(contains('avatarUrl ?? existing.avatarUrl')));
  });
}
