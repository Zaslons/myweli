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
///    own, and every sample or seeded salon is on its list.
///
/// **What it cannot see, said plainly.** A picture: a label in the code may
/// not be in the capture, and a word on this list may be in it.
/// `check_frames.py` reads the composed images, by hand, on the day; the
/// owner's look is the last word. Whether a caption is TRUE beyond its labels.
/// Whether a salon in frame agreed.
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
      ];
      expect(
        (never['text'] as List).map((t) => (t as Map)['text']),
        containsAll(forbidden),
      );
    });

    test('is still what the app would show', () {
      final texts = (never['text'] as List).cast<Map<String, dynamic>>();
      // Those with no file are not the app's own words: a system prompt, a
      // map tile, a kind of text (« @ »).
      final sourced = texts.where((t) => t['file'] != null).toList();
      expect(sourced.length, greaterThanOrEqualTo(8));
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
      expect(book['always'], ['9:41']);
    });
  });
}
