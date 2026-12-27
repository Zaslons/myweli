import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Stable object: the pages' load callbacks depend on [router].
const routerMock = { replace: vi.fn(), push: vi.fn() };
vi.mock('next/navigation', () => ({
  useRouter: () => routerMock,
  usePathname: () => '/pro/rendez-vous',
  useSearchParams: () => new URLSearchParams(),
}));

import { AujourdhuiClient } from '../components/pro/AujourdhuiClient';
import { JournalGrid } from '../components/pro/JournalGrid';
import { ProAppointmentDetailClient } from '../components/pro/ProAppointmentDetailClient';
import { RendezVousClient } from '../components/pro/RendezVousClient';
import { WeekGrid } from '../components/pro/WeekGrid';
import type { ProProfile } from '../lib/api/pro';
import { bookedServiceNames } from '../lib/pro/booked-services';
import type { JournalDay } from '../lib/pro/journal';
import type { ProAppointment } from '../lib/pro/today';

/// Which name a salon reads for each service of a booking, wherever the espace
/// pro names them (docs/design/pro-booking-names-services.md §3.2, §3.4, §8).
///
/// A service the salon deleted since the booking was left out of the page and
/// of the rows without a word, and was « svc_17342_9 » in the journal's panel.

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

type Case = {
  case: string;
  serviceIds: string[];
  serviceLines: { serviceId: string; name: string }[] | null;
  salonServices: { id: string; name: string }[] | null;
  names: string[];
};
/// The app's `booked_service_names_test.dart` reads the SAME file.
const table: { cases: Case[] } = JSON.parse(
  readFileSync(join(ROOT, 'docs/design/fixtures/booked-service-names.json'), 'utf8'),
);

describe('bookedServiceNames: the table the app reads too', () => {
  it('is whole: an emptied file cannot pass', () => {
    expect(table.cases.length).toBeGreaterThanOrEqual(12);
    expect(new Set(table.cases.map((c) => c.salonServices === null))).toEqual(
      new Set([true, false]),
    );
  });

  it.each(table.cases)('$case', ({ serviceIds, serviceLines, salonServices, names }) => {
    expect(bookedServiceNames({ serviceIds, serviceLines }, salonServices)).toEqual(
      names.map((n) => n.replaceAll('~', '\u00a0')),
    );
  });

  it('a booking that says nothing of its services', () => {
    expect(bookedServiceNames({}, [])).toEqual([]);
  });
});

// « Aujourd'hui » lists the day's bookings only, so the day is held still.
const DAY = '2026-11-24';

/// Three services: one renamed since, one deleted, one deleted on a booking
/// that kept no name for it.
const BOOKING: ProAppointment = {
  id: 'a1',
  userId: 'u1',
  status: 'pending',
  appointmentDate: `${DAY}T10:00:00.000Z`,
  clientDisplayName: 'Aminata',
  serviceIds: ['s1', 'svc_17342_9', 'svc_old'],
  serviceLines: [
    { serviceId: 's1', name: 'Coupe' },
    { serviceId: 'svc_17342_9', name: 'Tresses <b>africaines</b>' },
  ],
  totalPrice: 15000,
  durationMinutes: 60,
  artistId: 'artist-a',
};
const NAMES = 'Coupe et brushing, Tresses <b>africaines</b>, Prestation supprimée';

const ME = {
  account: { id: 'acc-1', businessName: 'Beauté Divine', phoneNumber: '+2250700000000' },
  provider: {
    id: 'p1',
    name: 'Beauté Divine',
    status: 'active',
    countryCode: 'CI',
    timezone: 'Africa/Abidjan',
    currency: 'XOF',
    services: [{ id: 's1', name: 'Coupe et brushing' }],
    artists: [{ id: 'artist-a', name: 'Awa' }],
  },
  membership: {
    role: 'owner',
    capabilities: [
      'journal.manage.all',
      'journal.manage.own',
      'journal.view.all',
      'journal.view.own',
    ],
  },
};
const day = (date: string, appointments: ProAppointment[]): JournalDay => ({
  date,
  hours: { open: '08:00', close: '20:00', breaks: [] },
  artists: [{ id: 'artist-a', name: 'Awa' }],
  appointments,
});

/// Their own bookings only, on a home of their own.
const STAFF = {
  ...ME,
  membership: {
    role: 'staff',
    capabilities: ['journal.manage.own', 'journal.view.own'],
    artistId: 'artist-a',
    artistName: 'Awa',
  },
};

