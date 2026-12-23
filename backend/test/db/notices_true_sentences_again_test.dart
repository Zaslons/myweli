import 'dart:io';

import 'package:test/test.dart';

/// Migration 0055 has to run a second time, and this is what makes it
/// (decision 421, docs/design/booking-notices-true-sentences.md §5, §9).
///
/// A migration runs when the new revision boots, **while the previous one
/// still serves**. A salon that accepts or refuses in those seconds is
/// answered by the old code, which stores « Acompte reçu : 0 FCFA » after
/// 0055 has passed; a rollback does the same for as long as it lasts. Nothing
/// runs 0055 again, so those lines would keep the old words for good.
///
/// Its three statements change nothing on a second run. So the next migration
/// to be added, whatever it is for, is followed by
/// `NNNN_notices_true_sentences_again` with the same list. A sentence in a
/// spec would be forgotten; this fails in the pull request that adds the next
/// migration, which is the one moment somebody can act.
///
/// No database: it reads the list of migrations. What the statements do is
/// in `postgres_notices_true_sentences_test.dart`.
String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  const first = '0055_notices_true_sentences';
  const again = '_notices_true_sentences_again';
  final src = _stripComments(
    File('lib/src/db/migrations.dart').readAsStringSync(),
  );
  final ids = RegExp(
    "id: '([0-9]{4}_[0-9A-Za-z_]+)'",
  ).allMatches(src).map((m) => m.group(1)!).toList();

  test('0055 runs the list that holds the three statements', () {
    // The scan sees the list of migrations at all.
    expect(ids.length, greaterThan(50));
    expect(ids, contains(first));
    expect(
      src,
      contains(
        RegExp("id: '$first',\\s*statements: _noticesTrueSentences,\\s*\\)"),
      ),
    );
  });

  test('that list is three updates of a notice’s words, and nothing else', () {
    final start = src.indexOf('const List<String> _noticesTrueSentences = [');
    expect(start, greaterThan(0));
    final list = src.substring(start, src.indexOf('\n];', start));
    expect('UPDATE notifications '.allMatches(list), hasLength(3));
    // The reversibility test reads the migrations' own blocks, not this
    // list: nothing that changes the schema or removes a row may hide here.
    for (final word in const [
      'ALTER',
      'DROP',
      'CREATE',
      'TRUNCATE',
      'DELETE',
      'INSERT',
    ]) {
      expect(list, isNot(contains(RegExp('\\b$word\\b'))), reason: word);
    }
  });

  test('the next migration to be added is followed by the same three '
      'statements, a second time', () {
    final after = ids.sublist(ids.indexOf(first) + 1);
    final repeated = after.where((id) => id.endsWith(again)).toList();
    expect(
      after.isEmpty || repeated.isNotEmpty,
      isTrue,
      reason:
          'A migration was added after $first: $after. Add one more after '
          'it, (id: \'NNNN$again\', statements: _noticesTrueSentences). '
          'Migration 0055 ran while the previous revision still served, and '
          'only a second run corrects the notices that revision wrote '
          'meanwhile. Then this test can go.',
    );
    for (final id in repeated) {
      expect(
        src,
        contains(
          RegExp("id: '$id',\\s*statements: _noticesTrueSentences,\\s*\\)"),
        ),
        reason: '$id must run the same list, not a copy of it',
      );
    }
  });
}
