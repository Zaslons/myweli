import {
  API_REFRESH_LIMIT_MS,
  apiLimitMs,
  fetchWithin,
  NoAnswerError,
} from './network-limits';
import { apiBase } from './server-api';

/// The web server's calls to the API: every one goes through here, so that none
/// waits for ever (docs/design/network-time-limits.md §3, §5.5). Node alone
/// waits 300 s for an answer to start.

/// The time one browser request may spend on the API, however many calls it
/// takes: the call, a renewal of the session, the call again. Past it the
/// browser would stop listening first.
export class ApiTime {
  private readonly end: number;

  constructor(path: string, init?: RequestInit) {
    this.end = Date.now() + apiLimitMs(path, init);
  }

  /// `fetch` to the API within what is left, [atMost] ms at the most. Throws a
  /// [NoAnswerError] when the time is up — before asking, once it already is.
  async fetch(path: string, init?: RequestInit, atMost = Infinity): Promise<Response> {
    const left = Math.min(this.end - Date.now(), atMost);
    if (left <= 0) throw new NoAnswerError();
    return fetchWithin(`${apiBase}${path}`, init, { start: left, silence: null });
  }

  /// A renewal: one try, and one more at once when nothing usable came back, for
  /// whatever reason, as in the apps. The API may have renewed the session and
  /// lost only its answer; it takes the same token again for 30 s.
  async renew(path: string, init: RequestInit): Promise<Response> {
    try {
      return await this.fetch(path, init, API_REFRESH_LIMIT_MS);
    } catch {
      return this.fetch(path, init, API_REFRESH_LIMIT_MS);
    }
  }
}

/// What the browser is told when the API gave no usable answer. A read: 502,
/// « we could not ask ». A save that reached its limit: 504, « it may be there »
/// (`writeFailureMessage`), which a save under a key asks again by itself.
export function unanswered(
  cause: unknown,
  init?: RequestInit,
): { status: 502 | 504; body: { error: string } } {
  const read = (init?.method ?? 'GET').toUpperCase() === 'GET';
  return cause instanceof NoAnswerError && !read
    ? { status: 504, body: { error: 'no_answer' } }
    : { status: 502, body: { error: 'bad_gateway' } };
}

/// One call to the API for a route that needs no session. Never throws: no
/// answer is [unanswered], as a `Response` like any other.
export async function askApi(path: string, init?: RequestInit): Promise<Response> {
  try {
    return await new ApiTime(path, init).fetch(path, init);
  } catch (cause) {
    const { status, body } = unanswered(cause, init);
    return Response.json(body, { status });
  }
}
