import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/account_erase_dialog.dart';
import 'package:myweli/screens/admin/widgets/client_erase.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../a11y/_a11y.dart';
import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';

/// « Effacer le compte » of a client, click by click
/// (docs/design/admin-clients-page-erase.md §2.9, §2.10, §8.5 items 9 and 11),
/// on the client's real page and a scripted server. What the store holds after
/// each outcome is `test/unit/admin_client_store_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const page = '$list/user_1';
  const other = '$list/user_2';
  const path = '$page/erase';
  const salonPage = '/admin/providers/provider_9';
  const caseRef = 'MWC-AB12CD';
  const password = 'mot-de-passe-de-test';

  const reason = 'Motif (obligatoire)';
  const request = 'Demande vérifiée du client';
  const testAccount = 'Compte de test de MyWeli';
  const caseLabel = 'Numéro de dossier (obligatoire)';
  const emailLabel = 'Adresse e-mail du compte (obligatoire)';
  const passwordLabel = 'Votre mot de passe admin (obligatoire)';
  const confirm = 'Effacer définitivement';
  const effect =
      'L’effacement est définitif. Le profil, les connexions, les favoris et '
      'les captures d’acompte sont supprimés. Les rendez-vous et les avis '
      'restent, sans son nom.';
  const wrongAddress = 'Ce n’est pas l’adresse de ce compte.';
  const wrongPassword =
      'Mot de passe incorrect. Après 5 erreurs, la connexion à la console est '
      'bloquée 15 minutes.';
  const unverified =
      'L’adresse de ce compte n’est pas vérifiée : elle ne prouve pas qui '
      'demande. Effacement refusé pour ce motif.';
  const notSeen =
      'Pas de réponse, et le compte existe encore. L’effacement est peut-être '
      'en cours : attendez une minute, puis confirmez de nouveau. C’est sans '
      'risque.';
  const notRead =
      'Pas de réponse. Le compte est peut-être effacé. Vous pouvez confirmer '
      'de nouveau : c’est sans risque.';
  const checking = 'Pas de réponse : vérification en cours…';
  const doneBar = 'Compte effacé';
  const goneBar = 'Ce compte n’existe plus : il est effacé.';
  const underway = 'Un effacement de ce compte est en cours.';
  const stuck =
      'Ce client ne peut pas annuler ses rendez-vous à venir tant qu’il est '
      'banni. Réactivez le compte pour qu’il puisse le faire.';

  late FakeAdminServer server;
  late ConsoleProviders p;

  Map<String, dynamic> client({
    String id = 'user_1',
    String? name = 'Awa Koné',
    String email = kClientEmail,
    String status = 'active',
    List<Map<String, dynamic>> openDisputes = const [],
  }) => clientDetailJson(
    row: clientRow(id: id, name: name, email: email, status: status),
    openDisputes: openDisputes,
    suspension: status == 'banned' ? suspensionJson() : null,
  );
  void answer(Map<String, dynamic> detail, {String id = 'user_1'}) =>
      server.clientDetail[id] = jsonResponse(detail);

  setUp(() {
    server = FakeAdminServer();
    server.users = jsonResponse(
      clientsPage(
        items: [
          clientRow(),
          clientRow(id: 'user_2', name: 'Bintou Traoré'),
        ],
      ),
    );
    answer(
      client(id: 'user_2', name: 'Bintou Traoré'),
      id: 'user_2',
    );
  });

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder field(String label) => inDialog(
    find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is AppTextField && w.semanticsLabel == label,
      ),
      matching: find.byType(TextField),
    ),
  );
  Finder choice(String label) =>
      inDialog(find.widgetWithText(RadioListTile<String>, label));
  Finder cancel() => inDialog(find.widgetWithText(TextButton, 'Annuler'));
  // The dialog's last button, also while a loader stands for its label.
  Finder submit() => inDialog(
    find.byWidgetPredicate(
      (w) =>
          w is TextButton &&
          (w.child is BrandLoader ||
              w.child is Text && (w.child! as Text).data == confirm),
    ),
  );
  Finder bar(String label) =>
      find.byWidgetPredicate((w) => w is AppButton && w.text == label);
  Finder feedback(String words) => inDialog(
    find.descendant(
      of: find.byType(InlineFeedback),
      matching: find.text(words),
    ),
  );
  List<String> said(WidgetTester t) => [
    for (final w in t.widgetList<Text>(inDialog(find.byType(Text))))
      w.data ?? '',
  ];
  String typed(WidgetTester t, String label) =>
      t.widget<TextField>(field(label)).controller!.text;
  String? fault(WidgetTester t, String label) =>
      t.widget<TextField>(field(label)).decoration!.errorText;
  int reads() => server.requests
      .where((r) => r.method == 'GET' && r.url.path == page)
      .length;

  bool focused(WidgetTester t, Finder f) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null) return false;
    final root = t.element(f);
    var inside = identical(at, root);
    at.visitAncestorElements((e) {
      inside = inside || identical(e, root);
      return !inside;
    });
    return inside;
  }

  String? focusName() => FocusManager.instance.primaryFocus?.debugLabel;

  /// The one bar shown: its words and its kind's colour.
  void expectBar(WidgetTester t, String words, SnackKind kind) {
    final shown = find.byType(SnackBar);
    expect(shown, findsOneWidget);
    expect(
      find.descendant(of: shown, matching: find.text(words)),
      findsOneWidget,
    );
    expect(t.widget<SnackBar>(shown).backgroundColor, kind.color);
  }

  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
  }

  Future<void> openDialog(WidgetTester t) async {
    server.requests.clear();
    await press(t, bar('Effacer le compte'));
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario');
  }

  /// The client's page over the list, with the dialog open.
  Future<void> open(
    WidgetTester t, {
    Map<String, dynamic>? detail,
    Size size = const Size(1400, 1100),
  }) async {
    answer(detail ?? client());
    p = await pumpConsole(
      t,
      server,
      location: list,
      size: size,
      before: (p) => p.auth.restore(),
    );
    await t.tap(find.text('Awa Koné').first);
    await t.pumpAndSettle();
    expect(openPages(t), [list, page], reason: 'the scenario');
    await openDialog(t);
  }

  /// Fills every field, for a client's request.
  Future<void> fill(WidgetTester t, {String email = kClientEmail}) async {
    await press(t, choice(request));
    await t.pump();
    await t.enterText(field(caseLabel), caseRef);
    await t.enterText(field(emailLabel), email);
    await t.enterText(field(passwordLabel), password);
    await t.pump();
  }

  /// Presses the dialog's button with the keyboard: the focus is on it, so
  /// that only the dialog can send it elsewhere.
  Future<void> send(WidgetTester t, {bool settle = true}) async {
    Focus.of(t.element(inDialog(find.text(confirm)))).requestFocus();
    await t.pump();
    expect(focusName(), 'FormDialog submit', reason: 'the scenario');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    settle ? await t.pumpAndSettle() : await frames(t);
  }

  /// The dialog stays, usable: the password is empty, the rest is as typed.
  void expectKept(WidgetTester t, {String email = kClientEmail}) {
    expect(dialog(), findsOneWidget);
    expect(typed(t, passwordLabel), isEmpty);
    expect(typed(t, caseLabel), caseRef);
    expect(typed(t, emailLabel), email);
    expect(
      t.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue,
      'support_request',
    );
    for (final label in [caseLabel, emailLabel, passwordLabel]) {
      expect(t.widget<TextField>(field(label)).enabled, isTrue);
    }
    expect(t.widget<TextButton>(submit()).onPressed, isNotNull);
    expect(find.byType(SnackBar), findsNothing);
  }

  group('what it holds', () {
    testWidgets('what goes and what stays, two reasons, the address and the '
        'password; nothing filled in, no reason chosen, the focus on the '
        'first; the button is destructive', (t) async {
      await open(t);
      expect(said(t), [
        'Effacer le compte d’Awa Koné ?',
        effect,
        reason,
        request,
        testAccount,
        emailLabel,
        passwordLabel,
        'Annuler',
        confirm,
      ]);
      expect(
        t
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        isNull,
      );
      expect(focused(t, choice(request)), isTrue);
      expect(typed(t, emailLabel), isEmpty);
      expect(typed(t, passwordLabel), isEmpty);
      expect(t.widget<FormDialog>(dialog()).isDestructive, isTrue);
    });

    testWidgets('the password is hidden, with no way to show it and nothing '
        'offered to fill it in', (t) async {
      await open(t);
      final f = t.widget<TextField>(field(passwordLabel));
      expect(f.obscureText, isTrue);
      expect(f.decoration!.suffixIcon, isNull);
      expect(f.autofillHints, isNull);
      expect(f.restorationId, isNull);
      expect(t.widget<TextField>(field(emailLabel)).autofillHints, isNull);
    });

    testWidgets('a banned client: nothing keeps them from coming back', (
      t,
    ) async {
      await open(t, detail: client(status: 'banned'));
      expect(
        said(t)[2],
        'Ce client est banni. Rien n’est gardé pour l’empêcher de créer un '
        'nouveau compte.',
      );
    });

    for (final (name, title) in [
      ('Bintou Traoré', 'Effacer le compte de Bintou Traoré ?'),
      (' ', 'Effacer ce compte ?'),
      (null, 'Effacer ce compte ?'),
    ]) {
      testWidgets('the title for « $name »: « $title »', (t) async {
        await open(t, detail: client(name: name));
        expect(said(t).first, title);
      });
    }

    testWidgets('a screen reader hears each field by its label, once, and the '
        'reason’s heading', (t) async {
      final handle = t.ensureSemantics();
      await open(t);
      await press(t, choice(request));
      await t.pumpAndSettle();
      for (final label in [caseLabel, emailLabel, passwordLabel]) {
        expect(find.semantics.byLabel(RegExp(RegExp.escape(label))), findsOne);
        expect(t.getSemantics(field(label)), isSemantics(isTextField: true));
      }
      expect(
        t.getSemantics(field(passwordLabel)),
        isSemantics(isObscured: true),
      );
      expect(
        t
            .getSemantics(inDialog(find.text(reason)))
            .getSemanticsData()
            .headingLevel,
        2,
      );
      handle.dispose();
    });
  });

  group('the case number', () {
    testWidgets('asked for with a client’s request only; typed or pasted, it '
        'is trimmed and put in capitals', (t) async {
      await open(t);
      expect(field(caseLabel), findsNothing);
      await press(t, choice(request));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(field(caseLabel)).decoration!.hintText,
        'MWC-XXXXXX',
      );
      await t.enterText(field(caseLabel), '  mwc-ab12cd ');
      await t.pump();
      expect(typed(t, caseLabel), caseRef);
      await t.enterText(field(emailLabel), kClientEmail);
      await t.enterText(field(passwordLabel), password);
      await send(t);
      expect(server.eraseBodies.single['caseRef'], caseRef);
    });

    testWidgets('typed, then the other reason chosen: the field goes with '
        'what it held, and it is not sent', (t) async {
      await open(t);
      await fill(t);
      await press(t, choice(testAccount));
      await t.pumpAndSettle();
      expect(field(caseLabel), findsNothing);
      await press(t, choice(request));
      await t.pumpAndSettle();
      expect(typed(t, caseLabel), isEmpty);
      await t.enterText(field(caseLabel), caseRef);
      await press(t, choice(testAccount));
      await t.pumpAndSettle();
      await send(t);
      expect(server.eraseBodies.single, {
        'confirmEmail': kClientEmail,
        'reason': 'test_account',
        'password': password,
      });
    });

    for (final wrong in [
      '',
      'MWC-AB12C',
      'MWC-AB12CDE',
      'AB12CD',
      'XMWC-AB12CD',
      'MWP-AB12CD',
    ]) {
      testWidgets('« $wrong » is not one: said under it, nothing sent', (
        t,
      ) async {
        await open(t);
        await fill(t);
        await t.enterText(field(caseLabel), wrong);
        await send(t);
        expect(
          fault(t, caseLabel),
          'Numéro attendu : MWC- suivi de 6 lettres ou chiffres.',
        );
        expect(focused(t, field(caseLabel)), isTrue);
        expect(server.requests, isEmpty);
      });
    }
  });

  group('before anything leaves', () {
    testWidgets('all empty: each fault under its own field, the focus on the '
        'reasons; the first is chosen, it goes to the case number', (t) async {
      await open(t);
      await send(t);
      expect(feedback('Choisissez un motif.'), findsOneWidget);
      expect(fault(t, emailLabel), 'Saisissez l’adresse du compte, en entier.');
      expect(fault(t, passwordLabel), 'Indiquez votre mot de passe.');
      expect(focused(t, choice(request)), isTrue);

      await press(t, choice(request));
      await t.pumpAndSettle();
      expect(feedback('Choisissez un motif.'), findsNothing);
      await send(t);
      expect(fault(t, caseLabel), startsWith('Numéro attendu'));
      expect(fault(t, emailLabel), isNotNull);
      expect(fault(t, passwordLabel), isNotNull);
      expect(focused(t, field(caseLabel)), isTrue);
      expect(server.requests, isEmpty);
    });

    testWidgets('another address: said at once, and no try of the password is '
        'spent; it is corrected in place', (t) async {
      await open(t);
      await fill(t, email: 'autre@example.com');
      await send(t);
      expect(fault(t, emailLabel), wrongAddress);
      expect(focused(t, field(emailLabel)), isTrue);
      expect(server.requests, isEmpty);
      // Nothing was answered: the password is still there.
      expect(typed(t, passwordLabel), password);
      await t.enterText(field(emailLabel), kClientEmail);
      await t.pump();
      expect(fault(t, emailLabel), isNull);
    });

    testWidgets('capitals and spaces around the address do not count', (
      t,
    ) async {
      await open(t);
      await fill(t, email: '  AWA.Kone@Example.com ');
      await send(t);
      expect(server.eraseBodies.single['confirmEmail'], 'AWA.Kone@Example.com');
    });

    testWidgets('Entrée in a field submits', (t) async {
      await open(t);
      await fill(t);
      await t.showKeyboard(field(emailLabel));
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(server.eraseBodies, hasLength(1));
    });
  });

  testWidgets('while it is out: the loader, everything disabled, and no way '
      'to close it', (t) async {
    final wait = Completer<void>();
    server.hold(path, wait.future);
    await open(t);
    await fill(t);
    await send(t, settle: false);
    expect(inDialog(find.byType(BrandLoader)), findsOneWidget);
    expect(t.widget<TextButton>(cancel()).onPressed, isNull);
    for (final label in [caseLabel, emailLabel, passwordLabel]) {
      expect(t.widget<TextField>(field(label)).enabled, isFalse);
    }
    expect(
      t.widget<RadioListTile<String>>(choice(testAccount)).enabled,
      isFalse,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.tapAt(const Offset(10, 10));
    await frames(t);
    expect(dialog(), findsOneWidget);
    expect(find.text(checking), findsNothing);
    wait.complete();
    await t.pumpAndSettle();
    expect(dialog(), findsNothing);
    expect(server.eraseBodies, hasLength(1));
  });

  for (final (how, cancelled) in [
    ('« Annuler »', (WidgetTester t) => press(t, cancel())),
    ('Échap', (WidgetTester t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
  ]) {
    testWidgets('$how: nothing sent, nothing said, the focus back on the '
        'button', (t) async {
      await open(t);
      await cancelled(t);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(server.requests, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(focused(t, bar('Effacer le compte')), isTrue);
    });
  }

  group('erased', () {
    /// Every frame until the list stands: the page never says that its
    /// client does not exist.
    Future<void> toTheList(WidgetTester t) async {
      await press(t, submit());
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(find.text('Client introuvable'), findsNothing);
      }
      await t.pumpAndSettle();
    }

    for (final (what, set, words, kind) in [
      ('204', () {}, doneBar, SnackKind.success),
      (
        'already gone',
        () => server.erase = refusal(404, 'not_found'),
        goneBar,
        SnackKind.info,
      ),
    ]) {
      testWidgets('$what: the list, read again, its bar, the focus on '
          '« Rafraîchir »; the row is gone', (t) async {
        set();
        await open(t);
        await fill(t);
        server.users = jsonResponse(
          clientsPage(
            items: [clientRow(id: 'user_2', name: 'Bintou Traoré')],
          ),
        );
        await toTheList(t);
        expect(dialog(), findsNothing);
        expect(openPages(t), [list]);
        expect(find.byType(AdminUserDetailScreen), findsNothing);
        expectBar(t, words, kind);
        expect(find.text('Awa Koné'), findsNothing);
        expect(find.text('Bintou Traoré'), findsWidgets);
        expect(focusName(), 'Rafraîchir');
        expect(server.eraseBodies.single, {
          'confirmEmail': kClientEmail,
          'reason': 'support_request',
          'caseRef': caseRef,
          'password': password,
        });
        expect(server.to(list), hasLength(1));
        expect(reads(), 0);
      });
    }

    testWidgets('from an address typed by hand: the list takes the place of '
        'the page', (t) async {
      answer(client());
      p = await pumpConsole(
        t,
        server,
        location: page,
        size: const Size(1400, 1100),
        before: (p) => p.auth.restore(),
      );
      await openDialog(t);
      await fill(t);
      await toTheList(t);
      expect(openPages(t), [list]);
      expectBar(t, doneBar, SnackKind.success);
      expect(focusName(), 'Rafraîchir');
      expect(server.to(list), hasLength(1));
    });

    testWidgets('with a salon’s page between the two: the list alone, read '
        'again', (t) async {
      answer(client());
      p = await pumpConsole(
        t,
        server,
        location: list,
        size: const Size(1400, 1100),
        before: (p) => p.auth.restore(),
      );
      for (final at in [salonPage, page]) {
        unawaited(t.element(find.byType(Scaffold).last).push(at));
        await t.pumpAndSettle();
      }
      expect(openPages(t), [list, salonPage, page], reason: 'the scenario');
      await openDialog(t);
      await fill(t);
      await toTheList(t);
      expect(openPages(t), [list]);
      expectBar(t, doneBar, SnackKind.success);
      expect(server.to(list), isNotEmpty);
    });
  });

  group('refused', () {
    for (final (code, status, words, focus) in [
      ('email_unverified', 409, unverified, 'motif de l’effacement'),
      (
        'demo_account_locked',
        403,
        'Compte de revue des stores : il ne peut être ni banni ni effacé ici.',
        'FormDialog submit',
      ),
      (
        'locked_out',
        429,
        'Trop de tentatives. Réessayez plus tard.',
        'mot de passe admin',
      ),
      (
        'throttle_unavailable',
        503,
        'Service momentanément indisponible. Réessayez dans un instant.',
        'mot de passe admin',
      ),
      ('invalid_input', 400, 'Données invalides.', 'motif de l’effacement'),
      ('invalid_body', 400, 'Données invalides.', 'motif de l’effacement'),
      ('forbidden', 403, 'Action non autorisée.', 'mot de passe admin'),
    ]) {
      testWidgets('$code: in the dialog; the password is emptied, the rest '
          'kept; one request, no read', (t) async {
        server.erase = refusal(status, code);
        await open(t);
        await fill(t);
        await send(t);
        expectKept(t);
        expect(feedback(words), findsOneWidget);
        expect(focusName(), focus);
        expect(server.requests, hasLength(1));
      });
    }

    testWidgets('« refusé pour ce motif » leaves with that reason', (t) async {
      server.erase = refusal(409, 'email_unverified');
      await open(t);
      await fill(t);
      await send(t);
      await press(t, choice(testAccount));
      await t.pumpAndSettle();
      expect(find.text(unverified), findsNothing);
    });

    testWidgets('a wrong password: under it, focused, emptied; one press is '
        'one request', (t) async {
      server.erase = refusal(403, 'wrong_password');
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      expect(fault(t, passwordLabel), wrongPassword);
      expect(focused(t, field(passwordLabel)), isTrue);
      expect(server.requests, hasLength(1));
      await t.enterText(field(passwordLabel), 'un-autre');
      await t.pump();
      expect(fault(t, passwordLabel), isNull);
      server.erase = http.Response('', 204);
      await send(t);
      expect(server.eraseBodies.last['password'], 'un-autre');
      expectBar(t, doneBar, SnackKind.success);
    });

    // Ctrl+Z, ⌘Z on a Mac: a text field keeps what it held, half a second
    // after it was typed.
    for (final (how, set) in <(String, void Function())>[
      ('refused', () => server.erase = clientRefusal('wrong_password')),
      ('no answer', () => server.unreachable.add(path)),
    ]) {
      testWidgets(
        '$how: undoing does not bring the password back',
        (t) async {
          set();
          await open(t);
          await fill(t);
          await t.pump(const Duration(seconds: 1));
          await send(t);
          await t.pump(const Duration(seconds: 1));
          expect(focused(t, field(passwordLabel)), isTrue);
          for (final key in [
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.metaLeft,
          ]) {
            await t.sendKeyDownEvent(key);
            await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
            await t.sendKeyUpEvent(key);
            await t.pump(const Duration(seconds: 1));
            expect(typed(t, passwordLabel), isEmpty, reason: '$key');
          }
          // The field that took its place is typed in and sent as the first.
          server
            ..unreachable.clear()
            ..erase = http.Response('', 204);
          await t.enterText(field(passwordLabel), 'un-autre');
          await send(t);
          expect(server.eraseBodies.last['password'], 'un-autre');
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.windows,
          TargetPlatform.macOS,
        }),
      );
    }

    testWidgets('a 401 is never a wrong password', (t) async {
      server.respond = (r) => r.url.path.endsWith('/refresh')
          ? jsonResponse({'accessToken': 't2', 'refreshToken': 'r2'})
          : r.url.path == path
          ? refusal(401, 'wrong_password')
          : null;
      await open(t);
      await fill(t);
      await send(t);
      expect(find.text(wrongPassword), findsNothing);
    });

    testWidgets('the account’s address has changed: under the address, '
        'focused; the one it has by now is then for the server to compare', (
      t,
    ) async {
      server.erase = clientRefusal('confirmation_mismatch');
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      expect(fault(t, emailLabel), wrongAddress);
      expect(focused(t, field(emailLabel)), isTrue);
      expect(server.requests, hasLength(1));
      server.erase = http.Response('', 204);
      await t.enterText(field(emailLabel), 'awa.nouvelle@example.com');
      await t.enterText(field(passwordLabel), password);
      await send(t);
      expect(
        server.eraseBodies.last['confirmEmail'],
        'awa.nouvelle@example.com',
      );
      expectBar(t, doneBar, SnackKind.success);
    });

    testWidgets('no route handled it, and nothing answered the renewal: no '
        'connection, and nothing is read', (t) async {
      server.respond = (r) =>
          r.url.path == path ? refusal(401, 'unauthorized') : null;
      server.unreachable.add('/admin/auth/refresh');
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      expect(feedback('Pas de connexion. Réessayez.'), findsOneWidget);
      expect(focusName(), 'mot de passe admin');
      expect(reads(), 0);
    });

    testWidgets('the renewal answered without a session: an error, and '
        'nothing is read', (t) async {
      server.respond = (r) => r.url.path == path
          ? refusal(401, 'unauthorized')
          : r.url.path.endsWith('/refresh')
          ? refusal(500, 'internal')
          : null;
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      expect(feedback('Une erreur est survenue. Réessayez.'), findsOneWidget);
      expect(focusName(), 'mot de passe admin');
      expect(reads(), 0);
    });
  });

  group('blocked by bookings to come', () {
    http.Response blocked(int shown, {int? total}) =>
        refusal(409, 'future_bookings', {
          'bookings': [
            for (var i = 0; i < shown; i++)
              bookingJson(
                id: 'a$i',
                at: '2027-01-${10 + i}T09:00:00.000Z',
                status: i == 0 ? 'pending' : 'confirmed',
                salon: i == 1
                    ? null
                    : bookingSalonJson(
                        name: 'Salon $i',
                        timezone: i == 0 ? 'Europe/Paris' : null,
                      ),
              ),
          ],
          'total': total ?? shown,
        });

    testWidgets('several: the number, then each with its hour in its salon’s '
        'zone, its status and its salon; the block has the focus', (t) async {
      server.erase = blocked(3);
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      final all = said(t);
      expect(all.sublist(all.indexOf(passwordLabel) + 1), [
        'Effacement refusé : 3 rendez-vous à venir. Le client peut les '
            'annuler. Le salon peut seulement refuser ceux qu’il n’a pas '
            'encore confirmés.',
        '10 janv. 2027 à 10:00',
        'En attente',
        'Salon 0',
        '11 janv. 2027 à 09:00',
        'Confirmé',
        'Salon introuvable',
        '12 janv. 2027 à 09:00',
        'Confirmé',
        'Salon 2',
        'Annuler',
        confirm,
      ]);
      expect(focusName(), 'ce qui bloque l’effacement');
      expect(
        inDialog(find.widgetWithText(TextButton, 'Salon introuvable')),
        findsNothing,
      );
      expect(server.requests, hasLength(1));
    });

    testWidgets('one', (t) async {
      server.erase = blocked(1);
      await open(t);
      await fill(t);
      await send(t);
      expect(
        feedback(
          'Effacement refusé : 1 rendez-vous à venir. Le client peut '
          'l’annuler. Le salon peut seulement le refuser s’il ne l’a pas '
          'encore confirmé.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('more than 20: the first 20, out of the server’s number', (
      t,
    ) async {
      server.erase = blocked(20, total: 23);
      await open(t);
      await fill(t);
      await send(t);
      expect(
        feedback(
          'Effacement refusé : 23 rendez-vous à venir. Le client peut les '
          'annuler. Le salon peut seulement refuser ceux qu’il n’a pas encore '
          'confirmés.',
        ),
        findsOneWidget,
      );
      expect(inDialog(find.text('Les 20 premiers sur 23.')), findsOneWidget);
    });

    // The last hour passed between the server's check and its list (spec
    // §14): nothing is left to cancel, so the sentence asks for a second try,
    // and says nothing of who could cancel, banned or not.
    for (final status in ['active', 'banned']) {
      testWidgets('none left by the time they are listed, a client who is '
          '$status: a sentence of its own, no number and no list', (t) async {
        server.erase = blocked(0);
        await open(t, detail: client(status: status));
        await fill(t);
        await send(t);
        final all = said(t);
        expect(all.sublist(all.indexOf(passwordLabel) + 1), [
          'Effacement refusé : un rendez-vous était encore à venir à '
              'l’instant. Confirmez de nouveau.',
          'Annuler',
          confirm,
        ]);
        expect(find.textContaining('0 rendez-vous'), findsNothing);
      });
    }

    for (final (count, salons) in [
      (
        2,
        'Le salon peut seulement refuser ceux qu’il n’a pas encore confirmés.',
      ),
      (
        1,
        'Le salon peut seulement le refuser s’il ne l’a pas encore confirmé.',
      ),
    ]) {
      testWidgets('a banned client cannot cancel $count: how they could', (
        t,
      ) async {
        server.erase = blocked(count);
        await open(t, detail: client(status: 'banned'));
        await fill(t);
        await send(t);
        expect(
          feedback(
            'Effacement refusé : $count rendez-vous à venir. $stuck $salons',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('a booking is one sentence, then its salon’s link; the '
        'refusal is announced', (t) async {
      final handle = t.ensureSemantics();
      server.erase = blocked(1);
      await open(t);
      await fill(t);
      await send(t);
      expect(
        find.semantics.byLabel(
          'Rendez-vous du 10 janv. 2027 à 10:00. En attente. Salon 0.',
        ),
        findsOne,
      );
      expect(
        t.getSemantics(inDialog(find.textContaining('Effacement refusé'))),
        isSemantics(isLiveRegion: true),
      );
      handle.dispose();
    });

    testWidgets('a salon pressed: the dialog closes, then the salon opens; '
        '« Retour » finds « Effacer le compte »', (t) async {
      server.erase = blocked(1);
      await open(t);
      await fill(t);
      await send(t);
      await press(t, inDialog(find.widgetWithText(TextButton, 'Salon 0')));
      await t.pumpAndSettle();
      expect(openPages(t), [list, page, salonPage]);
      expect(find.byType(FormDialog, skipOffstage: false), findsNothing);
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(openPages(t), [list, page]);
      expect(focused(t, bar('Effacer le compte')), isTrue);
    });

    testWidgets('sent again: the list of before is taken down', (t) async {
      server.erase = blocked(1);
      await open(t);
      await fill(t);
      await send(t);
      server.erase = refusal(403, 'wrong_password');
      await t.enterText(field(passwordLabel), password);
      await send(t);
      expect(find.textContaining('Effacement refusé'), findsNothing);
      expect(fault(t, passwordLabel), wrongPassword);
    });
  });

  group('blocked by an open dispute', () {
    http.Response blocked(List<Map<String, dynamic>> disputes) =>
        refusal(409, 'open_dispute', {'disputes': disputes});

    testWidgets('one: when, the salon as plain text, and the way to it, named '
        'by the booking', (t) async {
      final handle = t.ensureSemantics();
      server.erase = blocked([openDisputeJson()]);
      await open(t);
      await fill(t);
      await send(t);
      expectKept(t);
      final all = said(t);
      expect(all.sublist(all.indexOf(passwordLabel) + 1), [
        'Effacement refusé : un litige est en cours. Résolvez-le d’abord : '
            'l’effacement supprime la preuve d’acompte.',
        '12 janv. 2027 à 09:00',
        'Salon Belle Vue',
        'Voir le litige',
        'Annuler',
        confirm,
      ]);
      expect(focusName(), 'ce qui bloque l’effacement');
      expect(
        find.semantics.byLabel(
          'Voir le litige du rendez-vous du 12 janv. 2027 à 09:00',
        ),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('several', (t) async {
      server.erase = blocked([
        openDisputeJson(),
        openDisputeJson(id: 'd2', appointmentId: 'a2'),
      ]);
      await open(t);
      await fill(t);
      await send(t);
      expect(
        feedback(
          'Effacement refusé : 2 litiges sont en cours. Résolvez-les d’abord : '
          'l’effacement supprime la preuve d’acompte.',
        ),
        findsOneWidget,
      );
      expect(inDialog(find.text('Voir le litige')), findsNWidgets(2));
    });

    testWidgets('« Voir le litige »: the dialog closes, then the dispute '
        'opens; resolved there, « Retour » finds « Effacer le compte »', (
      t,
    ) async {
      server.erase = blocked([openDisputeJson()]);
      await open(t, detail: client(openDisputes: [openDisputeJson()]));
      await fill(t);
      await send(t);
      await press(
        t,
        inDialog(find.widgetWithText(TextButton, 'Voir le litige')),
      );
      await t.pumpAndSettle();
      expect(openPages(t), [list, page, '/admin/disputes/d1']);
      expect(find.byType(FormDialog, skipOffstage: false), findsNothing);
      answer(client());
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(find.text('Voir le litige'), findsNothing, reason: 'resolved');
      expect(focused(t, bar('Effacer le compte')), isTrue);
    });
  });

  group('no answer', () {
    for (final (what, set) in [
      ('the connection drops', () => server.unreachable.add(path)),
      ('a server error', () => server.erase = refusal(500, 'internal')),
      ('a page of HTML', () => server.erase = http.Response('<html>', 502)),
    ]) {
      testWidgets('$what, and the account is still there: said inside; one '
          'erase, one read', (t) async {
        set();
        await open(t);
        await fill(t);
        await send(t);
        expectKept(t);
        expect(feedback(notSeen), findsOneWidget);
        expect(focusName(), 'mot de passe admin');
        expect(server.eraseBodies, hasLength(1));
        expect(reads(), 1);
      });
    }

    testWidgets('it says it is checking, once, in a live region', (t) async {
      final read = Completer<void>();
      server.unreachable.add(path);
      await open(t);
      await fill(t);
      server.hold(page, read.future);
      final handle = t.ensureSemantics();
      await send(t, settle: false);
      expect(feedback(checking), findsOneWidget);
      expect(
        t.getSemantics(find.text(checking)),
        isSemantics(isLiveRegion: true, label: checking),
      );
      handle.dispose();
      read.complete();
      await t.pumpAndSettle();
      expect(find.text(checking), findsNothing);
    });

    testWidgets('and the account is gone: the list says so', (t) async {
      server.unreachable.add(path);
      await open(t);
      await fill(t);
      server.clientDetail.remove('user_1');
      await send(t);
      expect(openPages(t), [list]);
      expectBar(t, goneBar, SnackKind.info);
      expect(focusName(), 'Rafraîchir');
      expect(server.eraseBodies, hasLength(1));
    });

    testWidgets('and the account could not be read', (t) async {
      await open(t);
      await fill(t);
      server.unreachable.addAll([path, page]);
      await send(t);
      expectKept(t);
      expect(feedback(notRead), findsOneWidget);
      expect(focusName(), 'mot de passe admin');
      expect(server.eraseBodies, hasLength(1));
      expect(reads(), 1);
    });

    testWidgets('confirmed again once the first has ended: gone', (t) async {
      server.unreachable.add(path);
      await open(t);
      await fill(t);
      await send(t);
      server.unreachable.clear();
      server.erase = refusal(404, 'not_found');
      await t.enterText(field(passwordLabel), password);
      await send(t);
      expectBar(t, goneBar, SnackKind.info);
      expect(server.eraseBodies, hasLength(2));
    });
  });

  group('the page left while it is out', () {
    const leftDone =
        'L’effacement demandé depuis la fiche que vous avez quittée a abouti.';
    const leftRefused =
        'L’effacement demandé depuis la fiche que vous avez quittée n’a pas '
        'abouti : rouvrez cette fiche.';
    const leftUnanswered =
        'L’effacement demandé depuis la fiche que vous avez quittée est resté '
        'sans réponse : cherchez le compte pour vérifier.';

    for (final (end, set, words, kind) in [
      ('done', () {}, leftDone, SnackKind.success),
      (
        'already gone',
        () => server.erase = refusal(404, 'not_found'),
        leftDone,
        SnackKind.success,
      ),
      (
        'refused',
        () => server.erase = refusal(403, 'wrong_password'),
        leftRefused,
        SnackKind.error,
      ),
      (
        'no answer',
        () => server.unreachable.add(path),
        leftUnanswered,
        SnackKind.error,
      ),
    ]) {
      testWidgets('$end, another client in front: the bar says which page it '
          'is about, the other page stays, nothing is read', (t) async {
        final wait = Completer<void>();
        server.hold(path, wait.future);
        await open(t);
        await fill(t);
        await send(t, settle: false);
        // The browser's back button, then another client.
        final router = GoRouter.of(
          t.element(find.byType(AdminUserDetailScreen)),
        );
        router.go(list);
        await t.pumpAndSettle();
        expect(dialog(), findsNothing, reason: 'the scenario');
        unawaited(router.push(other));
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(
          t.widget<AppButton>(bar('Effacer le compte')).onPressed,
          isNotNull,
          reason: 'that erase is not this client’s',
        );
        server.requests.clear();

        set();
        wait.complete();
        await t.pumpAndSettle();
        expectBar(t, words, kind);
        expect(openPages(t), [list, other]);
        expect(find.text('Bintou Traoré'), findsOneWidget);
        expect(server.requests, isEmpty);
        expect(
          p.users.items.map((c) => c.id),
          kind == SnackKind.success ? ['user_2'] : ['user_1', 'user_2'],
        );
      });
    }

    testWidgets('on the list: never « Compte effacé », and the focus is left '
        'where it is', (t) async {
      final wait = Completer<void>();
      server.hold(path, wait.future);
      await open(t);
      await fill(t);
      await send(t, settle: false);
      GoRouter.of(t.element(find.byType(AdminUserDetailScreen))).go(list);
      await t.pumpAndSettle();
      await t.showKeyboard(find.byType(TextField));
      await t.pump();
      expect(focusName(), 'recherche des clients', reason: 'the scenario');
      wait.complete();
      await t.pumpAndSettle();
      expectBar(t, leftDone, SnackKind.success);
      expect(find.text(doneBar), findsNothing);
      expect(find.text('Awa Koné'), findsNothing);
      expect(focusName(), 'recherche des clients');
    });

    // B22.6 (docs/design/admin-clients-shared-number-in-list.md §3.5, §15):
    // the row that stays counted the account that is gone, and nothing else
    // reads the list once its page was left.
    testWidgets('on the list, with the other row on the same number: the '
        'erased row leaves, and the list is read again once, quietly, so '
        'that the other no longer counts it', (t) async {
      const line = 'Aussi sur 1\u00a0autre compte';
      server.users = jsonResponse(
        clientsPage(
          items: [
            clientRow(),
            clientRow(id: 'user_2', name: 'Bintou Traoré'),
          ],
          alsoOn: {'user_1': 1, 'user_2': 1},
        ),
      );
      final wait = Completer<void>();
      server.hold(path, wait.future);
      await open(t);
      await fill(t);
      await send(t, settle: false);
      GoRouter.of(t.element(find.byType(AdminUserDetailScreen))).go(list);
      await t.pumpAndSettle();
      expect(find.text(line), findsNWidgets(2), reason: 'the scenario');

      // What the server lists once the account is gone.
      server.users = jsonResponse(
        clientsPage(
          items: [clientRow(id: 'user_2', name: 'Bintou Traoré')],
        ),
      );
      server.requests.clear();
      wait.complete();
      await t.pumpAndSettle();
      expectBar(t, leftDone, SnackKind.success);
      expect(find.text('Awa Koné'), findsNothing);
      expect(find.text('Bintou Traoré'), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(
        [for (final r in server.requests) '${r.method} ${r.url.path}'],
        ['GET $list'],
        reason: 'one read of the list, and nothing else',
      );
      expect(find.byType(BrandLoader), findsNothing, reason: 'a quiet read');
    });

    testWidgets('back on the same client: « Effacer le compte » is disabled, '
        'and why; it ends, and the page says so', (t) async {
      final wait = Completer<void>();
      server.hold(path, wait.future);
      await open(t);
      await fill(t);
      await send(t, settle: false);
      final router = GoRouter.of(t.element(find.byType(AdminUserDetailScreen)));
      router.go(list);
      await t.pumpAndSettle();
      unawaited(router.push(other));
      await t.pumpAndSettle();
      unawaited(router.push(page));
      await frames(t);
      await frames(t);
      expect(find.text(underway), findsOneWidget);
      for (final label in ['Effacer le compte', 'Bannir']) {
        expect(t.widget<AppButton>(bar(label)).onPressed, isNull);
      }
      server.clientDetail.remove('user_1');
      wait.complete();
      await t.pumpAndSettle();
      expectBar(t, leftDone, SnackKind.success);
      expect(find.text(underway), findsNothing);
      expect(find.text('Client introuvable'), findsOneWidget);
    });

    testWidgets('another page over it: said there, and no dialog waits '
        'underneath', (t) async {
      final wait = Completer<void>();
      server.hold(path, wait.future);
      server.erase = refusal(403, 'wrong_password');
      await open(t);
      await fill(t);
      await send(t, settle: false);
      unawaited(
        t.element(find.byType(AdminUserDetailScreen)).push('/admin/audit'),
      );
      await frames(t);
      wait.complete();
      await t.pumpAndSettle();
      expectBar(t, leftRefused, SnackKind.error);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(openPages(t), [list, page]);
      expect(dialog(), findsNothing);
    });

    testWidgets('the same page shows another client: no dialog stays over '
        'the other, who stays on screen', (t) async {
      answer(client());
      p = await pumpConsole(
        t,
        server,
        location: page,
        size: const Size(1400, 1100),
        before: (p) => p.auth.restore(),
      );
      await openDialog(t);
      await fill(t);
      final wait = Completer<void>();
      server.hold(path, wait.future);
      server.erase = refusal(403, 'wrong_password');
      await send(t, settle: false);
      t.element(find.byType(AdminUserDetailScreen)).go(other);
      await frames(t);
      wait.complete();
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(find.text('Bintou Traoré'), findsOneWidget);
      expectBar(t, leftRefused, SnackKind.error);
    });
  });

  group('the session ends while it is out', () {
    late GoRouter router;

    /// The console on its REAL router, signed out with an erase of user_1
    /// out; or, [checking], with no answer and the page being read again.
    Future<Completer<void>> eraseOut(
      WidgetTester t, {
      bool checking = false,
    }) async {
      answer(client());
      (p, router) = await pumpRoutedConsole(t, server, location: page);
      await openDialog(t);
      await fill(t);
      final wait = Completer<void>();
      if (checking) {
        server
          ..unreachable.add(path)
          ..hold(page, wait.future);
      } else {
        server.hold(path, wait.future);
      }
      await send(t, settle: false);
      expect(reads(), checking ? 1 : 0, reason: 'the scenario');
      await p.auth.logout();
      await t.pumpAndSettle();
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(dialog(), findsNothing);
      return wait;
    }

    Future<void> signIn(WidgetTester t) async {
      expect(await p.auth.login('admin@example.com', 'secret'), isTrue);
      // The page it returns to turns a loader while the erase is out.
      await frames(t);
      await frames(t);
    }

    const lateDone =
        'Un effacement envoyé juste avant la fin de la session précédente a '
        'abouti.';
    for (final (end, set, words, kind) in [
      ('done', () {}, lateDone, SnackKind.info),
      (
        'refused',
        () => server.erase = refusal(403, 'wrong_password'),
        'Un effacement envoyé juste avant la fin de la session précédente n’a '
            'pas abouti.',
        SnackKind.error,
      ),
      (
        'no answer',
        () => server.unreachable.add(path),
        'Un effacement envoyé juste avant la fin de la session précédente est '
            'resté sans réponse : cherchez le compte pour vérifier.',
        SnackKind.error,
      ),
    ]) {
      testWidgets('$end: nothing there; said once, at the next sign-in', (
        t,
      ) async {
        final wait = await eraseOut(t);
        set();
        wait.complete();
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(AdminLoginScreen), findsOneWidget);

        await signIn(t);
        expect(find.byType(AdminLoginScreen), findsNothing);
        expectBar(t, words, kind);
        await t.pump(const Duration(seconds: 7));
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        router.go(list);
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('no answer, and it ends while the page is read again: the '
        'same is said at the next sign-in', (t) async {
      final wait = await eraseOut(t, checking: true);
      wait.complete();
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await signIn(t);
      expectBar(
        t,
        'Un effacement envoyé juste avant la fin de la session précédente est '
        'resté sans réponse : cherchez le compte pour vérifier.',
        SnackKind.error,
      );
    });

    testWidgets('the answer lands after the new sign-in: said then, on the '
        'page in front', (t) async {
      final wait = await eraseOut(t);
      await signIn(t);
      router.go('/admin/dashboard');
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      wait.complete();
      await t.pumpAndSettle(const Duration(milliseconds: 50));
      expectBar(t, lateDone, SnackKind.info);
    });

    testWidgets('signed out, with the page not gone yet: it waits', (t) async {
      await open(t); // no redirect here: the page stays in front
      await fill(t);
      final wait = Completer<void>();
      server.hold(path, wait.future);
      await send(t, settle: false);
      await p.auth.logout();
      wait.complete();
      await t.pumpAndSettle();
      expect(find.byType(AdminUserDetailScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(p.userDetail.takeLateErase(), isNotNull, reason: 'kept');
    });

    testWidgets('…with a dialog open: once it has closed', (t) async {
      final wait = await eraseOut(t);
      await signIn(t);
      router.go(other);
      await t.pumpAndSettle();
      await openDialog(t);
      wait.complete();
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await press(t, cancel());
      await t.pumpAndSettle(const Duration(milliseconds: 50));
      expectBar(t, lateDone, SnackKind.info);
    });
  });

  test('no bar for what the dialog says itself, nor for a session that ended, '
      'its page left or not', () {
    for (final (outcome, left) in const [
      (EraseRefused(EraseField.password, 'wrong_password', 'x'), false),
      (EraseBlockedByBookings([], 1), false),
      (EraseBlockedByDisputes([]), false),
      (EraseNotSeen(), false),
      (EraseUnanswered(), false),
      (EraseSessionEnded(), false),
      (EraseSessionEnded(), true),
    ]) {
      expect(
        clientEraseBar(outcome, left: left),
        isNull,
        reason: '$outcome, left: $left',
      );
    }
  });

  testWidgets('the password is drawn nowhere, and its field forgets it when '
      'the dialog closes', (t) async {
    server.erase = clientRefusal('locked_out');
    await open(t);
    await fill(t);
    final held = t.widget<TextField>(field(passwordLabel)).controller!;
    expect(held.text, password, reason: 'the scenario');
    expect(said(t).where((words) => words.contains(password)), isEmpty);
    var cleared = false;
    held.addListener(() => cleared = cleared || held.text.isEmpty);
    await press(t, cancel());
    await t.pumpAndSettle();
    expect(cleared, isTrue);
  });

  testWidgets('another kind of account brings its own words, reasons, prefix '
      'and request', (t) async {
    final sent = <(String, String, String?, String)>[];
    await pumpApp(
      t,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAccountEraseDialog(
              context,
              words: const EraseWords(
                title: 'titre',
                what: 'effet',
                caseLabel: 'dossier',
                caseHint: 'ABC-000000',
                caseFault: 'dossier faux',
                addressLabel: 'adresse',
                addressMissing: 'adresse vide',
                addressWrong: 'adresse fausse',
                passwordLabel: 'secret',
                notSeen: 'encore là',
                unanswered: 'sans réponse',
                confirm: confirm,
              ),
              reasons: const [
                EraseChoice('one', 'un', asksCase: true),
                EraseChoice('two', 'deux'),
              ],
              casePrefix: 'ABC-',
              expectedEmail: () => 'pro@example.com',
              isShown: () => true,
              checking: ChangeNotifier(),
              isChecking: () => false,
              call:
                  ({
                    required confirmEmail,
                    required reasonCode,
                    caseRef,
                    required password,
                    required isHere,
                  }) async {
                    sent.add((confirmEmail, reasonCode, caseRef, password));
                    return const EraseNotSeen();
                  },
              blocks: (_, _, _) => const SizedBox.shrink(),
              onLeft: (_) {},
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    await press(t, choice('un'));
    await t.pumpAndSettle();
    await t.enterText(field('dossier'), caseRef);
    await t.enterText(field('adresse'), 'pro@example.com');
    await t.enterText(field('secret'), password);
    await send(t);
    expect(fault(t, 'dossier'), 'dossier faux');
    expect(sent, isEmpty);
    await t.enterText(field('dossier'), 'ABC-12AB34');
    await send(t);
    expect(feedback('encore là'), findsOneWidget);
    await press(t, choice('deux'));
    await t.pumpAndSettle();
    await t.enterText(field('secret'), password);
    await send(t);
    expect(sent, [
      ('pro@example.com', 'one', 'ABC-12AB34', password),
      ('pro@example.com', 'two', null, password),
    ]);
  });

  test('the case number’s prefix and the reasons are the server’s', () {
    expect(kClientCasePrefix, 'MWC-');
    expect(
      [for (final r in kClientEraseReasons) (r.code, r.label, r.asksCase)],
      [
        ('support_request', request, true),
        ('test_account', testAccount, false),
      ],
    );
    expect(
      [for (final r in EraseReason.values) r.code],
      [for (final r in kClientEraseReasons) r.code],
    );
  });

  group('in 360 dp at 200 % text', () {
    for (final (what, set, words) in [
      (
        'no answer',
        () => server.unreachable.add(path),
        [effect, reason, request, testAccount, notSeen],
      ),
      (
        'a wrong password',
        () => server.erase = refusal(403, 'wrong_password'),
        [caseLabel, emailLabel, passwordLabel, wrongPassword],
      ),
      (
        'bookings to come',
        () => server.erase = refusal(409, 'future_bookings', {
          'bookings': [bookingJson()],
          'total': 1,
        }),
        ['Salon Belle Vue', 'Confirmé'],
      ),
      (
        'an open dispute',
        () => server.erase = refusal(409, 'open_dispute', {
          'disputes': [openDisputeJson()],
        }),
        ['Salon Belle Vue', 'Voir le litige'],
      ),
    ]) {
      testWidgets('$what: no word cut, targets of 48 dp, the answer in view', (
        t,
      ) async {
        final handle = t.ensureSemantics();
        set();
        await open(t);
        await fill(t);
        final handler = FlutterError.onError;
        FlutterError.onError = (_) {}; // the frame behind overflows
        t.view.physicalSize = const Size(360, 780);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        await t.pumpAndSettle();
        FlutterError.onError = handler;
        await send(t);
        expect(t.takeException(), isNull);
        for (final w in [...words, confirm]) {
          expectNoMidWordBreak(t, w, '360 dp × 2×', within: dialog());
          expect(
            t
                .renderObject<RenderParagraph>(
                  inDialog(
                    find.descendant(
                      of: find.text(w),
                      matching: find.byType(RichText),
                    ),
                  ),
                )
                .didExceedMaxLines,
            isFalse,
            reason: '« $w » is drawn whole',
          );
        }
        expect(
          find.text(words.last).hitTestable(),
          findsOneWidget,
          reason: 'in view',
        );
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      });
    }
  });
}
