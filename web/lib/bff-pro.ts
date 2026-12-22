import { type NextRequest, NextResponse } from 'next/server';
import { ApiTime, unanswered } from './api-call';
import {
  badGateway,
  exchangeRefreshToken,
  lostBodyIsBadGateway,
  renewalUnavailable,
  sessionEnded,
} from './bff';
import {
  clearProSessionCookies,
  PRO_AT_COOKIE,
  PRO_RT_COOKIE,
  PRO_SALON_COOKIE,
  setProSessionCookies,
} from './session';

/// Pro BFF core — mirror of `callApi` (lib/bff.ts) but on the **pro** cookies and
/// refreshing via `POST /auth/provider/refresh`. Keeps the consumer and provider
/// sessions fully separate. Design: docs/design/web-m7-pro-dashboard.md.

export type ApiResult = {
  status: number;
  body: unknown;
  tokens?: { at: string; rt: string };
  /// The server said this session is over: `respondPro` clears its cookies.
  ended?: boolean;
};

function call(time: ApiTime, path: string, init: RequestInit, accessToken: string) {
  return time.fetch(path, {
    ...init,
    headers: {
      ...(init.headers ?? {}),
      authorization: `Bearer ${accessToken}`,
      ...(init.body ? { 'content-type': 'application/json' } : {}),
    },
  });
}

/// The backend paths whose acting salon is SESSION-resolved (family B) —
/// the R6 salon selection threads onto exactly these; `/providers/{id}/*`
/// already carries its salon explicitly.
const SALON_SCOPED_PREFIXES = ['/me/provider', '/appointments', '/uploads/sign'];

/// R6: append the selected salon (the httpOnly cookie) as `?salonId=` on
/// the session-resolved paths. The server revalidates the membership on
/// every request (T55) — this only picks WHICH salon the session acts in.
function withSalonSelection(req: NextRequest, path: string): string {
  const selected = req.cookies.get(PRO_SALON_COOKIE)?.value;
  if (!selected) return path;
  if (!SALON_SCOPED_PREFIXES.some((p) => path.startsWith(p))) return path;
  if (path.includes('salonId=')) return path; // an explicit choice wins
  const sep = path.includes('?') ? '&' : '?';
  return `${path}${sep}salonId=${encodeURIComponent(selected)}`;
}

export async function callApiPro(
  req: NextRequest,
  rawPath: string,
  init: RequestInit = {},
): Promise<ApiResult> {
  const path = withSalonSelection(req, rawPath);
  const at = req.cookies.get(PRO_AT_COOKIE)?.value;
  const rt = req.cookies.get(PRO_RT_COOKIE)?.value;
  if (!at && !rt) return { status: 401, body: { error: 'not_authenticated' } };

  const time = new ApiTime(path, init);
  let res: Response;
  let tokens: { at: string; rt: string } | undefined;
  try {
    res = at ? await call(time, path, init, at) : new Response(null, { status: 401 });
    if (res.status === 401 && rt) {
      const refreshed = await exchangeRefreshToken(time, '/auth/provider/refresh', rt);
      // A refusal ends the session; a 429 or a 5xx does not (`callApi`'s rule).
      if (refreshed === 'refused') return sessionEnded();
      if (refreshed === 'unavailable') return renewalUnavailable();
      tokens = refreshed;
      res = await call(time, path, init, refreshed.at);
    }
  } catch (cause) {
    // The API never answered (the connection to it broke — possibly after
    // it acted): a 502, the « lost answer » the browser's creating writes
    // ask again with the same Idempotency-Key (lib/api/network.ts). It used
    // to escape the route as an unhandled throw. A save that reached its limit
    // is a 504 instead, as in `callApi`.
    return { ...unanswered(cause, init), tokens };
  }
  let body: unknown;
  try {
    body = await res.json();
  } catch {
    // A read whose 2xx body was lost on the way is a 502, never a 200 `{}`
    // read as « nothing » (an empty export section); a 204 stays a 204, a
    // write keeps its 2xx, an error keeps its status — the same rule as
    // `callApi` (docs/design/export-unreadable-200.md §2.1). The rotated
    // tokens ride along: the refresh happened.
    if (lostBodyIsBadGateway(res, init)) return badGateway(tokens);
    body = {};
  }
  return { status: res.status, body, tokens };
}

export function respondPro(result: ApiResult): NextResponse {
  // 204 carries no body (e.g. service delete).
  const res =
    result.status === 204
      ? new NextResponse(null, { status: 204 })
      : NextResponse.json(result.body, { status: result.status });
  if (result.tokens) {
    setProSessionCookies(res, result.tokens.at, result.tokens.rt);
  }
  if (result.ended) clearProSessionCookies(res);
  return res;
}
