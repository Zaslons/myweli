import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/screens/admin/widgets/admin_search_field.dart';

import '../a11y/_a11y.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `AdminSearchField` — the console lists' search box, alone (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.6, §2.11, §8 « Console »
/// item 6): it shows the query its list applies and follows it, its clear
/// button, where the focus goes, and the message under it.
///
/// What a list does with it — reloading, the « @ » rule, the empty state's
/// own « Effacer la recherche » — is each screen's test.
void main() {
  setUpAll(loadRealFonts);

  const hint = 'Nom ou adresse du salon…';
  const sentence =
      'Pour chercher une adresse e-mail, utilisez « Trouver par e-mail ».';

  late List<String> submitted;
  late List<String> changed;
  late int cleared;

  setUp(() {
    submitted = [];
    changed = [];
    cleared = 0;
  });

  /// The field under a parent that can hand it another query, tab or
  /// message — as a list's screen does when its store changes.
  Future<void> pumpField(
    WidgetTester t, {
    String value = '',
    Object? resetKey,
    String? message,
    FocusNode? focusNode,
    bool withOnClear = true,
    double scale = 1,
  }) async {
    pinSurface(t, size: const Size(800, 600), scale: scale);
    await t.pumpWidget(
      wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Something else that takes the focus: the list's tab.
                TextButton(onPressed: () {}, child: const Text('Tous')),
                AdminSearchField(
                  hint: hint,
                  value: value,
                  resetKey: resetKey,
                  message: message,
                  focusNode: focusNode,
                  onSubmitted: submitted.add,
                  onChanged: changed.add,
                  onClear: withOnClear ? () => cleared++ : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String shown(WidgetTester t) =>
      t.widget<EditableText>(find.byType(EditableText)).controller.text;

  bool fieldHasFocus(WidgetTester t) =>
      t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  Finder clearButton() => find.byTooltip('Effacer la recherche');

  /// The paragraph that draws [text], for the style it resolved to.
  RenderParagraph drawn(WidgetTester t, String text) =>
      t.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text(text),
          matching: find.byType(RichText),
          matchRoot: true,
        ),
      );

  group('it shows the query its list applies (§2.6)', () {
    testWidgets('when it is first drawn: the page left and come back to is '
        'still filtered, and the box says by what', (t) async {
      await pumpField(t, value: 'divine');
      expect(shown(t), 'divine');
      expect(find.text('divine'), findsOneWidget);
    });

    testWidgets('with no query: empty, the hint shown', (t) async {
      await pumpField(t);
      expect(shown(t), '');
      expect(find.text(hint), findsOneWidget);
      expect(t.getSize(find.byType(AdminSearchField)).width, 240);
    });

    testWidgets('it FOLLOWS the query changed from outside: emptied by the '
        'empty state’s button, set by the list', (t) async {
      await pumpField(t, value: 'divine');
      await pumpField(t);
      expect(shown(t), '', reason: 'cleared from outside the field');
      expect(clearButton(), findsNothing);

      await pumpField(t, value: 'excellence');
      expect(shown(t), 'excellence');
      expect(clearButton(), findsOneWidget);
    });

    testWidgets('it shows what the list APPLIED, not what was typed: a '
        'query the list trimmed', (t) async {
      await pumpField(t);
      await t.enterText(find.byType(TextField), '  divine ');
      await pumpField(t, value: 'divine');
      expect(shown(t), 'divine');
    });

    testWidgets('text typed and not submitted stays through the list’s '
        'rebuilds: a quiet re-read does not empty the box', (t) async {
      await pumpField(t, value: 'divine', resetKey: 0);
      await t.enterText(find.byType(TextField), 'divine cocody');
      // The parent rebuilds with the same query and the same tab.
      await pumpField(t, value: 'divine', resetKey: 0);
      await pumpField(t, value: 'divine', resetKey: 0, message: sentence);
      expect(shown(t), 'divine cocody');
    });

    testWidgets('a tab change puts the applied query back: what was typed '
        'and not submitted is dropped', (t) async {
      await pumpField(t, value: 'divine', resetKey: 0);
      await t.enterText(find.byType(TextField), 'awa@example.com');
      expect(shown(t), 'awa@example.com');

      await pumpField(t, value: 'divine', resetKey: 1);
      expect(shown(t), 'divine');

      // With no query applied, the box empties.
      await pumpField(t, resetKey: 1);
      await t.enterText(find.byType(TextField), 'jamais envoyé');
      await pumpField(t, resetKey: 2);
      expect(shown(t), '');
      expect(clearButton(), findsNothing);
    });

    testWidgets('following the query is not an edit: `onChanged` hears the '
        'typing only', (t) async {
      await pumpField(t, value: 'divine', resetKey: 0);
      await pumpField(t, value: 'excellence', resetKey: 1);
      expect(changed, isEmpty);
      await t.enterText(find.byType(TextField), 'ex');
      expect(changed, ['ex']);
    });
  });

  testWidgets('the hint is whole at 200 % text: it wraps and the field '
      'grows, where one line cut it with an ellipsis', (t) async {
    await pumpField(t);
    expect(t.getSize(find.byType(AdminSearchField)).height, 48);

    await pumpField(t, scale: 2);
    expect(t.takeException(), isNull);
    expect(drawn(t, hint).didExceedMaxLines, isFalse);
    expect(
      t.getSize(find.byType(AdminSearchField)).height,
      greaterThan(48),
      reason: 'a box that holds text has no fixed height (§13.3)',
    );
    expectNoMidWordBreak(t, hint, '240 dp, 200 %');
  });

  testWidgets('Enter applies what the field holds, as before', (t) async {
    await pumpField(t);
    await t.enterText(find.byType(TextField), 'divine');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pump();
    expect(submitted, ['divine']);
    expect(cleared, 0);
    expect(shown(t), 'divine', reason: 'the field keeps it');
  });

  group('the clear button (§2.6)', () {
    testWidgets('shows while the field holds text — typed or applied — and '
        'only then', (t) async {
      await pumpField(t);
      expect(clearButton(), findsNothing);

      await t.enterText(find.byType(TextField), 'd');
      await t.pump();
      expect(clearButton(), findsOneWidget);

      await t.enterText(find.byType(TextField), '');
      await t.pump();
      expect(clearButton(), findsNothing);

      await pumpField(t, value: 'divine');
      expect(clearButton(), findsOneWidget);
    });

    testWidgets('empties the field, calls `onClear` once — not Enter’s '
        'callback — and the focus is in the field', (t) async {
      await pumpField(t, value: 'divine');
      expect(fieldHasFocus(t), isFalse, reason: 'the fixture');

      await t.tap(clearButton());
      await t.pump();

      expect(shown(t), '');
      expect(cleared, 1);
      expect(submitted, isEmpty);
      expect(changed, [''], reason: 'the clear is an edit too');
      expect(clearButton(), findsNothing, reason: 'it disappears when pressed');
      expect(fieldHasFocus(t), isTrue);
    });

    testWidgets('pressed from the keyboard: the button had the focus and is '
        'gone, so the field takes it', (t) async {
      await pumpField(t, value: 'divine');
      // Tab from the field to its clear button.
      await t.showKeyboard(find.byType(TextField));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(fieldHasFocus(t), isFalse);
      expect(
        Focus.of(t.element(find.byIcon(Icons.close))).hasFocus,
        isTrue,
        reason: 'the fixture: the clear button has the focus',
      );

      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(cleared, 1);
      expect(shown(t), '');
      expect(fieldHasFocus(t), isTrue);
    });

    testWidgets('typed and never submitted, then cleared: the list is still '
        'told, and the field keeps the focus', (t) async {
      await pumpField(t);
      await t.showKeyboard(find.byType(TextField));
      await t.enterText(find.byType(TextField), 'awa@example.com');
      await t.pump();
      await t.tap(clearButton());
      await t.pump();
      expect(shown(t), '');
      expect(cleared, 1);
      expect(fieldHasFocus(t), isTrue);
    });

    testWidgets('a screen that passes no `onClear` still reloads at once: '
        'the empty query is submitted', (t) async {
      await pumpField(t, value: 'divine', withOnClear: false);
      await t.tap(clearButton());
      await t.pump();
      expect(shown(t), '');
      expect(submitted, ['']);
      expect(cleared, 0);
      expect(fieldHasFocus(t), isTrue);
    });

    testWidgets('a 48 dp target with its name; the field’s other targets '
        'pass too (§13.2, §13.4)', (t) async {
      final handle = t.ensureSemantics();
      await pumpField(t, value: 'divine');
      final size = t.getSize(find.widgetWithIcon(IconButton, Icons.close));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      expect(
        t.getSemantics(find.widgetWithIcon(IconButton, Icons.close)),
        isSemantics(
          tooltip: 'Effacer la recherche',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  });

  group('the screen’s own focus node', () {
    testWidgets('a screen sends the focus to the field: after the empty '
        'state’s « Effacer la recherche », whose button is gone', (t) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await pumpField(t, value: 'divine', focusNode: node);
      expect(fieldHasFocus(t), isFalse);

      node.requestFocus();
      await t.pump();
      expect(fieldHasFocus(t), isTrue);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode,
        same(node),
      );
    });

    testWidgets('the node is the screen’s: the field does not dispose it', (
      t,
    ) async {
      final node = FocusNode();
      await pumpField(t, focusNode: node);
      await t.pumpWidget(const SizedBox.shrink());
      // A disposed node throws on use in debug.
      expect(() => node.addListener(() {}), returnsNormally);
      node.dispose();
    });

    testWidgets('with none given, the clear still returns the focus', (
      t,
    ) async {
      await pumpField(t, value: 'divine');
      await t.tap(clearButton());
      await t.pump();
      expect(fieldHasFocus(t), isTrue);
    });
  });

  group('the message under the field (§2.6)', () {
    testWidgets('none by default; when given, under the field, in the '
        'error’s colour, and the field keeps what was typed', (t) async {
      await pumpField(t);
      expect(find.text(sentence), findsNothing);
      final bare = t.getSize(find.byType(AdminSearchField)).height;

      await t.enterText(find.byType(TextField), 'awa@example.com');
      await pumpField(t, message: sentence);
      await t.pumpAndSettle();

      expect(find.text(sentence), findsOneWidget);
      expect(shown(t), 'awa@example.com');
      expect(drawn(t, sentence).text.style?.color, AppColors.error);
      final field = t.getRect(find.byType(EditableText));
      expect(t.getRect(find.text(sentence)).top, greaterThan(field.bottom));
      expect(
        t.getSize(find.byType(AdminSearchField)).height,
        greaterThan(bare),
        reason: 'the field grows: nothing is drawn over what is under it',
      );
    });

    testWidgets('it is the field’s: reached from the field’s node, and '
        'announced when it appears', (t) async {
      final handle = t.ensureSemantics();
      await pumpField(t, message: sentence);
      await t.pumpAndSettle();
      final node = t.getSemantics(find.text(sentence));
      expect(node.label, sentence);
      expect(
        node.getSemanticsData().flagsCollection.isLiveRegion,
        isTrue,
        reason: 'a screen reader hears it without going to look for it',
      );
      handle.dispose();
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the whole sentence, at $scale× text: wrapped, never '
          'cut, no word broken, nothing overflowing', (t) async {
        await pumpField(
          t,
          value: 'awa@example.com',
          message: sentence,
          scale: scale,
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expectNoUndeclaredTruncation(t, context: 'the search field at $scale×');
        // And no declared one: `errorText` is cut to a number of lines with
        // an ellipsis, which is why the sentence is not drawn through it.
        final message = t.widget<Text>(find.text(sentence));
        expect(message.maxLines, isNull);
        expect(message.overflow, isNull);
        expect(drawn(t, sentence).didExceedMaxLines, isFalse);
        expectNoMidWordBreak(t, sentence, '$scale×');
      });
    }

    testWidgets('taken down when the screen says so', (t) async {
      await pumpField(t, message: sentence);
      await t.pumpAndSettle();
      await pumpField(t);
      await t.pumpAndSettle();
      expect(find.text(sentence), findsNothing);
    });
  });
}
