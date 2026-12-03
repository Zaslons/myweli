import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

const replace = vi.fn();
// Stable object: the page's load callback depends on [router].
const routerMock = { replace };
vi.mock('next/navigation', () => ({ useRouter: () => routerMock }));

import { ProAppointmentDetailClient } from '../components/pro/ProAppointmentDetailClient';
import { NO_CONNECTION_MESSAGE } from '../lib/api/network';
import { bookingPhone } from '../lib/pro/clients';
import type { ProAppointment } from '../lib/pro/today';

/// Decision 297 — docs/design/client-phone-for-salon.md §3.5: the number of the
/// client who booked, on the booking its salon opens.
///
/// The page used to read the salon's WHOLE list to show one row, and no list
/// carries the number: it reads the one booking now. Until the server's deploy
/// the API refuses that read to every salon (§12), so a 403 falls back to the
/// list, and the page is the one it was.

const NUMBER = '+2250700000101';
const READ = '+225 07 00 00 01 01';
const UNVERIFIED = 'Donné par le client, non vérifié';
const ACCOUNT = 'Numéro du compte client';

const BOOKING: ProAppointment = {
  id: 'a1',
  status: 'pending',
  appointmentDate: new Date(Date.now() + 30 * 3_600_000).toISOString(),
  clientDisplayName: 'Aminata',
  clientName: null,
  clientPhone: null,
  serviceIds: ['s1'],
  totalPrice: 15000,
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
  },
};

type Answer = 'throw' | { status: number; body?: unknown };
const one = (over: Partial<ProAppointment> = {}): Answer => ({
  status: 200,
  body: { ...BOOKING, providerId: 'p1', ...over },
});
const listOf = (...items: ProAppointment[]): Answer => ({ status: 200, body: { items } });
const REFUSED: Answer = { status: 403, body: { error: 'forbidden' } };

/// Every request but `/me`, in order.
const asked: string[] = [];

/// `booking`: what each successive read of the booking answers (the last
/// repeats). The list is a 500 unless given, so a page that asks for it when it
/// should not fails.
function mockFetch(booking: Answer[], list: Answer = { status: 500 }) {
  asked.length = 0;
  let reads = 0;
  const answer = (a: Answer) => {
    if (a === 'throw') throw new TypeError('Failed to fetch');
    return new Response(JSON.stringify(a.body ?? {}), { status: a.status });
  };
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      const u = String(url);
      if (u === '/api/pro/me') return new Response(JSON.stringify(ME), { status: 200 });
      asked.push(`${init?.method ?? 'GET'} ${u}`);
      if (init?.method === 'POST') return new Response('{}', { status: 200 });
      if (u === '/api/pro/appointments/a1') {
        return answer(booking[Math.min(reads++, booking.length - 1)]);
      }
      if (u === '/api/pro/appointments') return answer(list);
      return new Response('{}', { status: 404 });
    }),
  );
}

const ONE_READ = 'GET /api/pro/appointments/a1';
const LIST_READ = 'GET /api/pro/appointments';

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  replace.mockReset();
});

async function open() {
  render(<ProAppointmentDetailClient id="a1" />);
  // The loaded page only: no other state says « Prestations ».
  await screen.findByText('Prestations');
}

/// The « Téléphone » block: its value, or null when there is none.
function phoneBlock() {
  const label = screen.queryByText('Téléphone');
  return label ? (label.nextElementSibling as HTMLElement) : null;
}

describe('the booking page — the client’s number', () => {
  it('the client’s own, unverified: read grouped, used as stored, and said so', async () => {
    mockFetch([one({ clientContact: { phone: NUMBER, verified: false } })]);
    await open();
    const block = within(phoneBlock()!);
    expect(block.getByText(READ)).toBeInTheDocument();
    expect(block.getByRole('link', { name: 'Appeler' })).toHaveAttribute('href', `tel:${NUMBER}`);
    const whatsapp = block.getByRole('link', { name: 'WhatsApp' });
    expect(whatsapp).toHaveAttribute('href', 'https://wa.me/2250700000101');
    expect(whatsapp).toHaveAttribute('target', '_blank');
    expect(block.getByText(UNVERIFIED)).toBeInTheDocument();
    expect(block.queryByText(ACCOUNT)).toBeNull();
  });

  it('verified: the client card’s own line', async () => {
    mockFetch([one({ clientContact: { phone: NUMBER, verified: true } })]);
    await open();
    expect(within(phoneBlock()!).getByText(ACCOUNT)).toBeInTheDocument();
    expect(screen.queryByText(UNVERIFIED)).toBeNull();
  });

  it('a walk-in’s, typed by the salon: callable too, with no line', async () => {
    mockFetch([one({ clientName: 'Koffi', clientPhone: NUMBER })]);
    await open();
    expect(phoneBlock()!.textContent).toBe(`${READ}AppelerWhatsApp`);
    expect(screen.getByRole('link', { name: 'Appeler' })).toHaveAttribute('href', `tel:${NUMBER}`);
  });

  it('no number: no « Téléphone » at all', async () => {
    mockFetch([one()]);
    await open();
    expect(phoneBlock()).toBeNull();
    expect(screen.queryByRole('link', { name: 'Appeler' })).toBeNull();
  });

  it('reads the ONE booking, never the whole list', async () => {
    mockFetch([one({ clientContact: { phone: NUMBER, verified: false } })]);
    await open();
    expect(asked).toEqual([ONE_READ]);
  });

  it('is still there after « Accepter »', async () => {
    const contact = { phone: NUMBER, verified: false };
    mockFetch([one({ clientContact: contact }), one({ status: 'confirmed', clientContact: contact })]);
    await open();
    fireEvent.click(screen.getByRole('button', { name: 'Accepter' }));
    expect(await screen.findByText('Confirmé')).toBeInTheDocument();
    expect(within(phoneBlock()!).getByText(READ)).toBeInTheDocument();
    expect(asked).toEqual([ONE_READ, 'POST /api/pro/appointments/a1/accept', ONE_READ]);
  });
});

