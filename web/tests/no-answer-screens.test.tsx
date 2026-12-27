import { cleanup, createEvent, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

const routerMock = { replace: vi.fn(), push: vi.fn(), refresh: vi.fn(), back: vi.fn() };
vi.mock('next/navigation', () => ({
  useRouter: () => routerMock,
  usePathname: () => '/mon-compte',
  useSearchParams: () => new URLSearchParams(),
}));
vi.mock('@sentry/nextjs', () => ({ captureMessage: vi.fn() }));
vi.mock('../lib/pro/upload', async (importActual) => ({
  ...(await importActual<typeof import('../lib/pro/upload')>()),
  uploadGalleryImage: async (file: File) => ({
    ok: true,
    url: `https://cdn.myweli.com/pending/gallery/p1/${file.name}`,
  }),
}));

import { AccountClient } from '../components/account/AccountClient';
import { AppointmentDetailClient } from '../components/account/AppointmentDetailClient';
import { NotificationsClient } from '../components/account/NotificationsClient';
import { ReviewForm } from '../components/account/ReviewForm';
import { DepositProof } from '../components/booking/DepositProof';
import { AddSalonClient } from '../components/pro/AddSalonClient';
import { CatalogueClient } from '../components/pro/CatalogueClient';
import { ChangeRoleDialog } from '../components/pro/ChangeRoleDialog';
import { ClientCardClient } from '../components/pro/ClientCardClient';
import { InviteMemberDialog } from '../components/pro/InviteMemberDialog';
import { JournalGrid } from '../components/pro/JournalGrid';
import { JournalPanel } from '../components/pro/JournalPanel';
import { MediasClient } from '../components/pro/MediasClient';
import { ProAppointmentDetailClient } from '../components/pro/ProAppointmentDetailClient';
import { WeekGrid } from '../components/pro/WeekGrid';
import { ReviewList } from '../components/provider/ReviewList';
import type { ProProfile } from '../lib/api/pro';
import type { JournalDay } from '../lib/pro/journal';
import type { TeamMember } from '../lib/pro/team';
import type { ProAppointment } from '../lib/pro/today';
import { resetLocalitiesClientCache } from '../lib/use-localities';

/// docs/design/network-time-limits.md §4.2 and §14 — a save that reached its
/// limit (504) is never told as a failure: « C'est peut-être enregistré », and
/// a booking is read again behind the sentence. The two creations that used to
/// be made twice carry a key.

const MAYBE = 'Pas de réponse. C’est peut-être enregistré : vérifiez avant de réessayer.';
const NO_ANSWER = { status: 504, body: { error: 'no_answer' } };

type Answer = 'throw' | { status: number; body?: unknown };
type Answers = Record<string, Answer | Answer[]>;

/// Answers by « METHOD path » (query stripped); a list is answered in order, its
/// last repeating. Anything unlisted is a 404.
function mockFetch(answers: Answers) {
  const calls: { what: string; key: string | null; body: unknown }[] = [];
  const seen: Record<string, number> = {};
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init?: RequestInit) => {
      const what = `${init?.method ?? 'GET'} ${String(url).split('?')[0]}`;
      calls.push({
        what,
        key: new Headers(init?.headers).get('Idempotency-Key'),
        body: typeof init?.body === 'string' ? JSON.parse(init.body) : undefined,
      });
      const all = answers[what];
      const list = Array.isArray(all) ? all : all ? [all] : [];
      const i = (seen[what] = (seen[what] ?? 0) + 1) - 1;
      const a = list[Math.min(i, list.length - 1)];
      if (a === 'throw') throw new TypeError('Failed to fetch');
      return new Response(JSON.stringify(a?.body ?? {}), { status: a?.status ?? 404 });
    }),
  );
  const of = (what: string) => calls.filter((c) => c.what === what);
  return { calls, of };
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  resetLocalitiesClientCache();
});

const button = (name: string | RegExp) => screen.getByRole('button', { name });

