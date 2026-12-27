import { cleanup, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

// Stable object: the page's load callback depends on [router].
const routerMock = { replace: vi.fn(), push: vi.fn() };
vi.mock('next/navigation', () => ({ useRouter: () => routerMock }));

import { JournalGrid } from '../components/pro/JournalGrid';
import { JournalPanel } from '../components/pro/JournalPanel';
import { ProAppointmentDetailClient } from '../components/pro/ProAppointmentDetailClient';
import type { ProProfile } from '../lib/api/pro';
import type { JournalDay } from '../lib/pro/journal';
import { bookingNote, type ProAppointment } from '../lib/pro/today';

/// The note on a booking, read by its salon
/// (docs/design/salon-sees-booking-note.md §3, §8).
///
/// The server always sent it, and the espace pro drew it nowhere: its type had
/// no `notes`. The website's own field asks for « allergies » by name.

const CLIENT = 'Note du client';
const OWN = 'Note du salon';
const NOTE = 'Allergie à l’ammoniaque.\nCheveux fragiles, merci.';

const BOOKING: ProAppointment = {
  id: 'a1',
  userId: 'u1',
  status: 'pending',
  appointmentDate: '2026-11-24T10:00:00.000Z',
  clientDisplayName: 'Aminata',
  serviceIds: ['s1'],
  totalPrice: 15000,
  durationMinutes: 60,
  artistId: 'artist-a',
  notes: `  \n${NOTE}\n `,
};
const ME = {
  account: { id: 'acc-1', businessName: 'Beauté Divine', phoneNumber: '+2250700000000' },
  provider: {
    id: 'p1',
    name: 'Beauté Divine',
    status: 'active',
    countryCode: 'CI',
    timezone: 'Africa/Abidjan',
    currency: 'XOF',
    services: [{ id: 's1', name: 'Tresses' }],
    artists: [{ id: 'artist-a', name: 'Awa' }],
  },
};

function answer(appt: ProAppointment) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const u = String(url);
      if (u === '/api/pro/me') return new Response(JSON.stringify(ME), { status: 200 });
      if (u === '/api/pro/appointments/a1') {
        return new Response(JSON.stringify({ ...appt, providerId: 'p1' }), { status: 200 });
      }
      return new Response('{}', { status: 404 });
    }),
  );
}

async function openPage(appt: ProAppointment) {
  answer(appt);
  render(<ProAppointmentDetailClient id="a1" />);
  // The loaded page only: no other state says « Prestations ».
  await screen.findByText('Prestations');
  return document.body;
}

function openPanel(appt: ProAppointment) {
  answer(appt);
  render(
    <JournalPanel
      providerId="p1"
      appt={appt}
      membership={null}
      services={[{ id: 's1', name: 'Tresses' }]}
      onClose={() => {}}
      onChanged={() => {}}
      onToast={() => {}}
      tz="Africa/Abidjan"
      currency="XOF"
    />,
  );
  return screen.getByRole('dialog', { name: 'Détails du rendez-vous' });
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

const before = (a: Element, b: Element) =>
  !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);

describe('bookingNote', () => {
  it('the text without the blanks around it, and whose words it is', () => {
    expect(bookingNote(BOOKING)).toEqual({ label: CLIENT, text: NOTE });
    expect(bookingNote({ ...BOOKING, userId: 'manual' })).toEqual({ label: OWN, text: NOTE });
  });

  it.each([undefined, null, '', ' \n '])('%j: nothing to read', (notes) => {
    expect(bookingNote({ ...BOOKING, notes })).toBeNull();
  });
});

describe.each([
  ['the booking’s page', openPage],
  ['the journal’s panel', async (a: ProAppointment) => openPanel(a)],
])('%s', (_, open) => {
  it('the client’s note, whole and as text, above « Accepter »', async () => {
    // As text: what a client types is never a tag on the salon's screen.
    const notes = `${NOTE} <img src=x onerror=alert(1)>`;
    const place = within(await open({ ...BOOKING, notes }));
    const label = place.getByText(CLIENT);
    expect(label.tagName).toBe('DT');
    const text = label.nextElementSibling as HTMLElement;
    expect(text.tagName).toBe('DD');
    expect(text.textContent).toBe(notes);
    expect(text.children).toHaveLength(0);
    // Its line breaks are drawn, a long word breaks, and nothing cuts it.
    expect(text).toHaveClass('whitespace-pre-line', 'break-words');
    expect(text.className).not.toMatch(/truncate|line-clamp|overflow-hidden/);
    expect(before(text, place.getByRole('button', { name: 'Accepter' }))).toBe(true);
  });

  it('on a booking the salon entered: its own words, named so', async () => {
    const place = within(await open({ ...BOOKING, userId: 'manual' }));
    expect(place.getByText(OWN).nextElementSibling?.textContent).toBe(NOTE);
    expect(place.queryByText(CLIENT)).toBeNull();
  });

  it.each([
    ['confirmed', undefined],
    ['confirmed', '2026-11-24T09:55:00.000Z'],
    ['completed', undefined],
    ['noShow', undefined],
    ['cancelled', undefined],
  ])(
    'it stays once the booking is %s (arrived: %s)',
    async (status, arrivedAt) => {
      const place = within(await open({ ...BOOKING, status, arrivedAt }));
      expect(place.getByText(CLIENT).nextElementSibling?.textContent).toBe(NOTE);
    },
  );

  it('only blanks: no row', async () => {
    const place = within(await open({ ...BOOKING, notes: ' \n ' }));
    expect(place.getByText('Date')).toBeInTheDocument();
    expect(place.queryByText(CLIENT)).toBeNull();
    expect(place.queryByText(OWN)).toBeNull();
  });
});

describe('the « Journée » grid', () => {
  function openDay(appt: ProAppointment) {
    const day: JournalDay = {
      date: '2026-11-24',
      hours: { open: '08:00', close: '20:00', breaks: [] },
      artists: [{ id: 'artist-a', name: 'Awa' }],
      appointments: [appt],
    };
    render(
      <JournalGrid
        providerId="p1"
        day={day}
        profile={ME as unknown as ProProfile}
        onChanged={() => {}}
        onToast={() => {}}
      />,
    );
    return screen.getByRole('button', { name: /^Aminata, / });
  }

  it('the block says there is a note, and whose — never what it says', () => {
    const block = openDay(BOOKING);
    expect(block).toHaveAccessibleName('Aminata, En attente, note du client');
    expect(block).toHaveTextContent(/· Note$/);
    expect(document.body.textContent).not.toContain('Allergie');
  });

  it('a block too short for the word still says it aloud', () => {
    const block = openDay({ ...BOOKING, userId: 'manual', durationMinutes: 15 });
    expect(block).toHaveAccessibleName('Aminata, En attente, note du salon');
    expect(block).not.toHaveTextContent('Note');
  });

  it('no note: neither', () => {
    const block = openDay({ ...BOOKING, notes: null });
    expect(block).toHaveAccessibleName('Aminata, En attente');
    expect(block).not.toHaveTextContent('Note');
  });
});
