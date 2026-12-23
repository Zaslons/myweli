import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/dispute_dialog.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../a11y/_a11y.dart';
import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/fonts.dart';

/// « Ouvrir un litige » on a booking, from a client's page and from a salon's
/// (docs/design/admin-clients-page-erase.md §2.12, §2.14, §8.5 item 10), on
/// the real pages and a scripted server. What the store answers is
/// `test/unit/admin_dispute_open_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const disputes = '/admin/disputes';
  const when = '12 janv. 2027 à 09:00';
  const opener = 'Ouvrir un litige pour le rendez-vous du $when';
  const already = 'Un litige est déjà ouvert pour ce rendez-vous.';
  const notSeen =
      'Pas de réponse, et le litige n’apparaît pas. Vous pouvez confirmer de '
      'nouveau : il ne sera pas ouvert deux fois.';
  const maybe =
      'Pas de réponse. C’est peut-être enregistré : vérifiez avant de '
      'réessayer.';
  const checking = 'Pas de réponse : vérification en cours…';

  late FakeAdminServer server;
  late ConsoleProviders p;
  setUp(() => server = FakeAdminServer());

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder field() => inDialog(find.byType(TextField));
  // By type: while it loads, the button draws its loader, not its label.
  Finder submit() => inDialog(find.byType(AppButton));
  Finder cancel() => inDialog(find.widgetWithText(TextButton, 'Annuler'));
  Finder inCard(Finder f) =>
      find.descendant(of: find.byType(AdminBookingsCard), matching: f);
  String? focus() => FocusManager.instance.primaryFocus?.debugLabel;
  const onPill = 'rendez-vous : litige';
  const onOpener = 'rendez-vous : ouvrir un litige';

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

  for (final on in [_client, _salon]) {
    final _Page(:path, :serve, :who, :another, :anotherName) = on;

    int reads() => server.requests
        .where((r) => r.method == 'GET' && r.url.path == path)
        .length;

    /// The page over « Journal », with the dialog of its booking to come open.
    Future<void> open(WidgetTester t) async {
      serve(server);
      p = await pumpConsole(
        t,
        server,
        location: '/admin/audit',
        size: kConsoleWide,
        before: (p) => p.auth.restore(),
      );
      unawaited(t.element(find.byType(Scaffold).first).push(path));
      await t.pumpAndSettle();
      server.requests.clear();
      await t.ensureVisible(iconButtonNamed(opener));
      await t.tap(iconButtonNamed(opener));
      await t.pumpAndSettle();
      expect(dialog(), findsOneWidget, reason: 'the scenario');
    }

    Future<void> send(WidgetTester t, {bool settle = true}) async {
      await t.enterText(field(), '  Acompte contesté ');
      await t.tap(submit());
      settle ? await t.pumpAndSettle() : await frames(t);
    }

    void expectStays(WidgetTester t, String words) {
      expect(dialog(), findsOneWidget);
      expect(
        t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback))).message,
        words,
      );
      expect(
        t.widget<InlineFeedback>(inDialog(find.byType(InlineFeedback))).kind,
        SnackKind.error,
      );
      expect(find.text('  Acompte contesté '), findsOneWidget);
      expect(t.widget<TextField>(field()).enabled, isTrue);
      expect(focus(), 'FormDialog submit');
      expect(find.byType(SnackBar), findsNothing);
    }

    group('from ${on.name}', () {
      testWidgets('it names the booking, and asks for the reason, which has '
          'the focus', (t) async {
        final handle = t.ensureSemantics();
        await open(t);
        expect(inDialog(find.text('Ouvrir un litige')), findsOneWidget);
        expect(find.semantics.byLabel('Rendez-vous du $when · $who'), findsOne);
        expect(
          inDialog(find.text('Motif du litige (obligatoire)')),
          findsOneWidget,
        );
        expect(
          find.semantics.byLabel('Motif du litige (obligatoire)'),
          findsOne,
        );
        expect(
          t.getSemantics(field()),
          isSemantics(
            isTextField: true,
            label: 'Motif du litige (obligatoire)',
          ),
        );
        expect(inDialog(find.text('Ouvrir')), findsOneWidget);
        expect(focus(), 'motif du litige');
        expect(
          t.widget<TextField>(field()).keyboardType,
          TextInputType.multiline,
        );
        handle.dispose();
      });

      testWidgets('no reason: said under the field, which takes the focus; '
          'nothing is sent; typing takes it away', (t) async {
        await open(t);
        await t.enterText(field(), '   ');
        // The focus on the button, so that only the dialog can bring it back.
        Focus.of(t.element(inDialog(find.text('Ouvrir')))).requestFocus();
        await t.pump();
        expect(focus(), 'FormDialog submit', reason: 'the scenario');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(
          t.widget<TextField>(field()).decoration!.errorText,
          'Saisissez le motif du litige.',
        );
        expect(server.requests, isEmpty);
        expect(focus(), 'motif du litige');
        await t.enterText(field(), 'A');
        await t.pump();
        expect(t.widget<TextField>(field()).decoration!.errorText, isNull);
      });

      testWidgets('opened: the dialog closes, the bar, one read, and the focus '
          'on the pill it draws', (t) async {
        await open(t);
        serve(server, open: true);
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(t, 'Litige ouvert', SnackKind.success);
        expect(server.disputeBodies.single, {
          'appointmentId': 'a1',
          'reason': 'Acompte contesté',
        });
        expect(reads(), 1);
        expect(inCard(find.text('Litige ouvert')), findsOneWidget);
        expect(iconButtonNamed(opener), findsNothing);
        expect(focus(), onPill);
      });

      testWidgets('…the focus the admin moved during that read is theirs', (
        t,
      ) async {
        await open(t);
        serve(server, open: true);
        final read = Completer<void>();
        server.hold(path, read.future);
        await send(t, settle: false);
        expect(dialog(), findsNothing);
        expect(focus(), onOpener);
        final pressed = FocusManager.instance.primaryFocus;
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final moved = FocusManager.instance.primaryFocus;
        expect(moved, isNot(pressed), reason: 'the scenario');
        read.complete();
        await t.pumpAndSettle();
        expect(inCard(find.text('Litige ouvert')), findsOneWidget);
        expect(FocusManager.instance.primaryFocus, moved);
      });

      testWidgets('…and that read fails: the focus stays on the button', (
        t,
      ) async {
        await open(t);
        server.unreachable.add(path);
        await send(t);
        expectBar(t, 'Litige ouvert', SnackKind.success);
        expect(focus(), onOpener);
      });

      testWidgets('one is already open: said inside, the reason kept, with a '
          'link that closes the dialog first; on the way back the pill has '
          'the focus', (t) async {
        final handle = t.ensureSemantics();
        server.openDispute = refusal(409, 'dispute_already_open', {
          'disputeId': 'd1',
        });
        await open(t);
        await send(t);
        expectStays(t, already);
        expect(reads(), 0);
        expect(
          find.semantics.byLabel('Voir le litige du rendez-vous du $when'),
          findsOne,
        );
        handle.dispose();

        serve(server, open: true);
        await t.tap(inDialog(find.text('Voir le litige')));
        await t.pumpAndSettle();
        expect(openPages(t), ['/admin/audit', path, '$disputes/d1']);
        expect(dialog(), findsNothing);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(openPages(t), ['/admin/audit', path]);
        expect(dialog(), findsNothing);
        expect(reads(), 1);
        expect(focus(), onPill);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('the link goes with the next try', (t) async {
        server.openDispute = refusal(409, 'dispute_already_open', {
          'disputeId': 'd1',
        });
        await open(t);
        await send(t);
        expect(inDialog(find.text('Voir le litige')), findsOneWidget);
        server.openDispute = refusal(403, 'forbidden');
        await send(t);
        expectStays(t, 'Action non autorisée.');
        expect(inDialog(find.text('Voir le litige')), findsNothing);
      });

      for (final (code, status, words) in [
        ('not_found', 404, 'Introuvable.'),
        ('forbidden', 403, 'Action non autorisée.'),
        ('invalid_input', 400, 'Données invalides.'),
        ('invalid_body', 400, 'Données invalides.'),
      ]) {
        testWidgets('refused, $code: « $words », inside', (t) async {
          server.openDispute = refusal(status, code);
          await open(t);
          await send(t);
          expectStays(t, words);
          expect(reads(), 0);
        });
      }

      testWidgets('while it is out, nothing closes it; no answer: it says it '
          'is checking, in a live region', (t) async {
        final wait = Completer<void>();
        final read = Completer<void>();
        server
          ..hold(disputes, wait.future)
          ..unreachable.add(disputes);
        await open(t);
        server.hold(path, read.future);
        final handle = t.ensureSemantics();
        await send(t, settle: false);
        expect(t.widget<TextButton>(cancel()).onPressed, isNull);
        expect(t.widget<TextField>(field()).enabled, isFalse);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await frames(t);
        expect(dialog(), findsOneWidget);
        expect(find.text(checking), findsNothing);
        wait.complete();
        await frames(t);
        expect(
          t.getSemantics(inDialog(find.text(checking))),
          isSemantics(isLiveRegion: true, label: checking),
        );
        handle.dispose();
        read.complete();
        await t.pumpAndSettle();
        expect(find.text(checking), findsNothing);
        expect(server.disputeBodies, hasLength(1));
        expect(reads(), 1);
      });

      testWidgets('no answer, and the page shows it open: the bar says so, the '
          'focus on its pill, nothing read twice', (t) async {
        server.unreachable.add(disputes);
        await open(t);
        serve(server, open: true);
        await send(t);
        expect(dialog(), findsNothing);
        expectBar(
          t,
          'Pas de réponse, mais le litige est bien ouvert.',
          SnackKind.info,
        );
        expect(focus(), onPill);
        expect(reads(), 1);
      });

      testWidgets('the page read again under the dialog, with a dispute: the '
          'focus stays in the dialog; found open on closing, it goes to the '
          'pill', (t) async {
        server.unreachable.add(disputes);
        await open(t);
        serve(server, open: true);
        await on.refresh(p);
        await t.pumpAndSettle();
        expect(iconButtonNamed(opener), findsNothing, reason: 'the scenario');
        expect(focus(), 'motif du litige');
        await send(t);
        expect(dialog(), findsNothing);
        expect(focus(), onPill);
      });

      testWidgets('a read that changes nothing for the booking whose button '
          'has the focus does not scroll the page to it', (t) async {
        await open(t);
        await t.tap(cancel());
        await t.pumpAndSettle();
        final handler = FlutterError.onError;
        FlutterError.onError = (_) {}; // the frame around overflows
        t.view.physicalSize = const Size(1700, 300);
        await t.pumpAndSettle();
        FlutterError.onError = handler;
        final position = Scrollable.of(
          t.element(find.byType(AdminBookingsCard)),
        ).position;
        final there = position.pixels;
        position.jumpTo(
          there > position.maxScrollExtent / 2 ? 0 : position.maxScrollExtent,
        );
        await t.pumpAndSettle();
        final read = position.pixels;
        expect(focus(), onOpener, reason: 'the scenario');
        expect(
          iconButtonNamed(opener).hitTestable(),
          findsNothing,
          reason: 'the scenario',
        );
        await on.refresh(p);
        await t.pumpAndSettle();
        expect(position.pixels, read);
      });

      testWidgets('no answer, and the booking has none: said inside', (
        t,
      ) async {
        server.unreachable.add(disputes);
        await open(t);
        await send(t);
        expectStays(t, notSeen);
        expect(server.disputeBodies, hasLength(1));
        expect(reads(), 1);
      });

      testWidgets('no answer, and the page could not be read: it cannot be '
          'told', (t) async {
        server.unreachable.add(disputes);
        await open(t);
        server.unreachable.add(path);
        await send(t);
        expectStays(t, maybe);
        expect(reads(), 1);
      });

      testWidgets('no answer, and the booking left the rows sent back: '
          '${on.goneTells ? 'the client’s open disputes settle it' : 'it '
                    'cannot be told, never « none »'}', (t) async {
        server.unreachable.add(disputes);
        await open(t);
        serve(server, gone: true);
        await send(t);
        expectStays(t, on.goneTells ? notSeen : maybe);
      });

      testWidgets('no route handled it, and nothing answered the renewal: '
          'said inside, nothing read', (t) async {
        server.respond = (r) =>
            r.url.path == disputes ? refusal(401, 'unauthorized') : null;
        server.unreachable.add('/admin/auth/refresh');
        await open(t);
        await send(t);
        expectStays(t, 'Pas de connexion. Réessayez.');
        expect(server.disputeBodies, hasLength(1));
        expect(reads(), 0);
      });

      for (final again in [false, true]) {
        testWidgets(
          'the session ends while ${again ? 'the page is read again' : 'it is out'}: '
          'the sign-in page, no dialog over it, no bar',
          (t) async {
            serve(server);
            (p, _) = await pumpRoutedConsole(
              t,
              server,
              location: path,
              size: kConsoleWide,
            );
            await t.tap(iconButtonNamed(opener));
            await t.pumpAndSettle();
            expect(dialog(), findsOneWidget, reason: 'the scenario');
            final wait = Completer<void>();
            if (again) {
              server
                ..unreachable.add(disputes)
                ..hold(path, wait.future);
            } else {
              server.hold(disputes, wait.future);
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
            expect(server.disputeBodies, hasLength(1));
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
          await open(t);
          await cancelled(t);
          await t.pumpAndSettle();
          expect(dialog(), findsNothing);
          expect(server.requests, isEmpty);
          expect(find.byType(SnackBar), findsNothing);
          expect(focus(), onOpener);
        });
      }

      const refused =
          'Le litige du rendez-vous du $when n’a pas été ouvert : revenez au '
          'rendez-vous pour réessayer.';
      for (final (end, answer, words, kind)
          in <(String, http.Response?, String, SnackKind)>[
            (
              'opened',
              jsonResponse({'id': 'd1'}),
              'Litige ouvert pour le rendez-vous du $when.',
              SnackKind.success,
            ),
            ('refused', refusal(404, 'not_found'), refused, SnackKind.error),
            (
              'already open',
              refusal(409, 'dispute_already_open', {'disputeId': 'd1'}),
              refused,
              SnackKind.error,
            ),
            (
              'no answer',
              null,
              'Pas de réponse pour le litige du rendez-vous du $when : il est '
                  'peut-être ouvert. Vérifiez avant de réessayer.',
              SnackKind.error,
            ),
          ]) {
        testWidgets('$end, the page left meanwhile: the bar on the page in '
            'front names the booking; nothing is read', (t) async {
          final wait = Completer<void>();
          server.hold(disputes, wait.future);
          await open(t);
          await send(t, settle: false);
          final router = GoRouter.of(t.element(find.byType(AdminBookingsCard)));
          router.go('/admin/audit');
          await t.pumpAndSettle();
          unawaited(router.push(another));
          await t.pumpAndSettle();
          expect(dialog(), findsNothing, reason: 'the scenario');
          server.requests.clear();
          answer == null
              ? server.unreachable.add(disputes)
              : server.openDispute = answer;
          wait.complete();
          await t.pumpAndSettle();
          expectBar(t, words, kind);
          expect(openPages(t), ['/admin/audit', another]);
          expect(find.text(anotherName), findsWidgets);
          expect(server.requests, isEmpty);
        });
      }

      testWidgets('another page over it: said there, and no dialog waits '
          'underneath', (t) async {
        final wait = Completer<void>();
        server.hold(disputes, wait.future);
        server.openDispute = refusal(403, 'forbidden');
        await open(t);
        await send(t, settle: false);
        unawaited(
          t.element(find.byType(AdminBookingsCard)).push('/admin/users'),
        );
        await t.pumpAndSettle();
        wait.complete();
        await t.pumpAndSettle();
        expectBar(t, refused, SnackKind.error);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(openPages(t), ['/admin/audit', path]);
        expect(dialog(), findsNothing);
      });

      testWidgets('the same page shows another ${on.what}, and no answer: '
          'theirs is not read for it, and no dialog stays over them', (
        t,
      ) async {
        serve(server);
        p = await pumpConsole(
          t,
          server,
          location: path,
          size: kConsoleWide,
          before: (p) => p.auth.restore(),
        );
        await t.tap(iconButtonNamed(opener));
        await t.pumpAndSettle();
        final wait = Completer<void>();
        server
          ..hold(disputes, wait.future)
          ..unreachable.add(disputes);
        await send(t, settle: false);
        t.element(find.byType(AdminBookingsCard)).go(another);
        await frames(t);
        server.requests.clear();
        wait.complete();
        await t.pumpAndSettle();
        expect(dialog(), findsNothing);
        expect(find.text(anotherName), findsWidgets);
        expect(server.requests, isEmpty);
        expectBar(
          t,
          'Pas de réponse pour le litige du rendez-vous du $when : il est '
          'peut-être ouvert. Vérifiez avant de réessayer.',
          SnackKind.error,
        );
      });
    });
  }

  test('no bar for what the dialog says itself, nor for a session that ended, '
      'its page left or not', () {
    for (final (outcome, left) in const [
      (DisputeRefused('Introuvable.'), false),
      (DisputeAlreadyOpen('d1'), false),
      (DisputeNotSeen(), false),
      (DisputeUnanswered(), false),
      (DisputeSessionEnded(), false),
      (DisputeSessionEnded(), true),
    ]) {
      expect(
        disputeBar(outcome, when: when, left: left),
        isNull,
        reason: '$outcome, left: $left',
      );
    }
  });

  testWidgets('the hour is the salon’s own, on both pages', (t) async {
    server
      ..clientDetail['user_1'] = jsonResponse(
        clientDetailJson(
          bookings: bookingsJson(
            upcoming: [
              bookingJson(salon: bookingSalonJson(timezone: 'Europe/Paris')),
            ],
          ),
        ),
      )
      ..detail['provider_9'] = jsonResponse({
        ...salonPageValidationJson(),
        'salon': {
          ...salonPageValidationJson()['salon'] as Map<String, dynamic>,
          'timezone': 'Europe/Paris',
        },
      });
    for (final (path, who) in [
      (_client.path, _client.who),
      (_salon.path, _salon.who),
    ]) {
      final handle = t.ensureSemantics();
      await pumpConsole(t, server, location: path, size: kConsoleWide);
      await t.tap(
        iconButtonNamed(
          'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 10:00',
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.semantics.byLabel('Rendez-vous du 12 janv. 2027 à 10:00 · $who'),
        findsOne,
      );
      handle.dispose();
      await t.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('nobody known: the booking is named by its hour alone', (
    t,
  ) async {
    server.providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'bookings': salonBookingsJson(
        upcoming: [
          bookingJson(client: {'kind': 'robot', 'id': null, 'name': null}),
        ],
      ),
    });
    final handle = t.ensureSemantics();
    await pumpConsole(t, server, location: _salon.path, size: kConsoleWide);
    await t.tap(iconButtonNamed(opener));
    await t.pumpAndSettle();
    expect(find.semantics.byLabel('Rendez-vous du $when'), findsOne);
    handle.dispose();
  });

  group('one line of the dialog, and its room', () {
    testWidgets('at 420 dp a long name goes under, and the date keeps its '
        'hour', (t) async {
      server.clientDetail['user_1'] = jsonResponse(
        clientDetailJson(
          bookings: bookingsJson(
            upcoming: [
              bookingJson(
                salon: bookingSalonJson(
                  name: 'Institut de beauté Les Merveilles de Cocody',
                ),
              ),
            ],
          ),
        ),
      );
      await pumpConsole(
        t,
        server,
        location: _client.path,
        size: kConsoleWide,
        scale: 1.4,
      );
      await t.ensureVisible(iconButtonNamed(opener));
      await t.tap(iconButtonNamed(opener));
      await t.pumpAndSettle();
      expect(linesOf(t, inDialog(find.text('$when ·'))), hasLength(1));
    });

    testWidgets('360 dp at 200 %: no word cut, targets of 48 dp, the answer '
        'and its link in view', (t) async {
      final handle = t.ensureSemantics();
      server.openDispute = refusal(409, 'dispute_already_open', {
        'disputeId': 'd1',
      });
      await pumpConsole(t, server, location: _client.path);
      await t.ensureVisible(iconButtonNamed(opener));
      await t.tap(iconButtonNamed(opener));
      await t.pumpAndSettle();
      final handler = FlutterError.onError;
      FlutterError.onError = (_) {}; // the frame behind overflows
      t.view.physicalSize = const Size(360, 780);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      await t.pumpAndSettle();
      FlutterError.onError = handler;
      await t.enterText(field(), 'Acompte contesté');
      await t.ensureVisible(submit());
      await t.pumpAndSettle();
      await t.tap(submit());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      for (final w in [
        'Ouvrir un litige',
        '$when ·',
        'Motif du litige (obligatoire)',
        already,
        'Voir le litige',
      ]) {
        expectNoMidWordBreak(t, w, '360 dp × 2×', within: dialog());
      }
      expect(find.text(already).hitTestable(), findsOneWidget);
      expect(
        inDialog(find.text('Voir le litige')).hitTestable(),
        findsOneWidget,
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });
  });
}

class _Page {
  const _Page({
    required this.name,
    required this.what,
    required this.path,
    required this.who,
    required this.another,
    required this.anotherName,
    required this.goneTells,
    required this.serve,
    required this.refresh,
  });

  final String name, what, path, who, another, anotherName;

  /// Whether a booking that left the rows is still told, by `openDisputes`.
  final bool goneTells;

  /// Scripts the page: its booking to come with an [open] dispute, or [gone]
  /// from the rows.
  final void Function(FakeAdminServer server, {bool open, bool gone}) serve;

  /// Reads the page again.
  final Future<void> Function(ConsoleProviders p) refresh;
}

List<Map<String, dynamic>> _next({
  required bool open,
  required bool gone,
  Map<String, dynamic>? client,
}) => [
  if (!gone)
    bookingJson(dispute: open ? bookingDisputeJson() : null, client: client),
];

final _client = _Page(
  name: 'a client’s page',
  what: 'client',
  path: '/admin/users/user_1',
  who: 'Salon Belle Vue',
  another: '/admin/users/user_2',
  anotherName: 'Bintou Traoré',
  goneTells: true,
  refresh: (p) => p.userDetail.refresh(),
  serve: (server, {open = false, gone = false}) => server
    ..clientDetail['user_1'] = jsonResponse(
      clientDetailJson(
        bookings: bookingsJson(
          upcoming: _next(open: open, gone: gone),
          upcomingTotal: 1,
        ),
        openDisputes: [if (open) openDisputeJson()],
      ),
    )
    ..clientDetail['user_2'] = jsonResponse(
      clientDetailJson(
        row: clientRow(id: 'user_2', name: 'Bintou Traoré'),
      ),
    ),
);

final _salon = _Page(
  name: 'a salon’s page',
  what: 'salon',
  path: '/admin/providers/provider_9',
  who: 'Awa Koné',
  another: '/admin/providers/provider_1',
  anotherName: 'Autre salon',
  goneTells: false,
  refresh: (p) => p.providerDetail.refresh(),
  serve: (server, {open = false, gone = false}) => server
    ..providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'bookings': salonBookingsJson(
        upcoming: _next(open: open, gone: gone, client: bookingClientJson()),
        upcomingTotal: 1,
      ),
    })
    ..providerDetail['provider_1'] = jsonResponse({
      ...suspendedSalonRow(id: 'provider_1'),
      'name': 'Autre salon',
      'bookings': salonBookingsJson(),
    }),
);
