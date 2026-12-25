import 'package:myweli/models/appointment.dart';

/// What the server answers a client's WRITE on a booking — a move, a
/// cancellation, a deposit proof: the stored row, and nothing of the salon
/// (docs/design/booking-write-answers.md §2.1).
///
/// The salon's facts are added by the two READ routes only
/// (`withProviderFacts`, `backend/lib/src/appointments/appointment_enrichment
/// .dart`). The doubles used to answer a move with the whole booking, which is
/// why no test saw a page that lost its salon (BACKLOG B12.17).
///
/// **Kept in step with the server through one shared file**,
/// `docs/design/fixtures/appointment-read-facts.json`. The server's test
/// (`backend/test/appointments/write_answers_test.dart`) holds that file to
/// what its routes answer and to the keys its enrichment writes; the app's
/// (`test/unit/reschedule_answer_test.dart`, « the double answers as the
/// server does ») holds this set to the file. What the server's test does
/// not see is written at its head.
const Set<String> kFactsAReadAdds = {
  'providerName',
  'providerSlug',
  'providerStatus',
  'providerPhone',
  'providerWhatsapp',
  'providerAddress',
  'providerLatitude',
  'providerLongitude',
  'providerCommune',
  'providerCity',
  'providerPhotoUrl',
  'providerCountryCode',
  'providerTimezone',
  'providerCurrency',
  'depositMobileMoneyOperator',
  'depositMobileMoneyNumber',
  'artistName',
  'serviceNames',
  'providerBookingHorizonDays',
  'providerMinimumNoticeMinutes',
};

/// The one key the enrichment writes that the stored row holds too: a read
/// fills `durationMinutes` in only where the row has none. A booking made by
/// a client stores its own (`booking_service.dart`), so a write answers it.
const String kStoredAndBackfilled = 'durationMinutes';

/// A booking's JSON as a write answers it: without the facts a read adds.
/// For a double that holds the booking as the server does, as JSON, with
/// what the stored row carries and the app's model may not read.
Map<String, dynamic> rowAsAWriteAnswers(Map<String, dynamic> whole) =>
    Map.of(whole)..removeWhere((key, _) => kFactsAReadAdds.contains(key));

/// [held] as a write answers it: the same booking through the same JSON the
/// app reads, without the facts a read adds. [appointmentDate] is the new
/// time of a move.
Appointment asAWriteAnswers(Appointment held, {DateTime? appointmentDate}) {
  final row = rowAsAWriteAnswers(held.toJson());
  if (appointmentDate != null) {
    row['appointmentDate'] = appointmentDate.toUtc().toIso8601String();
  }
  return Appointment.fromJson(row);
}

/// The facts of [whole] that [now] no longer carries, by their JSON names —
/// what a page built on [now] lost.
List<String> factsLost(Appointment whole, Appointment now) {
  final before = whole.toJson();
  final after = now.toJson();
  return [
    for (final key in kFactsAReadAdds)
      if (before.containsKey(key) && '${after[key]}' != '${before[key]}') key,
  ]..sort();
}
