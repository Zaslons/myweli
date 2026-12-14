import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/config/app_config.dart';
import 'package:myweli/core/utils/external_link.dart';
import 'package:myweli/screens/profile/about_screen.dart';
import 'package:myweli/widgets/common/legal_consent_text.dart';

import '../support/dart_source.dart';
import '../support/pump_app.dart';

/// tester-findings-fixes.md §2.3 (decision 332) — our site's five pages open
/// in a browser tab OVER the app, not in the browser: the closed test's
/// testers found the privacy policy throwing them out of it.
///
/// The test binding has no plugin, so `url_launcher` goes through its method
/// channel, where the mode shows as `useWebView`: true for an in-app open
/// (`inAppBrowserView`), false for the browser (`externalApplication`).
void main() {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  late List<String> asked;

  /// Records every launch as « url in-app|browser »; [inApp] and [browser]
  /// answer each kind.
  void answer({required bool inApp, required bool browser}) {
    asked = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map;
          final webView = args['useWebView'] == true;
          asked.add('${args['url']} ${webView ? 'in-app' : 'browser'}');
          return webView ? inApp : browser;
        });
  }

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  Future<void> pumpButton(WidgetTester tester, String url) => tester.pumpWidget(
    wrapApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openSitePage(context, url),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ),
  );

  group('openSitePage', () {
    testWidgets('opens the page in a tab over the app, nothing else', (
      tester,
    ) async {
      answer(inApp: true, browser: true);
      await pumpButton(tester, AppConfig.privacyUrl);
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(asked, ['${AppConfig.privacyUrl} in-app']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('the tab cannot open → the browser, as before', (tester) async {
      answer(inApp: false, browser: true);
      await pumpButton(tester, AppConfig.termsUrl);
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(asked, [
        '${AppConfig.termsUrl} in-app',
        '${AppConfig.termsUrl} browser',
      ]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('nothing opens → « Impossible d’ouvrir le lien. »', (
      tester,
    ) async {
      answer(inApp: false, browser: false);
      await pumpButton(tester, AppConfig.supportUrl);
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(asked, hasLength(2));
      expect(find.text('Impossible d’ouvrir le lien.'), findsOneWidget);
    });
  });

  testWidgets('the consent line opens both pages in the app', (tester) async {
    answer(inApp: true, browser: true);
    await tester.pumpWidget(
      wrapApp(home: const Scaffold(body: LegalConsentText())),
    );
    await tester.tap(find.text('Politique de confidentialité'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conditions d’utilisation'));
    await tester.pumpAndSettle();
    expect(asked, [
      '${AppConfig.privacyUrl} in-app',
      '${AppConfig.termsUrl} in-app',
    ]);
  });

  testWidgets('« À propos » opens its four pages in the app', (tester) async {
    answer(inApp: true, browser: true);
    await tester.pumpWidget(wrapApp(home: const AboutScreen()));
    await tester.pumpAndSettle();
    for (final title in [
      'Politique de confidentialité',
      'Conditions d’utilisation',
      'Mentions légales',
      'Supprimer mon compte',
    ]) {
      await tester.scrollUntilVisible(find.text(title), 100);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    expect(asked, [
      '${AppConfig.privacyUrl} in-app',
      '${AppConfig.termsUrl} in-app',
      '${AppConfig.legalNoticeUrl} in-app',
      '${AppConfig.accountDeletionUrl} in-app',
    ]);
  });

  /// The two « Aide & Support » rows live on screens with heavy providers;
  /// the source is read instead. Comments are stripped first, so a sentence
  /// ABOUT the call cannot stand in for it.
  test('no code opens one of our five pages in the browser', () {
    final pages = [
      'privacyUrl',
      'termsUrl',
      'legalNoticeUrl',
      'accountDeletionUrl',
      'supportUrl',
    ];
    final external = RegExp(
      r'openExternalUrl\(\s*context,\s*AppConfig\.(' + pages.join('|') + r')\b',
    );
    final offenders = <String>[];
    var supportInApp = 0;
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = stripDartComments(f.readAsStringSync());
      if (external.hasMatch(src)) offenders.add(f.path);
      supportInApp += RegExp(
        r'openSitePage\(\s*context,\s*AppConfig\.supportUrl\b',
      ).allMatches(src).length;
    }
    expect(offenders, isEmpty);
    // Profil's « Aide & Support », in each app.
    expect(supportInApp, 2);
  });
}
