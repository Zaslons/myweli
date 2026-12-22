'use client';

import Link from 'next/link';
import { EmptyState } from '../EmptyState';
import { ErrorState } from '../ErrorState';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import {
  type Appointment,
  type Tab,
  TABS,
  bookingsForTab,
  salonStoppedMessageFor,
} from '../../lib/account/appointments';
import {
  type Me,
  addFavorite,
  getFavorites,
  getMe,
  listAppointments,
  deleteAccount,
  logout,
  updateName,
  removeFavorite,
} from '../../lib/api/account';
import { loadFailure, loadFailureMessage, type LoadFailure } from '../../lib/api/load-failure';
import { NO_CONNECTION_MESSAGE, writeFailureMessage } from '../../lib/api/network';
import type { Provider } from '../../lib/api/providers';
import { updateContactPhone } from '../../lib/auth/client';
import { useFieldErrors } from '../../lib/forms/useFieldErrors';
import { PHONE_INVALID, normalizePhone, phoneFieldError } from '../../lib/phone';
import { SUPPORT } from '../../lib/support';
import { Button } from '../Button';
import { SkeletonRows } from '../Skeleton';
import { TextField } from '../TextField';
import { OpenInAppButton } from '../OpenInAppButton';
import { PhoneField } from '../PhoneField';
import { CARD_SIZES, ProviderCard } from '../provider/ProviderCard';
import { AppointmentCard } from './AppointmentCard';
import { PastBookings } from './PastBookings';
import type { IconName } from '../Icon';
import { Tabs } from '../Tabs';
import { Toast } from '../Toast';
import { useToast } from '../../lib/useToast';
import { announceFavorite, FAVORITE_REMOVED } from '../../lib/account/favorite-toast';
import { BreakableEmail } from '../BreakableEmail';

const PROVIDER_LABELS: Record<string, string> = {
  google: 'Connecté via Google',
  apple: 'Connecté via Apple',
  email: 'Connecté via e-mail',
  phone: 'Connecté via téléphone',
};

/// Each tab's own empty state (docs/design/web-account-bookings-truth.md §2.5,
/// decision 184). One sentence for all three read, under an empty « Annulés »,
/// as if a cancelled booking were something to look forward to.
const EMPTY_TAB: Record<
  Tab,
  { icon: IconName; title: string; description: string; discover: boolean }
> = {
  upcoming: {
    icon: 'event',
    title: 'Aucun rendez-vous',
    description: 'Vos réservations apparaîtront ici.',
    discover: true,
  },
  // Decision 169's words, already the app's.
  past: {
    icon: 'event',
    title: 'Aucun rendez-vous passé',
    description: 'Vos rendez-vous passés apparaîtront ici.',
    discover: true,
  },
  // An empty cancelled list leaves nothing to do: no link.
  cancelled: {
    icon: 'cancellation',
    title: 'Aucun rendez-vous annulé',
    description: 'Vos rendez-vous annulés apparaîtront ici.',
    discover: false,
  },
};

/// The contact phone's check — the shared rule, required (an empty number is
/// not a contact). A module constant: useFieldErrors keys its callbacks on
/// this object's identity.
const CONTACT_PHONE_CHECK = {
  phone: (v: string) => phoneFieldError(v, { required: true }),
};