describe('the client', () => {
  const APPT = {
    id: 'a1',
    status: 'confirmed',
    appointmentDate: '2099-01-15T09:00:00.000Z',
    providerId: 'p1',
    providerName: 'Beauté Divine',
    providerSlug: 'beaute-divine',
    providerStatus: 'active',
    serviceIds: ['s1'],
    durationMinutes: 30,
    totalPrice: 5000,
  };
  const READS: Answers = {
    'GET /api/localities': { status: 200, body: { countries: [] } },
    'GET /api/availability': { status: 200, body: { slots: ['2099-01-16T10:00:00.000Z'] } },
  };

  it('« Confirmer l’annulation »: the sentence, over the booking as the server has it', async () => {
    const { of } = mockFetch({
      ...READS,
      'GET /api/appointments/a1': [
        { status: 200, body: APPT },
        { status: 200, body: { ...APPT, status: 'cancelled' } },
      ],
      'POST /api/appointments/a1/cancel': NO_ANSWER,
    });
    render(<AppointmentDetailClient id="a1" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Annuler le rendez-vous' }));
    fireEvent.click(button('Confirmer l’annulation'));

    expect(await screen.findByRole('alert')).toHaveTextContent(MAYBE);
    // It was cancelled after all: the page shows it, and offers it no more.
    expect(of('GET /api/appointments/a1')).toHaveLength(2);
    expect(screen.queryByRole('button', { name: 'Annuler le rendez-vous' })).toBeNull();
    expect(of('POST /api/appointments/a1/cancel')).toHaveLength(1);
  });

  it('« Confirmer le report »: the same, and a refusal reads nothing again', async () => {
    const { of } = mockFetch({
      ...READS,
      'GET /api/appointments/a1': { status: 200, body: APPT },
      'POST /api/appointments/a1/reschedule': [
        { status: 409, body: { error: 'slot_unavailable' } },
        NO_ANSWER,
      ],
    });
    render(<AppointmentDetailClient id="a1" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Reporter' }));
    fireEvent.click(await screen.findByRole('button', { name: /^\d{2}:\d{2}$/ }));
    fireEvent.click(button('Confirmer le report'));
    expect(await screen.findByRole('alert')).toHaveTextContent('Ce créneau vient d’être pris.');
    expect(of('GET /api/appointments/a1')).toHaveLength(1);

    fireEvent.click(button('Confirmer le report'));
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(MAYBE));
    expect(of('GET /api/appointments/a1')).toHaveLength(2);
  });

  it('a review, its report, a preference, the account', async () => {
    const said = async () => expect(await screen.findByRole('alert')).toHaveTextContent(MAYBE);

    mockFetch({ 'POST /api/appointments/a1/review': NO_ANSWER });
    render(<ReviewForm appointmentId="a1" />);
    fireEvent.click(screen.getByRole('radio', { name: '5 étoiles' }));
    fireEvent.click(button('Envoyer l’avis'));
    await said();
    expect(button('Envoyer l’avis')).toBeEnabled();
    cleanup();

    mockFetch({ 'POST /api/reviews/r1/report': NO_ANSWER });
    render(
      <ReviewList
        reviews={[{ id: 'r1', userName: 'Awa', rating: 5, text: 'Top', createdAt: '2026-10-01T10:00:00.000Z' } as never]}
        rating={5}
        reviewCount={1}
        slug="beaute-divine"
      />,
    );
    fireEvent.click(button('Signaler'));
    fireEvent.click(screen.getAllByRole('button', { name: 'Signaler' }).at(-1)!);
    await said();
    cleanup();

    mockFetch({
      'GET /api/me/notifications': { status: 200, body: { items: [] } },
      'GET /api/me/notification-preferences': {
        status: 200,
        body: { reminders: true, marketing: true, push: true },
      },
      'PUT /api/me/notification-preferences': NO_ANSWER,
    });
    render(<NotificationsClient />);
    fireEvent.click(await screen.findByRole('switch', { name: 'Offres & promotions' }));
    await said();
    cleanup();

    mockFetch({
      'GET /api/me': { status: 200, body: { id: 'u1', name: 'Awa', email: 'awa@x.ci' } },
      'GET /api/appointments': { status: 200, body: { items: [] } },
      'GET /api/me/favorites': { status: 200, body: { favorites: [] } },
      'DELETE /api/me': NO_ANSWER,
    });
    render(<AccountClient />);
    fireEvent.click(await screen.findByRole('button', { name: 'Supprimer mon compte' }));
    fireEvent.change(screen.getByRole('textbox', { name: 'Confirmation de suppression' }), {
      target: { value: 'SUPPRIMER' },
    });
    fireEvent.click(button('Supprimer définitivement'));
    await said();
    expect(routerMock.replace).not.toHaveBeenCalled();
  });

  it('the deposit’s screenshot: sent, then no answer to its booking', async () => {
    mockFetch({
      'GET /api/localities': { status: 200, body: { countries: [] } },
      'POST /api/uploads/sign': {
        status: 200,
        body: { uploadUrl: 'https://r2.example/put', key: 'deposit/u1/x.jpg', headers: {} },
      },
      'PUT https://r2.example/put': { status: 200 },
      'POST /api/appointments/a1/deposit': NO_ANSWER,
    });
    render(<DepositProof appointmentId="a1" amount={5000} />);
    fireEvent.change(screen.getByLabelText('Capture du paiement'), {
      target: { files: [new File(['x'], 'capture.jpg', { type: 'image/jpeg' })] },
    });
    fireEvent.click(button(/^Envoyer/));
    expect(await screen.findByRole('alert')).toHaveTextContent(MAYBE);
  });
});

const ME = {
  account: { id: 'acc-1', email: 'x@salon.test' },
  provider: {
    id: 'p1',
    name: 'Beauté Divine',
    status: 'active',
    timezone: 'Africa/Abidjan',
    currency: 'XOF',
    services: [{ id: 's1', name: 'Tresses', durationMinutes: 60, price: 5000, active: true }],
    artists: [],
    imageUrls: ['https://cdn.myweli.com/gallery/p1/a.jpg'],
    beforeAfters: [],
  },
};
const PENDING: ProAppointment = {
  id: 'a1',
  status: 'pending',
  appointmentDate: '2099-01-15T09:00:00.000Z',
  clientDisplayName: 'Aminata',
  serviceIds: ['s1'],
  totalPrice: 15000,
};

describe('the salon — a booking', () => {
  it('its page: the sentence, over the booking as the server has it', async () => {
    const { of } = mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      'GET /api/pro/appointments/a1': [
        { status: 200, body: { ...PENDING, providerId: 'p1' } },
        { status: 200, body: { ...PENDING, providerId: 'p1', status: 'confirmed' } },
      ],
      'POST /api/pro/appointments/a1/accept': NO_ANSWER,
    });
    render(<ProAppointmentDetailClient id="a1" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Accepter' }));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
    expect(of('GET /api/pro/appointments/a1')).toHaveLength(2);
    expect(screen.queryByRole('button', { name: 'Accepter' })).toBeNull();
  });

  it('its page: « Reprogrammer »', async () => {
    const { of } = mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      'GET /api/pro/appointments/a1': { status: 200, body: { ...PENDING, providerId: 'p1' } },
      'POST /api/pro/appointments/a1/reschedule': NO_ANSWER,
    });
    render(<ProAppointmentDetailClient id="a1" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Reprogrammer' }));
    fireEvent.click(button(/^(OK|Confirmer|Reprogrammer|Valider)/));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
    expect(of('GET /api/pro/appointments/a1')).toHaveLength(2);
  });

  it('its page: « Client arrivé »', async () => {
    const today = { ...PENDING, providerId: 'p1', status: 'confirmed', appointmentDate: new Date().toISOString() };
    const { of } = mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      'GET /api/pro/appointments/a1': [
        { status: 200, body: today },
        { status: 200, body: { ...today, arrivedAt: new Date().toISOString() } },
      ],
      'POST /api/pro/appointments/a1/arrive': NO_ANSWER,
    });
    render(<ProAppointmentDetailClient id="a1" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Client arrivé' }));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
    expect(of('GET /api/pro/appointments/a1')).toHaveLength(2);
    expect(screen.queryByRole('button', { name: 'Client arrivé' })).toBeNull();
  });

  it.each(['day', 'week'] as const)('dragged in the agenda (%s): read again after the doubt only', async (view) => {
    const day: JournalDay = {
      date: '2099-01-15',
      hours: { open: '08:00', close: '20:00', breaks: [] },
      artists: [{ id: 'ar1', name: 'Awa' }],
      appointments: [{ ...PENDING, artistId: 'ar1' }],
    };
    const run = async (answer: Answer) => {
      const { of } = mockFetch({ 'POST /api/pro/appointments/a1/reschedule': answer });
      const onToast = vi.fn();
      const onChanged = vi.fn();
      const props = { providerId: 'p1', profile: ME as unknown as ProProfile, onChanged, onToast };
      render(
        view === 'day' ? (
          <JournalGrid {...props} day={day} />
        ) : (
          <WeekGrid {...props} days={[day]} artistFilter={null} showCancelled={false} />
        ),
      );
      const dataTransfer = { setData: vi.fn(), getData: () => 'a1', effectAllowed: '' };
      fireEvent.dragStart(button(/^Aminata/), { dataTransfer });
      const cell = button(/^Créer un rendez-vous/);
      // jsdom's drag events carry no position.
      fireEvent(cell, Object.defineProperty(createEvent.drop(cell, { dataTransfer }), 'clientY', { value: 300 }));
      await waitFor(() => expect(of('POST /api/pro/appointments/a1/reschedule')).toHaveLength(1));
      await waitFor(() => expect(onToast.mock.calls.length + onChanged.mock.calls.length).toBeGreaterThan(0));
      cleanup();
      return [onToast.mock.calls.map(([m]) => m), onChanged.mock.calls.length];
    };
    expect(await run(NO_ANSWER)).toEqual([[MAYBE], 1]);
    expect(await run({ status: 500 })).toEqual([['Le déplacement a échoué. Réessayez.'], 0]);
    expect(await run('throw')).toEqual([['Pas de connexion. Réessayez.'], 0]);
  });

  it('the agenda’s panel: the sentence, and the agenda is read again', async () => {
    const run = async (answer: Answer) => {
      mockFetch({ 'POST /api/pro/appointments/a1/accept': answer });
      const onToast = vi.fn();
      const onChanged = vi.fn();
      render(
        <JournalPanel
          providerId="p1"
          appt={PENDING}
          membership={null}
          services={[{ id: 's1', name: 'Tresses' }]}
          onClose={() => {}}
          onChanged={onChanged}
          onToast={onToast}
          tz="Africa/Abidjan"
          currency="XOF"
        />,
      );
      fireEvent.click(button('Accepter'));
      await waitFor(() => expect(button('Accepter')).toBeEnabled());
      cleanup();
      return [onToast.mock.calls.map(([m]) => m), onChanged.mock.calls.length];
    };
    expect(await run(NO_ANSWER)).toEqual([[MAYBE], 1]);
    expect(await run({ status: 200 })).toEqual([[], 1]);
    expect(await run({ status: 500 })).toEqual([['Action impossible. Réessayez.'], 0]);
    expect(await run('throw')).toEqual([['Pas de connexion. Réessayez.'], 0]);
  });
});

