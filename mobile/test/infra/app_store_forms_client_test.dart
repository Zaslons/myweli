import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/config/app_config.dart';
import 'package:myweli/core/constants/salon_categories.dart';
import 'package:myweli/core/net/app_http_transport.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/services/api/api_provider_service.dart';
import 'package:myweli/services/interfaces/provider_service_interface.dart';

import '../support/client_labels.dart';
import '../support/dart_source.dart';
import '../support/pro_closure.dart';

/// docs/design/app-store-forms-client.md — what the owner types into App Store
/// Connect for the client app (B3, docs/design/consumer-store-packet.md §9.1).
///
/// Five things are held here, each because a copy of it can drift:
///
/// 1. **The listing (§2)** fits Apple's limits, its stated counts are real, and
///    the two claims a test can read are the app's: the trades and the city.
/// 2. **The review notes (§6)** weigh what they say, quote only labels that the
///    file they name shows, and wait for a salon's name. The review account is
///    the server's, and its code is in no document. They say that the store
///    page's frames show invented salons for as long as the frames do.
/// 3. **The privacy label (§5)** rests on code: the search carries neither a
///    position nor the account, and the app declares no tracking. A change to
///    either turns this red, and the label's « Non lié » and « non déclaré »
///    lines are read again with it.
/// 4. **The check of the IPA (§9)**: what it looks for is in the app, what it
///    must not find is not. The binary itself is read by that script, by hand.
/// 5. **The record's version (§1)** is the client app's own line of
///    `mobile/store_versions.yaml`, the number its store builds carry
///    (docs/design/store-version-per-app.md, decision 462). App Store Connect
///    offers a version only the builds of the same number.
///
/// **What it cannot see, said plainly.** Whether any other sentence of the
/// listing is true: §2 of the packet lists what makes each one so, to read again
/// when one of those screens changes. Platform gating (« Continuer avec Apple »
/// is iOS only, and these notes are iOS's). What the server answers. Whether the
/// salon named in the notes agreed. A literal in a file is not proof it is drawn.
void main() {
  final doc = File(
    '../docs/design/app-store-forms-client.md',
  ).readAsStringSync();

  /// « ## n · … », up to the next « ## ».
  String section(int n) {
    final start = doc.indexOf('\n## $n · ');
    expect(start, isNonNegative, reason: 'no section $n');
    final next = doc.indexOf('\n## ', start + 4);
    return doc.substring(start, next == -1 ? doc.length : next);
  }

  /// The one fenced `text` block after [anchor], without its final newline.
  String block(String anchor) {
    expect(anchor.allMatches(doc), hasLength(1), reason: anchor);
    const fence = '```text\n';
    final open = doc.indexOf(fence, doc.indexOf(anchor)) + fence.length;
    return doc.substring(open, doc.indexOf('\n```', open));
  }

  int number(String s) => int.parse(s.replaceAll(RegExp(r'\D'), ''));
  int bytes(String s) => utf8.encode(s).length;

  /// Lower case, accents folded, cut into words.
  Set<String> words(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll('ç', 'c')
      .split(RegExp('[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toSet();

  const descriptionAnchor = '**Description** (coller telle quelle';
  const notesAnchor = '**Notes** (à coller une fois `<SALON>` remplacé)';

  /// A row of §2's table: its text and the two counts beside it.
  ({String text, int characters, int bytes}) field(String name) {
    final row = RegExp(
      '^\\| \\*\\*${RegExp.escape(name)}\\*\\* \\| [^|]+ \\| `([^`]+)` '
      r'\| ([\d ]+) \| ([\d ]+) \|$',
      multiLine: true,
    ).allMatches(section(2)).toList();
    expect(row, hasLength(1), reason: 'the row « $name » of §2');
    return (
      text: row.single.group(1)!,
      characters: number(row.single.group(2)!),
      bytes: number(row.single.group(3)!),
    );
  }

  group('§1 — the record', () {
    // docs/design/store-version-per-app.md §8, guard V9. The owner renames the
    // record's version by hand, from this row; the build takes its number from
    // the versions file. Raise one without the other and the record is named
    // for builds that will never be offered to it.
    test('the version to type is the one the client app\'s builds carry', () {
      final rows = RegExp(
        r'^\| \*\*Version\*\* \| (.+) \|$',
        multiLine: true,
      ).allMatches(section(1)).toList();
      expect(rows, hasLength(1), reason: 'the row « Version » of §1');
      // The row names other numbers too (the pubspec's, the builds set
      // aside): only the one the owner is told to type is read.
      final asked = RegExp(
        r'La renommer en « (\d+\.\d+\.\d+) »',
      ).allMatches(rows.single.group(1)!).toList();
      expect(asked, hasLength(1), reason: 'one number to type, said once');

      final lines = RegExp(
        r'^consumer: (\d+\.\d+\.\d+)$',
        multiLine: true,
      ).allMatches(File('store_versions.yaml').readAsStringSync()).toList();
      expect(lines, hasLength(1), reason: 'mobile/store_versions.yaml');
      expect(
        asked.single.group(1),
        lines.single.group(1),
        reason:
            'the listing\'s document and mobile/store_versions.yaml name two '
            'versions for the client app: raise both in the same change',
      );
    });
  });

  group('§2 — the listing', () {
    test('each field fits, and its counts are the real ones', () {
      for (final (name, limit) in [
        ('Nom', 30),
        ('Sous-titre', 30),
        ('Texte promotionnel', 170),
      ]) {
        final f = field(name);
        expect(f.text.runes.length, lessThanOrEqualTo(limit), reason: name);
        expect(f.characters, f.text.runes.length, reason: name);
        expect(f.bytes, bytes(f.text), reason: name);
      }
      final keywords = field('Mots-clés');
      expect(bytes(keywords.text), lessThanOrEqualTo(100));
      expect(keywords.characters, keywords.text.runes.length);
      expect(keywords.bytes, bytes(keywords.text));

      final description = block(descriptionAnchor);
      expect(description.length, greaterThan(500), reason: 'the text, no stub');
      expect(description.runes.length, lessThanOrEqualTo(4000));
      final stated = RegExp(
        r'^\(([\d ]+) caractères / ([\d ]+) octets, (\d+) lignes\.\)$',
        multiLine: true,
      ).allMatches(section(2)).toList();
      expect(stated, hasLength(1), reason: 'the line under the description');
      expect(number(stated.single.group(1)!), description.runes.length);
      expect(number(stated.single.group(2)!), bytes(description));
      expect(
        int.parse(stated.single.group(3)!),
        description.split('\n').length,
      );
      expect(
        section(2),
        contains(
          '| **Description** | 4000 car. | ci-dessous '
          '| ${stated.single.group(1)} | ${stated.single.group(2)} |',
        ),
      );
    });

    test('the keywords repeat no word of the name or the subtitle', () {
      // Apple indexes those already: a word said twice is a word lost.
      final list = field('Mots-clés').text.split(',');
      expect(list, everyElement(isNot(startsWith(' '))));
      expect(list.toSet(), hasLength(list.length));
      final said = {
        ...words(field('Nom').text),
        ...words(field('Sous-titre').text),
      };
      expect(said, contains('salon'), reason: 'the control: it reads words');
      expect(words(list.join(' ')).intersection(said), isEmpty);
    });

    test('nothing is Markdown in what is pasted', () {
      for (final text in [
        block(descriptionAnchor),
        block(notesAnchor),
        field('Texte promotionnel').text,
      ]) {
        expect(text, isNot(contains('**')));
        expect(text, isNot(contains('`')));
        expect(text, isNot(contains('](')));
        expect(
          text,
          isNot(contains(RegExp(r'^(#|\||> |- )', multiLine: true))),
        );
      }
    });

    test(
      'the trades it names are the app\'s categories, no more, no fewer',
      () {
        final trades = discoveryCategories
            .map((c) => c.chipLabel.toLowerCase())
            .join(', ');
        expect(trades.split(', '), hasLength(5), reason: 'the control');
        expect(
          field('Texte promotionnel').text.toLowerCase(),
          startsWith('$trades : '),
          reason: 'salon_categories.dart changed: the promotional text follows',
        );
        expect(
          block(descriptionAnchor).split('\n').first,
          contains('— $trades —'),
          reason: 'salon_categories.dart changed: the description follows',
        );
      },
    );

    test('« à Abidjan » is the only city the server has', () {
      final source = stripDartComments(
        File(
          '../backend/lib/src/localities/localities_repository.dart',
        ).readAsStringSync(),
      );
      final start = source.indexOf('const List<City> seedCities = [');
      expect(start, isNonNegative);
      final cities = source.substring(start, source.indexOf('\n];', start));
      expect(
        RegExp(
          r"\n  City\([^)]*?\bname: '([^']+)'",
        ).allMatches(cities).map((m) => m.group(1)),
        ['Abidjan'],
        reason:
            'another city: « à Abidjan » in the promotional text, the '
            'description and the notes is no longer the whole truth',
      );
      for (final text in [
        field('Texte promotionnel').text,
        block(descriptionAnchor),
        block(notesAnchor),
      ]) {
        expect(text, contains('Abidjan'));
      }
    });

    test('it invites no salon and names no site', () {
      // MyWeli Pro on iPhone creates no account, and a listing that leads to a
      // sign-up is what Apple refused Pro for, twice (app-review-round-2.md).
      for (final text in [
        field('Sous-titre').text,
        field('Texte promotionnel').text,
        field('Mots-clés').text,
        block(descriptionAnchor),
      ]) {
        for (final banned in [
          'MyWeli Pro',
          'inscri',
          'Vous êtes un salon',
          'http',
          'myweli.com',
        ]) {
          expect(text.toLowerCase(), isNot(contains(banned.toLowerCase())));
        }
      }
    });

    test('§3: the two addresses are the app\'s, and the marketing one empty', () {
      final s = section(3);
      expect(
        s,
        contains(
          '| **URL d\'assistance** (obligatoire) | `${AppConfig.supportUrl}` |',
        ),
      );
      expect(
        s,
        contains(
          '| **Politique de confidentialité** (obligatoire) '
          '| `${AppConfig.privacyUrl}` |',
        ),
      );
      expect(s, contains('| URL marketing (facultative) | **vide** |'));
    });
  });

  group('§6 — the review notes', () {
    test(
      'they fit App Store Connect, and weigh what is written above them',
      () {
        final notes = block(notesAnchor);
        expect(notes, startsWith('MyWeli is a booking app for beauty salons'));
        // Room left for the salon's real name, longer than `<SALON>`.
        expect(bytes(notes), lessThan(3900));
        final stated = RegExp(
          r'Poids : \*\*([\d ]+) octets\*\* \(([\d ]+) caractères\) sur 4 000',
        ).allMatches(section(6)).toList();
        expect(stated, hasLength(1), reason: 'the « Poids : … » sentence');
        expect(number(stated.single.group(1)!), bytes(notes));
        expect(number(stated.single.group(2)!), notes.runes.length);
      },
    );

    test('they wait for the salon of decision 302', () {
      // Named, the block is pasted: this becomes the salon's name, and the
      // anchor « coller tel quel ». Both are the owner's, at the submission.
      final notes = block(notesAnchor);
      expect('<SALON>'.allMatches(notes), hasLength(1));
      expect(
        RegExp(
          '<[^>]*>|\\[[^\\]]*\\]',
        ).allMatches(notes).map((m) => m.group(0)),
        ['<SALON>'],
        reason: 'a second blank nobody is told to fill',
      );
    });

    test('every « label » is on the button, field or tab that has it', () {
      final quoted = expectClientLabels(
        block(notesAnchor),
        sentences: {demoAccountLockedMessage},
      );
      // All of them: a label that leaves the notes is a step that left.
      expect(quoted, {...clientLabels.keys, demoAccountLockedMessage});
      expect(
        block(notesAnchor),
        contains('then type SUPPRIMER and tap « Supprimer définitivement ».'),
      );
      expect(
        oneLine('lib/screens/profile/profile_screen.dart'),
        contains("confirmWord: 'SUPPRIMER',"),
      );
    });

    test('the salon named asks for no deposit, and the notes say so', () {
      // With one, the booking is made and the deposit's sheet opens on a real
      // salon's Mobile Money account (decision 416): a reviewer pays nothing,
      // and would leave that salon a booking with a deposit owed.
      expect(
        block(notesAnchor),
        contains('The salon above asks for no deposit.'),
      );
      expect(section(6), contains("**il ne demande pas d'acompte**"));
    });

    test('the frames show invented salons, and the notes say so', () {
      // Decision 429, the owner's wording (2026-12-26). The store page's frames
      // are shot on six salons made for them (the screenshots' spec, §19), and
      // a reviewer opens the app on other salons. The block is owed for as
      // long as the frames name those salons, and it is false from the day
      // they are shot on real ones: each of the two turns this red.
      //
      // What it cannot see: the images that are in App Store Connect, which
      // are uploaded by hand; a frame that names no salon (05 and 06 today);
      // and whether the salons of the app are real ones, which is decision
      // 164.
      //
      // Seen green with the block written twice (2026-12-26): two blocks in a
      // row share the blank line between them, so a match from blank line to
      // blank line counted one. The heading is counted on its own.
      const heading = 'SCREENSHOTS';
      const said =
          '$heading\n'
          'The screenshots on the store page show demonstration salons made '
          'for them. The salons you will find in the app are real.';
      List<dynamic> listOf(String file, String key) =>
          (jsonDecode(File(file).readAsStringSync())
                  as Map<String, dynamic>)[key]
              as List<dynamic>;
      final invented = {
        for (final salon in listOf(
          '../tool/app_store_screenshots/shoot/salons.json',
          'salons',
        ))
          (salon as Map<String, dynamic>)['name'] as String,
      };
      final framed = {
        for (final screen in listOf(
          '../tool/app_store_screenshots/screens-client.json',
          'screens',
        ))
          ...?((screen as Map<String, dynamic>)['salons'] as List<dynamic>?)
              ?.cast<String>(),
      };
      expect(invented, isNotEmpty, reason: 'the salons file was not read');
      expect(framed, isNotEmpty, reason: 'no frame names its salon');
      final allInvented = framed.every(invented.contains);
      expect(
        allInvented || !framed.any(invented.contains),
        isTrue,
        reason: 'some frames name invented salons and some do not: $framed',
      );
      final notes = block(notesAnchor);
      if (allInvented) {
        // From blank line to blank line: a paragraph of its own, its heading
        // a whole line, and nothing added after the second sentence.
        expect(
          notes,
          contains('\n\n$said\n\n'),
          reason: 'the frames show invented salons and the notes do not say so',
        );
        expect(
          heading.allMatches(notes),
          hasLength(1),
          reason: 'the block is in the notes more than once',
        );
      } else {
        // Reworded and left there, it is still the claim: neither its heading
        // nor its two words may stay.
        expect(
          notes,
          allOf(
            isNot(contains(heading)),
            isNot(contains('demonstration salons')),
          ),
          reason: 'the frames are shot on other salons: the block is not true',
        );
      }
    });

    test('a forgotten booking is gone « by the next morning in Abidjan »', () {
      // Three hours after it was made, and only between 7:00 and 21:00 UTC: one
      // made in California's morning waits for the next day.
      final service = stripDartComments(
        File(
          '../backend/lib/src/demo/demo_client_service.dart',
        ).readAsStringSync(),
      );
      expect(
        service,
        contains('const Duration kDemoBookingLife = Duration(hours: 3);'),
      );
      expect(service, contains('if (at.hour < 7 || at.hour >= 21) return 0;'));
      // « for a later day, at 9:00 or after »: the task only takes a booking
      // still to come, so one made for the same noon would stay at the salon.
      expect(
        block(notesAnchor),
        allOf(
          contains('for a later day, at 9:00 or after. '),
          contains(
            'is cancelled automatically, by the next morning in Abidjan (UTC) '
            'at the latest.',
          ),
        ),
      );
      expect(service, contains('date.isAfter(at) &&'));
    });

    test('the account is the server\'s, and its code is in no document', () {
      final seam = stripDartComments(
        File(
          '../backend/lib/src/auth/demo_client_seam.dart',
        ).readAsStringSync(),
      );
      final address = RegExp(
        r"const String kDemoClientEmail = '([^']+)';",
      ).firstMatch(seam)?.group(1);
      expect(address, isNotNull);
      expect(section(6), contains("| **Nom d'utilisateur** | `$address` |"));
      expect(section(6), contains('--secret=DEMO_CLIENT_CODE '));
      // Six digits on their own, anywhere in the packet: the code has no
      // business here, and nothing else of that shape does either.
      expect(
        RegExp(r'(?<!\d)\d{6}(?!\d)').hasMatch('le code 120394.'),
        isTrue,
        reason: 'the control',
      );
      expect(doc, isNot(contains(RegExp(r'(?<!\d)\d{6}(?!\d)'))));
    });
  });

  group('§9 — the check of the IPA', () {
    /// `name = ["…", "…"]` in §9's script.
    List<String> list(String name) {
      final found = RegExp(
        '^$name = \\[(.*)\\]\$',
        multiLine: true,
      ).allMatches(section(9)).toList();
      expect(found, hasLength(1), reason: '`$name` of §9');
      return [
        for (final m in RegExp('"([^"]*)"').allMatches(found.single.group(1)!))
          m.group(1)!,
      ];
    }

    test('its witnesses are in the app, what must be absent is not', () {
      // A witness that drifts from the app reads as « the wrong file »; a word
      // the app really says would refuse every build.
      final said = asCopy(
        [
          for (final e in proClosure('lib/main.dart').entries)
            if (!e.key.startsWith('lib/services/mock/')) e.value,
        ].join('\n'),
      );
      final gone = list('gone');
      final witnesses = list('witnesses');
      expect(gone, hasLength(greaterThan(5)));
      for (final w in witnesses) {
        expect(said, contains(asCopy(w)), reason: 'the witness « $w »');
      }
      for (final w in gone) {
        expect(said, isNot(contains(asCopy(w))), reason: 'absent: « $w »');
      }
      expect(
        witnesses.where((w) => w.startsWith('/')),
        [
          AppConfig.privacyUrl,
          AppConfig.termsUrl,
          AppConfig.legalNoticeUrl,
          AppConfig.accountDeletionUrl,
          AppConfig.supportUrl,
        ].map((url) => Uri.parse(url).path),
      );
      // The first five are MyWeli Pro's own: they refuse a Pro binary.
      final pro = asCopy(proClosure().values.join('\n'));
      for (final w in gone.take(5)) {
        expect(pro, contains(w), reason: 'Pro no longer says « $w »');
      }
      expect(
        section(9),
        contains(
          '| `OK : ${gone.length} phrases à 0, ${witnesses.length} témoins '
          'présents` |',
        ),
      );
    });

    test('its commands paste into the Mac\'s Terminal', () {
      // zsh, interactive, knows no comment: « # … rien d'autre » opened a quote,
      // and every read after it silently did not run (found by the review of
      // 2026-12-04, which pasted it).
      final blocks = [
        for (final m in RegExp(
          r'```bash\n(.*?)\n```',
          dotAll: true,
        ).allMatches(section(9)))
          m.group(1)!,
      ];
      expect(blocks, hasLength(3));
      for (final line in blocks.expand((b) => b.split('\n'))) {
        expect(line, isNot(contains(RegExp(r'(^|\s)#'))), reason: line);
      }
      expect(
        blocks.first,
        contains('test -f "\$IPA" &&'),
        reason: 'a missing file reads as « 0 », which is also a good answer',
      );
    });

    test('its purpose strings and its URL scheme are the project\'s', () {
      final script = File('ios/tool/setup_flavours.rb').readAsStringSync();
      final consumer = RegExp(
        r"'consumer'\s*=>\s*\{(.*?)\n  \}",
        dotAll: true,
      ).firstMatch(script)!.group(1)!;
      String value(String key) =>
          RegExp("\\b$key: '([^']+)'").firstMatch(consumer)!.group(1)!;
      for (final key in ['location_usage', 'camera_usage', 'photos_usage']) {
        expect(section(9), contains('« ${value(key)} »'), reason: key);
      }
      final calendar = RegExp(
        r'<key>(NSCalendars\w+)</key>\s*<string>([^<]+)</string>',
      ).allMatches(File('ios/Runner/Info.plist').readAsStringSync()).toList();
      expect(calendar, hasLength(2), reason: 'the two calendar keys');
      for (final m in calendar) {
        expect(section(9), contains('« ${m.group(2)} »'), reason: m.group(1));
      }
      expect(
        section(9),
        contains(
          '`com.googleusercontent.apps.'
          '${value('google_client_id').replaceAll('.apps.googleusercontent.com', '')}`',
        ),
      );
      expect(section(9), contains('| `${value('bundle_id')}` · `MyWeli` |'));
    });
  });

  group('§5 — the privacy label', () {
    /// The rows of one table: category, type, then collected, linked, tracking,
    /// purposes. **Every** row, bold or not: an extra line nobody meant to
    /// declare would be typed into the console all the same.
    List<List<String>> rows(String heading) {
      final s = section(5);
      final start = s.indexOf('\n### $heading');
      expect(start, isNonNegative, reason: heading);
      final next = s.indexOf('\n### ', start + 5);
      final lines = [
        for (final line
            in s.substring(start, next == -1 ? s.length : next).split('\n'))
          if (line.startsWith('|'))
            line
                .split('|')
                .map((c) => c.replaceAll('**', '').trim())
                .skip(1)
                .take(6)
                .toList(),
      ];
      expect(lines.first.first, 'Catégorie Apple', reason: 'the header');
      expect(lines[1].first, '---');
      return lines.sublist(2);
    }

    const app = 'App Functionality';
    const both = '$app · Analytics';

    test('twelve linked types, five unlinked, no tracking', () {
      expect(
        {for (final r in rows('5.1 ')) r[1]: r.skip(2).join(' | ')},
        {
          'Name': 'Oui | Oui | Non | $app',
          'Email Address': 'Oui | Oui | Non | $app',
          'Phone Number': 'Oui | Oui | Non | $app',
          'Other Financial Info': 'Oui | Oui | Non | $app',
          'Coarse Location': 'Oui | Oui | Non | $app',
          'Photos or Videos': 'Oui | Oui | Non | $app',
          'Other User Content': 'Oui | Oui | Non | $app',
          'User ID': 'Oui | Oui | Non | $both',
          'Device ID': 'Oui | Oui | Non | $both',
          'Purchase History': 'Oui | Oui | Non | $app',
          'Other Usage Data': 'Oui | Oui | Non | $both',
          'Other Data Types': 'Oui | Oui | Non | $both',
        },
      );
      expect(
        {for (final r in rows('5.2 ')) r[1]: r.skip(2).join(' | ')},
        {
          'Search History': 'Oui | Non | Non | $app',
          'Product Interaction': 'Oui | Non | Non | $app',
          'Crash Data': 'Oui | Non | Non | $app',
          'Performance Data': 'Oui | Non | Non | $app',
          'Other Diagnostic Data': 'Oui | Non | Non | $both',
        },
      );
      expect(rows('5.1 '), hasLength(12), reason: 'a type written twice');
      expect(rows('5.2 '), hasLength(5), reason: 'a type written twice');
    });

    test('the check of the libraries (§9) holds this label, word for word', () {
      // What Google, Firebase and Sentry declare is in files the app carries:
      // no test here can read them, the script does, in the signed IPA. It can
      // only refuse what THIS label does not say if its copy is this label.
      final script = section(9);
      final start = script.indexOf('label = {\n');
      expect(start, isNonNegative);
      expect(
        {
          for (final m in RegExp(
            '"([A-Za-z]+)": "([^"]+)",',
          ).allMatches(script.substring(start, script.indexOf('\n}\n', start))))
            m.group(1)!: m.group(2)!,
        },
        {
          for (final r in [...rows('5.1 '), ...rows('5.2 ')])
            r[1].replaceAll(' ', ''): [
              if (r[3] == 'Oui') 'lié',
              for (final p in r[5].split(' · ')) p.replaceAll(' ', ''),
            ].join(' '),
        },
      );
    });

    test('no request for salons carries a position or the account', () async {
      // « Precise Location » is not declared; « Search History » and « Product
      // Interaction » are « Non lié »: the three rest on this. Read where a
      // request LEAVES the app, under the shared transport: a header added there
      // is on every request, and the service above would never see it.
      final sent = <http.BaseRequest>[];
      final transport = AppHttpTransport(
        isAndroid: false,
        apiBaseUrl: 'https://api.test',
        buildCronet: (_) => throw StateError('not on iOS'),
        buildPlatformClient: () => MockClient((request) async {
          sent.add(request);
          return http.Response(
            jsonEncode({
              'items': <Object>[],
              'page': 1,
              'pageSize': 20,
              'total': 0,
            }),
            200,
          );
        }),
        readUserAgent: () async => 'never read on iOS',
      );
      final service = ApiProviderService(
        baseUrl: 'https://api.test',
        client: transport.sharedClient,
      );
      await service.getNearbyProviders(latitude: 5.3456, longitude: -4.0123);
      await service.getFeaturedProviders();
      await service.getProviderById(SalonId('salon_1'));
      await service.searchProviders(
        const ProviderQuery(
          text: 'tresses',
          category: 'salon',
          commune: 'Cocody',
          sort: ProviderSort.rating,
          availableToday: true,
        ),
      );
      expect(sent, hasLength(4));
      expect(sent[2].url.toString(), 'https://api.test/providers/salon_1');
      expect(sent.last.url.queryParameters.keys, [
        'category',
        'q',
        'commune',
        'sort',
        'availableToday',
        'page',
        'pageSize',
      ]);
      for (final request in sent) {
        expect(request.url.toString(), isNot(contains('5.34')));
        expect(request.url.toString(), isNot(contains('4.01')));
        expect(request.headers, isEmpty, reason: '${request.url}');
      }
    });

    test('the app gives that service the client that has no session', () {
      expect(
        stripDartComments(
          File('lib/core/di/dependency_injection.dart').readAsStringSync(),
        ),
        contains(
          'providerService = AppConfig.useApiBackend\n'
          '        ? ApiProviderService(client: AppHttpTransport.client)',
        ),
      );
    });

    test('the app declares no tracking', () {
      final manifest = File(
        'ios/Runner/PrivacyInfo.xcprivacy',
      ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
      expect(
        manifest,
        contains(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>')),
      );
      expect(
        manifest,
        contains(RegExp(r'<key>NSPrivacyTrackingDomains</key>\s*<array/>')),
      );
    });
  });
}
