import { type NextRequest, NextResponse } from 'next/server';
import { isSameOrigin } from './same-origin';
import { apiBase } from './server-api';

/// How long « Se déconnecter » waits for the API. Past it the cookies go
/// anyway: a sign-out always completes, and a token the API was not told about
/// ends by its own expiry (docs/design/backend-session-end.md §3.7).
export const LOGOUT_TIMEOUT_MS = 5000;

/// The one trace of a sign-out the API did not confirm — never the token. A
/// route gone or refusing would otherwise look like one that works.
function unconfirmed(path: string, why: number | string): void {
  console.warn(`[logout] ${path} not confirmed: ${why}`);
}

/// Ask the API to end the session this refresh token belongs to — its whole
/// family, so a copy of the token dies too. Best effort: no answer, a timeout
/// or an error status changes nothing for the person signing out.
async function revoke(path: string, refreshToken: string): Promise<void> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), LOGOUT_TIMEOUT_MS);
  try {
    const res = await fetch(`${apiBase}${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ refreshToken }),
      signal: controller.signal,
    });
    if (!res.ok) unconfirmed(path, res.status);
  } catch {
    // The sign-out goes on.
    unconfirmed(path, 'no answer');
  } finally {
    clearTimeout(timer);
  }
}

/// The two logout routes, client and Pro: the API first, while the cookie
/// still names the session, then the cookies. A request another site's page
/// made is refused, and neither step happens.
export async function logoutViaBackend(
  req: NextRequest,
  session: {
    path: '/auth/logout' | '/auth/provider/logout';
    refreshCookie: string;
    clear: (res: NextResponse) => void;
  },
): Promise<NextResponse> {
  if (!isSameOrigin(req)) {
    return NextResponse.json({ error: 'forbidden' }, { status: 403 });
  }
  const refreshToken = req.cookies.get(session.refreshCookie)?.value;
  if (refreshToken) await revoke(session.path, refreshToken);
  const res = NextResponse.json({ ok: true });
  session.clear(res);
  return res;
}
