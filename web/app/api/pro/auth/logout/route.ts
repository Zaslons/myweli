import type { NextRequest } from 'next/server';
import { logoutViaBackend } from '../../../../../lib/logout-bff';
import { clearProSessionCookies, PRO_RT_COOKIE } from '../../../../../lib/session';

/// Pro BFF: end the provider web session — on the server, then here.
/// Design: docs/design/backend-session-end.md §3.7, §15.
export async function POST(req: NextRequest) {
  return logoutViaBackend(req, {
    path: '/auth/provider/logout',
    refreshCookie: PRO_RT_COOKIE,
    clear: clearProSessionCookies,
  });
}