describe('the salon — its lists', () => {
  it('photos: read again behind the sentence, so the next one does not drop the last', async () => {
    const a = 'https://cdn.myweli.com/gallery/p1/a.jpg';
    const b = 'https://cdn.myweli.com/gallery/p1/b.jpg';
    const { of } = mockFetch({
      'GET /api/pro/me': [
        { status: 200, body: ME },
        // « b » was saved after all.
        { status: 200, body: { ...ME, provider: { ...ME.provider, imageUrls: [a, b] } } },
      ],
      'PUT /api/pro/medias/gallery': [NO_ANSWER, { status: 200, body: { imageUrls: [a, b] } }],
    });
    render(<MediasClient />);
    await screen.findByText('Couverture');
    const pick = (name: string) =>
      fireEvent.change(document.querySelector('input[type=file]') as HTMLInputElement, {
        target: { files: [new File(['x'], name, { type: 'image/jpeg' })] },
      });
    pick('b.jpg');
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
    await waitFor(() =>
      expect([...document.querySelectorAll('img')].map((i) => i.getAttribute('src'))).toContain(b),
    );
    pick('c.jpg');
    await waitFor(() => expect(of('PUT /api/pro/medias/gallery')).toHaveLength(2));
    expect(of('PUT /api/pro/medias/gallery')[1].body).toMatchObject({
      imageUrls: [a, b, 'https://cdn.myweli.com/pending/gallery/p1/c.jpg'],
    });
  });

  it('the client card: tags and notes no longer fail without a word', async () => {
    const CARD = {
      id: 'sc1',
      displayName: 'Koffi',
      phone: '+2250700000101',
      tags: [],
      lastVisitAt: null,
      linked: false,
      createdAt: '2026-10-01T09:00:00.000Z',
      stats: { visits: 3, spentFcfa: 45000, noShows: 0, cancellations: 0 },
      notes: [{ id: 'n1', body: 'Allergie', authorName: 'Moi', createdAt: '2026-10-21T09:00:00.000Z' }],
    };
    mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      'GET /api/pro/clients/sc1': { status: 200, body: CARD },
      'GET /api/pro/clients/sc1/visits': { status: 200, body: { items: [], total: 0 } },
      'PATCH /api/pro/clients/sc1': NO_ANSWER,
      'POST /api/pro/clients/sc1/notes': 'throw',
      'DELETE /api/pro/clients/sc1/notes/n1': { status: 500 },
    });
    render(<ClientCardClient clientId="sc1" />);
    await screen.findByRole('heading', { level: 1, name: /^Koffi/ });
    fireEvent.click(button('Modifier les tags'));
    fireEvent.click(button('VIP'));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText('Ajouter une note'), { target: { value: 'Henné' } });
    fireEvent.click(button('Ajouter'));
    // Under a key: asked again by itself, then « Pas de connexion ».
    expect(await screen.findByText('Pas de connexion. Réessayez.')).toBeInTheDocument();
    expect(screen.getByLabelText('Ajouter une note')).toHaveValue('Henné');
    fireEvent.click(button(/[Ss]upprimer/));
    expect(await screen.findByText('La suppression a échoué. Réessayez.')).toBeInTheDocument();
  });

  it('a new salon: not « une erreur », it may be there', async () => {
    mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      'GET /api/localities': { status: 200, body: { countries: [] } },
      'POST /api/pro/salons': NO_ANSWER,
    });
    render(<AddSalonClient />);
    fireEvent.change(await screen.findByLabelText(/Nom du salon/), { target: { value: 'Divine 2' } });
    fireEvent.click(button(/^(Créer|Ajouter)/));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
  });
});

