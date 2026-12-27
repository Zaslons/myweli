import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/config/app_config.dart';
import 'package:myweli/core/constants/salon_categories.dart';

import '../support/client_labels.dart';
import '../support/fonts.dart';

/// docs/design/play-store-forms.md — what the owner (or Claude, in the browser
/// pane) types into the Play Console for MyWeli Pro (BACKLOG B0.10).
///
/// Four facts about that page that nothing checked (the fourth, §6, is what
/// the closed test's testers and salons are sent):
///
/// 1. **The listing fits Play's limits** — name 30, short description 80,
///    full description 4,000 characters (Play help, « Add product details »).
///    And the full description is the App Store's, word for word: the page
///    says so, and two stores telling two stories is how a claim drifts.
///    Decisions 74 and 79 (Apple's second refusal, 2026-11-03) edited the App
///    Store's text only, and this test admitted Play behind by those four
///    edits until the owner chose; decision 113 (2026-11-11) brought Play to
///    the App Store's text (docs/design/android-play-release.md §3.4).
///    Decision 121 (2026-11-12, built 2026-11-19) admits exactly one
///    difference: the Android app creates a salon's account, so Play's
///    sentence on who the app is for says so, and the App Store keeps the
///    sentence Apple approved (docs/design/pro-android-signup.md §9.2).
///    Decision 152 (2026-11-20) adds the same « POUR VOTRE MÉTIER » block to
///    both texts. Play searches the description, and the block must name
///    every salon category of `salon_categories.dart`, no more, no fewer.
///    **Decision 339 (2026-12-16) ends the word-for-word rule**: Play gets its
///    own text, rewritten for its search around « gestion de salon ». So the
///    test no longer compares the two stores; it reads what each claim stands
///    on: decision 121's sentence, the block, the keyword (in all three
///    fields, and at most three times in the description: Play's policy
///    forbids repeated keywords), no price and no way to pay (nothing is
///    bought in the app), the trial the server gives, and the Mobile Money
///    operators the app offers.
///    **And the sign-in instructions fit their field**, while still asking
///    reviewers to use the demo account and not to create a salon (R6: on
///    Android a reviewer could create a real production salon). No help page of
///    Google's states a limit; the console does — « 0/500 » under « Toute
///    autre information requise pour accéder à votre appli », 60 for the
///    set's name (read in the form on 2026-10-28). The first English draft
///    was over 1,000 characters and would have been cut or refused.
/// 2. **The sign-in steps quote labels the Pro app shows.** The 2026-09-24
///    audit found « Se connecter par e-mail » in this text, a label that
///    never existed. Every « … » in the numbered steps must be a string
///    literal of `pro_login_screen.dart`, comments stripped.
/// 3. **Every data type on the App Store label has its Play row.** The
///    2026-10-28 audit found « User ID » declared to Apple and missing from
///    Play. The iOS table (app-store-forms §7.1, §7.2) is read, each type
///    mapped to its Play name, and the Play table (§4) must carry it. A new
///    iOS type with no mapping fails here rather than being skipped.
/// 4. **What testers are told is what the code does** (§6.3–§6.5). A tester
///    who looks for a button that does not exist reports the app as broken,
///    and that report is what Google reads before production. Every « … » in
///    the four texts (the English guide for paid testers since 2026-11-19) is
///    a literal of the Pro sign-in, the invitation card or the Android
///    sign-up's fenced screens;
///    the Android version, the invitation's lifetime, the trial and the seats
///    are read from the files that set them; and every [placeholder] has a
///    line in §6.2 saying what replaces it.
///    **What it cannot see:** a literal in the file is not proof it is drawn.
///    `invitation_card.dart` also writes « Rejoindre » into the text it
///    measures, so renaming only the button left the guard green (a mutation
///    tried on 2026-10-28). It goes red once no literal holds the word.
/// 5. **The location declaration still describes the app** (§5.1, sent to
///    Google on 2026-12-22). Our own notes said the Pro app reads the position
///    « in one place »; it was two. So the files that read it are listed here:
///    a new one, a read in the background or a new target API level goes red,
///    and the declaration is then rewritten in the console.
///    **What it cannot see:** a plugin that adds a permission of its own. The
///    AAB's permissions are read before each upload
///    (docs/design/android-play-release.md §4, step 5).
///
/// **§8 is MyWeli, the client app** (B3, docs/design/consumer-store-packet.md
/// §9.2), and has its own group at the end: the same four kinds of fact, read
/// against the client's App Store packet (`app-store-forms-client.md`) and the
/// client's screens. It cannot see the console: the owner's entry is read back
/// by hand, as for Pro.
void main() {
  final play = File('../docs/design/play-store-forms.md').readAsStringSync();
  final ios = File('../docs/design/app-store-forms.md').readAsStringSync();
  final login = File(
    'lib/screens/provider/auth/pro_login_screen.dart',
  ).readAsStringSync();

  /// Section [n] of a doc: from « ## n · » to the next « ## ».
  String section(String doc, String heading) {
    final start = doc.indexOf(heading);
    expect(start, isNonNegative, reason: 'no « $heading »');
    final next = doc.indexOf('\n## ', start + heading.length);
    return doc.substring(start, next == -1 ? doc.length : next);
  }

  /// The code span on the line that starts with [label] (or the next line).
  String codeSpanAfter(String text, String label) {
    final at = text.indexOf(label);
    expect(at, isNonNegative, reason: 'no « $label »');
    final m = RegExp('`([^`]+)`').firstMatch(text.substring(at));
    expect(m, isNotNull, reason: 'no `…` after « $label »');
    return m!.group(1)!;
  }

  /// The first fenced `text` block after [anchor], without its final newline.
  String fencedAfter(String doc, String anchor) {
    final start = doc.indexOf(anchor);
    expect(start, isNonNegative, reason: 'no « $anchor »');
    const fence = '```text\n';
    final open = doc.indexOf(fence, start) + fence.length;
    final close = doc.indexOf('\n```', open);
    return doc.substring(open, close);
  }

  group('§1 — the Pro listing fits Play', () {
    String listing() => section(play, '## 1 · ');

    test('name ≤ 30, short description ≤ 80, full description ≤ 4,000 '
        'characters', () {
      final name = codeSpanAfter(listing(), "**Nom de l'app**");
      final short = codeSpanAfter(listing(), '**Description courte**');
      final full = fencedAfter(
        listing(),
        '**Description complète** (coller tel quel)',
      );
      // Anti-vacuity: the three were found, and are the texts, not stubs.
      expect(name, startsWith('MyWeli Pro'));
      expect(short.length, greaterThan(20));
      expect(full.length, greaterThan(500));

      // Dart's String.length counts UTF-16 units; every character here is
      // in the BMP, so it is the character count Play shows.
      expect(name.runes.length, lessThanOrEqualTo(30), reason: name);
      expect(short.runes.length, lessThanOrEqualTo(80), reason: short);
      expect(full.runes.length, lessThanOrEqualTo(4000));
    });

    // Decision 121's two sentences: the App Store's (Apple approved it; iOS
    // signs in only) and Play's (the Android app creates a salon's account).
    const appStoreSentence =
        'MyWeli Pro s’adresse aux salons qui ont déjà un compte MyWeli et '
        'à leur équipe.';
    const playSentence =
        'MyWeli Pro s’adresse aux salons et à leur équipe : créez le compte '
        'de votre salon dans l’application, ou rejoignez l’équipe qui vous '
        'invite.';
    String full() =>
        fencedAfter(listing(), '**Description complète** (coller tel quel)');
    String short() => codeSpanAfter(listing(), '**Description courte**');

    test('each store keeps its decision-121 sentence, once (decision 339: '
        'the texts are no longer the same)', () {
      final appStore = fencedAfter(section(ios, '## 4 · '), '**Description**');
      expect(appStore, isNotEmpty, reason: 'anti-vacuity: the App Store text');
      expect(appStore.split(appStoreSentence), hasLength(2));
      expect(
        full().split(playSentence),
        hasLength(2),
        reason: 'Play\'s text says who the Android app is for, once',
      );
      expect(full(), isNot(contains(appStoreSentence)));
    });

    test('« gestion de salon » is in the name, the short description and the '
        'description, at most three times there (decision 339)', () {
      int count(String s) =>
          'gestion de salon'.allMatches(s.toLowerCase()).length;
      final name = codeSpanAfter(listing(), "**Nom de l'app**");
      expect(count(name), 1, reason: name);
      expect(count(short()), 1, reason: short());
      expect(
        count(full()),
        inInclusiveRange(1, 3),
        reason: 'Play\'s metadata policy forbids repeated keywords',
      );
    });

    test('no price and no way to pay: nothing is bought in the app '
        '(decision 339; the owner chose « No prices »)', () {
      for (final text in [short(), full()]) {
        expect(text, isNot(matches(RegExp(r'\d[\d\s]*FCFA'))), reason: text);
        expect(text, isNot(contains('/mois')));
        expect(text.toLowerCase(), isNot(contains('whatsapp')));
        expect(text.toLowerCase(), isNot(contains('nous contacter')));
      }
      expect(full(), contains('Aucun achat dans l’app'));
    });

    test('the trial in the listing is the trial the server gives', () {
      final sub = File(
        '../backend/lib/src/subscription/subscription.dart',
      ).readAsStringSync();
      final days = RegExp(r'kProTrialDays = (\d+);').firstMatch(sub);
      expect(days, isNotNull, reason: 'no kProTrialDays');
      final promised = RegExp(
        r'(\d+) jours d’essai gratuit',
      ).firstMatch(full());
      expect(promised, isNotNull, reason: 'the listing names no trial');
      expect(promised!.group(1), days!.group(1));
    });

    test('the Mobile Money operators named are the ones the app offers in '
        'Côte d\'Ivoire, no more, no fewer', () {
      final seed = File(
        '../backend/lib/src/localities/localities_repository.dart',
      ).readAsStringSync();
      final offered = {
        for (final m in RegExp(
          r"MomoOperator\(\s*countryCode: 'CI',[^)]*?label: '([^']+)'",
        ).allMatches(seed))
          m.group(1)!,
      };
      expect(offered, hasLength(greaterThan(1)), reason: 'anti-vacuity');
      final line = full()
          .split('\n')
          .singleWhere((l) => l.contains('compte Mobile Money'));
      final named = line
          .substring(line.indexOf('Mobile Money') + 'Mobile Money'.length)
          .replaceAll(RegExp(r'^[\s:]+|\.$'), '')
          .split(RegExp(r', | ou '))
          .toSet();
      expect(named, offered, reason: line);
    });

    test('no Markdown in what is pasted — Play shows it literally', () {
      final full = fencedAfter(
        listing(),
        '**Description complète** (coller tel quel)',
      );
      expect(full, isNot(contains('**')));
      expect(full, isNot(contains('> ')));
    });

    test('the « POUR VOTRE MÉTIER » block names every salon category of the '
        'app, on both stores (decision 152)', () {
      // The word that names each category key in the block. Play searches
      // the description, so the block is how a trade finds the app; it must
      // not promise a trade the app has dropped, nor miss one it has added.
      // A key added to or removed from salon_categories.dart turns this red
      // until the block, and this map, follow.
      const words = {
        'salon': 'coiffure',
        'barber': 'barbiers',
        'spa': 'spas',
        'nails': 'onglerie',
        'massage': 'massage',
      };
      // Comments removed: a category left in a comment is not offered.
      final code = File('lib/core/constants/salon_categories.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
          .split('\n')
          .map((l) => l.replaceFirst(RegExp(r'(^|\s)//.*$'), ''))
          .join('\n');
      final keys = {
        for (final m in RegExp(r"key:\s*'([a-z]+)'").allMatches(code))
          m.group(1)!,
      };
      expect(keys, isNotEmpty, reason: 'anti-vacuity: no category read');
      expect(
        keys,
        words.keys.toSet(),
        reason:
            'salon_categories.dart and the listing disagree — name the '
            'trade in the « POUR VOTRE MÉTIER » block of both descriptions '
            '(play-store-forms §1, app-store-forms §4), then in this map',
      );

      /// The block's text: from its heading to the next blank line.
      String block(String description) {
        const heading = 'POUR VOTRE MÉTIER\n';
        final at = description.indexOf(heading);
        expect(at, isNonNegative, reason: 'no « POUR VOTRE MÉTIER » block');
        final end = description.indexOf('\n\n', at);
        return description
            .substring(at + heading.length, end == -1 ? null : end)
            .toLowerCase();
      }

      final stores = {
        'Play': fencedAfter(
          listing(),
          '**Description complète** (coller tel quel)',
        ),
        'App Store': fencedAfter(section(ios, '## 4 · '), '**Description**'),
      };
      for (final MapEntry(key: store, value: description) in stores.entries) {
        final text = block(description);
        for (final MapEntry(key: category, value: word) in words.entries) {
          expect(
            text,
            contains(word),
            reason: '$store: the block does not name « $word » ($category)',
          );
        }
      }
    });
  });

  group('§2 — the sign-in steps quote the Pro app', () {
    /// The blockquote under the paste-ready anchor, line by line.
    List<String> instructions() {
      const anchor = '**Instructions supplémentaires** (coller tel quel';
      final lines = play.substring(play.indexOf(anchor)).split('\n').skip(1);
      final quoted = <String>[];
      for (final line in lines) {
        if (line.startsWith('>')) {
          quoted.add(line.substring(1).trim());
        } else if (quoted.isNotEmpty) {
          break;
        }
      }
      return quoted;
    }

    /// The Pro sign-in screen's string literals, comments removed — a label
    /// that survives only in a comment is not on screen.
    Set<String> literals() {
      final code = login
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
          .split('\n')
          .map((l) => l.replaceFirst(RegExp(r'(^|\s)//.*$'), ''))
          .join('\n');
      return {
        for (final m in RegExp(r"'([^'\\]*)'").allMatches(code)) m.group(1)!,
      };
    }

    test('every « label » in the numbered steps is a literal of '
        'pro_login_screen.dart', () {
      final steps = instructions().where((l) => RegExp(r'^\d+\. ').hasMatch(l));
      expect(steps, hasLength(3), reason: 'the three numbered steps');
      final labels = [
        for (final s in steps)
          for (final m in RegExp('« ([^»]+) »').allMatches(s)) m.group(1)!,
      ];
      // Anti-vacuity: Espace Pro, Votre e-mail, Continuer avec e-mail,
      // Code à 6 chiffres, Se connecter.
      expect(labels, hasLength(5), reason: labels.join(' | '));
      final onScreen = literals();
      for (final label in labels) {
        expect(
          onScreen,
          contains(label),
          reason:
              '« $label » is quoted to Google and is not on the Pro '
              'sign-in screen',
        );
      }
    });

    test('the instructions fit the console: 500 characters, newlines '
        'included; the set\'s name 60', () {
      final pasted = instructions().join('\n');
      expect(pasted.length, greaterThan(200), reason: 'anti-vacuity');
      expect(
        pasted.runes.length,
        lessThanOrEqualTo(500),
        reason: '${pasted.runes.length} characters for a 500-character field',
      );
      final name = codeSpanAfter(section(play, '## 2 · '), '**Nom** de');
      expect(name.runes.length, inInclusiveRange(1, 60), reason: name);
    });

    test('reviewers are asked to use the demo account and not to create a '
        'salon (R6)', () {
      expect(
        instructions().first,
        startsWith('Please use this demo account; do not create a salon.'),
        reason:
            'on Android a reviewer can create a real salon in production; '
            'the first line asks them not to',
      );
    });

    test('the username typed in the steps is the one in the form', () {
      final user = codeSpanAfter(
        section(play, '## 2 · '),
        "**Nom d'utilisateur**",
      );
      expect(user, 'revue@myweli.test');
      expect(instructions().join(' '), contains(user));
    });
  });

  group('§4 — every App Store data type has its Play row', () {
    /// Apple's type → Play's type, as named in the French Play Console.
    const toPlay = {
      'Name': 'Nom',
      'Email Address': 'Adresse e-mail',
      'Phone Number': 'Numéro de téléphone',
      'Physical Address': 'Adresse',
      'Precise Location': 'Position exacte',
      'Other Financial Info': 'Autres infos financières',
      'Photos or Videos': 'Photos',
      'Other User Content': 'Autre contenu généré par l’utilisateur',
      'User ID': 'ID utilisateur',
      'Device ID': 'Appareil ou autres ID',
      'Other Data Types': 'Autres infos',
      'Crash Data': 'Journaux de plantage',
      'Performance Data': 'Diagnostics',
    };

    /// The bold type in each row of the iOS label tables (§7.1, §7.2).
    List<String> iosTypes() {
      final label = section(ios, '## 7 · ');
      return [
        for (final m in RegExp(
          r'^\| [^|]+ \| \*\*([^*]+)\*\* \|',
          multiLine: true,
        ).allMatches(label))
          m.group(1)!,
      ];
    }

    /// The bold Play type in each row of the Pro table (§4).
    Set<String> playTypes() {
      final safety = section(play, '## 4 · ');
      return {
        for (final m in RegExp(
          r'^\| [^|]*→ \*\*([^*]+)\*\* \|',
          multiLine: true,
        ).allMatches(safety))
          m.group(1)!.replaceAll("'", '’'),
      };
    }

    // B0.24 (2026-11-30, decisions 153 and 157): the row's two « 90 » are
    // the backend's retention, true only while production purges for real.
    // Red if the constant moves without the row, if production goes back to
    // `rehearse` or `off`, or if « sans durée fixée » comes back.
    test('the search-history row states the purge\'s retention (B0.24)', () {
      final days =
          RegExp(
                r'const Duration kSalonPurgeRetention = Duration\(days: (\d+)\);',
              )
              .firstMatch(
                File(
                  '../backend/lib/src/maintenance/salon_purge_repository.dart',
                ).readAsStringSync().replaceAll(
                  RegExp(r'^\s*//.*$', multiLine: true),
                  '',
                ),
              )
              ?.group(1);
      expect(days, isNotNull, reason: 'kSalonPurgeRetention not found');
      final yaml = File(
        '../infra/gcp/service.yaml',
      ).readAsStringSync().replaceAll(RegExp(r'^\s*#.*$', multiLine: true), '');
      expect(
        RegExp(
          r"- name: SALON_PURGE_MODE\n\s*value: '?([a-z]+)'?",
        ).firstMatch(yaml)?.group(1),
        'execute',
        reason: 'production SALON_PURGE_MODE (infra/gcp/service.yaml)',
      );
      final row = section(play, '## 4 · ')
          .split('\n')
          .where((l) => l.contains('→ **Historique des recherches'))
          .toList();
      expect(row, hasLength(1));
      expect(
        row.single,
        contains(
          '**effacé au bout de $days jours** dans le journal, qui est '
          'supprimé avec le salon $days jours après la suppression du compte '
          'de son propriétaire',
        ),
      );
      expect(row.single, isNot(contains('sans durée fixée')));
    });

    test('the iOS label is read (13 types, 2026-10-28)', () {
      expect(iosTypes(), hasLength(13), reason: iosTypes().join(' | '));
    });

    test('each iOS type maps to a Play type the table declares', () {
      final declared = playTypes();
      expect(declared, isNotEmpty);
      for (final type in iosTypes()) {
        expect(
          toPlay.keys,
          contains(type),
          reason:
              'a new type on the App Store label, « $type », has no '
              'Play mapping here — add it, then the Play row',
        );
        expect(
          declared,
          contains(toPlay[type]),
          reason:
              '« $type » is declared to Apple; its Play counterpart '
              '« ${toPlay[type]} » is missing from play-store-forms §4',
        );
      }
    });
  });

  group('§5.1 — the location declaration is what the Pro app does', () {
    late final String text;
    setUpAll(() => text = fencedAfter(play, '### 5.1 '));

    /// Every Dart file of the app, comments stripped, by its path.
    final code = {
      for (final f
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')))
        f.path: f.readAsStringSync().replaceAll(
          RegExp(r'^\s*//.*$', multiLine: true),
          '',
        ),
    };
    const seam = 'lib/core/location/location_access.dart';
    const profile =
        'lib/screens/provider/profile/pro_salon_profile_screen.dart';
    const communes = 'lib/widgets/common/commune_picker_sheet.dart';
    const clientMap = 'lib/screens/map/map_screen.dart';

    test('it fits the field, and its count is the real one', () {
      expect(text.length, lessThanOrEqualTo(4000));
      expect(
        section(play, '## 5 · '),
        contains('En anglais, 1 215 caractères'),
      );
      expect(text, hasLength(1215));
    });

    test('the files that read the position are the ones it speaks for', () {
      expect(
        [
          for (final MapEntry(:key, :value) in code.entries)
            if (value.contains('LocationAccess') ||
                value.contains('package:geolocator/'))
              key,
        ],
        unorderedEquals([seam, profile, communes, clientMap]),
        reason:
            'a new reader of the position: if MyWeli Pro shows it, the '
            'declaration on Play no longer tells the whole truth — rewrite '
            'play-store-forms §5.1, then the console, on the owner\'s yes',
      );
      // The client's map is not in MyWeli Pro.
      expect(
        [
          for (final MapEntry(:key, :value) in code.entries)
            if (value.contains('map/map_screen.dart')) key,
        ],
        ['lib/core/router/app_router.dart'],
      );
    });

    test('each button and screen it quotes is a label of its own file', () {
      final where = {
        'Utiliser ma position': profile,
        'Profil du salon': profile,
        'Près de moi': communes,
      };
      expect(
        RegExp('"([^"]+)"').allMatches(text).map((m) => m.group(1)).toSet(),
        where.keys.toSet(),
      );
      for (final MapEntry(key: label, value: path) in where.entries) {
        expect(code[path], contains("'$label'"), reason: '« $label », $path');
      }
    });

    test('« never reads location in the background »: no permission, no '
        'stream', () {
      expect(text, contains('never reads location in the background'));
      final manifests = [
        for (final dir in Directory(
          'android/app/src',
        ).listSync().whereType<Directory>())
          if (File('${dir.path}/AndroidManifest.xml').existsSync())
            File('${dir.path}/AndroidManifest.xml')
                .readAsStringSync()
                .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ''),
      ];
      expect(manifests.length, greaterThanOrEqualTo(2));
      for (final m in manifests) {
        expect(m, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
        expect(m, isNot(contains('FOREGROUND_SERVICE_LOCATION')));
      }
      for (final MapEntry(:key, :value) in code.entries) {
        expect(value, isNot(contains('getPositionStream')), reason: key);
      }
    });

    test('the API level it names is the one the app targets: from 37, '
        'Android\'s location button applies', () {
      expect(
        File('android/app/build.gradle.kts').readAsStringSync(),
        contains('targetSdk = flutter.targetSdkVersion'),
      );
      final flutter = File(
        '${flutterRoot()}/packages/flutter_tools/gradle/src/main/kotlin/'
        'FlutterExtension.kt',
      ).readAsStringSync();
      final target = RegExp(
        r'^\s*val targetSdkVersion: Int = (\d+)',
        multiLine: true,
      ).firstMatch(flutter);
      expect(target, isNotNull, reason: 'Flutter moved its default target');
      expect(
        RegExp(r'\(API level (\d+)\)').firstMatch(text)?.group(1),
        target!.group(1),
      );
    });
  });

  group('§6 — what testers and salons are told is what the code does', () {
    /// The four texts sent as they are (§6.3, §6.4, §6.5 in French and, for
    /// the paid testers of decision 117, in English).
    const anchors = [
      '**Message aux salons** (coller tel quel)',
      '**Message aux proches** (coller tel quel)',
      '**Guide du testeur** (coller tel quel)',
      '**Guide du testeur, en anglais** (coller tel quel)',
    ];
    String closedTest() => section(play, '## 6 · ');
    String guide() => fencedAfter(closedTest(), anchors[2]);
    String englishGuide() => fencedAfter(closedTest(), anchors[3]);
    String salons() => fencedAfter(closedTest(), anchors[0]);
    String checklist() {
      final s = closedTest();
      final start = s.indexOf('### 6.2');
      expect(start, isNonNegative, reason: 'no §6.2');
      return s.substring(start, s.indexOf('### 6.3', start));
    }

    /// The string literals of the screens a tester goes through — the Pro
    /// sign-in, the invitation card it shows, and every fenced file of the
    /// Android sign-up (`lib/screens/provider/android/`) — comments removed.
    /// A quoted « Demander la mise en ligne » also reads the file that holds
    /// it since B0.18 (pro-android-signup.md §8, P12).
    Set<String> onScreen({bool goLive = false}) {
      final fenced = Directory('lib/screens/provider/android')
          .listSync()
          .whereType<File>()
          .map((f) => f.path)
          .where((p) => p.endsWith('.dart'))
          .toList();
      expect(fenced, isNotEmpty, reason: 'anti-vacuity: the fenced files');
      final out = <String>{};
      for (final path in [
        'lib/screens/provider/auth/pro_login_screen.dart',
        'lib/widgets/team/invitation_card.dart',
        ...fenced,
        if (goLive) 'lib/core/constants/salon_validation_copy.dart',
      ]) {
        final code = File(path)
            .readAsStringSync()
            .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
            .split('\n')
            .map((l) => l.replaceFirst(RegExp(r'(^|\s)//.*$'), ''))
            .join('\n');
        out.addAll([
          for (final m in RegExp(r"'([^'\\]*)'").allMatches(code)) m.group(1)!,
        ]);
      }
      return out;
    }

    /// The first number captured by [pattern] in [text].
    int numberIn(String text, RegExp pattern, String what) {
      final m = pattern.firstMatch(text);
      expect(m, isNotNull, reason: 'no $what');
      return int.parse(m!.group(1)!);
    }

    test('every « label » in the texts sent is on the screen it names', () {
      final labels = [
        for (final a in anchors)
          for (final m in RegExp(
            '« ([^»]+) »',
          ).allMatches(fencedAfter(closedTest(), a)))
            m.group(1)!,
      ];
      // Anti-vacuity: the guides name the sign-in's labels, the sign-up's
      // (« Pas encore de compte ? », « Créer le compte de mon salon »,
      // « Votre salon », « Téléphone du salon », « Créer mon compte »),
      // « Rejoindre » and « Renvoyer le code ».
      expect(
        labels.toSet(),
        hasLength(greaterThanOrEqualTo(12)),
        reason: labels.join(' | '),
      );
      final screens = onScreen(
        goLive: labels.contains('Demander la mise en ligne'),
      );
      for (final label in labels) {
        expect(
          screens,
          contains(label),
          reason:
              '« $label » is sent to testers and is on no screen of the Pro '
              'sign-in or the invitation card',
        );
      }
    });

    test('both guides tell a salon to create its account in the app '
        '(decision 116)', () {
      for (final g in [guide(), englishGuide()]) {
        expect(g, contains('« Créer le compte de mon salon »'));
        expect(g, contains('« Créer mon compte »'));
      }
    });

    test('the English guide asks paid testers for the « TEST » prefix, '
        'how their salons are recognised at validation', () {
      expect(englishGuide(), contains("Start the salon's name with TEST"));
    });

    test('the Android version in the guide is the app\'s minimum', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      final api = numberIn(
        gradle,
        RegExp(r'minSdk = maxOf\((\d+),'),
        'minSdk floor in build.gradle.kts',
      );
      // API level → the Android version a tester knows.
      const android = {24: 7, 25: 7, 26: 8, 27: 8, 28: 9, 29: 10, 30: 11};
      expect(
        android.keys,
        contains(api),
        reason: 'minSdk $api has no Android version here — add it',
      );
      final said = numberIn(
        guide(),
        RegExp(r'Android \(version (\d+) ou plus récente\)'),
        'Android version in the guide',
      );
      expect(
        said,
        android[api],
        reason: 'minSdk $api is Android ${android[api]}',
      );
      final saidEn = numberIn(
        englishGuide(),
        RegExp(r'Android phone \(version (\d+) or later\)'),
        'Android version in the English guide',
      );
      expect(
        saidEn,
        android[api],
        reason: 'minSdk $api is Android ${android[api]}',
      );
    });

    test('the invitation lasts as long as the guide says', () {
      final team = File(
        '../backend/lib/src/access/team_service.dart',
      ).readAsStringSync();
      final days = numberIn(
        team,
        RegExp(r'invitationValidity = Duration\(days: (\d+)\)'),
        'TeamService.invitationValidity',
      );
      expect(
        numberIn(guide(), RegExp(r'valable (\d+) jours'), 'validity'),
        days,
      );
      expect(
        numberIn(
          checklist(),
          RegExp(r'expire au bout de (\d+) jours'),
          'expiry',
        ),
        days,
      );
    });

    test('the trial promised to salons is the trial the server gives', () {
      final sub = File(
        '../backend/lib/src/subscription/subscription.dart',
      ).readAsStringSync();
      final days = numberIn(
        sub,
        RegExp(r'kProTrialDays = (\d+);'),
        'kProTrialDays',
      );
      expect(
        numberIn(salons(), RegExp(r"les (\d+) jours d'essai gratuit"), 'trial'),
        days,
      );
    });

    test('the test salon\'s seats are the Business offer\'s', () {
      final svc = File(
        '../backend/lib/src/subscription/salon_subscription_service.dart',
      ).readAsStringSync();
      final seats = numberIn(
        svc,
        RegExp(r"'business': (\d+),"),
        "tierSeats['business']",
      );
      final text = checklist();
      expect(
        numberIn(text, RegExp(r'(\d+) places, vous compris'), 'seats'),
        seats,
      );
      // The owner holds one of them (`used` counts every active row).
      expect(
        numberIn(text, RegExp(r'donc (\d+) invités au plus'), 'invitees'),
        seats - 1,
      );
    });

    test('every [placeholder] in the guide is one §6.2 says how to fill', () {
      final placeholders = {
        for (final a in anchors)
          for (final m in RegExp(
            r'\[[A-ZÉ ]+\]',
          ).allMatches(fencedAfter(closedTest(), a)))
            m.group(0)!,
      };
      expect(placeholders, isNotEmpty, reason: 'anti-vacuity');
      for (final p in placeholders) {
        expect(
          checklist(),
          contains('`$p`'),
          reason: '$p reaches a tester and §6.2 never says what replaces it',
        );
      }
    });
  });

  group('§8 — MyWeli, the client app', () {
    final client = File(
      '../docs/design/app-store-forms-client.md',
    ).readAsStringSync();
    String packet() => section(play, '## 8 · ');

    /// « ### 8.n … », up to the next one.
    String part(int n) {
      final s = packet();
      final start = s.indexOf('\n### 8.$n ');
      expect(start, isNonNegative, reason: 'no §8.$n');
      final next = s.indexOf('\n### ', start + 5);
      return s.substring(start, next == -1 ? s.length : next);
    }

    String fullDescription() =>
        fencedAfter(part(1), '**Description complète de MyWeli**');
    String instructions() =>
        fencedAfter(part(2), '**Instructions de connexion de MyWeli**');

    test('the listing fits Play, and its counts are the real ones', () {
      final name = codeSpanAfter(part(1), "**Nom de l'app**");
      final short = codeSpanAfter(part(1), '**Description courte**');
      final full = fullDescription();
      expect(name, startsWith('MyWeli — '));
      expect(name.runes.length, lessThanOrEqualTo(30));
      expect(short.runes.length, lessThanOrEqualTo(80));
      expect(full.runes.length, lessThanOrEqualTo(4000));
      expect(part(1), contains('(${name.runes.length} caractères sur 30)'));
      expect(part(1), contains('(${short.runes.length} caractères sur 80)'));
      expect(part(1), contains('\n(${full.runes.length} caractères.)\n'));
    });

    test('the full description is the App Store one, word for word '
        '(decision 113)', () {
      final appStore = fencedAfter(
        client,
        '**Description** (coller telle quelle',
      );
      expect(appStore.length, greaterThan(500), reason: 'anti-vacuity');
      expect(fullDescription(), appStore);
    });

    test('the short description names the app\'s trades, and the city', () {
      final trades = discoveryCategories
          .map((c) => c.chipLabel.toLowerCase())
          .join(', ');
      expect(
        codeSpanAfter(part(1), '**Description courte**').toLowerCase(),
        allOf(startsWith('$trades : '), endsWith(' à abidjan.')),
        reason: 'salon_categories.dart changed: the short description follows',
      );
    });

    test('the sign-in instructions fit, and quote labels the app shows', () {
      final text = instructions();
      expect(text.runes.length, inInclusiveRange(200, 500));
      expect(
        part(2).replaceAll('\n', ' '),
        contains('; ${text.runes.length} caractères sur 500)'),
      );
      // No salon is named, as in Apple's notes since 2026-12-27 (it replaces
      // decision 302's blank): nothing is left to fill in, and the reviewer is
      // told that the salons are real before being told how to book.
      expect(
        RegExp(r'<[^>]*>|\[[^\]]*\]').allMatches(text),
        isEmpty,
        reason: 'pasted as it is: no blank',
      );
      expect(
        text,
        contains(
          'The salons are real businesses: a booking sends them a real '
          'request. If you book, pick a later day, at 9:00 or after, then '
          'cancel it.',
        ),
      );
      expect(text, isNot(contains('\n')), reason: 'one paragraph, as pasted');
      final name = codeSpanAfter(part(2), '**Nom** de l');
      expect(name.runes.length, inInclusiveRange(1, 60));

      expect(expectClientLabels(text), {
        'Accueil',
        'Se connecter',
        'Votre e-mail',
        'Continuer avec e-mail',
        'Code à 6 chiffres',
      });
    });

    /// Decision 467, the opposite of Pro's (57): a robot taps at random, and
    /// this app only has real salons to book.
    test('Google\'s robots are refused the reviewer\'s account', () {
      expect(
        part(2),
        contains("**Les robots de Google n'ont pas ce compte** (décision 467"),
      );
    });

    // --- the images (§8.1, docs/design/client-android-play-release.md §3) ---

    /// The rows of the alt-text table: the file, then its text.
    Map<String, String> altTexts() => {
      for (final m in RegExp(
        r'^\| `([^`]+\.png)` \| ([^|]+) \|$',
        multiLine: true,
      ).allMatches(part(1)))
        m.group(1)!: m.group(2)!,
    };

    /// What `play.py` draws on the client app's banner, title first.
    List<String> bannerTexts() {
      final tool = File(
        '../tool/app_store_screenshots/play.py',
      ).readAsStringSync();
      final app = tool.substring(tool.indexOf('    "client": App('));
      final title = RegExp(r'title="([^"]+)"').firstMatch(app)!.group(1)!;
      final lines = RegExp(r'subline=\[([^\]]+)\]').firstMatch(app)!.group(1)!;
      return [
        title,
        RegExp('"([^"]+)"').allMatches(lines).map((m) => m.group(1)).join(' '),
      ];
    }

    test('every image has an alt text Play takes: 140 characters', () {
      final screens =
          jsonDecode(
                File(
                  '../tool/app_store_screenshots/screens-client.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final prefix = screens['prefix'] as String;
      final frames = [
        for (final s
            in (screens['screens'] as List).cast<Map<String, dynamic>>())
          '$prefix-${s['id']}-${s['name']}.png',
      ];
      expect(frames, hasLength(inInclusiveRange(4, 8)), reason: 'Play takes 8');
      // In the order they are uploaded.
      expect(altTexts().keys, ['feature-graphic-1024x500.png', ...frames]);
      for (final e in altTexts().entries) {
        expect(
          e.value.runes.length,
          inInclusiveRange(30, 140),
          reason: '${e.key}: ${e.value.runes.length} characters',
        );
      }
    });

    test('the banner the page describes is the one the tool draws', () {
      final [title, subline] = bannerTexts();
      expect(title, 'MyWeli');
      expect(part(1), contains('« $title », « $subline »'));
      expect(
        altTexts()['feature-graphic-1024x500.png'],
        startsWith('$title. $subline '),
      );
    });

    // --- the testers' guides (§8.6) -----------------------------------------

    final guides = {
      'French': '**Guide du testeur de MyWeli** (coller tel quel)',
      'English': '**Guide du testeur de MyWeli, en anglais** (coller tel quel',
    };

    test('the guides quote labels the app shows, on the way they give', () {
      final french = expectClientLabels(
        fencedAfter(part(6), guides['French']!),
        more: testerLabels,
      );
      final english = expectClientLabels(
        fencedAfter(part(6), guides['English']!),
        more: testerLabels,
      );
      const way = [
        'Accueil',
        'Se connecter',
        'Continuer avec Google',
        'Votre e-mail',
        'Continuer avec e-mail',
        'Modifier le profil',
        'Nom',
        'Enregistrer',
        'Réserver',
        'Confirmer',
        'Confirmer la réservation',
        'Rendez-vous',
        'Annuler le rendez-vous',
      ];
      expect(french, way.toSet());
      expect(english, {...way, 'Acompte'});
    });

    test('the guides protect the real salon (decision 466)', () {
      final fr = fencedAfter(part(6), guides['French']!);
      final en = fencedAfter(part(6), guides['English']!);
      // Said before the first step, not after the tester has booked.
      for (final (text, warning) in [
        (fr, 'ATTENTION : LES SALONS SONT RÉELS.'),
        (en, 'IMPORTANT: THE SALONS ARE REAL.'),
      ]) {
        expect(text, contains(warning));
        expect(text.indexOf(warning), lessThan(text.indexOf('\n1. ')));
      }
      for (final said in [
        'écrivez TEST devant votre nom',
        'faites UNE réservation',
        'un autre jour qu\'aujourd\'hui',
        'Ensuite, annulez-la',
        'N\'appelez pas le salon et ne lui écrivez pas.',
        'ne payez rien',
      ]) {
        expect(fr, contains(said));
      }
      for (final said in [
        'write TEST in front of your name',
        'make ONE booking',
        'on a later day, not today',
        'Then cancel it',
        'Do not call or message the salon.',
        'pay nothing',
      ]) {
        expect(en, contains(said));
      }
    });

    test('the guides name the app\'s oldest Android, and fill every blank', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      final api = RegExp(
        r'minSdk = maxOf\((\d+),',
      ).firstMatch(gradle)?.group(1);
      expect(api, '24', reason: 'API 24 is Android 7: the guides say 7');
      final fr = fencedAfter(part(6), guides['French']!);
      final en = fencedAfter(part(6), guides['English']!);
      expect(fr, contains('Android (version 7 ou plus récente)'));
      expect(en, contains('Android phone (version 7 or later)'));

      Set<String> blanks(String s) => {
        for (final m in RegExp(r'\[[A-ZÉ ]+\]').allMatches(s)) m.group(0)!,
      };
      expect(blanks(fr), {'[LIEN DU GROUPE]', '[LIEN DU TEST]'});
      expect(blanks(en), {'[LIEN DU TEST]'});
      for (final b in blanks(fr)) {
        expect(part(6), contains('- `$b` : '), reason: 'what replaces $b');
      }
      // Pro's test link, sent to MyWeli's testers, would install the wrong app.
      expect(
        part(6),
        contains('`https://play.google.com/apps/testing/com.myweli.app`'),
      );
    });

    test('the account is the App Store packet\'s; its code is nowhere', () {
      final user = codeSpanAfter(part(2), "**Nom d'utilisateur**");
      expect(user, 'revue.client@myweli.test');
      expect(client, contains("| **Nom d'utilisateur** | `$user` |"));
      expect(packet(), isNot(contains(RegExp(r'(?<!\d)\d{6}(?!\d)'))));
    });

    /// Apple's type → Play's type, as named in the French Play Console.
    const toPlay = {
      'Name': 'Nom',
      'Email Address': 'Adresse e-mail',
      'Phone Number': 'Numéro de téléphone',
      'Other Financial Info': 'Autres infos financières',
      'Photos or Videos': 'Photos',
      'Other User Content': 'Autre contenu généré par l’utilisateur',
      'User ID': 'ID utilisateur',
      'Device ID': 'Appareil ou autres ID',
      'Purchase History': 'Historique des achats',
      'Coarse Location': 'Position approximative',
      'Search History': 'Historique des recherches via une appli',
      'Product Interaction': 'Interactions avec l’appli',
      'Other Usage Data': 'Autres actions',
      'Crash Data': 'Journaux de plantage',
      'Performance Data': 'Diagnostics',
      'Other Diagnostic Data': 'Diagnostics',
    };

    /// Declared to Apple with no row of its own at Google; §8.4 says where its
    /// parts are, and what is the iPhone's alone (Google's sign-in library).
    const noRowOfItsOwn = {'Other Data Types'};

    /// The rows of §8.4: the type, then « Obligatoire ? » and the purposes.
    Map<String, ({String required, String purposes})> rows() => {
      for (final m in RegExp(
        r'^\| [^|]*→ \*\*([^*]+)\*\* \| ([^|]+) \| ([^|]+) \|',
        multiLine: true,
      ).allMatches(part(4)))
        m.group(1)!.replaceAll("'", '’'): (
          required: m.group(2)!,
          purposes: m.group(3)!.replaceAll('**', ''),
        ),
    };

    test('the App Store label and Play\'s form say the same, both ways', () {
      final apple = [
        for (final m in RegExp(
          r'^\| [^|]+ \| \*\*([^*]+)\*\* \| Oui \|',
          multiLine: true,
        ).allMatches(section(client, '## 5 · ')))
          m.group(1)!,
      ];
      expect(apple, hasLength(17), reason: apple.join(' | '));
      expect(apple, unorderedEquals([...toPlay.keys, ...noRowOfItsOwn]));
      expect(rows().keys, unorderedEquals(toPlay.values.toSet()));
      for (final type in noRowOfItsOwn) {
        expect(part(4), contains('« $type »'), reason: 'and §8.4 says why');
      }
    });

    test('what is required, and why each is collected', () {
      const app = 'Fonctionnalités de l\'appli';
      const account = '$app · Gestion du compte';
      const fraud = 'Prévention des fraudes, sécurité et conformité';
      final r = rows();
      expect(
        {for (final e in r.entries) e.key: e.value.required},
        {
          'Nom': 'Obligatoire',
          'Adresse e-mail': 'Obligatoire',
          'ID utilisateur': 'Obligatoire',
          'Numéro de téléphone': 'Obligatoire',
          'Historique des achats': 'Obligatoire',
          'Autres infos financières': 'Facultatif',
          'Position approximative': 'Facultatif',
          'Photos': 'Facultatif',
          'Historique des recherches via une appli': 'Facultatif',
          'Interactions avec l’appli': 'Obligatoire',
          'Autres actions': 'Facultatif',
          'Autre contenu généré par l’utilisateur': 'Facultatif',
          'Journaux de plantage': 'Obligatoire',
          'Diagnostics': 'Obligatoire',
          'Appareil ou autres ID': 'Obligatoire',
        },
      );
      for (final e in r.entries) {
        expect(e.value.purposes, switch (e.key) {
          'Nom' ||
          'Adresse e-mail' ||
          'ID utilisateur' ||
          'Numéro de téléphone' => account,
          'Journaux de plantage' || 'Diagnostics' => 'Analyses',
          // The request logs « servent au diagnostic et à la sécurité ».
          'Position approximative' ||
          'Historique des recherches via une appli' ||
          'Interactions avec l’appli' => '$app · Analyses · $fraud',
          'Appareil ou autres ID' => '$app · $fraud',
          _ => app,
        }, reason: e.key);
      }
    });

    test('the addresses are the app\'s', () {
      expect(part(4), contains('`${AppConfig.accountDeletionUrl}`'));
      expect(
        part(5),
        contains(
          '| Politique de confidentialité | `${AppConfig.privacyUrl}` |',
        ),
      );
      expect(part(1), contains('**Site Web** : `${AppConfig.supportUrl}`'));
    });
  });
}
