// Minimal stub of the Myweli API for hermetic web e2e — the Next server fetches
// it server-side, so this replaces the dart_frog backend (no DB/network needed).
// Started by playwright.config.ts; serves one provider + the sitemap feed.
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';

import { inspectJpeg } from './_jpeg.mjs';
import {
  LAST_MONTH,
  materialiseDates,
  stubDayKey,
  TODAY,
  TOMORROW,
  YESTERDAY,
} from './stub-clock.mjs';

const port = Number(process.env.STUB_PORT ?? 8787);

/// Every form a salon card can take, for the reads below only, so Lighthouse and every
/// other spec keep the single card (docs/design/web-swiss-cards.md §8). F7 is unnamed
/// and F9 has no commune and no price. F5's photo is `absent.jpg`, which
/// `routeNextImages` answers with a 404.
const CARD_FIXTURES = JSON.parse(
  readFileSync(new URL('./card-fixtures.json', import.meta.url), 'utf8'),
);

/// A4w (docs/design/consumer-search.md §3.3): thirty salons for `/recherche?q=nombreux`, read
/// 24 a page — « Afficher plus de salons » and the count from `total`. No photo: thirty cards'
/// worth of `cdn.stub` would only slow the page.
const nombreux = () =>
  Array.from({ length: 30 }, (_, i) => {
    const n = String(i + 1).padStart(2, '0');
    return {
      ...provider,
      id: `n${n}`,
      slug: `salon-nombreux-${n}`,
      name: `Salon Nombreux ${n}`,
      imageUrls: [],
      latitude: 5.3 + i * 0.002,
      longitude: -4.0 + i * 0.002,
    };
  });

const provider = {
  id: 'p1',
  slug: 'beaute-divine',
  name: 'Beauté Divine',
  description: 'Salon de coiffure à Cocody.',
  address: 'Rue des Jardins, Cocody',
  city: 'Abidjan',
  commune: 'Cocody',
  // Multi-pays MP1 salon market fields (server-derived from the area).
  areaId: 'cocody',
  citySlug: 'abidjan',
  countryCode: 'CI',
  timezone: 'Africa/Abidjan',
  currency: 'XOF',
  latitude: 5.35,
  longitude: -3.99,
  imageUrls: ['https://cdn.stub/p1.jpg', 'https://cdn.stub/p2.jpg'],
  // TWO pairs: the thumbnail strip renders only above one, and an e2e that
  // never sees it certifies nothing (web-provider-before-after.md §5).
  beforeAfters: [
    { before: 'https://cdn.stub/b1.jpg', after: 'https://cdn.stub/a1.jpg', caption: 'Belle transformation' },
    { before: 'https://cdn.stub/b2.jpg', after: 'https://cdn.stub/a2.jpg' },
  ],
  rating: 4.8,
  reviewCount: 2,
  phoneNumber: '+2250700000000',
  whatsapp: '+2250700000000',
  category: 'salon',
  verified: true,
  depositRequired: false,
  depositPercentage: 0,
  cancellationWindowHours: 24,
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
      // K2: restricted to Awa — exercises the capability dim/drop rules.
      id: 's2',
      name: 'Soin visage',
      description: '',
      price: 5000,
      durationMinutes: 30,
      artistIds: ['a1'],
      providerId: 'p1',
      active: true,
    },
  ],
  artists: [
    { id: 'a1', name: 'Awa', specialization: 'Tresses', providerId: 'p1' },
    { id: 'a2', name: 'Binta', specialization: 'Coiffure', providerId: 'p1' },
  ],
  availability: {
    providerId: 'p1',
    // The REAL wire shape — bare '09:00' here is exactly the fixture
    // blindness that let Hours.tsx render raw ISO strings for weeks: the
    // stub looked correct while production did not.
    weeklySchedule: {
      '0': [
        {
          startTime: '2024-01-01T09:00:00.000Z',
          endTime: '2024-01-01T18:00:00.000Z',
          isAvailable: true,
        },
      ],
    },
    blockedDates: [],
    bufferMinutes: 0,
  },
  reviews: [
    {
      id: 'r1',
      providerId: 'p1',
      userId: 'u1',
      userName: 'Awa',
      photoUrls: ['https://cdn.stub/review/u1/seed.jpg'],
      rating: 5,
      text: 'Service impeccable.',
      createdAt: '2026-06-01T10:00:00.000Z',
    },
  ],
};

// Web KYC (web-pro-kyc.md) — mutable status + submitted docs.
const kycState = { status: 'pending', documents: [], rejectionReason: null };

// A salon page with a cover, a logo over it and a gallery, all three on one page, so a test
// can see that a place set on the cover did not reach the other two. Its own slug, so
// `beaute-divine`'s page stays as every other spec has it: a logo there changes that page's
// bytes and no test's result (web-swiss-cards.md §8). In the sitemap because `dynamicParams`
// is false: a slug that is not listed answers a 404.
const LOGO_SALON = {
  ...JSON.parse(JSON.stringify(provider)),
  slug: 'salon-au-logo',
  logoUrl: 'https://cdn.stub/p1-logo.png',
};

// A5w (docs/design/salon-team-and-reviews.md §2.7): a salon with SEVEN people and 25
// reviews, so « Équipe » folds and « Afficher plus d’avis » has pages. Its own slug,
// for the same reason as the logo salon: every other spec's page stays as it is.
// - « Tresses » is everyone's but Grace's; « Soin visage » is Awa's alone; Grace
//   (a7) does no service, so her row has no « Réserver ».
// - Its read embeds the ten newest reviews, page 1 at size 10, as the server does.
// - `POST /__stub/avis {mode}` makes its later pages fail (`fail`), answer the
//   first page again (`repeat`: nothing new), or its list answer 404 (`gone`);
//   `ok` puts them back.
const TEAM_NAMES = ['Awa', 'Binta', 'Chantal', 'Djeneba', 'Esther', 'Fanta', 'Grace'];
const TEAM_REVIEWS = Array.from({ length: 25 }, (_, i) => ({
  id: `re${String(i + 1).padStart(2, '0')}`,
  providerId: 'p-equipe',
  userId: `ue${i + 1}`,
  userName: `Cliente ${i + 1}`,
  rating: i < 15 ? 5 : i < 20 ? 4 : 2,
  text: `Avis numéro ${i + 1}.`,
  verified: true,
  artistId: i % 2 === 0 ? 'a1' : 'a2',
  artistName: i % 2 === 0 ? 'Awa' : 'Binta',
  createdAt: new Date(Date.UTC(2026, 5, 30) - i * 86_400_000).toISOString(),
}));
const TEAM_SALON = {
  ...JSON.parse(JSON.stringify(provider)),
  id: 'p-equipe',
  slug: 'equipe-et-avis',
  name: 'Équipe et Avis',
  // (15 × 5 + 5 × 4 + 5 × 2) / 25 = 4.2
  rating: 4.2,
  reviewCount: TEAM_REVIEWS.length,
  artists: TEAM_NAMES.map((name, i) => ({
    id: `a${i + 1}`,
    name,
    specialization: 'Coiffeuse',
    providerId: 'p-equipe',
    ...(i === 0 ? { rating: 4.8, reviewCount: 13 } : {}),
  })),
  services: [
    {
      id: 's1',
      name: 'Tresses',
      description: '',
      price: 15000,
      durationMinutes: 120,
      providerId: 'p-equipe',
      artistIds: ['a1', 'a2', 'a3', 'a4', 'a5', 'a6'],
      active: true,
    },
    {
      id: 's2',
      name: 'Soin visage',
      description: '',
      price: 5000,
      durationMinutes: 30,
      providerId: 'p-equipe',
      artistIds: ['a1'],
      active: true,
    },
  ],
  reviews: TEAM_REVIEWS.slice(0, 10),
};
let avisMode = 'ok';

// B18 (docs/design/web-salon-page-live-fallback.md §8.1): a salon validated AFTER
// the last build. Public by slug, NOT in `/sitemap/providers`, so the build does
// not prerender it: before the live fallback its page was the 404 while search
// listed it. In search only for `q=juste`, so the home page and every other
// spec's `/recherche` stay as they are.
/// `GET /providers/by-slug/{slug}` reads, per slug (`/__stub/by-slug-calls`).
const bySlugCalls = new Map();

const JUSTE_VALIDE = {
  ...JSON.parse(JSON.stringify(provider)),
  id: 'p-juste',
  slug: 'salon-juste-valide',
  name: 'Salon Juste Validé',
};

// K2: a deposit-required salon for the pay-later proof-upload journey.
const depositProvider = {
  ...JSON.parse(JSON.stringify(provider)),
  id: 'p2',
  slug: 'institut-acompte',
  name: 'Institut Acompte',
  depositRequired: true,
  depositPercentage: 0.5,
  depositMobileMoneyOperator: 'Orange Money',
  depositMobileMoneyNumber: '+2250701020304',
};

function json(res, status, body) {
  res.writeHead(status, { 'content-type': 'application/json' });
  // Dates are materialised HERE, at the instant of the response, rather than
  // frozen when this module loaded — see tests/e2e/stub-clock.mjs for the
  // midnight rollover that shape used to cause.
  res.end(materialiseDates(JSON.stringify(body)));
}

// Multi-pays MP1 — the public locality tree (GET /localities, T56). CI
// mirrors the backend seed (order included — the home directory shows the
// first city's first areas); GA backs the Libreville/XAF fixtures (hint
// label, operator catalogs, p3).
const AREA = (id, name, lat, lng) => ({
  id,
  slug: id,
  name,
  labelKind: 'commune',
  lat,
  lng,
});
const LOCALITIES = {
  countries: [
    {
      code: 'CI',
      name: "Côte d'Ivoire",
      currency: 'XOF',
      phonePrefix: '+225',
      operators: [
        { id: 'wave', label: 'Wave', deepLinkKind: 'wave' },
        { id: 'orangeMoney', label: 'Orange Money', deepLinkKind: null },
        { id: 'mtnMoMo', label: 'MTN MoMo', deepLinkKind: null },
        { id: 'moov', label: 'Moov Money', deepLinkKind: null },
      ],
      cities: [
        {
          id: 'abidjan',
          slug: 'abidjan',
          name: 'Abidjan',
          timezone: 'Africa/Abidjan',
          lat: 5.336,
          lng: -4.026,
          areas: [
            AREA('cocody', 'Cocody', 5.36, -4.0083),
            AREA('marcory', 'Marcory', 5.28, -4.05),
            AREA('plateau', 'Plateau', 5.32, -4.03),
            AREA('yopougon', 'Yopougon', 5.32, -4.08),
            AREA('treichville', 'Treichville', 5.293, -4.01),
            AREA('adjame', 'Adjamé', 5.366, -4.025),
            AREA('abobo', 'Abobo', 5.42, -4.02),
            AREA('koumassi', 'Koumassi', 5.29, -3.945),
            AREA('port-bouet', 'Port-Bouët', 5.255, -3.926),
            AREA('attecoube', 'Attécoubé', 5.34, -4.035),
            AREA('bingerville', 'Bingerville', 5.355, -3.89),
          ],
        },
      ],
    },
    {
      code: 'GA',
      name: 'Gabon',
      currency: 'XAF',
      phonePrefix: '+241',
      operators: [
        { id: 'airtelMoney', label: 'Airtel Money', deepLinkKind: null },
        { id: 'moovMoneyGa', label: 'Moov Money', deepLinkKind: null },
      ],
      cities: [
        {
          id: 'libreville',
          slug: 'libreville',
          name: 'Libreville',
          timezone: 'Africa/Libreville',
          lat: 0.4162,
          lng: 9.4673,
          areas: [
            AREA('glass', 'Glass', 0.3901, 9.4544),
            AREA('akanda', 'Akanda', 0.5167, 9.4833),
          ],
        },
      ],
    },
  ],
};

// Dated "today" as a TOKEN, resolved by json() when the response is written —
// NOT frozen here at module load, which is what made the suite fail on any run
// spanning midnight UTC. tests/e2e/stub-clock.mjs has the full account.
const todayAt9 = `${TODAY}T09:00:00.000Z`;
// Consumer bookings sit TOMORROW so future-only actions (« Reporter ») show.
const tomorrowAt9 = `${TOMORROW}T09:00:00.000Z`;

// A1w (docs/design/web-account-bookings-truth.md §8): three PAST consumer
// bookings at p1, so « Passés » holds what the client rule moves there — a
// booking the salon never confirmed (appt6, yesterday), an absence (appt7) and
// a completed visit (appt8), the last two 35 days back. Every other consumer
// booking stays TOMORROW. Their status is fixed, like appt2's and appt3's.
const CONSUMER_PAST = {
  appt6: { appointmentDate: `${YESTERDAY}T09:00:00.000Z`, status: 'pending' },
  appt7: { appointmentDate: `${LAST_MONTH}T10:00:00.000Z`, status: 'noShow' },
  appt8: { appointmentDate: `${LAST_MONTH}T09:00:00.000Z`, status: 'completed' },
  // A2w: a pending booking whose deposit is still to send, TOMORROW — served
  // by the detail route only (it is in no list), for the proof form, its
  // « Payer avec Wave » link (Wave handle below) and « Reporter » stepping back.
  appt9: { appointmentDate: tomorrowAt9, status: 'pending' },
  // B12.15 (docs/design/deposit-proof-late-or-not-due.md): appt9's twins,
  // whose proof this stub REFUSES for good — appt11 because the booking's time
  // has come, appt12 because it no longer waits. Both stay served unchanged
  // (pending, TOMORROW): what the page shows after reading the booking again
  // is the refusal it kept, never something the booking says. Detail route
  // only, like appt9, and stateless: a second run meets the same bookings.
  appt11: { appointmentDate: tomorrowAt9, status: 'pending' },
  appt12: { appointmentDate: tomorrowAt9, status: 'pending' },
};

/// The bookings with a deposit still to send (no proof), paid by Wave.
const DEPOSIT_TO_SEND = new Set(['appt9', 'appt11', 'appt12']);
/// What the stub answers their proof with, when it refuses it.
const DEPOSIT_REFUSED = { appt11: 'appointment_passed', appt12: 'invalid_state' };

// Consumer side (M5/M6) — appt1; cancel is stateful.
const cancelled = new Set();

