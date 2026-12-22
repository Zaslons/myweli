'use client';

import Link from 'next/link';
import { DataTable } from '../DataTable';
import { Chip, ChipButton } from '../Chip';
import { EmptyState } from '../EmptyState';
import { ErrorState } from '../ErrorState';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import { GENERIC_ERROR_MESSAGE, writeFailureMessage } from '../../lib/api/network';
import { addClient, getMyProvider, listClients } from '../../lib/api/pro';
import { loadFailure, loadFailureMessage, type LoadFailure } from '../../lib/api/load-failure';
import {
  PRESET_TAGS,
  type SalonClientListItem,
  maskPhone,
  noShowBadge,
  noShowLabel,
} from '../../lib/pro/clients';
import { deName, formatDateFr } from '../../lib/format';
import { useFieldErrors } from '../../lib/forms/useFieldErrors';
import {
  PHONE_INVALID,
  normalizePhone,
  phoneFieldError,
} from '../../lib/phone';
import { Button } from '../Button';
import { SkeletonRows } from '../Skeleton';
import { Modal } from '../Modal';
import { PhoneField } from '../PhoneField';
import { TextField } from '../TextField';

/// Module `clients` C1b — the salon client base at /pro/clients
/// (docs/design/clients-c1.md §6). Derived from bookings; search + tag
/// filter server-side; « Charger plus » pagination; add-client modal with
/// 409 dedupe → the existing card.
export function ClientsClient() {
  const router = useRouter();
  const [providerId, setProviderId] = useState<string | null>(null);
  // The active salon's timezone (multi-pays MP3) — visit dates render in
  // SALON time.
  const [salonTz, setSalonTz] = useState<string | undefined>(undefined);
  const [items, setItems] = useState<SalonClientListItem[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [availableTags, setAvailableTags] = useState<string[]>(PRESET_TAGS);
  const [query, setQuery] = useState('');
  const [tag, setTag] = useState('');
  const [loading, setLoading] = useState(true);
  const [reloadKey, setReloadKey] = useState(0);
  const [error, setError] = useState<LoadFailure | false>(false);
  const [adding, setAdding] = useState(false);
  const debounce = useRef<ReturnType<typeof setTimeout> | null>(null);

  const load = useCallback(
    async (pid: string, opts: { query: string; tag: string; page: number }) => {
      // An explicit load supersedes any pending debounced search — the
      // review raced a stale filtered response over the cleared list.
      if (debounce.current) clearTimeout(debounce.current);
      const r = await listClients(pid, {
        query: opts.query || undefined,
        tag: opts.tag || undefined,
        page: opts.page,
      });
      if (r.status === 401) {
        router.replace('/pro/connexion');
        return;
      }
      if (r.status !== 200 || !r.list) {
        setError(loadFailure(r.status));
        setLoading(false);
        return;
      }
      setItems((prev) =>
        opts.page > 1 ? [...prev, ...r.list!.items] : r.list!.items,
      );
      setTotal(r.list.total);
      if (r.list.availableTags?.length) setAvailableTags(r.list.availableTags);
      setPage(opts.page);
      setError(false);
      setLoading(false);
    },
    [router],
  );

  useEffect(() => {
    (async () => {
      const me = await getMyProvider();
      if (me.status === 401) {
        router.replace('/pro/connexion');
        return;
      }
      if (me.status !== 200 || !me.profile) {
        setError(loadFailure(me.status));
        setLoading(false);
        return;
      }
      const pid = me.profile.provider.id;
      setProviderId(pid);
      setSalonTz(me.profile.provider.timezone ?? undefined);
      await load(pid, { query: '', tag: '', page: 1 });
    })();
  }, [router, load, reloadKey]);

  function search(next: string) {
    setQuery(next);
    if (!providerId) return;
    if (debounce.current) clearTimeout(debounce.current);
    debounce.current = setTimeout(() => {
      load(providerId, { query: next, tag, page: 1 });
    }, 300);
  }

  function filterTag(next: string) {
    const value = next === tag ? '' : next;
    setTag(value);
    if (providerId) load(providerId, { query, tag: value, page: 1 });
  }

  if (loading) return <SkeletonRows count={6} className="mt-l" />;
  if (error) {
    return <ErrorState title="Clients" message={loadFailureMessage(error)} onRetry={() => { setError(false); setQuery(''); setTag(''); setLoading(true); setReloadKey((k) => k + 1); }} />;
  }

  const emptyBase = total === 0 && !query && !tag;

  return (
    <div>
      {/* B11: a heading beside a French button label, with nothing
          allowed to wrap. Six sibling toolbars in this product already
          wrap; these four did not. Latent at 320 with the seeded copy —
          fixed anyway, because B9 shipped five identical tab strips of
          which only one was live and the other four were one string
          away. */}
      <div className="flex flex-wrap items-center justify-between gap-m">
        <h1 className="text-headlineSmall font-semibold text-textPrimary">Clients</h1>
        <Button onClick={() => setAdding(true)}>+ Ajouter un client</Button>
      </div>

      <TextField
        className="mt-m max-w-md"
        label="Rechercher un client"
        hideLabel
        type="search"
        value={query}
        onChange={(e) => search(e.target.value)}
        placeholder="Nom ou téléphone…"
      />

      <div className="mt-s flex flex-wrap gap-xs">
        {availableTags.map((t) => (
          <ChipButton
            key={t}
            selected={tag === t}
            onClick={() => filterTag(t)}
          >
            {t}
          </ChipButton>
        ))}
      </div>

      {emptyBase ? (
        <div className="mt-xl rounded-xl border border-border bg-secondary p-xl text-center">
          <p className="text-bodyLarge text-textPrimary">
            Vos clients apparaîtront ici automatiquement après leur première
            réservation.
          </p>
          <p className="mt-xs text-bodyMedium text-textSecondary">
            Vous pouvez aussi les ajouter vous-même, un par un.
          </p>
        </div>
      ) : items.length === 0 ? (
        <EmptyState
          className="mt-l"
          icon="people"
          title={`Aucun client pour « ${query || tag} »`}
          description="Essayez un autre nom ou effacez le filtre."
          action={
            <Button
              variant="secondary"
              onClick={() => {
                setQuery('');
                setTag('');
                // setLoading BEFORE the reload: the review caught the base
                // « aucun client » onboarding card flashing for the whole
                // request (total was still the filtered 0).
                setLoading(true);
                if (providerId) load(providerId, { query: '', tag: '', page: 1 });
              }}
            >
              Effacer la recherche
            </Button>
          }
        />
      ) : (
        <>
          {/* B7: the roster as a DataTable (Client · Téléphone · Visites ·
              Dernière visite · Tags). Row activation navigates to the card —
              the row is the DataTable's named full-row control, so the cells
              carry no interactive children (the contract). */}
          <div className="mt-m">
            <DataTable
              columns={[
                { label: 'Client', flex: 3 },
                { label: 'Téléphone', flex: 2 },
                { label: 'Visites', flex: 1 },
                { label: 'Dernière visite', flex: 2 },
                { label: 'Tags', flex: 2 },
              ]}
              emptyTitle="Aucun client"
              rows={items.map((c) => ({
                key: c.id,
                href: `/pro/clients/${c.id}`,
                rowLabel: `Ouvrir la fiche ${deName(c.displayName)}`,
                cells: [
                  <span key="who" className="flex min-w-0 items-center gap-s">
                    <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-pill bg-surface text-labelMedium font-medium text-textPrimary">
                      {c.displayName.slice(0, 1).toUpperCase()}
                    </span>
                    {/* B11: measured « Koffi » cut at 28px of 32 — the avatar,
                        the gap and the « MyWeli » chip had eaten the column, so
                        even a five-letter name did not fit. A client's name is
                        what this row is for; it wraps rather than truncates. */}
                    <span className="min-w-0 break-words font-medium text-textPrimary">
                      {c.displayName}
                    </span>
                    {c.linked ? (
                      <Chip dense className="uppercase text-textTertiary">
                        MyWeli
                      </Chip>
                    ) : null}
                    {noShowBadge(c.noShows) !== 'none' ? (
                      <Chip
                        dense
                        variant={noShowBadge(c.noShows) === 'red' ? 'tinted' : 'neutral'}
                        tint="error"
                      >
                        {noShowLabel(c.noShows)}
                      </Chip>
                    ) : null}
                  </span>,
                  <span key="tel" className="text-textSecondary">
                    {maskPhone(c.phone)}
                  </span>,
                  <span key="visits" className="text-textSecondary">
                    {c.visits > 0 ? c.visits : '—'}
                  </span>,
                  <span key="last" className="text-textSecondary">
                    {c.lastVisitAt ? formatDateFr(c.lastVisitAt, salonTz) : '—'}
                  </span>,
                  <span key="tags" className="flex flex-wrap gap-xs">
                    {c.tags.length > 0
                      ? c.tags.map((t) => (
                          <Chip dense variant="outlined" key={t}>
                            {t}
                          </Chip>
                        ))
                      : '—'}
                  </span>,
                ],
              }))}
            />
          </div>
          {items.length < total ? (
            <div className="mt-m text-center">
              <Button
                variant="secondary"
                onClick={() =>
                  providerId && load(providerId, { query, tag, page: page + 1 })
                }
              >
                Charger plus
              </Button>
            </div>
          ) : null}
        </>
      )}

      {adding && providerId ? (
        <AddClientModal
          providerId={providerId}
          onClose={() => setAdding(false)}
          onCreated={(id) => router.push(`/pro/clients/${id}`)}
        />
      ) : null}
    </div>
  );
}

// A module constant: useFieldErrors keys its callbacks on this object.
const PHONE_CHECK = {
  phone: (v: string) => phoneFieldError(v, { required: true }),
};

function AddClientModal({
  providerId,
  onClose,
  onCreated,
}: {
  providerId: string;
  onClose: () => void;
  onCreated: (clientId: string) => void;
}) {
  const [name, setName] = useState('');
  const [phone, setPhone] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  // The phone is checked UNDER its field (§14 rules 1/2) by the shared rule
  // (docs/design/phone-national-length.md) — it used to cross unchecked. The
  // shared PhoneField puts +225 on screen and sends the normalized E.164.
  const fields = useFieldErrors(PHONE_CHECK);

  async function submit() {
    if (!fields.validate({ phone })) return;
    setBusy(true);
    setMessage(null);
    const r = await addClient(providerId, {
      name: name.trim(),
      phone: normalizePhone(phone),
      note: note.trim() || undefined,
    });
    setBusy(false);
    if (r.ok && r.clientId) {
      onCreated(r.clientId);
      return;
    }
    if (r.status === 409 && r.clientId) {
      // Dedupe: the phone already has a card — open it.
      setMessage('Ce numéro existe déjà — ouverture de la fiche…');
      onCreated(r.clientId);
      return;
    }
    // A server refusal of the number is the field's fault too (§14 rule 1).
    if (r.error === 'invalid_phone') {
      fields.set('phone', PHONE_INVALID);
      return;
    }
    setMessage(writeFailureMessage(r.status, GENERIC_ERROR_MESSAGE));
  }

  return (
    <Modal title="Ajouter un client" onClose={onClose}>
        <TextField
          className="mt-m"
          label="Nom"
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
        <div className="mt-m">
          <PhoneField
            label="Téléphone"
            onChange={(v) => {
              setPhone(v);
              fields.revalidate('phone', v);
            }}
            error={fields.errors.phone}
          />
        </div>
        <TextField
          className="mt-m"
          label="Note (optionnelle)"
          multiline
          maxLength={500}
          rows={2}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
        {message ? <p role="alert" className="mt-s text-bodyMedium text-error">{message}</p> : null}
        {/* Wraps: at Android's 200 % « Annuler » ran off the left, to x −20
            (web-dialogs-toast-doubled-text.md §2.2). */}
        <div className="mt-l flex flex-wrap justify-end gap-s">
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Annuler
          </Button>
          {/* No phone gate here: an empty or wrong number answers under its
              field (§14 rule 5 — disabled is not a message). */}
          <Button onClick={submit} disabled={busy || !name.trim()}>
            Ajouter
          </Button>
        </div>
    </Modal>
  );
}
