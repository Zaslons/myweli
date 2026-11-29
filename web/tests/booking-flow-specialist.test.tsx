import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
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

  it('a rebook whose specialist no longer does it: the card opens with the line', () => {
    render(<BookingFlow provider={salon} prefillServiceIds={['s2']} prefillArtistId="a2" />);
    expect(screen.getByRole('status').textContent).toMatch(
      /Binta ne fait pas cette sélection\.\s+Choisissez un autre spécialiste\./,
    );
  });

  it('an unknown specialist: nothing dimmed', () => {
    render(<BookingFlow provider={salon} prefillArtistId="gone" />);
    expect(box('Soin visage').disabled).toBe(false);
    expect(screen.queryByText(/^Pas avec/)).toBeNull();
  });
});
