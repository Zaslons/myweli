import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { TeamSection } from '../components/provider/TeamSection';
import type { Artist, Provider, Service } from '../lib/api/providers';
import { providerFixture } from './fixtures';

/// « Équipe » on the salon page (docs/design/salon-team-and-reviews.md §2.2,
/// §2.7, A5w): each person leads to the booking with them chosen.

const person = (i: number, extra: Partial<Artist> = {}): Artist => ({
  id: `a${i}`,
  name: `Personne ${i}`,
  providerId: 'p1',
  specialization: 'Coiffeuse',
  ...extra,
});
const svc = (id: string, artistIds: string[] = [], active = true): Service => ({
  id,
  name: id,
  description: '',
  price: 5000,
  durationMinutes: 60,
  providerId: 'p1',
  artistIds,
  active,
});
const salon = (artists: Artist[], services: Service[] = [svc('tous')]): Provider => ({
  ...providerFixture,
  artists,
  services,
});

afterEach(cleanup);

describe('« Équipe » (A5w)', () => {
  it('each person: name, specialty, rating from one review, and « Réserver » to the funnel with them', () => {
    render(
      <TeamSection
        provider={salon([
          person(1, { rating: 4.8, reviewCount: 12 }),
          person(2, { rating: 0, reviewCount: 0 }),
        ])}
        slug="beaute-divine"
      />,
    );
    expect(screen.getByRole('heading', { name: 'Équipe' })).toBeTruthy();
    const book = screen.getByRole('link', { name: 'Réserver avec Personne 1' });
    expect(book.getAttribute('href')).toBe('/beaute-divine/reserver?artist=a1');
    expect(screen.getByText(/4,8/)).toBeTruthy();
    // No rating at 0, never « Nouveau » on a person.
    const rows = screen.getAllByRole('listitem');
    expect(within(rows[1]).queryByText(/★/)).toBeNull();
    expect(within(rows[1]).queryByText('Nouveau')).toBeNull();
  });

  it('a person who does no active service has no link; the « Aperçu » none at all', () => {
    const team = [person(1), person(2)];
    render(
      <TeamSection
        provider={salon(team, [svc('s1', ['a1']), svc('s2', ['a2'], false)])}
        slug="beaute-divine"
      />,
    );
    expect(screen.getByRole('link', { name: 'Réserver avec Personne 1' })).toBeTruthy();
    expect(screen.queryByRole('link', { name: 'Réserver avec Personne 2' })).toBeNull();
    cleanup();
    render(<TeamSection provider={salon(team)} slug="beaute-divine" preview />);
    expect(screen.queryAllByRole('link')).toHaveLength(0);
    expect(screen.getByText('Personne 1')).toBeTruthy();
  });

  it('six: all six; seven: five, « Voir toute l’équipe (7) », then all and the focus on the sixth', async () => {
    render(
      <TeamSection
        provider={salon(Array.from({ length: 6 }, (_, i) => person(i + 1)))}
        slug="s"
      />,
    );
    expect(screen.getAllByRole('listitem')).toHaveLength(6);
    expect(screen.queryByRole('button')).toBeNull();
    cleanup();
    render(
      <TeamSection
        provider={salon(Array.from({ length: 7 }, (_, i) => person(i + 1)))}
        slug="s"
      />,
    );
    expect(screen.getAllByRole('listitem')).toHaveLength(5);
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Voir toute l’équipe (7)' }));
    });
    expect(screen.getAllByRole('listitem')).toHaveLength(7);
    expect(screen.queryByRole('button')).toBeNull();
    // The element itself — `body`'s text contains every name too.
    expect(document.activeElement).toBe(screen.getAllByRole('listitem')[5]);
  });

  it('no team: no section', () => {
    const { container } = render(<TeamSection provider={salon([])} slug="s" />);
    expect(container.textContent).toBe('');
  });
});
