"use client";

import Link from "next/link";
import { Chip } from "../Chip";
import { useEffect, useState } from "react";
import { statusLabelFr } from "../../lib/account/appointments";
import { writeFailureMessage } from "../../lib/api/network";
import {
  arriveAppointment,
  getClientCard,
  proAction,
  rescheduleAppointment,
} from "../../lib/api/pro";
import { countFr, formatDateTimeFr, formatFcfa } from "../../lib/format";
import type { SalonClientCard } from "../../lib/pro/clients";
import { maskPhone, noShowBadge, noShowLabel } from "../../lib/pro/clients";
import { hhmm, minutesOfDay, statusKey } from "../../lib/pro/journal";
import { combineDateTime } from "../../lib/pro/manual-booking";
import { salonDayKey, salonToday } from "../../lib/time";
import { type Membership, hasCap } from "../../lib/pro/team";
import type { SalonServices } from "../../lib/pro/booked-services";
import type { ProAppointment } from "../../lib/pro/today";
import { loadFailure, loadFailureMessage, type LoadFailure } from "../../lib/api/load-failure";
import { Button } from "../Button";
import { conflictMessage } from "../../lib/booking/window";
import { hasStarted } from "../../lib/pro/lifecycle";
import { BookingNote } from "./BookingNote";
import { BookingServices } from "./BookingServices";
import { NoShowAction } from "./NoShowAction";
import { ProDepositProof } from "./ProDepositProof";

