import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../a11y/_a11y.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `FormDialog` — the editing dialog (SYSTEM.md §15), for what B20.1 asks of
/// it (docs/design/admin-salons-list-owner.md §2.8, §2.11):
///
/// - **its child can submit it**: Enter in a field is the submit button's
///   press (`FormDialog.submit`) — one `onSubmit`, the same loader, nothing
///   while a submit is out;
/// - **its content is 420 dp wide and scrolls**: a result taller than the
///   window, at 200 % text, is reached by scrolling, and the buttons stay.
///
/// What a caller's fields do with their errors is each caller's test
/// (`admin_refusal_dialog_test.dart`, `admin_client_version_screen_test.dart`).
void main() {
  setUpAll(loadRealFonts);

  /// A field that submits on Enter, as « Trouver par e-mail »'s does, and a
  /// note that does not: Enter there is a new line.
  Widget fields({Widget? below}) => Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          label: 'Adresse e-mail',
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => FormDialog.submit(context),
        ),
        const AppTextField(label: 'Note', maxLines: 3),
        ?below,
      ],
    ),
  );

  Future<bool?> Function() opener = () async => null;
  bool? closedWith;
  var closed = false;

  Future<void> open(
    WidgetTester t, {
    required Future<bool> Function() onSubmit,
    Widget? below,
    Size size = const Size(1280, 900),
    double scale = 1,
  }) async {
    closed = false;
    closedWith = null;
    pinSurface(t, size: size, scale: scale);
    await t.pumpWidget(
      wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              opener = () => showFormDialog(
                context: context,
                title: 'Trouver un compte Pro par e-mail',
                submitLabel: 'Rechercher',
                cancelLabel: 'Fermer',
                onSubmit: onSubmit,
                child: fields(below: below),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    unawaited(
      opener().then((value) {
        closed = true;
        closedWith = value;
      }),
    );
    await t.pumpAndSettle();
  }

  Finder emailField() => find.widgetWithText(TextField, 'Adresse e-mail');
  Finder noteField() => find.widgetWithText(TextField, 'Note');
  // By type: while it loads, the button draws its loader, not its label.
  AppButton submitButton(WidgetTester t) =>
      t.widget<AppButton>(find.byType(AppButton));

  group('Enter in a field submits the dialog (§2.8)', () {
    testWidgets('once, through the dialog’s own `onSubmit`; `false` keeps it '
        'open with what was typed', (t) async {
      var submits = 0;
      await open(
        t,
        onSubmit: () async {
          submits++;
          return false;
        },
      );
      await t.enterText(emailField(), 'awa@example.com');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();

      expect(submits, 1);
      expect(closed, isFalse, reason: 'its results show inside it');
      expect(find.byType(FormDialog), findsOneWidget);
      expect(find.text('awa@example.com'), findsOneWidget);
    });

    testWidgets('`true` closes it, and its caller hears `true`', (t) async {
      await open(t, onSubmit: () async => true);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();

      expect(closed, isTrue);
      expect(closedWith, isTrue);
      expect(find.byType(FormDialog), findsNothing);
    });

    testWidgets('it is the button’s press: the loader shows, « Fermer » and '
        'Esc wait, and a second Enter is not a second submit', (t) async {
      final answer = Completer<bool>();
      var submits = 0;
      await open(
        t,
        onSubmit: () {
          submits++;
          return answer.future;
        },
      );
      final sized = t.getSize(find.widgetWithText(AppButton, 'Rechercher'));

      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(submits, 1);
      expect(submitButton(t).isLoading, isTrue);
      expect(
        t.getSize(find.byType(AppButton)),
        sized,
        reason: '« Rechercher » shows its loader and keeps its size',
      );
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Fermer'))
            .onPressed,
        isNull,
      );

      // Enter again, the button again, Esc: nothing, while the answer is out.
      // The field is given the keyboard back first: Enter took its focus
      // (on a phone, as this test runs), and an Enter sent to no field
      // would prove nothing.
      await t.showKeyboard(emailField());
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.tap(find.byType(AppButton), warnIfMissed: false);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(submits, 1);
      expect(find.byType(FormDialog), findsOneWidget);

      answer.complete(false);
      await t.pumpAndSettle();
      expect(submitButton(t).isLoading, isFalse);
      expect(find.byType(FormDialog), findsOneWidget);

      // And once it is back, Enter submits again — the control for the
      // Enter above, sent the same way.
      await t.showKeyboard(emailField());
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(submits, 2);
    });

    testWidgets('a field that does not ask is left alone: Enter in the note '
        'submits nothing', (t) async {
      var submits = 0;
      await open(
        t,
        onSubmit: () async {
          submits++;
          return false;
        },
      );
      await t.tap(noteField());
      await t.pump();
      await t.enterText(noteField(), 'une ligne');
      await t.testTextInput.receiveAction(TextInputAction.newline);
      await t.pumpAndSettle();
      expect(submits, 0);
    });

    testWidgets('Esc closes it when nothing is out, and its caller hears no '
        '`true`', (t) async {
      await open(t, onSubmit: () async => true);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(closed, isTrue);
      expect(closedWith, isNot(true));
    });

    testWidgets('the button still submits, and the field has the focus on '
        'open', (t) async {
      var submits = 0;
      await open(
        t,
        onSubmit: () async {
          submits++;
          return false;
        },
      );
      expect(
        t
            .state<EditableTextState>(
              find.descendant(
                of: emailField(),
                matching: find.byType(EditableText),
              ),
            )
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
      await t.tap(find.byType(AppButton));
      await t.pumpAndSettle();
      expect(submits, 1);
    });
  });

  group('the submit button and the focus after a failure (§15)', () {
    bool submitHasFocus(WidgetTester t) =>
        submitButton(t).focusNode!.hasPrimaryFocus;

    testWidgets('`focusSubmit`: the button, disabled while the submit was '
        'out, has the focus again once the dialog stays', (t) async {
      late BuildContext inside;
      final gate = Completer<void>();
      await open(
        t,
        below: Builder(
          builder: (context) {
            inside = context;
            return const SizedBox.shrink();
          },
        ),
        onSubmit: () async {
          await gate.future;
          if (inside.mounted) FormDialog.focusSubmit(inside);
          return false;
        },
      );
      submitButton(t).focusNode!.requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(submitButton(t).isLoading, isTrue, reason: 'the scenario');
      expect(submitHasFocus(t), isFalse, reason: 'disabled: it cannot');
      gate.complete();
      await t.pumpAndSettle();
      expect(submitHasFocus(t), isTrue);
    });

    testWidgets('not asked for: the focus is where the caller left it', (
      t,
    ) async {
      await open(t, onSubmit: () async => false);
      await t.tap(noteField());
      await t.pump();
      await t.tap(find.byType(AppButton));
      await t.pumpAndSettle();
      expect(submitHasFocus(t), isFalse);
      expect(
        t
            .state<EditableTextState>(
              find.descendant(
                of: noteField(),
                matching: find.byType(EditableText),
              ),
            )
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
    });
  });

  testWidgets('a submit that ends with another route above closes its own '
      'route, from under it, and never the other', (t) async {
    final gate = Completer<bool>();
    await open(t, onSubmit: () => gate.future);
    await t.tap(find.byType(AppButton));
    await t.pump();
    unawaited(
      Navigator.of(
        t.element(find.byType(FormDialog)),
      ).push(MaterialPageRoute<void>(builder: (_) => const Text('au-dessus'))),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('au-dessus'), findsOneWidget, reason: 'the scenario');
    gate.complete(true);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('au-dessus'), findsOneWidget);
    expect((closed, closedWith), (true, true), reason: 'its caller is told');
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await t.pumpAndSettle();
    expect(find.text('au-dessus'), findsNothing, reason: 'the scenario');
    expect(find.byType(FormDialog), findsNothing);
  });

  group('an `onSubmit` that throws leaves the dialog usable (§15)', () {
    TextButton closeButton(WidgetTester t) =>
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Fermer'));

    /// Presses « Rechercher » in a zone of its own, as the app's is
    /// (`main_admin.dart`'s `runZonedGuarded`), and gives what that zone
    /// hears: the throws nobody caught.
    Future<List<Object>> pressAndHear(WidgetTester t) async {
      final heard = <Object>[];
      await runZonedGuarded(() async {
        await t.tap(find.byType(AppButton));
        await t.pump();
      }, (error, _) => heard.add(error));
      return heard;
    }

    testWidgets('after an await — the answer never came: the loader stops, '
        '« Fermer » is enabled, the next press submits again and Esc closes; '
        'and the throw still reaches the app’s zone, it is not the '
        'dialog’s to swallow', (t) async {
      final gate = Completer<void>();
      var submits = 0;
      await open(
        t,
        onSubmit: () async {
          submits++;
          if (submits > 1) return false;
          await gate.future;
          throw StateError('the stored session is unreadable');
        },
      );

      final heard = await pressAndHear(t);
      expect(submitButton(t).isLoading, isTrue, reason: 'the scenario');
      expect(closeButton(t).onPressed, isNull, reason: 'the scenario');
      expect(heard, isEmpty, reason: 'the scenario: nothing thrown yet');

      gate.complete();
      await t.pump();
      await t.pump();
      expect(heard, [isStateError], reason: 'it surfaces, as before');

      expect(find.byType(FormDialog), findsOneWidget, reason: 'not closed');
      expect(closed, isFalse);
      expect(submitButton(t).isLoading, isFalse);
      expect(closeButton(t).onPressed, isNotNull);

      // Usable: the button submits again…
      await t.tap(find.byType(AppButton));
      await t.pumpAndSettle();
      expect(submits, 2);
      expect(submitButton(t).isLoading, isFalse);

      // …and Esc closes.
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(closed, isTrue);
      expect(closedWith, isNot(true));
    });

    testWidgets('before any await — a throw in the call itself: the same, '
        'and « Fermer » closes', (t) async {
      await open(
        t,
        onSubmit: () => throw StateError('the stored session is unreadable'),
      );
      final heard = await pressAndHear(t);
      await t.pump();
      expect(heard, [isStateError], reason: 'it surfaces, as before');

      expect(find.byType(FormDialog), findsOneWidget, reason: 'not closed');
      expect(submitButton(t).isLoading, isFalse);
      expect(closeButton(t).onPressed, isNotNull);

      await t.tap(find.widgetWithText(TextButton, 'Fermer'));
      await t.pumpAndSettle();
      expect(closed, isTrue);
      expect(closedWith, isFalse);
    });
  });

  group('420 dp of content, which scrolls (§2.8)', () {
    /// A result block far taller than the window.
    Widget tall() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 1; i <= 30; i++)
          Text('Salon Excellence $i', style: AppTextStyles.bodyMedium),
        Text('la dernière ligne', style: AppTextStyles.bodyMedium),
      ],
    );

    for (final scale in [1.0, 2.0]) {
      testWidgets('at $scale× text, in a 840 × 600 window: nothing '
          'overflows, the last line is reached by scrolling, the buttons '
          'stay on screen', (t) async {
        await open(
          t,
          onSubmit: () async => false,
          below: tall(),
          size: const Size(840, 600),
          scale: scale,
        );
        expect(t.takeException(), isNull, reason: 'no overflow');

        // 420 dp, or the title's one line when that is wider: the dialog
        // takes its intrinsic width, and at 200 % this title is the wider.
        final content = t.getSize(
          find.ancestor(of: emailField(), matching: find.byType(SizedBox)).last,
        );
        if (scale == 1) {
          expect(content.width, 420);
        } else {
          expect(content.width, greaterThan(420));
        }
        // Never more than the window leaves a dialog (40 dp a side) and the
        // dialog leaves its content (24 dp a side).
        expect(content.width, lessThanOrEqualTo(840 - 2 * 40 - 2 * 24));

        const window = Rect.fromLTWH(0, 0, 840, 600);
        Rect last() => t.getRect(find.text('la dernière ligne'));
        expect(
          window.contains(last().bottomLeft),
          isFalse,
          reason: 'the fixture: the result is taller than the window',
        );
        for (final label in ['Fermer', 'Rechercher']) {
          final button = t.getRect(find.text(label));
          expect(
            window.contains(button.topLeft) &&
                window.contains(button.bottomRight),
            isTrue,
            reason: '« $label » stays in the window',
          );
        }

        await t.ensureVisible(find.text('la dernière ligne'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final dialog = t.getRect(find.byType(AlertDialog));
        expect(
          window.contains(last().topLeft) &&
              window.contains(last().bottomRight),
          isTrue,
          reason: 'scrolled to',
        );
        expect(last().bottom, lessThanOrEqualTo(dialog.bottom));
        expectNoUndeclaredTruncation(t, context: 'the dialog at $scale×');
      });
    }

    testWidgets('in a window narrower than the dialog, the content gives '
        'way: no overflow at 360 dp, 200 %', (t) async {
      await open(
        t,
        onSubmit: () async => false,
        below: tall(),
        size: const Size(360, 780),
        scale: 2,
      );
      expect(t.takeException(), isNull);
      final content = t.getSize(
        find.ancestor(of: emailField(), matching: find.byType(SizedBox)).last,
      );
      // 360 less the dialog's 40 dp a side, less its content padding, which
      // Flutter narrows at large text.
      expect(content.width, lessThan(360 - 2 * 40));
      expect(content.width, greaterThan(200));
      await t.ensureVisible(find.text('la dernière ligne'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('the focus when a dialog with no field opens (§2.17)', () {
    Future<void> openPlain(WidgetTester t, {bool? autofocusCancel}) async {
      pinSurface(t, size: const Size(1280, 900));
      await t.pumpWidget(
        wrapApp(
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => autofocusCancel == null
                    ? showFormDialog(
                        context: context,
                        title: 'Titre',
                        submitLabel: 'Envoyer',
                        onSubmit: () async => true,
                        child: const Text('Rien à saisir.'),
                      )
                    : showFormDialog(
                        context: context,
                        title: 'Titre',
                        submitLabel: 'Envoyer',
                        autofocusCancel: autofocusCancel,
                        onSubmit: () async => true,
                        child: const Text('Rien à saisir.'),
                      ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Ouvrir'));
      await t.pumpAndSettle();
    }

    bool cancelFocused(WidgetTester t) =>
        Focus.of(t.element(find.text('Annuler'))).hasPrimaryFocus;

    testWidgets('`autofocusCancel`: « Annuler » has it, and Entrée cancels', (
      t,
    ) async {
      await openPlain(t, autofocusCancel: true);
      expect(cancelFocused(t), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byType(FormDialog), findsNothing);
    });

    testWidgets('a caller that does not pass it: nothing takes it', (t) async {
      await openPlain(t);
      expect(cancelFocused(t), isFalse);
      expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    });
  });
}