describe('a service and a team profile: one key per submission (decision 386)', () => {
  const ARTIST = { id: 'ar9', name: 'Awa', providerId: 'p1' };

  it.each([
    ['service', 'Nom du service', 'POST /api/pro/catalogue/services'],
    ['profile', 'Nom', 'POST /api/pro/catalogue/artists'],
  ] as const)('a %s: the same key until the form changes or is saved', async (kind, label, write) => {
    const { of } = mockFetch({
      'GET /api/pro/me': { status: 200, body: ME },
      [write]: ['throw', 'throw', 'throw', 'throw', { status: 201, body: ARTIST }],
    });
    render(<CatalogueClient />);
    await screen.findAllByRole('button', { name: 'Modifier' });
    if (kind === 'profile') fireEvent.click(screen.getByText('Employés'));
    fireEvent.click(screen.getAllByRole('button', { name: kind === 'service' ? 'Ajouter un service' : 'Ajouter un employé' })[0]);
    const name = (value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
    name('Awa');
    if (kind === 'service') {
      fireEvent.change(screen.getByLabelText(/Prix — à partir de/), { target: { value: '5000' } });
      fireEvent.change(screen.getByLabelText('Durée (minutes)'), { target: { value: '60' } });
    }
    const save = () => fireEvent.click(button('Enregistrer'));
    save();
    expect(await screen.findByText('Pas de connexion. Réessayez.')).toBeInTheDocument();
    expect(of(write)).toHaveLength(2);
    save();
    await waitFor(() => expect(of(write)).toHaveLength(4));
    const keys = () => of(write).map((c) => c.key);
    expect(keys()[0]).toMatch(/^[A-Za-z0-9_-]{8,128}$/);
    expect(new Set(keys()).size).toBe(1);
    await waitFor(() => expect(button('Enregistrer')).toBeEnabled());
    name('Awa K.');
    save();
    await waitFor(() => expect(of(write)).toHaveLength(5));
    expect(keys()[4]).not.toBe(keys()[0]);
  });

  it('« Créer une fiche » in the two team dialogs', async () => {
    const member = {
      id: 'm1',
      providerId: 'p1',
      email: 'awa@salon.test',
      role: 'manager',
      status: 'active',
    } as unknown as TeamMember;
    const props = { providerId: 'p1', artists: [], onClose: vi.fn() };
    for (const dialog of ['invite', 'role'] as const) {
      const { of } = mockFetch({
        'POST /api/pro/catalogue/artists': ['throw', 'throw', { status: 201, body: ARTIST }],
      });
      const onArtistCreated = vi.fn();
      render(
        dialog === 'invite' ? (
          <InviteMemberDialog {...props} onArtistCreated={onArtistCreated} onInvited={vi.fn()} />
        ) : (
          <ChangeRoleDialog {...props} member={member} onArtistCreated={onArtistCreated} onChanged={vi.fn()} />
        ),
      );
      fireEvent.click(button(/^Collaborateur/));
      fireEvent.click(button(/[Cc]réer une fiche/));
      const box = within(screen.getByRole('dialog'));
      fireEvent.change(box.getAllByRole('textbox').at(-1)!, { target: { value: 'Awa' } });
      fireEvent.click(box.getByRole('button', { name: /^Créer( la fiche)?$/ }));
      expect(await screen.findByText('Pas de connexion. Réessayez.')).toBeInTheDocument();
      fireEvent.click(box.getByRole('button', { name: /^Créer( la fiche)?$/ }));
      await waitFor(() => expect(onArtistCreated).toHaveBeenCalledTimes(1));
      const keys = of('POST /api/pro/catalogue/artists').map((c) => c.key);
      expect([keys.length, new Set(keys).size, Boolean(keys[0])]).toEqual([3, 1, true]);
      cleanup();
    }
  });

  it('« Changer le rôle » itself may be saved', async () => {
    mockFetch({ 'PATCH /api/pro/members/m1': NO_ANSWER });
    render(
      <ChangeRoleDialog
        providerId="p1"
        artists={[]}
        member={{ id: 'm1', email: 'awa@salon.test', role: 'manager', status: 'active' } as unknown as TeamMember}
        onArtistCreated={vi.fn()}
        onChanged={vi.fn()}
        onClose={vi.fn()}
      />,
    );
    fireEvent.click(button(/^Réception/));
    fireEvent.click(button(/^(Enregistrer|Confirmer|Changer|Valider)/));
    expect(await screen.findByText(MAYBE)).toBeInTheDocument();
  });
});
