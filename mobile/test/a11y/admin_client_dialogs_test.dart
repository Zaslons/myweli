import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/fonts.dart';
import '_a11y.dart';

/// The dialogs of a client's page — « Bannir », « Réactiver », « Ouvrir un
/// litige », « Effacer le compte » — as they open and with an answer in them,
/// at the two sizes the console holds and on the OSes it runs on
/// (docs/design/admin-clients-page-erase.md §2.15, §8.5 item 12; SYSTEM.md
/// §13). In 360 dp at 200 % each is in its own widget test, and the lookup is
/// in `admin_clients_list_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const page = '/admin/users/user_1';

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);

  /// The field named [label], which is also the line drawn above it.
  Finder field(String label) => inDialog(
    find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is AppTextField && w.semanticsLabel == label,
      ),
      matching: find.byType(TextField),
    ),
  );

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// A dialog: how it opens, what is typed, its button, and what it says of
  /// the answer.
  final dialogs = <_Dialog>[
    _Dialog(
      'Bannir',
      open: find.text('Bannir'),
      submit: 'Bannir',
      script: (s) => s.ban = refusal(403, 'forbidden'),
      answer: 'Action non autorisée.',
    ),
    _Dialog(
      'Réactiver',
      open: find.text('Réactiver'),
      status: 'banned',
      submit: 'Réactiver',
      script: (s) => s.unban = refusal(403, 'forbidden'),
      answer: 'Action non autorisée.',
    ),
    _Dialog(
      'Ouvrir un litige',
      open: iconButtonNamed(
        'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 09:00',
      ),
      submit: 'Ouvrir',
      fields: ['Motif du litige (obligatoire)'],
      fill: (t) async => t.enterText(
        field('Motif du litige (obligatoire)'),
        'Acompte contesté',
      ),
      script: (s) => s.openDispute = refusal(409, 'dispute_already_open', {
        'disputeId': 'd1',
      }),
      answer: 'Un litige est déjà ouvert pour ce rendez-vous.',
    ),
    for (final (what, script, answer)
        in <(String, void Function(FakeAdminServer), String)>[
          (
            'a booking to come',
            (s) => s.erase = refusal(409, 'future_bookings', {
              'bookings': [bookingJson()],
              'total': 1,
            }),
            'Confirmé',
          ),
          (
            'an open dispute',
            (s) => s.erase = refusal(409, 'open_dispute', {
              'disputes': [openDisputeJson()],
            }),
            'Voir le litige',
          ),
        ])
      _Dialog(
        'Effacer le compte, $what',
        open: find.text('Effacer le compte'),
        submit: 'Effacer définitivement',
        fields: [
          'Numéro de dossier (obligatoire)',
          'Adresse e-mail du compte (obligatoire)',
          'Votre mot de passe admin (obligatoire)',
        ],
        fill: (t) async {
          await press(t, find.text('Demande vérifiée du client'));
          for (final (label, words) in [
            ('Numéro de dossier (obligatoire)', 'MWC-AB12CD'),
            ('Adresse e-mail du compte (obligatoire)', kClientEmail),
            ('Votre mot de passe admin (obligatoire)', 'mot-de-passe-de-test'),
          ]) {
            await t.enterText(field(label), words);
          }
        },
        script: script,
        answer: answer,
      ),
  ];

  Future<void> check(WidgetTester t, String at) async {
    expect(t.takeException(), isNull, reason: 'overflow at $at');
    expectNoGluedTokenBreaks(t, context: at);
    expectNoUndeclaredTruncation(t, context: at);
    expectNoVerticalClip(t, context: at);
    for (final text in t.widgetList<Text>(inDialog(find.byType(Text)))) {
      final words = text.data;
      // The case number's hint, inside its field, has one line of its own.
      if (words == null || words == 'MWC-XXXXXX') continue;
      expectNoMidWordBreak(t, words, at, within: dialog());
    }
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  }

  Future<void> run(WidgetTester t, _Dialog d, Size size, double scale) async {
    final at = '${size.width.toInt()} dp × $scale×';
    final server = FakeAdminServer()
      ..clientDetail['user_1'] = jsonResponse(
        clientDetailJson(
          row: clientRow(status: d.status),
          suspension: d.status == 'banned' ? suspensionJson() : null,
        ),
      );
    d.script(server);
    await pumpConsole(t, server, location: page, size: size, scale: scale);
    await press(t, d.open);
    expect(dialog(), findsOneWidget, reason: 'the scenario');
    await check(t, '$at, open');

    await d.fill?.call(t);
    await t.pumpAndSettle();
    for (final label in d.fields) {
      // Drawn above the field as a line that wraps; heard once, on the field.
      expect(inDialog(find.text(label)), findsOneWidget, reason: label);
      expect(find.semantics.byLabel(label), findsOne, reason: label);
      expect(
        t.getSemantics(field(label)),
        isSemantics(isTextField: true, label: label),
      );
    }
    await press(t, inDialog(find.text(d.submit)).last);
    await check(t, '$at, answered');
    expect(find.text(d.answer).last.hitTestable(), findsOneWidget);
    expect(
      find.descendant(
        of: inDialog(find.byType(InlineFeedback)),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.liveRegion ?? false),
        ),
      ),
      findsOneWidget,
      reason: 'the answer is announced',
    );
  }

  testWidgets('Tab in « Effacer le compte », refused: the reasons, the case '
      'number, the address, the password, the refusal’s link, « Annuler », '
      'the button', (t) async {
    final erase = dialogs.firstWhere((d) => d.submit.startsWith('Effacer'));
    final server = FakeAdminServer();
    erase.script(server);
    await pumpConsole(t, server, location: page, size: kConsoleWide);
    await press(t, erase.open);
    await erase.fill!(t);
    await press(t, inDialog(find.text(erase.submit)));
    Focus.of(
      t.element(inDialog(find.text('Demande vérifiée du client'))),
    ).requestFocus();
    await t.pump();

    String at() {
      final context = FocusManager.instance.primaryFocus!.context!;
      final field = context.findAncestorWidgetOfExactType<AppTextField>();
      if (field != null) return field.semanticsLabel!;
      if (context.findAncestorWidgetOfExactType<RadioListTile<String>>() !=
              null ||
          context.widget is RadioListTile<String>) {
        return 'the reasons';
      }
      final words = <String>[];
      void visit(Element e) {
        if (e.widget case Text(:final data?)) words.add(data);
        e.visitChildren(visit);
      }

      (context as Element).visitChildren(visit);
      return words.first;
    }

    final order = [at()];
    for (var i = 0; i < 6; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      order.add(at());
    }
    expect(order, [
      'the reasons',
      ...erase.fields,
      'Salon Belle Vue',
      'Annuler',
      'Effacer définitivement',
    ]);
  });

  for (final d in dialogs) {
    for (final (size, scale) in [
      (const Size(840, 1200), 2.0),
      (const Size(1280, 1000), 1.0),
    ]) {
      testWidgets('« ${d.name} »: nothing cut, every target 48 dp and named, '
          'its fields named once, its answer announced and in view, in '
          '${size.width.toInt()} dp × $scale×', (t) async {
        final handle = t.ensureSemantics();
        await run(t, d, size, scale);
        handle.dispose();
      });
    }

    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      testWidgets('« ${d.name} » on ${platform.name}', (t) async {
        final handle = t.ensureSemantics();
        debugDefaultTargetPlatformOverride = platform;
        try {
          await run(t, d, const Size(1280, 1000), 1);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        handle.dispose();
      });
    }
  }
}

class _Dialog {
  const _Dialog(
    this.name, {
    required this.open,
    required this.submit,
    required this.script,
    required this.answer,
    this.status = 'active',
    this.fields = const [],
    this.fill,
  });

  final String name, submit, answer, status;
  final Finder open;
  final List<String> fields;
  final Future<void> Function(WidgetTester t)? fill;
  final void Function(FakeAdminServer server) script;
}
