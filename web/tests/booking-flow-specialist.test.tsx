import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ replace: vi.fn(), push: vi.fn(), refresh: vi.fn() }),
}));

import { BookingFlow } from '../components/booking/BookingFlow';
import type { Provider } from '../lib/api/providers';
import { providerFixture } from './fixtures';

/// The funnel with a specialist chosen first (docs/design/salon-team-and-
/// reviews.md §2.4, A5w): what they do not do is dimmed with its line, a
/// faded specialist says why, a drop is said. « Tresses » is everyone's,
/// « Soin visage » Awa's alone.

const salon: Provider = {
  ...providerFixture,
  services: [
    { ...providerFixture.services![0], id: 's1', name: 'Tresses', artistIds: [] },
    {
      ...providerFixture.services![0],
      id: 's2',
      name: 'Soin visage',
      priceMax: undefined,
      durationVariants: undefined,
      artistIds: ['a1'],
    },
  ],
  artists: [
    { id: 'a1', name: 'Awa', providerId: 'p1' },
    { id: 'a2', name: 'Binta', providerId: 'p1' },
  ],
};

beforeEach(() => {
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => new Response(JSON.stringify({ slots: [] }), { status: 200 })),
  );
});
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

const box = (name: string) =>
  screen.getByRole('checkbox', { name: new RegExp(`^${name}`) }) as HTMLInputElement;

describe('a specialist chosen first, in the funnel (A5w)', () => {
  it('from a team row: what Binta does not do is dimmed, « Pas avec Binta »', () => {
    render(<BookingFlow provider={salon} prefillArtistId="a2" />);
    expect(box('Soin visage').disabled).toBe(true);
    expect(screen.getByText('Pas avec Binta')).toBeTruthy();
    expect(box('Tresses').disabled).toBe(false);
  });

  it('a faded specialist says why', async () => {
    render(<BookingFlow provider={salon} />);
    await act(async () => {
      fireEvent.click(box('Soin visage'));
    });
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: /Spécialiste/ }));
    });
    const binta = screen.getByRole('radio', { name: /^Binta/ }) as HTMLInputElement;
    expect(binta.disabled).toBe(true);
    expect(screen.getByText('Ne fait pas cette sélection')).toBeTruthy();
  });

  const SERVICES = /^(Prestations|Services)/;
  const SAID = /Binta ne fait pas cette sélection\.\s+Choisissez un autre spécialiste\./;
  const saidBy = () =>
    screen.getAllByRole('status').filter((n) => SAID.test(n.textContent ?? ''));

  it('a rebook whose specialist no longer does it: the card opens with the line, and it is said', async () => {
    render(<BookingFlow provider={salon} prefillServiceIds={['s2']} prefillArtistId="a2" />);
    // Shown in the open « Spécialiste » card…
    expect(screen.getByText(SAID, { selector: 'p:not([role=status])' })).toBeTruthy();
    // …and said by the hub's region, after it mounted empty.
    await waitFor(() => expect(saidBy()).toHaveLength(1));
  });

  it('the untick that drops the specialist: the card opens, the line is shown and said', async () => {
    const tous: Provider = {
      ...salon,
      services: [
        ...salon.services!,
        { ...salon.services![0], id: 's3', name: 'Tous les cheveux', artistIds: [] },
      ],
    };
    render(<BookingFlow provider={tous} />);
    // « Tous » (anyone) beside « Soin visage » (Awa only) accepts Binta (§13).
    const openCard = async (name: RegExp) => {
      await act(async () => {
        fireEvent.click(screen.getByRole('button', { name }));
      });
    };
    await act(async () => {
      fireEvent.click(box('Tous les cheveux'));
    });
    // Each tick advances the hub to its next card: open « Services » again.
    await openCard(SERVICES);
    await act(async () => {
      fireEvent.click(box('Soin visage'));
    });
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: /Spécialiste/ }));
    });
    await act(async () => {
      fireEvent.click(screen.getByRole('radio', { name: /^Binta/ }));
    });
    await openCard(SERVICES);
    // The regions on the page before the drop: the one that says it must be
    // one of them, or its text lands with it and is not read (WEB-SYSTEM §7).
    const before = new Set(screen.getAllByRole('status'));
    await act(async () => {
      fireEvent.click(box('Tous les cheveux'));
    });
    await waitFor(() => expect(saidBy()).toHaveLength(1));
    expect(before.has(saidBy()[0])).toBe(true);
    expect(screen.getByText(SAID, { selector: 'p:not([role=status])' })).toBeTruthy();
  });

  it('an unknown specialist: nothing dimmed', () => {
    render(<BookingFlow provider={salon} prefillArtistId="gone" />);
    expect(box('Soin visage').disabled).toBe(false);
    expect(screen.queryByText(/^Pas avec/)).toBeNull();
  });
});
