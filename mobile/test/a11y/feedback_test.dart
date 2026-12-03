import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';

import '../support/pump_app.dart';
import '../support/surface.dart';

/// A6 — how feedback actually reaches a screen reader (SYSTEM.md §13.4).
///
/// **This file exists because the census got it backwards.** It reported that
/// ~107 of 117 snackbars were "silent to TalkBack/VoiceOver" because only the
/// 6 calls routed through `Helpers.showSnackBar` fired
/// `SemanticsService.sendAnnouncement`. The SDK says otherwise:
///
///   * `material/snack_bar.dart:831` wraps EVERY `SnackBar` in
///     `Semantics(container: true, liveRegion: true)`. A live region announces
///     itself on both platforms, with no help from the app.
///   * `ui/window.dart:986` — `AccessibilityFeatures.supportsAnnounce` is
///     **false on Android**, where the platform discourages direct
///     announcements; `announceForAccessibility` clears TalkBack's queue.
///
/// So the six announcing sites were the anomaly, not the 111 silent ones — on
/// iOS they double-spoke the live region's own text. A6 deleted them and gates
/// the real mechanism here instead.
void main() {
  final key = GlobalKey<ScaffoldMessengerState>();

  Future<void> settleIn(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a snackbar IS a live region — that is the announcement', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrapApp(scaffoldMessengerKey: key, home: const Scaffold()),
    );

    AppSnackBar.showOn(
      key.currentState!,
      'Rendez-vous accepté',
      kind: SnackKind.success,
    );
    await settleIn(tester);

    // The node that carries the flag is the one wrapping the CONTENT — the
    // `Semantics(container: true, liveRegion: true)` of snack_bar.dart:831
    // merges the message into itself.
    expect(
      tester.getSemantics(find.text('Rendez-vous accepté')),
      isSemantics(isLiveRegion: true, label: 'Rendez-vous accepté'),
      reason:
          'the live region is the mechanism TalkBack and VoiceOver both '
          'support — and the ONLY one on Android. If this goes red, the app '
          'stopped announcing feedback and no SemanticsService call will fix '
          'it (supportsAnnounce is false there).',
    );
    handle.dispose();
  });

  testWidgets('the action clears the 48px floor (§13.2)', (tester) async {
    await tester.pumpWidget(
      wrapApp(scaffoldMessengerKey: key, home: const Scaffold()),
    );
    AppSnackBar.showOn(
      key.currentState!,
      'Photo supprimée',
      kind: SnackKind.success,
      action: SnackAction(label: 'Annuler', onPressed: () {}),
    );
    await settleIn(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  group('a screen reader or a switch is on (§15)', () {
    // `accessibleNavigation` — read in the engine of Flutter 3.47.9. iOS:
    // VoiceOver or Switch Control. Android: whatever service reads the screen
    // (TalkBack, Switch Access, Voice Access). Set on the PLATFORM, not on a
    // `MediaQuery` of ours: what is tested is that the bar hears the phone.
    void assistiveTechnology(WidgetTester tester, {required bool on}) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(accessibleNavigation: on);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }

    Future<void> show(
      WidgetTester tester, {
      required SnackKind kind,
      SnackAction? action,
    }) async {
      await tester.pumpWidget(
        wrapApp(scaffoldMessengerKey: key, home: const Scaffold()),
      );
      AppSnackBar.showOn(
        key.currentState!,
        'Message',
        kind: kind,
        action: action,
      );
      await settleIn(tester);
    }

    for (final (kind, onlyWayBack) in [
      (SnackKind.success, false),
      (SnackKind.error, false),
      (SnackKind.success, true),
    ]) {
      testWidgets('a bar with an action waits for the person '
          '(${kind.name}, only way back: $onlyWayBack)', (tester) async {
        assistiveTechnology(tester, on: true);
        var done = false;
        await show(
          tester,
          kind: kind,
          action: SnackAction(
            label: 'Annuler',
            onPressed: () => done = true,
            isOnlyRouteBack: onlyWayBack,
          ),
        );

        await tester.pump(const Duration(minutes: 2));
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.text('Message'),
          findsOneWidget,
          reason:
              'reaching the action means swiping or scanning through the '
              'screen: 3 s or 10 s takes it away from the people who need '
              'the time',
        );

        await tester.tap(find.text('Annuler'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(done, isTrue);
        expect(find.text('Message'), findsNothing);
      });
    }

    testWidgets('and it can be sent away without its action', (tester) async {
      // It stays: so it needs a way out that is not « Annuler ». Flutter gives
      // the bar the `dismiss` semantics action, which the engine hands to
      // VoiceOver's escape gesture and to Android's ACTION_DISMISS.
      final handle = tester.ensureSemantics();
      assistiveTechnology(tester, on: true);
      await show(
        tester,
        kind: SnackKind.success,
        action: SnackAction(label: 'Annuler', onPressed: () {}),
      );

      tester.semantics.dismiss(find.semantics.byLabel('Message'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Message'), findsNothing);
      handle.dispose();
    });

    testWidgets('a bar with nothing to reach still goes by itself', (
      tester,
    ) async {
      assistiveTechnology(tester, on: true);
      await show(tester, kind: SnackKind.error);

      // Its 6 s exactly: `app_snack_bar_test.dart`.
      await tester.pump(const Duration(milliseconds: 6100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Message'), findsNothing);
    });

    testWidgets('off: the same bar keeps §15 and leaves', (tester) async {
      // The control: without it, a bar that always stayed would pass above.
      assistiveTechnology(tester, on: false);
      await show(
        tester,
        kind: SnackKind.success,
        action: SnackAction(label: 'Annuler', onPressed: () {}),
      );

      await tester.pump(const Duration(milliseconds: 10100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Message'), findsNothing);
    });
  });

  testWidgets(
    'a snackbar under an open sheet is PRUNED — feedback belongs inside the '
    'modal',
    (tester) async {
      // `ModalBarrier` renders `BlockSemantics(ExcludeSemantics(…))`, so a bar
      // raised while a sheet is open is invisible to a screen reader AND painted
      // under the scrim (§10). This is the mobile twin of the web's B5 finding
      // (`aria-modal` pruned the toast). A6 converted six such sites to inline
      // in-sheet errors; this gate keeps them converted.
      final handle = tester.ensureSemantics();
      pinSurface(tester, size: const Size(360, 1600));
      await tester.pumpWidget(
        wrapApp(
          scaffoldMessengerKey: key,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const SizedBox(height: 200),
                  ),
                  child: const Text('open sheet'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open sheet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      AppSnackBar.showOn(
        key.currentState!,
        'Impossible d’ouvrir Wave',
        kind: SnackKind.error,
      );
      await settleIn(tester);

      // It is on screen…
      expect(find.text('Impossible d’ouvrir Wave'), findsOneWidget);
      // …and unreachable by semantics — which is the whole point.
      expect(
        find.bySemanticsLabel('Impossible d’ouvrir Wave'),
        findsNothing,
        reason:
            'BlockSemantics prunes it — so this message must be raised '
            'INSIDE the sheet, not through the messenger',
      );
      handle.dispose();
    },
  );
}
