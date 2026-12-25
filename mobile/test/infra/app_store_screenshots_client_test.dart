import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/client_labels.dart';
import '../support/dart_source.dart';

/// docs/design/consumer-app-store-screenshots.md §11, guard G1 — the
/// captions of the client app's App Store screenshots hold.
///
/// `tool/app_store_screenshots/screens-client.json` is what the composer
/// prints under each frame. Four things are held here, each because a copy of
/// it can drift:
///
/// 1. **The captions are the ones the owner approved** (decision 419): the
///    spec's §6 table, word for word, and nothing a store image may not carry.
/// 2. **Each frame supports a sentence of the listing**, word for word as
///    `app-store-forms-client.md` has it. A sentence reworded there turns this
///    red: the caption is read again with it.
/// 3. **Each frame's labels are drawn by the screen it shows**: the code named
///    beside each one is still in that file.
/// 4. **What must never be in frame is still what the app would show**: the
///    strings `check_frames.py` looks for on the composed images are the app's
///    own, and every sample or seeded salon is on its list. A seeded salon
///    whose address would pass for a frame's own has its whole line refused.
/// 5. **The six salons invented for the shoot are the ones the owner
///    approved** (§19, decisions 423–429): `shoot/salons.json` is the spec's
///    §19.3 table, word for word; each is a salon the server takes and would
///    put live; none carries a rating, a review, a badge or a deposit; each
///    cover is a recorded picture; and the seeding tool still speaks to this
///    Mac only, through routes the server has. Each frame says which of the
///    six it is taken on, by the name or the address its capture shows
///    (§19.11).
///
/// **What it cannot see, said plainly.** A picture: a label in the code may
/// not be in the capture, and a word on this list may be in it.
/// `check_frames.py` reads the composed images, by hand, on the day; the
/// owner's look is the last word. Whether a caption is TRUE beyond its labels.
/// Whether a salon in frame agreed. For the shoot's salons: whether a name is
/// a real business, whether a picture's page still says what the manifest
/// records, and what the seeding tool does when it runs — its own tests,
/// `tool/app_store_screenshots/tests/test_seed.py`, are run by hand.
void main() {
  const tool = '../tool/app_store_screenshots';
  final book =
      jsonDecode(File('$tool/screens-client.json').readAsStringSync())
          as Map<String, dynamic>;
  final screens = (book['screens'] as List).cast<Map<String, dynamic>>();
  final never = book['never'] as Map<String, dynamic>;

  List<String> lines(Map<String, dynamic> screen, String key) =>
      (screen[key] as List).cast<String>();

  /// Every caption line of the set, with where it is.
  Iterable<({String at, String text})> captionLines() sync* {
    for (final s in screens) {
      for (final key in ['headline', 'subline']) {
        for (final text in lines(s, key)) {
          yield (at: '${s['id']} $key', text: text);
        }
      }
    }
  }

  group('the file', () {
    test("is the client app's", () {
      expect(book['prefix'], 'client');
    });

    test('ids run 01, 02, … in upload order, and each capture is named '
        'after its frame', () {
      expect(screens, isNotEmpty);
      expect(screens.map((s) => s['id']), [
        for (var i = 1; i <= screens.length; i++) i.toString().padLeft(2, '0'),
      ]);
      final names = screens.map((s) => s['name'] as String).toList();
      expect(names.toSet(), hasLength(names.length), reason: '$names');
      for (final s in screens) {
        expect(s['name'], matches(RegExp(r'^[a-z]+(-[a-z]+)*$')));
        expect(s['raw'], 'client-${s['id']}-${s['name']}.png');
      }
    });
  });

  group('the captions', () {
    test('are the ones the owner approved, word for word (spec §6)', () {
      final spec = File(
        '../docs/design/consumer-app-store-screenshots.md',
      ).readAsStringSync();
      final start = spec.indexOf('\n## 6. Captions\n');
      final end = spec.indexOf('\nFor the frames that wait:\n');
      expect(start, isNonNegative, reason: 'no §6 in the spec');
      expect(end, greaterThan(start), reason: 'no end to the first table');
      final approved = {
        for (final m in RegExp(
          r'^\| (\d\d) \| ([^|]+) \| ([^|]+) \| [^|]+ \|$',
          multiLine: true,
        ).allMatches(spec.substring(start, end)))
          m.group(1)!: (
            headline: m.group(2)!.trim(),
            subline: m.group(3)!.trim(),
          ),
      };
      expect(
        approved.keys,
        screens.map((s) => s['id']),
        reason: 'the frames of the file are not the frames of §6',
      );
      for (final s in screens) {
        final row = approved[s['id']]!;
        expect(lines(s, 'headline').join(' / '), row.headline);
        expect(lines(s, 'subline').join(' / '), row.subline);
      }
    });

    test('are two hand-set lines each', () {
      for (final s in screens) {
        for (final key in ['headline', 'subline']) {
          expect(lines(s, key), hasLength(2), reason: '${s['id']} $key');
        }
      }
      for (final (:at, :text) in captionLines()) {
        expect(text, text.trim(), reason: at);
        expect(text, isNotEmpty, reason: at);
      }
    });

    test('carry nothing a store image may not', () {
      // No price, no figure, no superlative, no other company's name, no
      // promise the app does not keep (it does not sort by distance, it
      // refunds nothing), no other platform (Guideline 2.3.10).
      const banned = [
        'gratuit',
        'n°1',
        'meilleur',
        'près de vous',
        'android',
        'google play',
        'wave',
        'orange',
        'sms',
        'whatsapp',
        'remboursé',
      ];
      for (final (:at, :text) in captionLines()) {
        expect(text, isNot(matches(RegExp(r'\d'))), reason: '$at: a digit');
        for (final word in banned) {
          expect(text.toLowerCase(), isNot(contains(word)), reason: at);
        }
      }
    });

    test('are set as French is', () {
      const orphans = {'à', 'de', 'du', 'le', 'la', 'et', 'ou'};
      for (final (:at, :text) in captionLines()) {
        expect(
          text,
          isNot(contains("'")),
          reason: '$at: a straight apostrophe',
        );
        expect(text, isNot(contains('  ')), reason: '$at: two spaces');
        expect(
          orphans,
          isNot(contains(text.toLowerCase().split(' ').last)),
          reason: '$at ends on a word that belongs to the next line',
        );
        // A plain space before « : » and « ? », as on MyWeli Pro's set.
        for (final m in RegExp('[:?]').allMatches(text)) {
          expect(
            m.start > 0 ? text[m.start - 1] : '',
            ' ',
            reason: '$at: « ${text[m.start]} » without its space',
          );
        }
      }
    });
  });

  group('what each frame rests on', () {
    test("a sentence of the listing's description, word for word", () {
      final forms = File(
        '../docs/design/app-store-forms-client.md',
      ).readAsStringSync();
      const anchor = '**Description** (coller telle quelle';
      expect(anchor.allMatches(forms), hasLength(1));
      const fence = '```text\n';
      final open = forms.indexOf(fence, forms.indexOf(anchor)) + fence.length;
      final description = forms.substring(open, forms.indexOf('\n```', open));
      expect(description, startsWith('Trouvez un salon'));

      for (final s in screens) {
        final supports = (s['supports'] as List).cast<String>();
        expect(supports, isNotEmpty, reason: '${s['id']} supports nothing');
        for (final sentence in supports) {
          expect(
            sentence.length,
            greaterThan(20),
            reason: '${s['id']}: « $sentence » is too short to be a claim',
          );
          expect(
            description,
            contains(sentence),
            reason:
                "frame ${s['id']} rests on a sentence the listing's "
                'description no longer has. Read its caption again.',
          );
        }
      }
    });

    test('labels its screen shows, where the code draws them', () {
      for (final s in screens) {
        final labels = (s['labels'] as List).cast<Map<String, dynamic>>();
        expect(labels, isNotEmpty, reason: '${s['id']} shows no label');
        for (final label in labels) {
          final text = label['text'] as String;
          final code = label['code'] as String;
          final file = label['file'] as String;
          // The code is about THIS label: the word alone, somewhere in the
          // file, could be a dialog's title or a semantics hint.
          expect(code, contains("'$text'"), reason: '${s['id']} « $text »');
          expect(
            oneLine(file),
            contains(code),
            reason:
                'frame ${s['id']} must show « $text », and $file no longer '
                'draws it this way. Read the frame and its caption again.',
          );
        }
      }
    });
  });

  group('what must never be in frame', () {
    final salons = (never['salons'] as List).cast<String>().toSet();

    test('still lists everything the spec forbids (§7, §11)', () {
      // Written here a second time on purpose: the frame reader takes its
      // list from the file, so a line deleted there would be missed by
      // every test that reads the file.
      const forbidden = [
        '@',
        'myweli.test',
        'Test MyWeli',
        'Bienvenue',
        'Code (dev)',
        'BUILD MISCONFIGURED',
        'API KEY REQUIRED',
        'Voir les salons autour de vous',
        'Autoriser',
        'Heures affichées',
        'Réessayer',
        'Votre session a expiré',
      ];
      expect(
        (never['text'] as List).map((t) => (t as Map)['text']),
        containsAll(forbidden),
      );
      // And the lines refused whole (« lines », §19.12).
      expect(
        ((never['lines'] as List?) ?? const []).map((t) => (t as Map)['text']),
        ['Zone 4, Marcory, Abidjan'],
      );
    });

    test('is still what the app would show', () {
      final texts = [
        ...(never['text'] as List).cast<Map<String, dynamic>>(),
        // What is refused when one line holds all of it: the server's own
        // words, held to its source the same way.
        ...((never['lines'] as List?) ?? const []).cast<Map<String, dynamic>>(),
      ];
      // Those with no file are not the app's own words: a system prompt, a
      // map tile, a kind of text (« @ »).
      final sourced = texts.where((t) => t['file'] != null).toList();
      expect(sourced.length, greaterThanOrEqualTo(10));
      for (final t in sourced) {
        final text = t['text'] as String;
        final code = t['code'] as String;
        expect(code, contains(text), reason: text);
        expect(
          oneLine(t['file'] as String),
          contains(code),
          reason:
              '« $text » is looked for on the screenshots and ${t['file']} '
              'no longer says it this way: the frame reader would look for '
              'words the app has stopped showing.',
        );
      }
    });

    test('names every sample salon of the app', () {
      final source = stripDartComments(
        File('lib/services/mock/mock_data.dart').readAsStringSync(),
      );
      final start = source.indexOf('static final List<Provider> providers = [');
      expect(start, isNonNegative);
      final list = source.substring(start, source.indexOf('\n  ];', start));
      final names = {
        for (final m in RegExp(
          r"^      name: '([^']+)',$",
          multiLine: true,
        ).allMatches(list))
          m.group(1)!,
      };
      expect(names, isNotEmpty, reason: 'no sample salon read');
      expect(RegExp(r'\bProvider\(').allMatches(list), hasLength(names.length));
      expect(salons, containsAll(names));
    });

    test('names every salon the development server seeds', () {
      final source = stripDartComments(
        File('../backend/lib/src/providers_repository.dart').readAsStringSync(),
      );
      const head = 'final List<Map<String, dynamic>> seedProviders = [';
      final start = source.indexOf(head);
      expect(start, isNonNegative);
      final list = source.substring(start, source.indexOf('\n];', start));
      final names = {
        for (final m in RegExp(
          r"^    'name': '([^']+)',$",
          multiLine: true,
        ).allMatches(list))
          m.group(1)!,
      };
      expect(names, isNotEmpty, reason: 'no seeded salon read');
      expect(
        RegExp(r"^    'id': '", multiLine: true).allMatches(list),
        hasLength(names.length),
      );
      expect(salons, containsAll(names));
    });

    test('finds a phone number, and nothing else a frame shows', () {
      final patterns = [
        for (final p
            in (never['patterns'] as List).cast<Map<String, dynamic>>())
          RegExp(p['regex'] as String),
      ];
      expect(patterns, hasLength(2));
      bool found(String s) => patterns.any((p) => p.hasMatch(s));
      for (final number in [
        '+225 07 00 00 01 01',
        '+2250700000101',
        '+1 202 555 0123',
        '07 00 00 01 01',
        '0700000101',
        'Appeler le 07.00.00.01.01',
      ]) {
        expect(found(number), isTrue, reason: number);
      }
      for (final harmless in [
        '9:41',
        // The clock as the shoot's simulator prints it: it begins like a
        // local number and is not one.
        '09:41',
        '09:41 100 %',
        '15 000 FCFA',
        '5 000 – 10 000 FCFA',
        'mardi 29 décembre 2026 à 10:00',
        '29/12/2026',
        '1 h 30',
        '09:00 10:30 11:00',
        '4,8 (89 avis)',
        '100 000 000 FCFA',
        'Réf. 2026122300417',
      ]) {
        expect(found(harmless), isFalse, reason: harmless);
      }
    });

    test("the simulator's clock is asked of every frame", () {
      // The status bar is set to 9:41 (§10.3). A phone in French prints the
      // hour on two digits, and the frame reader matches whole words: asked
      // as « 9:41 », the clock was found in none of the 18 images of the dry
      // run of 2026-12-25 (§19.11).
      expect(book['always'], ['09:41']);
    });
  });

  group('the six salons of the shoot (spec §19)', () {
    const shoot = '$tool/shoot';
    const backend = '../backend';
    final salonsFile =
        jsonDecode(File('$shoot/salons.json').readAsStringSync())
            as Map<String, dynamic>;
    final six = (salonsFile['salons'] as List).cast<Map<String, dynamic>>();
    final manifest =
        jsonDecode(File('$shoot/photos.json').readAsStringSync())
            as Map<String, dynamic>;
    final pictures = (manifest['photographs'] as List)
        .cast<Map<String, dynamic>>();
    final seedPy = File('$shoot/seed.py').readAsStringSync();

    /// A constant of seed.py, read as the JSON it also is.
    dynamic constant(String name, String open, String close) {
      final m = RegExp(
        '^$name = (${RegExp.escape(open)}.*${RegExp.escape(close)})\$',
        multiLine: true,
      ).firstMatch(seedPy);
      expect(m, isNotNull, reason: 'no « $name = … » line in seed.py');
      return jsonDecode(
        m!
            .group(1)!
            .replaceFirst(open, open == '(' ? '[' : open)
            .replaceAll(
              RegExp('${RegExp.escape(close)}\$'),
              close == ')' ? ']' : close,
            ),
      );
    }

    String server(String path) =>
        stripDartComments(File('$backend/$path').readAsStringSync());

    int price(String s) => int.parse(s.replaceAll(' ', ''));

    test('are the ones the owner approved, word for word (§19.3)', () {
      final spec = File(
        '../docs/design/consumer-app-store-screenshots.md',
      ).readAsStringSync();
      final start = spec.indexOf('\n### 19.3 The six salons');
      final end = spec.indexOf('\n### 19.4 ');
      expect(start, isNonNegative, reason: 'no §19.3 in the spec');
      expect(end, greaterThan(start), reason: 'no end to §19.3');
      final rows = RegExp(
        r'^\| (\d) \| \*\*([^*|]+)\*\* \| ([^|]+) \| ([^|]+) \| ([^|]+) \| [^|]+ \|$',
        multiLine: true,
      ).allMatches(spec.substring(start, end)).toList();
      expect(rows, hasLength(6), reason: 'the table of §19.3 has six rows');
      expect(six, hasLength(6));
      for (var i = 0; i < 6; i++) {
        final row = rows[i];
        final salon = six[i];
        final name = row.group(2)!.trim();
        expect(row.group(1), '${i + 1}');
        expect(salon['name'], name);
        expect(salon['chip'], row.group(3)!.trim(), reason: name);
        // « Marcory (« Zone 4, Marcory ») » or « Cocody ».
        final where = row.group(4)!.trim();
        expect(
          salon['commune'],
          where.split(' ').first.toLowerCase(),
          reason: name,
        );
        final address = RegExp(r'\(« (.+) »\)').firstMatch(where);
        if (address != null) {
          expect(salon['address'], address.group(1), reason: name);
        }
        final approved = [
          for (final item in row.group(5)!.trim().split(' · '))
            RegExp(
              r'^(.+?)(?: (\d+) min)? (\d{1,3}(?: \d{3})*)(?:–(\d{1,3}(?: \d{3})*))?$',
            ).firstMatch(item),
        ];
        expect(approved, everyElement(isNotNull), reason: row.group(5));
        final services = (salon['services'] as List)
            .cast<Map<String, dynamic>>();
        expect(
          [
            for (final s in services)
              (name: s['name'], price: s['price'], top: s['priceMax']),
          ],
          [
            for (final m in approved)
              (
                name: m!.group(1),
                price: price(m.group(3)!),
                top: m.group(4) == null ? null : price(m.group(4)!),
              ),
          ],
          reason: name,
        );
        // Where the table gives a duration, it is the service's.
        for (var j = 0; j < approved.length; j++) {
          final minutes = approved[j]!.group(2);
          if (minutes != null) {
            expect(services[j]['minutes'], int.parse(minutes), reason: name);
          }
        }
      }
      // The numbers of §19.3: nobody's, and in this order.
      expect(
        spec.substring(start, end),
        contains('`+225 00 00 00 01 01` to `06`'),
      );
      expect(
        [for (final s in six) s['phone']],
        [for (var i = 1; i <= 6; i++) '+22500000001${'$i'.padLeft(2, '0')}'],
      );
      // Maison Nala's team, and nobody else's (§19.3).
      expect(six.first['team'], ['Aminata', 'Ismaël']);
      for (final s in six.skip(1)) {
        expect(s['team'], isEmpty, reason: '${s['name']}');
      }
    });

    test('are each of a kind the server takes, under the chip the app '
        'gives it', () {
      // The kinds of salon the server registers, and the category of each.
      final provisioning = server('lib/src/salon_provisioning_service.dart');
      final kinds = RegExp(
        r'static const Set<String> businessTypes = \{([^}]+)\}',
      ).firstMatch(provisioning);
      expect(kinds, isNotNull);
      final types = RegExp(
        r"'([A-Za-z]+)'",
      ).allMatches(kinds!.group(1)!).map((m) => m.group(1)!).toSet();
      final mapping = RegExp(
        r'static String categoryFor\(String businessType\) => switch \(businessType\) \{([^}]+)\}',
      ).firstMatch(provisioning);
      expect(mapping, isNotNull);
      final named = {
        for (final m in RegExp(
          r"'([A-Za-z]+)' => '([a-z]+)'",
        ).allMatches(mapping!.group(1)!))
          m.group(1)!: m.group(2)!,
      };
      expect(named, isNotEmpty);
      String categoryFor(String type) => named[type] ?? 'salon';

      // The chip the app draws for each category.
      final categories = stripDartComments(
        File('lib/core/constants/salon_categories.dart').readAsStringSync(),
      );
      final chips = {
        for (final m in RegExp(
          r"key: '([a-z]+)',\s+label: '[^']+',\s+chipLabel: '([^']+)',",
        ).allMatches(categories))
          m.group(1)!: m.group(2)!,
      };
      expect(chips, hasLength(5), reason: '$chips');

      final chipOf = (constant('CHIP', '{', '}') as Map).cast<String, String>();
      for (final entry in chipOf.entries) {
        expect(types, contains(entry.key));
        expect(chips[categoryFor(entry.key)], entry.value, reason: entry.key);
      }
      for (final s in six) {
        expect(chipOf[s['type']], s['chip'], reason: '${s['name']}');
      }
      // One salon at least for each chip of « Accueil » (§19.3).
      expect({for (final s in six) s['chip']}, chips.values.toSet());
    });

    test('are each in a commune the server knows', () {
      final localities = server(
        'lib/src/localities/localities_repository.dart',
      );
      final start = localities.indexOf('const List<Area> seedAreas = [');
      expect(start, isNonNegative);
      final areas = RegExp(r"id: '([a-z-]+)',")
          .allMatches(
            localities.substring(start, localities.indexOf('\n];', start)),
          )
          .map((m) => m.group(1)!)
          .toSet();
      expect(areas, isNotEmpty);
      final communes = (constant('COMMUNES', '(', ')') as List).cast<String>();
      expect(areas, containsAll(communes));
      for (final s in six) {
        expect(communes, contains(s['commune']), reason: '${s['name']}');
      }
    });

    test('have each what the server asks before a salon goes live', () {
      final provisioning = server('lib/src/salon_provisioning_service.dart');
      final start = provisioning.indexOf('static List<String> publishGate(');
      expect(start, isNonNegative);
      final gate = provisioning.substring(
        start,
        provisioning.indexOf('return missing;', start),
      );
      int least(String what) =>
          int.parse(RegExp('$what < (\\d+)').firstMatch(gate)!.group(1)!);
      final asked = (constant('GATE', '{', '}') as Map).cast<String, int>();
      expect(asked['services'], least('services'));
      expect(asked['photos'], least('photos'));
      // seed.py gives each salon its cover and two plain images.
      expect(
        seedPy,
        contains('return [salon["cover"], *plain_names(salon["key"])]'),
      );
      expect(
        seedPy,
        contains('return [f"plain-{key}-2.png", f"plain-{key}-3.png"]'),
      );
      expect(1 + 2, greaterThanOrEqualTo(least('photos')));
      for (final word in ['description', 'address', 'commune', 'latitude']) {
        expect(gate, contains("provider['$word']"), reason: word);
      }
      for (final s in six) {
        final name = '${s['name']}';
        expect(
          (s['services'] as List).length,
          greaterThanOrEqualTo(least('services')),
          reason: name,
        );
        expect('${s['description']}'.trim(), isNotEmpty, reason: name);
        expect('${s['address']}'.trim(), isNotEmpty, reason: name);
        expect(s['pin'], hasLength(2), reason: name);
      }
      expect((salonsFile['hours'] as Map)['days'], isNotEmpty);
      // A number of ten digits after +225, as the server counts them.
      final numbering = server('lib/src/localities/phone_numbering.dart');
      expect(numbering, contains("{'225': 10}"));
      for (final s in six) {
        expect('${s['phone']}', matches(RegExp(r'^\+225\d{10}$')));
      }
    });

    test('carry nothing invented beside them: no rating, no review, no '
        'badge, no deposit (§19.4)', () {
      const salonKeys = {
        'key', 'name', 'chip', 'type', 'commune', 'address', 'pin', //
        'description', 'phone', 'owner', 'featured', 'services', 'team',
        'cover',
      };
      const serviceKeys = {'name', 'price', 'priceMax', 'minutes'};
      for (final s in six) {
        expect(salonKeys, containsAll(s.keys), reason: '${s['name']}');
        for (final service in (s['services'] as List).cast<Map>()) {
          expect(
            serviceKeys,
            containsAll(service.keys),
            reason: '${s['name']}',
          );
        }
        // An address the frame reader refuses, and that reaches nobody.
        expect('${s['owner']}', endsWith('@shoot.myweli.test'));
      }
      final refused = (never['text'] as List).map((t) => (t as Map)['text']);
      expect(refused, containsAll(['@', 'myweli.test']));
    });

    test('have names the frame reader does not refuse, and are the salons '
        'of the frames that name one', () {
      String fold(String s) => s
          .toLowerCase()
          .replaceAll(RegExp('[éèêë]'), 'e')
          .replaceAll(RegExp('[àâä]'), 'a')
          .replaceAll(RegExp('[îï]'), 'i')
          .replaceAll(RegExp('[ôö]'), 'o')
          .replaceAll(RegExp('[ûüù]'), 'u');
      final names = [for (final s in six) '${s['name']}'];
      final forbidden = [
        ...(never['salons'] as List).cast<String>(),
        for (final t in (never['text'] as List).cast<Map>()) '${t['text']}',
      ];
      for (final name in names) {
        for (final word in forbidden) {
          expect(
            fold(name),
            isNot(contains(fold(word))),
            reason: '$name / $word',
          );
          expect(
            fold(word),
            isNot(contains(fold(name))),
            reason: '$name / $word',
          );
        }
      }
      final asked = {
        for (final s in screens)
          if (s['salons'] != null)
            '${s['id']}': (s['salons'] as List).cast<String>(),
      };
      // Each frame whose capture shows a salon's name, as read in the dry
      // run of 2026-12-25 (§19.11): the first card of « Accueil », Maison
      // Nala's page and its « Réserver », and the two bookings of « Mes
      // rendez-vous » (§19.3, §19.6 step 10).
      expect(asked, {
        '01': ['Maison Nala'],
        '02': ['Maison Nala'],
        '03': ['Maison Nala'],
        '04': ['Maison Nala', 'Onglerie Zaïa'],
      });
      for (final list in asked.values) {
        expect(names, containsAll(list));
      }
    });

    test("the frame that shows no name is known by its salon's address", () {
      // « Rendez-vous », with both buttons in view, has the salon's name
      // above the frame; « Le salon » shows its address (§19.11). So frame
      // 05 asks for Maison Nala's address, as shoot/salons.json has it, and
      // for no other salon's.
      final asked = {
        for (final s in screens)
          if (s['addresses'] != null)
            '${s['id']}': (s['addresses'] as List).cast<String>(),
      };
      final nala = six.singleWhere((s) => s['name'] == 'Maison Nala');
      expect(asked, {
        '05': [nala['address']],
      });
      expect(screens[4].containsKey('salons'), isFalse);
      // No other of the six shares it: the address tells the salon.
      expect(six.where((s) => s['address'] == nala['address']), hasLength(1));
    });

    test('a seeded or sample salon whose address would pass for a frame\'s '
        'own has its whole line refused', () {
      // The reader finds « Zone 4, Marcory » in « Zone 4, Marcory, Abidjan »
      // too: the address of a salon the development server seeds. A booking
      // there would pass for frame 05 (found by a second reading of the
      // rule, spec §19.11). So every such salon's whole line is refused.
      final seeds = server('lib/src/providers_repository.dart');
      const head = 'final List<Map<String, dynamic>> seedProviders = [';
      final start = seeds.indexOf(head);
      expect(start, isNonNegative);
      final list = seeds.substring(start, seeds.indexOf('\n];', start));
      final seeded = [
        for (final m in RegExp(
          r"^    'address': '([^']+)',$",
          multiLine: true,
        ).allMatches(list))
          m.group(1)!,
      ];
      expect(seeded, isNotEmpty, reason: 'no seeded address read');
      expect(
        seeded,
        hasLength(
          RegExp(r"^    'id': '", multiLine: true).allMatches(list).length,
        ),
        reason: 'an address for each seeded salon',
      );
      // And every address the app's sample data writes, a salon's or a
      // sample account's: a build with no server shows them.
      final mock = stripDartComments(
        File('lib/services/mock/mock_data.dart').readAsStringSync(),
      );
      final samples = [
        for (final m in RegExp(
          r"\baddress:\s*'((?:[^'\\]|\\.)*)'",
        ).allMatches(mock))
          m.group(1)!.replaceAll(r"\'", "'"),
      ];
      expect(samples, isNotEmpty, reason: 'no sample address read');
      // Each address written as a text is one this test read: another way
      // of writing it (double quotes, a raw string) is not skipped in
      // silence. An address handed over as a variable is not a sample.
      expect(
        samples,
        hasLength(RegExp(r'''\baddress:\s*r?["']''').allMatches(mock).length),
        reason: 'a sample address this test does not read',
      );
      final asked = [
        for (final s in screens)
          ...((s['addresses'] as List?) ?? const []).cast<String>(),
      ];
      expect(asked, isNotEmpty);
      final refused = [
        for (final l in ((never['lines'] as List?) ?? const []).cast<Map>())
          '${l['text']}',
      ];
      // Close to how check_frames.py reads: words, in order, without case
      // or the accents of French. Stricter than it on two points: a space
      // the reader dropped is not forgiven here, nor an accent of another
      // language. The addresses compared are this repository's own.
      String words(String s) {
        const from = 'àâäçéèêëîïôöùûü';
        const to = 'aaaceeeeiioouuu';
        var t = s.toLowerCase();
        for (var i = 0; i < from.length; i++) {
          t = t.replaceAll(from[i], to[i]);
        }
        return ' ${RegExp(r'[a-z0-9]+').allMatches(t).map((m) => m[0]).join(' ')} ';
      }

      bool readIn(String line, String wanted) =>
          words(line).contains(words(wanted));
      for (final address in [...seeded, ...samples]) {
        if (asked.any((a) => readIn(address, a))) {
          expect(
            refused,
            contains(address),
            reason:
                'a booking at the seeded or sample salon of « $address » '
                'would pass for the frame that asks for this address',
          );
        }
      }
      // And no line refused whole is in the address of one of the six.
      for (final s in six) {
        for (final line in refused) {
          expect(
            readIn('${s['address']}', line),
            isFalse,
            reason: '${s['name']} is at an address the reader refuses',
          );
        }
      }
    });

    test('have each a recorded picture for a cover, or are named as still '
        'without one', () {
      final missing = [
        for (final m in (manifest['missing'] as List).cast<Map>())
          '${m['cover_of']}',
      ];
      expect(
        [
          for (final s in six)
            if (s['cover'] == null) '${s['key']}',
        ],
        missing,
        reason: 'the salons without a cover are the ones photos.json names',
      );
      final byFile = {for (final p in pictures) '${p['file']}': p};
      expect(byFile, hasLength(pictures.length));
      for (final s in six.where((s) => s['cover'] != null)) {
        final picture = byFile[s['cover']];
        expect(picture, isNotNull, reason: '${s['name']}: ${s['cover']}');
        expect(picture!['cover_of'], s['key'], reason: '${s['name']}');
      }
      for (final p in pictures) {
        final file = '${p['file']}';
        expect(
          '${p['sha256']}',
          matches(RegExp(r'^[0-9a-f]{64}$')),
          reason: file,
        );
        expect('${p['shows']}'.trim(), isNotEmpty, reason: file);
        final photograph = [
          'author',
          'page',
          'page_says',
          'page_read',
        ].every((k) => '${p[k] ?? ''}'.isNotEmpty);
        final generated = [
          'tool',
          'prompt',
          'made',
        ].every((k) => '${p[k] ?? ''}'.isNotEmpty);
        expect(photograph || generated, isTrue, reason: '$file has no source');
        if ('${p['page'] ?? ''}'.contains('unsplash.com')) {
          expect('${p['page']}', startsWith('https://unsplash.com/photos/'));
          expect(p['page_says'], 'Free to use under the Unsplash License');
        }
        final owner = p['cover_of'];
        if (owner != null) {
          expect(
            six.where((s) => s['key'] == owner && s['cover'] == file),
            hasLength(1),
            reason:
                '$file is given to « $owner », and salons.json does not use it there',
          );
        }
      }
      // The pictures themselves stay out of the repository (§19.5).
      final kept = Directory(shoot)
          .listSync()
          .map((e) => e.path.split('/').last)
          .where((n) => !n.startsWith('__'))
          .toSet();
      expect(kept, {'salons.json', 'photos.json', 'seed.py'});
    });

    test('are written by a tool that speaks to this Mac only, through '
        'routes the server has', () {
      expect(constant('LOCAL', '(', ')'), ['127.0.0.1', '::1', 'localhost']);
      // The only listener it opens.
      expect(
        RegExp(
          r'ThreadingHTTPServer\(\(([^)]*)\)',
        ).allMatches(seedPy).map((m) => m.group(1)),
        ['"127.0.0.1", port'],
      );
      // The server's own sample salons, by their ids: all of them.
      final seeds = server('lib/src/providers_repository.dart');
      const head = 'final List<Map<String, dynamic>> seedProviders = [';
      final start = seeds.indexOf(head);
      expect(start, isNonNegative);
      final ids = RegExp(r"^    'id': '([^']+)',$", multiLine: true)
          .allMatches(seeds.substring(start, seeds.indexOf('\n];', start)))
          .map((m) => m.group(1)!)
          .toList();
      expect(ids, isNotEmpty);
      expect(constant('SAMPLES', '(', ')'), ids);

      // Every call the tool makes has its route file, and the file names
      // the verb.
      final calls = RegExp(
        r'api\.call\("(GET|POST|PUT|PATCH)", f?"(/[^"?]*)',
      ).allMatches(seedPy).toList();
      expect(
        calls.length,
        greaterThanOrEqualTo(18),
        reason: 'calls read in seed.py',
      );
      expect(
        RegExp(r'api\.call\(').allMatches(seedPy),
        hasLength(calls.length),
      );
      for (final call in calls) {
        final verb = call.group(1)!.toLowerCase();
        final path = call.group(2)!.replaceAll(RegExp(r'\{[^}]*\}'), '[id]');
        final file = [
          File('$backend/routes$path.dart'),
          File('$backend/routes$path/index.dart'),
        ].where((f) => f.existsSync()).toList();
        expect(file, hasLength(1), reason: '$verb $path has no route file');
        expect(
          stripDartComments(file.single.readAsStringSync()),
          contains('HttpMethod.$verb'),
          reason: '$path does not name $verb',
        );
      }
    });
  });
}
