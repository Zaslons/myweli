import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/core/utils/text_fit.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/screens/admin/widgets/admin_stacked_table.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';

import '../a11y/_a11y.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `AdminOwnerContact` — « Propriétaire » on the admin's Salons list, alone
/// (B20.1 — docs/design/admin-salons-list-owner.md §2.3, §8 « Console » items
/// 2 and 3): every case of the cell, what « Copier » puts on the clipboard
/// and says, what a screen reader hears, and that what the cell tells the
/// table's measure is what it draws.
///
/// The list that feeds it, and the salon page's card built from its rows,
/// are those screens' own tests.
void main() {
  setUpAll(loadRealFonts);

  const email = 'awa@example.com';
  const phone = '+2250707070707';
  const phoneShown = '+225 07 07 07 07 07';
  const salonPhone = '+2250505050505';
  const salonShown = '+225 05 05 05 05 05';
  const zeroWidthSpace = '\u200B';

  Widget host(Widget body, {double width = 400}) => wrapApp(
    theme: AppTheme.consoleTheme(fontFamily: kRealFont),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: body),
      ),
    ),
  );

  Future<void> pumpCell(
    WidgetTester t,
    AdminOwnerContact cell, {
    double width = 400,
    double scale = 1,
  }) async {
    pinSurface(t, size: const Size(1000, 800), scale: scale);
    await t.pumpWidget(host(cell, width: width));
  }

  /// Lets a bar finish coming in (no `pumpAndSettle`: the house rule).
  Future<void> settleIn(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Color? colorOf(WidgetTester t, String text) =>
      t.widget<Text>(find.text(text)).style?.color;

  /// The lines the paragraph found by [text] is drawn on.
  List<String> linesOf(WidgetTester t, Finder text) {
    final p = t.renderObject<RenderParagraph>(
      find.descendant(
        of: text,
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    );
    final drawn = p.text.toPlainText();
    final lines = <int, String>{};
    for (var i = 0; i < drawn.length; i++) {
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.isEmpty) continue;
      final top = boxes.first.top.round();
      lines[top] = (lines[top] ?? '') + drawn[i];
    }
    return [for (final l in lines.values) l.trim()];
  }

  /// Every labelled semantics node under the cell, in the order a screen
  /// reader walks them.
  List<String> heard(WidgetTester t) {
    final out = <String>[];
    void walk(SemanticsNode node) {
      final label = node.label.isNotEmpty ? node.label : node.tooltip;
      if (label.isNotEmpty) out.add(label);
      node
          .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
          .forEach(walk);
    }

    walk(t.getSemantics(find.byType(Scaffold)));
    return out;
  }

  group('each case of §2.3', () {
    testWidgets('an owner with an address: the address, the owner’s phone, '
        'and « Copier l’e-mail »', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: phone,
        ),
      );

      final address = t.widget<Text>(drawnEmail(email));
      expect(address.data, Formatters.breakableEmail(email));
      expect(
        address.semanticsLabel,
        email,
        reason: 'a screen reader never hears the break marks',
      );
      expect(address.style?.color, isNot(AppColors.textTertiary));
      expect(find.text(phoneShown), findsOneWidget);
      // The salon's phone is the owner's: it shows once.
      expect(find.textContaining('Salon :'), findsNothing);
      expect(find.byType(StatusChip), findsNothing);
      expect(find.byType(IconButton), findsOneWidget);
      expect(find.byTooltip(kCopyEmail), findsOneWidget);
    });

    testWidgets('the salon’s own phone, only when it differs: « Salon : » '
        'and the number, on a third line', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: salonPhone,
        ),
      );
      expect(find.text('Salon : $salonShown'), findsOneWidget);

      final tops = [
        t.getTopLeft(drawnEmail(email)).dy,
        t.getTopLeft(find.text(phoneShown)).dy,
        t.getTopLeft(find.text('Salon : $salonShown')).dy,
      ];
      expect(tops[0], lessThan(tops[1]));
      expect(tops[1], lessThan(tops[2]));
    });

    testWidgets('`+225…` and the local form are one number: it shows once', (
      t,
    ) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: '07 07 07 07 07',
        ),
      );
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.textContaining('Salon :'), findsNothing);
    });

    testWidgets('no address and a phone: « Pas d’e-mail », muted, the phone, '
        'and the button copies the NUMBER', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: null,
          phone: phone,
          salonPhone: salonPhone,
        ),
      );
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(colorOf(t, 'Pas d’e-mail'), AppColors.textTertiary);
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.text('Salon : $salonShown'), findsOneWidget);
      // A phone is never shown as if it were an address.
      expect(find.byType(AdminEmailText), findsNothing);
      expect(find.byTooltip(kCopyEmail), findsNothing);
      expect(find.byTooltip('Copier le numéro'), findsOneWidget);
      expect(find.byType(IconButton), findsOneWidget);
    });

    testWidgets('neither an address nor a phone: « Pas d’e-mail », NO '
        'button, and the salon’s phone when it has one', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: null,
          phone: null,
          salonPhone: salonPhone,
        ),
      );
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.text('Salon : $salonShown'), findsOneWidget);

      await pumpCell(
        t,
        const AdminOwnerContact.known(email: null, phone: null),
      );
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(find.textContaining('Salon :'), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('a blank address or phone is none: never an empty line '
        'with a button', (t) async {
      await pumpCell(t, const AdminOwnerContact.known(email: '  ', phone: ''));
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(find.byType(AdminEmailText), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('an Apple relay address: the address as stored, and the '
        'neutral pill « Relais Apple », with no tooltip', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: kRelayAddress, phone: phone),
      );
      expect(drawnEmail(kRelayAddress), findsOneWidget);
      final pill = t.widget<StatusChip>(find.byType(StatusChip));
      expect(pill.label, 'Relais Apple');
      expect(pill.kind, AdminChipKind.neutral);
      // A pill cannot take the keyboard's focus: a tooltip would reach a
      // mouse only. The one tooltip here is the button's.
      expect(
        find.ancestor(
          of: find.byType(StatusChip),
          matching: find.byType(Tooltip),
        ),
        findsNothing,
      );
      expect(find.byType(Tooltip), findsOneWidget);
      expect(find.byTooltip(kCopyEmail), findsOneWidget);
    });

    testWidgets('the store-review account: « Compte de revue », and the '
        'copy button stays', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: email,
          phone: phone,
          reviewAccount: true,
        ),
      );
      final pill = t.widget<StatusChip>(find.byType(StatusChip));
      expect(pill.label, 'Compte de revue');
      expect(pill.kind, AdminChipKind.neutral);
      expect(find.byTooltip(kCopyEmail), findsOneWidget);
    });

    testWidgets('both marks, the relay’s first', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: kRelayAddress,
          phone: null,
          reviewAccount: true,
        ),
      );
      expect(
        [
          for (final p in t.widgetList<StatusChip>(find.byType(StatusChip)))
            p.label,
        ],
        ['Relais Apple', 'Compte de revue'],
      );
    });

    testWidgets('no active owner: « sans propriétaire », muted, no button, '
        'and the salon’s phone — the only contact left', (t) async {
      await pumpCell(t, const AdminOwnerContact.none(salonPhone: salonPhone));
      expect(find.text('sans propriétaire'), findsOneWidget);
      expect(colorOf(t, 'sans propriétaire'), AppColors.textTertiary);
      expect(find.text('Salon : $salonShown'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.text('Pas d’e-mail'), findsNothing);

      await pumpCell(t, const AdminOwnerContact.none());
      expect(find.text('sans propriétaire'), findsOneWidget);
      expect(find.textContaining('Salon :'), findsNothing);
    });

    testWidgets('a server that does not say: « — », and NEVER « sans '
        'propriétaire »', (t) async {
      await pumpCell(t, const AdminOwnerContact.unknown());
      expect(find.text('—'), findsOneWidget);
      expect(find.text('sans propriétaire'), findsNothing);
      expect(find.text('Pas d’e-mail'), findsNothing);
      expect(find.byType(IconButton), findsNothing);

      // Whatever else it is handed: unknown says nothing it does not know.
      await pumpCell(
        t,
        const AdminOwnerContact(
          presence: AdminOwnerPresence.unknown,
          email: email,
          phone: phone,
          salonPhone: salonPhone,
          reviewAccount: true,
        ),
      );
      expect(find.text('—'), findsOneWidget);
      expect(find.byType(Text), findsOneWidget);
      expect(find.byType(StatusChip), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('no owner never shows an owner’s values it was handed', (
      t,
    ) async {
      await pumpCell(
        t,
        const AdminOwnerContact(
          presence: AdminOwnerPresence.none,
          email: email,
          phone: phone,
          reviewAccount: true,
        ),
      );
      expect(find.text('sans propriétaire'), findsOneWidget);
      expect(find.byType(Text), findsOneWidget);
      expect(find.byType(StatusChip), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });
  });

  group('« Copier »', () {
    testWidgets('puts the RAW address on the clipboard — no break mark — '
        'and says « E-mail copié », a 3 s success bar', (t) async {
      final clipboard = mockClipboard(t);
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: kLongAddress, phone: phone),
      );
      // The control: what is DRAWN does hold the marks.
      expect(
        t.widget<Text>(drawnEmail(kLongAddress)).data,
        contains(zeroWidthSpace),
      );

      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);

      expect(clipboard.writes, [kLongAddress]);
      expect(clipboard.text, isNot(contains(zeroWidthSpace)));
      expect(find.text('E-mail copié'), findsOneWidget);
      final bar = t.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.backgroundColor, AppColors.success);
      expect(bar.duration, const Duration(seconds: 3));
    });

    testWidgets('the address as stored, its case kept', (t) async {
      final clipboard = mockClipboard(t);
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: 'Awa.Kone@Example.com', phone: ''),
      );
      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);
      expect(clipboard.writes, ['Awa.Kone@Example.com']);
    });

    testWidgets('with no address: the owner’s number as STORED, not as '
        'grouped, and « Numéro copié »', (t) async {
      final clipboard = mockClipboard(t);
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: null,
          phone: phone,
          salonPhone: salonPhone,
        ),
      );
      await t.tap(find.byTooltip('Copier le numéro'));
      await settleIn(t);

      expect(clipboard.writes, [
        phone,
      ], reason: 'the owner’s, never the salon’s');
      expect(find.text('Numéro copié'), findsOneWidget);
      expect(
        t.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        AppColors.success,
      );
    });

    testWidgets('a refused write: « La copie a échoué. Réessayez. », an '
        'error bar, and never « copié »', (t) async {
      final clipboard = mockClipboard(t)..refuse = true;
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: email, phone: phone),
      );
      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);

      expect(t.takeException(), isNull, reason: 'the refusal is caught');
      expect(clipboard.writes, isEmpty);
      expect(find.text('La copie a échoué. Réessayez.'), findsOneWidget);
      expect(find.text('E-mail copié'), findsNothing);
      final bar = t.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.backgroundColor, AppColors.error);
      expect(bar.duration, const Duration(seconds: 6));
    });

    testWidgets('a failure that is not a PlatformException is a failure '
        'too: the error bar, and nothing thrown', (t) async {
      // What a browser's refusal is made of is not known here, so anything
      // thrown is « failed ». A handler that throws would not prove it: the
      // channel turns whatever a handler throws into a PlatformException.
      // An answer the channel cannot read is another error altogether.
      final messenger = t.binding.defaultBinaryMessenger;
      const codec = JSONMethodCodec();
      messenger.setMockMessageHandler(SystemChannels.platform.name, (
        message,
      ) async {
        // Only the clipboard's write: a tap's sound goes the same way.
        return codec.decodeMethodCall(message).method == 'Clipboard.setData'
            ? ByteData.sublistView(
                Uint8List.fromList(utf8.encode('{"not": "an envelope"}')),
              )
            : codec.encodeSuccessEnvelope(null);
      });
      addTearDown(
        () =>
            messenger.setMockMessageHandler(SystemChannels.platform.name, null),
      );
      // The fixture: this IS another error than the one a refusal throws.
      await expectLater(
        Clipboard.setData(const ClipboardData(text: 'x')),
        throwsA(isNot(isA<PlatformException>())),
      );

      await pumpCell(
        t,
        const AdminOwnerContact.known(email: email, phone: phone),
      );
      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);

      expect(t.takeException(), isNull);
      expect(find.text('La copie a échoué. Réessayez.'), findsOneWidget);
      expect(find.text('E-mail copié'), findsNothing);
    });

    testWidgets('the write is awaited: no bar while the clipboard has not '
        'answered, then the one that is true', (t) async {
      final answer = Completer<void>();
      var asked = 0;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method != 'Clipboard.setData') return null;
          asked++;
          await answer.future;
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: email, phone: phone),
      );
      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);
      expect(asked, 1);
      expect(find.byType(SnackBar), findsNothing, reason: 'not written yet');

      answer.complete();
      await settleIn(t);
      expect(find.text('E-mail copié'), findsOneWidget);
    });

    testWidgets('in a row that opens on a tap, the press is the button’s: '
        'the row does not open', (t) async {
      final clipboard = mockClipboard(t);
      var opened = 0;
      pinSurface(t, size: const Size(1000, 800));
      await t.pumpWidget(
        host(
          width: 900,
          AdminDataTable(
            emptyTitle: 'Aucun salon',
            columns: const [
              AdminColumn('Salon'),
              AdminColumn('Propriétaire', flex: 2),
            ],
            rows: [
              AdminRow(
                onTap: () => opened++,
                cells: const [
                  Text('Beauté Divine'),
                  AdminOwnerContact.known(email: email, phone: phone),
                ],
              ),
            ],
          ),
        ),
      );

      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);
      expect(clipboard.writes, [email]);
      expect(opened, 0, reason: 'the press did not reach the row');

      // The control: the row does open, from the cell's own text.
      await t.tap(drawnEmail(email));
      await t.pump();
      expect(opened, 1);
      expect(clipboard.writes, [email], reason: 'and nothing was copied');
    });

    testWidgets('a 48 dp target whose tooltip is its name (§13.2, §13.4)', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      for (final cell in const [
        AdminOwnerContact.known(email: email, phone: phone),
        AdminOwnerContact.known(email: null, phone: phone),
      ]) {
        await pumpCell(t, cell, width: 160);
        final size = t.getSize(find.byType(IconButton));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      }
      handle.dispose();
    });
  });

  group('what a screen reader hears (§2.3)', () {
    const cases = <(String, AdminOwnerContact, String, String?)>[
      (
        'address and phone',
        AdminOwnerContact.known(email: email, phone: phone, salonPhone: phone),
        'Propriétaire : awa@example.com, téléphone +225 07 07 07 07 07.',
        kCopyEmail,
      ),
      (
        'with the salon’s phone',
        AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: salonPhone,
        ),
        'Propriétaire : awa@example.com, téléphone +225 07 07 07 07 07. '
            'Téléphone du salon : +225 05 05 05 05 05.',
        kCopyEmail,
      ),
      (
        'with the relay’s mark',
        AdminOwnerContact.known(email: kRelayAddress, phone: phone),
        'Propriétaire : $kRelayAddress, téléphone +225 07 07 07 07 07. '
            'Relais Apple.',
        kCopyEmail,
      ),
      (
        'with the review account’s mark, after the salon’s phone',
        AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: salonPhone,
          reviewAccount: true,
        ),
        'Propriétaire : awa@example.com, téléphone +225 07 07 07 07 07. '
            'Téléphone du salon : +225 05 05 05 05 05. Compte de revue.',
        kCopyEmail,
      ),
      (
        'an address and no phone',
        AdminOwnerContact.known(email: email, phone: null),
        'Propriétaire : awa@example.com.',
        kCopyEmail,
      ),
      (
        'no address',
        AdminOwnerContact.known(email: null, phone: phone),
        'Propriétaire : pas d’e-mail, téléphone +225 07 07 07 07 07.',
        'Copier le numéro',
      ),
      (
        'neither',
        AdminOwnerContact.known(email: null, phone: null),
        'Propriétaire : pas d’e-mail.',
        null,
      ),
      (
        'neither, with the salon’s phone',
        AdminOwnerContact.known(
          email: null,
          phone: null,
          salonPhone: salonPhone,
        ),
        'Propriétaire : pas d’e-mail. '
            'Téléphone du salon : +225 05 05 05 05 05.',
        null,
      ),
      ('no owner', AdminOwnerContact.none(), 'Sans propriétaire.', null),
      (
        'no owner, with the salon’s phone',
        AdminOwnerContact.none(salonPhone: salonPhone),
        'Sans propriétaire. Téléphone du salon : +225 05 05 05 05 05.',
        null,
      ),
      (
        'an older server',
        AdminOwnerContact.unknown(),
        'Propriétaire : non disponible.',
        null,
      ),
    ];

    for (final (name, cell, sentence, button) in cases) {
      testWidgets('$name: one sentence'
          '${button == null ? ', and no button' : ', then the button'}', (
        t,
      ) async {
        final handle = t.ensureSemantics();
        await pumpCell(t, cell);

        expect(cell.sentence, sentence);
        // The drawn lines are not read a second time: the sentence, then the
        // button, and nothing else.
        expect(heard(t), [sentence, ?button]);
        handle.dispose();
      });
    }

    testWidgets('the sentence is a node of its own, not a button; the '
        'button is one, by its name', (t) async {
      final handle = t.ensureSemantics();
      const cell = AdminOwnerContact.known(email: kLongAddress, phone: phone);
      await pumpCell(t, cell);

      final sentence = t.getSemantics(find.bySemanticsLabel(cell.sentence));
      expect(sentence.label, isNot(contains(zeroWidthSpace)));
      expect(
        sentence.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );
      expect(
        t.getSemantics(find.byType(IconButton)),
        isSemantics(tooltip: kCopyEmail, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('in a row that opens on a tap, the cell’s sentence is still '
        'its own node: the row does not read it as its name', (t) async {
      final handle = t.ensureSemantics();
      const cell = AdminOwnerContact.known(email: email, phone: phone);
      pinSurface(t, size: const Size(1000, 800));
      await t.pumpWidget(
        host(
          width: 900,
          AdminDataTable(
            emptyTitle: 'Aucun salon',
            columns: const [
              AdminColumn('Salon'),
              AdminColumn('Propriétaire', flex: 2),
            ],
            rows: [
              AdminRow(
                onTap: () {},
                cells: const [Text('Beauté Divine'), cell],
              ),
            ],
          ),
        ),
      );
      final sentence = t.getSemantics(find.bySemanticsLabel(cell.sentence));
      expect(sentence.label, cell.sentence);
      expect(
        sentence.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );
      handle.dispose();
    });
  });

  group('the address and the phones, drawn', () {
    testWidgets('a long address breaks at its seams only, in two lines '
        'beside its button', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(email: kLongAddress, phone: phone),
        width: 298,
      );
      expect(t.takeException(), isNull);
      expectEmailAddressOnItsOwnLine(t, kLongAddress, '298 dp');
      expect(linesOf(t, drawnEmail(kLongAddress)), hasLength(2));
      expect(linesOf(t, find.text(phoneShown)), [phoneShown]);
    });

    testWidgets('the text takes what the button leaves: the cell’s width '
        'less `buttonExtent`', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: kLongAddress,
          phone: phone,
          salonPhone: salonPhone,
        ),
        width: 298,
      );
      expect(AdminOwnerContact.buttonExtent, 48 + AppTheme.spacingS);
      final column = t.getSize(
        find
            .ancestor(of: find.text(phoneShown), matching: find.byType(Column))
            .first,
      );
      expect(column.width, 298 - AdminOwnerContact.buttonExtent);
      final button = t.getRect(find.byType(IconButton));
      expect(button.right, 298);
      expect(button.width, 48);
    });

    testWidgets('with no button the text has the whole cell', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.none(salonPhone: salonPhone),
        width: 200,
      );
      final column = t.getSize(
        find
            .ancestor(
              of: find.text('sans propriétaire'),
              matching: find.byType(Column),
            )
            .first,
      );
      expect(column.width, 200);
    });

    // The relay's domain is one seam piece wider than this cell at 200 %:
    // it breaks inside, as §13.3 allows when no layout has more to give —
    // which is why the TABLE measures, and becomes blocks first.
    testWidgets('200 % text in a narrow cell: nothing overflows, nothing is '
        'cut, and no pill breaks inside a word', (t) async {
      await pumpCell(
        t,
        const AdminOwnerContact.known(
          email: kRelayAddress,
          phone: phone,
          salonPhone: salonPhone,
          reviewAccount: true,
        ),
        width: 300,
        scale: 2,
      );
      expect(t.takeException(), isNull, reason: 'no overflow');
      expectNoUndeclaredTruncation(t, context: 'the cell at 300 dp, 200 %');
      for (final label in ['Relais Apple', 'Compte de revue']) {
        expectNoMidWordBreak(t, label, '300 dp, 200 %');
      }
    });
  });

  group('what the cell tells the table’s measure (§2.4)', () {
    Future<TextFit> fitOf(WidgetTester t) async {
      late TextFit fit;
      pinSurface(t, size: const Size(1000, 800));
      await t.pumpWidget(
        host(
          Builder(
            builder: (context) {
              fit = TextFit.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return fit;
    }

    /// `(text, fixedWidth)` of each string.
    List<(String, double?)> told(AdminOwnerContact cell) => [
      for (final text in cell.cellTexts) (text.text, text.fixedWidth),
    ];

    const side = AdminOwnerContact.buttonExtent;

    test('every string it draws, each with what sits beside it', () {
      expect(
        told(
          const AdminOwnerContact.known(
            email: kRelayAddress,
            phone: phone,
            salonPhone: salonPhone,
            reviewAccount: true,
          ),
        ),
        [
          // The RAW address: the measure marks it itself.
          (kRelayAddress, side),
          (phoneShown, side),
          ('Salon : $salonShown', side),
          ('Relais Apple', side + AdminOwnerContact.markPadding),
          ('Compte de revue', side + AdminOwnerContact.markPadding),
        ],
      );
      expect(told(const AdminOwnerContact.known(email: null, phone: phone)), [
        ('Pas d’e-mail', side),
        (phoneShown, side),
      ]);
    });

    test('with no button, nothing is taken from the column: a width of 0 '
        'REPLACES the column’s', () {
      expect(
        told(
          const AdminOwnerContact.known(
            email: null,
            phone: null,
            salonPhone: salonPhone,
          ),
        ),
        [('Pas d’e-mail', 0.0), ('Salon : $salonShown', 0.0)],
      );
      expect(told(const AdminOwnerContact.none(salonPhone: salonPhone)), [
        ('sans propriétaire', 0.0),
        ('Salon : $salonShown', 0.0),
      ]);
      expect(told(const AdminOwnerContact.unknown()), [('—', 0.0)]);
    });

    test('the same phone twice is told once, as it is drawn once', () {
      expect(
        told(
          const AdminOwnerContact.known(
            email: email,
            phone: phone,
            salonPhone: '0707070707',
          ),
        ),
        [(email, side), (phoneShown, side)],
      );
    });

    test('the mark’s style is the pill’s own', () {
      // `StatusChip` draws its label in bodySmall; a measure in another
      // size would be a measure of another pill.
      expect(AdminOwnerMark.labelStyle.fontSize, 12);
      expect(
        AdminOwnerContact.markPadding,
        2 * AppTheme.spacingSM,
        reason: 'StatusChip’s horizontal padding, both sides',
      );
    });

    testWidgets('a phone line is asked as ONE line: at the width the measure '
        'says, the cell draws it on one; a little under, on two', (t) async {
      final fit = await fitOf(t);
      const cell = AdminOwnerContact.known(
        email: email,
        phone: phone,
        salonPhone: salonPhone,
      );
      const line = 'Salon : $salonShown';
      final salon = cell.cellTexts.singleWhere((c) => c.text == line);
      final needed =
          fit.lineWidth(line, salon.style) + TextFit.slack + salon.fixedWidth!;

      bool holds(double width) => salon.holdsIn(fit, width - salon.fixedWidth!);

      expect(holds(needed + 0.01), isTrue);
      expect(holds(needed - 0.01), isFalse, reason: 'not as words: one line');

      await pumpCell(t, cell, width: needed + 0.01);
      expect(linesOf(t, find.text(line)), [line]);

      await pumpCell(t, cell, width: needed - 2);
      expect(linesOf(t, find.text(line)), hasLength(2));
    });

    testWidgets('an address is asked at its seams, in two lines: where the '
        'measure says it holds, the cell draws two lines; under it, three', (
      t,
    ) async {
      final fit = await fitOf(t);
      const cell = AdminOwnerContact.known(email: kLongAddress, phone: null);
      final address = cell.cellTexts.single;
      expect(address.maxLines, 2);

      bool holds(double width) =>
          address.holdsIn(fit, width - address.fixedWidth!);

      // Walk down from a width that holds to the first that does not.
      var width = 400.0;
      expect(holds(width), isTrue, reason: 'the fixture');
      while (holds(width - 1)) {
        width -= 1;
      }
      await pumpCell(t, cell, width: width);
      expect(
        linesOf(t, drawnEmail(kLongAddress)).length,
        lessThanOrEqualTo(2),
        reason: 'holds at $width',
      );
      expectEmailAddressOnItsOwnLine(t, kLongAddress, '$width dp');

      // The measure lays the address out `TextFit.slack` narrower than the
      // box, so it gives up up to half a dp before the engine does: one dp
      // under the edge may still draw two lines, two dp under cannot.
      expect(holds(width - 1), isFalse);
      await pumpCell(t, cell, width: width - 2);
      expect(
        linesOf(t, drawnEmail(kLongAddress)).length,
        greaterThan(2),
        reason: 'does not hold from ${width - 1} down',
      );
    });

    testWidgets('a mark is asked in what the button AND its pill leave', (
      t,
    ) async {
      final fit = await fitOf(t);
      const cell = AdminOwnerContact.known(
        email: null,
        phone: phone,
        reviewAccount: true,
      );
      final mark = cell.cellTexts.singleWhere(
        (c) => c.text == 'Compte de revue',
      );
      // « Compte » is its longest word.
      final needed =
          fit.lineWidth('Compte', mark.style) +
          TextFit.slack +
          mark.fixedWidth!;
      expect(mark.holdsIn(fit, needed + 0.01 - mark.fixedWidth!), isTrue);
      expect(mark.holdsIn(fit, needed - 0.01 - mark.fixedWidth!), isFalse);

      await pumpCell(t, cell, width: needed + 0.01);
      expect(t.takeException(), isNull);
      expectNoMidWordBreak(t, 'Compte de revue', 'the pill at its edge');
    });

    testWidgets('in an `AdminStackedTable`: a page whose owner strings hold '
        'is a table; one phone line too long makes it blocks', (t) async {
      const cell = AdminOwnerContact.known(
        email: email,
        phone: phone,
        salonPhone: salonPhone,
      );
      Widget table(double width) => host(
        width: width,
        AdminStackedTable(
          stackedLabel: 'Salon',
          emptyTitle: 'Aucun salon',
          columns: [
            const AdminStackedColumn('Salon'),
            AdminStackedColumn('Propriétaire', flex: 4, texts: cell.cellTexts),
          ],
          rows: [
            AdminStackedRow(
              cells: const [Text('Beauté Divine'), cell],
              block: [
                const Text('Beauté Divine'),
                const AdminStackedFact.below(
                  label: 'Propriétaire',
                  child: cell,
                ),
              ],
            ),
          ],
        ),
      );

      pinSurface(t, size: const Size(1000, 800));
      await t.pumpWidget(table(900));
      expect(find.text('Propriétaire'), findsOneWidget, reason: 'a header');
      expect(find.byType(AdminStackedFact), findsNothing);
      expect(linesOf(t, find.text('Salon : $salonShown')), hasLength(1));

      await t.pumpWidget(table(300));
      expect(find.byType(AdminStackedFact), findsOneWidget, reason: 'blocks');
      expect(t.takeException(), isNull);
      // In its block the line has the table's whole width.
      expect(linesOf(t, find.text('Salon : $salonShown')), hasLength(1));
    });
  });

  group('the salon page’s rows (§2.9)', () {
    testWidgets('« E-mail »: the address, drawn with its marks and copied '
        'without them', (t) async {
      final clipboard = mockClipboard(t);
      pinSurface(t, size: const Size(1000, 800));
      await t.pumpWidget(
        host(const AdminOwnerEmailRow(email: kLongAddress), width: 320),
      );
      final address = t.widget<Text>(drawnEmail(kLongAddress));
      expect(address.data, Formatters.breakableEmail(kLongAddress));
      expect(address.semanticsLabel, kLongAddress);

      await t.tap(find.byTooltip(kCopyEmail));
      await settleIn(t);
      expect(clipboard.writes, [kLongAddress]);
      expect(find.text('E-mail copié'), findsOneWidget);
    });

    testWidgets('« E-mail » with no address: « Pas d’e-mail », muted, and '
        'no button', (t) async {
      for (final none in [null, '', '  ']) {
        await t.pumpWidget(host(AdminOwnerEmailRow(email: none)));
        expect(find.text('Pas d’e-mail'), findsOneWidget, reason: '« $none »');
        expect(colorOf(t, 'Pas d’e-mail'), AppColors.textTertiary);
        expect(find.byType(IconButton), findsNothing);
      }
    });

    testWidgets('« Téléphone »: the number as the list writes it, copied as '
        'stored', (t) async {
      final clipboard = mockClipboard(t);
      await t.pumpWidget(host(const AdminOwnerPhoneRow(phone: phone)));
      expect(find.text(phoneShown), findsOneWidget);

      await t.tap(find.byTooltip('Copier le numéro'));
      await settleIn(t);
      expect(clipboard.writes, [phone]);
      expect(find.text('Numéro copié'), findsOneWidget);
    });

    test('the marks of an address and an account, for the card', () {
      expect(adminOwnerMarks(email: 'awa@example.com'), isEmpty);
      expect(adminOwnerMarks(email: kRelayAddress), ['Relais Apple']);
      expect(adminOwnerMarks(email: null, reviewAccount: true), [
        'Compte de revue',
      ]);
      expect(adminOwnerMarks(email: kRelayAddress, reviewAccount: true), [
        'Relais Apple',
        'Compte de revue',
      ]);
    });
  });
}
