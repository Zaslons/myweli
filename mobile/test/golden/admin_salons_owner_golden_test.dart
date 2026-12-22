import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/screens/admin/widgets/account_lookup_dialog.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/golden.dart';

/// The Salons list with each salon's owner, and « Trouver par e-mail » with a
/// result, as the admin sees them (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.2, §2.3, §2.8, §8 « Console »
/// item 12): on a desktop window, in the console's frame.
///
/// **The baselines are authored on Linux** (`goldens.yml`, never on a Mac —
/// see test/support/golden.dart). Until they are committed, CI's ubuntu run
/// fails these two with « Could not be compared against non-existent file »:
/// `test/golden/goldens/admin_salons_list.png` and
/// `admin_account_lookup.png`.
///
/// **Nothing here reads a clock.** The list draws no date; the dialog's
/// « Compte créé le 12 nov. 2026 » is the fixture's instant in the salon's
/// time, never the machine's zone.
///
/// **No real person's address or number**: `.test`, Apple's relay domain
/// under a made-up name, and made-up numbers (§6).
void main() {
  group('goldens', () {
    setUpAll(loadRealFonts);

    const window = Size(1440, 960);

    /// The list's first page of three, a row per case of §2.3
    /// ([ownerCaseRows]).
    FakeAdminServer server() => FakeAdminServer()
      ..providers = jsonResponse(
        providersPage(items: ownerCaseRows(), total: 120),
      )
      ..lookup = jsonResponse(lookupCasesJson());

    testWidgets('the Salons list — six columns, each owner’s contact, the '
        'count and the page', (t) async {
      await pumpConsole(
        t,
        server(),
        location: '/admin/providers',
        size: window,
      );
      // The picture is the TABLE: were the page's strings ever to stop
      // holding in six columns at this size, the golden would become the
      // blocks without saying so.
      expect(find.text('Action'), findsOneWidget);
      expect(find.text('Propriétaire'), findsOneWidget);
      await expectGolden(t, 'admin_salons_list');
    });

    testWidgets('« Trouver par e-mail » — an account found: its salons, a '
        'salon that is gone, another access', (t) async {
      await pumpConsole(
        t,
        server(),
        location: '/admin/providers',
        size: window,
      );
      await t.tap(find.text(kFindByEmail));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byType(FormDialog),
          matching: find.byType(TextField),
        ),
        kLongAddress,
      );
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      // The result took the focus from the field: no caret in the picture,
      // whose blink a golden could not pin.
      expect(find.text(kLookupOtherAccesses), findsOneWidget);
      expect(
        t
            .widget<TextField>(
              find.descendant(
                of: find.byType(FormDialog),
                matching: find.byType(TextField),
              ),
            )
            .focusNode!
            .hasFocus,
        isFalse,
      );
      await expectGolden(t, 'admin_account_lookup');
    });
  }, skip: kGoldensSkip);
}
