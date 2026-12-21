import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/validators.dart';
import 'package:myweli/models/admin_provider_account_lookup.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/admin_providers_screen.dart';
import 'package:myweli/screens/admin/widgets/account_lookup_dialog.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../a11y/_a11y.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// « Trouver par e-mail » (B20.1 — docs/design/admin-salons-list-owner.md
/// §2.8, §8 « Console » item 7): the dialog, opened the way an admin opens
/// it — from the Salons list's button, on the console's real screens and a
/// scripted server. Each row of §2.8's outcomes table, Enter, the result
/// block and what it leaves out, where a press leads, where the focus goes,
/// and that the address rides in the request's body and in no web address.
///
/// The model and the service call are
/// `test/unit/admin_provider_account_lookup_test.dart`; the dialog's frame
/// (`FormDialog`: Enter, the loader, scrolling) is `form_dialog_test.dart`;
/// the session's end under the dialog is `admin_session_end_test.dart`, on
/// the real router.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/providers';
  const address = 'awa@example.com';
  const empty = 'Saisissez une adresse e-mail.';
  const created = 'Compte créé le 12 nov. 2026';
  const resultNode = 'compte Pro trouvé';

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder fieldFinder() => inDialog(find.byType(TextField));
  TextField field(WidgetTester t) => t.widget<TextField>(fieldFinder());
  String typed(WidgetTester t) => field(t).controller!.text;
  bool fieldFocused(WidgetTester t) => field(t).focusNode!.hasPrimaryFocus;
  String? fieldError(WidgetTester t) => field(t).decoration!.errorText;
  Finder submitButton() => inDialog(find.byType(AppButton));
  Finder closeButton() => inDialog(find.widgetWithText(TextButton, 'Fermer'));
  Finder said(String sentence) => find.descendant(
    of: inDialog(find.byType(InlineFeedback)),
    matching: find.text(sentence),
  );

  /// The focus node of « Trouver par e-mail », on the list.
  FocusNode lookupButton(WidgetTester t) =>
      Focus.of(t.element(find.text(kFindByEmail)));

  /// The Salons list, then a press on « Trouver par e-mail ».
  Future<ConsoleProviders> open(
    WidgetTester t,
    FakeAdminServer server, {
    Size size = const Size(1400, 900),
    double scale = 1,
  }) async {
    final p = await pumpConsole(
      t,
      server,
      location: list,
      size: size,
      scale: scale,
    );
    await t.tap(find.text(kFindByEmail));
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario: it opened');
    return p;
  }

  /// Types [text] and presses « Rechercher ».
  Future<void> search(WidgetTester t, String text) async {
    await t.enterText(fieldFinder(), text);
    await t.tap(submitButton());
    await t.pumpAndSettle();
  }

  /// Types [text] and presses Enter in the field.
  Future<void> enter(WidgetTester t, String text) async {
    await t.enterText(fieldFinder(), text);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  /// A server whose lookup answers [json].
  FakeAdminServer answering(Map<String, dynamic> json) =>
      FakeAdminServer()..lookup = jsonResponse(json);

  // ------------------------------------------------------------- the frame

  group('the dialog (§2.8)', () {
    testWidgets('a FormDialog: its title, one field « Adresse e-mail » with '
        'its help line, « Rechercher » and « Fermer »; the field has the '
        'focus; nothing is asked yet', (t) async {
      final server = FakeAdminServer();
      await open(t, server);

      expect(
        inDialog(find.text('Trouver un compte Pro par e-mail')),
        findsOneWidget,
      );
      expect(fieldFinder(), findsOneWidget);
      expect(field(t).decoration!.labelText, 'Adresse e-mail');
      expect(
        inDialog(find.text('L’adresse exacte du compte, en entier.')),
        findsOneWidget,
      );
      expect(t.widget<AppButton>(submitButton()).text, 'Rechercher');
      expect(closeButton(), findsOneWidget);
      expect(fieldFocused(t), isTrue);
      expect(typed(t), isEmpty);
      expect(server.to(kLookupPath), isEmpty);
      // Nothing under the field before a search.
      expect(inDialog(find.byType(ListTile)), findsNothing);
      expect(fieldError(t), isNull);
    });

    testWidgets('« Fermer » closes it, and Esc does', (t) async {
      await open(t, FakeAdminServer());
      await t.tap(closeButton());
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);

      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(find.byType(AdminProvidersScreen), findsOneWidget);
    });

    testWidgets('closed, the focus is back on « Trouver par e-mail » — after '
        'a press of the mouse, which never gave the button the focus', (
      t,
    ) async {
      await open(t, FakeAdminServer());
      expect(lookupButton(t).hasPrimaryFocus, isFalse, reason: 'the scenario');

      await t.tap(closeButton());
      await t.pumpAndSettle();
      expect(lookupButton(t).hasPrimaryFocus, isTrue);
    });

    testWidgets('…and after the keyboard: Enter on the button, Esc in the '
        'dialog', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: list);
      lookupButton(t).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      expect(fieldFocused(t), isTrue);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(lookupButton(t).hasPrimaryFocus, isTrue);
    });

    testWidgets('its state dies with it: opened again, the field is empty '
        'and nothing of the last account is shown', (t) async {
      await open(t, FakeAdminServer());
      await search(t, address);
      expect(inDialog(find.text(created)), findsOneWidget);

      await t.tap(closeButton());
      await t.pumpAndSettle();
      expect(find.text(created), findsNothing);
      expect(find.text(address), findsNothing);

      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      expect(typed(t), isEmpty);
      expect(find.text(created), findsNothing);
      expect(inDialog(find.byType(ListTile)), findsNothing);
    });
  });

  // ------------------------------------------------- the outcomes, by row

  group('the field’s own faults, under the field (§2.8, SYSTEM.md §14)', () {
    testWidgets('nothing typed: « Saisissez une adresse e-mail. », nothing '
        'sent, the focus in the field', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await search(t, '   ');

      expect(fieldError(t), empty);
      expect(fieldError(t), Validators.email(''));
      expect(server.to(kLookupPath), isEmpty);
      expect(fieldFocused(t), isTrue);
      expect(inDialog(find.byType(InlineFeedback)), findsOneWidget);
      expect(said(empty), findsNothing, reason: 'a field’s fault is its own');
      expect(dialog(), findsOneWidget);
    });

    testWidgets('not an address: « Saisissez une adresse e-mail valide. », '
        'nothing sent', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await search(t, 'awa.example.com');

      expect(fieldError(t), Validators.emailInvalid);
      expect(fieldError(t), 'Saisissez une adresse e-mail valide.');
      expect(server.to(kLookupPath), isEmpty);
      expect(fieldFocused(t), isTrue);
      expect(typed(t), 'awa.example.com');
    });

    testWidgets('checked on submit only: half an address typed says nothing; '
        'once it has errored, fixing it clears the fault with no second '
        'submit', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await t.enterText(fieldFinder(), 'awa@');
      await t.pump();
      expect(fieldError(t), isNull, reason: 'never while typing (§14 rule 2)');

      await t.tap(submitButton());
      await t.pumpAndSettle();
      expect(fieldError(t), Validators.emailInvalid);

      await t.enterText(fieldFinder(), address);
      await t.pump();
      expect(fieldError(t), isNull);
      expect(server.to(kLookupPath), isEmpty, reason: 'fixing is not sending');
    });

    testWidgets('the server refuses the address (400 `invalid_input`): the '
        'same sentence, under the field, the address still typed', (t) async {
      final server = FakeAdminServer()
        ..lookup = jsonResponse({'error': 'invalid_input'}, 400);
      await open(t, server);
      await search(t, address);

      expect(server.to(kLookupPath), hasLength(1), reason: 'the scenario');
      expect(fieldError(t), Validators.emailInvalid);
      expect(said(Validators.emailInvalid), findsNothing);
      expect(find.text('Données invalides.'), findsNothing);
      expect(typed(t), address);
      expect(fieldFocused(t), isTrue);
      expect(dialog(), findsOneWidget);
    });
  });

  group('searching (§2.8)', () {
    testWidgets('« Rechercher » shows its loader and keeps its size; '
        '« Fermer » and Esc wait for the answer; a second Enter asks nothing '
        'more', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      final before = t.getSize(submitButton());
      final answer = Completer<void>();
      server.hold(kLookupPath, answer.future);

      await t.enterText(fieldFinder(), address);
      await t.tap(submitButton());
      await t.pump();

      expect(
        find.descendant(of: submitButton(), matching: find.byType(BrandLoader)),
        findsOneWidget,
      );
      expect(t.getSize(submitButton()), before);
      expect(t.widget<TextButton>(closeButton()).onPressed, isNull);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(dialog(), findsOneWidget, reason: 'Esc waits for the answer');

      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(server.to(kLookupPath), hasLength(1));

      answer.complete();
      await t.pumpAndSettle();
      expect(dialog(), findsOneWidget, reason: 'its results show inside it');
      expect(inDialog(find.text(created)), findsOneWidget);
      expect(t.widget<TextButton>(closeButton()).onPressed, isNotNull);
    });

    testWidgets('an answer for an address that is no longer in the field '
        'says nothing', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      final answer = Completer<void>();
      server.hold(kLookupPath, answer.future);
      await t.enterText(fieldFinder(), address);
      await t.tap(submitButton());
      await t.pump();

      await t.enterText(fieldFinder(), 'koffi@example.com');
      answer.complete();
      await t.pumpAndSettle();

      expect(find.text(created), findsNothing);
      expect(inDialog(find.byType(ListTile)), findsNothing);
      expect(typed(t), 'koffi@example.com');
    });

    testWidgets('…and when Enter was pressed on the corrected address while '
        'the first search was out — an Enter the dialog drops, and which '
        'takes the focus out of the field: nothing is shown, nothing more '
        'was asked, and the focus is back in the field', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      final answer = Completer<void>();
      server.hold(kLookupPath, answer.future);
      await t.enterText(fieldFinder(), address);
      await t.tap(submitButton());
      await t.pump();

      await t.enterText(fieldFinder(), 'koffi@example.com');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(fieldFocused(t), isFalse, reason: 'the scenario: Enter took it');
      expect(server.to(kLookupPath), hasLength(1), reason: 'the scenario');

      answer.complete();
      await t.pumpAndSettle();

      expect(find.text(created), findsNothing);
      expect(inDialog(find.byType(ListTile)), findsNothing);
      expect(inDialog(find.byType(InlineFeedback)), findsOneWidget);
      expect(
        t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback))).message,
        isNull,
        reason: 'no sentence either',
      );
      expect(fieldError(t), isNull);
      expect(typed(t), 'koffi@example.com');
      expect(server.lookupBodies, [
        {'email': address},
      ]);
      expect(fieldFocused(t), isTrue);
    });
  });

  group('no account, and the failures — worded by code (§2.8, §3.6)', () {
    testWidgets('404 `not_found`: « Aucun compte MyWeli Pro n’est associé à '
        'cette adresse. », the address still typed, the focus in the field', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..lookup = jsonResponse({'error': 'not_found'}, 404);
      await open(t, server);
      await search(t, address);

      const sentence = 'Aucun compte MyWeli Pro n’est associé à cette adresse.';
      expect(said(sentence), findsOneWidget);
      expect(kNoProAccountAtAddress, sentence);
      expect(
        kNoProAccountMessage,
        startsWith(sentence),
        reason: 'the first sentence of the Pro sign-in’s message (§2.10)',
      );
      expect(find.text('Introuvable.'), findsNothing);
      expect(fieldError(t), isNull);
      expect(typed(t), address);
      expect(fieldFocused(t), isTrue);
      expect(dialog(), findsOneWidget);
      expect(inDialog(find.byType(ListTile)), findsNothing);
    });

    testWidgets('by Enter, which takes the focus out of the field: after a '
        'fault of the field, « no account » or a failure, the focus is back '
        'in the field', (t) async {
      final server = FakeAdminServer()
        ..lookup = jsonResponse({'error': 'not_found'}, 404);
      await open(t, server);

      await enter(t, 'awa@');
      expect(fieldError(t), Validators.emailInvalid, reason: 'the scenario');
      expect(fieldFocused(t), isTrue);

      await enter(t, address);
      expect(said(kNoProAccountAtAddress), findsOneWidget, reason: 'scenario');
      expect(fieldFocused(t), isTrue);

      server.lookup = jsonResponse({'error': 'internal'}, 500);
      await enter(t, address);
      expect(said(kGenericErrorMessage), findsOneWidget, reason: 'scenario');
      expect(fieldFocused(t), isTrue);

      server.lookup = jsonResponse({'error': 'invalid_input'}, 400);
      await enter(t, address);
      expect(fieldError(t), Validators.emailInvalid, reason: 'the scenario');
      expect(fieldFocused(t), isTrue);
    });

    testWidgets('no connection: « Pas de connexion. Réessayez. », the typed '
        'address stays', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      server.unreachable.add(kLookupPath);
      await search(t, address);

      expect(said(kNoConnectionMessage), findsOneWidget);
      expect(typed(t), address);
      expect(fieldError(t), isNull);
      expect(dialog(), findsOneWidget);
    });

    for (final (what, answer) in [
      ('a 500', jsonResponse({'error': 'internal'}, 500)),
      ('a 200 this build cannot read', jsonResponse({'accountId': 'acc_1'})),
      ('a 404 that is not the server’s JSON', routeNotFound()),
      ('a refusal with a code of its own', jsonResponse({'error': 'x'}, 403)),
    ]) {
      testWidgets('$what: « Une erreur est survenue. Réessayez. », the typed '
          'address stays — never the service’s own sentence', (t) async {
        final server = FakeAdminServer()..lookup = answer;
        await open(t, server);
        await search(t, address);

        expect(said(kGenericErrorMessage), findsOneWidget);
        expect(typed(t), address);
        expect(fieldError(t), isNull);
        expect(find.text('Une erreur est survenue.'), findsNothing);
        expect(find.textContaining('ne gère pas encore'), findsNothing);
        expect(dialog(), findsOneWidget);
      });
    }

    testWidgets('what was said leaves when another search starts, and when '
        'the address it was said of is edited away', (t) async {
      final server = FakeAdminServer()
        ..lookup = jsonResponse({'error': 'not_found'}, 404);
      await open(t, server);
      await search(t, address);
      expect(said(kNoProAccountAtAddress), findsOneWidget);

      await t.enterText(fieldFinder(), 'awa@example.co');
      await t.pump();
      expect(said(kNoProAccountAtAddress), findsNothing);

      server.lookup = jsonResponse(lookupJson());
      await t.tap(submitButton());
      await t.pumpAndSettle();
      expect(inDialog(find.text(created)), findsOneWidget);

      // A found account too: its block never stands under another address.
      await t.enterText(fieldFinder(), 'koffi@example.com');
      await t.pump();
      expect(find.text(created), findsNothing);
      expect(inDialog(find.byType(ListTile)), findsNothing);
    });
  });

  group('the call itself throws — the stored session cannot be read (§2.8, '
      'SYSTEM.md §15)', () {
    /// The dialog alone, asking through [call]: no store, no server.
    Future<void> openAlone(WidgetTester t, AccountLookupCall call) async {
      pinSurface(t, size: const Size(1400, 900));
      await t.pumpWidget(
        wrapApp(
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAccountLookupDialog(
                  context,
                  onOpenSalon: (_) {},
                  find: call,
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      expect(dialog(), findsOneWidget, reason: 'the scenario: it opened');
    }

    InlineFeedback feedback(WidgetTester t) =>
        t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback)));

    testWidgets('the dialog hands its call the address TRIMMED, itself: the '
        'service trims too, and through it an untrimmed call looked the '
        'same', (t) async {
      final asked = <String>[];
      await openAlone(t, (email) async {
        asked.add(email);
        return ApiResponse.error('Introuvable.', code: 'not_found');
      });
      await enter(t, '  $address ');
      expect(asked, [address]);
      expect(said(kNoProAccountAtAddress), findsOneWidget);
    });

    testWidgets('« Une erreur est survenue. Réessayez. », as an error; the '
        'typed address stays, the focus is back in the field, and the dialog '
        'is not locked: « Rechercher » asks again, Esc closes', (t) async {
      final asked = <String>[];
      await openAlone(t, (email) async {
        asked.add(email);
        // The first answer is « none », said as information: the throw
        // after it must be said as an error.
        if (asked.length == 1) {
          return ApiResponse.error('Introuvable.', code: 'not_found');
        }
        throw StateError('the stored session cannot be read');
      });
      await enter(t, address);
      expect(said(kNoProAccountAtAddress), findsOneWidget, reason: 'scenario');
      expect(feedback(t).kind, SnackKind.info, reason: 'the scenario');

      await enter(t, address);
      expect(t.takeException(), isNull, reason: 'caught, and worded');
      expect(asked, [address, address]);

      expect(said(kGenericErrorMessage), findsOneWidget);
      expect(feedback(t).kind, SnackKind.error);
      expect(said(kNoProAccountAtAddress), findsNothing);
      expect(fieldError(t), isNull);
      expect(typed(t), address);
      expect(fieldFocused(t), isTrue);
      expect(inDialog(find.byType(ListTile)), findsNothing);

      // Not locked.
      expect(
        find.descendant(of: submitButton(), matching: find.byType(BrandLoader)),
        findsNothing,
      );
      expect(t.widget<TextButton>(closeButton()).onPressed, isNotNull);
      await t.tap(submitButton());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(asked, hasLength(3));
      expect(said(kGenericErrorMessage), findsOneWidget);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
    });

    testWidgets('…for an address that is no longer in the field: nothing is '
        'said, and the focus is back in the field', (t) async {
      final answer = Completer<ApiResponse<AdminProviderAccountLookup>>();
      await openAlone(t, (_) => answer.future);
      await t.enterText(fieldFinder(), address);
      await t.tap(submitButton());
      await t.pump();

      // The corrected address, then an Enter the dialog drops (a search is
      // out) and which takes the focus out of the field.
      await t.enterText(fieldFinder(), 'koffi@example.com');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(fieldFocused(t), isFalse, reason: 'the scenario: Enter took it');

      answer.completeError(StateError('the stored session cannot be read'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull, reason: 'caught');
      expect(feedback(t).message, isNull);
      expect(fieldError(t), isNull);
      expect(typed(t), 'koffi@example.com');
      expect(fieldFocused(t), isTrue);
      expect(t.widget<TextButton>(closeButton()).onPressed, isNotNull);
    });
  });

  // ------------------------------------------------------------ the result

  group('found: the result block (§2.8)', () {
    testWidgets('« Compte créé le 12 nov. 2026 », « Salons dont ce compte est '
        'propriétaire », the salon’s name and its status pill', (t) async {
      await open(t, FakeAdminServer());
      await search(t, address);

      expect(inDialog(find.text(created)), findsOneWidget);
      expect(
        inDialog(find.text('Salons dont ce compte est propriétaire')),
        findsOneWidget,
      );
      final salon = inDialog(find.widgetWithText(ListTile, 'Beauté Divine'));
      expect(salon, findsOneWidget);
      expect(
        t
            .widget<StatusChip>(
              find.descendant(of: salon, matching: find.byType(StatusChip)),
            )
            .label,
        'Actif',
      );
      expect(typed(t), address, reason: 'the dialog stays as it was');
      // No name, no phone, no KYC: the server sends none.
      expect(inDialog(find.textContaining('+225')), findsNothing);
      expect(inDialog(find.textContaining('KYC')), findsNothing);
    });

    testWidgets('the day is the app’s, not the machine’s: an account made '
        'at 23:30 UTC is of that day', (t) async {
      await open(
        t,
        answering(lookupJson(createdAt: '2026-11-12T23:30:00.000Z')),
      );
      await search(t, address);
      expect(inDialog(find.text(created)), findsOneWidget);
    });

    testWidgets('it is announced — a live region — and takes the focus; Tab '
        'goes on to its first salon, and Enter opens it', (t) async {
      await open(t, FakeAdminServer());
      await enter(t, address);

      final block = find.ancestor(
        of: find.text(created),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      );
      expect(block, findsOneWidget);
      expect(
        t.getSemantics(block).getSemanticsData().flagsCollection.isLiveRegion,
        isTrue,
      );
      expect(FocusManager.instance.primaryFocus?.debugLabel, resultNode);
      expect(fieldFocused(t), isFalse);

      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(
        Focus.of(t.element(find.text('Beauté Divine'))).hasPrimaryFocus,
        isTrue,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
    });

    testWidgets('a salon with no name reads « Salon »; a draft, a suspended '
        'one: each its own pill', (t) async {
      await open(
        t,
        answering(
          lookupJson(
            ownedSalons: [
              {'id': 'provider_1', 'name': '', 'status': 'draft'},
              {'id': 'provider_2', 'name': 'Institut', 'status': 'suspended'},
            ],
            memberships: [],
          ),
        ),
      );
      await search(t, address);

      String pill(String name) => t
          .widget<StatusChip>(
            find.descendant(
              of: inDialog(find.widgetWithText(ListTile, name)),
              matching: find.byType(StatusChip),
            ),
          )
          .label;
      expect(pill('Salon'), 'Brouillon');
      expect(pill('Institut'), 'Suspendu');
    });

    testWidgets('no salon owned: « Ce compte n’est propriétaire d’aucun '
        'salon. »', (t) async {
      await open(t, answering(lookupJson(ownedSalons: [], memberships: [])));
      await search(t, address);

      expect(
        inDialog(find.text('Ce compte n’est propriétaire d’aucun salon.')),
        findsOneWidget,
      );
      expect(
        inDialog(find.text('Salons dont ce compte est propriétaire')),
        findsOneWidget,
      );
      expect(inDialog(find.byType(ListTile)), findsNothing);
    });

    testWidgets('an owned salon whose record is gone reads « Salon '
        'introuvable », has no pill, and cannot be pressed', (t) async {
      final server = answering(
        lookupJson(
          ownedSalons: [
            {'id': 'provider_404', 'name': null, 'status': null},
          ],
          memberships: [],
        ),
      );
      await open(t, server);
      await search(t, address);

      final gone = inDialog(find.widgetWithText(ListTile, 'Salon introuvable'));
      expect(gone, findsOneWidget);
      expect(t.widget<ListTile>(gone).onTap, isNull);
      expect(
        find.descendant(of: gone, matching: find.byType(StatusChip)),
        findsNothing,
      );
      await t.tap(gone);
      await t.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      expect(find.byType(AdminProviderDetailScreen), findsNothing);
      expect(server.to('/admin/providers/provider_404'), isEmpty);
    });
  });

  group('« Autres accès » (§2.8)', () {
    testWidgets('the owner rows of the salons already listed are left out; '
        'each other access has its salon, its role and the access in '
        'words', (t) async {
      // The fixture as the server sends it: the owner row of provider_1,
      // which is listed as owned, and a manager's access elsewhere.
      await open(t, FakeAdminServer());
      await search(t, address);

      expect(inDialog(find.text('Autres accès')), findsOneWidget);
      expect(
        inDialog(find.text('Beauté Divine')),
        findsOneWidget,
        reason: 'once, as an owned salon — not again as an access',
      );
      expect(inDialog(find.textContaining('Propriétaire ·')), findsNothing);
      final access = inDialog(
        find.widgetWithText(ListTile, 'Institut Plateau'),
      );
      expect(
        find.descendant(of: access, matching: find.text('Manager · Actif')),
        findsOneWidget,
      );
    });

    testWidgets('every role in the app’s words, every access in words; a '
        'salon with no name reads « Salon »', (t) async {
      await open(
        t,
        answering(
          lookupJson(
            ownedSalons: [],
            memberships: [
              lookupMembership(providerId: 'provider_2', salonName: 'A'),
              lookupMembership(
                providerId: 'provider_3',
                salonName: 'B',
                role: 'reception',
                status: 'invited',
              ),
              lookupMembership(
                providerId: 'provider_4',
                salonName: 'C',
                role: 'staff',
                status: 'revoked',
              ),
              lookupMembership(
                providerId: 'provider_5',
                salonName: null,
                role: 'manager',
              ),
            ],
          ),
        ),
      );
      await search(t, address);

      String under(String name) => t
          .widget<Text>(
            find.descendant(
              of: inDialog(find.widgetWithText(ListTile, name)),
              matching: find.textContaining(' · '),
            ),
          )
          .data!;
      // An active owner row of a salon that is NOT listed as owned stays.
      expect(under('A'), 'Propriétaire · Actif');
      expect(under('B'), 'Réception · Invitation en attente');
      expect(under('C'), 'Collaborateur · Accès retiré');
      expect(under('Salon'), 'Manager · Actif');
    });

    testWidgets('only when there are any: with none, no « Autres accès »', (
      t,
    ) async {
      await open(t, answering(lookupJson(memberships: [lookupMembership()])));
      await search(t, address);

      expect(inDialog(find.text(created)), findsOneWidget, reason: 'scenario');
      expect(find.text('Autres accès'), findsNothing);
      expect(inDialog(find.byType(ListTile)), findsOneWidget);
    });
  });

  // ---------------------------------------------------- to a screen reader

  group('to a screen reader, in every shape of answer: the block, each '
      'heading and each pressable line are separate nodes (SYSTEM.md '
      '§13.4)', () {
    const ownedTitle = 'Salons dont ce compte est propriétaire';
    const othersTitle = 'Autres accès';
    const ownsNone = 'Ce compte n’est propriétaire d’aucun salon.';

    /// The answer [json], found, with the semantics tree on. The caller
    /// disposes the handle at its end.
    Future<SemanticsHandle> found(
      WidgetTester t,
      Map<String, dynamic> json,
    ) async {
      final handle = t.ensureSemantics();
      await open(t, answering(json));
      await search(t, address);
      expect(inDialog(find.text(created)), findsOneWidget, reason: 'scenario');
      return handle;
    }

    /// What a screen reader gets for the widget [f] finds: the node that
    /// carries it.
    SemanticsData node(WidgetTester t, Finder f) =>
        t.getSemantics(f).getSemanticsData();

    /// The block's own node says [label] — announced (a live region) — and
    /// is neither a control nor a heading.
    void expectBlock(WidgetTester t, String label) {
      final data = node(
        t,
        find.ancestor(
          of: find.text(created),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        ),
      );
      expect(data.label, label, reason: 'the block’s own words, and no more');
      expect(data.flagsCollection.isLiveRegion, isTrue);
      expect(
        data.hasAction(SemanticsAction.tap),
        isFalse,
        reason: 'the block takes no press',
      );
      expect(data.flagsCollection.isButton, isFalse);
      expect(data.flagsCollection.isHeader, isFalse);
      expect(data.headingLevel, 0, reason: 'the block is no heading');
    }

    /// [title] is a node of its own: a heading of the second level, and
    /// nothing else.
    void expectHeading(WidgetTester t, String title) {
      final data = node(t, inDialog(find.text(title)));
      expect(data.label, title, reason: 'the heading alone');
      expect(data.flagsCollection.isHeader, isTrue);
      expect(data.headingLevel, 2);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      expect(data.flagsCollection.isButton, isFalse);
      expect(data.flagsCollection.isLiveRegion, isFalse);
    }

    /// The line of [salon] is a node of its own: a button, named [label].
    void expectLine(WidgetTester t, String salon, String label) {
      final data = node(t, inDialog(find.widgetWithText(ListTile, salon)));
      expect(data.label, label, reason: 'the line alone');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isHeader, isFalse);
      expect(data.headingLevel, 0);
      expect(data.flagsCollection.isLiveRegion, isFalse);
    }

    testWidgets('one owned salon and no other access — the ordinary Pro '
        'account: the block says « Compte créé le … » and takes no press; '
        'the heading is a heading; the salon is a button named by its name '
        'and its status, and pressing THAT opens it', (t) async {
      final handle = await found(
        t,
        lookupJson(memberships: [lookupMembership()]),
      );
      expect(find.text(othersTitle), findsNothing, reason: 'the scenario');

      expectBlock(t, created);
      expectHeading(t, ownedTitle);
      expectLine(t, 'Beauté Divine', 'Beauté Divine\nActif');

      t.semantics.tap(find.semantics.byLabel('Beauté Divine\nActif'));
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(
        t
            .widget<AdminProviderDetailScreen>(
              find.byType(AdminProviderDetailScreen),
            )
            .id,
        'provider_1',
      );
      handle.dispose();
    });

    testWidgets('owns none and one other access: the block says « Compte '
        'créé le … » and the owns-none sentence, and takes no press; two '
        'headings; the access is a button named by its salon, its role and '
        'its access', (t) async {
      final handle = await found(
        t,
        lookupJson(
          ownedSalons: [],
          memberships: [
            lookupMembership(
              providerId: 'provider_7',
              salonName: 'Institut Plateau',
              role: 'manager',
            ),
          ],
        ),
      );

      expectBlock(t, '$created\n$ownsNone');
      expectHeading(t, ownedTitle);
      expectHeading(t, othersTitle);
      expectLine(t, 'Institut Plateau', 'Institut Plateau\nManager · Actif');
      handle.dispose();
    });

    testWidgets('two owned salons and no other access: the block is no '
        'heading; one heading; two buttons', (t) async {
      final handle = await found(
        t,
        lookupJson(
          ownedSalons: [
            {'id': 'provider_1', 'name': 'Beauté Divine', 'status': 'active'},
            {'id': 'provider_2', 'name': 'Institut', 'status': 'suspended'},
          ],
          memberships: [],
        ),
      );

      expectBlock(t, created);
      expectHeading(t, ownedTitle);
      expectLine(t, 'Beauté Divine', 'Beauté Divine\nActif');
      expectLine(t, 'Institut', 'Institut\nSuspendu');
      handle.dispose();
    });

    testWidgets('an owned salon whose record is gone, beside a live one: '
        '« Salon introuvable » is the block’s own text — not a button — and '
        'the live salon is its own', (t) async {
      final handle = await found(
        t,
        lookupJson(
          ownedSalons: [
            {'id': 'provider_404', 'name': null, 'status': null},
            {'id': 'provider_1', 'name': 'Beauté Divine', 'status': 'active'},
          ],
          memberships: [],
        ),
      );

      expectBlock(t, '$created\nSalon introuvable');
      expectHeading(t, ownedTitle);
      expectLine(t, 'Beauté Divine', 'Beauté Divine\nActif');
      handle.dispose();
    });

    testWidgets('one owned salon and one other access — the usual fixture: '
        'the same nodes', (t) async {
      final handle = await found(t, lookupJson());

      expectBlock(t, created);
      expectHeading(t, ownedTitle);
      expectHeading(t, othersTitle);
      expectLine(t, 'Beauté Divine', 'Beauté Divine\nActif');
      expectLine(t, 'Institut Plateau', 'Institut Plateau\nManager · Actif');
      handle.dispose();
    });
  });

  // ------------------------------------------------------------- a press

  group('a press (§2.8)', () {
    testWidgets('an owned salon: the dialog closes, then the salon’s page '
        'opens — over the list, which is read again on the way back', (
      t,
    ) async {
      final server = FakeAdminServer();
      await open(t, server);
      await search(t, address);
      final reads = server.to(list).length;

      await t.tap(inDialog(find.text('Beauté Divine')));
      await t.pumpAndSettle();

      expect(dialog(), findsNothing);
      expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
      final page = t.widget<AdminProviderDetailScreen>(
        find.byType(AdminProviderDetailScreen),
      );
      expect(page.id, 'provider_1');
      expect(server.to('/admin/providers/provider_1'), hasLength(1));
      // The focus is the salon page's: the list under it did not take it
      // back for its button.
      expect(
        Focus.of(
          t.element(find.text(kFindByEmail, skipOffstage: false)),
        ).hasPrimaryFocus,
        isFalse,
      );
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<AdminProvidersScreen>(),
        isNull,
      );

      GoRouter.of(t.element(find.byType(AdminProviderDetailScreen))).pop();
      await t.pumpAndSettle();
      expect(find.byType(AdminProvidersScreen), findsOneWidget);
      expect(dialog(), findsNothing, reason: 'it was closed, not covered');
      // Back on the list, the button has the focus, as after « Fermer ».
      expect(lookupButton(t).hasPrimaryFocus, isTrue);
      expect(server.to(list), hasLength(reads + 1), reason: 'the list’s way');
    });

    testWidgets('another access: its salon’s page', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await search(t, address);

      await t.tap(inDialog(find.text('Institut Plateau')));
      await t.pumpAndSettle();

      expect(dialog(), findsNothing);
      expect(
        t
            .widget<AdminProviderDetailScreen>(
              find.byType(AdminProviderDetailScreen),
            )
            .id,
        'provider_7',
      );
    });
  });

  // ------------------------------------------------------- body, not URL

  group('the address is sent in the body, never in a web address (§2.8, '
      '§6)', () {
    testWidgets('one POST, the address in its JSON body, trimmed; no request '
        'of the session carries it — nor an « @ » — in its address', (t) async {
      final server = FakeAdminServer();
      await open(t, server);
      await enter(t, '  Awa@Example.com ');

      final sent = server.to(kLookupPath);
      expect(sent, hasLength(1), reason: 'Enter submits, once');
      expect(sent.single.method, 'POST');
      expect(sent.single.url.query, isEmpty);
      expect(server.lookupBodies, [
        {'email': 'Awa@Example.com'},
      ]);
      for (final uri in server.uris) {
        final whole = Uri.decodeFull('$uri').toLowerCase();
        expect(whole, isNot(contains('@')), reason: '$uri');
        expect('$uri'.toLowerCase(), isNot(contains('%40')), reason: '$uri');
        expect(whole, isNot(contains('example.com')), reason: '$uri');
      }
    });

    testWidgets('…and it is never put in the list’s search', (t) async {
      final server = FakeAdminServer();
      final p = await open(t, server);
      await search(t, address);
      await t.tap(closeButton());
      await t.pumpAndSettle();

      expect(p.providers.query, isEmpty);
      expect([for (final q in server.providersQueries) q.q], everyElement(''));
    });
  });

  // -------------------------------------------------------------- layout

  group('at 200 % text, and in the narrow window (§2.8, SYSTEM.md §13)', () {
    const longWord = 'Anticonstitutionnellement';
    final long = lookupJson(
      ownedSalons: [
        {
          'id': 'provider_1',
          'name': 'Institut de Beauté et Bien-être Aminata Kouassi',
          'status': 'suspended',
        },
        {'id': 'provider_404', 'name': null, 'status': null},
        // One word nearly as wide as the dialog at 2×: beside its pill it
        // would break; the pill goes under it instead.
        {'id': 'provider_3', 'name': longWord, 'status': 'suspended'},
      ],
      memberships: [
        lookupMembership(
          providerId: 'provider_7',
          salonName: 'Coiffure Internationale du Plateau',
          role: 'staff',
          status: 'invited',
        ),
      ],
    );

    for (final (size, scale) in [
      (kConsoleNarrow, 1.0),
      (kConsoleNarrow, 2.0),
      (kConsoleWide, 2.0),
    ]) {
      final at = '${size.width.toInt()} dp × $scale×';
      testWidgets('$at: nothing overflows, no word is broken, the block is '
          'brought into view, and every target is 48 dp and named', (t) async {
        await open(t, answering(long), size: size, scale: scale);
        await enter(t, address);
        expect(t.takeException(), isNull);

        for (final words in [
          'Trouver un compte Pro par e-mail',
          created,
          'Salons dont ce compte est propriétaire',
          'Institut de Beauté et Bien-être Aminata Kouassi',
          longWord,
          'Salon introuvable',
          'Autres accès',
          'Coiffure Internationale du Plateau',
          'Collaborateur · Invitation en attente',
        ]) {
          expectNoMidWordBreak(t, words, at, within: dialog());
        }
        // Each pill is whole: one line.
        final line = t.getSize(inDialog(find.text('Autres accès')));
        final pills = inDialog(find.text('Suspendu'));
        expect(pills, findsNWidgets(2));
        for (final pill in t.widgetList(pills)) {
          expect(
            t.getSize(find.byWidget(pill)).height,
            lessThan(line.height * 1.5),
          );
        }

        // The block took the focus, and is on screen.
        final window = Offset.zero & size;
        expect(
          window.contains(t.getTopLeft(inDialog(find.text(created)))),
          isTrue,
        );
        // The buttons stay in the window, whatever the result's height.
        expect(window.contains(t.getCenter(submitButton())), isTrue);
        expect(window.contains(t.getCenter(closeButton())), isTrue);

        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      });
    }

    testWidgets('the dialog alone, in a host narrower than any console '
        'window (480 dp × 2×): the pill goes under a name it has no room '
        'beside, and the name is whole', (t) async {
      pinSurface(t, size: const Size(480, 1600), scale: 2);
      final asked = <String>[];
      await t.pumpWidget(
        wrapApp(
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAccountLookupDialog(
                  context,
                  onOpenSalon: (_) {},
                  // The call it asks through, handed in: no store, no server.
                  find: (email) async {
                    asked.add(email);
                    return ApiResponse.success(
                      AdminProviderAccountLookup.fromJson(long),
                    );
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
      await enter(t, address);
      expect(t.takeException(), isNull);
      expect(asked, [address]);

      expectNoMidWordBreak(t, longWord, '480 dp × 2×', within: dialog());
      final name = t.getRect(inDialog(find.text(longWord)));
      final pill = t.getRect(
        find.descendant(
          of: inDialog(find.widgetWithText(ListTile, longWord)),
          matching: find.byType(StatusChip),
        ),
      );
      expect(pill.top, greaterThanOrEqualTo(name.bottom));
      expect(pill.left, name.left);
    });

    testWidgets('in a short window the block starts under the fold: found, '
        'it is scrolled into view with the focus it takes', (t) async {
      await open(t, answering(long), size: const Size(840, 420), scale: 2);
      expect(t.takeException(), isNull);
      await enter(t, address);
      expect(t.takeException(), isNull);

      expect(FocusManager.instance.primaryFocus?.debugLabel, resultNode);
      expect(inDialog(find.text(created)).hitTestable(), findsOneWidget);
      // The field went up, out of the dialog's window, to make the room.
      expect(fieldFinder().hitTestable(), findsNothing);
    });
  });
}
