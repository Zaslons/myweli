'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { writeFailureMessage } from '../../lib/api/network';
import { useFieldErrors } from '../../lib/forms/useFieldErrors';
import {
  PHONE_INVALID,
  normalizePhone,
  phoneFieldError,
} from '../../lib/phone';
import { PhoneField } from '../PhoneField';
import { TextField } from '../TextField';
import {
  addSalon,
  getMyProvider,
  selectSalon,
} from '../../lib/api/pro';
import { teamErrorCta, teamErrorMessage } from '../../lib/pro/team';
import { Button } from '../Button';
import { LocalityPicker } from './LocalityPicker';

const BUSINESS_TYPES = [
  { value: 'salon', label: 'Salon de beauté' },
  { value: 'barber', label: 'Barbier' },
  { value: 'spa', label: 'Spa' },
  { value: 'nailSalon', label: 'Institut de manucure' },
  { value: 'massage', label: 'Massage' },
  { value: 'other', label: 'Autre' },
];

/// « Ajouter un salon » (module `access` R6 — docs/design/
/// team-access-r6-multi-salons.md §6): the register business fields WITHOUT
/// the identity block (the session already exists). Réseau-gated
/// SERVER-side (403 `reseau_required` / 409 `salon_limit` — rendered via
/// the shared French table). Success switches to the new DRAFT salon and
/// lands on the dashboard, where the GoLiveCard checklist is the same setup
/// arc as the first salon.
export function AddSalonClient() {
  const router = useRouter();
  const [businessName, setBusinessName] = useState('');
  const [businessType, setBusinessType] = useState('salon');
  const [phone, setPhone] = useState<string | undefined>(undefined);
  // PhoneField reads `initialValue` once, at mount, and the account phone
  // answers later — the field used to show a bare « +225 » while the submit
  // carried the account number. It now waits, disabled, for that answer and
  // mounts once with it: what it SHOWS is what is sent.
  const [phoneReady, setPhoneReady] = useState(false);
  const [address, setAddress] = useState('');
  // Multi-pays MP3: the locality area — optional here, the publish gate
  // enforces it (T57).
  const [areaId, setAreaId] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [refusal, setRefusal] = useState<{ status: number; error?: string } | null>(null);
  // §14 rules 1/2/5 (web-b4-controls.md): the old fieldError <p> named the
  // failing field in a form-level message — it now renders under the field.
  const fields = useFieldErrors({
    businessName: (v: string) =>
      v.trim() !== '' ? null : 'Saisissez le nom du salon.',
    // Optional: empty falls back to the account phone server-side
    // (docs/design/phone-national-length.md §2.4).
    phone: (v: string) => phoneFieldError(v, { required: false }),
  });

  useEffect(() => {
    let active = true;
    (async () => {
      try {
        const me = await getMyProvider();
        if (me.status === 401) {
          router.replace('/pro/connexion');
          return;
        }
        // The account's contact number is the sensible default (editable —
        // a second salon often has its own line).
        if (active && me.status === 200 && me.profile?.account.phoneNumber) {
          setPhone((current) => current ?? me.profile!.account.phoneNumber);
        }
      } finally {
        // Whatever the answer — a failed read leaves an empty, usable field.
        if (active) setPhoneReady(true);
      }
    })();
    return () => {
      active = false;
    };
  }, [router]);

  async function submit() {
    if (!fields.validate({ businessName, phone })) return;
    setRefusal(null);
    setBusy(true);
    const r = await addSalon({
      businessName: businessName.trim(),
      businessType,
      phoneNumber: normalizePhone(phone) || undefined,
      address: address.trim() === '' ? undefined : address.trim(),
      areaId: areaId ?? undefined,
    });
    if (!r.ok || !r.salon) {
      setBusy(false);
      // The server refusing the number is the field's fault (§14 rule 1) —
      // not a generic « Réessayez » that cannot succeed.
      if (r.error === 'invalid_phone') {
        fields.set('phone', PHONE_INVALID);
        return;
      }
      setRefusal(r);
      return;
    }
    // Switch to the new draft, then land on its dashboard (the GoLiveCard
    // checklist = the onboarding surface on web).
    await selectSalon(r.salon.salonId);
    router.replace('/pro');
    // busy stays true through the redirect — no double submit.
  }

  const cta = teamErrorCta(refusal?.error);

  return (
    <div className="max-w-xl">
      <h1 className="text-headlineSmall font-semibold text-textPrimary">
        Ajouter un salon
      </h1>
      <p className="mt-xs text-bodyMedium text-textSecondary">
        Le nouveau salon démarre en brouillon avec sa propre configuration :
        fiche, catalogue, équipe, offre et période d’essai.
      </p>

      <TextField
        className="mt-l"
        label="Nom du salon"
        value={businessName}
        onChange={(e) => {
          setBusinessName(e.target.value);
          fields.revalidate('businessName', e.target.value);
        }}
        placeholder="Ex : Salon Excellence Yopougon"
        error={fields.errors.businessName}
      />
      <label className="mt-m block text-labelMedium text-textSecondary">
        Type d’entreprise
        <select
          value={businessType}
          onChange={(e) => setBusinessType(e.target.value)}
          className="mt-xs block w-full min-h-12 rounded-control border border-primary bg-surface p-m text-bodyLarge text-textPrimary"
        >
          {BUSINESS_TYPES.map((t) => (
            <option key={t.value} value={t.value}>
              {t.label}
            </option>
          ))}
        </select>
      </label>
      <div className="mt-m">
        <PhoneField
          // One remount, when the account phone has answered (phoneReady).
          key={phoneReady ? 'ready' : 'loading'}
          label="Téléphone du salon"
          initialValue={phone}
          disabled={!phoneReady}
          onChange={(v) => {
            setPhone(v);
            fields.revalidate('phone', v);
          }}
          error={fields.errors.phone}
        />
      </div>
      <TextField
        className="mt-m"
        label="Adresse (optionnelle)"
        value={address}
        onChange={(e) => setAddress(e.target.value)}
        placeholder="Quartier, commune…"
      />

      {/* Multi-pays MP3: où se trouve le salon (recommandé — requis pour la
          mise en ligne). */}
      <div className="mt-m">
        <LocalityPicker areaId={areaId} onChange={setAreaId} />
      </div>

      {refusal ? (
        <p role="alert" className="mt-s text-bodyMedium text-error">
          {writeFailureMessage(refusal.status, teamErrorMessage(refusal.error))}
        </p>
      ) : null}
      {cta ? (
        <Link href={cta.href} className="mt-xs inline-block text-bodyMedium underline">
          {cta.label}
        </Link>
      ) : null}

      <div className="mt-l">
        <Button onClick={submit} disabled={busy || businessName.trim() === ''}>
          {busy ? 'Création…' : 'Créer le salon'}
        </Button>
      </div>

      <p className="mt-m text-bodySmall text-textTertiary">
        Réservé à l’offre Réseau. Le badge « Vérifié » de votre compte
        s’applique automatiquement au nouveau salon.
      </p>
    </div>
  );
}
