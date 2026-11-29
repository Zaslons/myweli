import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/// B16.4c (docs/design/auth-store-twins.md §5.6, decision 284): when the
/// server refuses a Google or Apple sign-in with `409 social_link_taken` (the
/// address's Pro account is linked to ANOTHER Google account / Apple ID),
/// /pro/connexion says which link it is and points to the e-mail code — in
/// place of « Connexion … impossible. », announced, brought into view, and
/// with no « Créer mon compte » link anywhere under it: the account exists.
/// The layout itself (the line wholly in view at doubled text) is the e2e's,
/// `tests/e2e/pro-link-taken.spec.ts`: jsdom has none.
///
/// The component is the real one; only the two providers' SDK seams are
/// stubbed (Google's button, Apple's popup).

vi.mock('../components/auth/GoogleSignInButton', () => ({
  GoogleSignInButton: ({
    onCredential,
  }: {
    onCredential: (credential: string) => void | Promise<void>;
  }) => (
    <button type="button" onClick={() => void onCredential('google-cred')}>
      Continuer avec Google
    </button>
  ),
}));

vi.mock('../lib/auth/apple', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../lib/auth/apple')>()),
  appleIdentity: async () => ({ identityToken: 'apple-token', nonce: 'n' }),
}));

import { ProLoginOptions } from '../components/pro/ProLoginOptions';

const google =
  'Votre compte MyWeli Pro est relié à un autre compte Google. ' +
  'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
const apple =
  'Votre compte MyWeli Pro est relié à un autre identifiant Apple. ' +
  'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';

type Reply = { status: number; body: unknown } | Promise<{ status: number; body: unknown }>;

/// Each social call takes the next reply in [replies]; the e-mail routes
/// answer as a code sign-in would, so the other steps can be reached.
function answer(replies: Reply[], email?: { verify: Reply }) {
  const fn = vi.fn(async (url: string) => {
    if (url === '/api/pro/auth/google' || url === '/api/pro/auth/apple') {
      const r = await (replies.shift() ?? { status: 500, body: {} });
      return new Response(JSON.stringify(r.body), { status: r.status });
    }
    if (url === '/api/pro/auth/email/request') {
      return new Response(JSON.stringify({ expiresInSeconds: 300 }), { status: 202 });
    }
    if (url === '/api/pro/auth/email/verify' && email) {
      const r = await email.verify;
      return new Response(JSON.stringify(r.body), { status: r.status });
    }
    if (url === '/api/pro/auth/invitations/accept') {
      return new Response(JSON.stringify({ error: 'invitation_expired' }), { status: 409 });
    }
    return new Response('{}', { status: 404 });
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

const linkTaken = { status: 409, body: { error: 'social_link_taken' } };

describe('/pro/connexion — social_link_taken (B16.4c)', () => {
  const scrolled = vi.fn();
  const original = Element.prototype.scrollIntoView;

  beforeEach(() => {
    vi.stubEnv('NEXT_PUBLIC_GOOGLE_CLIENT_ID', 'g.apps.googleusercontent.com');
    vi.stubEnv('NEXT_PUBLIC_APPLE_CLIENT_ID', 'com.myweli.test');
    scrolled.mockClear();
    Element.prototype.scrollIntoView = scrolled;
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
    Element.prototype.scrollIntoView = original;
  });

  it('Google: « relié à un autre compte Google », announced, brought into ' +
    'view with no animation, and no « Créer mon compte » under it', async () => {
    answer([linkTaken]);
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Google' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toBe(google);
    expect(screen.queryByText('Connexion Google impossible.')).toBeNull();
    expect(
      screen.queryByRole('link', { name: 'Créer mon compte' }),
      'the account exists: no sign-up link',
    ).toBeNull();
    expect(screen.queryByText(/Pas encore de compte/)).toBeNull();
    await waitFor(() => expect(scrolled).toHaveBeenCalled());
    expect(scrolled.mock.contexts.at(-1)).toBe(alert);
    // `nearest` — no move when it is in view; no `behavior: 'smooth'` — a
    // jump, not an animation (SYSTEM.md §11.1 RevealWhenShown, WEB-SYSTEM).
    expect(scrolled).toHaveBeenLastCalledWith({ block: 'nearest' });
  });

  it('Apple: « relié à un autre identifiant Apple », brought into view', async () => {
    answer([linkTaken]);
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Apple' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toBe(apple);
    expect(screen.queryByText('Connexion Apple impossible.')).toBeNull();
    expect(screen.queryByRole('link', { name: 'Créer mon compte' })).toBeNull();
    await waitFor(() => expect(scrolled.mock.contexts.at(-1)).toBe(alert));
  });

  it('a second tap: the nudge stays hidden while the retry runs, and the ' +
    'line is announced and brought into view again', async () => {
    let release: (r: { status: number; body: unknown }) => void = () => {};
    const second = new Promise<{ status: number; body: unknown }>((r) => {
      release = r;
    });
    answer([linkTaken, second]);
    render(<ProLoginOptions onSuccess={() => {}} />);
    const button = screen.getByRole('button', { name: 'Continuer avec Google' });
    fireEvent.click(button);
    await screen.findByRole('alert');
    await waitFor(() => expect(scrolled).toHaveBeenCalledTimes(1));

    fireEvent.click(button);
    await waitFor(() => expect(screen.queryByRole('alert')).toBeNull());
    expect(
      screen.queryByText(/Pas encore de compte/),
      'no flash of the sign-up nudge while the retry runs',
    ).toBeNull();
    release(linkTaken);
    const again = await screen.findByRole('alert');
    expect(again.textContent).toBe(google);
    await waitFor(() => expect(scrolled).toHaveBeenCalledTimes(2));
  });

  it('another refusal keeps « Connexion Google impossible. » and the sign-up ' +
    'link (a control)', async () => {
    answer([{ status: 400, body: { error: 'token_rejected' } }]);
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Google' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toBe('Connexion Google impossible.');
    expect(screen.getByText(/Pas encore de compte/)).toBeTruthy();
  });

  it('the code step\'s alert is brought into view too', async () => {
    answer([], { verify: { status: 0, body: {} } });
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.change(screen.getByLabelText('Votre e-mail'), {
      target: { value: 'salon@exemple.ci' },
    });
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec e-mail' }));
    const code = await screen.findByLabelText(/Code/);
    fireEvent.change(code, { target: { value: '123456' } });
    fireEvent.click(screen.getByRole('button', { name: 'Se connecter' }));

    const alert = await screen.findByRole('alert');
    await waitFor(() => expect(scrolled.mock.contexts.at(-1)).toBe(alert));
  });

  it('the invitations step\'s alert is brought into view too', async () => {
    answer([
      {
        status: 202,
        body: {
          invitations: [
            {
              id: 'inv1',
              providerId: 'p1',
              salonName: 'Beauté Divine',
              role: 'manager',
              roleLabel: 'Manager',
              expiresAt: '2099-01-01T00:00:00.000Z',
            },
          ],
        },
      },
    ]);
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Google' }));
    fireEvent.click(await screen.findByRole('button', { name: /Rejoindre/ }));

    const alert = await screen.findByRole('alert');
    await waitFor(() => expect(scrolled.mock.contexts.at(-1)).toBe(alert));
  });
});
