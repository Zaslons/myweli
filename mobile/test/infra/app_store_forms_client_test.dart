import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/config/app_config.dart';
import 'package:myweli/core/constants/salon_categories.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/services/api/api_provider_service.dart';
import 'package:myweli/services/interfaces/provider_service_interface.dart';

import '../support/dart_source.dart';
import '../support/pro_closure.dart';

/// docs/design/app-store-forms-client.md — what the owner types into App Store
/// Connect for the client app (B3, docs/design/consumer-store-packet.md §9.1).
///
/// Four things are held here, each because a copy of it can drift:
///
/// 1. **The listing (§2)** fits Apple's limits, its stated counts are real, and
///    the two claims a test can read are the app's: the trades and the city.
/// 2. **The review notes (§6)** weigh what they say, quote only labels that the
///    file they name shows, and wait for a salon's name. The review account is
///    the server's, and its code is in no document.
/// 3. **The privacy label (§5)** rests on code: the search carries neither a
///    position nor the account, and the app declares no tracking. A change to
///    either turns this red, and the label's « Non lié » and « non déclaré »
///    lines are read again with it.
/// 4. **The check of the IPA (§9)**: what it looks for is in the app, what it
///    must not find is not. The binary itself is read by that script, by hand.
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

    test('every « label » is a literal of the file that shows it', () {
      const login = 'lib/screens/auth/login_screen.dart';
      const tabs = 'lib/widgets/common/consumer_bottom_nav.dart';
      const profile = 'lib/screens/profile/profile_screen.dart';
      const shownBy = <String, List<String>>{
        'Accueil': [tabs],
        'Carte': [tabs],
        'Rendez-vous': [tabs],
        'Actu': [tabs],
        // Signed out, the profile's button; then the code step's.
        'Se connecter': [profile, login],
        'Votre e-mail': [login],
        'Continuer avec e-mail': [login],
        'Code à 6 chiffres': [login],
        'Continuer avec Apple': [login],
        'Continuer avec Google': [login],
        'Annuler le rendez-vous': [
          'lib/screens/appointments/appointment_detail_screen.dart',
        ],
        'Signaler': ['lib/widgets/review/review_tile.dart'],
        'Aide & Support': [profile],
        'Près de moi': ['lib/widgets/common/commune_picker_sheet.dart'],
        'Supprimer mon compte': [profile],
      };
      const state = 'en attente de confirmation du salon';
      final quoted = {
        for (final m in RegExp(
          r'«\s*([^»]*?)\s*»',
        ).allMatches(block(notesAnchor)))
          m.group(1)!,
      };
      expect(
        quoted,
        unorderedEquals([...shownBy.keys, demoAccountLockedMessage, state]),
        reason:
            'a label the notes quote has no file here, or one of these left '
            'the notes',
      );
      String code(String path) =>
          stripDartComments(File(path).readAsStringSync());
      for (final e in shownBy.entries) {
        for (final path in e.value) {
          expect(
            code(path),
            contains("'${e.key}'"),
            reason:
                '« ${e.key} » is in the notes and not in $path. The reviewer '
                'follows these words.',
          );
        }
      }
      expect(
        code('lib/screens/booking/booking_confirmation_screen.dart'),
        allOf(
          contains("'Réservation envoyée · $state'"),
          contains("'Acompte envoyé · $state'"),
        ),
      );
      expect(block(notesAnchor), contains('then type SUPPRIMER.'));
      expect(code(profile), contains("confirmWord: 'SUPPRIMER',"));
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

    test('its purpose strings and its URL scheme are the project\'s', () {
      final script = File('ios/tool/setup_flavours.rb').readAsStringSync();
      final consumer = RegExp(
        r"'consumer'\s*=>\s*\{(.*?)\n  \}",
        dotAll: true,
      ).firstMatch(script)!.group(1)!;
      String value(String key) =>
          RegExp("\\b$key: '([^']+)'").firstMatch(consumer)!.group(1)!;
      expect(section(9), contains('« ${value('location_usage')} »'));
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
    /// purpose.
    List<List<String>> rows(String heading) {
      final s = section(5);
      final start = s.indexOf('\n### $heading');
      expect(start, isNonNegative, reason: heading);
      final next = s.indexOf('\n### ', start + 5);
      return [
        for (final line
            in s.substring(start, next == -1 ? s.length : next).split('\n'))
          if (line.startsWith('| ') && line.contains('| **'))
            line
                .split('|')
                .map((c) => c.replaceAll('**', '').trim())
                .skip(1)
                .take(6)
                .toList(),
      ];
    }

    test('nine linked types, four unlinked, no tracking, one purpose', () {
      final linked = rows('5.1 ');
      final unlinked = rows('5.2 ');
      expect(linked.map((r) => r[1]), [
        'Name',
        'Email Address',
        'Phone Number',
        'Other Financial Info',
        'Photos or Videos',
        'Other User Content',
        'User ID',
        'Device ID',
        'Purchase History',
      ]);
      expect(unlinked.map((r) => r[1]), [
        'Coarse Location',
        'Search History',
        'Crash Data',
        'Performance Data',
      ]);
      for (final r in linked) {
        expect(r.skip(2), ['Oui', 'Oui', 'Non', 'App Functionality']);
      }
      for (final r in unlinked) {
        expect(r.skip(2), ['Oui', 'Non', 'Non', 'App Functionality']);
      }
    });

    test('no request for salons carries a position or the account', () async {
      // « Precise Location » is not declared, and « Search History » and
      // « Coarse Location » are « Non lié »: the three rest on this.
      final sent = <http.BaseRequest>[];
      final service = ApiProviderService(
        baseUrl: 'https://api.test',
        client: MockClient((request) async {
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
      );
      await service.getNearbyProviders(latitude: 5.3456, longitude: -4.0123);
      await service.getFeaturedProviders();
      await service.searchProviders(
        const ProviderQuery(
          text: 'tresses',
          category: 'salon',
          commune: 'Cocody',
          sort: ProviderSort.rating,
          availableToday: true,
        ),
      );
      expect(sent, hasLength(3));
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
        expect(request.headers, isEmpty);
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
