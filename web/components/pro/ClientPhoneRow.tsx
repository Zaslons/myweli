import { formatPhoneNumber } from '../../lib/format';
import { telHref, waHref } from '../../lib/pro/clients';

/// A client's number with « Appeler » and « WhatsApp »: the client card's row,
/// and a booking's (docs/design/client-phone-for-salon.md §3.5).
///
/// The number is READ grouped (« +225 07 00 00 01 01 », the app's rule —
/// `formatPhoneNumber`) and DIALLED as stored: both links take [phone], never
/// the grouped text.
///
/// Grouped, it has five places a line could break, and a phone number stays on
/// one line while the screen can give it one (SYSTEM.md §13.3). So the ROW
/// wraps (WEB-SYSTEM §9 rule 1): on a narrow card the two actions drop below
/// the number — together, which is why they share a wrapper; as three loose
/// items « WhatsApp » dropped alone at 375px. `gap-y-sm` is the 12px each 48px
/// link reaches above its own line (`-my-sm`), so a dropped action starts where
/// the number's line ends instead of lying over it.
///
/// **No `whitespace-nowrap`, and the number is on one line all the same.** A
/// wrapping flex row sizes each item unbroken before it places it, so the
/// number breaks only when it is alone on its line and the line is still too
/// short: doubled text on a 320 phone (261px in 238), between two pairs. With
/// `nowrap` it ran out of its card there. The two actions do the same for the same reason (243px there), one
/// under the other: `gap-y-xl` less the 24px their boxes reach into it leaves
/// the 8px two targets need. `type-overflow.spec.ts` measures all of it.
export function ClientPhoneRow({
  phone,
  end = false,
  className = '',
}: {
  phone: string;
  /// Against the right edge, where a booking's values are read.
  end?: boolean;
  className?: string;
}) {
  const side = end ? 'justify-end' : '';
  return (
    <p
      className={`flex flex-wrap items-center gap-x-s gap-y-sm text-bodyMedium ${side} ${className}`}
    >
      <span>{formatPhoneNumber(phone)}</span>
      <span className={`flex flex-wrap gap-x-s gap-y-xl ${side}`}>
        <a
          href={telHref(phone)}
          className="-my-sm inline-flex min-h-12 items-center underline"
          aria-label="Appeler"
        >
          Appeler
        </a>
        <a
          href={waHref(phone)}
          target="_blank"
          rel="noreferrer"
          className="-my-sm inline-flex min-h-12 items-center underline"
          aria-label="WhatsApp"
        >
          WhatsApp
        </a>
      </span>
    </p>
  );
}
