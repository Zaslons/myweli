import '../../models/appointment.dart';
import '../../models/service.dart';
import 'formatters.dart';
import 'revenue_wording.dart';

/// What a salon reads for each service of [booking], in the order they were
/// booked (docs/design/pro-booking-names-services.md §3.2): the name the
/// service has today; deleted since, the one kept with the booking; on a
/// booking that kept none, « Prestation supprimée ». Never a code, and never a
/// silent gap.
///
/// [salonServices] are the services of the booking's OWN salon, on sale or
/// not. Null when the app does not know them: a service that kept no name is
/// then counted, because nobody can say it was deleted.
///
/// The website's twin is `bookedServiceNames` (`web/lib/pro/booked-services.ts`);
/// both are held to `docs/design/fixtures/booked-service-names.json`.
List<String> bookedServiceNames(
  Appointment booking, {
  required List<Service>? salonServices,
}) {
  final names = <String>[];
  var unknown = 0;
  for (final id in booking.serviceIds) {
    final name =
        salonServices?.where((s) => s.id == id).firstOrNull?.name ??
        booking.serviceLines.where((l) => l.serviceId == id).firstOrNull?.name;
    if (name != null) {
      names.add(name);
    } else if (salonServices != null) {
      names.add(kDeletedServiceLabel);
    } else {
      unknown++;
    }
  }
  if (unknown > 0) {
    names.add(Formatters.count(unknown, 'prestation', 'prestations'));
  }
  return names;
}