// Auth-overhaul consumer identity (email login; phone = contact attribute).
const stubUser = {
  id: 'u1',
  name: 'Awa',
  email: 'awa@example.com',
  authProvider: 'email',
  phoneNumber: '+2250700000000',
  phoneVerified: false,
};
// Notifications (parity 5.1/5.2): n1 starts unread; prefs default all-true.
const notifRead = new Set(['n2']);
// `emailAlerts`: the salon's « Alertes par e-mail » (salon-email-alerts.md).
const notifPrefs = { reminders: true, marketing: true, push: true, emailAlerts: true };
const NOTIFS = [
  {
    id: 'n1',
    type: 'bookingConfirmed',
    title: 'Rendez-vous confirmé',
    body: 'Beauté Divine a confirmé votre rendez-vous.',
    createdAt: todayAt9,
    route: '/bookings',
  },
  {
    id: 'n2',
    type: 'general',
    title: 'Bienvenue sur MyWeli',
    body: 'Réservez vos soins en quelques clics.',
    createdAt: '2026-06-01T10:00:00.000Z',
    route: null,
  },
];

// The salon's feed (web-pro-notifications.md): what SalonNotifier writes — a
// new booking for the stub's pending pro appointment, a client reschedule,
// one already read. Served to a PRO session; a consumer keeps NOTIFS.
const PRO_NOTIFS = [
  {
    id: 'pn1',
    type: 'general',
    title: 'Nouvelle réservation',
    body: 'Nouvelle demande de réservation le 28/06/2026 à 14:30.',
    createdAt: todayAt9,
    route: '/pro/appointment/pappt1?salon=p1',
  },
  {
    id: 'pn2',
    type: 'reschedule',
    title: 'Réservation reportée',
    body: 'Le client a reporté le rendez-vous du 27/06/2026 à 10:00 au 28/06/2026 à 15:30.',
    createdAt: '2026-06-27T10:00:00.000Z',
    route: '/pro/appointment/pappt1?salon=p1',
  },
];

// Earnings ledger (parity 9.1): one transaction today, one at TODAY 23:30 —
// the salon-day boundary probe (timezone-salon-time.md §8: it must land in
// « Aujourd'hui » under the TZ-pinned harness; device-local bucketing used
// to drop it on non-UTC machines) — and one older.
const todayAt2330 = `${TODAY}T23:30:00.000Z`;
const EARN_TX = [
  { id: 't1', appointmentId: 'e1', amount: 15000, date: todayAt9, status: 'completed' },
  { id: 't3', appointmentId: 'e3', amount: 2000, date: todayAt2330, status: 'completed' },
  {
    id: 't2',
    appointmentId: 'e2',
    amount: 20000,
    date: '2026-06-05T14:00:00.000Z',
    status: 'completed',
  },
];

// A salon that STOPPED taking appointments (Decision C).
//
// Immutable and separate from `proProvider`, which the `PATCH /providers/{id}`
// handler mutates — the stub is shared across parallel specs (B10), so a
// fixture that could be written to would make one spec's assertions depend on
// another spec's order.
const stoppedSalon = Object.freeze({
  ...JSON.parse(JSON.stringify(provider)),
  id: 'p4',
  slug: 'salon-arrete',
  name: 'Salon Arrêté',
  status: 'suspended',
});

// The salon facts the SERVER now stamps on a consumer read
// (`withProviderFacts`). The stub carries them because the client no longer
// fetches them — an un-enriched fixture would silently blank every account
// assertion and read as the client being broken.
const salonFactsFor = (pid, artistId) => {
  const p = pid === 'p3' ? secondSalon : pid === 'p4' ? stoppedSalon : provider;
  return {
    artistName:
      (p.artists ?? []).find((x) => x.id === artistId)?.name ?? null,
    providerName: p.name,
    providerSlug: p.slug,
    providerStatus: p.status ?? 'active',
    providerPhone: p.phoneNumber ?? null,
    providerWhatsapp: p.whatsapp ?? null,
    providerAddress: p.address ?? null,
    // A2 (appointment-detail-complete.md §2.1), as the server sends them: the
    // place for every salon, a pair or two nulls; the cover only while live.
    providerLatitude:
      typeof p.latitude === 'number' && typeof p.longitude === 'number'
        ? p.latitude
        : null,
    providerLongitude:
      typeof p.latitude === 'number' && typeof p.longitude === 'number'
        ? p.longitude
        : null,
    providerCommune: p.commune ?? null,
    providerCity: p.city ?? null,
    providerPhotoUrl:
      (p.status ?? 'active') === 'active' ? (p.imageUrls?.[0] ?? null) : null,
    providerCountryCode: p.countryCode ?? null,
    providerTimezone: p.timezone ?? null,
    providerCurrency: p.currency ?? null,
    depositMobileMoneyOperator: p.depositMobileMoneyOperator ?? null,
    depositMobileMoneyNumber: p.depositMobileMoneyNumber ?? null,
    serviceNames: (p.services ?? []).map((x) => x.name),
    providerBookingHorizonDays: p.availability?.bookingHorizonDays ?? 365,
    providerMinimumNoticeMinutes: p.availability?.minimumNoticeMinutes ?? 60,
  };
};

const consumerAppt = (id) => ({
  id,
  userId: 'u1',
  // Multi-pays MP3: appt4 is the GABON booking (p3 — Libreville/XAF) with
  // the backend-stamped currency + provider market carriers; the account
  // surfaces must render its wall-clock at UTC+1 and « FCFA » from XAF.
  providerId: id === 'appt4' ? 'p3' : id === 'appt5' ? 'p4' : 'p1',
  ...(id === 'appt4'
    ? {
        currency: 'XAF',
        providerTimezone: 'Africa/Libreville',
        providerCurrency: 'XAF',
        providerCountryCode: 'GA',
      }
    : { currency: 'XOF' }),
  serviceIds: ['s1'],
  clientName: 'Awa',
  // P3: the chosen spécialiste (1.8) + the booking note (1.4).
  artistId: id === 'appt4' ? null : 'a1',
  notes: 'Cheveux fragiles',
  appointmentDate: CONSUMER_PAST[id]?.appointmentDate ?? tomorrowAt9,
  status:
    CONSUMER_PAST[id]?.status ??
    (id === 'appt2'
      ? 'completed'
      : id === 'appt3'
        ? 'pending'
        : cancelled.has(id)
          ? 'cancelled'
          : 'confirmed'),
  totalPrice: 15000,
  // appt3: pending WITH an attached proof (1.3 « Voir ma capture »).
  depositAmount: id === 'appt3' || DEPOSIT_TO_SEND.has(id) ? 5000 : 0,
  depositScreenshotUrl:
    id === 'appt3' ? 'https://cdn.stub/deposit/u1/proof.jpg' : null,
  balanceDue: id === 'appt3' || DEPOSIT_TO_SEND.has(id) ? 10000 : 15000,
  cancellationWindowHours: 24,
  ...salonFactsFor(
    id === 'appt4' ? 'p3' : id === 'appt5' ? 'p4' : 'p1',
    id === 'appt4' ? null : 'a1',
  ),
  // A2w: appt9's deposit is paid by Wave, so the proof form draws its
  // « Payer avec Wave » link for tap-targets to measure.
  ...(DEPOSIT_TO_SEND.has(id)
    ? { depositMobileMoneyOperator: 'wave', depositMobileMoneyNumber: '+2250700000000' }
    : {}),
  // A2w: a LIVE salon with a long name and address, and no photo and no
  // position — the « long salon name, long address » and « live salon with
  // neither » cells the spec names. Detail route only.
  ...(id === 'appt10'
    ? {
        // One word longer than a 320 px line at 200 % text: the case
        // `break-words` exists for. Every word of a merely long name fits.
        providerName: 'Institut Beautéinternationaleprestigeexcellence',
        providerAddress:
          'Boulevard Latrille, Résidence des Cocotiers, Immeuble Kalimantan, appartement douze',
        providerPhotoUrl: null,
        providerLatitude: null,
        providerLongitude: null,
        providerCommune: null,
        providerCity: null,
      }
    : {}),
});

// Pro side (M7) — pappt1, mutable status via the lifecycle endpoints. Kept
// separate from the consumer flow (split by token below) so parallel tests
// don't race on shared state.
const proStatus = {
  pappt1: 'pending',
  pj1: 'pending',
  pj2: 'pending',
  pstaff1: 'confirmed',
};
const PRO_TRANSITION = {
  accept: 'confirmed',
  reject: 'cancelled',
  complete: 'completed',
  'no-show': 'noShow',
};
// docs/design/salon-sees-booking-note.md: a note as a client may leave it,
// line breaks, blanks around it, and one word wider than a 320 px line at
// 200 % text. On the two bookings the browser tests open, and on no other.
const NOTED = new Set(['pappt1', 'pj2']);
const CLIENT_NOTE =
  '  Allergie à l’ammoniaque.\nCheveux fragiles, merci de ne pas tirer.\n' +
  'Anticonstitutionnellementdécoloréetresséedéfrisée\n';
// docs/design/pro-booking-names-services.md: the same two bookings also hold a
// service the salon deleted since. Its name was kept with the booking, and one
// of its words is wider than a 320 px card at 200 % text.
const GONE_SERVICE = { serviceId: 'svc_17342_9', name: 'Photorajeunissement du visage' };
const proAppt = (id) => ({
  id,
  userId: 'u2',
  notes: NOTED.has(id) ? CLIENT_NOTE : null,
  providerId: 'p1',
  serviceIds: NOTED.has(id) ? ['s1', GONE_SERVICE.serviceId] : ['s1'],
  serviceLines: [
    { serviceId: 's1', name: 'Tresses' },
    ...(NOTED.has(id) ? [GONE_SERVICE] : []),
  ].map((l) => ({ ...l, price: 7500, durationMinutes: 30 })),
  clientName: 'Koffi',
  appointmentDate: todayAt9,
  status: proStatus[id] ?? 'pending',
  totalPrice: 15000,
  depositAmount: 0,
  balanceDue: 15000,
  cancellationWindowHours: 24,
  depositScreenshotUrl: null,
  // Module clients C1: provider-view enrichment (badge + card link).
  salonClientId: 'sc1',
  clientNoShowCount: 2,
  // Journal J1: column, duration, in-day arrival. pstaff1 (team access
  // R5b) is PERMANENTLY the member's own row (artist-a / Awa).
  artistId: id === 'pstaff1' || proArrived[id] ? 'artist-a' : null,
  durationMinutes: 60,
  arrivedAt: proArrived[id] || null,
});
const proArrived = {};

// Module clients C1b — the salon client base (mutable for add/notes/tags).
const salonClients = [
  {
    id: 'sc1',
    displayName: 'Koffi',
    phone: '+2250700000001',
    tags: ['VIP'],
    lastVisitAt: todayAt9,
    linked: true,
    createdAt: todayAt9,
    visits: 3,
    noShows: 2,
  },
  {
    id: 'sc2',
    displayName: 'Aminata',
    phone: '+2250700000002',
    tags: [],
    lastVisitAt: null,
    linked: false,
    createdAt: todayAt9,
    visits: 0,
    noShows: 0,
  },
];
const clientNotes = { sc1: [], sc2: [] };
let clientSeq = 3;

// A card's tag set as the backend keeps it (ClientsService._cleanTags):
// trimmed, de-duplicated; null when one is empty or longer than 24, or when
// there are more than 10.
function cleanClientTags(tags) {
  const cleaned = [];
  for (const raw of tags) {
    const t = raw.trim();
    if (t.length === 0 || t.length > 24) return null;
    if (!cleaned.includes(t)) cleaned.push(t);
  }
  return cleaned.length > 10 ? null : cleaned;
}

// The salon's MANUAL appointments that carry a number — what a guest card's
// history is made of (the backend's `_visitsOf`: `userId == 'manual'` and
// `clientPhone` = the card's). Filled by the manual-booking POST; re-keyed by
// a guest card's phone change (docs/design/phone-leftovers.md §8).
const manualAppts = [];
let manualSeq = 1;

// The API's phone rule (backend/lib/src/validators.dart `isValidPhoneNumber`):
// the E.164 floor, and a market's exact national length after its calling code
// (backend/lib/src/localities/phone_numbering.dart — Côte d'Ivoire: 10).
const NATIONAL_LENGTHS = { 225: 10 };
function isValidPhoneNumber(value) {
  const v = String(value).trim();
  if (!/^\+[1-9]\d{7,14}$/.test(v)) return false;
  for (const [code, length] of Object.entries(NATIONAL_LENGTHS)) {
    if (v.startsWith(`+${code}`)) return v.length - 1 - code.length === length;
  }
  return true;
}
// The salon kinds the backend registers (SalonProvisioningService.businessTypes).
const BUSINESS_TYPES = new Set(['salon', 'barber', 'spa', 'nailSalon', 'massage', 'other']);
const isPro = (req) => (req.headers.authorization || '').includes('pro');

// --- team access R5b: per-role sessions -----------------------------------
// Member logins get role tokens; everything else (stub-pro-access, pro-access,
// the bridge session) stays OWNER-shaped so the pre-R5b e2e are untouched.
// NB: a refresh would rotate to the owner token (pro-access-2) — irrelevant
// here because a 403 never triggers the BFF refresh (401 only).
// ── « Revenus » analytics (R4) — the stub's calendar and fixed bookings ──────
const REVENUE_BOOKINGS = [
  // `pappt1` is the owner list's booking, so a ledger row opens a real page.
  { id: 'pappt1', artistId: 'a1', serviceId: 's1', channel: 'app', amount: 35000, ledger: 'completed', client: 'Fatou B.' },
  { id: 'rev-2', artistId: 'a2', serviceId: 's2', channel: 'salon', amount: 15000, ledger: 'completed', client: 'Mariam K.' },
  { id: 'rev-3', artistId: 'a1', serviceId: 's1', channel: 'web', amount: 15000, ledger: 'toClose', client: 'Aïcha T.' },
];
const REVENUE_ARTISTS = { a1: 'Awa', a2: 'Binta' };
const REVENUE_SERVICES = { s1: 'Tresses', s2: 'Soin visage' };
const DAY_MS = 86_400_000;
// Day keys through the stub's clock seam (stub-clock.test.ts pins it).
const dayKey = (ms) => stubDayKey(new Date(ms));
const dayMs = (key) => Date.parse(`${key}T00:00:00.000Z`);

