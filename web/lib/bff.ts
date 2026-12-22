import { type NextRequest, NextResponse } from 'next/server';
import { ApiTime, unanswered } from './api-call';
import { NoAnswerError } from './network-limits';
import {
  AT_COOKIE,
  clearSessionCookies,
  RT_COOKIE,
  setSessionCookies,
} from './session';

/// BFF core: call the dart_frog API under the session, with **silent refresh**.
/// Reads the access cookie; on 401 uses the refresh cookie → POST /auth/refresh →
/// rotates → retries once → surfaces new tokens for the handler to re-cookie.
/// Design: docs/design/web-m6-account.md.

export type ApiResult = {
  status: number;
  body: unknown;
  tokens?: { at: string; rt: string };
  /// The server said this session is over ([sessionEnded]): `respond` clears
  /// its cookies.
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

/// The answer when the session could not be renewed and the server refused
/// nothing: an error the page can retry, the cookies untouched.
///
/// **A 500, not a 502.** Nothing was done. To `sendIdempotent` a 502 is a lost
/// answer: it asked again at once, into the limit that had just refused it, and
/// then told an online person « Pas de connexion »
/// (docs/design/backend-session-end.md §15.2).
export function renewalUnavailable(): ApiResult {
  return { status: 500, body: { error: 'session_unavailable' } };
}

/// What asking for a new pair of tokens came to, for both BFFs.
///
/// **Only the server's 401 is a refusal.** A 429, a 5xx or an OK that cannot be
/// used says nothing about the session — and the website meets the 429 for
/// other people's calls, its visitors sharing one address in the API's per-IP
/// limit (T71). Signing someone out on one would end a live session. The apps
/// follow the same rule (docs/design/backend-session-end.md §3.7, §15).
///
/// Nothing answered in time, twice ([ApiTime.renew]): `unavailable` too. A line
/// broken twice is thrown on: the 502 of a lost connection, as before.
export async function exchangeRefreshToken(
  time: ApiTime,
  path: '/auth/refresh' | '/auth/provider/refresh',
  refreshToken: string,
): Promise<{ at: string; rt: string } | 'refused' | 'unavailable'> {
  let r: Response;
  try {
    r = await time.renew(path, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ refreshToken }),
    });
  } catch (cause) {
    if (cause instanceof NoAnswerError) return 'unavailable';
    throw cause;
  }
  if (r.status === 401) return 'refused';
  if (!r.ok) return 'unavailable';
  const b = (await r.json().catch(() => ({}))) as {
    accessToken?: string;
    refreshToken?: string;
  };
  return b.accessToken && b.refreshToken
    ? { at: b.accessToken, rt: b.refreshToken }
    : 'unavailable';
}

/// The answer for a session the server ended — expired, signed out elsewhere,
/// or banned. The cookies go with it: kept, the browser re-sent a dead token
/// with every call for thirty days.
export function sessionEnded(): ApiResult {
  return { status: 401, body: { error: 'session_expired' }, ended: true };
}

/// The answer for a 2xx the BFF cannot hand on as one (502, as
/// `app/api/auth/verify` already answers an OK it cannot use). The rotated
/// tokens ride along: the refresh happened, and dropping them would leave the
/// browser holding a refresh token the server has already spent.
export function badGateway(tokens?: { at: string; rt: string }): ApiResult {
  return { status: 502, body: { error: 'bad_gateway' }, tokens };
}

/// Whether a lost 2xx body makes [badGateway]: only for a READ. A write's
/// server ACTED — telling the browser it failed would have a saved booking
/// retried into a 409 on the client's own slot — so its 2xx stays, `{}`
/// as its body: « a write stays ok (the server acted) without its payload »
/// (#620, lib/api/network.ts; docs/design/export-unreadable-200.md §2.1).
export function lostBodyIsBadGateway(res: Response, init: RequestInit): boolean {
  const read = (init.method ?? 'GET').toUpperCase() === 'GET';
  return read && res.ok && res.status !== 204;
}

/// The browser's `Idempotency-Key`, for the six creating POSTs to hand to
/// the API — `/api/bookings`, `/api/pro/appointments`, the client notes,
/// `/api/pro/members`, and since decision 386 a service and a team profile
/// (`/api/pro/catalogue/*`) — and nothing else: each of those routes passes it
/// explicitly; the cores never forward a header on their own
/// (docs/design/write-idempotency.md §4).
export function idempotencyKeyHeader(req: NextRequest): Record<string, string> {
  const key = req.headers.get('idempotency-key');
  return key ? { 'Idempotency-Key': key } : {};
}

