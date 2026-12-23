import 'dart:io';

import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_notifications_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

/// Migration 0055 against a real Postgres (decision 421,
/// docs/design/booking-notices-true-sentences.md §5): the notices already
/// stored lose the three texts the server no longer writes.
///
/// **What memory cannot attest:** `LIKE` over accented text, `regexp_replace`,
/// `left()` counted in characters, and a migration run by the real runner.
///
/// **On a database of its own**, created and dropped here: the migration
/// updates table-wide, and `dart test` runs files concurrently on one
/// database (the pattern of `postgres_b2_retention_test.dart`).
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres notices, true sentences (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  const id = '0055_notices_true_sentences';
  late Pool<void> pool;
  late PostgresNotificationsRepository feed;
  final ownDb = 'myweli_notices_${DateTime.now().microsecondsSinceEpoch}';

  setUpAll(() async {
    final admin = createPool(url);
    await admin.execute('CREATE DATABASE $ownDb');
    await admin.close();
    pool = createPool(Uri.parse(url).replace(path: '/$ownDb').toString());
    await withSchemaLock(pool, () => runMigrations(pool));
    feed = PostgresNotificationsRepository(pool);
  });

  tearDownAll(() async {
    await pool.close();
    final admin = createPool(url);
    await admin.execute('DROP DATABASE IF EXISTS $ownDb WITH (FORCE)');
    await admin.close();
  });

  setUp(() => pool.execute('DELETE FROM notifications'));

  /// Forgets that 0055 ran, then lets the runner apply it again — the only
  /// way to watch the statements the list holds, not a copy of them.
  Future<void> migrate() => withSchemaLock(pool, () async {
    await pool.execute(
      Sql.named('DELETE FROM schema_migrations WHERE id = @id'),
      parameters: {'id': id},
    );
    await runMigrations(pool);
  });

  /// Stores a notice the way the server does, and returns its id.
  Future<String> stored(
    String type,
    String title,
    String body, {
    String user = 'u1',
  }) async =>
      (await feed.add(
            userId: user,
            type: type,
            title: title,
            body: body,
            route: '/bookings',
          ))['id']
          as String;

  Future<Map<String, dynamic>> row(String noticeId) async =>
      (await pool.execute(
        Sql.named('SELECT * FROM notifications WHERE id = @id'),
        parameters: {'id': noticeId},
      )).single.toColumnMap();

  test('the migration is in the list the runner applies', () async {
    final applied = await pool.execute(
      Sql.named('SELECT 1 FROM schema_migrations WHERE id = @id'),
      parameters: {'id': id},
    );
    expect(applied, hasLength(1));
  });

  group('a refusal', () {
    test(
      'loses its promise of a refund and keeps its first sentence',
      () async {
        final n = await stored(
          'cancellation',
          'Réservation refusée',
          'Beauté Divine ne peut pas honorer le créneau du 12/01/2027. '
              'Votre acompte sera remboursé.',
        );
        await migrate();
        final after = await row(n);
        expect(
          after['body'],
          'Beauté Divine ne peut pas honorer le créneau du 12/01/2027.',
        );
        expect(after['title'], 'Réservation refusée');
      },
    );

    test('a salon whose name holds a full stop and an apostrophe', () async {
      final n = await stored(
        'cancellation',
        'Réservation refusée',
        'L’Atelier St. Jean ne peut pas honorer le créneau du 03/02/2027. '
            'Votre acompte sera remboursé.',
      );
      await migrate();
      expect(
        (await row(n))['body'],
        'L’Atelier St. Jean ne peut pas honorer le créneau du 03/02/2027.',
      );
    });
  });

  group('a confirmation', () {
    const start = 'Votre réservation chez Beauté Divine le 12/01/2027 à 09:00';
    final written = <String, String>{
      '« 0 FCFA », at a salon that asks for no deposit': '0 FCFA',
      'an amount in francs': '7500 FCFA',
      'an amount in another currency': '5000 EUR',
      'no amount at all': '',
    };
    written.forEach((name, amount) {
      test('loses « Acompte reçu » — $name', () async {
        final n = await stored(
          'bookingConfirmed',
          'Réservation confirmée',
          '$start est confirmée. Acompte reçu : $amount. À bientôt !',
        );
        await migrate();
        expect((await row(n))['body'], '$start est confirmée. À bientôt !');
      });
    });

    test('a salon whose name holds a full stop: only the deposit sentence '
        'goes', () async {
      final n = await stored(
        'bookingConfirmed',
        'Réservation confirmée',
        'Votre réservation chez St. Jean Coiffure le 12/01/2027 à 09:00 est '
            'confirmée. Acompte reçu : 7500 FCFA. À bientôt !',
      );
      await migrate();
      expect(
        (await row(n))['body'],
        'Votre réservation chez St. Jean Coiffure le 12/01/2027 à 09:00 est '
        'confirmée. À bientôt !',
      );
    });
  });

  test('a proof announced as a deposit received becomes a proof sent, in the '
      'past and without a promise', () async {
    final n = await stored(
      'depositReceived',
      'Acompte reçu',
      'Acompte de 7500 FCFA bien reçu pour votre rendez-vous chez Beauté '
          'Divine. Merci !',
    );
    await migrate();
    final after = await row(n);
    expect(after['title'], 'Justificatif envoyé');
    expect(
      after['body'],
      'Votre justificatif d’acompte a été transmis au salon.',
    );
  });

  test('what it must not touch: a salon’s notice, the new texts, and any '
      'other notice that only resembles one of the three', () async {
    final untouched = <String, (String, String, String)>{
      'the salon’s own proof notice': (
        'depositReceived',
        'Justificatif d’acompte reçu',
        'Un justificatif d’acompte a été envoyé pour le rendez-vous du '
            '12/01/2027 à 10:00.',
      ),
      'a client’s cancellation': (
        'cancellation',
        'Rendez-vous annulé',
        'Votre rendez-vous chez Beauté Divine du 12/01/2027 a été annulé.',
      ),
      'a reminder': (
        'reminder',
        'Rappel',
        'Rappel : rendez-vous chez Beauté Divine demain à 09:00.',
      ),
      'the confirmation as it is written now': (
        'bookingConfirmed',
        'Réservation confirmée',
        'Votre réservation chez Beauté Divine le 12/01/2027 à 09:00 est '
            'confirmée. À bientôt !',
      ),
      'the proof notice as it is written now': (
        'depositReceived',
        'Justificatif envoyé',
        'Votre justificatif d’acompte de 7\u202f500 FCFA est transmis à '
            'Beauté Divine. Le salon confirmera après vérification.',
      ),
      // The words, in a notice of another kind: an admin's note to a salon.
      'a note that quotes the promise': (
        'salonValidation',
        'Demande refusée',
        'Retirez de votre page la phrase : Votre acompte sera remboursé.',
      ),
      // The kind, and the last sentence, but not a refusal's first one.
      'a cancellation that is not a refusal': (
        'cancellation',
        'Rendez-vous annulé',
        'Rendez-vous annulé. Votre acompte sera remboursé.',
      ),
      // The kind, but another title: not the notifier's old proof notice.
      'a deposit notice with another title': (
        'depositReceived',
        'Acompte',
        'Acompte de 7500 FCFA bien reçu pour votre rendez-vous chez Beauté '
            'Divine. Merci !',
      ),
      // The words « Acompte reçu : », in a notice of another kind.
      'a general notice that quotes the old confirmation': (
        'general',
        'Information',
        'Votre réservation chez X le 12/01/2027 à 09:00 est confirmée. '
            'Acompte reçu : 0 FCFA. À bientôt !',
      ),
      // One row per condition of each statement: the whole old text under
      // another kind, and the right kind around other words. The kind is the
      // only thing between these statements and a note an admin typed
      // (`SalonDecisionNotifier`, kind `salonValidation`).
      'the whole old refusal, in a note of another kind': (
        'salonValidation',
        'Demande refusée',
        'Beauté Divine ne peut pas honorer le créneau du 12/01/2027. '
            'Votre acompte sera remboursé.',
      ),
      'the whole old proof notice, in a notice of another kind': (
        'general',
        'Acompte reçu',
        'Acompte de 7500 FCFA bien reçu pour votre rendez-vous chez Beauté '
            'Divine. Merci !',
      ),
      'a confirmation that holds « Acompte reçu : » in other words': (
        'bookingConfirmed',
        'Réservation confirmée',
        'Beauté Divine a accepté votre rendez-vous. Acompte reçu : 5000 '
            'FCFA. Merci.',
      ),
      'the old proof title over other words': (
        'depositReceived',
        'Acompte reçu',
        'Votre acompte a bien été noté.',
      ),
    };
    final ids = <String, String>{};
    for (final e in untouched.entries) {
      ids[e.key] = await stored(e.value.$1, e.value.$2, e.value.$3);
    }
    await migrate();
    for (final e in untouched.entries) {
      final after = await row(ids[e.key]!);
      expect(after['title'], e.value.$2, reason: e.key);
      expect(after['body'], e.value.$3, reason: e.key);
    }
  });

  test('it writes the words only: whose notice, read or not, when and where '
      'it leads stay as they were', () async {
    final n = await stored(
      'cancellation',
      'Réservation refusée',
      'Beauté Divine ne peut pas honorer le créneau du 12/01/2027. '
          'Votre acompte sera remboursé.',
      user: 'u7',
    );
    await pool.execute(
      Sql.named(
        'UPDATE notifications SET read = true, '
        "created_at = now() - interval '40 days' WHERE id = @id",
      ),
      parameters: {'id': n},
    );
    final before = await row(n);
    await migrate();
    final after = await row(n);
    expect(after['body'], isNot(before['body']));
    for (final column in ['user_id', 'type', 'read', 'created_at', 'route']) {
      expect(after[column], before[column], reason: column);
    }
  });

  test('a second run changes nothing', () async {
    final ids = [
      await stored(
        'cancellation',
        'Réservation refusée',
        'Beauté Divine ne peut pas honorer le créneau du 12/01/2027. '
            'Votre acompte sera remboursé.',
      ),
      await stored(
        'bookingConfirmed',
        'Réservation confirmée',
        'Votre réservation chez Beauté Divine le 12/01/2027 à 09:00 est '
            'confirmée. Acompte reçu : 0 FCFA. À bientôt !',
      ),
      await stored(
        'depositReceived',
        'Acompte reçu',
        'Acompte de 7500 FCFA bien reçu pour votre rendez-vous chez Beauté '
            'Divine. Merci !',
      ),
    ];
    await migrate();
    final once = [for (final i in ids) await row(i)];
    await migrate();
    final twice = [for (final i in ids) await row(i)];
    expect(twice, once);
  });
}