function answer(appt: ProAppointment, me: unknown = ME) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const u = String(url);
      const ok = (body: unknown) => new Response(JSON.stringify(body), { status: 200 });
      if (u === '/api/pro/me') return ok(me);
      if (u === '/api/pro/appointments/a1') return ok({ ...appt, providerId: 'p1' });
      if (u.startsWith('/api/pro/appointments')) return ok({ items: [appt] });
      if (u.startsWith('/api/pro/journal')) return ok(day(DAY, [appt]));
      if (u === '/api/pro/invitations') return ok({ invitations: [] });
      return new Response('{}', { status: 404 });
    }),
  );
}

/// « Prestations » and its value, on the page and in the panel.
function row(place: HTMLElement) {
  const label = within(place).getByText('Prestations');
  expect(label.tagName).toBe('DT');
  const value = label.nextElementSibling as HTMLElement;
  expect(value.tagName).toBe('DD');
  return value;
}

async function agendaRow(appt: ProAppointment, view: string) {
  answer(appt);
  render(<RendezVousClient />);
  fireEvent.click(await screen.findByRole('button', { name: view }));
  return within(await screen.findByRole('link', { name: /Aminata/ })).getByText(/Coupe/);
}

const open = {
  'the booking’s page': async (appt: ProAppointment) => {
    answer(appt);
    render(<ProAppointmentDetailClient id="a1" />);
    await screen.findByText('Prestations');
    return row(document.body);
  },
  'the « Journée » panel': async (appt: ProAppointment) => {
    answer(appt);
    render(
      <JournalGrid
        providerId="p1"
        day={day(DAY, [appt])}
        profile={ME as unknown as ProProfile}
        onChanged={() => {}}
        onToast={() => {}}
      />,
    );
    fireEvent.click(screen.getByRole('button', { name: /^Aminata, / }));
    return row(screen.getByRole('dialog', { name: 'Détails du rendez-vous' }));
  },
  'the « Semaine » panel': async (appt: ProAppointment) => {
    answer(appt);
    render(
      <WeekGrid
        providerId="p1"
        days={[day(DAY, [appt])]}
        profile={ME as unknown as ProProfile}
        artistFilter={null}
        showCancelled={false}
        onChanged={() => {}}
        onToast={() => {}}
      />,
    );
    fireEvent.click(screen.getByRole('button', { name: /Aminata/ }));
    return row(screen.getByRole('dialog', { name: 'Détails du rendez-vous' }));
  },
  'a row of « Aujourd’hui »': async (appt: ProAppointment) => {
    answer(appt);
    render(<AujourdhuiClient />);
    return within(await screen.findByRole('link', { name: /Aminata/ })).getByText(/Coupe/);
  },
  'a row of « Aujourd’hui », a Collaborateur': async (appt: ProAppointment) => {
    answer(appt, STAFF);
    render(<AujourdhuiClient />);
    await screen.findByRole('heading', { level: 1, name: /votre planning/ });
    return within(screen.getByRole('link', { name: /Aminata/ })).getByText(/Coupe/);
  },
  'a row of « Rendez-vous », « Liste »': (appt: ProAppointment) => agendaRow(appt, 'Liste'),
  'a row of « Rendez-vous », « Calendrier »': (appt: ProAppointment) =>
    agendaRow(appt, 'Calendrier'),
};

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'], now: new Date(`${DAY}T09:00:00.000Z`) });
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe.each(Object.entries(open))('%s', (_, place) => {
  it('names every service booked: today’s name, the one kept, or that it is gone', async () => {
    const value = await place(BOOKING);
    // Whole: no service left out, no code. And as text: what a salon types is
    // never a tag.
    expect(value.textContent).toBe(NAMES);
    expect(value.children).toHaveLength(0);
    // A long word stays in its card, and nothing cuts it.
    expect(value.closest('.break-words')).not.toBeNull();
    expect(value.className).not.toMatch(/truncate|line-clamp|overflow-hidden|nowrap/);
  });
});

describe.each(['the booking’s page', 'the « Journée » panel'] as const)('%s', (name) => {
  it('no service: « — »', async () => {
    const value = await open[name]({ ...BOOKING, serviceIds: [], serviceLines: [] });
    expect(value.textContent).toBe('—');
  });
});
