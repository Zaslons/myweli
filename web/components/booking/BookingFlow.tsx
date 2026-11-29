"use client";

import Link from "next/link";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { chipLinkClasses } from "../Chip";
import { ErrorState } from "../ErrorState";
import { Loading } from "../Loading";
import { SkeletonRows } from "../Skeleton";
import { type Me, getMe } from "../../lib/api/account";
import { loadFailure, loadFailureMessage, type LoadFailure } from "../../lib/api/load-failure";
import { NO_CONNECTION_MESSAGE, SubmissionKey } from "../../lib/api/network";
import type { Provider } from "../../lib/api/providers";
import { updateContactPhone } from "../../lib/auth/client";
import {
  type CreatedBooking,
  createBooking,
  fetchSlots,
} from "../../lib/booking/client";
import {
  activeServices,
  advance,
  artistCanDoServices,
  autoPickSlot,
  availableLengthVariants,
  bookingHasVariants,
  canConfirm,
  chooseArtist,
  clearSlot,
  estimatedDeposit,
  goPhase,
  initialHubState,
  lengthVariantLabel,
  openSection,
  pickSlot,
  priceTotal,
  sanitizeRebookSelection,
  selectedServices,
  serviceBlockedBy,
  setDate,
  setVariant,
  shouldAutoPickEarliest,
  slotFetchDuration,
  todayYmd,
  toggleService,
  totalDuration,
  type HubState,
  type Section,
} from "../../lib/booking/state";
import {
  formatDateFr,
  formatDuration,
  formatFcfa,
  priceRange,
} from "../../lib/format";
import {
  DEFAULT_HORIZON_DAYS,
  DEFAULT_NOTICE_MINUTES,
  bookingErrorCta,
  conflictMessage,
  lastBookableDay,
} from "../../lib/booking/window";
import { salonDayKey, salonFormatter } from "../../lib/time";
import { useFieldErrors } from "../../lib/forms/useFieldErrors";
import { PHONE_INVALID, normalizePhone, phoneFieldError } from "../../lib/phone";
import { Button } from "../Button";
import { SalonTimeHint } from "../SalonTimeHint";
import { SlotsEmpty } from "./SlotsEmpty";
import { LoginOptions } from "../auth/LoginOptions";
import { ButtonLink } from "../ButtonLink";
import { OpenInAppButton } from "../OpenInAppButton";
import { PhoneField } from "../PhoneField";
import { TextField } from "../TextField";
import { DepositProof } from "./DepositProof";
import { BarClearance } from "../provider/BarClearance";

/// The contact phone's check — required (decision 2026-07-02), the shared rule
/// (docs/design/phone-national-length.md). A module constant: useFieldErrors
/// keys its callbacks on this object's identity.
const CONTACT_PHONE_CHECK = {
  phone: (v: string) => phoneFieldError(v, { required: true }),
};

const slotTime = (iso: string, tz?: string) =>
  salonFormatter({ hour: "2-digit", minute: "2-digit" }, tz).format(
    new Date(iso),
  );

/// `useLayoutEffect` measures before the browser paints; the server has no
/// layout to measure, and React warns about the hook there.
const useIsoLayoutEffect =
  typeof window === "undefined" ? useEffect : useLayoutEffect;

/// The share of the screen the pinned bar may take before it sheds its total
/// and keeps « Confirmer » alone (web-funnel-bar-fit.md §2).
const BAR_SHARE = 0.25;

/// « 15 000 – 25 000 FCFA »: a range prints its unit once (amounts-that-fit.md
/// §2), like every other price on the site.
function totalLabel(p: Provider, ids: string[]): string {
  const t = priceTotal(p, ids);
  return priceRange(t.min, t.max, p.currency ?? undefined);
}

