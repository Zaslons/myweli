import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';

import '../support/pump_app.dart';

/// A6 — the single feedback entry point (SYSTEM.md §15, §21 row 17).
///
/// Before A6 there were 117 hand-built snackbar calls: 2s ×15, 1s ×4 and
/// Material's 4s default ×99 — §15's 3/6/10s appeared NOWHERE — and the tone
/// was picked per call site, which is how 30 of 61 errors ended up not red.
void main() {
  final key = GlobalKey<ScaffoldMessengerState>();

  Future<void> pumpHost(WidgetTester tester) => tester.pumpWidget(
    wrapApp(scaffoldMessengerKey: key, home: const Scaffold()),
  );

  /// Mount the bar and let its 250ms entrance finish, without `pumpAndSettle`
  /// (an infinite Lottie elsewhere in the app makes that unusable — the house
  /// rule).
  Future<void> settleIn(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Time as the person lives it, frame after frame. One long `pump` jumps over
  /// the timer and draws a single frame, the FIRST of the exit: a bar that left
  /// at 3 s is then still « up » at 9,9 s.
  Future<void> live(WidgetTester tester, Duration time) async {
    const frame = Duration(milliseconds: 50);
    for (var t = Duration.zero; t < time; t += frame) {
      await tester.pump(frame);
    }
  }

  group('the kind is the API (§15)', () {
    for (final (kind, color, icon, seconds)
        in <(SnackKind, Color, IconData, int)>[
          (SnackKind.success, AppColors.success, Icons.check_circle_outline, 3),
          (SnackKind.info, AppColors.textPrimary, Icons.info_outline, 3),
          (SnackKind.error, AppColors.error, Icons.error_outline, 6),
        ]) {
      testWidgets('${kind.name}: colour, ${seconds}s, and the glyph', (
        tester,
      ) async {
        await pumpHost(tester);
        AppSnackBar.showOn(key.currentState!, 'Message', kind: kind);
        await settleIn(tester);

        final bar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(bar.backgroundColor, color);
        expect(bar.duration, Duration(seconds: seconds));
        // §13.6: success (#2D5016) and error (#8B0000) are the same shade in
        // greyscale — the glyph is the second cue, not decoration.
        expect(find.byIcon(icon), findsOneWidget);
      });
    }
  });

  group('how long the bar is really on the screen (§15)', () {
    // The `duration` field is what we ASK for; this is what the person sees.
    // They are not the same claim: since Flutter 3.38 a bar with an action
    // stays until it is touched (`SnackBar.persist` defaults to
    // `action != null`), and every assertion on the field stayed green.
    SnackAction undo({required bool onlyWayBack}) => SnackAction(
      label: 'Annuler',
      onPressed: () {},
      isOnlyRouteBack: onlyWayBack,
    );

    for (final (name, kind, action, seconds)
        in <(String, SnackKind, SnackAction?, int)>[
          ('success', SnackKind.success, null, 3),
          ('info', SnackKind.info, null, 3),
          ('error', SnackKind.error, null, 6),
          (
            'success with an action (a heart)',
            SnackKind.success,
            undo(onlyWayBack: false),
            3,
          ),
          ('info with an action', SnackKind.info, undo(onlyWayBack: false), 3),
          (
            'info, its 10s asked for (« Votre session a expiré »)',
            SnackKind.info,
            undo(onlyWayBack: true),
            10,
          ),
          (
            'error with an action (a refused booking, signed out)',
            SnackKind.error,
            undo(onlyWayBack: false),
            6,
          ),
          (
            'success, the action the only way back (a deleted photo)',
            SnackKind.success,
            undo(onlyWayBack: true),
            10,
          ),
          (
            'error, the action the only way out (« Ouvrir les réglages »)',
            SnackKind.error,
            undo(onlyWayBack: true),
            10,
          ),
        ]) {
      testWidgets('$name: ${seconds}s, then it goes by itself', (tester) async {
        await pumpHost(tester);
        SnackBarClosedReason? closed;
        final bar = AppSnackBar.showOn(
          key.currentState!,
          'Message',
          kind: kind,
          action: action,
        );
        unawaited(bar.closed.then((reason) => closed = reason));
        // The clock starts when the entrance is over.
        await settleIn(tester);

        await live(tester, Duration(seconds: seconds, milliseconds: -100));
        expect(
          find.text('Message'),
          findsOneWidget,
          reason: 'still up just before ${seconds}s',
        );

        // Past it, the 250ms exit included.
        await live(tester, const Duration(milliseconds: 500));
        expect(
          find.text('Message'),
          findsNothing,
          reason: 'gone just after ${seconds}s',
        );
        expect(closed, SnackBarClosedReason.timeout);
      });
    }
  });

  group('the action (§15, as amended by A6)', () {
    testWidgets('the only route back → 10s, and tapping it fires + closes', (
      tester,
    ) async {
      var undone = false;
      await pumpHost(tester);
      AppSnackBar.showOn(
        key.currentState!,
        'Photo supprimée',
        kind: SnackKind.success,
        action: SnackAction(label: 'Annuler', onPressed: () => undone = true),
      );
      await settleIn(tester);

      // The action wins over the kind's own 3s: the user needs time to reach it.
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).duration,
        kSnackActionDuration,
      );

      await tester.tap(find.text('Annuler'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(undone, isTrue);
      expect(find.text('Photo supprimée'), findsNothing);
    });

    testWidgets(
      'when the SCREEN is the undo (a heart), the kind keeps its duration',
      (tester) async {
        // A6's §15 amendment: 10s of occlusion on a routine heart tap is a cost
        // with no benefit — the filled/outlined heart is already a one-tap undo.
        await pumpHost(tester);
        AppSnackBar.showOn(
          key.currentState!,
          'Ajouté aux favoris',
          kind: SnackKind.success,
          action: SnackAction(
            label: 'Annuler',
            onPressed: () {},
            isOnlyRouteBack: false,
          ),
        );
        await settleIn(tester);

        expect(
          tester.widget<SnackBar>(find.byType(SnackBar)).duration,
          const Duration(seconds: 3),
        );
      },
    );
  });

  testWidgets('outcome() picks the tone so a call site cannot get it wrong', (
    tester,
  ) async {
    await pumpHost(tester);
    AppSnackBar.outcomeOn(
      key.currentState!,
      ok: false,
      success: 'Enregistré',
      error: 'Échec de l’enregistrement',
    );
    await settleIn(tester);

    expect(find.text('Échec de l’enregistrement'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
      AppColors.error,
    );
  });

  testWidgets('the newest message REPLACES the old one — it never queues', (
    tester,
  ) async {
    // Mirrors the web's useToast: a re-show resets the timer. Queueing behind a
    // 6s error would show stale feedback after the user has moved on.
    await pumpHost(tester);
    AppSnackBar.showOn(key.currentState!, 'Premier', kind: SnackKind.error);
    await tester.pump();
    AppSnackBar.showOn(key.currentState!, 'Second', kind: SnackKind.success);
    await settleIn(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Premier'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
  });
}
