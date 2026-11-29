import { describe, expect, it } from 'vitest';
import type { Provider } from '../lib/api/providers';
import {
  activeServices,
  advance,
  artistDoesAnyService,
  artistCanDoServices,
  autoPickSlot,
  availableLengthVariants,
  bookingHasVariants,
  canConfirm,
  chooseArtist,
  clearSlot,
  defaultLengthVariant,
  estimatedDeposit,
  initialHubState,
  nextSection,
  pickSlot,
  priceTotal,
  sanitizeRebookSelection,
  selectedServices,
  serviceBlockedBy,
  setDate,
  shouldAutoPickEarliest,
  slotFetchDuration,
  toggleService,
  totalDuration,
} from '../lib/booking/state';
import { providerFixture } from './fixtures';

/// The K2 hub machine (docs/design/booking-capacity-web-hub.md §4) — the
/// app's order-free flow: entry-point orderings, the constraint graph,
/// length variants, rebook sanitize.

const salon: Provider = {
  ...providerFixture,
  services: [
    {
      id: 's1',
      name: 'Tresses',
      description: '',
      price: 15000,
      priceMax: 25000,
      durationMinutes: 120,
      durationVariants: { court: 90, moyen: 120, long: 180 },
      providerId: 'p1',
      active: true,
    },
    {
      id: 's2',
      name: 'Soin visage',
      description: '',
      price: 5000,
      durationMinutes: 30,
      artistIds: ['a1'], // restricted to Awa
      providerId: 'p1',
      active: true,
    },
  ],
  artists: [
    { id: 'a1', name: 'Awa', providerId: 'p1' },
    { id: 'a2', name: 'Binta', providerId: 'p1' },
  ],
};

describe('entry-point orderings (nextSection)', () => {
  it('services-first: services → artist → time', () => {
    let s = initialHubState();
    s = toggleService(s, salon, 's1');
    expect(s.entryPoint).toBe('services');
    expect(nextSection(s, true)).toBe('artist');
    s = chooseArtist(s, salon, null);
    expect(nextSection(s, true)).toBe('time');
  });

  it('artist-first: artist → services → time', () => {
    let s = initialHubState();
    s = chooseArtist(s, salon, 'a1');
    expect(s.entryPoint).toBe('artist');
    expect(nextSection(s, true)).toBe('services');
    s = toggleService(s, salon, 's1');
    expect(s.entryPoint).toBe('artist'); // fixed by the FIRST interaction
    expect(nextSection(s, true)).toBe('time');
  });

  it('time-first: time → services → artist', () => {
    let s = initialHubState();
    s = pickSlot(s, '2026-12-01T09:00:00.000Z');
    expect(s.entryPoint).toBe('time');
    expect(nextSection(s, true)).toBe('services');
    s = toggleService(s, salon, 's1');
    expect(nextSection(s, true)).toBe('artist');
  });

  it('a dropped specialist opens « Spécialiste », whatever the entry point (A5w review #3)', () => {
    // Time first, no slot yet: the hub would stay on « Date et heure », and the
    // line that says who was dropped lives in the « Spécialiste » card.
    const s = { ...initialHubState(), entryPoint: 'time' as const, droppedArtistId: 'a2' };
    expect(nextSection(s, true)).toBe('artist');
    // The control: without the drop, the same state stays on the time.
    expect(nextSection({ ...s, droppedArtistId: null }, true)).toBe('time');
  });
  it('no artists in the salon → the artist stop is skipped', () => {
    let s = initialHubState();
    s = toggleService(s, salon, 's1');
    expect(nextSection(s, false)).toBe('time');
  });

  it('advance() moves the active section along the ordering', () => {
    let s = toggleService(initialHubState(), salon, 's1');
    s = advance(s, true);
    expect(s.activeSection).toBe('artist');
  });
});