/// §3.5 on the harness's UTC clock: the period around `date` (or today).
function revenuePeriod(q) {
  const today = stubDayKey();
  const kind = q.get('period');
  if (kind === 'custom') {
    const from = q.get('from');
    const to = q.get('to');
    if (!from || !to || to < from) return null;
    return { kind, from, to, today };
  }
  const date = q.get('date') ?? today;
  const ms = dayMs(date);
  if (Number.isNaN(ms)) return null;
  const d = new Date(ms);
  if (kind === 'day') return { kind, from: date, to: date, today };
  if (kind === 'week') {
    const monday = ms - ((d.getUTCDay() + 6) % 7) * DAY_MS;
    return { kind, from: dayKey(monday), to: dayKey(monday + 6 * DAY_MS), today };
  }
  if (kind === 'month') {
    const y = d.getUTCFullYear();
    const m = d.getUTCMonth();
    return { kind, from: dayKey(Date.UTC(y, m, 1)), to: dayKey(Date.UTC(y, m + 1, 0)), today };
  }
  if (kind === 'year') {
    const y = d.getUTCFullYear();
    return { kind, from: `${y}-01-01`, to: `${y}-12-31`, today };
  }
  return null;
}

function revenueLedgerRow(b) {
  return {
    appointmentId: b.id,
    appointmentDate: `${TODAY}T09:00:00.000Z`,
    status: b.ledger === 'completed' ? 'completed' : 'confirmed',
    amount: b.amount,
    totalPrice: b.amount,
    currency: 'XOF',
    clientDisplayName: b.client,
    serviceNames: [REVENUE_SERVICES[b.serviceId]],
    artistLabel: REVENUE_ARTISTS[b.artistId],
    artistState: 'active',
    channel: b.channel,
    estimated: false,
  };
}

function revenueAnswer(period, compare, filters, rows) {
  const days = Math.round((dayMs(period.to) - dayMs(period.from)) / DAY_MS) + 1;
  const done = rows.filter((b) => b.ledger === 'completed');
  const amount = done.reduce((s, b) => s + b.amount, 0);
  const figures = (completed) => ({
    completedAmount: completed.reduce((s, b) => s + b.amount, 0),
    completedCount: completed.length,
    averageTicket: completed.length ? Math.round(completed.reduce((s, b) => s + b.amount, 0) / completed.length) : null,
    upcomingAmount: 0,
    upcomingCount: 0,
    pendingAmount: 0,
    pendingCount: 0,
    toCloseAmount: rows.filter((b) => b.ledger === 'toClose').reduce((s, b) => s + b.amount, 0),
    toCloseCount: rows.filter((b) => b.ledger === 'toClose').length,
    noShowAmount: 0,
    noShowCount: 0,
    noShowRate: completed.length ? 0 : null,
    cancelledAmount: 0,
    cancelledCount: 0,
    estimated: false,
  });
  const byKey = (key, label) => {
    const groups = new Map();
    for (const b of done) groups.set(b[key], [...(groups.get(b[key]) ?? []), b]);
    return [...groups.entries()]
      .map(([k, bs]) => {
        const total = bs.reduce((s, b) => s + b.amount, 0);
        return {
          key: k,
          label: label ? label[k] : null,
          state: 'active',
          share: amount ? total / amount : 0,
          current: { completedAmount: total, completedCount: bs.length, averageTicket: Math.round(total / bs.length) },
          previous: null,
          estimated: false,
        };
      })
      .sort((a, b) => b.current.completedAmount - a.current.completedAmount);
  };
  // One bucket per day (≤ 31 days), else per month; the completed amount on
  // the period's first day.
  const series = [];
  if (days <= 31) {
    for (let i = 0; i < days; i++) {
      const k = dayKey(dayMs(period.from) + i * DAY_MS);
      series.push({ start: k, end: k, completedAmount: i === 0 ? amount : 0, completedCount: i === 0 ? done.length : 0 });
    }
  } else {
    let cursor = dayMs(period.from);
    while (cursor <= dayMs(period.to)) {
      const d = new Date(cursor);
      const end = Math.min(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0), dayMs(period.to));
      series.push({
        start: dayKey(cursor),
        end: dayKey(end),
        completedAmount: series.length === 0 ? amount : 0,
        completedCount: series.length === 0 ? done.length : 0,
      });
      cursor = end + DAY_MS;
    }
  }
  const label = filters.artistId
    ? REVENUE_ARTISTS[filters.artistId] ?? null
    : filters.serviceId
      ? REVENUE_SERVICES[filters.serviceId] ?? null
      : null;
  return {
    period: period.kind,
    from: period.from,
    to: period.to,
    inProgress: period.from <= period.today && period.today <= period.to,
    timezone: 'Africa/Abidjan',
    asOf: new Date().toISOString(),
    bucket: days <= 31 ? 'day' : 'month',
    comparison:
      compare === 'none'
        ? { mode: 'none', from: null, to: null, likeForLike: false, cutoff: null }
        : {
            mode: compare,
            from: dayKey(dayMs(period.from) - days * DAY_MS),
            to: dayKey(dayMs(period.from) - DAY_MS),
            likeForLike: false,
            cutoff: null,
          },
    filters: {
      ...filters,
      label,
      state: filters.artistId || filters.serviceId || filters.channel ? 'active' : null,
    },
    everCompleted: true,
    groups: [
      {
        currency: 'XOF',
        current: figures(done),
        previous: figures([]),
        series,
        byArtist: filters.artistId ? [] : byKey('artistId', REVENUE_ARTISTS),
        byService: filters.serviceId ? [] : byKey('serviceId', REVENUE_SERVICES),
        byChannel: filters.channel ? [] : byKey('channel', null),
      },
    ],
  };
}

function roleOf(req) {
  const auth = req.headers.authorization || '';
  // The rejoin gate's former members: revoked until their invitation is
  // accepted, then the role it carried.
  const former = formerOf(req);
  if (former) return former.status === 'active' ? former.role : 'revoked';
  if (auth.includes('pro-manager-access')) return 'manager';
  if (auth.includes('pro-reception-access')) return 'reception';
  if (auth.includes('pro-staff-access')) return 'staff';
  if (auth.includes('pro-revoked-access')) return 'revoked';
  return 'owner';
}
// The backend preset matrix (capabilities.dart rolePresets), verbatim.
const ROLE_CAPS = {
  owner: [
    'availability.manage',
    'catalogue.manage',
    'clients.view',
    'deposit.manage',
    'finances.view',
    'journal.manage.all',
    'journal.manage.own',
    'journal.view.all',
    'journal.view.own',
    'members.manage',
    'profile.manage',
    'salon.publish',
    'subscription.manage',
  ],
  manager: [
    'availability.manage',
    'catalogue.manage',
    'clients.view',
    'journal.manage.all',
    'journal.manage.own',
    'journal.view.all',
    'journal.view.own',
    'profile.manage',
  ],
  reception: [
    'clients.view',
    'journal.manage.all',
    'journal.manage.own',
    'journal.view.all',
    'journal.view.own',
  ],
  staff: ['journal.manage.own', 'journal.view.own'],
};
// Login email → role (code 123456). revoked.staff logs in fine but every
// /me/provider probe 403s not_a_member — the revoked-mid-session journey.
const MEMBER_LOGINS = {
  'awa.manager@equipe.test': 'manager',
  'fatou.reception@equipe.test': 'reception',
  'sonia.staff@equipe.test': 'staff',
  'revoked.staff@equipe.test': 'revoked',
};
// docs/design/web-pro-truthful-failure.md §2.2 (B4.2): an owner whose ONE
// booking (pfresh, « Mariam ») is in BOTH its Journée and its list — the
// owner's own are not (pj1/pj2 vs pappt1). pro.spec accepts it in the
// Journée and reads « Liste ». Its own login and token, so no other spec sees
// it move while workers share this stub; each login re-arms it « En attente ».
const FRESH_LISTS_EMAIL = 'listes.fraiches@salon.test';
const isFreshLists = (req) =>
  (req.headers.authorization || '').includes('pro-fresh-lists');
const freshAppt = (date) => ({
  ...proAppt('pfresh'),
  clientName: 'Mariam',
  salonClientId: null,
  clientNoShowCount: 0,
  ...(date ? { appointmentDate: `${date}T10:00:00.000Z` } : {}),
});
const MEMBER_EMAILS = {
  owner: 'salon@example.com',
  manager: 'awa.manager@equipe.test',
  reception: 'fatou.reception@equipe.test',
  staff: 'sonia.staff@equipe.test',
  revoked: 'revoked.staff@equipe.test',
};

// --- the rejoin gate (docs/design/pro-rejoin-gate.md) ----------------------
// Three FORMER members of p1: revoked, then re-invited (#596), so their session
// is live but every /me/provider answers not_a_member until they accept.
// They are kept OUT of `teamMembers` on purpose: team.spec owns that roster,
// and an accept or a decline here must not move its seat count. Each login
// RE-ARMS its fixture (revoked + one pending invitation) — the same arc from
// the same state on every run, whatever ran before.
const FORMER_MEMBERS = new Map(
  [
    // Joins: re-invited as Collaborateur → lands on « votre planning ».
    { key: 'rejoint', email: 'ancien.rejoint@equipe.test', role: 'staff' },
    // Declines the only invitation → signed out onto the banner.
    { key: 'refus', email: 'ancien.refus@equipe.test', role: 'reception' },
    // Joins, for type-overflow.spec's toast (« Vous avez rejoint {salon} »
    // with a one-word name, web-dialogs-toast-doubled-text.md). Its own
    // fixture: a login re-arms it, and spec files run in parallel workers, so
    // sharing roles.spec's « rejoint » could revoke that test's membership
    // between its accept and its planning.
    { key: 'nomlong', email: 'ancien.nomlong@equipe.test', role: 'staff' },
  ].map((f) => [
    f.key,
    { ...f, status: 'revoked', invitationId: `inv-former-${f.key}` },
  ]),
);
function formerByEmail(email) {
  return [...FORMER_MEMBERS.values()].find((f) => f.email === email) ?? null;
}
function formerOf(req) {
  const m = /pro-former-([a-z]+)-access/.exec(req.headers.authorization || '');
  return m ? (FORMER_MEMBERS.get(m[1]) ?? null) : null;
}
/// The signed-in identity's address — what the server keys an invitee's own
/// invitations (and the T37 accept check) on.
function callerEmailOf(req) {
  return formerOf(req)?.email ?? MEMBER_EMAILS[roleOf(req)];
}

// Pro-side mutable salon (catalogue 7.3a) — its own copy so consumer reads of
// `provider` stay stable. /me/provider returns this.
const proProvider = JSON.parse(JSON.stringify(provider));
proProvider.imageUrls = [
  'https://cdn.stub/a.jpg',
  'https://cdn.stub/b.jpg',
  'https://cdn.stub/c.jpg',
];
proProvider.beforeAfters = [];
// Salon lifecycle (pro-salon-lifecycle.md): the pro salon starts as a
// complete DRAFT — the go-live e2e publishes it.
proProvider.status = 'draft';
proProvider.services.push({
  id: 's3',
  name: 'Manucure',
  description: '',
  price: 8000,
  durationMinutes: 45,
  providerId: 'p1',
  active: true,
});
let svcSeq = 1;
let artSeq = 1;
let imgSeq = 1;

// --- team access R6c: the multi-salon world --------------------------------
// The owner also owns a SECOND salon (draft, its own free SETUP state) so the
// « Mes salons » switcher is e2e-testable; created salons land in the same
// registry. Members belong to p1 only.
const secondSalon = JSON.parse(JSON.stringify(provider));
secondSalon.id = 'p3';
secondSalon.slug = 'institut-belle-vue';
secondSalon.name = 'Institut Belle Vue';
secondSalon.status = 'draft';
secondSalon.artists = [];
secondSalon.imageUrls = [];
// Multi-pays MP3: p3 is the GABON fixture — Libreville wall-clocks (UTC+1)
// and XAF money prove per-salon rendering (consumer arc via appt4's
// carriers; pro arc via the /me/provider carrier after a switch).
secondSalon.city = 'Libreville';
secondSalon.commune = 'Glass';
secondSalon.areaId = 'glass';
secondSalon.citySlug = 'libreville';
secondSalon.countryCode = 'GA';
secondSalon.timezone = 'Africa/Libreville';
secondSalon.currency = 'XAF';
let addedSalonSeq = 3;
// salonId → the pro-side salon document (p1 keeps the historical proProvider).
const ownedSalons = new Map([
  ['p1', proProvider],
  ['p3', secondSalon],
]);
function salonEntryOf(id, role) {
  const salon = ownedSalons.get(id) ?? (id === VALIDATION_SALON_ID ? validationSalon : undefined);
  return {
    salonId: id,
    salonName: salon.name,
    role,
    salonStatus: salon.status ?? 'active',
    verified: salon.verified === true,
    imageUrl: salon.imageUrls?.[0] ?? null,
    // B0.18: the B0.18 server always sends the key (null: never asked).
    ...validationKey(id, role),
  };
}

// --- B0.18: MyWeli validates a salon before it goes public -----------------
// docs/design/salon-go-live-approval.md §3, docs/design/web-salon-validation.md
// §7. This stub is a B0.18 server: `/me/provider`, `/me/salons` and the publish
// carry `validation`; the publish of a salon never validated is a REQUEST (202,
// no trial minted); `POST /__stub/validation` stands in for the admin.
//
// p1 and p3 (and created salons) start never asked (`null`). The refusal and
// approval journeys run on their OWN identity and salon (`pv1`, signed in as
// VALIDATION_EMAIL), so no other spec sees a salon refused or taken live under
// it while workers share this stub; p1's go-live only submits (pending), and
// the spec resets it after.
const VALIDATION_EMAIL = 'validation.salon@salon.test';
const VALIDATION_SALON_ID = 'pv1';
const isValidationOwner = (req) =>
  (req.headers.authorization || '').includes('pro-validation');
// Snapshotted at start: p1's document changes under other specs (photos and
// services come and go), and a reset must not inherit that.
const VALIDATION_SALON_SEED = (() => {
  const salon = JSON.parse(JSON.stringify(proProvider));
  salon.id = VALIDATION_SALON_ID;
  salon.slug = 'salon-en-validation';
  salon.name = 'Salon Validation';
  salon.status = 'draft';
  return JSON.stringify(salon);
})();
const freshValidationSalon = () => JSON.parse(VALIDATION_SALON_SEED);
let validationSalon = freshValidationSalon();
const FINAL_REFUSALS = new Set(['outside_ci', 'test_salon']);
/// salonId → its validation (`null`: never asked). A salon in `legacySalons`
/// answers as a server BEFORE B0.18: no key, and its publish goes live (200).
const salonValidations = new Map([
  ['p1', null],
  ['p3', null],
  [VALIDATION_SALON_ID, null],
]);
const legacySalons = new Set();
const offerIsLive = (o) =>
  Boolean(o) && (o.status === 'trial' || o.status === 'paid' || o.status === 'grace');
