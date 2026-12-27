/// Pure helpers for the pro "Aujourd'hui" view. Unit-tested.

import { salonDayKey } from '../time';

export type ProAppointment = {
  id: string;
  /// The client's account, or `manual` for a booking the salon entered itself.
  userId?: string;
  status: string;
  appointmentDate: string;
  serviceIds?: string[];
  /// The name each service had when it was booked, kept with the booking. NULL
  /// on a booking made before 2026-11-26. Read it through `bookedServiceNames`.
  serviceLines?: { serviceId: string; name: string }[] | null;
  /// The name the SALON typed, on a manually-created booking. NULL for every
  /// app-originated booking.
  clientName?: string | null;
  /// PROVIDER VIEW (A13): who the booking is FOR, resolved from the salon's own
  /// client record. Prefer this over `clientName` when rendering — without it
  /// the web pro surface shows the literal « Client » for every booking made
  /// through the consumer app, which is the defect SYSTEM.md row 74 closes.
  /// Absent on off-day bookings for an own-scope Collaborateur (masked with
  /// `clientPhone`).
  clientDisplayName?: string | null;
  /// The number the SALON typed, on a booking it entered itself. Null for every
  /// booking made by a client; [clientContact] is theirs.
  clientPhone?: string | null;
  /// The number the client gave on their account, on the ONE booking a salon
  /// opens (`getProAppointment`): no list carries it. Absent when there is none
  /// to give (docs/design/client-phone-for-salon.md §3.2).
  clientContact?: { phone: string; verified: boolean };
  /// What the client wrote when booking, or the salon when it entered the
  /// booking itself. Read it through [bookingNote].
  notes?: string | null;
  totalPrice?: number;
  depositAmount?: number;
  /// The currency the booking was made in, stamped and stored by the server
  /// (NOT NULL since migration 0049 — docs/design/appointment-currency-stamp.md).
  /// Every amount of THIS booking is shown in it; the salon's currency is only
  /// the fallback, and totals over bookings stay in the salon's (decision 190).
  currency?: string | null;
  depositScreenshotUrl?: string | null;
  /// PROVIDER VIEW (module clients C1): links the booking to the client card.
  salonClientId?: string | null;
  /// PROVIDER VIEW: no-show count at this salon (badge: 1 neutral, ≥2 red).
  clientNoShowCount?: number | null;
  /// Journal grid (J1): assigned artist column, service duration, and the
  /// in-day « Client arrivé » stamp.
  artistId?: string | null;
  durationMinutes?: number;
  arrivedAt?: string | null;
};

/// The note on a booking and whose words it is, or `null` when there is nothing
/// to read (docs/design/salon-sees-booking-note.md §3.1). The app's twin:
/// `Appointment.writtenNote` and `BookingNote.labelOf`.
export function bookingNote(
  a: Pick<ProAppointment, 'notes' | 'userId'>,
): { label: string; text: string } | null {
  const text = a.notes?.trim();
  if (!text) return null;
  return { label: a.userId === 'manual' ? 'Note du salon' : 'Note du client', text };
}

export function todayKey(now: Date = new Date(), tz?: string): string {
  return salonDayKey(now, tz);
}

/// The SALON day an appointment falls on (multi-pays MP3: the instant's day
/// in the salon's zone — NOT the ISO string's UTC prefix, which is one day
/// off past midnight at UTC+1).
export function apptDayKey(a: ProAppointment, tz?: string): string {
  return salonDayKey(new Date(a.appointmentDate), tz);
}

/// Today's bookings (SALON day — lib/time.ts), sorted by time.
export function todaysAppointments(
  items: ProAppointment[],
  now: Date = new Date(),
  tz?: string,
): ProAppointment[] {
  const k = todayKey(now, tz);
  return items
    .filter((a) => apptDayKey(a, tz) === k)
    .sort((a, b) => a.appointmentDate.localeCompare(b.appointmentDate));
}

export function todayCounts(
  items: ProAppointment[],
  now: Date = new Date(),
  tz?: string,
): { total: number; pending: number; confirmed: number } {
  const t = todaysAppointments(items, now, tz);
  return {
    total: t.length,
    pending: t.filter((a) => a.status === 'pending').length,
    confirmed: t.filter((a) => a.status === 'confirmed').length,
  };
}
