import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/// B16.4c (docs/design/auth-store-twins.md §5.6, decision 284): when the
/// server refuses a Google or Apple sign-in with `409 social_link_taken` (the
/// address's Pro account is linked to ANOTHER Google account / Apple ID),
/// /pro/connexion says which link it is and points to the e-mail code — in
/// place of « Connexion … impossible. », announced, brought into view, and
/// with no « Créer mon compte » link anywhere under it: the account exists.
///
/// The component is the real one; only the two providers' SDK seams are
/// stubbed (Google's script, Apple's popup), as no e2e here can drive them.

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

function answer(status: number, body: unknown) {
  const fn = vi.fn(async (url: string) => {
    if (url === '/api/pro/auth/google' || url === '/api/pro/auth/apple') {
      return new Response(JSON.stringify(body), { status });
    }
    return new Response('{}', { status: 404 });
  });
  vi.stubGlobal('fetch', fn);
  return fn;
}

describe('/pro/connexion — social_link_taken (B16.4c)', () => {
  const scrolled = vi.fn();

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
  });

  it('Google: « relié à un autre compte Google », announced, brought into ' +
    'view, and no « Créer mon compte » under it', async () => {
    answer(409, { error: 'social_link_taken' });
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
    expect(
      screen.getByRole('button', { name: 'Continuer avec e-mail' }),
      'the way in the line names, on the same screen',
    ).toBeTruthy();
    await waitFor(() => expect(scrolled).toHaveBeenCalled());
    expect(scrolled.mock.contexts.at(-1)).toBe(alert);
  });

  it('Apple: « relié à un autre identifiant Apple »', async () => {
    answer(409, { error: 'social_link_taken' });
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Apple' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toBe(apple);
    expect(screen.queryByText('Connexion Apple impossible.')).toBeNull();
    expect(screen.queryByRole('link', { name: 'Créer mon compte' })).toBeNull();
  });

  it('another refusal keeps « Connexion Google impossible. » and the sign-up ' +
    'link (a control)', async () => {
    answer(400, { error: 'token_rejected' });
    render(<ProLoginOptions onSuccess={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Continuer avec Google' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toBe('Connexion Google impossible.');
    expect(screen.getByText(/Pas encore de compte/)).toBeTruthy();
  });
});
