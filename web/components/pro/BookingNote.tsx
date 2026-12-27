import { bookingNote } from '../../lib/pro/today';
import type { ProAppointment } from '../../lib/pro/today';

/// What was written on a booking, whole: a row of a `<dl>`, on the booking's
/// page and in the journal's panel (docs/design/salon-sees-booking-note.md
/// §3.2). The app's twin is `BookingNote` (`lib/widgets/pro/booking_note.dart`).
///
/// The label stands ABOVE the text: a long note does not fit the right-hand
/// column the other rows use. Never cut — it keeps its line breaks, and a word
/// wider than the card breaks inside it. No note, no row.
export function BookingNote({ appt }: { appt: ProAppointment }) {
  const note = bookingNote(appt);
  if (!note) return null;
  return (
    <div className="py-xs">
      <dt className="text-textTertiary">{note.label}</dt>
      <dd className="mt-xs whitespace-pre-line break-words text-textPrimary">{note.text}</dd>
    </div>
  );
}
