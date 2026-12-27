import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/models/service.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/pro_team_provider.dart';
import 'package:myweli/screens/provider/appointments/appointment_list_screen.dart';
import 'package:myweli/screens/provider/journal/pro_journal_screen.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/widgets/pro/pro_booking_card.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'tab_flows.dart';

/// The three screens of MyWeli Pro that draw a booking on a card, over the
/// same day (docs/design/pro-cards-name-services.md): their behaviour
/// (`pro_cards_name_services_test.dart`), their widths
/// (`pro_booking_cards_test.dart`) and their pictures
/// (`pro_cards_golden_test.dart`) all read these bookings.

/// 2026-03-11, before the first of them.
final DateTime kCardsNow = DateTime.utc(2026, 3, 11, 8, 30);

/// One service, two, a long name, a word wider than the column, and five.
///
/// The salon is the mock's « Salon Excellence »: `service1` is « Coupe Homme »
/// today, `service3` « Coupe + Rasage ». The others were deleted since, so
/// their names are the ones kept with the booking.
final List<Appointment> kBookedCards = [
  bookedCard(0, 'Awa Koné', ['service1']),
  bookedCard(1, 'Jean Kouassi', [
    'service3',
    'Coloration',
  ], status: AppointmentStatus.pending),
  bookedCard(
    2,
    'Mariam Traoré',
    ['Tresses africaines avec rajouts et perles', 'Manucure'],
    status: AppointmentStatus.pending,
    price: 45000,
    absences: 1,
  ),
  bookedCard(3, 'Aïcha Diabaté', [
    'Photorajeunissement du visage',
  ], price: 60000),
  bookedCard(
    4,
    'Fatou Bamba',
    ['Coupe', 'Coloration', 'Soin du visage', 'Manucure', 'Pose de vernis'],
    status: AppointmentStatus.pending,
    price: 180000,
  ),
];

/// What each of [kBookedCards] says it is for.
const List<String> kBookedCardServices = [
  'Coupe Homme',
  'Coupe + Rasage, Coloration',
  'Tresses africaines avec rajouts et perles, Manucure',
  'Photorajeunissement du visage',
  'Coupe, Coloration, Soin du visage, Manucure, Pose de vernis',
];

/// A booking [hour] hours after 10:00. A service named « service… » is the
/// salon's own; any other was deleted since, and its name is the one kept.
/// With [kept] false, the booking is from before the names were kept.
Appointment bookedCard(
  int hour,
  String client,
  List<String> services, {
  AppointmentStatus status = AppointmentStatus.confirmed,
  double price = 15000,
  int absences = 0,
  bool kept = true,
  SalonId salon = const SalonId('provider1'),
}) => Appointment(
  id: 'card$hour',
  userId: 'u$hour',
  providerId: salon,
  serviceIds: services,
  serviceLines: [
    if (kept)
      for (final s in services)
        BookedService(
          serviceId: s,
          name: s.startsWith('service') ? 'Le nom d’avant' : s,
        ),
  ],
  // The Collaborateur of the mock salon, so that their own day shows it.
  artistId: 'artist1',
  appointmentDate: DateTime.utc(2026, 3, 11, 10 + hour),
  durationMinutes: 60,
  status: status,
  totalPrice: price,
  clientDisplayName: client,
  clientNoShowCount: absences == 0 ? null : absences,
  createdAt: DateTime.utc(2026, 3),
);

/// The mock salon, with [cards] as its day and as its list.
class BookedCardsService extends MockProService {
  List<Appointment> cards = kBookedCards;

  /// How many times the catalogue's own read was asked for: a Collaborateur is
  /// refused it.
  int catalogueReads = 0;

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async => ApiResponse.success(
    JournalDay(date: '2026-03-11', artists: const [], appointments: cards),
  );

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async => ApiResponse.success(cards);

  @override
  Future<ApiResponse<List<Service>>> getProviderServices(SalonId providerId) {
    catalogueReads++;
    return super.getProviderServices(providerId);
  }
}

/// Where a booking is drawn on a card.
enum CardScreen {
  journal('« Ma journée »'),
  calendar('« Calendrier »'),
  list('« Liste »');

  const CardScreen(this.label);

  final String label;

  Widget get screen => this == journal
      ? const ProJournalScreen()
      : const AppointmentListScreen();

  /// The cards, in the order they are drawn.
  Finder get cards => find.byType(this == journal ? Slidable : ProBookingCard);

  /// Reaches the cards once [screen] is up: « Calendrier » opens on today,
  /// the list is a tab further.
  Future<void> reach(WidgetTester tester) async {
    if (this == list) await openProList(tester);
  }

  /// The words of the card of rank [i], in the order they are drawn.
  List<String> texts(WidgetTester tester, int i) => [
    for (final t in tester.widgetList<Text>(
      find.descendant(of: cards.at(i), matching: find.byType(Text)),
    ))
      t.data!,
  ];
}

/// What the three screens need above them, with [auth] signed in.
List<SingleChildWidget> bookedCardsProviders(ProAuthProvider auth) => [
  ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
  ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
  ChangeNotifierProvider(create: (_) => ProJournalProvider()),
  ChangeNotifierProvider(create: (_) => ProTeamProvider()),
];