describe('constraint graph', () => {
  it('capability: restricted selection → only listed artists can do it', () => {
    expect(artistCanDoServices(salon, 'a1', ['s2'])).toBe(true);
    expect(artistCanDoServices(salon, 'a2', ['s2'])).toBe(false);
    // A selection containing an unrestricted service is open to all.
    expect(artistCanDoServices(salon, 'a2', ['s1', 's2'])).toBe(true);
    expect(artistCanDoServices(salon, 'a2', [])).toBe(true);
  });

  it('toggling to an incompatible selection drops the chosen artist', () => {
    let s = chooseArtist(initialHubState(), salon, 'a2');
    expect(s.artistChosen).toBe(true);
    s = toggleService(s, salon, 's2'); // Binta can't do the soin
    expect(s.artistId).toBeNull();
    expect(s.artistChosen).toBe(false); // force a re-pick
  });

  it('choosing an incompatible artist is a no-op', () => {
    const s = toggleService(initialHubState(), salon, 's2');
    expect(chooseArtist(s, salon, 'a2')).toBe(s);
  });

  it('the chosen slot is KEPT on selection change (component re-validates)', () => {
    let s = pickSlot(initialHubState(), '2026-12-01T09:00:00.000Z');
    s = toggleService(s, salon, 's1');
    expect(s.slot).toBe('2026-12-01T09:00:00.000Z');
    expect(clearSlot(s).slot).toBeNull(); // the silent invalidation path
  });

  it('artist-first + services + no time → earliest auto-pick fires', () => {
    let s = chooseArtist(initialHubState(), salon, 'a1');
    expect(shouldAutoPickEarliest(s)).toBe(false); // no services yet
    s = toggleService(s, salon, 's1');
    expect(shouldAutoPickEarliest(s)).toBe(true);
    s = autoPickSlot(s, '2026-12-03T10:30:00.000Z');
    expect(s.slot).toBe('2026-12-03T10:30:00.000Z');
    expect(s.date).toBe('2026-12-03'); // calendar follows the pick
    expect(s.autoPicked).toBe(true);
    expect(shouldAutoPickEarliest(s)).toBe(false);
  });

  it('services-first entry never auto-picks', () => {
    let s = toggleService(initialHubState(), salon, 's1');
    s = chooseArtist(s, salon, 'a1');
    expect(shouldAutoPickEarliest(s)).toBe(false);
  });
});

describe('length variants', () => {
  it('selection with variants gets the default (moyen)', () => {
    const s = toggleService(initialHubState(), salon, 's1');
    expect(s.lengthVariant).toBe('moyen');
    expect(bookingHasVariants(selectedServices(salon, s.serviceIds))).toBe(true);
    expect(availableLengthVariants(selectedServices(salon, s.serviceIds)))
      .toEqual(['court', 'moyen', 'long']);
  });

  it('variant drives the total duration; non-variant services keep defaults', () => {
    expect(totalDuration(salon, ['s1'], 'court')).toBe(90);
    expect(totalDuration(salon, ['s1'], 'long')).toBe(180);
    expect(totalDuration(salon, ['s1', 's2'], 'long')).toBe(180 + 30);
    expect(totalDuration(salon, ['s2'], 'long')).toBe(30);
  });

  it('deselecting the variant services clears the variant', () => {
    let s = toggleService(initialHubState(), salon, 's1');
    s = toggleService(s, salon, 's1');
    expect(s.lengthVariant).toBeNull();
    expect(defaultLengthVariant([])).toBeNull();
  });

  it('slot fetches use the 30-min time-first default before services', () => {
    const s = initialHubState();
    expect(slotFetchDuration(salon, s)).toBe(30);
    expect(slotFetchDuration(salon, toggleService(s, salon, 's1'))).toBe(120);
  });
});

describe('confirm gate + totals', () => {
  it('needs services AND a time; the stylist stays optional', () => {
    let s = toggleService(initialHubState(), salon, 's1');
    expect(canConfirm(s)).toBe(false);
    s = pickSlot(s, '2026-12-01T09:00:00.000Z');
    expect(canConfirm(s)).toBe(true);
    expect(s.artistChosen).toBe(false);
  });

  it('price range + estimated deposit unchanged from the wizard', () => {
    expect(priceTotal(salon, ['s1'])).toEqual({ min: 15000, max: 25000 });
    expect(estimatedDeposit(salon, ['s1'])).toBe(0); // depositRequired: false
  });
});

