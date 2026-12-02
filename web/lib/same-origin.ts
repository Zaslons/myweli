import type { NextRequest } from 'next/server';

/// Did one of THIS site's own pages send this request? For the routes another
/// page must not be able to trigger: the two logouts
/// (docs/design/backend-session-end.md §3.7, threat T88).
///
/// `SameSite=Lax` does not cover them. A page on another `myweli.com` host is
/// the same SITE, so its POST carries the cookies; and a form posted from
/// anywhere is a top-level navigation, whose answer may clear them.
///
/// - `Sec-Fetch-Site` first: the browser writes it, no page can. Anything but
///   `same-origin` is refused.
/// - A browser too old to send it: `Origin`, which every browser sends with a
///   POST, against the host that was asked. `null` (a sandboxed frame, a
///   `no-referrer` form) matches no host.
/// - Neither: not a browser a page could be driving, so there is no session of
///   anyone else's to end.
export function isSameOrigin(req: NextRequest): boolean {
  const site = req.headers.get('sec-fetch-site');
  if (site !== null) return site === 'same-origin';
  const origin = req.headers.get('origin');
  if (origin === null) return true;
  try {
    return new URL(origin).host === req.headers.get('host');
  } catch {
    return false;
  }
}
