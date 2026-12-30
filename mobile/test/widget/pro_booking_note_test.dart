import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/pro_team_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/journal/pro_journal_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:provider/provider.dart';

import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// The note on a booking, read by its salon
/// (docs/design/salon-sees-booking-note.md §3, §8).
///
/// The server always sent it, and MyWeli Pro drew it on none of its screens: an
/// allergy written by a client was read by nobody.
const _client = 'Note du client';
const _own = 'Note du salon';
const _allergy = 'Allergie à l’ammoniaque.\nCheveux fragiles, merci.';

/// As the long press previews it.
const _oneLine = 'Allergie à l’ammoniaque. Cheveux fragiles, merci.';

/// As the client app sends it: the field, as it was left.
const _typed = '  \n$_allergy\n ';

class _Salon extends MockProService {
  late Appointment booking;
  final accepted = <String>[];

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async =>
      ApiResponse.success(booking);

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async => ApiResponse.success(
    JournalDay(date: '2026-03-11', artists: const [], appointments: [booking]),
  );

  @override
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId) async {
    accepted.add(appointmentId);
    return ApiResponse.success(true);
  }
}

void main() {
  final salon = _Salon();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    serviceLocator.authService = MockAuthService();
    serviceLocator.proService = salon;
  });

  setUp(() {
    ProSalonScope.clear();
    salon.accepted.clear();
  });

  Appointment booking({
    String? notes,
    String userId = 'u1',
    String? name = 'Awa Koné',
    AppointmentStatus status = AppointmentStatus.pending,
    DateTime? at,
    DateTime? arrivedAt,
  }) => Appointment(
    id: 'b1',
    userId: userId,
    providerId: const SalonId('provider1'),
    serviceIds: const ['service1'],
    // « Sonia », the Collaborateur below: their day shows their own only.
    artistId: 'artist1',
    appointmentDate: at ?? DateTime.utc(2026, 3, 11, 14),
    status: status,
    arrivedAt: arrivedAt,
    totalPrice: 15000,
    clientDisplayName: name,
    notes: notes,
    createdAt: DateTime.utc(2026, 3),
  );

  /// « Ma journée », with the booking's page behind it.
  Future<void> open(
    WidgetTester tester,
    Appointment shown, {
    String at = '/pro/journal',
    Size size = const Size(400, 1400),
    double scale = 1,
    String email = 'jean@salon-excellence.test',
  }) async {
    salon.booking = shown;
    pinSurface(tester, size: size, scale: scale);
    freezeClock(DateTime.utc(2026, 3, 11, 10, 30));
    final auth = await signInPro(tester, email: email);
    final router = GoRouter(
      initialLocation: at,
      routes: [
        GoRoute(
          path: '/pro/journal',
          builder: (_, _) => const ProJournalScreen(),
        ),
        GoRoute(
          path: '/pro/appointment/:id',
          builder: (_, state) => ProAppointmentDetailScreen(
            appointmentId: state.pathParameters['id']!,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
          ChangeNotifierProvider.value(
            value: ProSalonScope.track(ProAppointmentProvider()),
          ),
          ChangeNotifierProvider.value(
            value: ProSalonScope.track(ProJournalProvider()),
          ),
          // A Collaborateur's day carries their invitations.
          ChangeNotifierProvider(create: (_) => ProTeamProvider()),
        ],
        routerConfig: router,
      ),
    );
    await settleMocks(tester, rounds: 3);
  }

  const page = '/pro/appointment/b1';
  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  group('« Détails »', () {
    testWidgets('the client’s note, whole, as it was written, before the '
        'number and above « Accepter »', (tester) async {
      await open(tester, booking(notes: _typed), at: page);
      expect(find.text(_client), findsOneWidget);
      expect(find.text(_allergy), findsOneWidget, reason: 'no blanks around');
      expect(find.text(_own), findsNothing);
      expect(top(tester, _client), greaterThan(top(tester, 'Date et heure')));
      expect(top(tester, _allergy), lessThan(top(tester, 'Statut')));
      expect(top(tester, _allergy), lessThan(top(tester, 'Accepter')));
    });

    testWidgets('on a booking the salon entered: its own words, named so', (
      tester,
    ) async {
      await open(
        tester,
        booking(notes: _typed, userId: 'manual'),
        at: page,
      );
      expect(find.text(_own), findsOneWidget);
      expect(find.text(_allergy), findsOneWidget);
      expect(find.text(_client), findsNothing);
    });

    for (final (name, notes) in [
      ('none', null),
      ('empty', ''),
      ('only blanks', ' \n  '),
    ]) {
      testWidgets('$name: no block', (tester) async {
        await open(tester, booking(notes: notes), at: page);
        expect(find.text('Date et heure'), findsOneWidget);
        expect(find.text(_client), findsNothing);
        expect(find.text(_own), findsNothing);
      });
    }

    testWidgets('it stays once the booking is accepted, arrived or over', (
      tester,
    ) async {
      for (final (status, arrivedAt) in [
        for (final s in AppointmentStatus.values) (s, null),
        (AppointmentStatus.confirmed, DateTime.utc(2026, 3, 11, 10)),
      ]) {
        await open(
          tester,
          booking(notes: _typed, status: status, arrivedAt: arrivedAt),
          at: page,
        );
        expect(
          find.text(_allergy),
          findsOneWidget,
          reason: '${status.name}, arrived: $arrivedAt',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    // The website stops a note at 500 characters; the client app and the
    // server have no limit (§10).
    for (final (name, note) in [
      ('500 characters, on ten lines', '${'Cheveux fragiles. ' * 3}\n' * 10),
      ('one word wider than the screen', 'É' * 120),
    ]) {
      testWidgets('$name, at 200 % on 360 dp: nothing is cut', (tester) async {
        await open(
          tester,
          booking(notes: note),
          at: page,
          size: kFloorPhone,
          scale: 2,
        );
        expect(tester.takeException(), isNull);
        final text = find.text(note.trim());
        final shown = tester.renderObject<RenderBox>(text);
        final drawn = tester.widget<Text>(text);
        expect(drawn.maxLines, isNull);
        expect(drawn.overflow, isNull);
        final painter = TextPainter(
          text: TextSpan(text: drawn.data, style: drawn.style),
          textDirection: TextDirection.ltr,
          textScaler: const TextScaler.linear(2),
        )..layout(maxWidth: shown.size.width);
        expect(shown.size.height, moreOrLessEquals(painter.height, epsilon: 2));
        painter.dispose();
        // And « Accepter » is reached by scrolling, under it.
        await tester.ensureVisible(find.text('Accepter'));
        await tester.pump();
        expect(find.text('Accepter').hitTestable(), findsOneWidget);
      });
    }

    // Their own bookings only reach them, and the server hides the client's
    // name on the other days, never the note (§4).
    testWidgets('a Collaborateur reads it too, on another day', (tester) async {
      await open(
        tester,
        booking(
          notes: _typed,
          status: AppointmentStatus.confirmed,
          at: DateTime.utc(2026, 3, 14, 9),
          name: null,
        ),
        at: page,
        email: 'sonia.staff@myweli.test',
      );
      final auth = tester
          .element(find.byType(ProAppointmentDetailScreen))
          .read<ProAuthProvider>();
      expect(auth.isStaff, isTrue, reason: 'or this is the owner again');
      expect(find.text(_allergy), findsOneWidget);
    });
  });

  group('« Ma journée »', () {
    testWidgets('the card says there is a note, and whose — never what it '
        'says', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, booking(notes: _typed));
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(find.byIcon(Icons.sticky_note_2_outlined), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(_client)), findsOneWidget);
      expect(find.textContaining('Allergie'), findsNothing);
      // Nor aloud, to the whole counter.
      expect(find.bySemanticsLabel(RegExp('Allergie')), findsNothing);
      handle.dispose();
    });

    testWidgets('« Votre planning », a Collaborateur’s own day: the mark and '
        'the long press, where the name is hidden', (tester) async {
      await open(
        tester,
        booking(notes: _typed, status: AppointmentStatus.confirmed, name: null),
        email: 'sonia.staff@myweli.test',
      );
      expect(find.textContaining('Votre planning'), findsOneWidget);
      final mark = find.byIcon(Icons.sticky_note_2_outlined);
      expect(mark, findsOneWidget);
      await tester.longPress(mark);
      await settleMocks(tester);
      expect(find.text(_client), findsOneWidget);
      expect(find.text(_oneLine), findsOneWidget);
    });

    testWidgets('the salon’s own: named so', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, booking(notes: _typed, userId: 'manual'));
      expect(find.bySemanticsLabel(RegExp(_own)), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(_client)), findsNothing);
      handle.dispose();
    });

    testWidgets('only blanks: no mark, and no line in the sheet', (
      tester,
    ) async {
      await open(tester, booking(notes: ' \n '));
      expect(find.byIcon(Icons.sticky_note_2_outlined), findsNothing);
      await tester.longPress(find.text('Awa Koné'));
      await settleMocks(tester);
      expect(find.text('Refuser'), findsOneWidget);
      expect(find.text(_client), findsNothing);
    });

    testWidgets('the long press shows it above « Accepter », and opens the '
        'booking, where it is whole', (tester) async {
      await open(tester, booking(notes: _typed));
      await tester.longPress(find.text('Awa Koné'));
      await settleMocks(tester);
      expect(find.text(_client), findsOneWidget);
      expect(top(tester, _oneLine), lessThan(top(tester, 'Refuser')));

      await tester.tap(find.text(_client));
      await settleMocks(tester, rounds: 3);
      expect(find.byType(ProAppointmentDetailScreen), findsOneWidget);
      expect(find.text('Refuser'), findsNothing, reason: 'the sheet is gone');
      expect(find.text(_allergy), findsOneWidget);
      expect(salon.accepted, isEmpty);
    });

    // Cut at a line break, a text gets no « … »: the last line would be
    // missing without a sign, above « Accepter ».
    testWidgets('the long press loses no line of a note on four short '
        'lines', (tester) async {
      await open(
        tester,
        booking(notes: 'Bonjour,\n\nPour ma fille.\nAllergie ammoniaque.'),
      );
      await tester.longPress(find.text('Awa Koné'));
      await settleMocks(tester);
      final shown = find.text('Bonjour, Pour ma fille. Allergie ammoniaque.');
      expect(shown, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(shown).didExceedMaxLines,
        isFalse,
      );
    });

    // The second is a phone held sideways: the sheet is taller than it.
    for (final (at, size, scale) in [
      ('360 × 640, 200 % text', const Size(360, 640), 2.0),
      ('640 × 360, 200 % text', const Size(640, 360), 2.0),
    ]) {
      testWidgets('a long one, at $at: every action of the sheet is still '
          'reached', (tester) async {
        await open(
          tester,
          booking(
            notes: 'Cheveux fragiles. ' * 28,
            status: AppointmentStatus.confirmed,
          ),
          size: size,
          scale: scale,
        );
        await tester.ensureVisible(find.text('Awa Koné'));
        await tester.pump();
        await tester.longPress(find.text('Awa Koné'));
        await settleMocks(tester);
        expect(tester.takeException(), isNull);
        for (final action in [
          'Client arrivé',
          'Non présenté',
          'Reprogrammer',
        ]) {
          final line = find.widgetWithText(ListTile, action);
          await tester.ensureVisible(line);
          await tester.pump();
          expect(line.hitTestable(), findsOneWidget, reason: '« $action »');
        }
      });
    }

    testWidgets('the mark does not stop the swipe', (tester) async {
      await open(tester, booking(notes: _typed));
      expect(find.byType(Slidable), findsOneWidget);
      await tester.drag(find.text('Awa Koné'), const Offset(300, 0));
      await settleMocks(tester);
      await tester.tap(find.text('Accepter'));
      await settleMocks(tester);
      expect(salon.accepted, ['b1']);
    });
  });
}
