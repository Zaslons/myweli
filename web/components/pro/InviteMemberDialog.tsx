'use client';

import { useRef, useState } from 'react';
import { SubmissionKey, writeFailureMessage } from '../../lib/api/network';
import { createArtist, inviteMember } from '../../lib/api/pro';
import type { Artist } from '../../lib/pro/catalogue';
import {
  ROLE_SUMMARIES,
  type TeamMember,
  type TeamRoleInput,
  teamErrorCta,
  teamErrorMessage,
  validateInviteEmail,
} from '../../lib/pro/team';
import { Button } from '../Button';
import { Modal } from '../Modal';

const ROLE_ORDER: TeamRoleInput[] = ['manager', 'reception', 'staff'];
const ROLE_LABELS: Record<TeamRoleInput, string> = {
  manager: 'Manager',
  reception: 'Réception',
  staff: 'Collaborateur',
};

/// The 3-step invite dialog (team access R5a — docs/design/web-team-access-r5.md
/// §2.1): e-mail (validated, lowercased) → a role card → for a Collaborateur,
/// the employee fiche (existing or « Créer une fiche » inline). All error copy
/// runs through the shared R3 table so the two surfaces never drift.
export function InviteMemberDialog({
  providerId,
  artists,
  onArtistCreated,
  onClose,
  onInvited,
}: {
  providerId: string;
  artists: Artist[];
  onArtistCreated: (a: Artist) => void;
  onClose: () => void;
  onInvited: (member: TeamMember, email: string) => void;
}) {
  const [stepEmail, setStepEmail] = useState('');
  const [role, setRole] = useState<TeamRoleInput | null>(null);
  const [artistId, setArtistId] = useState<string>('');
  const [creatingFiche, setCreatingFiche] = useState(false);
  const [newFicheName, setNewFicheName] = useState('');
  const [busy, setBusy] = useState(false);
  // One Idempotency-Key per submission (docs/design/write-idempotency.md §4).
  const submission = useRef(new SubmissionKey());
  const ficheKey = useRef(new SubmissionKey());
  // The machine code (not the message) — so we can render both the copy and
  // the matching CTA (offer_required/seat_limit → the picker).
  const [refusal, setRefusal] = useState<{ status: number; error?: string } | null>(null);


  const checked = validateInviteEmail(stepEmail);
  const cta = teamErrorCta(refusal?.error);

  async function createFiche() {
    const name = newFicheName.trim();
    if (!name) return;
    setBusy(true);
    setRefusal(null);
    const fiche = { name, specialization: null, imageUrl: null, workingHours: {} };
    const r = await createArtist(providerId, fiche, ficheKey.current.for(fiche));
    setBusy(false);
    if (!r.ok || !r.artist) {
      setRefusal(r);
      return;
    }
    ficheKey.current.settle();
    onArtistCreated(r.artist);
    setArtistId(r.artist.id);
    setCreatingFiche(false);
    setNewFicheName('');
  }

  async function submit() {
    if (!role) return;
    if (role === 'staff' && !artistId) {
      setRefusal({ status: 400, error: 'artist_required' });
      return;
    }
    setBusy(true);
    setRefusal(null);
    const invitation = {
      email: checked.email,
      role,
      artistId: role === 'staff' ? artistId : undefined,
    };
    const r = await inviteMember(invitation, submission.current.for(invitation));
    setBusy(false);
    if (!r.ok || !r.member) {
      setRefusal(r);
      return;
    }
    submission.current.settle();
    onInvited(r.member, checked.email);
  }

  return (
    <Modal title="Inviter un membre" onClose={onClose}>

        <label className="mt-m block text-bodyMedium text-textSecondary">
          Adresse e-mail
          <input
            type="email"
            inputMode="email"
            autoComplete="off"
            value={stepEmail}
            onChange={(e) => setStepEmail(e.target.value)}
            placeholder="collaborateur@exemple.com"
            className="mt-xs block w-full min-h-12 rounded-control border border-primary bg-surface p-m text-bodyLarge text-textPrimary focus:border-borderFocus focus:ring-1 focus:ring-borderFocus"
          />
        </label>

        <fieldset className="mt-m">
          <legend className="text-bodyMedium text-textSecondary">Rôle</legend>
          <div className="mt-xs flex flex-col gap-s">
            {ROLE_ORDER.map((r) => (
              <button
                key={r}
                type="button"
                aria-pressed={role === r}
                onClick={() => {
                  setRole(r);
                  setRefusal(null);
                }}
                className={`rounded-control border px-m py-s text-left ${
                  role === r
                    ? 'border-primary bg-surfaceVariant'
                    : 'border-border bg-surface'
                }`}
              >
                <span className="block text-labelLarge font-medium text-textPrimary">
                  {ROLE_LABELS[r]}
                </span>
                <span
                  // ds-ignore: 2px optical nudge; below the 4px grid floor (see ChangeRoleDialog — the
                  // same role-row).
                  // eslint-disable-next-line tailwindcss/no-arbitrary-value
                  className="mt-[2px] block text-bodySmall text-textTertiary"
                >
                  {ROLE_SUMMARIES[r]}
                </span>
              </button>
            ))}
          </div>
        </fieldset>

        {role === 'staff' ? (
          <div className="mt-m">
            <label
              htmlFor="invite-fiche"
              className="text-bodyMedium text-textSecondary"
            >
              Fiche employé
            </label>
            {/* Each row — the field and its button — wraps when the two
                cannot share a line (WEB-SYSTEM §9 rule 1). A form control's
                automatic minimum width is its intrinsic one (the select's
                longest option, the input's 20 characters), so the field
                needs `min-w-0`; `flex-auto` keeps its natural width where
                there is room, where `flex-1`'s zero basis would squeeze it
                beside the button instead of wrapping. Before: « Créer une
                fiche » ran to x 330 and « Créer » to 343 on a 320 phone at
                normal text (web-dialogs-toast-doubled-text.md §2.2). */}
            {creatingFiche ? (
              <div className="mt-xs flex flex-wrap gap-s">
                <input
                  id="invite-fiche"
                  value={newFicheName}
                  onChange={(e) => setNewFicheName(e.target.value)}
                  placeholder="Nom de l’employé"
                  className="min-h-12 min-w-0 flex-auto rounded-control border border-primary bg-surface p-m text-bodyLarge text-textPrimary focus:border-borderFocus focus:ring-1 focus:ring-borderFocus"
                />
                <Button
                  onClick={createFiche}
                  disabled={busy || !newFicheName.trim()}
                >
                  Créer
                </Button>
              </div>
            ) : (
              <div className="mt-xs flex flex-wrap gap-s">
                <select
                  id="invite-fiche"
                  value={artistId}
                  onChange={(e) => setArtistId(e.target.value)}
                  className="min-h-12 min-w-0 flex-auto rounded-control border border-primary bg-surface p-m text-bodyLarge text-textPrimary"
                >
                  <option value="">Choisir une fiche…</option>
                  {artists.map((a) => (
                    <option key={a.id} value={a.id}>
                      {a.name}
                    </option>
                  ))}
                </select>
                <Button
                  variant="secondary"
                  onClick={() => setCreatingFiche(true)}
                >
                  Créer une fiche
                </Button>
              </div>
            )}
            <p className="mt-xs text-bodySmall text-textTertiary">
              Un collaborateur ne voit que le planning de sa fiche.
            </p>
          </div>
        ) : null}

        {refusal ? (
          <p role="alert" className="mt-s text-bodyMedium text-error">
            {writeFailureMessage(refusal.status, teamErrorMessage(refusal.error, 'invite'))}
          </p>
        ) : null}
        {cta ? (
          <a href={cta.href} className="mt-xs block text-bodyMedium underline">
            {cta.label}
          </a>
        ) : null}

        {/* Wraps: two buttons wider than the panel ran « Annuler » off the
            left at Android's 200 % (WEB-SYSTEM §9 rule 1). */}
        <div className="mt-l flex flex-wrap justify-end gap-s">
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Annuler
          </Button>
          <Button onClick={submit} disabled={busy || !checked.ok || !role}>
            Envoyer l’invitation
          </Button>
        </div>
    </Modal>
  );
}
