import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/config/app_config.dart';

import '../support/dart_source.dart';
import '../support/pro_closure.dart';

/// The client app's links to our own website, and every other way out of it.
/// docs/design/consumer-store-packet.md §9.1 (B3) — the twin of
/// `pro_site_links_test.dart`, whose header says why such a pin exists: Apple
/// refused MyWeli Pro twice for links to our site (3.1.1). The client app sells
/// nothing and has no salon sign-up; it opens the same five pages, which carry
/// no link to salon registration. A sixth page must come through here.
///
/// ## What it reads
///
/// The import closure of `lib/main.dart`: what can ship in the client binary.
///
/// ## What it cannot see, said plainly
///
/// - The binary: `app-store-forms-client.md` §9 scans the IPA.
/// - An address the **server** sends (`update_url`, a salon's WhatsApp number).
/// - What the five pages link to: `web/tests/store-linked-pages.test.tsx`.
/// - An address built from pieces that name neither our domain nor a host below.
void main() {
  final closure = proClosure('lib/main.dart');
  const config = 'lib/core/config/app_config.dart';

  /// The mocks ship in the source, never in a store build: their addresses are
  /// sample photos. `build_config_guard.dart` refuses a release build on them.
  final app = {
    for (final e in closure.entries)
      if (!e.key.startsWith('lib/services/mock/')) e.key: e.value,
  };

  /// Getter → its page. The only pages of ours the client app may open.
  final required = <String, ({String url, String page})>{
    'privacyUrl': (
      url: AppConfig.privacyUrl,
      page: '/politique-confidentialite',
    ),
    'termsUrl': (url: AppConfig.termsUrl, page: '/cgu'),
    'legalNoticeUrl': (
      url: AppConfig.legalNoticeUrl,
      page: '/mentions-legales',
    ),
    'accountDeletionUrl': (
      url: AppConfig.accountDeletionUrl,
      page: '/suppression-compte',
    ),
    'supportUrl': (url: AppConfig.supportUrl, page: '/support'),
  };

  test('the closure is the client binary, and not all of lib/', () {
    for (final path in [
      config,
      'lib/screens/auth/login_screen.dart',
      'lib/screens/profile/about_screen.dart',
      'lib/screens/profile/profile_screen.dart',
      'lib/screens/appointments/appointment_detail_screen.dart',
      'lib/widgets/booking/deposit_payment_sheet.dart',
    ]) {
      expect(closure.keys, contains(path), reason: 'does not reach $path');
    }
    expect(closure.keys, isNot(contains('lib/main_pro.dart')));
    expect(
      closure.keys.where((p) => p.startsWith('lib/screens/provider/')),
      isEmpty,
      reason: 'a MyWeli Pro screen can ship in the client app',
    );
    expect(app.length, lessThan(closure.length), reason: 'the mocks are there');
  });

  group('links to the site', () {
    test('the config names the base six times: itself and the five', () {
      // However a sixth is written, it has to say `siteBaseUrl`.
      expect(
        RegExp(r'\bsiteBaseUrl\b').allMatches(closure[config]!),
        hasLength(1 + required.length),
      );
      for (final name in required.keys) {
        // Once: its own getter. A second page built on one of them is a link
        // the tests below would read as the required page.
        expect(
          RegExp('\\b$name\\b').allMatches(closure[config]!),
          hasLength(1),
          reason: '$name is used inside app_config.dart',
        );
      }
    });

    test('each points to its page, and the page exists', () {
      for (final e in required.entries) {
        expect(e.value.url, '${AppConfig.siteBaseUrl}${e.value.page}');
        expect(
          File('../web/app${e.value.page}/page.tsx').existsSync(),
          isTrue,
          reason: '${e.key} opens a page the web does not have',
        );
      }
    });

    test('each is read where it is opened, and nowhere else', () {
      const about = 'lib/screens/profile/about_screen.dart';
      const consent = 'lib/widgets/common/legal_consent_text.dart';
      final read = RegExp(r'\bAppConfig\s*\.\s*(\w+)');
      final found = <String, List<String>>{};
      for (final e in closure.entries) {
        for (final m in read.allMatches(e.value)) {
          if (required.containsKey(m.group(1))) {
            (found[m.group(1)!] ??= []).add(e.key);
          }
        }
      }
      expect(
        {for (final e in found.entries) e.key: e.value..sort()},
        {
          'privacyUrl': [about, consent],
          'termsUrl': [about, consent],
          'legalNoticeUrl': [about],
          'accountDeletionUrl': [about],
          'supportUrl': ['lib/screens/profile/profile_screen.dart'],
        },
      );
      // And each is the WHOLE of what is opened there.
      final open = RegExp(
        // Our five pages open over the app (decision 332,
        // tester-findings-fixes.md §2.3): `openSitePage`, never the browser's
        // `openExternalUrl`.
        r'\bopenSitePage\(\s*\w+\s*,\s*AppConfig\s*\.\s*(\w+)\s*,?\s*\)',
      );
      expect(
        {
          for (final path in [about, 'lib/screens/profile/profile_screen.dart'])
            path: [for (final m in open.allMatches(closure[path]!)) m.group(1)!]
              ..sort(),
        },
        {
          about: [
            'accountDeletionUrl',
            'legalNoticeUrl',
            'privacyUrl',
            'termsUrl',
          ],
          'lib/screens/profile/profile_screen.dart': ['supportUrl'],
        },
      );
      expect(
        RegExp(
          r'\burl: AppConfig\.(\w+),',
        ).allMatches(closure[consent]!).map((m) => m.group(1)),
        ['termsUrl', 'privacyUrl'],
        reason: 'the sign-in consent opens the two documents, whole',
      );
    });

    test('nothing reaches the site except through those getters', () {
      final hits = [
        for (final e in closure.entries)
          if (e.key != config &&
              (e.value.contains('siteBaseUrl') ||
                  e.value.contains('SITE_BASE_URL')))
            e.key,
      ];
      expect(hits, isEmpty);
      final domain = RegExp(
        r'''[^\s'"]*myweli\.com[^\s'"]*''',
        caseSensitive: false,
      );
      expect(
        [
          for (final e in closure.entries)
            for (final m in domain.allMatches(asCopy(e.value)))
              '${e.key}: ${m.group(0)}',
        ],
        unorderedEquals([
          // The photos' host, for the Android network stack: nothing opens it.
          'lib/core/net/net_settings.dart: cdn.myweli.com',
          '$config: https://myweli.com',
        ]),
      );
    });

    test(
      'no page that signs up, signs in or sells is written out as a path',
      () {
        const pages = [
          '/pro/inscription',
          '/pro/connexion',
          '/pro/abonnement',
          '/pro/salons/nouveau',
          '/professionnels',
          '/connexion',
          '/mon-compte',
        ];
        expect([
          for (final e in app.entries)
            for (final page in pages)
              if (asCopy(e.value).contains(page)) '${e.key}: $page',
        ], isEmpty);
      },
    );

    test('no sentence sends anyone to the website', () {
      final pointing = RegExp(
        r'\binscri|\bnotre site\b|\ble site\b|\bsite web\b|\bsur le web\b|'
        r'\bnavigateur\b',
        caseSensitive: false,
      );
      expect([
        for (final e in app.entries)
          for (final m in pointing.allMatches(asCopy(e.value)))
            '${e.key}: « ${m.group(0)} »',
      ], isEmpty);
    });
  });

  group('every way out of the app is known', () {
    test('the calls that leave the app, file by file', () {
      // A new line here means someone reads what it opens.
      final out = RegExp(
        r'\b(?:openExternalUrl|openSitePage|launchUrlString|launchUrl|callPhone|'
        r'chatOnWhatsApp|openWhatsApp)\b',
      );
      expect(
        {
          for (final e in closure.entries)
            if (out.hasMatch(e.value)) e.key: out.allMatches(e.value).length,
        },
        {
          'lib/core/utils/external_link.dart': 11, // the helpers themselves
          'lib/core/utils/helpers.dart': 2, // map apps
          'lib/screens/appointments/appointment_detail_screen.dart':
              2, // tel, wa
          'lib/screens/profile/about_screen.dart': 4, // the four legal pages
          'lib/screens/profile/profile_screen.dart': 1, // support
          'lib/screens/providers/provider_detail_screen.dart': 3, // tel, wa.me
          'lib/screens/update/update_required_app.dart': 1, // the store
          'lib/widgets/booking/deposit_payment_sheet.dart': 1, // Wave
          'lib/widgets/common/legal_consent_text.dart': 1, // two documents
          'lib/widgets/common/update_available_banner.dart': 1, // the store
        },
      );
    });

    test('the hosts written in its code', () {
      // What the calls above can open, our site aside: a conversation, the map
      // apps, a Wave payment to the salon. The basemap is drawn, not opened.
      final url = RegExp(r'''https?://([^\s'"/:?$]+)''');
      expect(
        {
          for (final code in app.values)
            for (final m in url.allMatches(asCopy(code))) m.group(1)!,
        },
        {
          'basemaps.cartocdn.com',
          'localhost',
          'maps.apple.com',
          'myweli.com',
          'pay.wave.com',
          'wa.me',
          'waze.com',
          'www.google.com',
        },
      );
    });

    test('url_launcher is imported by exactly these', () {
      final launcher = RegExp(
        r'''^\s*(?:import|export)\s+['"]package:url_launcher/''',
        multiLine: true,
      );
      expect(
        [
          for (final e in closure.entries)
            if (launcher.hasMatch(e.value)) e.key,
        ]..sort(),
        [
          'lib/core/utils/external_link.dart',
          'lib/core/utils/helpers.dart',
          'lib/screens/appointments/appointment_detail_screen.dart',
          'lib/screens/providers/provider_detail_screen.dart',
          'lib/widgets/booking/deposit_payment_sheet.dart',
        ],
      );
    });
  });
}
