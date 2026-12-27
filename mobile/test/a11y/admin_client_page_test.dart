import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/fonts.dart';
import '_a11y.dart';

/// A client's page at the console's widths and at 200 % text
/// (docs/design/admin-clients-page-erase.md §2.15, §8.5 item 12; SYSTEM.md
/// §13). Each configuration is its own `testWidgets`: the overflow report
/// latches once per render object. The page's Tab order, and the focus after
/// each action, are `test/widget/admin_client_page_test.dart`'s.
void main() {
  setUpAll(loadRealFonts);

  const page = '/admin/users/user_1';
  const longName = 'Marie-Aminata Kouassi Traoré Ouattara';
  const reason =
      'Compte de revue des stores : il ne peut être ni banni ni effacé ici.';

  /// Every block of the page at once: the review account, banned, with a
  /// number nobody proved that three other accounts carry, two open disputes
  /// and four bookings.
  FakeAdminServer full() =>
      FakeAdminServer()
        ..clientDetail['user_1'] = jsonResponse(
          clientDetailJson(
            row: clientRow(
              name: longName,
              email: kLongAddress,
              phoneVerified: false,
              reviewAccount: true,
              status: 'banned',
            ),
            phoneAlsoOn: 3,
            suspension: suspensionJson(),
            openDisputes: [
              openDisputeJson(),
              openDisputeJson(id: 'd2', at: '2027-02-28T18:45:00.000Z'),
            ],
            bookings: bookingsJson(
              upcoming: [
                bookingJson(dispute: bookingDisputeJson()),
                bookingJson(
                  id: 'a2',
                  at: '2027-02-28T18:45:00.000Z',
                  dispute: bookingDisputeJson(id: 'd2'),
                ),
                bookingJson(id: 'a3', at: '2027-03-01T08:00:00.000Z'),
              ],
              past: [bookingJson(id: 'a4', at: '2026-10-05T14:30:00.000Z')],
            ),
          ),
        );

  Future<void> expectTargets(WidgetTester t) async {
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  }

  for (final size in [
    const Size(840, 4000),
    const Size(1280, 4000),
    const Size(1440, 4000),
  ]) {
    for (final scale in [1.0, 2.0]) {
      final at = '${size.width.toInt()} dp × $scale×';

      testWidgets('nothing cut, every target 48 dp and named, at $at', (
        t,
      ) async {
        final handle = t.ensureSemantics();
        await pumpConsole(t, full(), location: page, size: size, scale: scale);
        expect(t.takeException(), isNull, reason: 'overflow at $at');
        expectNoUndeclaredTruncation(t, context: at);
        expectNoVerticalClip(t, context: at);
        expectNoGluedTokenBreaks(t, context: at);
        expectKeptTogether(t, '3 autres', at);
        for (final words in [
          longName,
          'Banni',
          'Compte de revue',
          'Numéro non vérifié',
          'Ce numéro figure aussi sur 3\u00a0autres comptes clients.',
          'Voir ces comptes',
          'Litiges en cours : 2',
          'Rendez-vous',
          'À venir (3)',
          'Passés ou annulés (1)',
          reason,
          'Effacer le compte',
          'Réactiver',
        ]) {
          expectNoMidWordBreak(t, words, at);
        }
        await expectTargets(t);
        handle.dispose();
      });
    }
  }

  testWidgets('heard: one first-level heading and its parts at the second; the '
      'card, its disputes, the bookings, then the bar, whose reason comes '
      'before its buttons; no two bookings’ disputes of one name', (t) async {
    final handle = t.ensureSemantics();
    await pumpConsole(t, full(), location: page, size: kConsoleWide);

    final heard = [
      for (final node in t.semantics.simulatedAccessibilityTraversal())
        (
          words: node.label.isEmpty ? node.tooltip : node.label,
          button: node.getSemanticsData().flagsCollection.isButton,
          level: node.headingLevel,
        ),
    ];
    expect(
      [
        for (final node in heard)
          if (node.level > 0) '${node.level} ${node.words}',
      ],
      [
        '1 Client',
        '2 Litiges en cours : 2',
        '2 Rendez-vous',
        '2 À venir (3)',
        '2 Passés ou annulés (1)',
      ],
    );
    const first = 'rendez-vous du 12 janv. 2027 à 09:00';
    const second = 'rendez-vous du 28 févr. 2027 à 18:45';
    const salon = 'Salon Belle Vue';
    final words = [for (final node in heard) node.words];
    expect(
      [
        for (final node in heard)
          if (node.button) node.words,
      ].skipWhile((name) => name != 'Copier l’e-mail'),
      [
        'Copier l’e-mail',
        'Copier le numéro',
        'Voir ces comptes qui ont le même numéro',
        'Voir le litige du $first',
        'Voir le litige du $second',
        salon,
        'Litige ouvert. Voir le litige du $first',
        salon,
        'Litige ouvert. Voir le litige du $second',
        salon,
        'Ouvrir un litige pour le rendez-vous du 1 mars 2027 à 08:00',
        salon,
        'Ouvrir un litige pour le rendez-vous du 5 oct. 2026 à 14:30',
        'Effacer le compte',
        'Réactiver',
      ],
    );
    // The sentence is heard, once, before the link it explains.
    const also = 'Ce numéro figure aussi sur 3\u00a0autres comptes clients.';
    expect(words.where((w) => w == also), hasLength(1));
    expect(
      words.indexOf(also),
      words.indexOf('Voir ces comptes qui ont le même numéro') - 1,
    );
    expect(words.where((w) => w == reason), hasLength(1));
    expect(words.indexOf(reason), words.indexOf('Effacer le compte') - 1);
    expect(
      t.getSemantics(find.text('Effacer le compte')),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
    handle.dispose();
  });

  testWidgets('a failed read above the page is announced; its « Réessayer » '
      'is 48 dp', (t) async {
    final handle = t.ensureSemantics();
    final server = full();
    final p = await pumpConsole(
      t,
      server,
      location: page,
      size: const Size(840, 4000),
      scale: 2,
    );
    server.unreachable.add(page);
    await p.userDetail.refresh();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(
      t.getSemantics(find.textContaining('La fiche n’a pas été mise à jour.')),
      isSemantics(isLiveRegion: true),
    );
    await expectTargets(t);
    handle.dispose();
  });

  // Where the console runs: a desktop browser, whose OS Flutter Web reports
  // as the platform (compact density, shrink-wrapped targets).
  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    testWidgets('targets on ${platform.name}', (t) async {
      final handle = t.ensureSemantics();
      debugDefaultTargetPlatformOverride = platform;
      try {
        await pumpConsole(t, full(), location: page, size: kConsoleWide);
        expect(t.takeException(), isNull);
        await expectTargets(t);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      handle.dispose();
    });
  }
}
