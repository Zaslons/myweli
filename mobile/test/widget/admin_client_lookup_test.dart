import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/admin_users_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/screens/admin/widgets/client_lookup_dialog.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/services/admin/admin_response.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// « Trouver un client par e-mail »
/// (docs/design/admin-clients-page-erase.md §2.3, §2.15, §8.5 item 6): each
/// row of its table with where the focus goes, opened from the Clients list
/// on the console's real screens.
///
/// The Pro lookup, whose rules it follows, is
/// `admin_account_lookup_dialog_test.dart`; the session's end under it is
/// `admin_session_end_test.dart`; its layout, `admin_clients_list_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const button = 'Trouver par e-mail';
  const created = 'Compte créé le 12 nov. 2026';
  const none = 'Aucun compte client à cette adresse.';
  const invalid = 'Saisissez une adresse e-mail valide.';
  const failed = 'Une erreur est survenue. Réessayez.';

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder fieldFinder() => inDialog(find.byType(TextField));
  TextField field(WidgetTester t) => t.widget<TextField>(fieldFinder());
  String typed(WidgetTester t) => field(t).controller!.text;
  bool fieldFocused(WidgetTester t) => field(t).focusNode!.hasPrimaryFocus;
  String? fieldError(WidgetTester t) => field(t).decoration!.errorText;
  Finder submitButton() =>
      inDialog(find.widgetWithText(AppButton, 'Rechercher'));
  Finder closeButton() => inDialog(find.widgetWithText(TextButton, 'Fermer'));
  Finder openPage() => inDialog(find.text('Ouvrir la fiche'));
  InlineFeedback feedback(WidgetTester t) =>
      t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback)));
  FocusNode lookupButton(WidgetTester t) =>
      Focus.of(t.element(find.text(button)));
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<ConsoleProviders> open(WidgetTester t, FakeAdminServer server) async {
    final p = await pumpConsole(t, server, location: list);
    await t.tap(find.text(button));
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario: it opened');
    return p;
  }

  Future<void> search(WidgetTester t, String text) async {
    await t.enterText(fieldFinder(), text);
    await t.tap(submitButton());
    await t.pumpAndSettle();
  }

  Future<void> enter(WidgetTester t, String text) async {
    await t.enterText(fieldFinder(), text);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  group('the dialog', () {
    testWidgets('its title, « Adresse e-mail » and its help, « Rechercher » '
        'and « Fermer »; the field is empty and has the focus — an address '
        'refused in the search field is not copied into it', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: list);
      await t.enterText(find.byType(TextField), kClientEmail);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(OutlinedButton, button));
      await t.pumpAndSettle();

      expect(
        inDialog(find.text('Trouver un client par e-mail')),
        findsOneWidget,
      );
      expect(field(t).decoration!.labelText, 'Adresse e-mail');
      expect(
        inDialog(find.text('L’adresse exacte du compte, en entier.')),
        findsOneWidget,
      );
      expect(submitButton(), findsOneWidget);
      expect(closeButton(), findsOneWidget);
      expect(typed(t), isEmpty);
      expect(fieldFocused(t), isTrue);
      expect(server.to(kClientLookupPath), isEmpty);
    });

    testWidgets('« Fermer » and Escape close it, and the focus returns to '
        '« Trouver par e-mail »; opened again, it kept nothing', (t) async {
      await open(t, FakeAdminServer());
      await search(t, kClientEmail);
      expect(inDialog(find.text(created)), findsOneWidget);
      await t.tap(closeButton());
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(lookupButton(t).hasPrimaryFocus, isTrue);

      await t.tap(find.text(button));
      await t.pumpAndSettle();
      expect(typed(t), isEmpty);
      expect(inDialog(find.text(created)), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(lookupButton(t).hasPrimaryFocus, isTrue);
    });

    testWidgets('while it searches: the loader, and nothing closes it; a '
        'second Enter asks nothing more; the answer does not close it', (
      t,
    ) async {
      final server = FakeAdminServer();
      await open(t, server);
      final answer = Completer<void>();
      server.hold(kClientLookupPath, answer.future);
      await t.enterText(fieldFinder(), kClientEmail);
      await t.tap(submitButton());
      await t.pump();
      expect(inDialog(find.byType(BrandLoader)), findsOneWidget);
      expect(t.widget<TextButton>(closeButton()).onPressed, isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(dialog(), findsOneWidget);
      expect(server.to(kClientLookupPath), hasLength(1));
      answer.complete();
      await t.pumpAndSettle();
      expect(inDialog(find.text(created)), findsOneWidget);
    });

    testWidgets('one POST, the address trimmed in its body, and in no web '
        'address nor in the list’s search', (t) async {
      final server = FakeAdminServer();
      final p = await open(t, server);
      await enter(t, '  Awa@Example.com ');
      expect(server.to(kClientLookupPath).single.method, 'POST');
      expect(server.clientLookupBodies, [
        {'email': 'Awa@Example.com'},
      ]);
      for (final uri in server.uris) {
        expect(
          Uri.decodeFull('$uri').toLowerCase(),
          isNot(contains('example.com')),
        );
      }
      expect(p.users.query, isEmpty);
    });
  });

  group('the field’s faults, under the field, the focus in it', () {
    for (final (what, text, sentence) in [
      ('nothing typed', '  ', 'Saisissez une adresse e-mail.'),
      ('not an address', 'awa.example.com', invalid),
    ]) {
      testWidgets('$what: no request leaves', (t) async {
        final server = FakeAdminServer();
        await open(t, server);
        await t.enterText(fieldFinder(), text);
        await t.pump();
        expect(fieldError(t), isNull, reason: 'on submit, never while typing');
        await enter(t, text);
        expect(fieldError(t), sentence);
        expect(server.to(kClientLookupPath), isEmpty);
        expect(fieldFocused(t), isTrue);
        // Then on each edit.
        await t.enterText(fieldFinder(), kClientEmail);
        await t.pump();
        expect(fieldError(t), isNull);
      });
    }

    testWidgets('refused by the server (400 `invalid_input`): the same '
        'sentence, there', (t) async {
      final server = FakeAdminServer()
        ..clientLookup = refusal(400, 'invalid_input');
      await open(t, server);
      await enter(t, kClientEmail);
      expect(server.to(kClientLookupPath), hasLength(1));
      expect(fieldError(t), invalid);
      expect(feedback(t).message, isNull);
      expect(find.text('Données invalides.'), findsNothing);
      expect(fieldFocused(t), isTrue);
    });
  });

  group('no account, and the failures: the sentence, its kind, the address '
      'still typed, the focus in the field', () {
    for (final (what, answer, sentence, kind) in [
      ('404 `not_found`', refusal(404, 'not_found'), none, SnackKind.info),
      (
        'a server without the route (405)',
        refusal(405, 'method_not_allowed'),
        'Le serveur ne gère pas encore cette recherche.',
        SnackKind.error,
      ),
      ('a 500', refusal(500, 'internal_error'), failed, SnackKind.error),
      (
        'a 200 this build cannot read',
        jsonResponse({'id': 'user_1'}),
        failed,
        SnackKind.error,
      ),
      ('a 403', refusal(403, 'forbidden'), failed, SnackKind.error),
    ]) {
      testWidgets(what, (t) async {
        final handle = t.ensureSemantics();
        await open(t, FakeAdminServer()..clientLookup = answer);
        await enter(t, kClientEmail);
        expect(feedback(t).message, sentence);
        expect(feedback(t).kind, kind);
        expect(
          t
              .getSemantics(inDialog(find.text(sentence)))
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(fieldError(t), isNull);
        expect(typed(t), kClientEmail);
        expect(fieldFocused(t), isTrue);
        expect(openPage(), findsNothing);
        handle.dispose();
      });
    }

    testWidgets('no connection', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      server.unreachable.add(kClientLookupPath);
      await enter(t, kClientEmail);
      expect(feedback(t).message, 'Pas de connexion. Réessayez.');
      expect(typed(t), kClientEmail);
      expect(fieldFocused(t), isTrue);
    });

    testWidgets('the call itself throws: said, and the dialog is not '
        'locked', (t) async {
      pinSurface(t, size: const Size(1400, 900));
      final asked = <String>[];
      await t.pumpWidget(
        wrapApp(
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showClientLookupDialog(
                  context,
                  onOpenClient: (_) {},
                  find: (email) async {
                    asked.add(email);
                    throw StateError('the stored session cannot be read');
                  },
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      await enter(t, ' $kClientEmail ');
      expect(t.takeException(), isNull);
      expect(asked, [kClientEmail]);
      expect(feedback(t).message, failed);
      expect(fieldFocused(t), isTrue);
      expect(t.widget<TextButton>(closeButton()).onPressed, isNotNull);
    });
  });

  group('what it says belongs to the address in the field', () {
    testWidgets('an edit removes the result, and « none »; a second search '
        'removes the result before its answer', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await enter(t, kClientEmail);
      expect(openPage(), findsOneWidget);

      final answer = Completer<void>();
      server.hold(kClientLookupPath, answer.future);
      await t.tap(submitButton());
      await t.pump();
      expect(openPage(), findsNothing, reason: 'the second search is out');
      answer.complete();
      await t.pumpAndSettle();
      expect(openPage(), findsOneWidget);

      await t.enterText(fieldFinder(), 'awa.kone@example.co');
      await t.pump();
      expect(openPage(), findsNothing);
      expect(inDialog(find.text(created)), findsNothing);

      server.clientLookup = refusal(404, 'not_found');
      await t.tap(submitButton());
      await t.pumpAndSettle();
      expect(inDialog(find.text(none)), findsOneWidget);
      await t.enterText(fieldFinder(), kClientEmail);
      await t.pump();
      expect(inDialog(find.text(none)), findsNothing);
    });

    for (final (what, answer) in <(String, http.Response)>[
      ('found', jsonResponse(clientLookupJson())),
      ('none', refusal(404, 'not_found')),
      ('refused', refusal(400, 'invalid_input')),
    ]) {
      testWidgets('an answer for an address since changed is dropped — '
          '$what', (t) async {
        final server = FakeAdminServer()..clientLookup = answer;
        await open(t, server);
        final gate = Completer<void>();
        server.hold(kClientLookupPath, gate.future);
        await t.enterText(fieldFinder(), kClientEmail);
        await t.tap(submitButton());
        await t.pump();
        await t.enterText(fieldFinder(), 'koffi@example.com');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pump();
        gate.complete();
        await t.pumpAndSettle();
        expect(openPage(), findsNothing);
        expect(feedback(t).message, isNull);
        expect(fieldError(t), isNull);
        expect(typed(t), 'koffi@example.com');
        expect(fieldFocused(t), isTrue);
      });
    }
  });

  group('found', () {
    testWidgets('the address as stored, its state, « Actif », the day, '
        '« Ouvrir la fiche »; no mark; no name and no phone', (t) async {
      await open(
        t,
        FakeAdminServer()
          ..clientLookup = jsonResponse(
            clientLookupJson(email: 'Awa.Kone@example.com'),
          ),
      );
      await enter(t, kClientEmail);
      expect(inDialog(drawnEmail('Awa.Kone@example.com')), findsOneWidget);
      expect(inDialog(find.text('Adresse vérifiée')), findsOneWidget);
      expect(
        inDialog(find.widgetWithText(StatusChip, 'Actif')),
        findsOneWidget,
      );
      expect(inDialog(find.text(created)), findsOneWidget);
      expect(openPage(), findsOneWidget);
      expect(inDialog(find.byType(AdminOwnerMark)), findsNothing);
      expect(inDialog(find.text('Awa Koné')), findsNothing);
      expect(inDialog(find.textContaining('+225')), findsNothing);
    });

    for (final (what, json, heard) in [
      (
        'the usual account',
        clientLookupJson(),
        '$kClientEmail. Adresse vérifiée. Actif. $created.',
      ),
      (
        'a banned relay account, unproven, of the stores’ review',
        clientLookupJson(
          email: kRelayAddress,
          emailVerified: false,
          reviewAccount: true,
          status: 'banned',
        ),
        '$kRelayAddress. Relais Apple. Compte de revue. '
            'Adresse non vérifiée. Banni. $created.',
      ),
      (
        'a status this build does not know',
        clientLookupJson(status: 'frozen'),
        '$kClientEmail. Adresse vérifiée. $created.',
      ),
    ]) {
      testWidgets('one sentence, announced, with the focus; Tab goes on to '
          '« Ouvrir la fiche », a button of its own — $what', (t) async {
        final handle = t.ensureSemantics();
        await open(t, FakeAdminServer()..clientLookup = jsonResponse(json));
        await enter(t, kClientEmail);
        final node = find.bySemanticsLabel(heard);
        expect(node, findsOneWidget);
        final data = t.getSemantics(node).getSemanticsData();
        expect(data.flagsCollection.isLiveRegion, isTrue);
        expect(data.flagsCollection.isButton, isFalse);
        expect(find.bySemanticsLabel(created), findsNothing, reason: 'once');
        expect(focused(), 'compte client trouvé');

        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        expect(Focus.of(t.element(openPage())).hasPrimaryFocus, isTrue);
        final opens = t.getSemantics(openPage()).getSemanticsData();
        expect(opens.flagsCollection.isButton, isTrue);
        expect(opens.label, 'Ouvrir la fiche');
        handle.dispose();
      });
    }

    testWidgets('« Ouvrir la fiche »: the dialog closes, then the page opens '
        'over the list; on the way back the list is read again and the focus '
        'is on « Trouver par e-mail »', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await enter(t, kClientEmail);
      final reads = server.to(list).length;
      await t.tap(openPage());
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(openPages(t), [list, '/admin/users/user_1']);
      expect(
        t.widget<AdminUserDetailScreen>(find.byType(AdminUserDetailScreen)).id,
        'user_1',
      );
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(find.byType(AdminUsersScreen), findsOneWidget);
      expect(dialog(), findsNothing);
      expect(server.to(list), hasLength(reads + 1));
      expect(lookupButton(t).hasPrimaryFocus, isTrue);
    });

    testWidgets('the dialog is closed BEFORE the client is opened', (t) async {
      pinSurface(t, size: const Size(1400, 900));
      final log = <String>[];
      final key = GlobalKey();
      await t.pumpWidget(
        wrapApp(
          home: Scaffold(
            body: Builder(
              key: key,
              builder: (context) => TextButton(
                onPressed: () => showClientLookupDialog(
                  context,
                  onOpenClient: (id) => log.add(
                    '$id, page in front: '
                    '${ModalRoute.of(key.currentContext!)!.isCurrent}',
                  ),
                  find: (_) async => AdminResponse.ok(
                    AdminClientLookup.fromJson(clientLookupJson()),
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      await enter(t, kClientEmail);
      await t.tap(openPage());
      await t.pumpAndSettle();
      expect(log, ['user_1, page in front: true']);
    });
  });
}
