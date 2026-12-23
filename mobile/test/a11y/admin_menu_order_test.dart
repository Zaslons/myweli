import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/router/admin_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/screens/admin/widgets/admin_scaffold.dart';

import '../support/admin_console.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// Tab on a page of the console goes through the whole menu, then
/// through the page, and never back and forth between the two (SYSTEM.md
/// §13.5; docs/design/admin-clients-page-erase.md §2.15 « Keyboard »).
/// `AdminScaffold` draws them side by side, and Tab follows the lines of the
/// screen when nothing tells it otherwise. KYC, « Avis » and « Versions
/// client » are not here: the harness has no store for them. Nor are a
/// dispute's page and « Journal », whose few controls cannot fall between two
/// lines of the menu. They are the same scaffold.
void main() {
  setUpAll(loadRealFonts);

  for (final page in [
    '/admin/dashboard',
    '/admin/salon-validations',
    '/admin/salon-validations/provider_9',
    '/admin/providers',
    '/admin/providers/provider_9',
    '/admin/users',
    '/admin/users/user_1',
    '/admin/disputes',
  ]) {
    testWidgets(page, (t) async {
      final p = ConsoleProviders(FakeAdminServer(), await signedInStore());
      await p.auth.restore();
      final router = createAdminRouter(p.auth);
      addTearDown(router.dispose);
      pinSurface(t, size: kConsoleWide);
      await t.pumpWidget(
        wrapApp(
          providers: p.list(),
          routerConfig: router,
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        ),
      );
      await t.pump();
      router.go(page);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(AdminScaffold), findsOneWidget);
      final edge = t.getTopLeft(find.byType(VerticalDivider).first).dx;

      Focus.of(t.element(find.text('Vue d’ensemble').first)).requestFocus();
      await t.pump();
      final first = FocusManager.instance.primaryFocus;
      // Where each stop is, once round.
      final places = <String>[];
      do {
        final at = FocusManager.instance.primaryFocus!.rect.center.dx;
        places.add(at < edge ? 'menu' : 'page');
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      } while (FocusManager.instance.primaryFocus != first &&
          places.length < 80);
      final menu = places.takeWhile((place) => place == 'menu').length;
      expect(menu, greaterThan(9), reason: 'the whole menu');
      expect(places.skip(menu), isNotEmpty);
      expect(places.skip(menu), everyElement('page'));
    });
  }
}
