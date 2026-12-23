import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
} from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

const routerMock = { replace: vi.fn(), push: vi.fn(), refresh: vi.fn(), back: vi.fn() };
vi.mock('next/navigation', () => ({
  useRouter: () => routerMock,
  usePathname: () => '/mon-compte/a1',
  useSearchParams: () => new URLSearchParams(),
}));
vi.mock('@sentry/nextjs', () => ({ captureMessage: vi.fn() }));

import { AppointmentDetailClient } from '../components/account/AppointmentDetailClient';
import { DepositProof } from '../components/booking/DepositProof';
import { DEPOSIT_SEE_THE_SALON } from '../lib/account/appointments';
import {
  DEPOSIT_REFUSED_FOR_GOOD_CODES,
  DEPOSIT_TIME_PASSED,
  depositRefusedForGood,
  instantForBooking,
} from '../lib/booking/deposit-refusal';
import { resetLocalitiesClientCache } from '../lib/use-localities';

/// docs/design/deposit-proof-late-or-not-due.md §3.3 and §7 — a deposit proof
/// the server refuses FOR GOOD: the words, the block's closed state, and the
/// booking's page keeping the sentence once it has read the booking again.
///
/// The table is the SAME file the app's suite reads
/// (`mobile/test/unit/deposit_refusals_test.dart`) and the server's
/// (`backend/test/deposit_late_or_not_due_test.dart`): a sentence changed on
/// one surface turns that surface red; changed in the file, it turns them all
/// red.

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const rows = (
  JSON.parse(
    readFileSync(join(REPO_ROOT, 'docs/design/fixtures/deposit-refusals.json'), 'utf8'),
  ) as { rows: { code: string; status: number; closes: boolean; text: string | null }[] }
).rows;
const closing = rows.filter((r) => r.closes);

type Answer = 'throw' | { status: number; body?: unknown };

/// Answers by « METHOD path », in order when a list is given (its last answer
/// repeats); anything unlisted is a 404. Returns the calls, as « METHOD path ».
function mockFetch(answers: Record<string, Answer | Answer[]>) {
  const calls: string[] = [];
  const served = new Map<string, number>();
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      const key = `${init?.method ?? 'GET'} ${String(url).split('?')[0]}`;
      calls.push(key);
      const listed = answers[key];
      if (!listed) return new Response('{}', { status: 404 });
      const list = Array.isArray(listed) ? listed : [listed];
      const n = served.get(key) ?? 0;
      served.set(key, n + 1);
      const a = list[Math.min(n, list.length - 1)];
      if (a === 'throw') throw new TypeError('Failed to fetch');
      return new Response(JSON.stringify(a.body ?? {}), { status: a.status });
    }),
  );
  return calls;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  resetLocalitiesClientCache();
});

const UPLOAD: Record<string, Answer> = {
  'GET /api/localities': { status: 200, body: { countries: [] } },
  'POST /api/uploads/sign': {
    status: 200,
    body: { method: 'PUT', uploadUrl: 'https://r2.test/up', headers: {}, key: 'deposit/u1/1.jpg' },
  },
  'PUT https://r2.test/up': { status: 200 },
};
const ATTACH = 'POST /api/appointments/a1/deposit';
const refusal = (status: number, code?: string): Answer => ({
  status,
  body: code ? { error: code } : {},
});
const file = new File(['x'], 'capture.jpg', { type: 'image/jpeg' });
const TODAY_S_WORDS = 'L’envoi a échoué. Vérifiez l’image et réessayez.';

/// The paragraph that reads EXACTLY [text], its no-break spaces included:
/// `getByText` alone turns them into plain spaces before it compares.
const exactly = (text: string) => (_: string, el: Element | null) =>
  el?.tagName === 'P' && el.textContent === text;

function pickAndSend() {
  fireEvent.change(screen.getByLabelText('Capture du paiement'), { target: { files: [file] } });
  fireEvent.click(screen.getByRole('button', { name: 'Envoyer la preuve' }));
}