/// The channel a booking made on the website declares, sent by
/// `/api/bookings` only — set here, never taken from the browser. The API
/// stamps the booking `web` with it (and `app` without it), for the salon's
/// revenue by channel (docs/design/pro-revenue-analytics.md §8.2, decision
/// 243). It labels the salon's own statistics and nothing else: it is never
/// used for authorisation (threat T85).
export const BOOKING_CHANNEL_HEADER: Readonly<Record<string, string>> = {
  'X-Myweli-Channel': 'web',
};

export async function callApi(
  req: NextRequest,
  path: string,
  init: RequestInit = {},
): Promise<ApiResult> {
  const at = req.cookies.get(AT_COOKIE)?.value;
  const rt = req.cookies.get(RT_COOKIE)?.value;
  if (!at && !rt) return { status: 401, body: { error: 'not_authenticated' } };

  const time = new ApiTime(path, init);
  let res: Response;
  let tokens: { at: string; rt: string } | undefined;
  try {
    res = at ? await call(time, path, init, at) : new Response(null, { status: 401 });
    if (res.status === 401 && rt) {
      const refreshed = await exchangeRefreshToken(time, '/auth/refresh', rt);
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
    // is a 504 instead: it may be there (docs/design/network-time-limits.md §4.2).
    return { ...unanswered(cause, init), tokens };
  }
  let body: unknown;
  try {
    body = await res.json();
  } catch {
    // A READ whose 2xx body is lost between the server and here (cut off,
    // or a proxy's HTML page) is no success: passed on as a 200 `{}`, it
    // read as « the server said nothing » — an empty list in « Mes
    // données ». The server sends a body with every 2xx but a 204, which has
    // none and stays a 204; a write keeps its 2xx; an error keeps its
    // status. Their unreadable bodies stay `{}`
    // (docs/design/export-unreadable-200.md §2.1).
    if (lostBodyIsBadGateway(res, init)) return badGateway(tokens);
    body = {};
  }
  return { status: res.status, body, tokens };
}

/// Put on [res] what the call did to the session: the new cookies if it was
/// refreshed, none left if the server ended it. `respond` does it for every
/// JSON answer; a route that builds another kind (a redirect) calls it itself —
/// rotated tokens dropped on the way leave the browser holding a spent one.
export function carrySession(res: NextResponse, result: ApiResult): NextResponse {
  if (result.tokens) setSessionCookies(res, result.tokens.at, result.tokens.rt);
  if (result.ended) clearSessionCookies(res);
  return res;
}

/// Build the handler's NextResponse, with the session's cookies as the call
/// left them ([carrySession]).
export function respond(result: ApiResult): NextResponse {
  const res =
    result.status === 204
      ? new NextResponse(null, { status: 204 })
      : NextResponse.json(result.body, { status: result.status });
  return carrySession(res, result);
}

// --- appointment enrichment ---------------------------------------------------
//
// **The fetching is gone, and that is the change.** This block used to call
// the PUBLIC `GET /providers/{id}` once per distinct salon just to print a
// name, and returned `{}` when that failed — so a client looking at their own
// booking silently lost the salon's name, the « Voir le salon » link, the
// contact buttons, the service list and the Mobile Money handle they owed a
// deposit to. Decision C closes that route for a salon that is `draft` or
// `suspended`, which would have made the silent version the normal one.
//
// The server enriches now (`withProviderFacts`): `/appointments` is
// authenticated and scoped to the caller, so it is the endpoint that owns the
// relationship and the only one that may serve a hidden salon's facts without
// giving an anonymous caller an enumeration oracle. What is left here is the
// one fact the server does not send.

type RawAppt = Record<string, unknown> & { userId?: string };

/// `salonEntered` — was this booking typed by the SALON rather than made by
/// the client? The backend marks it with a sentinel `userId`.
///
/// Mobile derives the same fact from `clientName != null`. One product fact,
/// two client derivations: a candidate for the backend to own, recorded in
/// `salon-state-and-refusals.md` §9 rather than fixed here.
function withSalonEntered(a: RawAppt) {
  return { ...a, salonEntered: a.userId === 'manual' };
}

/// Enrich a list response (`{ items: [...] }`). The server always sends
/// `items` (`routes/appointments/index.dart`), so a 200 without a list lost
/// it on the way: a 502, never `items: []` — « aucun rendez-vous », and an
/// empty section in « Mes données », for a client who has some
/// (docs/design/export-unreadable-200.md §2.1). Any other status passes as
/// it came.
export function enrichAppointments(result: ApiResult): ApiResult {
  if (result.status !== 200) return result;
  const b = result.body as { items?: unknown } | null;
  const items = b?.items;
  if (!Array.isArray(items)) return badGateway(result.tokens);
  return {
    ...result,
    body: { ...b, items: (items as RawAppt[]).map(withSalonEntered) },
  };
}

/// Enrich a single appointment (detail).
export async function enrichAppointment(body: unknown): Promise<unknown> {
  return withSalonEntered(body as RawAppt);
}