export function AccountClient() {
  const router = useRouter();
  const [me, setMe] = useState<Me | null>(null);
  const [items, setItems] = useState<Appointment[]>([]);
  const [favorites, setFavorites] = useState<Provider[]>([]);
  // The favorites read failed: the section says so — never « Aucun favori »
  // to someone who has some (docs/design/web-consumer-network-failure.md §3.2).
  const [favoritesFailed, setFavoritesFailed] = useState<LoadFailure | false>(false);
  // « Retirer des favoris » in flight: those cards are HIDDEN, not dropped —
  // `favorites` loses one only on a success, so a failure brings back that
  // card at its place (docs/design/web-consumer-optimistic-revert.md §3.2 ①).
  const [removing, setRemoving] = useState<ReadonlySet<string>>(new Set());
  // A failed removal's sentence, under its card.
  const [favErrors, setFavErrors] = useState<Record<string, string | undefined>>({});
  const [favRefocus, setFavRefocus] = useState<{ id: string } | null>(null);
  const { toast, show, dismiss } = useToast();
  const removeButtons = useRef(new Map<string, HTMLButtonElement>());
  const [tab, setTab] = useState<Tab>('upcoming');
  // The page's one instant (§2.1), taken when the bookings arrive: the tabs,
  // the chips and the summary read the same clock, and a booking whose time
  // passes while the page is open moves on the next load, as in the app.
  const [now, setNow] = useState<Date>(() => new Date());
  const [loading, setLoading] = useState(true);
  const [reloadKey, setReloadKey] = useState(0);
  const [error, setError] = useState(false);
  const [logoutBusy, setLogoutBusy] = useState(false);
  const [logoutError, setLogoutError] = useState<string | null>(null);
  const logoutRef = useRef<HTMLButtonElement>(null);
  // Contact-phone edit (auth overhaul: phone is contact data, not the login).
  const [editingPhone, setEditingPhone] = useState(false);
  const [editingName, setEditingName] = useState(false);
  const [nameDraft, setNameDraft] = useState('');
  const [nameBusy, setNameBusy] = useState(false);
  const [nameError, setNameError] = useState<string | null>(null);
  const nameOkRef = useRef<HTMLButtonElement>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [deleteText, setDeleteText] = useState('');
  const [deleteBusy, setDeleteBusy] = useState(false);
  const [deleteError, setDeleteError] = useState<string | null>(null);
  const [phoneDraft, setPhoneDraft] = useState('');
  const [phoneBusy, setPhoneBusy] = useState(false);
  // The number's failure line: « Pas de connexion » when nothing answered,
  // like the name beside it (docs/design/app-failure-messages.md §2.2).
  const [phoneError, setPhoneError] = useState<string | null>(null);
  // The draft's fault answers UNDER the field, on submit (§14 rules 1/2/5 —
  // docs/design/phone-leftovers.md §4); « Enregistrer » used to grey out on
  // bare `isPossiblePhoneNumber`, with no word.
  const phoneFields = useFieldErrors(CONTACT_PHONE_CHECK);

  useEffect(() => {
    let active = true;
    (async () => {
      const m = await getMe();
      if (m.status === 401) {
        router.replace('/connexion?returnTo=/mon-compte');
        return;
      }
      // The page is its error state already: no more calls, each of which would
      // ask again for a session the API could not renew.
      const a = m.status === 200 ? await listAppointments() : undefined;
      const f = a?.status === 200 ? await getFavorites() : undefined;
      if (!active) return;
      if (a?.status !== 200 || !f) {
        setError(true);
        setLoading(false);
        return;
      }
      setMe(m.user ?? null);
      setItems(a.items);
      setNow(new Date());
      setFavorites(f.favorites);
      // Why, when it failed: no answer is « Pas de connexion »
      // (docs/design/app-failure-messages.md §2.2).
      setFavoritesFailed(f.status === 200 ? false : loadFailure(f.status));
      setLoading(false);
    })();
    return () => {
      active = false;
    };
  }, [router, reloadKey]);

  /// Optimistic, and undone on a failure (§3.2 ①): the card hides at once and
  /// leaves `favorites` only once the server agreed. Undo is this ONE card at
  /// its own place — never a snapshot laid over another removal that worked
  /// (SYSTEM §15).
  async function removeFav(id: string) {
    // Where it stood, for « Annuler » (B5.4): back at its place.
    const index = favorites.findIndex((x) => x.id === id);
    const removed = favorites[index];
    setRemoving((cur) => new Set(cur).add(id));
    const r = await removeFavorite(id);
    setRemoving((cur) => {
      const next = new Set(cur);
      next.delete(id);
      return next;
    });
    if (r.ok) {
      setFavorites((f) => f.filter((x) => x.id !== id));
      // The card went in silence; the app's favourites row says it, with
      // « Annuler » (Q4, docs/design/web-client-polish.md §2.4).
      if (removed) {
        // No « Annuler » for a salon that stopped: `FavoritesService.add` refuses a
        // hidden salon, so it could only fail (docs/design/web-swiss-cards.md, decision 3).
        if (salonStoppedMessageFor(removed.status)) {
          show(FAVORITE_REMOVED, 'success');
        } else {
          announceFavorite(show, dismiss, false, () => void restoreFav(removed, index));
        }
      }
      return;
    }
    setFavErrors((e) => ({ ...e, [id]: writeFailureMessage(r.status) }));
    setFavRefocus({ id });
  }

  /// « Annuler »: written again, then the card comes back where it stood. A
  /// failure has no card to stand under — the toast says it.
  async function restoreFav(p: Provider, index: number) {
    const r = await addFavorite(p.id);
    if (!r.ok) {
      show(writeFailureMessage(r.status), 'error');
      return;
    }
    setFavorites((cur) =>
      cur.some((x) => x.id === p.id)
        ? cur
        : [...cur.slice(0, index), p, ...cur.slice(index)],
    );
  }

  // The card was unmounted while its removal was out, and focus went with
  // it: back on that card's « Retirer des favoris » — never stolen from
  // elsewhere.
  useEffect(() => {
    if (!favRefocus) return;
    const active = document.activeElement;
    if (!active || active === document.body) {
      removeButtons.current.get(favRefocus.id)?.focus();
    }
  }, [favRefocus]);

  // « OK » was disabled while the name was out, which can drop focus to
  // <body>: back on it with the failure, never stolen from elsewhere.
  useEffect(() => {
    if (!nameError) return;
    const active = document.activeElement;
    if (!active || active === document.body) nameOkRef.current?.focus();
  }, [nameError]);

  // The button was disabled while the call was out, which can drop focus to
  // <body>: put it back on the retry, never steal it from elsewhere.
  useEffect(() => {
    if (!logoutError) return;
    const active = document.activeElement;
    if (!active || active === document.body) logoutRef.current?.focus();
  }, [logoutError]);

  /// The session is httpOnly cookies only the logout RESPONSE can clear: the
  /// page goes only once it came back OK (`ProLogoutButton`'s rule). A failed
  /// call stays, says so and gives the button back — a signed-out-looking
  /// home over a live session is the next person's way into this account.
  async function onLogout() {
    setLogoutBusy(true);
    setLogoutError(null);
    const outcome = await logout();
    if (outcome === 'ok') {
      // Busy until the page goes: home replaces this one.
      router.replace('/');
      return;
    }
    setLogoutError(
      outcome === 'offline'
        ? NO_CONNECTION_MESSAGE
        : 'Une erreur est survenue. Réessayez.',
    );
    setLogoutBusy(false);
  }

  async function savePhone() {
    // The last save's failure line goes first: a save stopped at the field
    // below must not keep it under the new fault.
    setPhoneError(null);
    if (!phoneFields.validate({ phone: phoneDraft })) return;
    // What is checked is what crosses.
    const phone = normalizePhone(phoneDraft);
    setPhoneBusy(true);
    const r = await updateContactPhone(phone);
    setPhoneBusy(false);
    if (!r.ok) {
      // The server's own verdict on the number belongs to the field too.
      if (r.error === 'invalid_phone') phoneFields.set('phone', PHONE_INVALID);
      else setPhoneError(writeFailureMessage(r.status, 'L’enregistrement a échoué. Réessayez.'));
      return;
    }
    setMe((m) => (m ? { ...m, phoneNumber: phone, phoneVerified: false } : m));
    setEditingPhone(false);
  }

  if (loading) return <SkeletonRows count={4} className="mt-l" />;
  if (error) {
    return (
      <ErrorState
        onRetry={() => { setError(false); setLoading(true); setReloadKey((k) => k + 1); }}
      />
    );
  }

  async function saveName() {
    setNameError(null);
    setNameBusy(true);
    const r = await updateName(nameDraft.trim());
    setNameBusy(false);
    if (!r.ok) {
      // The phone row's sentence, in the same card (§3.1).
      setNameError(
        writeFailureMessage(r.status, 'L’enregistrement a échoué. Réessayez.'),
      );
      return;
    }
    setMe((m) => (m ? { ...m, name: nameDraft.trim() } : m));
    setEditingName(false);
  }

  /// Parity 11.1 — the app's flow: type SUPPRIMER, definitive delete; the
  /// session ends and the CRM identity is anonymized server-side (T48).
  async function onDelete() {
    setDeleteBusy(true);
    setDeleteError(null);
    const r = await deleteAccount();
    setDeleteBusy(false);
    if (!r.ok) {
      setDeleteError(
        r.error === 'future_bookings'
          ? 'Annulez vos rendez-vous à venir avant de supprimer votre compte.'
          : writeFailureMessage(r.status, 'La suppression a échoué. Réessayez.'),
      );
      return;
    }
    router.replace('/');
  }

  const shown = bookingsForTab(items, tab, now);
  const empty = EMPTY_TAB[tab];
  const shownFavorites = favorites.filter((f) => !removing.has(f.id));

  return (
    <div>
      <section className="rounded-xl border border-border bg-secondary p-m">
        {/* B11: both identity rows in this section are `justify-between` with a
            value on the left and « Modifier » on the right, and neither could
            wrap or had ANY gap — so at 320 the phone row measured 262 of 254
            and the two items could touch at any width. `gap-s` is also
            SYSTEM.md §13.2's ≥8px adjacency floor, which a bare
            `justify-between` never guaranteed. This row is the latent twin: it
            did not fire, because the seeded name is shorter than the phone. */}
        <div className="flex flex-wrap items-center justify-between gap-s">
          {/* `min-w-0`: a flex item, so only with it can an address with a
              piece wider than the line narrow it (WEB-SYSTEM §9). */}
          <div className="min-w-0">
            {editingName ? (
              <>
                <div className="flex flex-wrap items-center gap-s">
                  <TextField
                    label="Nom"
                    hideLabel
                    value={nameDraft}
                    onChange={(e) => setNameDraft(e.target.value)}
                  />
                  <Button
                    ref={nameOkRef}
                    disabled={nameBusy || !nameDraft.trim()}
                    onClick={saveName}
                  >
                    OK
                  </Button>
                  <button
                    type="button"
                    className="text-bodyMedium text-textTertiary underline"
                    onClick={() => setEditingName(false)}
                  >
                    Annuler
                  </button>
                </div>
                {nameError ? (
                  <p role="alert" className="mt-xs text-bodyMedium text-error">
                    {nameError}
                  </p>
                ) : null}
              </>
            ) : (
              <p className="flex items-center gap-s font-medium text-textPrimary">
                {me?.name ?? 'Mon compte'}
                <button
                  type="button"
                  aria-label="Modifier le nom"
                  className="text-bodyMedium font-normal text-textTertiary underline"
                  onClick={() => {
                    setNameDraft(me?.name ?? '');
                    setNameError(null);
                    setEditingName(true);
                  }}
                >
                  Modifier
                </button>
              </p>
            )}
            {me?.email ? (
              <p className="text-bodyMedium text-textTertiary">
                <BreakableEmail address={me.email} />
              </p>
            ) : null}
            {me?.authProvider && PROVIDER_LABELS[me.authProvider] ? (
              <p className="text-bodySmall text-textTertiary">
                {PROVIDER_LABELS[me.authProvider]}
              </p>
            ) : null}
          </div>
          <div>
            <Button
              ref={logoutRef}
              variant="secondary"
              isLoading={logoutBusy}
              onClick={onLogout}
            >
              Se déconnecter
            </Button>
            {logoutError ? (
              <p role="alert" className="mt-xs text-bodySmall text-error">
                {logoutError}
              </p>
            ) : null}
          </div>
        </div>
        <div className="mt-m border-t border-divider pt-m">
          {editingPhone ? (
            <div className="flex flex-col gap-s">
              <p className="text-bodyMedium text-textSecondary">
                Numéro pour que le salon vous contacte :
              </p>
              <PhoneField
                onChange={(v) => {
                  setPhoneDraft(v);
                  phoneFields.revalidate('phone', v);
                }}
                initialValue={me?.phoneNumber ?? undefined}
                error={phoneFields.errors.phone}
              />
              <div className="flex gap-s">
                <Button disabled={phoneBusy} onClick={savePhone}>
                  Enregistrer
                </Button>
                <Button
                  variant="secondary"
                  onClick={() => setEditingPhone(false)}
                >
                  Annuler
                </Button>
              </div>
              {phoneError ? (
                <p role="alert" className="text-bodyMedium text-error">
                  {phoneError}
                </p>
              ) : null}
            </div>
          ) : (
            <div className="flex flex-wrap items-center justify-between gap-s">
              <div>
                <p className="text-bodyMedium text-textPrimary">
                  {me?.phoneNumber ?? 'Aucun numéro de contact'}
                </p>
                {me?.phoneNumber && !me.phoneVerified ? (
                  <p className="text-bodySmall text-textTertiary">Non vérifié</p>
                ) : null}
              </div>
              <button
                type="button"
                onClick={() => {
                  setPhoneDraft(me?.phoneNumber ?? '');
                  // A fault from an abandoned edit is about a draft that is gone.
                  phoneFields.clear();
                  setPhoneError(null);
                  setEditingPhone(true);
                }}
                className="text-bodyMedium text-textPrimary underline"
              >
                Modifier
              </button>
            </div>
          )}
        </div>
      </section>

      {/* §2.6 (decision 185): the bookings were the one block of this page
          with no title, and « Passés »'s month headings (h3) need an h2 above
          them — without it they would follow the shell's h1 directly. */}
      <section className="mt-l">
        <h2 className="text-titleLarge font-semibold text-textPrimary">
          Mes rendez-vous
        </h2>
        <Tabs
          label="Filtrer mes rendez-vous"
          className="mt-s"
          value={tab}
          onChange={setTab}
          items={TABS}
        />

        <div className="mt-m">
          {shown.length === 0 ? (
            <EmptyState
              icon={empty.icon}
              title={empty.title}
              description={empty.description}
              action={
                empty.discover ? (
                  <Link href="/" className="text-bodyMedium text-textPrimary underline">
                    Découvrir des salons
                  </Link>
                ) : undefined
              }
            />
          ) : tab === 'past' ? (
            <PastBookings items={shown} now={now} />
          ) : (
            <ul className="space-y-s">
              {shown.map((a) => (
                <li key={a.id}>
                  <AppointmentCard appt={a} now={now} />
                </li>
              ))}
            </ul>
          )}
        </div>
      </section>

      <section className="mt-l">
        <h2 className="text-titleLarge font-semibold text-textPrimary">Favoris</h2>
        {favoritesFailed ? (
          <ErrorState
            className="mt-s"
            message={loadFailureMessage(favoritesFailed, 'Favoris indisponibles.')}
            onRetry={() => { setLoading(true); setReloadKey((k) => k + 1); }}
          />
        ) : shownFavorites.length === 0 ? (
          <EmptyState
            className="mt-s"
            icon="search"
            title="Aucun favori"
            description="Ajoutez vos salons préférés avec le ♥ pour les retrouver ici."
            action={
              <Link href="/" className="text-bodyMedium text-textPrimary underline">
                Découvrir des salons
              </Link>
            }
          />
        ) : (
          <div className="mt-m grid grid-cols-1 gap-m sm:grid-cols-2 lg:grid-cols-3">
            {shownFavorites.map((f) => {
              // A salon that stopped is MARKED, not dropped. This list used to
              // be hydrated by fetching each favorite from the PUBLIC route
              // and filtering the failures away, so a stopped salon silently
              // left the list — and if it was the only one, the page said
              // « Aucun favori » to someone who had one. « Retirer des
              // favoris » stays: it is the one action that still helps.
              const stopped = salonStoppedMessageFor(f.status);
              return (
                <div key={f.id}>
                  {/* Rows below `sm`, so support and account deletion move down 64px, not
                      1186px; tiles from `sm`. A stopped salon is not a link: it would end on
                      a 404 (docs/design/web-swiss-cards.md, decision 3). */}
                  <ProviderCard
                    provider={f}
                    layout="rowOnPhone"
                    imageSizes={CARD_SIZES.account}
                    linked={!stopped}
                  />
                  {stopped ? (
                    <p className="mt-xs text-bodySmall text-textSecondary">
                      {stopped}
                    </p>
                  ) : null}
                  <button
                    ref={(el) => {
                      if (el) removeButtons.current.set(f.id, el);
                      else removeButtons.current.delete(f.id);
                    }}
                    type="button"
                    onClick={() => removeFav(f.id)}
                    className="mt-xs inline-flex min-h-12 items-center text-bodyMedium text-textTertiary underline"
                  >
                    Retirer des favoris
                  </button>
                  {favErrors[f.id] ? (
                    <p role="alert" className="mt-xs text-bodyMedium text-error">
                      {favErrors[f.id]}
                    </p>
                  ) : null}
                </div>
              );
            })}
          </div>
        )}
      </section>

      {/* Notifications (parity 5.1/5.2) */}
      <Link
        href="/mon-compte/notifications"
        className="mt-l flex items-center justify-between rounded-xl border border-border bg-secondary p-m text-bodyLarge text-textPrimary hover:bg-surfaceVariant"
      >
        <span>Notifications</span>
        <span className="text-textTertiary">›</span>
      </Link>

      {/* Aide & Support (parity 15.2).
          It used to render ONLY when a WhatsApp number existed — and the number
          is unset in every build, so this row has never once appeared, while
          three legal documents name it as the contact of record. It now points
          at /support, which always carries an address. */}
      <Link
        href={SUPPORT.path}
        className="mt-s flex items-center justify-between rounded-xl border border-border bg-secondary p-m text-bodyLarge text-textPrimary hover:bg-surfaceVariant"
      >
        <span>Aide &amp; Support</span>
        <span className="text-textTertiary">›</span>
      </Link>

      {/* Confidentialité (parity 11.1/11.2 — AUTH-004/005 on web) */}
      <section className="mt-l rounded-xl border border-border bg-secondary p-m">
        {/* One word, 291 px at 44 px in a 254 px column at Android's 200 %:
            it hyphenates (`lang="fr"`), and breaks without a hyphen where a
            browser has no French hyphenation (the 404's remedy,
            web-funnel-doubled-text.md §5). */}
        <h2 className="break-words text-titleLarge font-semibold text-textPrimary hyphens-auto">
          Confidentialité
        </h2>
        {/* Wraps, and the link may narrow (WEB-SYSTEM §9 rule 1): it was
            `shrink-0`, so at Android's 200 % it alone was 289 px in a 254 px
            row and the page grew to 466 px, and at normal text the sentence
            got what it left, 91 px and 8 lines
            (docs/design/web-dialogs-toast-doubled-text.md §2.1). */}
        <div className="mt-s flex flex-wrap items-center justify-between gap-x-m gap-y-s">
          <p className="text-bodyLarge text-textSecondary">
            Recevoir une copie de vos données (profil, rendez-vous, favoris).
          </p>
          <Link
            href="/mon-compte/donnees"
            className="text-bodyMedium text-textPrimary underline"
          >
            Exporter mes données
          </Link>
        </div>
        <div className="mt-m border-t border-divider pt-m">
          {!confirmDelete ? (
            <button
              type="button"
              onClick={() => {
                setConfirmDelete(true);
                setDeleteText('');
              }}
              className="text-bodyMedium text-error underline"
            >
              Supprimer mon compte
            </button>
          ) : (
            <div className="rounded-lg bg-surface p-m">
              <p className="text-bodyLarge text-textPrimary">
                Cette action est définitive. Votre profil, vos favoris et vos
                notifications sont supprimés ; vos rendez-vous et vos avis
                restent chez le salon, sans votre nom. Pensez à exporter vos
                données avant.
              </p>
              <p className="mt-s text-bodySmall text-textTertiary">
                Tapez SUPPRIMER pour confirmer
              </p>
              <div className="mt-xs flex flex-wrap items-center gap-s">
                <TextField
                  label="Confirmation de suppression"
                  hideLabel
                  value={deleteText}
                  onChange={(e) => setDeleteText(e.target.value)}
                  placeholder="SUPPRIMER"
                />
                <Button
                  disabled={
                    deleteBusy ||
                    deleteText.trim().toUpperCase() !== 'SUPPRIMER'
                  }
                  onClick={onDelete}
                >
                  Supprimer définitivement
                </Button>
                <button
                  type="button"
                  className="text-bodyMedium text-textTertiary underline"
                  onClick={() => setConfirmDelete(false)}
                >
                  Annuler
                </button>
              </div>
              {deleteError ? (
                <p role="alert" className="mt-s text-bodyMedium text-error">
                  {deleteError}
                </p>
              ) : null}
            </div>
          )}
        </div>
      </section>

      <div className="mt-l">
        <OpenInAppButton />
      </div>
      <Toast toast={toast} />
    </div>
  );
}