describe('the booking page — before the server’s deploy, a 403 reads the list (§12)', () => {
  it('an app client’s booking shows as it did, without a number', async () => {
    mockFetch([REFUSED], listOf({ ...BOOKING, id: 'other', clientDisplayName: 'Koffi' }, BOOKING));
    await open();
    expect(screen.getByText('Aminata')).toBeInTheDocument();
    expect(phoneBlock()).toBeNull();
    expect(asked).toEqual([ONE_READ, LIST_READ]);
  });

  it('a walk-in’s keeps its number', async () => {
    mockFetch([REFUSED], listOf({ ...BOOKING, clientPhone: NUMBER }));
    await open();
    expect(within(phoneBlock()!).getByText(READ)).toBeInTheDocument();
  });

  it('a booking of no salon of theirs: « introuvable »', async () => {
    mockFetch([REFUSED], listOf({ ...BOOKING, id: 'other' }));
    render(<ProAppointmentDetailClient id="a1" />);
    expect(await screen.findByText('Rendez-vous introuvable.')).toBeInTheDocument();
  });

  it('a list that fails is a failure, never « introuvable »', async () => {
    mockFetch([REFUSED], 'throw');
    render(<ProAppointmentDetailClient id="a1" />);
    expect(await screen.findByText(NO_CONNECTION_MESSAGE)).toBeInTheDocument();
    expect(screen.queryByText('Rendez-vous introuvable.')).toBeNull();
  });
});

describe('the booking page — any other answer is its own state, with no list', () => {
  it('404: « introuvable »', async () => {
    mockFetch([{ status: 404, body: { error: 'not_found' } }]);
    render(<ProAppointmentDetailClient id="a1" />);
    expect(await screen.findByText('Rendez-vous introuvable.')).toBeInTheDocument();
    expect(asked).toEqual([ONE_READ]);
  });

  it('401: the sign-in', async () => {
    mockFetch([{ status: 401, body: { error: 'unauthorized' } }]);
    render(<ProAppointmentDetailClient id="a1" />);
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/pro/connexion'));
    expect(asked).toEqual([ONE_READ]);
  });

  for (const [what, failure, sentence] of [
    ['a 500', { status: 500 }, 'Une erreur est survenue. Réessayez.'],
    ['no answer', 'throw', NO_CONNECTION_MESSAGE],
    ['a 200 without its booking', { status: 200, body: {} }, NO_CONNECTION_MESSAGE],
  ] as [string, Answer, string][]) {
    it(`${what}: the error, and « Réessayer » loads it`, async () => {
      mockFetch([failure, one({ clientContact: { phone: NUMBER, verified: false } })]);
      render(<ProAppointmentDetailClient id="a1" />);
      expect(await screen.findByText(sentence)).toBeInTheDocument();
      fireEvent.click(screen.getByRole('button', { name: 'Réessayer' }));
      await screen.findByText('Prestations');
      expect(within(phoneBlock()!).getByText(READ)).toBeInTheDocument();
      expect(asked).toEqual([ONE_READ, ONE_READ]);
    });
  }
});

describe('bookingPhone', () => {
  it('says « verified » only on the server’s plain true', () => {
    const of = (verified: unknown) =>
      bookingPhone({ clientContact: { phone: NUMBER, verified } as { phone: string; verified: boolean } })?.note;
    expect(of(true)).toBe(ACCOUNT);
    for (const v of [false, undefined, null, 'true', 1]) expect(of(v)).toBe(UNVERIFIED);
  });

  it('the account’s number wins over a typed one; an empty one is none', () => {
    expect(
      bookingPhone({ clientContact: { phone: NUMBER, verified: true }, clientPhone: '+2250700000202' })?.phone,
    ).toBe(NUMBER);
    for (const clientPhone of ['', null, undefined]) expect(bookingPhone({ clientPhone })).toBeNull();
    expect(bookingPhone({ clientContact: { phone: '', verified: false } })).toBeNull();
  });
});