describe('rebook prefill', () => {
  it('sanitizes stale ids against the live catalogue', () => {
    const clean = sanitizeRebookSelection(salon, ['s1', 'gone'], 'nobody');
    expect(clean).toEqual({
      serviceIds: ['s1'],
      artistId: null,
      droppedArtistId: null,
    });
  });

  it('prefilled state lands on the time section, artist chosen', () => {
    const s = initialHubState({ serviceIds: ['s1'], artistId: 'a1' });
    expect(s.activeSection).toBe('time');
    expect(s.artistChosen).toBe(true);
    expect(s.entryPoint).toBeNull(); // orderings stay default until a real pick
  });

  it('setDate keeps the chosen slot for re-validation semantics', () => {
    let s = pickSlot(initialHubState(), '2026-12-01T09:00:00.000Z');
    s = setDate(s, '2026-12-02');
    expect(s.date).toBe('2026-12-02');
    expect(s.slot).toBe('2026-12-01T09:00:00.000Z');
  });
});

/// A5w (docs/design/salon-team-and-reviews.md §2.4): a specialist chosen
/// first limits the services and says so; a team row's specialist is
/// « specialist first »; a drop is never silent. Awa does « Soin visage »
/// alone; « Tresses » is everyone's.
describe('a specialist chosen first (A5w)', () => {
  it("a team row's specialist alone is « specialist first »", () => {
    const s = initialHubState({ artistId: 'a2' });
    expect(s.entryPoint).toBe('artist');
    expect(s.artistChosen).toBe(true);
    // With services too (a rebook) the entry point is left to the person.
    expect(
      initialHubState({ artistId: 'a1', serviceIds: ['s1'] }).entryPoint,
    ).toBeNull();
  });

  it('dims what the chosen specialist does not do — never a ticked service', () => {
    const s = initialHubState({ artistId: 'a2' });
    expect(serviceBlockedBy(s, salon, 's2')).toBe('a2');
    expect(serviceBlockedBy(s, salon, 's1')).toBeNull();
    // « Pas de préférence »: nothing dimmed.
    const none = chooseArtist(initialHubState(), salon, null);
    expect(serviceBlockedBy(none, salon, 's2')).toBeNull();
    // A ticked service stays tickable, even if the specialist cannot do it
    // any more (the salon changed under the selection).
    const ticked = {
      ...initialHubState({ artistId: 'a2' }),
      serviceIds: ['s2'],
    };
    expect(serviceBlockedBy(ticked, salon, 's2')).toBeNull();
  });

  it('a toggle that drops the specialist remembers them; the next forgets', () => {
    const tous: Provider = {
      ...salon,
      services: [
        ...salon.services!,
        { ...salon.services![1], id: 's3', name: 'Tous', artistIds: [] },
      ],
    };
    // « Tous » (anyone) beside « Soin visage » (Awa only) accepts Binta: the
    // rule's leniency (§13). Unticking « Tous » drops her.
    let s = toggleService(initialHubState(), tous, 's3');
    s = toggleService(s, tous, 's2');
    s = chooseArtist(s, tous, 'a2');
    expect(s.artistId).toBe('a2');
    s = toggleService(s, tous, 's3');
    expect(s.artistId).toBeNull();
    expect(s.droppedArtistId).toBe('a2');
    s = toggleService(s, tous, 's3');
    expect(s.droppedArtistId).toBeNull();
  });

  it('a rebook whose specialist no longer does it: dropped, the card opens', () => {
    const clean = sanitizeRebookSelection(salon, ['s2'], 'a2');
    expect(clean).toEqual({
      serviceIds: ['s2'],
      artistId: null,
      droppedArtistId: 'a2',
    });
    const s = initialHubState(clean);
    expect(s.activeSection).toBe('artist');
    expect(s.droppedArtistId).toBe('a2');
    expect(chooseArtist(s, salon, 'a1').droppedArtistId).toBeNull();
  });

  it('active services only, in the prefill and the team rule', () => {
    const off: Provider = {
      ...salon,
      services: [salon.services![0], { ...salon.services![1], active: false }],
    };
    expect(activeServices(off).map((x) => x.id)).toEqual(['s1']);
    expect(sanitizeRebookSelection(off, ['s1', 's2'], null).serviceIds).toEqual([
      's1',
    ]);
    const awaOnly: Provider = {
      ...salon,
      services: [{ ...salon.services![1], artistIds: ['a1'] }],
    };
    expect(artistDoesAnyService(awaOnly, 'a1')).toBe(true);
    expect(artistDoesAnyService(awaOnly, 'a2')).toBe(false);
    expect(
      artistDoesAnyService(
        { ...awaOnly, services: [{ ...awaOnly.services![0], active: false }] },
        'a1',
      ),
    ).toBe(false);
  });
});

