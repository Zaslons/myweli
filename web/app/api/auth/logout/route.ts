import type { NextRequest } from 'next/server';
import { logoutViaBackend } from '../../../../lib/logout-bff';
import { clearSessionCookies, RT_COOKIE } from '../../../../lib/session';

/// BFF: end the web session — on the server, then here (the httpOnly cookies).
/// Design: docs/design/backend-session-end.md §3.7, §15.
export async function POST(req: NextRequest) {
  return logoutViaBackend(req, {
    path: '/auth/logout',
    refreshCookie: RT_COOKIE,
    clear: clearSessionCookies,
  });
}