function salonDocOf(id) {
  if (id === VALIDATION_SALON_ID) return validationSalon;
  return ownedSalons.get(id) ?? proProvider;
}
/// The validation as the server shapes it per caller
/// (salon_validation_view.dart): `offerLive` and the note go to the owner
/// (`salon.publish`) only; `offerLive` only for a validated salon not active.
function validationViewOf(id, role) {
  const v = salonValidations.get(id) ?? null;
  if (v === null) return null;
  const owner = role === 'owner';
  const out = { state: v.state, wentLive: v.wentLive === true };
  if (v.submittedAt) out.submittedAt = v.submittedAt;
  if (v.decidedAt) out.decidedAt = v.decidedAt;
  if (owner && v.state === 'approved' && (salonDocOf(id).status ?? 'active') !== 'active') {
    out.offerLive = offerIsLive(salonOffers.get(id));
  }
  if (v.state === 'refused' && v.refusal) {
    out.refusal = {
      code: v.refusal.code,
      final: FINAL_REFUSALS.has(v.refusal.code),
      ...(owner && v.refusal.note ? { note: v.refusal.note } : {}),
    };
  }
  return out;
}
/// The `validation` key, or none for a salon answering as an older server.
function validationKey(id, role) {
  if (legacySalons.has(id)) return {};
  return { validation: validationViewOf(id, role) };
}

// --- team access R5a: the salon roster, offer & pending invitations --------
// The owner row is pinned & inert; the offer defaults to a LIVE trial so the
// 55 pre-team e2e (publish, abonnement) are untouched. There is no reset route
// and none is needed: this whole process is thrown away after every run
// (`playwright.config.ts` never reuses it). An earlier version of this comment
// described a `team-reset` DELETE that was never implemented — B10 found it by
// grep while diagnosing state that leaked between runs.
let memberSeq = 1;
function freshTeam() {
  return [
    {
      id: 'member-owner',
      providerId: 'p1',
      accountId: 'acc1',
      email: 'proprietaire@beaute-divine.test',
      role: 'owner',
      artistId: null,
      artistName: null,
      status: 'active',
      invitedAt: '2026-01-01T00:00:00.000Z',
      acceptedAt: '2026-01-01T00:00:00.000Z',
      revokedAt: null,
      expiresAt: null,
    },
  ];
}
const SEAT_CAP = { pro: 5, business: 15, reseau: 15 };
function liveOffer() {
  return {
    tier: 'pro',
    status: 'trial',
    trialEndsAt: '2026-10-12T00:00:00.000Z',
    paidUntil: null,
    graceEndsAt: '2026-10-19T00:00:00.000Z',
    unpublishedForBilling: false,
    seats: { cap: SEAT_CAP.pro, used: 1 },
  };
}
let teamMembers = freshTeam();
// R6c: offers are PER SALON (p1 keeps the historical live trial; p3 and
// created salons start in the free SETUP state with their own trial).
const salonOffers = new Map([['p1', liveOffer()]]);
const trialUsedIds = new Set(['p1']);
// The login-bridge fixture: an invited email that is NOT yet a member — a 202
// {invitations} login lands on the « Invitations » step.
const INVITED_EMAIL = 'invitee@equipe.test';
function seededInvitationFor() {
  return {
    id: 'inv-seed-1',
    providerId: 'p1',
    salonName: 'Beauté Divine',
    role: 'manager',
    roleLabel: 'Manager',
    expiresAt: '2099-01-01T00:00:00.000Z',
  };
}
// Kept live for the whole run so the login-bridge e2e is retry-safe (a
// hermetic stub never really "consumes" it).
const bridgeInvitationLive = true;

function seatsUsed() {
  return teamMembers.filter((m) => m.status !== 'revoked').length;
}
function syncSeats() {
  const p1Offer = salonOffers.get('p1');
  if (p1Offer) p1Offer.seats.used = seatsUsed();
}
const ROLE_LABELS = {
  owner: 'Propriétaire',
  manager: 'Manager',
  reception: 'Réception',
  staff: 'Collaborateur',
};
// The invitee's view of their own pending rows (module `access` R2b DTO).
// As on the server (postgres_membership_repository.dart): only the CALLER's
// address, and never an expired row. Before the rejoin gate this listed every
// pending row to every session — harmless while nothing acted on the list,
// wrong the moment a revoked session's answer decides gate vs sign-out.
function isLive(m) {
  return !m.expired && (!m.expiresAt || Date.parse(m.expiresAt) > Date.now());
}
function myInvitations(email) {
  if (!email) return [];
  const former = formerByEmail(email);
  const formerRows =
    former && former.status === 'invited'
      ? [
          {
            id: former.invitationId,
            providerId: 'p1',
            role: former.role,
            expiresAt: '2099-01-01T00:00:00.000Z',
          },
        ]
      : [];
  return [
    ...teamMembers.filter(
      (m) => m.status === 'invited' && m.email === email && isLive(m),
    ),
    ...formerRows,
  ].map((m) => ({
    id: m.id,
    providerId: m.providerId,
    salonName: proProvider.name,
    role: m.role,
    roleLabel: ROLE_LABELS[m.role],
    expiresAt: m.expiresAt,
  }));
}

function readBody(req) {
  return new Promise((resolve) => {
    let data = '';
    req.on('data', (c) => {
      data += c;
    });
    req.on('end', () => {
      try {
        resolve(JSON.parse(data || '{}'));
      } catch {
        resolve({});
      }
    });
  });
}

/// The body as the backend's routes read it: a JSON OBJECT, else `null` (the
/// route's 400 `invalid_body`) — where `readBody` would read nothing as `{}`.
function readJsonObject(req) {
  return new Promise((resolve) => {
    let data = '';
    req.on('data', (c) => {
      data += c;
    });
    req.on('end', () => {
      try {
        const v = JSON.parse(data);
        resolve(v !== null && typeof v === 'object' && !Array.isArray(v) ? v : null);
      } catch {
        resolve(null);
      }
    });
  });
}

// docs/design/write-idempotency.md §3, in miniature: a booking POSTed again
// under the same `Idempotency-Key` is REPLAYED, never booked twice — and how
// many times each key really booked is readable, so the lost-answer e2e
// (booking.spec.ts) can say « one booking » instead of hoping.
const keptBookings = new Map(); // key → the 201 body
const bookingsByKey = new Map(); // key → how many bookings it created

// docs/design/web-pro-upload-resize.md §8.2 — what storage actually received,
// per object: a gallery/logo PUT goes to `/r2-upload/<key>`, and this keeps,
// for the last 50 keys, the content type, length, JPEG frame size, whether
// Exif or the fixture's camera/GPS markers survived, the luminance table and
// the bytes (base64, so a spec can look at the pixels). Keyed, not « the last
// upload », because two spec files can upload at the same time.
// Read with GET /__stub/uploads?key=<key>.
const receivedUploads = new Map();

/// A save MOVES a just-uploaded image out of `pending/`, as the API does
/// (`UploadVerificationService.promoteNewUrls`): the page gets the moved
/// address back and must keep THAT one. The stub used to sign outside
/// `pending/` and store whatever came, so no e2e could tell a page that kept
/// its own pending address — the 2026-11-13 production refusals
/// (docs/design/upload-resave-stale-pending.md).
const promoted = (u) =>
  typeof u === 'string' ? u.replace('https://cdn.stub/pending/', 'https://cdn.stub/') : u;

/// F3 (docs/design/backend-session-end.md §15): the refresh tokens each logout
/// route was sent, and what a given token's refresh answers when a test says so
/// (`POST /__stub/refresh {token, status}`; 200 again puts it back). Keyed by
/// token, so specs running beside each other never meet.
const loggedOut = { '/auth/logout': [], '/auth/provider/logout': [] };
const refreshStatus = new Map();

