import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_client_card.dart';
import 'package:myweli/screens/admin/widgets/client_status_dialog.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../a11y/_a11y.dart';
import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/fonts.dart';

/// « Bannir » and « Réactiver » a client, click by click
/// (docs/design/admin-clients-page-erase.md §2.7, §2.8, §2.14, §8.5 item 8),
/// on the client's real page and a scripted server. What the store holds after
/// each outcome is `test/unit/admin_client_store_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const page = '$list/user_1';
  const other = '$list/user_2';
  const rules =
      'Gardé dans le Journal, sans durée fixée, même si le compte est effacé. '
      'N’y écrivez ni nom, ni adresse, ni numéro.';
  const maybe =
      'Pas de réponse. C’est peut-être enregistré : vérifiez avant de '
      'réessayer.';
  const notSeen =
      'Pas de réponse, et le changement n’apparaît pas sur la fiche. Vous '
      'pouvez confirmer de nouveau : c’est sans risque.';
  const checking = 'Pas de réponse : vérification en cours…';

  late FakeAdminServer server;
  late ConsoleProviders p;

  Map<String, dynamic> client({
    String id = 'user_1',
    String? name = 'Awa Koné',
    String status = 'active',
    int? upcoming = 1,
    bool review = false,
    Map<String, dynamic>? suspension,
  }) => clientDetailJson(
    row: clientRow(id: id, name: name, status: status, reviewAccount: review),
    bookings: upcoming == null
        ? null
        : bookingsJson(
            upcoming: upcoming == 0 ? [] : null,
            upcomingTotal: upcoming,
          ),
    suspension: suspension ?? (status == 'banned' ? suspensionJson() : null),
  );
  void answer(Map<String, dynamic> detail, {String id = 'user_1'}) =>
      server.clientDetail[id] = jsonResponse(detail);

  setUp(() {
    server = FakeAdminServer();
    answer(
      client(id: 'user_2', name: 'Bintou Traoré'),
      id: 'user_2',
    );
  });

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder field() => inDialog(find.byType(TextField));
  Finder cancel() => inDialog(find.widgetWithText(TextButton, 'Annuler'));
  // In the page's bar, by its label, also while a loader stands in its place.
  Finder bar(String label) => find.byWidgetPredicate(
    (w) => w is AppButton && w.text == label && !w.isDestructive,
  );
  List<String> said(WidgetTester t) => [
    for (final w in t.widgetList<Text>(inDialog(find.byType(Text))))
      w.data ?? '',
  ];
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

  /// The client's page over the list, with the dialog of its button open.
  Future<void> open(
    WidgetTester t, {
    required Map<String, dynamic> detail,
    Size size = const Size(1400, 900),
  }) async {
    answer(detail);
    p = await pumpConsole(
      t,
      server,
      location: list,
      size: size,
      before: (p) => p.auth.restore(),
    );
    unawaited(t.element(find.byType(Scaffold).first).push(page));
    await t.pumpAndSettle();
    server.requests.clear();
    await t.tap(bar(detail['status'] == 'banned' ? 'Réactiver' : 'Bannir'));
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario');
  }

  /// Presses the dialog's « Bannir » with the keyboard: the focus is on it,
  /// so that only the dialog can bring it back to the field.
  Future<void> enterOnBan(WidgetTester t) async {
    Focus.of(t.element(inDialog(find.text('Bannir')))).requestFocus();
    await t.pump();
    expect(focused(t, banButton()), isTrue, reason: 'the scenario');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
  }

  group('what « Bannir » says', () {
    testWidgets('the question, the effect, the bookings, the reason and its '
        'rule; the reason has the focus; the button is destructive', (t) async {
      await open(t, detail: client(upcoming: 3));
      expect(said(t), [
        'Bannir Awa Koné ?',
        'Le client est déconnecté de tous ses appareils et ne peut plus se '
            'connecter ni réserver.',
        'Il a 3 rendez-vous à venir : ils restent dans l’agenda des salons, '
            'et il ne pourra plus les annuler.',
        'Motif (facultatif)',
        rules,
        '0 / 500',
        'Annuler',
        'Bannir',
      ]);
      expect(focused(t, field()), isTrue);
      expect(t.widget<FormDialog>(dialog()).isDestructive, isTrue);
    });

    for (final (what, upcoming, sentence) in [
      (
        'one booking to come',
        1,
        'Il a 1 rendez-vous à venir, qui reste dans l’agenda du salon et '
            'qu’il ne pourra plus annuler.',
      ),
      ('none', 0, 'Aucun rendez-vous à venir.'),
      (
        'a server that does not say',
        null,
        'Ses rendez-vous à venir restent dans l’agenda des salons, et il ne '
            'pourra plus les annuler.',
      ),
    ]) {
      testWidgets('$what: « $sentence »', (t) async {
        await open(t, detail: client(upcoming: upcoming));
        expect(said(t)[2], sentence);
      });
    }

    testWidgets('the total is the server’s, not the rows’, and follows the '
        'page read again under the dialog', (t) async {
      await open(t, detail: client(upcoming: 25));
      expect(said(t)[2], startsWith('Il a 25 rendez-vous à venir'));
      answer(client(upcoming: 2));
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      expect(said(t)[2], startsWith('Il a 2 rendez-vous à venir'));
    });

    testWidgets('a client with no name', (t) async {
      await open(t, detail: client(name: ' '));
      expect(said(t).first, 'Bannir ce client ?');
    });

    testWidgets('a screen reader hears the field by its label, once, and the '
        'count in words', (t) async {
      final handle = t.ensureSemantics();
      await open(t, detail: client());
      await t.enterText(field(), 'douze lettre');
      await t.pump();
      expect(find.text('12 / 500'), findsOneWidget);
      expect(find.semantics.byLabel('Motif (facultatif)'), findsOne);
      expect(
        t.getSemantics(field()),
        isSemantics(isTextField: true, label: 'Motif (facultatif)'),
      );
      expect(find.semantics.byLabel('12 caractères sur 500'), findsOne);
      handle.dispose();
    });
  });

  group('what « Réactiver » says', () {
    testWidgets('the question, the ban and its reason, the effect, the '
        'bookings; no field; « Annuler » has the focus', (t) async {
      await open(t, detail: client(status: 'banned', upcoming: 3));
      expect(said(t), [
        'Réactiver Awa Koné ?',
        'Banni le 1 déc. 2026.',
        'Motif : Rendez-vous non honorés',
        'Le client peut de nouveau se connecter et réserver. Il devra se '
            'reconnecter.',
        'Il a 3 rendez-vous à venir : il pourra de nouveau les annuler.',
        'Annuler',
        'Réactiver',
      ]);
      expect(field(), findsNothing);
      expect(focused(t, cancel()), isTrue);
      expect(t.widget<FormDialog>(dialog()).isDestructive, isFalse);
    });

    for (final (what, detail, lines) in [
      (
        'one booking to come',
        client(status: 'banned'),
        ['Il a 1 rendez-vous à venir : il pourra de nouveau l’annuler.'],
      ),
      (
        'none',
        client(status: 'banned', upcoming: 0),
        ['Aucun rendez-vous à venir.'],
      ),
    ]) {
      testWidgets('$what: $lines', (t) async {
        await open(t, detail: detail);
        expect(said(t).sublist(4, 5), lines);
      });
    }

    testWidgets('a server that says neither the bookings nor the ban: no line '
        'about either', (t) async {
      await open(t, detail: client(status: 'banned', upcoming: null));
      expect(said(t), [
        'Réactiver Awa Koné ?',
        'Le client peut de nouveau se connecter et réserver. Il devra se '
            'reconnecter.',
        'Annuler',
        'Réactiver',
      ]);
    });

    testWidgets('a ban written without a reason; one nobody can date; a '
        'client with no name', (t) async {
      await open(
        t,
        detail: client(
          status: 'banned',
          name: null,
          suspension: suspensionJson(reason: null),
        ),
      );
      expect(said(t).take(3), [
        'Réactiver ce client ?',
        'Banni le 1 déc. 2026.',
        'Aucun motif écrit.',
      ]);
      answer(
        client(
          status: 'banned',
          suspension: suspensionJson(liftedAt: '2026-12-02T10:00:00.000Z'),
        ),
      );
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      expect(said(t)[1], 'Date et motif non disponibles.');
    });
  });

  group('the reason', () {
    testWidgets('501 characters: said under the field, which keeps the focus; '
        'nothing is sent; 500 once trimmed are', (t) async {
      await open(t, detail: client());
      await t.enterText(field(), 'x' * 501);
      await t.pump();
      expect(find.text('501 / 500'), findsOneWidget);
      expect(t.widget<TextField>(field()).decoration!.errorText, isNull);
      await enterOnBan(t);
      expect(
        t.widget<TextField>(field()).decoration!.errorText,
        'Le motif dépasse 500 caractères.',
      );
      expect(server.banBodies, isEmpty);
      expect(focused(t, field()), isTrue);

      await t.enterText(field(), '  ${'x' * 500} ');
      await t.pump();
      expect(t.widget<TextField>(field()).decoration!.errorText, isNull);
      await t.tap(banButton());
      await t.pumpAndSettle();
      expect(server.banBodies.single, {'reason': 'x' * 500});
    });

    testWidgets('it is counted as the server counts it: code points', (
      t,
    ) async {
      await open(t, detail: client());
      await t.enterText(field(), '👍🏽' * 250);
      await t.pump();
      expect(find.text('500 / 500'), findsOneWidget);
      await t.tap(banButton());
      await t.pumpAndSettle();
      expect(server.banBodies, hasLength(1));
    });

    testWidgets('none typed: the ban leaves without one', (t) async {
      await open(t, detail: client());
      await t.enterText(field(), '   ');
      await t.tap(banButton());
      await t.pumpAndSettle();
      expect(server.banBodies.single, isEmpty);
    });

    testWidgets('Entrée makes a new line, and sends nothing', (t) async {
      await open(t, detail: client());
      expect(
        t.widget<TextField>(field()).keyboardType,
        TextInputType.multiline,
      );
      expect(t.widget<TextField>(field()).maxLines, 3);
      expect(
        t.widget<TextField>(field()).textInputAction,
        anyOf(isNull, TextInputAction.newline),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(server.banBodies, isEmpty);
      expect(dialog(), findsOneWidget);
    });
  });

  for (final move in [_ban, _unban]) {
    final _Move(:from, :to, :button, :undo, :path) = move;

    Future<void> openMove(WidgetTester t) =>
        open(t, detail: client(status: from));

    void script(http.Response answer) =>
        to == 'banned' ? server.ban = answer : server.unban = answer;

    Finder submit() => inDialog(
      find.byWidgetPredicate(
        (w) =>
            w is AppButton ||
            w is TextButton && w.child is! Text ||
            w is TextButton && (w.child! as Text).data == button,
      ),
    ).first;

    int writes() => server.to(path).length;

    /// Types a reason where there is a field, and presses the button.
    Future<void> send(WidgetTester t, {bool settle = true}) async {
      if (to == 'banned') await t.enterText(field(), 'Trois absences');
      await t.ensureVisible(submit());
      await t.tap(submit());
      settle ? await t.pumpAndSettle() : await frames(t);
    }

    /// The dialog stays, says [words], keeps the reason, and has its button
    /// focused; no bar.
    void expectStays(WidgetTester t, String words) {
      expect(dialog(), findsOneWidget);
      expect(
        inDialog(
          find.descendant(
            of: find.byType(InlineFeedback),
            matching: find.text(words),
          ),
        ),
        findsOneWidget,
      );
      if (to == 'banned') {
        expect(find.text('Trois absences'), findsOneWidget);
        expect(t.widget<TextField>(field()).enabled, isTrue);
      }
      expect(focused(t, submit()), isTrue);
      expect(find.byType(SnackBar), findsNothing);
    }

    group('« $button »', () {
      testWidgets('done: the dialog closes, the bar, the page shows it, the '
          'list is read again, the focus on « $undo »', (t) async {
        await openMove(t);
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(t, move.bar, SnackKind.success);
        expect(bar(undo), findsOneWidget);
        expect(focused(t, bar(undo)), isTrue);
        expect(writes(), 1);
        expect(server.to(list), hasLength(1));
        expect(
          find.descendant(
            of: find.byType(AdminClientCard),
            matching: find.textContaining('Banni le 1 déc. 2026'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('while it is out: the loader, everything disabled, and no '
          'way to close it', (t) async {
        final wait = Completer<void>();
        server.hold(path, wait.future);
        await openMove(t);
        await send(t, settle: false);
        expect(inDialog(find.byType(BrandLoader)), findsOneWidget);
        expect(t.widget<TextButton>(cancel()).onPressed, isNull);
        if (to == 'banned') {
          expect(t.widget<TextField>(field()).enabled, isFalse);
        }
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.tapAt(const Offset(10, 10));
        await frames(t);
        expect(dialog(), findsOneWidget);
        expect(inDialog(find.byType(InlineFeedback)), findsOneWidget);
        expect(find.text(checking), findsNothing);
        wait.complete();
        await t.pumpAndSettle();
        expect(dialog(), findsNothing);
        expect(writes(), 1);
      });

      testWidgets('no answer: it says it is checking, once, in a live region, '
          'and nothing is sent again', (t) async {
        final read = Completer<void>();
        server.unreachable.add(path);
        await openMove(t);
        server.hold(page, read.future);
        final handle = t.ensureSemantics();
        await send(t, settle: false);
        expect(inDialog(find.text(checking)), findsOneWidget);
        expect(
          t.getSemantics(find.text(checking)),
          isSemantics(isLiveRegion: true, label: checking),
        );
        expect(
          t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback))).kind,
          SnackKind.info,
        );
        handle.dispose();
        read.complete();
        await t.pumpAndSettle();
        expect(find.text(checking), findsNothing);
        expect(writes(), 1);
        expect(reads(), 1);
      });

      testWidgets('no answer, and the page shows it: the bar says so', (
        t,
      ) async {
        server.unreachable.add(path);
        await openMove(t);
        answer(client(status: to));
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(t, move.found, SnackKind.info);
        expect(focused(t, bar(undo)), isTrue);
      });

      testWidgets('no answer, and the page shows the old state: said inside; '
          'confirming again is possible', (t) async {
        server.unreachable.add(path);
        await openMove(t);
        await send(t);
        expectStays(t, notSeen);
        expect(writes(), 1);
        expect(reads(), 1);
        server.unreachable.clear();
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(t, move.bar, SnackKind.success);
      });

      testWidgets('no answer, and the page could not be read', (t) async {
        server.unreachable.add(path);
        await openMove(t);
        server.unreachable.add(page);
        await send(t);
        expectStays(t, maybe);
        expect(writes(), 1);
        expect(reads(), 1);
      });

      for (final (code, words) in [
        ('forbidden', 'Action non autorisée.'),
        ('invalid_input', 'Données invalides.'),
        ('invalid_body', 'Données invalides.'),
        if (to == 'banned')
          (
            'demo_account_locked',
            'Compte de revue des stores : il ne peut être ni banni ni effacé '
                'ici.',
          ),
      ]) {
        // An unban's body is empty: the server has nothing to refuse in it.
        if (to == 'active' && kClientRefusalStatus[code] == 400) continue;
        testWidgets('refused, $code: inside the dialog', (t) async {
          script(clientRefusal(code));
          await openMove(t);
          await send(t);
          expectStays(t, words);
          expect(reads(), 0);
        });
      }

      for (final (what, renewal, words) in [
        ('nothing answered', null, 'Pas de connexion. Réessayez.'),
        (
          'an error answered',
          refusal(500, 'internal'),
          'Une erreur est survenue. Réessayez.',
        ),
      ]) {
        testWidgets('no route handled it, and $what the renewal: said inside, '
            'nothing sent again, nothing read', (t) async {
          const refresh = '/admin/auth/refresh';
          server.respond = (r) => r.url.path == path
              ? refusal(401, 'unauthorized')
              : r.url.path == refresh
              ? renewal
              : null;
          if (renewal == null) server.unreachable.add(refresh);
          await openMove(t);
          await send(t);
          expectStays(t, words);
          expect(server.to(refresh), isNotEmpty, reason: 'the scenario');
          expect(writes(), 1);
          expect(reads(), 0);
        });
      }

      testWidgets('the client is gone: the bar, the page says it, the focus '
          'on its way out', (t) async {
        script(refusal(404, 'not_found'));
        await openMove(t);
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(t, 'Ce client n’existe plus.', SnackKind.error);
        expect(find.text('Client introuvable'), findsOneWidget);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'Voir les clients',
        );
      });

      for (final again in [false, true]) {
        testWidgets(
          'the session ends while ${again ? 'the page is read again' : 'it is out'}: '
          'the sign-in page, no dialog over it, no bar',
          (t) async {
            answer(client(status: from));
            (p, _) = await pumpRoutedConsole(t, server, location: page);
            await t.tap(bar(button));
            await t.pumpAndSettle();
            expect(dialog(), findsOneWidget, reason: 'the scenario');
            final wait = Completer<void>();
            if (again) {
              server
                ..unreachable.add(path)
                ..hold(page, wait.future);
            } else {
              server.hold(path, wait.future);
            }
            await send(t, settle: false);
            expect(find.text(checking), again ? findsOneWidget : findsNothing);
            await p.auth.logout();
            await t.pumpAndSettle();
            wait.complete();
            await t.pumpAndSettle();
            expect(find.byType(AdminLoginScreen), findsOneWidget);
            expect(dialog(), findsNothing);
            expect(find.byType(SnackBar), findsNothing);
            expect(writes(), 1);
          },
        );
      }

      for (final (how, cancelled) in [
        ('« Annuler »', (WidgetTester t) => t.tap(cancel())),
        (
          'Échap',
          (WidgetTester t) => t.sendKeyEvent(LogicalKeyboardKey.escape),
        ),
      ]) {
        testWidgets('$how: nothing sent, nothing said, the focus back on the '
            'button', (t) async {
          await openMove(t);
          await cancelled(t);
          await t.pumpAndSettle();
          expect(dialog(), findsNothing);
          expect(server.requests, isEmpty);
          expect(find.byType(SnackBar), findsNothing);
          expect(focused(t, bar(button)), isTrue);
        });
      }

      group('the page left while it is out', () {
        final ends = [
          ('done', () {}, move.left, SnackKind.success),
          (
            'refused',
            () => script(refusal(403, 'forbidden')),
            'Awa Koné : l’état du compte n’a pas été modifié. Rouvrez sa '
                'fiche.',
            SnackKind.error,
          ),
          (
            'the client gone',
            () => script(refusal(404, 'not_found')),
            'Awa Koné : l’état du compte n’a pas été modifié. Rouvrez sa '
                'fiche.',
            SnackKind.error,
          ),
          (
            'no answer',
            () => server.unreachable.add(path),
            'Pas de réponse pour Awa Koné : c’est peut-être enregistré. '
                'Vérifiez sur sa fiche.',
            SnackKind.error,
          ),
        ];
        for (final (end, set, words, kind) in ends) {
          testWidgets('$end, another client in front: the bar names whom it is '
              'about, the other page does not move, nothing is read', (
            t,
          ) async {
            final wait = Completer<void>();
            server.hold(path, wait.future);
            await openMove(t);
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
            server.requests.clear();

            set();
            wait.complete();
            await t.pumpAndSettle();
            expectBar(t, words, kind);
            expect(openPages(t), [list, other]);
            expect(find.text('Bintou Traoré'), findsOneWidget);
            expect(bar('Bannir'), findsOneWidget);
            expect(reads(), 0);
            expect(server.to(other), isEmpty);
            expect(server.to(list), hasLength(end == 'done' ? 1 : 0));
          });
        }

        testWidgets('…for a client with no name, on the list', (t) async {
          final wait = Completer<void>();
          server.hold(path, wait.future);
          await open(t, detail: client(status: from, name: null));
          await send(t, settle: false);
          GoRouter.of(t.element(find.byType(AdminUserDetailScreen))).go(list);
          await t.pumpAndSettle();
          wait.complete();
          await t.pumpAndSettle();
          expectBar(
            t,
            move.left.replaceFirst('Awa Koné', 'Client sans nom'),
            SnackKind.success,
          );
        });

        testWidgets('…with no answer, on the list: the page left is not read '
            'again, though the store still holds its client', (t) async {
          final wait = Completer<void>();
          server.hold(path, wait.future);
          server.unreachable.add(path);
          await openMove(t);
          await send(t, settle: false);
          GoRouter.of(t.element(find.byType(AdminUserDetailScreen))).go(list);
          await t.pumpAndSettle();
          wait.complete();
          await t.pumpAndSettle();
          expectBar(t, ends[3].$3, SnackKind.error);
          expect(reads(), 0);
        });

        testWidgets('another page over it: said there, and no dialog waits '
            'underneath', (t) async {
          final wait = Completer<void>();
          server.hold(path, wait.future);
          script(refusal(403, 'forbidden'));
          await openMove(t);
          await send(t, settle: false);
          unawaited(
            t.element(find.byType(AdminUserDetailScreen)).push('/admin/audit'),
          );
          await t.pumpAndSettle();
          wait.complete();
          await t.pumpAndSettle();
          expectBar(t, ends[1].$3, SnackKind.error);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(openPages(t), [list, page]);
          expect(dialog(), findsNothing);
        });

        testWidgets('the same page shows another client: named, and no dialog '
            'stays over the other', (t) async {
          answer(client(status: from));
          p = await pumpConsole(
            t,
            server,
            location: page,
            before: (p) => p.auth.restore(),
          );
          await t.tap(bar(button));
          await t.pumpAndSettle();
          final wait = Completer<void>();
          server.hold(path, wait.future);
          script(refusal(403, 'forbidden'));
          await send(t, settle: false);
          t.element(find.byType(AdminUserDetailScreen)).go(other);
          await frames(t);
          wait.complete();
          await t.pumpAndSettle();
          expect(dialog(), findsNothing);
          expect(find.text('Bintou Traoré'), findsOneWidget);
          expectBar(t, ends[1].$3, SnackKind.error);
        });
      });
    });
  }

  test('no bar for what the dialog says itself, nor for a session that ended, '
      'its page left or not', () {
    for (final move in ClientStatusMove.values) {
      for (final (outcome, left) in const [
        (StatusRefused('forbidden', 'Action non autorisée.'), false),
        (StatusNotSeen(), false),
        (StatusUnanswered(), false),
        (StatusSessionEnded(), false),
        (StatusSessionEnded(), true),
      ]) {
        expect(
          clientStatusBar(outcome, move: move, name: 'Awa Koné', left: left),
          isNull,
          reason: '$move $outcome, left: $left',
        );
      }
    }
  });

  testWidgets('refused because too long: under the field, which takes the '
      'focus, the reason kept', (t) async {
    server.ban = refusal(400, 'note_too_long');
    await open(t, detail: client());
    await t.enterText(field(), 'Trois absences');
    await enterOnBan(t);
    expect(
      t.widget<TextField>(field()).decoration!.errorText,
      'Le motif dépasse 500 caractères.',
    );
    expect(find.text('Trois absences'), findsOneWidget);
    expect(focused(t, field()), isTrue);
    expect(
      inDialog(
        find.descendant(
          of: find.byType(InlineFeedback),
          matching: find.byType(Text),
        ),
      ),
      findsNothing,
    );
  });

  testWidgets('the review account reactivated: « Bannir » is disabled there, '
      'so the client’s card takes the focus', (t) async {
    server.unban = jsonResponse({
      ...clientStatusJson(status: 'active'),
      'reviewAccount': true,
    });
    await open(t, detail: client(status: 'banned', review: true));
    await t.tap(inDialog(find.byType(AppButton)));
    await t.pumpAndSettle();
    expectBar(t, 'Client réactivé', SnackKind.success);
    expect(t.widget<AppButton>(bar('Bannir')).onPressed, isNull);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'carte du client');
  });

  group('in 360 dp at 200 % text', () {
    for (final (name, status, words) in [
      (
        'Bannir',
        'active',
        [
          'Bannir Awa Koné ?',
          'Le client est déconnecté de tous ses appareils et ne peut plus se '
              'connecter ni réserver.',
          'Motif (facultatif)',
          rules,
          notSeen,
        ],
      ),
      (
        'Réactiver',
        'banned',
        [
          'Réactiver Awa Koné ?',
          'Banni le 1 déc. 2026.',
          'Le client peut de nouveau se connecter et réserver. Il devra se '
              'reconnecter.',
          notSeen,
        ],
      ),
    ]) {
      testWidgets('« $name »: no word cut, targets of 48 dp, and the answer in '
          'view', (t) async {
        final handle = t.ensureSemantics();
        server.unreachable.addAll(['$page/ban', '$page/unban']);
        await open(t, detail: client(status: status));
        final handler = FlutterError.onError;
        FlutterError.onError = (_) {}; // the frame behind overflows
        t.view.physicalSize = const Size(360, 780);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        await t.pumpAndSettle();
        FlutterError.onError = handler;
        final submit = inDialog(find.text(name)).last;
        await t.ensureVisible(submit);
        await t.pumpAndSettle();
        await t.tap(submit);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final w in words) {
          expectNoMidWordBreak(t, w, '360 dp × 2×', within: dialog());
        }
        expect(find.text(notSeen).hitTestable(), findsOneWidget);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      });
    }
  });
}

/// « Bannir » in the dialog.
Finder banButton() => find.descendant(
  of: find.byType(FormDialog),
  matching: find.widgetWithText(TextButton, 'Bannir'),
);

class _Move {
  const _Move({
    required this.from,
    required this.to,
    required this.button,
    required this.undo,
    required this.path,
    required this.bar,
    required this.found,
    required this.left,
  });

  final String from, to, button, undo, path, bar, found, left;
}

const _ban = _Move(
  from: 'active',
  to: 'banned',
  button: 'Bannir',
  undo: 'Réactiver',
  path: '/admin/users/user_1/ban',
  bar: 'Client banni',
  found: 'Pas de réponse, mais le client est bien banni.',
  left: 'Awa Koné : client banni.',
);
const _unban = _Move(
  from: 'banned',
  to: 'active',
  button: 'Réactiver',
  undo: 'Bannir',
  path: '/admin/users/user_1/unban',
  bar: 'Client réactivé',
  found: 'Pas de réponse, mais le client est bien réactivé.',
  left: 'Awa Koné : client réactivé.',
);
