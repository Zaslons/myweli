import Link from 'next/link';
import { StatusChip } from '../StatusChip';
import { statusLabelFr } from '../../lib/account/appointments';
import { formatFcfa } from '../../lib/format';
import { bookedServiceNames, type SalonServices } from '../../lib/pro/booked-services';
import type { ProAppointment } from '../../lib/pro/today';
import { salonFormatter } from '../../lib/time';

const slotTime = (iso: string, tz?: string) =>
  salonFormatter({ hour: '2-digit', minute: '2-digit' }, tz).format(
    new Date(iso),
  );

/// One booking row in the pro views (Aujourd'hui + Rendez-vous). It names every
/// service booked, one the salon deleted since included (`bookedServiceNames`,
/// docs/design/pro-booking-names-services.md §3.4). When `href` is set the
/// row links to the booking detail. The active salon's timezone/currency come
/// from the caller's provider payload (multi-pays MP3).
export function ProAppointmentRow({
  appt,
  services,
  href,
  tz,
  currency,
}: {
  appt: ProAppointment;
  /// The salon's own list: today's names.
  services: SalonServices;
  href?: string;
  tz?: string | null;
  currency?: string | null;
}) {
  const card = (
    <div className="flex items-center justify-between gap-m rounded-xl border border-border bg-secondary p-m hover:bg-surfaceVariant">
      <div className="min-w-0">
        <p className="font-medium text-textPrimary">
          {slotTime(appt.appointmentDate, tz ?? undefined)} ·{' '}
          {appt.clientDisplayName ?? appt.clientName ?? 'Client'}
        </p>
        <p className="break-words text-bodyMedium text-textTertiary">
          {bookedServiceNames(appt, services).join(', ')}
        </p>
      </div>
      <div className="text-right">
        <StatusChip status={appt.status} />
        {typeof appt.totalPrice === 'number' ? (
          <p className="mt-s text-bodyMedium text-textPrimary">
            {formatFcfa(appt.totalPrice, appt.currency ?? currency ?? undefined)}
          </p>
        ) : null}
      </div>
    </div>
  );

  return href ? (
    <Link href={href} className="block">
      {card}
    </Link>
  ) : (
    card
  );
}
