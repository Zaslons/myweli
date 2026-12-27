import { countFr } from '../format';
import { DELETED_SERVICE_LABEL } from './revenue-wording';
import type { ProAppointment } from './today';

/// The salon's services as this page holds them, on sale or not; `undefined`
/// or `null` when it does not know them.
export type SalonServices = readonly { id: string; name: string }[] | null | undefined;

/// What a salon reads for each service of a booking, in the order they were
/// booked (docs/design/pro-booking-names-services.md §3.2): the name the
/// service has today; deleted since, the one kept with the booking; on a
/// booking that kept none, « Prestation supprimée ». Never a code, and never a
/// silent gap: a deleted service used to be left out, or shown as
/// « svc_17342_9 » in the journal's panel.
///
/// With [services] unknown, a service that kept no name is counted, because
/// nobody can say it was deleted.
///
/// The app's twin is `bookedServiceNames`
/// (`mobile/lib/core/utils/booked_service_names.dart`); both are held to
/// `docs/design/fixtures/booked-service-names.json`.
export function bookedServiceNames(
  a: Pick<ProAppointment, 'serviceIds' | 'serviceLines'>,
  services: SalonServices,
): string[] {
  const names: string[] = [];
  let unknown = 0;
  for (const id of a.serviceIds ?? []) {
    const name =
      services?.find((s) => s.id === id)?.name ??
      a.serviceLines?.find((l) => l.serviceId === id && l.name.trim())?.name;
    if (name) names.push(name);
    else if (services) names.push(DELETED_SERVICE_LABEL);
    else unknown += 1;
  }
  if (unknown > 0) names.push(countFr(unknown, 'prestation', 'prestations'));
  return names;
}