/// Nothing that pays, nothing that sends, and none of the open block's lines.
function expectNoForm() {
  expect(screen.queryByLabelText('Capture du paiement')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Envoyer la preuve' })).toBeNull();
  expect(screen.queryByRole('link', { name: 'Payer avec Wave' })).toBeNull();
  expect(screen.queryByText(/Acompte à régler/)).toBeNull();
  expect(screen.queryByText(/joignez la capture du paiement/)).toBeNull();
  expect(screen.queryByText(/Vous pouvez aussi la joindre plus tard/)).toBeNull();
  expect(screen.queryByRole('button', { name: 'Réessayer' })).toBeNull();
  expect(screen.queryByText(TODAY_S_WORDS)).toBeNull();
}

describe('the shared table (deposit-refusals.json)', () => {
  it('holds the three refusals for good', () => {
    expect(rows.map((r) => r.code)).toEqual([
      'appointment_passed',
      'invalid_state',
      'no_deposit_due',
    ]);
  });

  for (const r of rows) {
    it(`${r.code}: ${r.closes ? 'the block closes on exactly its sentence' : 'no words of its own, and the block stays'}`, () => {
      expect(depositRefusedForGood(r.code)).toBe(r.text);
    });
  }

  it('the website closes on no code the table does not name', () => {
    expect([...DEPOSIT_REFUSED_FOR_GOOD_CODES].sort()).toEqual(
      closing.map((r) => r.code).sort(),
    );
    expect(DEPOSIT_TIME_PASSED).toBe('appointment_passed');
  });

  it('a failure another sending can fix closes nothing — nor a name every object has', () => {
    for (const code of [
      null,
      undefined,
      '',
      'storage_unavailable',
      'upload_too_large',
      'invalid_input',
      'forbidden',
      'not_found',
      'APPOINTMENT_PASSED',
      'constructor',
      'toString',
      '__proto__',
    ]) {
      expect(depositRefusedForGood(code), String(code)).toBeNull();
    }
  });

  for (const r of closing) {
    it(`« ${r.text!.slice(0, 36)}… » claims nothing MyWeli does not know`, () => {
      const sentence = r.text!;
      // An earlier proof may already be recorded when the refusal comes.
      expect(sentence).not.toContain('n’a pas été envoyé');
      // No refund is promised, and MyWeli holds no money.
      expect(sentence.toLowerCase()).not.toContain('rembours');
      // Its last clauses are the sentence already approved for the page.
      expect(sentence.endsWith(DEPOSIT_SEE_THE_SALON.slice(1))).toBe(true);
      // French: a no-break space before each colon, never a plain one.
      expect(sentence).not.toContain(' :');
      expect(sentence.match(/\u00a0:/g)).toHaveLength(2);
    });
  }
});

describe('the server’s word outlasts the device’s clock', () => {
  const at = '2027-03-14T15:00:00.000Z';
  const before = new Date('2027-03-14T12:00:00.000Z');
  const after = new Date('2027-03-14T15:05:00.000Z');

  it('nothing said by the server: the device’s instant, whichever side it is on', () => {
    expect(instantForBooking(at, before, false)).toBe(before);
    expect(instantForBooking(at, after, false)).toBe(after);
  });

  it('the server said the time has come and the device still says « ahead »: the booking’s own time, which counts as past', () => {
    const judged = instantForBooking(at, before, true);
    expect(judged.toISOString()).toBe(at);
    expect(Date.parse(at) > judged.getTime()).toBe(false);
  });

  it('…and a device already past the time keeps its own instant', () => {
    expect(instantForBooking(at, after, true)).toBe(after);
    expect(instantForBooking(at, new Date(at), true).toISOString()).toBe(at);
  });

  it('a date that cannot be read leaves the device’s instant', () => {
    expect(instantForBooking('not a date', before, true)).toBe(before);
  });
});

describe('the deposit block — refused for good', () => {
  for (const r of closing) {
    it(`${r.code}: the sentence in place of the whole block, with the focus on it`, async () => {
      const refused = vi.fn();
      const attached = vi.fn();
      const calls = mockFetch({ ...UPLOAD, [ATTACH]: refusal(r.status, r.code) });
      render(
        <DepositProof
          appointmentId="a1"
          amount={5000}
          operator="wave"
          number="0707123456"
          onAttached={attached}
          onRefusedForGood={refused}
        />,
      );
      pickAndSend();

      const sentence = await screen.findByText(exactly(r.text!));
      expectNoForm();
      // §7's replaced-form pattern: the panel takes the focus, so it is read.
      expect(document.activeElement).toBe(sentence.parentElement);
      expect(sentence.parentElement).toHaveAttribute('tabindex', '-1');
      expect(screen.queryByText(/Acompte envoyé/)).toBeNull();
      expect(refused).toHaveBeenCalledTimes(1);
      expect(refused).toHaveBeenCalledWith(r.code);
      expect(attached).not.toHaveBeenCalled();
      // Sent once: the block did not try again by itself.
      expect(calls.filter((c) => c === ATTACH)).toHaveLength(1);
    });

    it(`${r.code}, on a page that gave no callback (after a booking): the block keeps the sentence itself`, async () => {
      mockFetch({ ...UPLOAD, [ATTACH]: refusal(r.status, r.code) });
      render(<DepositProof appointmentId="a1" amount={5000} number="0707123456" />);
      pickAndSend();

      expect(await screen.findByText(exactly(r.text!))).toBeInTheDocument();
      expectNoForm();
    });
  }

  // Every other refusal keeps today's words and the form. `no_deposit_due`
  // among them — the same status as the two that close: the CODE decides.
  for (const [name, answer] of [
    ['409 no_deposit_due', refusal(409, 'no_deposit_due')],
    ['409 with no code', refusal(409)],
    ['409 with an unknown code', refusal(409, 'something_new')],
    ['400 invalid_input', refusal(400, 'invalid_input')],
    ['403 forbidden', refusal(403, 'forbidden')],
    ['503 storage_unavailable', refusal(503, 'storage_unavailable')],
  ] as [string, Answer][]) {
    it(`${name}: not for good — today’s words, and the form stays`, async () => {
      const refused = vi.fn();
      mockFetch({ ...UPLOAD, [ATTACH]: answer });
      render(
        <DepositProof appointmentId="a1" amount={5000} number="0707123456" onRefusedForGood={refused} />,
      );
      pickAndSend();

      expect(await screen.findByRole('alert')).toHaveTextContent(TODAY_S_WORDS);
      expect(screen.getByLabelText('Capture du paiement')).toBeInTheDocument();
      expect(screen.getByRole('button', { name: 'Envoyer la preuve' })).toBeEnabled();
      expect(screen.getByText(/Vous pouvez aussi la joindre plus tard/)).toBeInTheDocument();
      for (const r of closing) expect(screen.queryByText(exactly(r.text!))).toBeNull();
      expect(refused).not.toHaveBeenCalled();
    });
  }
});

describe('a booking’s page — the proof refused for good', () => {
  /// Pending, far ahead BY THE DEVICE'S CLOCK, a deposit due, no proof.
  const PENDING = {
    id: 'a1',
    status: 'pending',
    appointmentDate: '2099-01-15T09:00:00.000Z',
    providerId: 'p1',
    providerName: 'Beauté Divine',
    providerSlug: 'beaute-divine',
    providerStatus: 'active',
    serviceIds: ['s1'],
    durationMinutes: 30,
    totalPrice: 20000,
    depositAmount: 5000,
    balanceDue: 15000,
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '0707123456',
  };
  const READ = 'GET /api/appointments/a1';
  const ok = (body: unknown): Answer => ({ status: 200, body });

  /// The sentence once the page has read the booking AGAIN and been rebuilt:
  /// a new node, not `before`, which that reload took away.
  ///
  /// (The first sentence a test finds is already the page's: the refusal, the
  /// page's own state and the start of its reload are one render, so the
  /// block's copy is never drawn inside a page.)
  async function rebuilt(text: string, before: HTMLElement) {
    let now = before;
    await waitFor(() => {
      now = screen.getByText(exactly(text));
      expect(now).not.toBe(before);
    });
    return now;
  }

  async function openAndSend(answers: Record<string, Answer | Answer[]>) {
    const calls = mockFetch({ ...UPLOAD, ...answers });
    render(<AppointmentDetailClient id="a1" />);
    await screen.findByRole('button', { name: 'Envoyer la preuve' });
    pickAndSend();
    return calls;
  }

  it('the control: pending, ahead, no proof — the page offers the form and « Reporter »', async () => {
    mockFetch({ ...UPLOAD, [READ]: ok(PENDING) });
    render(<AppointmentDetailClient id="a1" />);
    expect(await screen.findByRole('button', { name: 'Envoyer la preuve' })).toBeInTheDocument();
    expect(screen.getByText('Acompte à envoyer')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Reporter' })).toBeInTheDocument();
  });

  it('refused because the booking’s time has come: the sentence is still there once the booking has been read again, and no form comes back — though the device still says « ahead » and the booking is unchanged', async () => {
    const sentence = depositRefusedForGood('appointment_passed')!;
    const calls = await openAndSend({
      [READ]: ok(PENDING),
      [ATTACH]: refusal(409, 'appointment_passed'),
    });

    // Read again behind the refusal…
    await waitFor(() => expect(calls.filter((c) => c === READ)).toHaveLength(2));
    // …and the page holds the sentence where the form stood, focus on it.
    const said = await screen.findByText(exactly(sentence));
    await waitFor(() => expect(document.activeElement).toBe(said.parentElement));
    expectNoForm();
    expect(screen.getByRole('heading', { level: 1, name: 'Beauté Divine' })).toBeInTheDocument();
    // The whole page takes the server's word, not the deposit row alone.
    expect(screen.queryByText('Acompte à envoyer')).toBeNull();
    expect(screen.getByText('Aucun justificatif envoyé')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Reporter' })).toBeNull();
    expect(screen.queryByRole('link', { name: /Ajouter au calendrier/ })).toBeNull();
    expect(calls.filter((c) => c === ATTACH)).toHaveLength(1);
  });

  it('…with a first proof already recorded: « Voir ma capture », and still no form', async () => {
    await openAndSend({
      [READ]: [ok(PENDING), ok({ ...PENDING, depositScreenshotUrl: 'deposit/u1/first.jpg' })],
      [ATTACH]: refusal(409, 'appointment_passed'),
    });

    expect(await screen.findByText(exactly(depositRefusedForGood('appointment_passed')!))).toBeInTheDocument();
    expectNoForm();
    expect(screen.getByText('Acompte — non confirmé')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Voir ma capture' })).toBeInTheDocument();
  });

  it('refused because the salon answered meanwhile: the sentence, and the page under it shows the booking as the server holds it', async () => {
    await openAndSend({
      [READ]: [
        ok(PENDING),
        ok({ ...PENDING, status: 'confirmed', depositScreenshotUrl: 'deposit/u1/first.jpg' }),
      ],
      [ATTACH]: refusal(409, 'invalid_state'),
    });

    expect(await screen.findByText(exactly(depositRefusedForGood('invalid_state')!))).toBeInTheDocument();
    expectNoForm();
    expect(screen.getByText('Acompte — justificatif envoyé')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Voir ma capture' })).toBeInTheDocument();
    // Not the server's word on the TIME: a confirmed booking ahead keeps its move.
    expect(screen.getByRole('button', { name: 'Reporter' })).toBeInTheDocument();
  });

  it('refused for good, and the booking read again still looks open: no form comes back on this page', async () => {
    const calls = await openAndSend({
      [READ]: ok(PENDING),
      [ATTACH]: refusal(409, 'invalid_state'),
    });

    await waitFor(() => expect(calls.filter((c) => c === READ)).toHaveLength(2));
    expect(await screen.findByText(exactly(depositRefusedForGood('invalid_state')!))).toBeInTheDocument();
    expectNoForm();
  });

  it('the sentence takes the focus once: her next action rebuilds the page, and the focus is not taken back', async () => {
    const sentence = depositRefusedForGood('invalid_state')!;
    const calls = await openAndSend({
      [READ]: [ok(PENDING), ok(PENDING), ok({ ...PENDING, status: 'cancelled' })],
      [ATTACH]: refusal(409, 'invalid_state'),
      'POST /api/appointments/a1/cancel': ok({}),
    });
    await waitFor(() => expect(calls.filter((c) => c === READ)).toHaveLength(2));
    const said = await screen.findByText(exactly(sentence));
    await waitFor(() => expect(document.activeElement).toBe(said.parentElement));

    fireEvent.click(await screen.findByRole('button', { name: 'Annuler le rendez-vous' }));
    fireEvent.click(screen.getByRole('button', { name: 'Confirmer l’annulation' }));
    // The page was read a third time, and rebuilt: the booking is cancelled…
    await waitFor(() => expect(calls.filter((c) => c === READ)).toHaveLength(3));
    const again = await rebuilt(sentence, said);
    expect(screen.queryByRole('button', { name: 'Annuler le rendez-vous' })).toBeNull();
    // …the sentence is still there, and it did not take the focus again.
    expect(document.activeElement).not.toBe(again.parentElement);
  });

  it('the booking cannot be read again: « Réessayer », and then the sentence — the refusal is not lost', async () => {
    const sentence = depositRefusedForGood('appointment_passed')!;
    await openAndSend({
      [READ]: [ok(PENDING), 'throw', ok(PENDING)],
      [ATTACH]: refusal(409, 'appointment_passed'),
    });

    fireEvent.click(await screen.findByRole('button', { name: 'Réessayer' }));
    expect(await screen.findByText(exactly(sentence))).toBeInTheDocument();
    expectNoForm();
  });

  it('the refusal is that booking’s: another booking opened in the same page keeps its form', async () => {
    const sentence = depositRefusedForGood('appointment_passed')!;
    mockFetch({
      ...UPLOAD,
      [READ]: ok(PENDING),
      'GET /api/appointments/a2': ok({ ...PENDING, id: 'a2' }),
      [ATTACH]: refusal(409, 'appointment_passed'),
    });
    const view = render(<AppointmentDetailClient id="a1" />);
    await screen.findByRole('button', { name: 'Envoyer la preuve' });
    pickAndSend();
    await screen.findByText(exactly(sentence));

    view.rerender(<AppointmentDetailClient id="a2" />);
    expect(await screen.findByRole('button', { name: 'Envoyer la preuve' })).toBeInTheDocument();
    expect(screen.queryByText(exactly(sentence))).toBeNull();
    expect(screen.getByText('Acompte à envoyer')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Reporter' })).toBeInTheDocument();
  });

  it('…and when that other booking is refused in turn, its sentence takes the focus: once per refusal, not once per page', async () => {
    const first = depositRefusedForGood('appointment_passed')!;
    const second = depositRefusedForGood('invalid_state')!;
    mockFetch({
      ...UPLOAD,
      [READ]: ok(PENDING),
      'GET /api/appointments/a2': ok({ ...PENDING, id: 'a2' }),
      [ATTACH]: refusal(409, 'appointment_passed'),
      'POST /api/appointments/a2/deposit': refusal(409, 'invalid_state'),
    });
    const view = render(<AppointmentDetailClient id="a1" />);
    await screen.findByRole('button', { name: 'Envoyer la preuve' });
    pickAndSend();
    const said = await screen.findByText(exactly(first));
    await waitFor(() => expect(document.activeElement).toBe(said.parentElement));

    view.rerender(<AppointmentDetailClient id="a2" />);
    await screen.findByRole('button', { name: 'Envoyer la preuve' });
    pickAndSend();
    const saidAgain = await screen.findByText(exactly(second));
    await waitFor(() => expect(document.activeElement).toBe(saidAgain.parentElement));
  });

  it('a failure another sending can fix: the form stays, the page is not read again', async () => {
    const calls = await openAndSend({
      [READ]: ok(PENDING),
      [ATTACH]: refusal(503, 'storage_unavailable'),
    });

    expect(await screen.findByRole('alert')).toHaveTextContent(TODAY_S_WORDS);
    expect(screen.getByRole('button', { name: 'Envoyer la preuve' })).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Reporter' })).toBeInTheDocument();
    expect(calls.filter((c) => c === READ)).toHaveLength(1);
  });
});
