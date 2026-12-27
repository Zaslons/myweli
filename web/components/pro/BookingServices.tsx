import { bookedServiceNames, type SalonServices } from '../../lib/pro/booked-services';
import type { ProAppointment } from '../../lib/pro/today';

/// « Prestations »: a row of a `<dl>`, on the booking's page and in the
/// journal's panel (docs/design/pro-booking-names-services.md §3.4). The app's
/// twin is `BookingServices` (`lib/widgets/pro/booking_services.dart`).
///
/// The names read against the right edge, as the other rows' values. When the
/// line cannot hold them beside the label they drop under it, as « Téléphone »
/// does, so that a long word is broken only when the card itself is too narrow
/// for it (SYSTEM.md §13.3).
export function BookingServices({
  appt,
  services,
}: {
  appt: ProAppointment;
  services: SalonServices;
}) {
  return (
    <div className="flex flex-wrap items-baseline justify-between gap-x-m gap-y-xs">
      <dt className="text-textTertiary">Prestations</dt>
      <dd className="ml-auto min-w-0 break-words text-right text-textPrimary">
        {bookedServiceNames(appt, services).join(', ') || '—'}
      </dd>
    </div>
  );
}
