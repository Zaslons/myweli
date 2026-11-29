import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { TeamSection } from '../components/provider/TeamSection';
import type { Artist, Provider, Service } from '../lib/api/providers';
import { teamRows } from '../lib/provider/team';
import { providerFixture } from './fixtures';

/// « Équipe » on the salon page (docs/design/salon-team-and-reviews.md §2.2,
/// §2.7, A5w): each person leads to the booking with them chosen. The rows
/// are worked out on the server (`teamRows`); the component folds them.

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
const team = (p: Provider, preview = false) => (
  <TeamSection rows={teamRows(p, 'beaute-divine', preview)} />
);

afterEach(cleanup);

describe('« Équipe » (A5w)', () => {
  it('each person: name, specialty, rating from one review, and « Réserver » to the funnel with them', () => {
    render(
      team(
        salon([
          person(1, { rating: 4.8, reviewCount: 12 }),
          person(2, { rating: 0, reviewCount: 0 }),
        ]),
      ),
    );
    expect(screen.getByRole('heading', { name: 'Équipe' })).toBeTruthy();
    // Who, their specialty and rating (§2.10).
    const book = screen.getByRole('link', {
      name: 'Réserver avec Personne 1, Coiffeuse, note 4,8 sur 5, 12 avis',
    });
    expect(book.getAttribute('href')).toBe('/beaute-divine/reserver?artist=a1');
    // No rating at 0, never « Nouveau » on a person.
    const rows = screen.getAllByRole('listitem');
    // Shown (and in the link's spoken name).
    expect(within(rows[0]).getAllByText(/4,8/).length).toBeGreaterThan(0);
    expect(within(rows[1]).queryByText(/★/)).toBeNull();
    expect(within(rows[1]).queryByText('Nouveau')).toBeNull();
    expect(
      screen.getByRole('link', { name: 'Réserver avec Personne 2, Coiffeuse' }),
    ).toBeTruthy();
  });

  it('a person who does no active service has no link; the « Aperçu » none at all', () => {
    const people = [person(1), person(2)];
    render(team(salon(people, [svc('s1', ['a1']), svc('s2', ['a2'], false)])));
    expect(screen.getByRole('link', { name: /^Réserver avec Personne 1/ })).toBeTruthy();
    expect(screen.queryByRole('link', { name: /^Réserver avec Personne 2/ })).toBeNull();
    cleanup();
    render(team(salon(people), true));
    expect(screen.queryAllByRole('link')).toHaveLength(0);
    expect(screen.getByText('Personne 1')).toBeTruthy();
  });

  it('six: all six; seven: five, « Voir toute l’équipe (7) », then all and the focus on the sixth', async () => {
    render(team(salon(Array.from({ length: 6 }, (_, i) => person(i + 1)))));
    expect(screen.getAllByRole('listitem')).toHaveLength(6);
    expect(screen.queryByRole('button')).toBeNull();
    cleanup();
    render(team(salon(Array.from({ length: 7 }, (_, i) => person(i + 1)))));
    expect(screen.getAllByRole('listitem')).toHaveLength(5);
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Voir toute l’équipe (7)' }));
    });
    expect(screen.getAllByRole('listitem')).toHaveLength(7);
    expect(screen.queryByRole('button')).toBeNull();
    // The element itself — `body`'s text contains every name too.
    expect(document.activeElement).toBe(screen.getAllByRole('listitem')[5]);
  });

  it('a photo that fails, or is not https, is the initial (§2.2, §2.8)', () => {
    render(
      team(
        salon([
          person(1, { imageUrl: 'https://cdn.myweli.com/a1.jpg' }),
          person(2, { imageUrl: 'asset:assets/images/a2.png' }),
        ]),
      ),
    );
    const rows = screen.getAllByRole('listitem');
    const img = rows[0].querySelector('img')!;
    expect(img.getAttribute('src')).toBe('https://cdn.myweli.com/a1.jpg');
    fireEvent.error(img);
    expect(rows[0].querySelector('img')).toBeNull();
    expect(within(rows[0]).getByText('P')).toBeTruthy();
    expect(rows[1].querySelector('img')).toBeNull();
  });

  it('no team: no section', () => {
    const { container } = render(team(salon([])));
    expect(container.textContent).toBe('');
  });
});
