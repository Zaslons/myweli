import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/screens/admin/widgets/admin_scaffold.dart';

import '../support/admin_console.dart';
import '../support/fonts.dart';

/// « Clients » — its search field (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.6, §8 « Console » item 6).
///
/// The console's shared search field changed for the Salons list, and
/// « Clients » gains its first three fixes: it shows the search the list
/// applies, it has a clear button that reloads at once, and the focus goes to
/// the field after the clear. **Not the « @ » rule**: that one is Salons'
/// only — this search has no other place to look an address up.
void main() {
  setUpAll(loadRealFonts);

  const path = '/admin/users';

  TextField field(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField));
  String typed(WidgetTester t) => field(t).controller!.text;

  /// The `?q=` of the last read of the list; null when it sent none.
  String? lastSearch(FakeAdminServer server) =>
      server.to(path).last.url.queryParameters['q'];

  Future<void> submit(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  Future<void> go(WidgetTester t, String location) async {
    GoRouter.of(t.element(find.byType(AdminScaffold))).go(location);
    await t.pumpAndSettle();
  }

  testWidgets('the hint is unchanged, and Enter applies', (t) async {
    final server = FakeAdminServer();
    await pumpConsole(t, server, location: path);
    expect(field(t).decoration!.hintText, 'Nom ou téléphone…');
    expect(typed(t), '');
    expect(find.byTooltip('Effacer la recherche'), findsNothing);

    await submit(t, ' mariam ');
    expect(lastSearch(server), 'mariam');
    expect(typed(t), 'mariam');
  });

  testWidgets('« Rechercher un client » to a screen reader, kept when the '
      'field holds a search — and the search with spaces around it shows '
      'the search again', (t) async {
    final handle = t.ensureSemantics();
    final server = FakeAdminServer();
    await pumpConsole(t, server, location: path);
    final empty = t.getSemantics(find.byType(TextField));
    expect(empty.label, startsWith('Rechercher un client'));
    expect(empty.label, contains('Nom ou téléphone…'));

    await submit(t, 'mariam');
    final filled = t.getSemantics(find.byType(TextField));
    expect(filled.label, 'Rechercher un client');
    expect(filled.value, 'mariam');
    expect(filled.getSemanticsData().flagsCollection.isTextField, isTrue);

    await submit(t, ' mariam  ');
    expect(typed(t), 'mariam');
    handle.dispose();
  });

  testWidgets('it shows its query after leaving the page and coming back', (
    t,
  ) async {
    final server = FakeAdminServer();
    await pumpConsole(t, server, location: path);
    await submit(t, 'mariam');

    await go(t, '/admin/audit');
    expect(find.byType(TextField), findsNothing);
    await go(t, path);
    expect(lastSearch(server), 'mariam', reason: 'the list is still filtered');
    expect(typed(t), 'mariam', reason: 'and the box says so');
  });

  testWidgets('its clear button — 48 dp — empties it, reloads at once with '
      'no search, and the focus is in the field', (t) async {
    final server = FakeAdminServer();
    await pumpConsole(t, server, location: path);
    await submit(t, 'mariam');
    expect(field(t).focusNode!.hasPrimaryFocus, isFalse);
    final before = server.to(path).length;

    final clear = find.byTooltip('Effacer la recherche');
    expect(clear, findsOneWidget);
    expect(t.getSize(clear).width, greaterThanOrEqualTo(48));
    expect(t.getSize(clear).height, greaterThanOrEqualTo(48));
    await t.tap(clear);
    await t.pumpAndSettle();

    expect(typed(t), '');
    expect(server.to(path), hasLength(before + 1));
    expect(lastSearch(server), isNull);
    expect(field(t).focusNode!.hasPrimaryFocus, isTrue);
    expect(find.byTooltip('Effacer la recherche'), findsNothing);
  });

  testWidgets('an « @ » is searched here as any text: the rule is the '
      'Salons list’s only', (t) async {
    final server = FakeAdminServer();
    await pumpConsole(t, server, location: path);
    final before = server.to(path).length;
    await submit(t, 'mariam@example.com');
    expect(server.to(path), hasLength(before + 1));
    expect(lastSearch(server), 'mariam@example.com');
    expect(find.textContaining('Trouver par e-mail'), findsNothing);
  });

  testWidgets('whole at 840 dp × 2×, the field holding a search', (t) async {
    await pumpConsole(
      t,
      FakeAdminServer(),
      location: path,
      size: kConsoleNarrow,
      scale: 2,
    );
    await submit(t, 'mariam');
    expect(t.takeException(), isNull);
    expect(find.byTooltip('Effacer la recherche'), findsOneWidget);
  });
}