/// The booking HUB (K2 — docs/design/booking-capacity-web-hub.md §4): the
/// app's order-free flow on web. Three sections always visible; the first
/// interaction fixes the entry point and the auto-advance + constraint graph
/// adapt (services⇄artists capability, artist→slots, time-first default +
/// silent re-validation, artist-first earliest-slot auto-pick, length
/// variants). Confirm/done steps kept from the wizard; done becomes the
/// deposit-proof sheet when the booking carries an acompte.
export function BookingFlow({
  provider,
  prefillServiceIds,
  prefillArtistId,
  countryLabel,
}: {
  provider: Provider;
  prefillServiceIds?: string[];
  prefillArtistId?: string | null;
  /// The salon country's display name (tree lookup by the reserver page) —
  /// feeds the salon-time hint (multi-pays MP3).
  countryLabel?: string | null;
}) {
  // The viewed SALON's market (multi-pays): its clock shapes every day/time
  // rendered here; its currency labels every price.
  const tz = provider.timezone ?? undefined;
  // A14d — the salon's own bookable window. It rides the provider payload, so
  // naming an empty day's reason costs no request.
  const horizonDays =
    provider.availability?.bookingHorizonDays ?? DEFAULT_HORIZON_DAYS;
  const noticeMinutes =
    provider.availability?.minimumNoticeMinutes ?? DEFAULT_NOTICE_MINUTES;
  const currency = provider.currency ?? undefined;
  const [s, setS] = useState<HubState>(() => {
    // Checked against the salon's team and its ACTIVE services, capability
    // included: a specialist who no longer does the services is dropped and
    // the card says so (salon-team-and-reviews.md §2.4).
    const clean = sanitizeRebookSelection(
      provider,
      prefillServiceIds ?? [],
      prefillArtistId ?? null,
    );
    return initialHubState(clean, tz);
  });
  const [slots, setSlots] = useState<string[]>([]);
  const [slotsLoading, setSlotsLoading] = useState(false);
  // A14d — web's fourth state. `fetchSlots` used to collapse an outage into an
  // empty array, so « Aucun créneau disponible » covered a dead network too.
  const [slotsFailed, setSlotsFailed] = useState(false);
  /// Decision C: the salon stopped being served. Separate from `slotsFailed`
  /// because the two want OPPOSITE controls — retry vs a way out.
  const [salonGone, setSalonGone] = useState(false);
  // The app's slotsRequestId pattern — stale slot responses are dropped. This
  // guards a CACHE (`slots`), which is always safe to discard.
  const slotsReq = useRef(0);

  /// Two generations, because an async pipeline decides two unrelated things
  /// and they must not share a fate (docs/design/web-b10-flake.md §4.1).
  ///
  /// - `selectionReq` — bumped by anything that changes **what is being
  ///   booked**. A verdict computed for an older selection describes services
  ///   the user has since changed, so it is dropped.
  /// - `navReq` — bumped by anything that changes **where the user is**. A
  ///   pipeline that started before the user opened another card must not drag
  ///   them back, but its verdict on the chosen time is still true and is
  ///   merged onto wherever they now are.
  ///
  /// B10's first attempt used one counter for both and returned early on any
  /// mismatch. That discarded `revalidateSlot`'s answer along with the
  /// auto-advance — so tapping a header during the round trip kept a time the
  /// salon can no longer honour, with « Confirmer » still enabled. On the
  /// variant path the server does not catch it either (the booking payload
  /// carries no hair length), so the booking is accepted and the chair is
  /// under-blocked. `clearSlot`/`autoPickSlot` and `advance` touch disjoint
  /// fields; conflating them was the mistake.
  const selectionReq = useRef(0);
  const navReq = useRef(0);

  // Auth overhaul P2: confirming requires a signed-in account + a REQUIRED
  // contact phone. undefined = probing the session; null = signed out.
  const [me, setMe] = useState<Me | null | undefined>(undefined);
  // The probe got no usable answer (no network, a 5xx) — which is not « signed
  // out »: only a 401 is. `probeKey` re-runs it from « Réessayer ».
  // Why the session probe failed (docs/design/app-failure-messages.md §2.2).
  const [probeFailed, setProbeFailed] = useState<LoadFailure | false>(false);
  const [probeKey, setProbeKey] = useState(0);
  const [phone, setPhone] = useState("");
  // Its fault answers UNDER the field, on submit (§14 rules 1/2/5 —
  // docs/design/phone-leftovers.md §4); « Confirmer la réservation » used to
  // grey out on bare `isPossiblePhoneNumber`, with no word — a prefilled
  // number stored before the rule was a dead end.
  const contact = useFieldErrors(CONTACT_PHONE_CHECK);
  // Parity 2.10 — the app's « Notes (optionnel) » on the confirm step.
  const [notes, setNotes] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // The machine CODE, not just the message — row 82's refusals carry a way out
  // and the sentence alone cannot say which one. Same shape as
  // `InviteMemberDialog`, which stores the code for exactly this reason.
  const [errorCode, setErrorCode] = useState<string | undefined>(undefined);
  const [created, setCreated] = useState<CreatedBooking | null>(null);
  // One Idempotency-Key per submission — the same on « Réessayer », a new
  // one once the booking changed (docs/design/write-idempotency.md §4).
  const bookingKey = useRef(new SubmissionKey());

  const cta = bookingErrorCta(errorCode);

  const services = activeServices(provider);
  const artists = provider.artists ?? [];
  const hasArtists = artists.length > 0;
  const nameOf = (id: string) =>
    artists.find((a) => a.id === id)?.name ?? "Ce spécialiste";

  // The drop, said (§2.4; the build's review #3): this region is mounted with
  // the hub and empty, and the sentence lands in it AFTER mount — a region
  // that mounts with its text is not read (WEB-SYSTEM §7), and the card that
  // shows the line may be closed or just opened.
  const [dropSaid, setDropSaid] = useState("");
  useEffect(() => {
    setDropSaid(
      s.droppedArtistId
        ? `${nameOf(s.droppedArtistId)} ne fait pas cette sélection. Choisissez un autre spécialiste.`
        : "",
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [s.droppedArtistId]);
  const selection = selectedServices(provider, s.serviceIds);
  const duration = totalDuration(provider, s.serviceIds, s.lengthVariant);

  // Probe the session when the confirm phase opens (re-run after inline login,
  // and from « Réessayer » when the probe got no usable answer).
  useEffect(() => {
    if (s.phase !== "confirm" || me !== undefined) return;
    let active = true;
    setProbeFailed(false);
    (async () => {
      const r = await getMe();
      if (!active) return;
      // Any other failure used to read as signed out, and showed the login
      // form to someone signed in (docs/design/web-consumer-network-failure.md
      // §3.2).
      if (r.status !== 200 && r.status !== 401) {
        setProbeFailed(loadFailure(r.status));
        return;
      }
      setMe(r.status === 200 ? (r.user ?? null) : null);
      setPhone(r.user?.phoneNumber ?? "");
    })();
    return () => {
      active = false;
    };
  }, [s.phase, me, probeKey]);

  function fetchSlotsFor(state: HubState, date: string) {
    return fetchSlots({
      providerId: provider.id,
      date,
      serviceIds: state.serviceIds,
      durationMinutes: slotFetchDuration(provider, state),
      artistId: state.artistId,
    });
  }

  async function loadSlots(state: HubState) {
    const req = ++slotsReq.current;
    setSlotsLoading(true);
    const r = await fetchSlotsFor(state, state.date);
    if (req !== slotsReq.current) return;
    setSlots(r.slots);
    setSlotsFailed(!r.ok);
    setSalonGone(r.gone === true);
    setSlotsLoading(false);
  }

  /// Time-first rule: keep the chosen time if it still fits the (new)
  /// selection/variant/stylist; otherwise clear it silently.
  async function revalidateSlot(state: HubState): Promise<HubState> {
    if (!state.slot) return state;
    const r = await fetchSlotsFor(state, state.slot.slice(0, 10));
    // On a FAILED fetch, keep the user's choice rather than silently
    // clearing it: we do not know that it became invalid, only that we could
    // not ask. The server re-validates on submit.
    if (!r.ok) return state;
    return r.slots.includes(state.slot) ? state : clearSlot(state);
  }

  /// Artist-first rule: auto-pick the earliest slot within 14 days.
  async function findEarliestSlot(state: HubState): Promise<string | null> {
    const start = Date.parse(`${todayYmd(tz)}T00:00:00Z`);
    // A14d: a SEARCH window, not a policy bound — but clamped to the salon's
    // horizon, because a 7-day salon otherwise burns eight sequential doomed
    // round trips past its own end. Clamped, never widened.
    const scanDays = Math.min(14, horizonDays);
    for (let i = 0; i <= scanDays; i++) {
      const day = salonDayKey(new Date(start + i * 86_400_000), tz);
      const r = await fetchSlotsFor(state, day);
      if (r.slots.length > 0) return r.slots[0];
    }
    return null;
  }

  /// The shared post-mutation pipeline (mirrors the app's handler sequence):
  /// re-validate the chosen time → maybe auto-pick the earliest → advance to
  /// the next section for this entry point → refresh slots if landing on time.
  /// The half of a pipeline's result that belongs to the server: whether the
  /// chosen time still stands. `clearSlot`/`autoPickSlot` touch exactly these
  /// three fields and `advance` touches only `activeSection`, so the verdict
  /// can always be merged onto the user's latest state without disturbing
  /// where they are.
  function withSlotVerdict(prev: HubState, verdict: HubState): HubState {
    return {
      ...prev,
      slot: verdict.slot,
      date: verdict.date,
      autoPicked: verdict.autoPicked,
    };
  }

  async function settle(state: HubState) {
    const sel = selectionReq.current;
    const nav = navReq.current;
    let next = await revalidateSlot(state);
    if (sel !== selectionReq.current) return;
    if (shouldAutoPickEarliest(next)) {
      const earliest = await findEarliestSlot(next);
      if (sel !== selectionReq.current) return;
      if (earliest) next = autoPickSlot(next, earliest);
    }
    if (nav !== navReq.current) {
      // The user opened another card while we were in flight. Their navigation
      // wins — but the verdict on the time is not theirs to lose.
      setS((prev) => withSlotVerdict(prev, next));
      return;
    }
    const advanced = advance(next, hasArtists);
    setS(advanced);
    if (advanced.activeSection === "time") await loadSlots(advanced);
  }

  // Rebook prefill lands on the time section → load its slots on mount.
  useEffect(() => {
    if (s.activeSection === "time") loadSlots(s);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // The pinned bar's shape (web-funnel-bar-fit.md): the full bar while it takes
  // at most BAR_SHARE of the screen, else « Confirmer » alone with the total in
  // the summary panel. Measured on the FULL bar, before paint, once per screen
  // size × total × duration × fonts: the key is what keeps a compact bar from
  // ever being measured against itself.
  const barRef = useRef<HTMLDivElement>(null);
  const [screen, setScreen] = useState("");
  const [fontsReady, setFontsReady] = useState(false);
  useEffect(() => {
    const read = () => setScreen(`${window.innerWidth}×${window.innerHeight}`);
    read();
    window.addEventListener("resize", read);
    let live = true;
    void document.fonts?.ready.then(() => {
      if (live) setFontsReady(true);
    });
    return () => {
      live = false;
      window.removeEventListener("resize", read);
    };
  }, []);
  const barKey = `${screen}|${totalLabel(provider, s.serviceIds)}|${duration}|${fontsReady}`;
  const [barFit, setBarFit] = useState({ key: "", compact: false });
  const barCompact = barFit.key === barKey && barFit.compact;
  useIsoLayoutEffect(() => {
    if (barFit.key === barKey || !barRef.current) return;
    setBarFit({
      key: barKey,
      compact:
        barRef.current.getBoundingClientRect().height >
        BAR_SHARE * window.innerHeight,
    });
  });

  async function onToggleService(id: string) {
    selectionReq.current += 1;
    const next = toggleService(s, provider, id);
    setS(next);
    await settle(next);
  }

  async function onVariant(variant: string) {
    const sel = (selectionReq.current += 1);
    const nav = navReq.current;
    let next = setVariant(s, variant);
    setS(next);
    next = await revalidateSlot(next);
    if (sel !== selectionReq.current) return;
    if (nav !== navReq.current) {
      // Same rule as `settle`: the user has opened another card, so keep them
      // there, but a longer hair length that no longer fits the chosen time
      // must still clear it.
      setS((prev) => withSlotVerdict(prev, next));
      return;
    }
    setS(next);
    if (next.activeSection === "time") await loadSlots(next);
  }

  async function onChooseArtist(id: string | null) {
    const next = chooseArtist(s, provider, id);
    if (next === s) return; // incompatible stylist — row is disabled anyway
    // Bumped after the no-op return, so a disabled row cannot cancel a
    // pipeline the user is still waiting on.
    selectionReq.current += 1;
    setS(next);
    await settle(next);
  }

  async function onOpenSection(section: Section) {
    // Navigation only. This must outrank the auto-advance that would drag the
    // user back, and must NOT discard the verdict travelling with it.
    navReq.current += 1;
    const next = openSection(s, section);
    setS(next);
    if (section === "time") await loadSlots(next);
  }

  async function onDate(date: string) {
    if (!date) return;
    selectionReq.current += 1;
    const next = setDate(s, date);
    setS(next);
    await loadSlots(next);
  }

  function onPickSlot(iso: string) {
    // Choosing a time outranks any verdict still in flight about the previous
    // one, which `withSlotVerdict` would otherwise merge over this pick.
    // **Not reachable in today's markup** — the slot buttons are unmounted
    // while a pipeline runs — so this states the invariant rather than fixing
    // an observed bug. It is one line, and the mounting rule that makes it
    // unreachable is written down nowhere.
    selectionReq.current += 1;
    setS(advance(pickSlot(s, iso), hasArtists));
  }

  async function confirm() {
    // The last submit's outcome — its line and its way out — goes first: a
    // submit stopped at the field below must not keep it under the new fault.
    setError(null);
    setErrorCode(undefined);
    if (!contact.validate({ phone })) return;
    // What is checked is what crosses.
    const contactPhone = normalizePhone(phone);
    setBusy(true);
    // Contact phone is REQUIRED (decision 2026-07-02); persist it when changed.
    if (contactPhone !== (me?.phoneNumber ?? "")) {
      const saved = await updateContactPhone(contactPhone);
      if (!saved.ok) {
        setBusy(false);
        // The server's own verdict on the number belongs to the field too.
        if (saved.error === "invalid_phone") {
          return contact.set("phone", PHONE_INVALID);
        }
        // Not the number's fault (network, 5xx): say what happened.
        return setError("Votre numéro n’a pas pu être enregistré. Réessayez.");
      }
    }
    const booking = {
      providerId: provider.id,
      serviceIds: s.serviceIds,
      appointmentDateTime: s.slot!,
      artistId: s.artistId,
      notes: notes.trim() || undefined,
    };
    const b = await createBooking(booking, bookingKey.current.for(booking));
    setBusy(false);
    // Nothing answered, even asked again: say so — « Réessayer » is safe now,
    // it sends the same key (owner Q4). « La réservation a échoué » is for a
    // real refusal.
    if (b.lost) return setError(NO_CONNECTION_MESSAGE);
    if (!b.ok) {
      // A14d: this site already read the CODE — it just did not know the two
      // window codes existed, so they fell through to « réessayez », inviting
      // a retry of a date that can never be accepted.
      setErrorCode(b.error);
      return setError(
        conflictMessage(b.error, {
          audience: "client",
          taken: "Ce créneau vient d’être pris. Choisissez-en un autre.",
          fallback: "La réservation a échoué. Réessayez.",
        }),
      );
    }
    bookingKey.current.settle();
    setCreated(b.appointment ?? null);
    setS(goPhase(s, "done"));
  }

  // ---- DONE (deposit-aware) --------------------------------------------------
  if (s.phase === "done") {
    const deposit = created?.depositAmount ?? 0;
    return (
      <section className="rounded-xl border border-border bg-secondary p-l">
        <h2 className="text-titleLarge font-semibold text-textPrimary">
          Réservation envoyée ✓
        </h2>
        <p className="mt-s text-bodyLarge text-textSecondary">
          {provider.name} va confirmer votre rendez-vous. Sa réponse apparaîtra
          dans vos rendez-vous et vos notifications.
        </p>
        {deposit > 0 && created?.id ? (
          <div className="mt-m">
            <DepositProof
              appointmentId={created.id}
              amount={deposit}
              operator={provider.depositMobileMoneyOperator}
              number={provider.depositMobileMoneyNumber}
              currency={currency}
            />
          </div>
        ) : null}
        <div className="mt-l flex flex-wrap gap-s">
          {/* A way to the booking, as the app goes to « Mes rendez-vous »
              (web-true-sentences.md §4). With a deposit, sending the proof
              above stays the page's one filled action. */}
          <ButtonLink
            href={created?.id ? `/mon-compte/${created.id}` : "/mon-compte"}
            variant={deposit > 0 ? "secondary" : "primary"}
          >
            {created?.id ? "Voir mon rendez-vous" : "Voir mes rendez-vous"}
          </ButtonLink>
          <OpenInAppButton />
        </div>
      </section>
    );
  }

  // ---- CONFIRM ---------------------------------------------------------------
  if (s.phase === "confirm") {
    return (
      <section className="rounded-xl border border-border bg-secondary p-l">
        {/* The app's title for this step; « Confirmation » is one word wider
            than this card at 200 % text (web-funnel-doubled-text.md). */}
        <h2 className="text-titleLarge font-semibold text-textPrimary">
          Confirmer
        </h2>
        <dl className="mt-m space-y-xs text-bodyMedium">
          <Recap label="Salon" value={provider.name} />
          <Recap
            label="Prestations"
            value={selection.map((x) => x.name).join(", ")}
          />
          {s.lengthVariant ? (
            <Recap
              label="Longueur"
              value={lengthVariantLabel(s.lengthVariant)}
            />
          ) : null}
          <Recap
            label="Spécialiste"
            value={
              s.artistId
                ? (artists.find((a) => a.id === s.artistId)?.name ?? "—")
                : "Pas de préférence"
            }
          />
          {s.slot ? (
            <Recap
              label="Date"
              value={`${formatDateFr(s.slot, tz)} à ${slotTime(s.slot, tz)}`}
            />
          ) : null}
          {s.slot ? (
            <SalonTimeHint
              date={s.slot}
              tz={provider.timezone}
              countryLabel={countryLabel}
              className="text-bodySmall text-textTertiary"
            />
          ) : null}
          <Recap label="Total" value={totalLabel(provider, s.serviceIds)} />
          {provider.depositRequired ? (
            <Recap
              label="Acompte estimé"
              value={formatFcfa(
                estimatedDeposit(provider, s.serviceIds),
                currency,
              )}
            />
          ) : null}
        </dl>

        {me === undefined && probeFailed ? (
          <ErrorState
            className="mt-m"
            message={loadFailureMessage(probeFailed)}
            onRetry={() => setProbeKey((k) => k + 1)}
          />
        ) : me === undefined ? (
          <Loading className="mt-m" />
        ) : me === null ? (
          <div className="mt-m">
            <p className="text-bodyLarge text-textSecondary">
              Connectez-vous pour confirmer votre réservation.
            </p>
            <div className="mt-s">
              {/* After login (incl. its mandatory phone step) re-probe the
                  session — the flow continues in place, no redirect. */}
              <LoginOptions onSuccess={() => setMe(undefined)} />
            </div>
          </div>
        ) : (
          <div className="mt-m flex flex-col gap-s">
            <p className="text-bodyMedium text-textSecondary">
              Numéro pour que le salon vous contacte :
            </p>
            {/* initialValue is the CURRENT number, not the stored one: the
                field remounts after « Retour », and must show what will be
                checked and sent (the probe sets both at once on first open). */}
            <PhoneField
              onChange={(v) => {
                setPhone(v);
                contact.revalidate("phone", v);
              }}
              initialValue={phone || undefined}
              error={contact.errors.phone}
            />
            <TextField
              className="mt-s"
              label="Notes (optionnelles)"
              multiline
              rows={3}
              maxLength={500}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              hint="Précisions pour le salon (allergies, préférences…)"
            />
            <Button disabled={busy} onClick={confirm}>
              Confirmer la réservation
            </Button>
          </div>
        )}
        {error ? (
          <p role="alert" className="mt-s text-bodyMedium text-error">
            {error}
          </p>
        ) : null}
        {/* §12 — an error state without a way out is a crash with better
            manners. `bookingErrorCta` returns null for a taken slot, whose way
            out is another time at THIS salon, not another salon. */}
        {cta ? (
          <Link
            href={cta.href}
            className="mt-xs inline-block text-bodyMedium underline"
          >
            {cta.label}
          </Link>
        ) : null}
        <div className="mt-l">
          <Button variant="secondary" onClick={() => setS(goPhase(s, "hub"))}>
            Retour
          </Button>
        </div>
      </section>
    );
  }

  // ---- HUB ---------------------------------------------------------------
  return (
    <div
      // B11 removed the SECOND arbitrary value that used to sit on this line.
      // The comment below claimed the grid template was "not a token either" —
      // but `grid-cols-desk` is precisely that rail (`minmax(0, 1fr) 20rem`),
      // added to stop this exact duplication, and `AujourdhuiClient.tsx:148`
      // was already using it. Two names for one layout, one written `320px` and
      // one `20rem`, is the drift the token exists to prevent — and the px half
      // stopped tracking the root font size while the content beside it did.
      //
      // And the first one is gone too: the `pb-[6rem]` that cleared the pinned
      // bar. The bar is fixed since decision 105, and `BarClearance`, inside
      // it, gives the page a room under the footer measured to the bar's own
      // height, so no clearance can be guessed wrong — the doubled bar had
      // outgrown 6rem (web-funnel-bar-fit.md §6.3).
      className="lg:grid lg:grid-cols-desk lg:items-start lg:gap-l"
    >
      <div className="space-y-s">
        {/* PRESTATIONS */}
        <SectionCard
          title="Prestations"
          value={
            s.serviceIds.length === 0
              ? "Choisir"
              : s.serviceIds.length === 1
                ? (selection[0]?.name ?? "Choisir")
                : `${s.serviceIds.length} prestations`
          }
          expanded={s.activeSection === "services"}
          onHeaderTap={() => onOpenSection("services")}
        >
          {services.length === 0 ? (
            <p className="text-bodyMedium text-textSecondary">
              Aucun service disponible
            </p>
          ) : (
            <ul className="divide-y divide-divider">
              {services.map((svc) => {
                const on = s.serviceIds.includes(svc.id);
                // §2.4: with a specialist chosen, a service is dimmed when
                // ticking it would make them impossible — never when ticked.
                const blockedBy = serviceBlockedBy(s, provider, svc.id);
                const hasVariants =
                  svc.durationVariants &&
                  (svc.durationVariants.court != null ||
                    svc.durationVariants.moyen != null ||
                    svc.durationVariants.long != null);
                return (
                  <li key={svc.id}>
                    <label
                      className={`flex items-center justify-between gap-m py-s ${
                        blockedBy ? "cursor-not-allowed" : "cursor-pointer"
                      }`}
                    >
                      <span>
                        <span
                          className={
                            blockedBy ? "text-textTertiary" : "text-textPrimary"
                          }
                        >
                          {svc.name}
                        </span>
                        <span className="block text-bodyMedium text-textTertiary">
                          {hasVariants
                            ? `${priceRange(svc.price, svc.priceMax, currency)} · durée selon la longueur`
                            : `${formatDuration(svc.durationMinutes)} · ${priceRange(svc.price, svc.priceMax, currency)}`}
                        </span>
                        {blockedBy ? (
                          <span className="block text-bodyMedium text-textSecondary">
                            Pas avec {nameOf(blockedBy)}
                          </span>
                        ) : null}
                      </span>
                      <input
                        type="checkbox"
                        className="h-5 w-5 shrink-0 accent-primary"
                        checked={on}
                        disabled={blockedBy != null}
                        onChange={() => onToggleService(svc.id)}
                      />
                    </label>
                  </li>
                );
              })}
            </ul>
          )}
          {bookingHasVariants(selection) ? (
            <div className="mt-m">
              <p className="text-bodyMedium text-textSecondary">
                Longueur de cheveux :
              </p>
              <div
                role="group"
                aria-label="Longueur de cheveux"
                className="mt-xs flex flex-wrap gap-s"
              >
                {availableLengthVariants(selection).map((k) => (
                  <button
                    key={k}
                    type="button"
                    onClick={() => onVariant(k)}
                    aria-pressed={s.lengthVariant === k}
                    className={chipLinkClasses(s.lengthVariant === k)}
                  >
                    {lengthVariantLabel(k)} ·{" "}
                    {formatDuration(totalDuration(provider, s.serviceIds, k))}
                  </button>
                ))}
              </div>
            </div>
          ) : null}
        </SectionCard>

        <p role="status" className="sr-only">
          {dropSaid}
        </p>

        {/* SPÉCIALISTE */}
        <SectionCard
          title="Spécialiste"
          value={
            s.artistId
              ? (artists.find((a) => a.id === s.artistId)?.name ??
                "Pas de préférence")
              : "Pas de préférence"
          }
          expanded={s.activeSection === "artist"}
          onHeaderTap={() => onOpenSection("artist")}
        >
          {!hasArtists ? (
            <p className="text-bodyMedium text-textSecondary">
              Aucun spécialiste à sélectionner
            </p>
          ) : (
            <div className="space-y-s">
              {s.droppedArtistId ? (
                // §2.4: a dropped specialist is never silent — shown here, and
                // said by the hub's own status region (below), which exists
                // before the sentence lands.
                <p className="text-bodyMedium text-textSecondary">
                  {nameOf(s.droppedArtistId)} ne fait pas cette sélection.
                  Choisissez un autre spécialiste.
                </p>
              ) : null}
              <label className="flex min-h-12 cursor-pointer items-center gap-s">
                <input
                  type="radio"
                  name="artist"
                  className="h-5 w-5 shrink-0 accent-primary"
                  checked={s.artistChosen && s.artistId === null}
                  onChange={() => onChooseArtist(null)}
                />
                <span>
                  <span className="text-textPrimary">Pas de préférence</span>
                  <span className="block text-bodyMedium text-textTertiary">
                    Le salon choisit pour vous
                  </span>
                </span>
              </label>
              {artists.map((a) => {
                const canDo =
                  s.serviceIds.length === 0 ||
                  artistCanDoServices(provider, a.id, s.serviceIds);
                return (
                  <label
                    key={a.id}
                    className={`flex min-h-12 items-center gap-s ${
                      canDo ? "cursor-pointer" : "cursor-not-allowed"
                    }`}
                  >
                    <input
                      type="radio"
                      name="artist"
                      className="h-5 w-5 shrink-0 accent-primary"
                      disabled={!canDo}
                      checked={s.artistChosen && s.artistId === a.id}
                      onChange={() => onChooseArtist(a.id)}
                    />
                    <span>
                      <span
                        className={
                          canDo ? "text-textPrimary" : "text-textTertiary"
                        }
                      >
                        {a.name}
                      </span>
                      <span className="block text-bodyMedium text-textTertiary">
                        {a.specialization ?? "Spécialiste"}
                      </span>
                      {/* Faded with its reason, not by opacity alone (§2.4;
                          WEB-SYSTEM: no meaning by colour alone). */}
                      {!canDo ? (
                        <span className="block text-bodyMedium text-textSecondary">
                          Ne fait pas cette sélection
                        </span>
                      ) : null}
                    </span>
                  </label>
                );
              })}
            </div>
          )}
        </SectionCard>

        {/* DATE ET HEURE */}
        <SectionCard
          title="Date et heure"
          value={
            s.slot
              ? `${formatDateFr(s.slot, tz)} · ${slotTime(s.slot, tz)}`
              : "Choisir"
          }
          expanded={s.activeSection === "time"}
          onHeaderTap={() => onOpenSection("time")}
        >
          <TextField
            label="Date"
            hideLabel
            type="date"
            min={todayYmd(tz)}
            // A14d — the first `max` on any date input in web/. The server is
            // the authority and refuses beyond it either way; this stops the
            // client typing a date it will only be refused for.
            max={lastBookableDay(horizonDays, tz)}
            value={s.date}
            onChange={(e) => onDate(e.target.value)}
          />
          {slotsLoading ? (
            <Loading label="Chargement des créneaux…" className="mt-m" />
          ) : salonGone ? (
            // §12 as amended by row 82: a retry only where retrying can
            // succeed. This salon is not coming back this session, so the way
            // out is another salon — the same sentence and the same
            // destination the 404 landing and the booking refusals use.
            <div className="mt-m" role="alert">
              <p className="text-bodyMedium text-textPrimary">
                {conflictMessage("provider_not_found", {
                  audience: "client",
                  taken: "",
                  fallback: "",
                })}
              </p>
              <Link href="/" className="mt-s inline-block underline">
                Découvrir des salons
              </Link>
            </div>
          ) : slotsFailed ? (
            // The fourth state. Distinct from « nothing free », and the only
            // one of the four that offers a retry — because it is the only one
            // where retrying can change the answer.
            <div className="mt-m" role="alert">
              <p className="text-bodyMedium text-error">
                Impossible de charger les créneaux. Vérifiez votre connexion.
              </p>
              <button
                type="button"
                onClick={() => void loadSlots(s)}
                className={chipLinkClasses(false) + " mt-s"}
              >
                Réessayer
              </button>
            </div>
          ) : slots.length === 0 ? (
            <SlotsEmpty
              date={s.date}
              tz={tz}
              horizonDays={horizonDays}
              noticeMinutes={noticeMinutes}
              onGoToDay={(d) => onDate(d)}
            />
          ) : (
            <div className="mt-m flex flex-wrap gap-s">
              {slots.map((iso) => (
                <button
                  key={iso}
                  type="button"
                  onClick={() => onPickSlot(iso)}
                  className={chipLinkClasses(s.slot === iso)}
                >
                  {slotTime(iso, tz)}
                </button>
              ))}
            </div>
          )}
          {s.entryPoint === "artist" &&
          s.artistChosen &&
          s.serviceIds.length > 0 &&
          s.slot ? (
            <p className="mt-s text-bodyMedium text-textSecondary">
              Prochain créneau : {formatDateFr(s.slot, tz)} ·{" "}
              {slotTime(s.slot, tz)}
            </p>
          ) : null}
          <SalonTimeHint
            date={s.slot ?? undefined}
            tz={provider.timezone}
            countryLabel={countryLabel}
          />
        </SectionCard>
      </div>

      {/* SUMMARY (sticky aside on desktop; the app's pinned bar on mobile —
          parity 2.11). */}
      {/* On a phone it shows only when the pinned bar is compact — the total
          moves here, and « Confirmer » stays in the bar. */}
      <aside
        className={`${barCompact ? "mt-s block" : "hidden"} rounded-xl border border-border bg-secondary p-m lg:sticky lg:top-24 lg:mt-0 lg:block`}
      >
        <div className="flex flex-wrap items-center justify-between gap-x-m">
          <span className="font-semibold text-textPrimary">Total</span>
          <span className="flex-1 text-right text-titleLarge font-semibold text-primary">
            {totalLabel(provider, s.serviceIds)}
          </span>
        </div>
        {duration > 0 ? (
          <p className="mt-xs text-bodyMedium text-textSecondary">
            Durée : {formatDuration(duration)}
          </p>
        ) : null}
        {!s.artistChosen && hasArtists ? (
          <p className="mt-xs text-bodyMedium text-textSecondary">
            Spécialiste optionnel (vous pouvez laisser « Pas de préférence »)
          </p>
        ) : null}
        <div className="mt-m hidden lg:block">
          <Button
            disabled={!canConfirm(s)}
            onClick={() => setS(goPhase(s, "confirm"))}
          >
            Confirmer
          </Button>
        </div>
      </aside>

      {/* Mobile-web pinned bottom bar (parity 2.11 — the app's pinned
          Total + « Confirmer »), fixed at the screen's foot below `lg`, as on
          the salon page (decision 105, b120 private build A2f): « Confirmer »
          never leaves the screen. `BarClearance` measures the bar and gives
          `<html>` a bottom padding as tall as it and a scroll padding of it
          plus `s`, so the footer's last link and every focused control stop
          above it. As wide as the screen and never wider (`w-screen
          max-w-full`), not printed. Compact when the full bar would take more
          than BAR_SHARE of the screen (web-funnel-bar-fit.md). */}
      <div
        ref={barRef}
        className="fixed inset-x-0 bottom-0 z-sticky w-screen max-w-full border-t border-divider bg-secondary px-m py-s print:hidden lg:hidden"
      >
        <div className="mx-auto flex max-w-2xl items-center justify-between gap-m">
          {barCompact ? null : (
            <div>
              <p className="font-semibold text-textPrimary">
                {totalLabel(provider, s.serviceIds)}
              </p>
              {duration > 0 ? (
                <p className="text-bodySmall text-textSecondary">
                  Durée : {formatDuration(duration)}
                </p>
              ) : null}
            </div>
          )}
          <Button
            className={barCompact ? "w-full" : ""}
            disabled={!canConfirm(s)}
            onClick={() => setS(goPhase(s, "confirm"))}
          >
            Confirmer
          </Button>
        </div>
        <BarClearance />
      </div>
    </div>
  );
}

function SectionCard({
  title,
  value,
  expanded,
  onHeaderTap,
  children,
}: {
  title: string;
  value: string;
  expanded: boolean;
  onHeaderTap: () => void;
  children: React.ReactNode;
}) {
  return (
    <section
      className={`rounded-xl border bg-secondary p-m ${
        expanded ? "border-primary" : "border-border"
      }`}
    >
      {/* A value that cannot sit beside its title drops under it, on the
          right edge — the salon price rule (web-funnel-doubled-text.md). */}
      <button
        type="button"
        onClick={onHeaderTap}
        aria-expanded={expanded}
        className="flex w-full flex-wrap items-center justify-between gap-x-m text-left"
      >
        <span className="font-semibold text-textPrimary">{title}</span>
        <span className="flex-1 text-right text-bodyMedium text-textSecondary">{value}</span>
      </button>
      {expanded ? <div className="mt-m">{children}</div> : null}
    </section>
  );
}

function Recap({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-wrap justify-between gap-x-m">
      <dt className="text-textTertiary">{label}</dt>
      <dd className="flex-1 text-right text-textPrimary">{value}</dd>
    </div>
  );
}
