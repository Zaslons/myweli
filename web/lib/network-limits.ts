/// How long the website waits, on both sides (docs/design/network-time-limits.md
/// §3): the browser on our web server, and our web server on the API.
///
/// **Whoever waits gives up last**: the API's own limits, then the web server's,
/// then the browser's. Otherwise a person reads « no answer » about something
/// still being done. `tests/network-limits.test.ts` compares these numbers with
/// the app's and with the API's, read in their own files.

// --- the browser → our web server -------------------------------------------

/// A read.
export const READ_LIMIT_MS = 15_000;
/// A save under an `Idempotency-Key`: asked again once by itself, so a person
/// waits twice this at most.
export const KEYED_SAVE_LIMIT_MS = 15_000;
/// Any other save, a sign-in, a code asked for.
export const SAVE_LIMIT_MS = 30_000;
/// The longest silence once an answer has started. A slow answer that keeps
/// coming is never cut.
export const SILENCE_LIMIT_MS = 15_000;
/// The slowest line a photo is still expected to cross: a photo's limit is a
/// save's, plus one second for each of these it carries.
export const UPLOAD_BYTES_PER_SECOND = 40 * 1024;

// --- our web server → the API: the WHOLE answer ------------------------------

/// A read, a public page's, or a save under a key.
export const API_READ_LIMIT_MS = 12_000;
/// Any other save.
export const API_SAVE_LIMIT_MS = 25_000;
/// One try at renewing a session; there are two at most, inside the 30 s during
/// which the API still takes the same token (`kRefreshReuseGrace`).
export const API_REFRESH_LIMIT_MS = 5_000;

export const IDEMPOTENCY_KEY_HEADER = 'Idempotency-Key';

export type RequestLimits = {
  /// Until the answer starts.
  start: number;
  /// Between two pieces of the answer. `null`: [start] covers it all.
  silence: number | null;
};

/// The limit was reached. Any other failure of the network keeps its own error.
export class NoAnswerError extends Error {
  /// Without the address: an error ends up in reports.
  constructor() {
    super('No answer in time');
    this.name = 'NoAnswerError';
  }
}

const READS = new Set(['GET', 'HEAD']);

/// Asks for the right to send a photo, and changes nothing.
const ASKS_ONLY = /\/uploads\/sign$/;

/// A sign-in, a code asked for, a sign-out, a change of salon (the choice is a
/// cookie that only the answer can set): the longer limit, but nothing a person
/// could go and check afterwards.
const NOTHING_TO_CHECK =
  /\/auth\/(request-otp|verify|google|apple|logout|email\/(request|verify))$|\/salons\/select$/;

function hasKey(init?: RequestInit): boolean {
  return new Headers(init?.headers).has(IDEMPOTENCY_KEY_HEADER);
}

function reads(init?: RequestInit): boolean {
  return READS.has((init?.method ?? 'GET').toUpperCase());
}

/// The limits of one browser request, read from the request itself, so that no
/// screen has one to remember. `maySave`: giving up on it leaves a doubt, the
/// server may have done it.
export function browserLimits(
  url: string,
  init?: RequestInit,
): RequestLimits & { maySave: boolean } {
  const path = url.split('?')[0];
  if (reads(init) || ASKS_ONLY.test(path)) {
    return { start: READ_LIMIT_MS, silence: SILENCE_LIMIT_MS, maySave: false };
  }
  return {
    start: hasKey(init) ? KEYED_SAVE_LIMIT_MS : SAVE_LIMIT_MS,
    silence: SILENCE_LIMIT_MS,
    maySave: !NOTHING_TO_CHECK.test(path),
  };
}

/// The limits of a photo or a document of [bytes] sent straight to storage.
export function uploadLimits(bytes: number): RequestLimits {
  return {
    start: SAVE_LIMIT_MS + Math.round(bytes / UPLOAD_BYTES_PER_SECOND) * 1000,
    silence: SILENCE_LIMIT_MS,
  };
}

/// How long our web server waits for the API's whole answer to one request.
export function apiLimitMs(path: string, init?: RequestInit): number {
  const short = reads(init) || ASKS_ONLY.test(path.split('?')[0]) || hasKey(init);
  return short ? API_READ_LIMIT_MS : API_SAVE_LIMIT_MS;
}

/// `fetch`, given up at the [limits] with a [NoAnswerError], and its answer
/// handed on whole.
///
/// An answer that starts and then breaks or falls silent keeps its status,
/// without its body: a save that answered 2xx was done, and a read without its
/// body is already « no usable answer » everywhere (`readJson`).
export async function fetchWithin(
  url: string,
  init: RequestInit | undefined,
  limits: RequestLimits,
): Promise<Response> {
  const stop = new AbortController();
  let late = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const arm = (ms: number) => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      late = true;
      stop.abort();
    }, ms);
  };
  arm(limits.start);
  try {
    const res = await fetch(url, { ...init, signal: stop.signal });
    if (!res.body) return res;
    if (limits.silence !== null) arm(limits.silence);
    const body = await readWhole(res.body, () => {
      if (limits.silence !== null) arm(limits.silence);
    });
    return again(res, body);
  } catch (cause) {
    throw late ? new NoAnswerError() : cause;
  } finally {
    clearTimeout(timer);
  }
}

/// [work], given up after [ms] with a [NoAnswerError] — but not cancelled. For
/// the public pages' reads only: React merges the identical reads of one page,
/// and stops doing so as soon as a request carries a way to cancel it.
export async function withinOnly<T>(work: Promise<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new NoAnswerError()), ms);
  });
  try {
    return await Promise.race([work, late]);
  } finally {
    clearTimeout(timer);
  }
}

/// [res] with its body already here, for a caller that must not wait for it.
export async function whole(res: Response): Promise<Response> {
  return res.body ? again(res, await readWhole(res.body)) : res;
}

/// The whole body, or `null` when it broke on the way.
async function readWhole(
  body: ReadableStream<Uint8Array>,
  onPiece?: () => void,
): Promise<Uint8Array | null> {
  const reader = body.getReader();
  const pieces: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      pieces.push(value);
      size += value.length;
      onPiece?.();
    }
  } catch {
    return null;
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const piece of pieces) {
    all.set(piece, at);
    at += piece.length;
  }
  return all;
}

/// An empty body is `null`: Chrome gives a 204 an empty stream, and a `Response`
/// refuses to be built with a 204 and any body — a deletion that was done would
/// have read as no answer at all.
function again(res: Response, body: Uint8Array | null): Response {
  return new Response(body?.length ? (body as BodyInit) : null, {
    status: res.status,
    statusText: res.statusText,
    headers: res.headers,
  });
}