/// The journal side panel (module journal J1 §3.4): booking facts + the C2
/// client mini-card (audited read) + state-aware actions.
///
/// The deposit, its screenshot and « Voir le rendez-vous » — which J1 §3.4
/// promised and the panel never had — are docs/design/
/// web-pro-journal-panel-deposit.md: before them, a salon could accept a
/// deposit-required request here without seeing whether the deposit was sent.
export function JournalPanel({
  providerId,
  appt,
  membership,
  services,
  onClose,
  onChanged,
  onToast,
  tz,
  currency,
  bookingQuery = "",
}: {
  providerId: string;
  appt: ProAppointment;
  /// Team access R5b: gates the whole-journal acts (accept/reject/arrive/
  /// reschedule) and the client-fiche block. UI convenience — the server
  /// enforces T40 regardless.
  membership?: Membership | null;
  /// The salon's own list: today's names (`bookedServiceNames`).
  services: SalonServices;
  onClose: () => void;
  onChanged: () => void;
  onToast: (msg: string, kind?: "success" | "info" | "error") => void;
  /// The active salon's timezone/currency (multi-pays MP3) — wall-clocks and
  /// money render in the SALON's market, never the viewer's.
  tz?: string;
  currency?: string;
  /// The agenda's address, so the booking's « ← Rendez-vous » comes back to
  /// this day (docs/design/web-pro-agenda-url.md §2.2).
  bookingQuery?: string;
}) {
  const [card, setCard] = useState<SalonClientCard | null>(null);
  const [busy, setBusy] = useState(false);
  // « Reprogrammer » (parity 1.9) — cross-day from the panel too.
  const [reprog, setReprog] = useState(false);
  const [reprogDate, setReprogDate] = useState("");
  const [reprogTime, setReprogTime] = useState("");
  const key = statusKey(appt);
  const canManageAll = hasCap(membership, "journal.manage.all");
  const canViewClients = hasCap(membership, "clients.view");
  // The screenshot is signed for the whole-journal roles only (the server's
  // rule, deposit_service.dart) — a Collaborateur sees the amount alone.
  const canViewDeposit = hasCap(membership, "journal.view.all");
  const hasDeposit = (appt.depositAmount ?? 0) > 0;

  // C2: the client mini-card (this GET is audited server-side, by design).
  // Skipped without clients.view — the fetch would be a guaranteed 403.
  // Its read failed: one line and « Réessayer » — the card used to vanish in
  // silence (docs/design/web-pro-truthful-failure.md §2.1, owner Q3).
  const [cardFailed, setCardFailed] = useState<LoadFailure | false>(false);
  const [cardKey, setCardKey] = useState(0);
  useEffect(() => {
    let active = true;
    if (appt.salonClientId && canViewClients) {
      getClientCard(providerId, appt.salonClientId).then((r) => {
        if (!active) return;
        if (r.status === 200 && r.card) {
          setCard(r.card);
          setCardFailed(false);
        } else {
          setCardFailed(loadFailure(r.status));
        }
      });
    }
    return () => {
      active = false;
    };
  }, [providerId, appt.salonClientId, canViewClients, cardKey]);

  async function act(fn: () => Promise<{ ok: boolean; status: number; error?: string }>) {
    setBusy(true);
    const r = await fn();
    setBusy(false);
    if (r.ok) return onChanged();
    // A14d: this was the only surface with NO conflict branch at all — a taken
    // slot, a stale status and a server error were one sentence. `proAction`
    // has always returned the code; nothing read it.
    onToast(
      conflictMessage(r.error, {
        audience: "salon",
        taken: "Créneau indisponible.",
        fallback: writeFailureMessage(r.status, "Action impossible. Réessayez."),
      }),
      "error",
    );
    // Nobody knows whether it was done: the agenda is read again behind the
    // sentence (docs/design/network-time-limits.md §4.2).
    if (r.status === 504) onChanged();
  }

  return (
    <div
      id="pro-journal-panel"
      // A NON-modal dialog (role without aria-modal): it has its own close
      // button and overlays content, but no scrim and no trap. The role also
      // lets the journal shortcuts' [role="dialog"] guard see it — B7's
      // review caught ←/→ changing the day UNDER the open panel.
      role="dialog"
      aria-label="Détails du rendez-vous"
      // The panel is NOT modal — no scrim, doesn't block the page — so it sits
      // at `dropdown`, under the drawer's scrim (`overlay`) and the drawer
      // itself (`modal`). It used to be `z-40`, tying with the drawer and
      // painting over it on a phone (see tests/e2e/z-layers.spec.ts).
      className="fixed inset-y-0 right-0 z-dropdown flex w-full max-w-sm flex-col border-l border-border bg-secondary shadow-xl"
    >
      <div className="flex items-center justify-between border-b border-border p-m">
        <h2 className="text-titleLarge font-semibold text-textPrimary">
          Détails du rendez-vous
        </h2>
        <button
          type="button"
          onClick={onClose}
          aria-label="Fermer"
          className="-m-m flex min-h-12 min-w-12 items-center justify-center text-iconXS text-textTertiary"
        >
          ✕
        </button>
      </div>

      <div className="flex-1 space-y-m overflow-auto p-m">
        {/* Client */}
        <div>
          <p className="flex items-center gap-s font-medium text-textPrimary">
            {appt.clientDisplayName ?? appt.clientName ?? "Client"}
            {noShowBadge(appt.clientNoShowCount) !== "none" ? (
              <Chip
                variant={
                  noShowBadge(appt.clientNoShowCount) === "red"
                    ? "tinted"
                    : "neutral"
                }
                tint="error"
              >
                {noShowLabel(appt.clientNoShowCount ?? 0)}
              </Chip>
            ) : null}
          </p>
          {appt.clientPhone ? (
            <p className="text-bodyMedium text-textSecondary">
              {maskPhone(appt.clientPhone)}
            </p>
          ) : null}

          {!card && cardFailed ? (
            <div className="mt-s flex flex-wrap items-center gap-s">
              <p role="alert" className="text-bodySmall text-error">
                {loadFailureMessage(cardFailed, "Fiche client indisponible.")}
              </p>
              <Button variant="secondary" onClick={() => setCardKey((k) => k + 1)}>
                Réessayer
              </Button>
            </div>
          ) : null}
          {card ? (
            <div className="mt-s rounded-lg bg-surface p-s text-bodySmall text-textSecondary">
              <div className="flex justify-between">
                <span>{countFr(card.stats.visits, "visite", "visites")}</span>
                <span>{formatFcfa(card.stats.spentFcfa, currency)}</span>
                <span>
                  {countFr(card.stats.noShows, "absence", "absences")}
                </span>
              </div>
              {/* clip-ok: a PREVIEW of the note, in guillemets, with « Voir la
                  fiche » rendered immediately below it, linking to the client
                  record where the note is shown in full. One line of prose is
                  the intended shape; the full text is one click away. */}
              {card.notes[0] ? (
                <p className="mt-xs truncate text-textTertiary">
                  « {card.notes[0].body} »
                </p>
              ) : null}
              <Link
                href={`/pro/clients/${appt.salonClientId}`}
                className="mt-xs inline-block text-textTertiary underline"
              >
                Voir la fiche
              </Link>
            </div>
          ) : null}
        </div>

        {/* Facts */}
        <dl className="space-y-xs text-bodyMedium">
          <Row label="Statut" value={statusLabelFr(key)} />
          <Row
            label="Date"
            value={formatDateTimeFr(appt.appointmentDate, tz)}
          />
          <BookingNote appt={appt} />
          <BookingServices appt={appt} services={services} />
          {typeof appt.totalPrice === "number" ? (
            <Row
              label="Total"
              value={formatFcfa(appt.totalPrice, appt.currency ?? currency)}
            />
          ) : null}
          {hasDeposit ? (
            <Row
              label="Acompte annoncé"
              value={formatFcfa(appt.depositAmount ?? 0, appt.currency ?? currency)}
            />
          ) : null}
        </dl>

        {hasDeposit ? (
          // Keyed: another block in the same panel is another screenshot —
          // never a frame of the previous one, never its open Lightbox.
          <ProDepositProof
            key={appt.id}
            appointmentId={appt.id}
            hasProof={!!appt.depositScreenshotUrl}
            pending={appt.status === "pending"}
            canView={canViewDeposit}
          />
        ) : null}

        <Link
          href={`/pro/rendez-vous/${appt.id}${bookingQuery}`}
          className="inline-flex min-h-12 items-center text-bodyMedium text-textTertiary underline"
        >
          Voir le rendez-vous
        </Link>
      </div>

      {/* Actions by state */}
      <div className="space-y-s border-t border-border p-m">
        {appt.status === "pending" && canManageAll ? (
          <div className="flex gap-s">
            <Button
              onClick={() => act(() => proAction(appt.id, "accept"))}
              disabled={busy}
            >
              Accepter
            </Button>
            <Button
              variant="secondary"
              onClick={() => act(() => proAction(appt.id, "reject"))}
              disabled={busy}
            >
              Refuser
            </Button>
          </div>
        ) : null}
        {appt.status === "confirmed" ? (
          <div className="flex flex-wrap gap-s">
            {key !== "arrived" && canManageAll ? (
              <Button
                onClick={() => act(() => arriveAppointment(appt.id))}
                disabled={busy}
              >
                Client arrivé
              </Button>
            ) : null}
            <Button
              variant="secondary"
              onClick={() => act(() => proAction(appt.id, "complete"))}
              disabled={busy}
            >
              Terminé
            </Button>
            {/* Only once the start is past, and always confirmed — the app
                (pro_appointment_detail_screen.dart:351-369). The server takes
                a no-show at any hour and it is terminal: this is the guard. */}
            {hasStarted(appt.appointmentDate) ? (
              <NoShowAction
                key={appt.id}
                label="Non présenté"
                depositAmount={appt.depositAmount}
                busy={busy}
                onConfirm={() => act(() => proAction(appt.id, "no-show"))}
              />
            ) : null}
          </div>
        ) : null}

        {(appt.status === "pending" || appt.status === "confirmed") &&
        canManageAll ? (
          !reprog ? (
            <Button
              variant="secondary"
              disabled={busy}
              onClick={() => {
                setReprog(true);
                // Prefill with the SALON wall-clock (multi-pays MP3 — the old
                // ISO-prefix reads were the UTC clock face).
                setReprogDate(salonDayKey(new Date(appt.appointmentDate), tz));
                setReprogTime(hhmm(minutesOfDay(appt.appointmentDate, tz)));
              }}
            >
              Reprogrammer
            </Button>
          ) : (
            <div className="w-full rounded-lg bg-surface p-s">
              <div className="flex flex-wrap gap-xs">
                <input
                  type="date"
                  aria-label="Nouvelle date"
                  // A14d: a `min` this field never had. NO `max` — the salon is
                  // exempt from its own booking window (it owns its calendar), so
                  // only the past is out of bounds here.
                  min={salonToday(new Date(), tz)}
                  value={reprogDate}
                  onChange={(e) => setReprogDate(e.target.value)}
                  className="min-h-12 rounded-control border border-primary bg-secondary px-s py-xs text-bodyLarge text-textPrimary focus:border-borderFocus focus:ring-1 focus:ring-borderFocus"
                />
                <input
                  type="time"
                  aria-label="Nouvelle heure"
                  step={900}
                  value={reprogTime}
                  onChange={(e) => setReprogTime(e.target.value)}
                  className="min-h-12 rounded-control border border-primary bg-secondary px-s py-xs text-bodyLarge text-textPrimary focus:border-borderFocus focus:ring-1 focus:ring-borderFocus"
                />
              </div>
              <div className="mt-s flex gap-s">
                <Button variant="secondary" onClick={() => setReprog(false)}>
                  Annuler
                </Button>
                <Button
                  disabled={busy || !reprogDate || !reprogTime}
                  onClick={() =>
                    act(() =>
                      rescheduleAppointment(
                        appt.id,
                        // The picked wall-clock IS salon time — offset-aware
                        // build through the seam (multi-pays MP3).
                        combineDateTime(reprogDate, reprogTime, tz) ?? "",
                      ),
                    )
                  }
                >
                  OK
                </Button>
              </div>
            </div>
          )
        ) : null}
      </div>
    </div>
  );
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between gap-m">
      <dt className="text-textTertiary">{label}</dt>
      <dd className="text-right text-textPrimary">{value}</dd>
    </div>
  );
}
