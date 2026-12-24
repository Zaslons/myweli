'use client';

import { useRef, useState } from 'react';
import { focusOnMount } from '../../lib/focusOnMount';
import { NO_CONNECTION_MESSAGE, writeFailureMessage } from '../../lib/api/network';
import { attachDepositProof, uploadDepositProof } from '../../lib/booking/deposit';
import { depositRefusedForGood } from '../../lib/booking/deposit-refusal';
import { formatFcfa } from '../../lib/format';
import {
  deepLinkKindIsWave,
  findOperator,
  operatorLabel,
  waveDeepLink,
} from '../../lib/mobile-money';
import { useLocalities } from '../../lib/use-localities';
import { Button } from '../Button';

/// The block once the server has refused the proof **for good**
/// (docs/design/deposit-proof-late-or-not-due.md §3.3): the sentence, in place
/// of the whole block. Nothing to pay with, no file, no button, and no retry —
/// sending again can never succeed.
///
/// §7's replaced-form pattern, as the « sent » panel below: it takes the focus
/// as it mounts, so it is read out and the keyboard stands on the outcome.
///
/// `takeFocus` is for a page that mounts it more than once: a booking's page
/// is rebuilt by each of its own reloads, and the sentence must not take the
/// focus back from what her next action came to.
export function DepositRefused({
  sentence,
  takeFocus = focusOnMount,
}: {
  sentence: string;
  takeFocus?: (el: HTMLElement | null) => void;
}) {
  return (
    <div ref={takeFocus} tabIndex={-1} className="rounded-lg bg-surface p-m">
      <p className="text-bodyLarge text-error">{sentence}</p>
    </div>
  );
}

/// The pay-later deposit sheet, web edition (K2): amount + the salon's Mobile
/// Money coordinates + screenshot upload. Used on the booking done step AND
/// the mon-compte appointment detail (attach later).
export function DepositProof({
  appointmentId,
  amount,
  operator,
  number,
  currency,
  onAttached,
  onRefusedForGood,
}: {
  appointmentId: string;
  amount: number;
  operator?: string | null;
  number?: string | null;
  /// The salon's currency (multi-pays) — omitted → XOF.
  currency?: string | null;
  onAttached?: () => void;
  /// The server refused the proof for good, with this code. A page that reads
  /// the booking again takes this block off itself: it keeps the sentence.
  onRefusedForGood?: (code: string) => void;
}) {
  const fileRef = useRef<HTMLInputElement>(null);
  // Multi-pays MP3: the operator's display label + the Wave deep link come
  // from the catalog's CLOSED deepLinkKind vocabulary (T56) — never a
  // payload URL. Legacy label values render as-is.
  const { tree } = useLocalities();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState(false);
  // Refused for good: the sentence that replaces the block.
  const [closedFor, setClosedFor] = useState<string | null>(null);

  async function send() {
    const file = fileRef.current?.files?.[0];
    if (!file) return;
    setBusy(true);
    setError(null);
    const upload = await uploadDepositProof(file);
    const attached = upload.ok
      ? await attachDepositProof(appointmentId, upload.key)
      : null;
    setBusy(false);
    // The server answered, and no second sending can succeed: its code decides,
    // never the status — a 409 is also a booking that asks for no deposit.
    const forGood = attached && !attached.ok ? depositRefusedForGood(attached.error) : null;
    if (forGood && attached?.error) {
      setClosedFor(forGood);
      onRefusedForGood?.(attached.error);
      return;
    }
    if (!attached?.ok) {
      // No answer is the network, not the image (§3.2): « Vérifiez l'image »
      // is for a file the sign or storage refused.
      const refused = 'L’envoi a échoué. Vérifiez l’image et réessayez.';
      setError(
        attached
          ? writeFailureMessage(attached.status, refused)
          : !upload.ok && upload.offline
            ? NO_CONNECTION_MESSAGE
            : refused,
      );
      return;
    }
    setSent(true);
    onAttached?.();
  }

  if (closedFor) return <DepositRefused sentence={closedFor} />;

  if (sent) {
    return (
      <div ref={focusOnMount} tabIndex={-1} className="rounded-lg bg-surface p-m">
        <p className="font-medium text-textPrimary">
          Acompte envoyé · en attente de confirmation du salon
        </p>
        <p className="mt-xs text-bodyLarge text-textSecondary">
          Le salon confirme votre rendez-vous dès réception.
        </p>
      </div>
    );
  }

  const opLabel = operator ? operatorLabel(tree, operator) : null;
  const waveHref =
    number && deepLinkKindIsWave(findOperator(tree, operator)?.deepLinkKind)
      ? waveDeepLink(number, amount)
      : null;

  return (
    <div className="rounded-lg bg-surface p-m">
      <p className="font-medium text-textPrimary">
        Acompte à régler : {formatFcfa(amount, currency ?? undefined)}
      </p>
      <p className="mt-xs text-bodyLarge text-textSecondary">
        Payez directement au salon
        {number ? ` (${opLabel ?? 'Mobile Money'} : ${number})` : ''}, puis
        joignez la capture du paiement. MyWeli ne prélève rien.
      </p>
      {waveHref ? (
        <a
          href={waveHref}
          target="_blank"
          rel="noopener noreferrer"
          className="mt-s inline-flex min-h-12 items-center rounded-control border border-primary bg-secondary px-m text-labelLarge font-medium text-textPrimary hover:bg-surfaceVariant"
        >
          Payer avec Wave
        </a>
      ) : null}
      <div className="mt-s flex flex-wrap items-center gap-s">
        <input
          ref={fileRef}
          type="file"
          accept="image/*"
          aria-label="Capture du paiement"
          // A file input is ~322px wide on its own (button + « Aucun fichier
          // choisi »): at 320 it pushed the page sideways inside the detail's
          // card (A2w, type-overflow). It may shrink; its button never does.
          className="min-w-0 max-w-full text-bodyLarge text-textSecondary"
        />
        <Button isLoading={busy} onClick={send}>
          Envoyer la preuve
        </Button>
      </div>
      {error ? (
        <p role="alert" className="mt-s text-bodyMedium text-error">
          {error}
        </p>
      ) : null}
      <p className="mt-s text-bodySmall text-textTertiary">
        Vous pouvez aussi la joindre plus tard depuis « Mon compte » ou l’app.
      </p>
    </div>
  );
}