createServer(async (req, res) => {
  const url = new URL(req.url, `http://localhost:${port}`);
  if (url.pathname === '/__stub/refresh' && req.method === 'POST') {
    const { token, status } = await readBody(req);
    refreshStatus.set(token, status);
    return json(res, 200, {});
  }
  if (url.pathname === '/__stub/logouts') return json(res, 200, loggedOut);
  // A page of another origin, with a form that posts where the test says.
  if (url.pathname === '/__stub/piege') {
    res.writeHead(200, { 'content-type': 'text/html' });
    return res.end(
      `<form method="post" action="${url.searchParams.get('action')}"><button>Go</button></form>`,
    );
  }
  if (url.pathname in loggedOut && req.method === 'POST') {
    loggedOut[url.pathname].push((await readBody(req)).refreshToken);
    res.writeHead(204);
    return res.end();
  }
  if (url.pathname === '/auth/refresh' || url.pathname === '/auth/provider/refresh') {
    const status = refreshStatus.get((await readBody(req)).refreshToken) ?? 200;
    if (status !== 200) {
      return json(res, status, {
        error: status === 401 ? 'refresh_invalid' : 'rate_limited',
      });
    }
  }
  if (url.pathname === '/__stub/uploads') {
    const record = receivedUploads.get(url.searchParams.get('key') ?? '');
    res.writeHead(record ? 200 : 404, { 'content-type': 'application/json' });
    return res.end(JSON.stringify(record ?? { error: 'not_found' }));
  }
  // B0.18 — the admin's stand-in (docs/design/web-salon-validation.md §7).
  // { salonId, action: 'approve' | 'refuse' | 'seed' | 'reset', code?, note?,
  //   validation?, legacy?, status?, offer? }
  if (url.pathname === '/__stub/validation' && req.method === 'POST') {
    const b = await readBody(req);
    const id = b.salonId;
    if (!['p1', 'p3', VALIDATION_SALON_ID].includes(id) && !ownedSalons.has(id)) {
      return json(res, 404, { error: 'not_found' });
    }
    const doc = salonDocOf(id);
    const prev = salonValidations.get(id) ?? null;
    const now = new Date().toISOString();
    switch (b.action) {
      case 'approve':
        // Validate, start the trial when no offer row exists, go live.
        salonValidations.set(id, {
          state: 'approved',
          submittedAt: prev?.submittedAt,
          decidedAt: now,
          wentLive: true,
        });
        if (!salonOffers.has(id)) salonOffers.set(id, liveOffer());
        doc.status = 'active';
        break;
      case 'refuse':
        salonValidations.set(id, {
          state: 'refused',
          submittedAt: prev?.submittedAt ?? now,
          decidedAt: now,
          wentLive: false,
          refusal: { code: b.code, note: b.note },
        });
        break;
      case 'seed':
        if (b.legacy === true) legacySalons.add(id);
        else {
          legacySalons.delete(id);
          salonValidations.set(id, b.validation ?? null);
        }
        if (b.status) doc.status = b.status;
        if (b.offer === 'live') salonOffers.set(id, liveOffer());
        if (b.offer === 'expired') salonOffers.set(id, { ...liveOffer(), status: 'expired' });
        if (b.offer === 'none') salonOffers.delete(id);
        break;
      case 'reset':
        legacySalons.delete(id);
        salonValidations.set(id, null);
        if (id === VALIDATION_SALON_ID) {
          validationSalon = freshValidationSalon();
          salonOffers.delete(id);
        } else {
          doc.status = 'draft';
        }
        break;
      default:
        return json(res, 400, { error: 'invalid_input' });
    }
    return json(res, 200, { validation: validationViewOf(id, 'owner'), status: doc.status });
  }
  if (url.pathname === '/__stub/avis' && req.method === 'POST') {
    avisMode = (await readBody(req)).mode ?? 'ok';
    return json(res, 200, { mode: avisMode });
  }
  if (url.pathname === '/__stub/by-slug-calls') {
    const slug = url.searchParams.get('slug') ?? '';
    return json(res, 200, { calls: bySlugCalls.get(slug) ?? 0 });
  }
  if (url.pathname === '/__stub/bookings') {
    const key = url.searchParams.get('key') ?? '';
    return json(res, 200, { created: bookingsByKey.get(key) ?? 0 });
  }
  if (url.pathname === '/sitemap/providers') {
    return json(res, 200, {
      items: [{ slug: 'beaute-divine' }, { slug: LOGO_SALON.slug }, { slug: TEAM_SALON.slug }],
    });
  }
  if (url.pathname === '/localities') {
    res.writeHead(200, {
      'content-type': 'application/json',
      'cache-control': 'public, max-age=3600',
    });
    return res.end(JSON.stringify(LOCALITIES));
  }
  const m = url.pathname.match(/^\/providers\/by-slug\/(.+)$/);
  if (m) {
    // B18: counted, so the e2e can prove the middleware asks the API about an
    // unknown slug only, never about a built salon or a route of the site.
    bySlugCalls.set(m[1], (bySlugCalls.get(m[1]) ?? 0) + 1);
    if (m[1] === 'beaute-divine') return json(res, 200, provider);
    if (m[1] === LOGO_SALON.slug) return json(res, 200, LOGO_SALON);
    if (m[1] === TEAM_SALON.slug) return json(res, 200, TEAM_SALON);
    if (m[1] === 'institut-acompte') return json(res, 200, depositProvider);
    if (m[1] === JUSTE_VALIDE.slug) return json(res, 200, JUSTE_VALIDE);
    return json(res, 404, { error: 'not_found' });
  }
  if (url.pathname === '/providers') {
    const category = url.searchParams.get('category');
    const commune = url.searchParams.get('commune');
    const query = url.searchParams.get('q');
    const listOf = (items) =>
      json(res, 200, { items, page: 1, pageSize: 20, total: items.length });
    if (query === 'vide') return listOf([]);
    // A4w: the server's own paging — `page`, `pageSize` (clamped to 50) and the real `total`.
    // `suite-echoue` refuses the second page: « Impossible d’afficher la suite. ».
    if (query === 'nombreux' || query === 'suite-echoue') {
      const page = Math.max(1, Number(url.searchParams.get('page')) || 1);
      const pageSize = Math.min(50, Math.max(1, Number(url.searchParams.get('pageSize')) || 20));
      if (query === 'suite-echoue' && page === 2) return json(res, 500, { error: 'internal' });
      const all = nombreux();
      return json(res, 200, {
        items: all.slice((page - 1) * pageSize, page * pageSize),
        page,
        pageSize,
        total: all.length,
      });
    }
    if (query === 'vitrine') return listOf(CARD_FIXTURES);
    // B18: one salon the build prerendered, one it did not (see JUSTE_VALIDE).
    if (query === 'juste') return listOf([provider, JUSTE_VALIDE]);
    // A list that really starts without a photo, and one with none at all: the first photo
    // is not the first card (web-swiss-cards.md §7). Their own reads, so the eight every
    // other spec counts stay eight.
    if (query === 'sans-photo-en-tete') {
      return listOf(['f3', 'f4', 'f1', 'f2'].map((id) => CARD_FIXTURES.find((f) => f.id === id)));
    }
    if (query === 'sans-photo') {
      return listOf(['f3', 'f4'].map((id) => CARD_FIXTURES.find((f) => f.id === id)));
    }
    // F9 again, with a commune: one word too long for the column beside the heart at
    // 200% text, and no price to lift it out of the heart's band.
    if (query === 'commune-longue') {
      const rated = CARD_FIXTURES.find((f) => f.id === 'f9');
      return listOf([
        { ...rated, id: 'f10', slug: 'salon-lointain', name: 'Salon Lointain', commune: 'Yamoussoukro' },
      ]);
    }
    // F1 to F6, and not F7: a landing's `ItemList` would carry an empty name
    // (`TaxonomyLandingView.tsx`), today's behaviour for an unnamed public salon, filed
    // in B11.5. So `/barbier/abidjan/marcory` stays empty.
    if (commune === 'Marcory' && (!category || category === 'salon')) {
      return listOf(CARD_FIXTURES.filter((f) => f.id !== 'f7' && f.id !== 'f9'));
    }
    const matches =
      (!category || category === provider.category) &&
      (!commune || commune === provider.commune);
    const items = matches ? [provider] : [];
    return json(res, 200, {
      items,
      page: 1,
      pageSize: 20,
      total: items.length,
    });
  }
  // --- booking funnel (M5) ---
  if (url.pathname === '/availability') {
    // Decision C: a salon the browse route no longer serves has no public
    // slots, and answers `provider_not_found` — the SAME code as an unknown
    // id, because this is the one public door that takes an arbitrary
    // providerId in a query string (T51's no-oracle rule).
    const availFor = url.searchParams.get('providerId');
    if (availFor && !['p1', 'p2'].includes(availFor)) {
      return json(res, 404, { error: 'provider_not_found' });
    }
    const date = url.searchParams.get('date') || stubDayKey();
    const artistId = url.searchParams.get('artistId');
    const duration = Number(url.searchParams.get('durationMinutes') || 30);
    let slots = [
      `${date}T09:00:00.000Z`,
      `${date}T10:30:00.000Z`,
      `${date}T14:00:00.000Z`,
    ];
    // Binta's chair is taken all morning (per-artist capacity, K1).
    if (artistId === 'a2') slots = slots.slice(2);
    // Long variants (>150 min) no longer fit the mid-morning gap.
    if (duration > 150) slots = slots.filter((x) => !x.includes('T10:30'));
    return json(res, 200, { slots });
  }
  if (url.pathname === '/auth/otp/request') {
    return json(res, 200, { devCode: '123456' });
  }
  if (url.pathname === '/auth/otp/verify') {
    // Real API shape (AuthSession): tokens are NESTED under `tokens`, not flat.
    return json(res, 200, {
      tokens: {
        accessToken: 'stub-access',
        refreshToken: 'stub-refresh',
        expiresAt: '2099-01-01T00:00:00.000Z',
      },
      user: { id: 'u1', phoneNumber: '+2250700000000' },
    });
  }
  // --- auth overhaul (P2): email OTP + social (nested AuthSession) ---
  if (url.pathname === '/auth/email/otp/request') {
    return json(res, 202, { expiresInSeconds: 300, devCode: '123456' });
  }
  if (
    url.pathname === '/auth/email/otp/verify' ||
    url.pathname === '/auth/google' ||
    url.pathname === '/auth/apple'
  ) {
    return json(res, 200, {
      tokens: {
        accessToken: 'stub-access',
        refreshToken: 'stub-refresh',
        expiresAt: '2099-01-01T00:00:00.000Z',
      },
      user: stubUser,
    });
  }
  // --- consumer account (M6) ---
  if (url.pathname === '/me') {
    if (req.method === 'PATCH') {
      const body = await readBody(req);
      if (body.phone !== undefined) stubUser.phoneNumber = body.phone;
      if (body.name !== undefined) stubUser.name = body.name;
      return json(res, 200, stubUser);
    }
    if (req.method === 'DELETE') {
      // Parity 11.1 — definitive delete.
      res.writeHead(204);
      return res.end();
    }
    return json(res, 200, stubUser);
  }
  if (url.pathname === '/auth/refresh') {
    return json(res, 200, {
      accessToken: 'stub-access-2',
      refreshToken: 'stub-refresh-2',
    });
  }
  // favorites (M8.3)
  // « Signaler » (parity 2.14) — idempotent per reporter server-side.
  const reportMatch = url.pathname.match(/^\/reviews\/([^/]+)\/report$/);
  if (reportMatch) {
    if (!req.headers.authorization) {
      return json(res, 401, { error: 'unauthorized' });
    }
    return json(res, 200, {});
  }
  if (url.pathname === '/me/notifications') {
    const feed = isPro(req) ? PRO_NOTIFS : NOTIFS;
    return json(res, 200, {
      items: feed.map((n) => ({ ...n, read: notifRead.has(n.id) })),
    });
  }
  if (url.pathname === '/me/notifications/read-all') {
    for (const n of isPro(req) ? PRO_NOTIFS : NOTIFS) notifRead.add(n.id);
    return json(res, 200, {});
  }
  const notifReadMatch = url.pathname.match(
    /^\/me\/notifications\/([^/]+)\/read$/,
  );
  if (notifReadMatch) {
    notifRead.add(notifReadMatch[1]);
    return json(res, 200, {});
  }
  // This browser's notification token (web-pro-browser-push.md §5): the
  // server's `/me/devices`, which only ever answers whether it took it.
  if (url.pathname === '/me/devices') {
    const body = await readBody(req);
    if (typeof body.token !== 'string' || !body.token) {
      return json(res, 400, { error: 'invalid_input' });
    }
    if (req.method === 'POST') {
      if (body.platform !== 'web') return json(res, 400, { error: 'invalid_input' });
      return json(res, 200, { status: 'registered' });
    }
    if (req.method === 'DELETE') return json(res, 200, { status: 'unregistered' });
    return json(res, 405, { error: 'method_not_allowed' });
  }
  if (url.pathname === '/me/notification-preferences') {
    if (req.method === 'PUT') {
      const body = await readBody(req);
      for (const k of ['reminders', 'marketing', 'push', 'emailAlerts']) {
        if (typeof body[k] === 'boolean') notifPrefs[k] = body[k];
      }
    }
    return json(res, 200, notifPrefs);
  }
  if (url.pathname === '/me/favorites') {
    // Hydrated server-side and NOT filtered on status: a favourite is a
    // relationship the caller already has (Decision C). `p4` stopped after it
    // was favourited, and it must still come back — marked, not missing.
    return json(res, 200, {
      providerIds: ['p1', 'p4'],
      providers: [provider, stoppedSalon],
    });
  }
  if (url.pathname.match(/^\/me\/favorites\/[^/]+$/)) {
    res.writeHead(204);
    return res.end();
  }
  // --- pro dashboard (M7.0) ---
  // --- pro auth overhaul (P4): email OTP + google (FLAT ProviderSession) ---
  if (url.pathname === '/auth/provider/email/otp/request') {
    return json(res, 202, { expiresInSeconds: 300, devCode: '123456' });
  }
  if (url.pathname === '/auth/provider/register') {
    const b = await readBody(req);
    // The backend's order (routes/auth/provider/register.dart): the business
    // name and type → `invalid_input`; then the contact number, missing or
    // refused by the shared rule → `invalid_phone` (its own code, so the fault
    // sits under its field — docs/design/phone-leftovers.md §2); then the
    // identity proof → `invalid_input`. Pinned against the running stub by
    // tests/stub-client-patch.test.ts.
    const businessName =
      typeof b.businessName === 'string' ? b.businessName.trim() : '';
    if (
      !businessName ||
      [...businessName].length > 120 ||
      !BUSINESS_TYPES.has(b.businessType)
    ) {
      return json(res, 400, { error: 'invalid_input' });
    }
    if (!isValidPhoneNumber(typeof b.phoneNumber === 'string' ? b.phoneNumber : '')) {
      return json(res, 400, { error: 'invalid_phone' });
    }
    if (!b.idToken && !(b.email && b.code)) {
      return json(res, 400, { error: 'invalid_input' });
    }
    if (b.email === 'existe@salon.test') {
      return json(res, 409, { error: 'provider_exists' });
    }
    if (b.code && b.code !== '123456') {
      return json(res, 401, { error: 'otp_invalid' });
    }
    return json(res, 201, {
      provider: {
        id: 'acc-new',
        businessName: b.businessName,
        providerId: 'p1',
      },
      accessToken: 'stub-pro-access',
      refreshToken: 'stub-pro-refresh',
      expiresAt: '2099-01-01T00:00:00.000Z',
    });
  }
  if (
    url.pathname === '/auth/provider/email/otp/verify' ||
    url.pathname === '/auth/provider/google'
  ) {
    const b = await readBody(req);
    // Team access R5a: an invited-but-not-yet-member identity gets the 202
    // bridge (no session) — the client shows the « Invitations » step. Driven
    // by the email path (deterministic) or a Google sentinel credential.
    const invited =
      (b.email === INVITED_EMAIL || b.idToken === 'google-invitee') &&
      bridgeInvitationLive;
    if (invited) {
      return json(res, 202, { invitations: [seededInvitationFor()] });
    }
    // The rejoin gate: a former member's login re-arms the fixture and
    // carries its own token (roleOf resolves it per request).
    const former = formerByEmail(b.email);
    if (former) {
      former.status = 'invited';
      return json(res, 200, {
        provider: {
          id: `acc-former-${former.key}`,
          businessName: 'Beauté Divine',
          providerId: 'p1',
        },
        accessToken: `pro-former-${former.key}-access`,
        refreshToken: `pro-former-${former.key}-refresh`,
        expiresAt: '2099-01-01T00:00:00.000Z',
      });
    }
    if (b.email === VALIDATION_EMAIL) {
      return json(res, 200, {
        provider: { id: 'acc-validation', businessName: 'Salon Validation', providerId: VALIDATION_SALON_ID },
        accessToken: 'pro-validation-access',
        refreshToken: 'pro-validation-refresh',
        expiresAt: '2099-01-01T00:00:00.000Z',
      });
    }
    if (b.email === FRESH_LISTS_EMAIL) {
      proStatus.pfresh = 'pending';
      return json(res, 200, {
        provider: { id: 'acc-fresh', businessName: 'Beauté Divine', providerId: 'p1' },
        accessToken: 'pro-fresh-lists-access',
        refreshToken: 'pro-fresh-lists-refresh',
        expiresAt: '2099-01-01T00:00:00.000Z',
      });
    }
    // Team access R5b: member logins carry ROLE tokens.
    const memberRole = MEMBER_LOGINS[b.email];
    if (memberRole) {
      return json(res, 200, {
        provider: {
          id: `acc-${memberRole}`,
          businessName: 'Beauté Divine',
          providerId: 'p1',
        },
        accessToken: `pro-${memberRole}-access`,
        refreshToken: `pro-${memberRole}-refresh`,
        expiresAt: '2099-01-01T00:00:00.000Z',
      });
    }
    return json(res, 200, {
      provider: { id: 'acc1', businessName: 'Beauté Divine', providerId: 'p1' },
      accessToken: 'stub-pro-access',
      refreshToken: 'stub-pro-refresh',
      expiresAt: '2099-01-01T00:00:00.000Z',
    });
  }
  // Team access R5a: the LOGIN-bridge accept/decline (identity-proven, no
  // prior session). Accept → a flat ProviderSession (cookies set exactly like
  // a login); decline → a bare {declined:true}.
  if (url.pathname === '/auth/provider/invitations/accept') {
    const b = await readBody(req);
    if (!b.invitationId || (!b.idToken && !(b.email && b.code))) {
      return json(res, 400, { error: 'invalid_input' });
    }
    if (b.code && b.code !== '123456') {
      return json(res, 401, { error: 'otp_invalid' });
    }
    return json(res, 200, {
      provider: {
        id: 'acc-member',
        businessName: 'Beauté Divine',
        providerId: 'p1',
      },
      accessToken: 'stub-pro-access',
      refreshToken: 'stub-pro-refresh',
      expiresAt: '2099-01-01T00:00:00.000Z',
    });
  }
  if (url.pathname === '/auth/provider/invitations/decline') {
    const b = await readBody(req);
    if (!b.invitationId || (!b.idToken && !(b.email && b.code))) {
      return json(res, 400, { error: 'invalid_input' });
    }
    return json(res, 200, { declined: true });
  }
  // --- module journal J1 ------------------------------------------------
  const journalM = url.pathname.match(/^\/providers\/([^/]+)\/journal$/);
  if (journalM) {
    const date = url.searchParams.get('date') || stubDayKey();
    if (isFreshLists(req)) {
      return json(res, 200, {
        date,
        hours: { open: '09:00', close: '18:00', breaks: [] },
        artists: [{ id: 'artist-a', name: 'Awa', imageUrl: null }],
        appointments: [freshAppt(date)],
      });
    }
    // Team access R5b: own-scope (staff) gets ONLY their artist's column +
    // their own rows — mirrors journal_service.dart's journalScope filter.
    if (roleOf(req) === 'staff') {
      return json(res, 200, {
        date,
        hours: { open: '09:00', close: '18:00', breaks: [{ start: '12:30', end: '13:30' }] },
        artists: [{ id: 'artist-a', name: 'Awa', imageUrl: null }],
        appointments: [
          { ...proAppt('pstaff1'), appointmentDate: `${date}T11:00:00.000Z` },
        ],
      });
    }
    return json(res, 200, {
      date,
      hours: { open: '09:00', close: '18:00', breaks: [{ start: '12:30', end: '13:30' }] },
      artists: [{ id: 'artist-a', name: 'Awa', imageUrl: null }],
      appointments: [
        { ...proAppt('pj1'), appointmentDate: `${date}T09:00:00.000Z` },
        // docs/design/web-pro-journal-panel-deposit.md — a deposit-required
        // request WITH its screenshot, for the panel's acompte block. Its own
        // id, which no spec accepts: pj1 is accepted by pro.spec's journal
        // journey, and workers share this stub, so a panel opened on pj1 may
        // or may not be « En attente » depending on the order they run in.
        // 15:30 sits clear of the quick-create click (y 300 → 14:00 at
        // 1px/min) and of the 12:30 break. NOT in the owner list
        // (`/appointments`), whose counts other specs assert, and its page is
        // a 404 here: pro.spec reads « Rendez-vous introuvable. » on it.
        {
          ...proAppt('pj2'),
          appointmentDate: `${date}T15:30:00.000Z`,
          clientName: 'Aminata',
          salonClientId: 'sc2',
          clientNoShowCount: 0,
          depositAmount: 5000,
          balanceDue: 10000,
          depositScreenshotUrl: 'deposit/u2/proof.jpg',
        },
      ],
    });
  }
  const provApptM = url.pathname.match(/^\/providers\/([^/]+)\/appointments$/);
  if (provApptM && req.method === 'POST') {
    const b = await readBody(req);
    if ((b.appointmentDateTime || '').includes('T10:00')) {
      return json(res, 409, { error: 'slot_unavailable' });
    }
    // Kept only when it names a number — a journal-only guest has no card.
    if (b.clientPhone) {
      manualAppts.push({
        id: `pmanual${manualSeq++}`,
        providerId: provApptM[1],
        userId: 'manual',
        clientName: b.clientName || 'Client',
        clientPhone: b.clientPhone,
        appointmentDate: b.appointmentDateTime,
      });
    }
    return json(res, 201, {
      ...proAppt('pnew'),
      status: 'confirmed',
      appointmentDate: b.appointmentDateTime,
      clientName: b.clientName || 'Client',
    });
  }

  // --- module clients C1b -----------------------------------------------
  const clientsList = url.pathname.match(/^\/providers\/([^/]+)\/clients$/);
  if (clientsList) {
    if (req.method === 'POST') {
      const b = await readBody(req);
      const existing = salonClients.find((c) => c.phone === b.phone);
      if (existing) {
        return json(res, 409, { error: 'client_exists', clientId: existing.id });
      }
      const created = {
        id: `sc${clientSeq++}`,
        displayName: b.name,
        phone: b.phone,
        tags: [],
        lastVisitAt: null,
        linked: false,
        createdAt: todayAt9,
        visits: 0,
        noShows: 0,
      };
      salonClients.push(created);
      clientNotes[created.id] = b.note
        ? [{ id: `n${clientSeq++}`, authorName: 'Vous', body: b.note, createdAt: todayAt9 }]
        : [];
      return json(res, 201, created);
    }
    const q = (url.searchParams.get('query') || '').toLowerCase();
    const tag = url.searchParams.get('tag') || '';
    const qDigits = q.replace(/[^0-9]/g, '');
    const items = salonClients
      .filter((c) => !tag || c.tags.includes(tag))
      .filter(
        (c) =>
          !q ||
          c.displayName.toLowerCase().includes(q) ||
          (qDigits.length >= 2 &&
            (c.phone || '').replace(/[^0-9]/g, '').includes(qDigits)),
      );
    return json(res, 200, {
      items,
      page: 1,
      pageSize: 20,
      total: items.length,
      availableTags: ['VIP', 'Fidèle', 'À risque'],
    });
  }
  const clientCard = url.pathname.match(
    /^\/providers\/([^/]+)\/clients\/([^/]+)$/,
  );
  if (clientCard) {
    const c = salonClients.find((x) => x.id === clientCard[2]);
    const cardOf = (x) => ({
      ...x,
      // The backend's `phoneEditable` (docs/design/phone-leftovers.md §11):
      // exactly the cards whose number the PATCH takes — not linked, and a
      // number to change.
      phoneEditable: !x.linked && x.phone != null,
      stats: {
        visits: x.visits,
        spentFcfa: x.visits * 15000,
        noShows: x.noShows,
        cancellations: 0,
      },
      notes: clientNotes[x.id] || [],
    });
    if (req.method === 'PATCH') {
      // `{ tags?, phone? }`, at least one (docs/design/phone-leftovers.md §8).
      // The backend's refusals in the backend's order — the route
      // (routes/providers/[id]/clients/[clientId]/index.dart), then
      // `ClientsService.updateClient` — and nothing changes on a refusal.
      // Pinned against the running stub by tests/stub-client-patch.test.ts.
      const b = await readJsonObject(req);
      // 1. Not a JSON object, or a field of the wrong JSON type: the route's
      //    readers (`optionalList` / `optionalString`) — before any rule.
      if (
        b == null ||
        (b.tags != null && !Array.isArray(b.tags)) ||
        (b.phone != null && typeof b.phone !== 'string')
      ) {
        return json(res, 400, { error: 'invalid_body' });
      }
      // 2. Neither field: the route's code for a body without tags, kept.
      if (b.tags == null && b.phone == null) {
        return json(res, 400, { error: 'invalid_tags' });
      }
      // 3. The capability, before the card is looked up (no 404 to probe with).
      if (!(ROLE_CAPS[roleOf(req)] || []).includes('clients.view')) {
        return json(res, 403, { error: 'forbidden' });
      }
      // 4. A tag set the service would not keep (non-text elements are
      //    dropped by the route, as `whereType<String>()` does).
      const tags =
        b.tags == null
          ? null
          : cleanClientTags(b.tags.filter((t) => typeof t === 'string'));
      if (b.tags != null && tags == null) {
        return json(res, 400, { error: 'invalid_tags' });
      }
      // 5. Not this salon's card.
      if (!c) return json(res, 404, { error: 'not_found' });
      if (b.phone != null) {
        // 6. A linked card keeps its account's number — whatever was sent.
        if (c.linked) return json(res, 409, { error: 'client_linked' });
        // 7. Neither account nor number: an erased account's card (T48).
        if (c.phone == null) {
          return json(res, 409, { error: 'client_anonymized' });
        }
        // 8. The shared rule — empty included.
        const next = b.phone.trim();
        if (!isValidPhoneNumber(next)) {
          return json(res, 400, { error: 'invalid_phone' });
        }
        // 9. The card's own number is nothing to do; another card's is
        //    `client_exists` with its id.
        if (next !== c.phone) {
          const other = salonClients.find((x) => x.id !== c.id && x.phone === next);
          if (other) {
            return json(res, 409, { error: 'client_exists', clientId: other.id });
          }
          // The history follows the number: THIS salon's manual appointments
          // on the old one — never another salon's (T45).
          for (const a of manualAppts) {
            if (
              a.providerId === clientCard[1] &&
              a.userId === 'manual' &&
              a.clientPhone === c.phone
            ) {
              a.clientPhone = next;
            }
          }
          c.phone = next;
        }
      }
      if (tags != null) c.tags = tags;
      return json(res, 200, cardOf(c));
    }
    if (!c) return json(res, 404, { error: 'not_found' });
    return json(res, 200, cardOf(c));
  }
  const clientVisits = url.pathname.match(
    /^\/providers\/([^/]+)\/clients\/([^/]+)\/visits$/,
  );
  if (clientVisits) {
    const c = salonClients.find((x) => x.id === clientVisits[2]);
    if (!c) return json(res, 404, { error: 'not_found' });
    // A linked card's history is its account's (seeded: Koffi's one booking);
    // a guest's is the salon's manual appointments on its number.
    const items = c.linked
      ? c.id === 'sc1'
        ? [proAppt('pappt1')]
        : []
      : manualAppts
          .filter(
            (a) => a.providerId === clientVisits[1] && a.clientPhone === c.phone,
          )
          .map((a) => ({
            ...proAppt(a.id),
            ...a,
            status: 'confirmed',
            salonClientId: c.id,
            clientNoShowCount: 0,
          }));
    return json(res, 200, { items, page: 1, pageSize: 20, total: items.length });
  }
  const clientNotesM = url.pathname.match(
    /^\/providers\/([^/]+)\/clients\/([^/]+)\/notes$/,
  );
  if (clientNotesM && req.method === 'POST') {
    const b = await readBody(req);
    const note = {
      id: `n${clientSeq++}`,
      authorName: 'Vous',
      body: b.body,
      createdAt: todayAt9,
    };
    (clientNotes[clientNotesM[2]] ||= []).unshift(note);
    return json(res, 201, note);
  }
  const clientNoteDel = url.pathname.match(
    /^\/providers\/([^/]+)\/clients\/([^/]+)\/notes\/([^/]+)$/,
  );
  if (clientNoteDel && req.method === 'DELETE') {
    const list = clientNotes[clientNoteDel[2]] || [];
    clientNotes[clientNoteDel[2]] = list.filter((n) => n.id !== clientNoteDel[3]);
    res.statusCode = 204;
    return res.end();
  }

  if (url.pathname === '/auth/provider/refresh') {
    return json(res, 200, {
      accessToken: 'pro-access-2',
      refreshToken: 'pro-refresh-2',
    });
  }
  if (url.pathname === '/me/provider') {
    // Audit 11.5 — account deletion (the gate is backend-tested; the stub
    // accepts).
    if (req.method === 'DELETE') {
      res.writeHead(204);
      return res.end();
    }
    const role = roleOf(req);
    // B0.18: the validation identity owns pv1 alone.
    if (isValidationOwner(req)) {
      const selected = url.searchParams.get('salonId');
      if (selected && selected !== VALIDATION_SALON_ID) {
        return json(res, 403, { error: 'forbidden' });
      }
      return json(res, 200, {
        account: {
          id: 'acc-validation',
          businessName: 'Salon Validation',
          businessType: 'other',
          phoneNumber: '+2250700000009',
          email: VALIDATION_EMAIL,
          verificationStatus: 'pending',
          providerId: VALIDATION_SALON_ID,
        },
        provider: validationSalon,
        membership: { role: 'owner', capabilities: ROLE_CAPS.owner },
        ...validationKey(VALIDATION_SALON_ID, 'owner'),
      });
    }
    // Team access R5b: a REVOKED member's probe → the distinct 403 that
    // drives the web sign-out (+ ?motif=acces-retire banner).
    if (role === 'revoked') {
      return json(res, 403, { error: 'not_a_member' });
    }
    // R6c: an explicit selection — an OWNER may act in any owned salon;
    // anything else is the uniform per-salon 403 (T55).
    const selected = url.searchParams.get('salonId');
    let servedSalon = proProvider;
    if (selected && selected !== 'p1') {
      if (role !== 'owner' || !ownedSalons.has(selected)) {
        return json(res, 403, { error: 'forbidden' });
      }
      servedSalon = ownedSalons.get(selected);
    }
    return json(res, 200, {
      account: {
        id: role === 'owner' ? 'acc1' : `acc-${role}`,
        businessName: 'Beauté Divine',
        businessType: 'other',
        phoneNumber: '+2250700000000',
        email: callerEmailOf(req),
        // The salon session is VERIFIED (T52 flows: acompte editor enabled);
        // the /me/kyc page reads kycState separately (its own e2e).
        verificationStatus: 'verified',
        providerId: 'p1',
      },
      provider: servedSalon,
      // Access R4a: the caller's role-shaped membership.
      membership: {
        role,
        capabilities: ROLE_CAPS[role],
        ...(role === 'staff'
          ? { artistId: 'artist-a', artistName: 'Awa' }
          : {}),
      },
      // B0.18: beside the provider, never in it.
      ...validationKey(servedSalon.id, role),
    });
  }
  // --- team access R6c: « Mes salons » -----------------------------------
  if (url.pathname === '/me/salons') {
    const role = roleOf(req);
    if (isValidationOwner(req) && req.method !== 'POST') {
      return json(res, 200, {
        items: [salonEntryOf(VALIDATION_SALON_ID, 'owner')],
        canAddSalon: false,
      });
    }
    // As the backend does (routes/me/salons/index.dart): an account with no
    // active membership lists nothing — a 200, not a not_a_member. The rejoin
    // gate keeps such a session alive, and « Mes salons » loads at mount.
    if (role === 'revoked' && req.method !== 'POST') {
      return json(res, 200, { items: [], canAddSalon: false });
    }
    if (req.method === 'POST') {
      if (role !== 'owner') return json(res, 403, { error: 'forbidden' });
      const b = await readBody(req);
      if (!b.businessName || typeof b.businessName !== 'string') {
        return json(res, 400, { error: 'invalid_input' });
      }
      const p1Offer = salonOffers.get('p1');
      const reseauLive =
        [...salonOffers.values()].some(
          (o) => o.tier === 'reseau' && o.status !== 'expired',
        ) && Boolean(p1Offer);
      if (!reseauLive) {
        return json(res, 403, { error: 'reseau_required' });
      }
      const id = `p${++addedSalonSeq}`;
      const created = JSON.parse(JSON.stringify(provider));
      created.id = id;
      created.slug = `salon-${id}`;
      created.name = b.businessName.trim();
      created.status = 'draft';
      created.artists = [];
      created.imageUrls = [];
      ownedSalons.set(id, created);
      salonValidations.set(id, null);
      return json(res, 201, { salon: salonEntryOf(id, 'owner') });
    }
    // GET: owners see the whole owned fleet; members see their one salon.
    const items =
      role === 'owner'
        ? [...ownedSalons.keys()].map((id) => salonEntryOf(id, 'owner'))
        : [salonEntryOf('p1', role)];
    const canAddSalon =
      role === 'owner' &&
      [...salonOffers.values()].some(
        (o) => o.tier === 'reseau' && o.status !== 'expired',
      );
    return json(res, 200, { items, canAddSalon });
  }
  // --- team access R5a: the salon roster (owner-only) -------------------
  if (url.pathname === '/me/provider/members') {
    if (req.method === 'POST') {
      const b = await readBody(req);
      const email = (b.email || '').trim().toLowerCase();
      const role = b.role;
      // Backend gate order: offer_required → seat_limit → member_exists →
      // artist_required/not_found.
      const p1Offer = salonOffers.get('p1');
      if (!p1Offer || p1Offer.status === 'expired') {
        return json(res, 409, { error: 'offer_required' });
      }
      if (seatsUsed() >= p1Offer.seats.cap) {
        return json(res, 409, { error: 'seat_limit' });
      }
      // One row per (salon, email), as on the server: a revoked row (or an
      // expired invitation) is invited again ON THE SAME ROW — same id — and
      // any other row holds the address (docs/design/backend-team-reinvite.md).
      const current = teamMembers.find((m) => m.email === email);
      if (
        current &&
        (current.role === 'owner' ||
          current.status === 'active' ||
          (current.status === 'invited' && !current.expired))
      ) {
        return json(res, 409, { error: 'member_exists' });
      }
      if (role === 'staff') {
        if (!b.artistId) return json(res, 400, { error: 'artist_required' });
        const a = (proProvider.artists ?? []).find((x) => x.id === b.artistId);
        if (!a) return json(res, 400, { error: 'artist_not_found' });
      }
      const artist =
        role === 'staff'
          ? (proProvider.artists ?? []).find((x) => x.id === b.artistId)
          : null;
      const member = {
        id: current ? current.id : `member-${++memberSeq}`,
        providerId: 'p1',
        accountId: current ? current.accountId : null,
        email,
        role,
        artistId: artist ? artist.id : null,
        artistName: artist ? artist.name : null,
        status: 'invited',
        invitedAt: todayAt9,
        acceptedAt: null,
        revokedAt: null,
        expiresAt: '2099-01-01T00:00:00.000Z',
        resendsLeft: 3,
        expired: false,
      };
      if (current) {
        teamMembers[teamMembers.indexOf(current)] = member;
      } else {
        teamMembers.push(member);
      }
      syncSeats();
      return json(res, 201, member);
    }
    // R6c: a selected non-p1 salon has its own (owner-only) roster.
    const memberSalon = url.searchParams.get('salonId');
    if (memberSalon && memberSalon !== 'p1') {
      if (!ownedSalons.has(memberSalon)) {
        return json(res, 403, { error: 'forbidden' });
      }
      return json(res, 200, {
        items: [
          {
            ...freshTeam()[0],
            id: `member-owner-${memberSalon}`,
            providerId: memberSalon,
          },
        ],
      });
    }
    return json(res, 200, { items: teamMembers });
  }
  const memberActionM = url.pathname.match(
    /^\/me\/provider\/members\/([^/]+)(?:\/(revoke|resend))?$/,
  );
  if (memberActionM) {
    const [, memberId, action] = memberActionM;
    const member = teamMembers.find((m) => m.id === memberId);
    if (!member) return json(res, 404, { error: 'not_found' });
    if (member.role === 'owner') {
      return json(res, 403, { error: 'owner_protected' });
    }
    if (action === 'revoke' && req.method === 'POST') {
      member.status = 'revoked';
      member.revokedAt = todayAt9;
      syncSeats();
      return json(res, 200, member);
    }
    if (action === 'resend' && req.method === 'POST') {
      if ((member.resendsLeft ?? 0) <= 0) {
        return json(res, 429, { error: 'invite_rate_limited' });
      }
      member.resendsLeft -= 1;
      return json(res, 200, member);
    }
    if (!action && req.method === 'PATCH') {
      const b = await readBody(req);
      if (b.role === 'staff') {
        if (!b.artistId) return json(res, 400, { error: 'artist_required' });
        const a = (proProvider.artists ?? []).find((x) => x.id === b.artistId);
        if (!a) return json(res, 400, { error: 'artist_not_found' });
        member.artistId = a.id;
        member.artistName = a.name;
      } else {
        member.artistId = null;
        member.artistName = null;
      }
      member.role = b.role;
      return json(res, 200, member);
    }
    return json(res, 405, { error: 'method_not_allowed' });
  }
  // The signed-in provider's OWN pending invitations + authed accept/decline.
  if (url.pathname === '/me/provider/invitations') {
    return json(res, 200, { invitations: myInvitations(callerEmailOf(req)) });
  }
  const myInvActionM = url.pathname.match(
    /^\/me\/provider\/invitations\/([^/]+)\/(accept|decline)$/,
  );
  if (myInvActionM && req.method === 'POST') {
    const [, invitationId, action] = myInvActionM;
    // A former member's re-invitation (the rejoin gate fixtures).
    const former = [...FORMER_MEMBERS.values()].find(
      (f) => f.invitationId === invitationId && f.status === 'invited',
    );
    if (former) {
      if (former.email !== callerEmailOf(req)) {
        return json(res, 403, { error: 'forbidden' });
      }
      // Accept → the row is active again; decline → back to revoked, as on
      // the server for a former member (backend-team-reinvite.md).
      former.status = action === 'accept' ? 'active' : 'revoked';
      return json(
        res,
        200,
        action === 'accept'
          ? {
              id: former.invitationId,
              providerId: 'p1',
              email: former.email,
              role: former.role,
              status: 'active',
            }
          : { declined: true },
      );
    }
    const member = teamMembers.find(
      (m) => m.id === invitationId && m.status === 'invited',
    );
    if (!member) return json(res, 404, { error: 'not_found' });
    // T37: the invitation must target the session's own address.
    if (member.email !== callerEmailOf(req)) {
      return json(res, 403, { error: 'forbidden' });
    }
    if (!isLive(member)) {
      return json(res, 409, { error: 'invitation_expired' });
    }
    if (action === 'accept') {
      member.status = 'active';
      member.acceptedAt = todayAt9;
      member.expiresAt = null;
    } else if (member.accountId) {
      // As on the server: a former member's re-invitation goes back to
      // revoked instead of disappearing (docs/design/backend-team-reinvite.md).
      member.status = 'revoked';
      member.revokedAt = todayAt9;
    } else {
      teamMembers = teamMembers.filter((m) => m.id !== invitationId);
    }
    syncSeats();
    return json(res, 200, action === 'accept' ? member : { declined: true });
  }
  // The salon offer (pricing pivot). 404 = SETUP (no offer chosen yet).
  const subM = url.pathname.match(/^\/providers\/([^/]+)\/subscription$/);
  if (subM) {
    // R6c: offers are PER SALON — p1 keeps the historical seeded trial;
    // p3/created salons start in SETUP with their own single trial.
    const subSalonId = subM[1];
    if (req.method === 'PUT') {
      const b = await readBody(req);
      if (!['pro', 'business', 'reseau'].includes(b.tier)) {
        return json(res, 400, { error: 'invalid_input' });
      }
      const current = salonOffers.get(subSalonId);
      if (!current) {
        if (trialUsedIds.has(subSalonId)) {
          return json(res, 409, { error: 'trial_used' });
        }
        trialUsedIds.add(subSalonId);
        salonOffers.set(subSalonId, {
          tier: b.tier,
          status: 'trial',
          trialEndsAt: '2026-10-12T00:00:00.000Z',
          paidUntil: null,
          graceEndsAt: '2026-10-19T00:00:00.000Z',
          unpublishedForBilling: false,
          seats: { cap: SEAT_CAP[b.tier], used: seatsUsed() },
        });
      } else {
        // A switch keeps the trial clock; only the tier/cap change.
        current.tier = b.tier;
        current.seats.cap = SEAT_CAP[b.tier];
        syncSeats();
      }
      return json(res, 200, salonOffers.get(subSalonId));
    }
    const offer = salonOffers.get(subSalonId);
    if (!offer) return json(res, 404, { error: 'no_offer' });
    syncSeats();
    return json(res, 200, offer);
  }
  // KYC (web-pro-kyc.md) — stateful: POST stores the docs, stays pending.
  if (url.pathname === '/me/kyc') {
    if (req.method === 'POST') {
      const b = await readBody(req);
      kycState.documents = (b.documents ?? []).map((d) => ({
        ...d,
        submittedAt: todayAt9,
      }));
      kycState.status = 'pending';
      return json(res, 200, kycState);
    }
    return json(res, 200, kycState);
  }
  // catalogue services CRUD (7.3a) — mutates the pro salon copy.
  const svcMatch = url.pathname.match(
    /^\/providers\/[^/]+\/services(?:\/([^/]+))?$/,
  );
  if (svcMatch) {
    const sid = svcMatch[1];
    if (req.method === 'POST') {
      const body = await readBody(req);
      const created = { id: `svc${++svcSeq}`, providerId: 'p1', active: true, ...body };
      proProvider.services.push(created);
      return json(res, 201, created);
    }
    if (req.method === 'PATCH' && sid) {
      const body = await readBody(req);
      const s = proProvider.services.find((x) => x.id === sid);
      if (!s) return json(res, 404, { error: 'not_found' });
      Object.assign(s, body);
      return json(res, 200, s);
    }
    if (req.method === 'DELETE' && sid) {
      proProvider.services = proProvider.services.filter((x) => x.id !== sid);
      res.writeHead(204);
      return res.end();
    }
    return json(res, 404, { error: 'not_found' });
  }
  // tableau de bord (7.3d) — server-computed stats. Team access R5b: staff
  // (own-scope) → 403; manager/réception → counts WITHOUT the revenue keys
  // (finances.view field-gating); owner → full.
  if (url.pathname.match(/^\/providers\/[^/]+\/dashboard$/)) {
    const role = roleOf(req);
    if (role === 'staff' || role === 'revoked') {
      return json(res, 403, { error: 'forbidden' });
    }
    if (role !== 'owner') {
      return json(res, 200, {
        todayAppointments: 1,
        pendingRequests: 1,
        totalAppointments: 1,
      });
    }
    return json(res, 200, {
      todayAppointments: 1,
      pendingRequests: 1,
      todayRevenue: 15000,
      weekRevenue: 15000,
      monthRevenue: 45000,
      totalAppointments: 1,
    });
  }
  // go-live — B0.18 (salon_provisioning_service.dart `publish`,
  // docs/design/salon-go-live-approval.md §3.1): a REQUEST. The salon stays
  // `draft` until MyWeli decides (`/__stub/validation` stands in for the
  // admin); no trial starts here. A row that is no longer live → 409
  // `incomplete` + missing:['offer']. A salon in `legacySalons` answers as the
  // server before B0.18 did: live at once (200), the trial minted then.
  const pubM = url.pathname.match(/^\/providers\/([^/]+)\/publish$/);
  if (pubM) {
    const id = pubM[1];
    const target = salonDocOf(id);
    if (target.status === 'suspended') {
      return json(res, 403, { error: 'provider_suspended' });
    }
    const pubOffer = salonOffers.get(id);
    if (pubOffer && !offerIsLive(pubOffer)) {
      return json(res, 409, { error: 'incomplete', missing: ['offer'] });
    }
    if (target.status === 'active') return json(res, 200, target);
    if (legacySalons.has(id)) {
      if (!pubOffer) salonOffers.set(id, liveOffer());
      target.status = 'active';
      return json(res, 200, target);
    }
    const role = isValidationOwner(req) ? 'owner' : roleOf(req);
    const v = salonValidations.get(id) ?? null;
    if (v && v.state === 'approved') {
      if (!v.wentLive) return json(res, 202, { validation: validationViewOf(id, role) });
      // The republish: validated and live once, its offer live → live again.
      if (!offerIsLive(pubOffer)) {
        return json(res, 409, { error: 'incomplete', missing: ['offer'] });
      }
      target.status = 'active';
      return json(res, 200, target);
    }
    if (v && v.state === 'refused' && FINAL_REFUSALS.has(v.refusal?.code)) {
      return json(res, 409, { error: 'validation_refused_final' });
    }
    if (!(v && v.state === 'pending')) {
      salonValidations.set(id, {
        state: 'pending',
        submittedAt: new Date().toISOString(),
        wentLive: false,
      });
    }
    return json(res, 202, { validation: validationViewOf(id, role) });
  }
  // « Revenus » analytics (docs/design/pro-revenue-analytics.md §7, R4).
  // Owner only: every other role is refused as the backend's finances.view
  // gate refuses it. The calendar is resolved like the server's (§3.5) on
  // the harness's UTC clock; the figures are fixed — two completed bookings
  // (Awa, Tresses, 35 000 · Binta, Soin visage, 15 000), one to close — and a
  // period that has not begun has completed nothing.
  if (url.pathname.match(/^\/providers\/[^/]+\/analytics\/revenue(\/appointments)?$/)) {
    if (roleOf(req) !== 'owner') return json(res, 403, { error: 'forbidden' });
    const q = url.searchParams;
    const period = revenuePeriod(q);
    if (!period) return json(res, 400, { error: 'invalid_input' });
    const filters = {
      artistId: q.get('artistId'),
      serviceId: q.get('serviceId'),
      channel: q.get('channel'),
    };
    const rows = REVENUE_BOOKINGS.filter(
      (b) =>
        (!filters.artistId || b.artistId === filters.artistId) &&
        (!filters.serviceId || b.serviceId === filters.serviceId) &&
        (!filters.channel || b.channel === filters.channel),
    );
    const started = period.from <= period.today;
    if (url.pathname.endsWith('/appointments')) {
      const status = q.get('status') ?? 'completed';
      const page = Number(q.get('page') ?? 1);
      const size = Number(q.get('pageSize') ?? 20);
      const items = started ? rows.filter((b) => b.ledger === status) : [];
      return json(res, 200, {
        items: items.slice((page - 1) * size, page * size).map(revenueLedgerRow),
        page,
        pageSize: size,
        total: items.length,
        asOf: q.get('asOf') ?? new Date().toISOString(),
      });
    }
    return json(res, 200, revenueAnswer(period, q.get('compare') ?? 'previous', filters, started ? rows : []));
  }
  // revenus (parity 9.1) — realized ledger, optional inclusive range.
  if (url.pathname.match(/^\/providers\/[^/]+\/earnings$/)) {
    const start = url.searchParams.get('startDate');
    const end = url.searchParams.get('endDate');
    // Resolve BEFORE comparing: `t.date` is tokenised, and `start`/`end` are
    // real ISO instants from the app's salonDayRange(). Comparing a token
    // against those is a string comparison with no meaning.
    const tx = EARN_TX.filter((t) => {
      const date = materialiseDates(t.date);
      return (!start || date >= start) && (!end || date < end);
    });
    return json(res, 200, {
      totalEarnings: tx.reduce((sum, t) => sum + t.amount, 0),
      // Multi-pays MP1: the earnings envelope carries the salon currency.
      currency: 'XOF',
      transactions: tx,
    });
  }
  // disponibilités (7.3c) — PUT replaces the salon availability.
  if (url.pathname.match(/^\/providers\/[^/]+\/availability$/)) {
    if (req.method === 'PUT') {
      const body = await readBody(req);
      proProvider.availability = body;
      return json(res, 200, body);
    }
    return json(res, 405, { error: 'method_not_allowed' });
  }
  // médias (7.3e-ii) — presigned upload + R2 POST + gallery/before-after PUT.
  if (url.pathname === '/uploads/sign') {
    const b = await readBody(req);
    if (b.purpose === 'deposit') {
      return json(res, 200, {
        method: 'PUT',
        uploadUrl: `http://127.0.0.1:${port}/r2-upload`,
        headers: { 'content-type': 'image/jpeg' },
        key: `deposit/u1/${imgSeq++}.jpg`,
      });
    }
    if (b.purpose === 'review') {
      const n = imgSeq++;
      return json(res, 200, {
        method: 'PUT',
        uploadUrl: `http://127.0.0.1:${port}/r2-upload`,
        headers: { 'content-type': 'image/jpeg' },
        key: `review/u1/${n}.jpg`,
        publicUrl: `https://cdn.stub/review/u1/${n}.jpg`,
      });
    }
    if (b.purpose === 'kyc') {
      return json(res, 200, {
        method: 'PUT',
        uploadUrl: `http://127.0.0.1:${port}/r2-upload`,
        headers: { 'content-type': 'image/jpeg' },
        key: `kyc/acc1/${imgSeq++}.jpg`,
      });
    }
    // Gallery and logo, as the server does them (upload_signing_service.dart):
    // only JPEG/PNG/WebP are signed, and the signature pins the content type
    // that was ASKED for — so a client that signs the picked file's type PUTs
    // that type, and the record below shows it.
    const ext = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' }[b.contentType];
    if (!ext) return json(res, 400, { error: 'invalid_input' });
    // Under `pending/`, as upload_signing_service.dart signs it: a save MOVES
    // it (see `promoted` below), and a page that kept this address after the
    // save is the 2026-11-13 production bug (upload-resave-stale-pending.md).
    const key = `pending/gallery/p1/${imgSeq++}.${ext}`;
    return json(res, 200, {
      method: 'PUT',
      uploadUrl: `http://127.0.0.1:${port}/r2-upload/${key}`,
      headers: { 'content-type': b.contentType },
      key,
      publicUrl: `https://cdn.stub/${key}`,
      maxBytes: 5 * 1024 * 1024,
    });
  }
  if (url.pathname === '/r2-upload' || url.pathname.startsWith('/r2-upload/')) {
    // The browser PUTs bytes here directly, cross-origin. `content-type:
    // image/jpeg` is NOT a CORS-safelisted value, so the browser sends a
    // PREFLIGHT first — answering only the PUT would let this stub pass while
    // real storage fails, which is exactly the class of gap that let the
    // presigned-POST defect ship.
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'access-control-allow-origin': '*',
        'access-control-allow-methods': 'PUT, POST, OPTIONS',
        'access-control-allow-headers': 'content-type',
        'access-control-max-age': '3600',
      });
      return res.end();
    }
    const key = url.pathname.slice('/r2-upload/'.length);
    if (key) {
      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const bytes = Buffer.concat(chunks);
      receivedUploads.set(key, {
        method: req.method,
        contentType: req.headers['content-type'] ?? null,
        length: bytes.length,
        ...inspectJpeg(bytes),
        base64: bytes.toString('base64'),
      });
      if (receivedUploads.size > 50) receivedUploads.delete(receivedUploads.keys().next().value);
    }
    res.writeHead(200, { 'access-control-allow-origin': '*' });
    return res.end();
  }
  // « Avis » (web-pro-reviews.md).
  //
  // Two paths, on purpose. `/providers/{id}/reviews` is the PUBLIC list a
  // consumer salon page reads; `/me/provider/reviews` is the pro's own read,
  // resolved by account (Decision C) — the pro surface used to take the first
  // one, sending the salon id from the browser to a route that checks nothing.
  // The PUBLIC list closes with Decision C — hidden AND unknown, because a 404
  // that only covered the hidden case would mean « exists but hidden ».
  // The salon reports a review of its own salon (B6.6): stateless — the
  // owner may, a member without profile.manage may not.
  const salonReport = url.pathname.match(/^\/me\/provider\/reviews\/([^/]+)\/report$/);
  if (salonReport && req.method === 'POST') {
    if (!['owner', 'manager'].includes(roleOf(req))) {
      return json(res, 403, { error: 'forbidden' });
    }
    return json(res, 200, { status: 'reported' });
  }
  const pubReviews = url.pathname.match(/^\/providers\/([^/]+)\/reviews$/);
  // A5w's salon: the public list as A5-api answers it — paged, newest first,
  // the whole salon's `summary` on every page.
  if (pubReviews && pubReviews[1] === TEAM_SALON.id) {
    if (avisMode === 'gone') return json(res, 404, { error: 'not_found' });
    const page = Math.max(1, Number(url.searchParams.get('page')) || 1);
    const size = Math.min(50, Math.max(1, Number(url.searchParams.get('pageSize')) || 20));
    if (avisMode === 'fail' && page > 1) return json(res, 500, { error: 'server_error' });
    const from = avisMode === 'repeat' ? 0 : (page - 1) * size;
    const split = { 5: 0, 4: 0, 3: 0, 2: 0, 1: 0 };
    for (const r of TEAM_REVIEWS) split[r.rating] += 1;
    return json(res, 200, {
      items: TEAM_REVIEWS.slice(from, from + size),
      page,
      pageSize: size,
      total: TEAM_REVIEWS.length,
      summary: { average: 4.2, count: TEAM_REVIEWS.length, distribution: split },
    });
  }
  if (pubReviews && !['p1', 'p2'].includes(pubReviews[1])) {
    return json(res, 404, { error: 'not_found' });
  }
  if (url.pathname === '/me/provider/reviews' || pubReviews) {
    return json(res, 200, {
      items: [
        {
          id: 'r1',
          providerId: 'p1',
          userId: 'u1',
          userName: 'Awa',
          rating: 5,
          text: 'Service impeccable.',
          serviceName: 'Tresses',
          artistName: 'Awa',
          createdAt: '2026-06-01T10:00:00.000Z',
        },
        {
          id: 'r2',
          providerId: 'p1',
          userId: 'u3',
          userName: 'Mariam',
          rating: 4,
          text: 'Très bon accueil.',
          photoUrls: ['https://cdn.stub/avis1.jpg'],
          createdAt: '2026-06-15T10:00:00.000Z',
        },
      ],
      page: 1,
      pageSize: 50,
      total: 2,
      // The salon's own read carries the whole salon's card
      // (docs/design/salon-reviews-summary.md); the public list does not.
      ...(url.pathname === '/me/provider/reviews'
        ? {
            summary: {
              average: 4.5,
              count: 2,
              distribution: { 5: 1, 4: 1, 3: 0, 2: 0, 1: 0 },
            },
          }
        : {}),
    });
  }
  if (url.pathname.match(/^\/providers\/[^/]+\/gallery$/)) {
    if (req.method === 'PUT') {
      const body = await readBody(req);
      proProvider.imageUrls = (body.imageUrls ?? []).map(promoted);
      return json(res, 200, { imageUrls: proProvider.imageUrls });
    }
    return json(res, 200, { imageUrls: proProvider.imageUrls ?? [] });
  }
  if (url.pathname.match(/^\/providers\/[^/]+\/before-after$/)) {
    if (req.method === 'PUT') {
      const body = await readBody(req);
      proProvider.beforeAfters = (body.beforeAfters ?? []).map((p) => ({
        ...p,
        before: promoted(p.before),
        after: promoted(p.after),
      }));
      // `{ beforeAfters }`, as the API answers (it was the bare list here).
      return json(res, 200, { beforeAfters: proProvider.beforeAfters });
    }
    return json(res, 200, proProvider.beforeAfters ?? []);
  }
  // acompte (7.3e-i) — deposit policy GET/PUT.
  if (url.pathname.match(/^\/providers\/[^/]+\/deposit-policy$/)) {
    if (req.method === 'PUT') {
      const body = await readBody(req);
      proProvider.depositPolicy = body;
      return json(res, 200, body);
    }
    return json(
      res,
      200,
      proProvider.depositPolicy ?? {
        depositRequired: false,
        depositPercentage: 0,
        cancellationWindowHours: 24,
      },
    );
  }
  // catalogue artists CRUD (7.3b)
  const artMatch = url.pathname.match(
    /^\/providers\/[^/]+\/artists(?:\/([^/]+))?$/,
  );
  if (artMatch) {
    const aid = artMatch[1];
    proProvider.artists = proProvider.artists ?? [];
    if (req.method === 'POST') {
      const body = await readBody(req);
      if (typeof body.imageUrl === 'string') body.imageUrl = promoted(body.imageUrl);
      const created = { id: `art${++artSeq}`, providerId: 'p1', ...body };
      proProvider.artists.push(created);
      return json(res, 201, created);
    }
    if (req.method === 'PATCH' && aid) {
      const body = await readBody(req);
      const a = proProvider.artists.find((x) => x.id === aid);
      if (!a) return json(res, 404, { error: 'not_found' });
      if (typeof body.imageUrl === 'string') body.imageUrl = promoted(body.imageUrl);
      Object.assign(a, body);
      return json(res, 200, a);
    }
    if (req.method === 'DELETE' && aid) {
      proProvider.artists = proProvider.artists.filter((x) => x.id !== aid);
      res.writeHead(204);
      return res.end();
    }
    return json(res, 404, { error: 'not_found' });
  }
  const apptMatch = url.pathname.match(
    /^\/appointments(?:\/([^/]+)(?:\/([^/]+))?)?$/,
  );
  if (apptMatch) {
    const [, id, sub] = apptMatch;
    if (!id) {
      if (req.method === 'POST') {
        const b = await readBody(req);
        const key = req.headers['idempotency-key'];
        if (key && keptBookings.has(key)) {
          res.writeHead(201, {
            'content-type': 'application/json',
            'idempotent-replayed': 'true',
          });
          return res.end(JSON.stringify(keptBookings.get(key)));
        }
        const deposit = b.providerId === 'p2' ? 7500 : 0;
        const booked = {
          id: 'appt1',
          status: 'pending',
          totalPrice: 15000,
          depositAmount: deposit,
          balanceDue: 15000 - deposit,
        };
        if (key) {
          keptBookings.set(key, booked);
          bookingsByKey.set(key, (bookingsByKey.get(key) ?? 0) + 1);
        }
        return json(res, 201, booked);
      }
      // Provider list (M7) vs consumer list (M6), split by token. Team
      // access R5b: staff (own-scope) sees only THEIR artist's rows —
      // pstaff1 stays OUT of the owner list so the pre-R5b count
      // assertions hold. R6c: a selected non-p1 salon starts empty.
      const listSalon = url.searchParams.get('salonId');
      if (isPro(req) && listSalon && listSalon !== 'p1') {
        return json(res, 200, { items: [], page: 1, pageSize: 0, total: 0 });
      }
      const items = isPro(req)
        ? isFreshLists(req)
          ? [freshAppt()]
          : roleOf(req) === 'staff'
            ? [proAppt('pstaff1')]
            : [proAppt('pappt1')]
        : [
            consumerAppt('appt1'),
            consumerAppt('appt2'),
            consumerAppt('appt3'),
            consumerAppt('appt4'),
            // The booking at a salon that stopped — the case the whole slice
            // exists for.
            consumerAppt('appt5'),
            // A1w: « Passés » — not confirmed, absent, completed.
            consumerAppt('appt6'),
            consumerAppt('appt7'),
            consumerAppt('appt8'),
          ];
      return json(res, 200, {
        items,
        page: 1,
        pageSize: items.length,
        total: items.length,
      });
    }
    if (!sub) {
      // GET /appointments/{id}, by role as the server answers it (decision
      // 297): a salon's carries the number the client gave, which no list
      // does, and a Collaborateur reads their own bookings only. The bookings
      // of the lists, no more: `pj2`'s page stays a 404 (see the journal).
      if (isPro(req)) {
        if (roleOf(req) === 'staff' && id !== 'pstaff1') {
          return json(res, 403, { error: 'forbidden' });
        }
        if (!['pappt1', 'pstaff1', 'pfresh'].includes(id)) {
          return json(res, 404, { error: 'not_found' });
        }
        return json(res, 200, {
          ...(id === 'pfresh' ? freshAppt() : proAppt(id)),
          clientContact: { phone: '+2250700000101', verified: false },
        });
      }
      return json(res, 200, consumerAppt(id));
    }
    if (sub === 'cancel') {
      cancelled.add(id);
      return json(res, 200, consumerAppt(id));
    }
    if (sub === 'review') {
      return json(res, 200, { id, rating: 5 });
    }
    if (sub === 'deposit' && req.method === 'POST') {
      const b = await readBody(req);
      if (!b.screenshotKey) return json(res, 400, { error: 'invalid_input' });
      // B12.15: the two refusals for good, as the server answers them.
      if (DEPOSIT_REFUSED[id]) return json(res, 409, { error: DEPOSIT_REFUSED[id] });
      return json(res, 200, {
        ...consumerAppt(id),
        depositScreenshotUrl: 'https://cdn.stub/deposit.jpg',
      });
    }
    if (sub === 'deposit-screenshot') {
      // On the fixture host the specs fulfil with a pixel (axe.spec.ts's
      // PIXEL): the pro panel renders the screenshot as an <img>, and an
      // unresolvable host would show « Capture indisponible » instead.
      return json(res, 200, { url: 'https://cdn.stub/deposit/u2/proof.jpg' });
    }
    // Team access R5b (T40): staff may only complete/no-show THEIR OWN
    // bookings; accept/reject/arrive/reschedule are whole-journal acts.
    const staffCaller = roleOf(req) === 'staff';
    if (
      staffCaller &&
      ['arrive', 'reschedule', 'accept', 'reject'].includes(sub)
    ) {
      return json(res, 403, { error: 'forbidden' });
    }
    if (sub === 'arrive') {
      proArrived[id] = new Date().toISOString();
      return json(res, 200, proAppt(id));
    }
    if (sub === 'reschedule') {
      // Accept the move; a 10:00 target simulates a taken slot (409).
      const b = await readBody(req);
      if ((b.newDateTime || '').includes('T10:00')) {
        return json(res, 409, { error: 'slot_unavailable' });
      }
      return json(res, 200, proAppt(id));
    }
    if (PRO_TRANSITION[sub]) {
      if (staffCaller && id !== 'pstaff1') {
        return json(res, 403, { error: 'forbidden' });
      }
      proStatus[id] = PRO_TRANSITION[sub];
      return json(res, 200, proAppt(id));
    }
    return json(res, 404, { error: 'not_found' });
  }
  // single provider: GET (enrichment, const) · PATCH (profil 7.3e-i, pro copy).
  const provMatch = url.pathname.match(/^\/providers\/([^/]+)$/);
  if (provMatch) {
    if (req.method === 'PATCH') {
      const body = await readBody(req);
      if (typeof body.logoUrl === 'string') {
        body.logoUrl = body.logoUrl === '' ? null : promoted(body.logoUrl);
      }
      Object.assign(proProvider, body);
      return json(res, 200, proProvider);
    }
    if (provMatch[1] === 'p1') return json(res, 200, provider);
    if (provMatch[1] === 'p2') return json(res, 200, depositProvider);
    // `p3` (draft) and `p4` (suspended) fall through to the 404 below: the
    // stub models the CLOSED backend of Decision C, one PR before it lands.
    // That is what makes this suite the proof that the closure is survivable —
    // every account assertion below runs against a server that already refuses
    // to serve those salons publicly.
    return json(res, 404, { error: 'not_found' });
  }
  return json(res, 404, { error: 'not_found' });
}).listen(port, () => {
  // eslint-disable-next-line no-console
  console.log(`stub-api on :${port}`);
});
