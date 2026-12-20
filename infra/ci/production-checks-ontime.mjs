#!/usr/bin/env node
//
// Did the morning run of production-checks.yml start on time?
// docs/design/infra-production-checks-on-time.md §3.4, §4.1, §13.2, §13.3
// (decision 269).
//
// ## Why this exists
//
// The workflow promises 06:00 UTC, « before the Abidjan working day ». From
// 2026-08-27 GitHub created that run 3.7 to 11.9 hours late, every day, for
// three months, and nothing said so: the dead-man check counts runs, and a run
// eleven hours late is a run. A check that tells you at 17:00 that the site has
// been broken since 06:00 has failed at the one thing a morning check is for.
//
// ## What it does
//
// It reads this run's own `created_at` from the API (no `github` field holds
// it, and the clock would say when the job started, not when GitHub created
// the run), decides, and opens or closes ONE issue, « The morning check starts
// late ». Never the production alarm: a late start is not production being
// wrong, and sharing the alarm would hold it open all week (spec §12.2).
//
// It exits 0 whatever it decides. It exits 1 only when it could not read or
// write GitHub, because then nothing was learned.
//
// ## The rules
//
// The morning run is the one the 06:00 trigger starts: a dispatch by the
// GitHub App `TRIGGER_BOT` (B19.3). GitHub's own schedule is the backup.
//   - the App's run closes the issue when created between 06:00 and 06:30 UTC,
//     and opens it when later. Before 06:00 it is no morning run: touches nothing;
//   - the backup opens it when its morning has no run of the App on `main`
//     created between 06:00 and 06:30, and closes it when it has one.
// A manual run, or a run not on `main`, passes with a line and touches nothing:
// its start time says nothing about the morning.
//
// **The backup's morning is not always its own day.** GitHub created the
// backup of 2026-12-01 at 00:44 on the 2nd, and the one of 2026-12-02 at 05:55
// on the 3rd. The first version compared that clock time with 07:00, called
// 18 hours late « on time », and closed the issue, twice. So a backup created
// before 06:30 is judged on the day before: the last morning that is over.
//
// ## What it cannot see
//
// A day with no run at all — neither the App's nor the backup — leaves nothing
// to run this. Three days without a backup that checked fail every PR through
// infra/ci/99-verify-monitor-alive.mjs.

import { pathToFileURL } from 'node:url';

/// The GitHub App's bot login, read from GitHub on 2026-12-20 (`GET
/// /users/myweli-production-checks[bot]`, a Bot). Set together with the Worker's
/// client ID and installation ID and `clear`'s condition (B19.3d); one wiring
/// test holds them together.
export const TRIGGER_BOT = 'myweli-production-checks[bot]';

export const ISSUE_TITLE = 'The morning check starts late';
export const OWNER_MENTION = '@Zaslons';

/// Minutes after 00:00 UTC: the Worker starts the run at 06:00, and 06:30 is
/// late (§4.1).
export const TRIGGER_FROM = 6 * 60;
export const TRIGGER_DEADLINE = 6 * 60 + 30;

const minutes = (d) => d.getUTCHours() * 60 + d.getUTCMinutes() + d.getUTCSeconds() / 60;
const day = (d) => d.toISOString().slice(0, 10);
const hhmm = (d) => d.toISOString().slice(11, 16);
const inMorning = (d) => minutes(d) >= TRIGGER_FROM && minutes(d) <= TRIGGER_DEADLINE;

/// The UTC day whose morning a backup created at `at` answers for: its own day
/// once 06:30 has passed, the day before until then (see « The rules »).
export function morningOf(at) {
  return minutes(at) > TRIGGER_DEADLINE ? day(at) : day(new Date(at.getTime() - 86_400_000));
}

/// The whole decision, with no I/O. `dayRuns` are this workflow's dispatches
/// created on `morningOf(createdAt)`, as the runs API returns them; only read
/// for a scheduled run.
///
/// Returns `{ action: 'open' | 'close' | 'none', say }`: `say` is the line for
/// the log, and the reason in the issue when it opens.
export function decide({ event, ref, startedBy, createdAt, bot = TRIGGER_BOT, dayRuns = [] }) {
  const at = new Date(createdAt);
  if (Number.isNaN(at.getTime())) {
    throw new Error(`this run's created_at is unreadable: ${createdAt}`);
  }

  if (ref !== 'refs/heads/main') {
    return { action: 'none', say: `not on main (${ref}): only a run on main says when the morning starts` };
  }

  if (event === 'workflow_dispatch') {
    if (startedBy !== bot) {
      return {
        action: 'none',
        say: `a manual run, started by ${startedBy || 'someone unknown'}: its start says nothing about the morning`,
      };
    }
    if (minutes(at) < TRIGGER_FROM) {
      return { action: 'none', say: `${bot} started a run at ${hhmm(at)} UTC, before 06:00: not the morning run` };
    }
    return inMorning(at)
      ? { action: 'close', say: `the 06:00 trigger's run was created at ${hhmm(at)} UTC, on time` }
      : { action: 'open', say: `the 06:00 trigger's run on ${day(at)} was created at ${hhmm(at)} UTC, after 06:30` };
  }

  if (event !== 'schedule') {
    return { action: 'none', say: `a ${event} run: only the morning run is judged` };
  }

  const morning = morningOf(at);
  const created = `${day(at)} ${hhmm(at)} UTC`;
  const onTime = dayRuns.find((r) => {
    const started = new Date(r.created_at);
    return (
      r.event === 'workflow_dispatch' &&
      r.head_branch === 'main' &&
      r.actor?.login === bot &&
      day(started) === morning &&
      inMorning(started)
    );
  });
  return onTime
    ? {
        action: 'close',
        say: `the 06:00 trigger's run of ${morning} was created at ${hhmm(new Date(onTime.created_at))} UTC (this backup: ${created})`,
      }
    : {
        action: 'open',
        say:
          `the 06:00 trigger did not fire on ${morning}: no run of ${bot} on main was created ` +
          `between 06:00 and 06:30 UTC. This scheduled backup was created on ${created}`,
      };
}

/// One GitHub API call. A network error or a 5xx is retried twice; anything
/// else that is not 2xx throws. Never « I could not ask » read as an answer.
export async function api({ fetchImpl, token, sleep }, method, path, body) {
  let last;
  for (let attempt = 1; attempt <= 3; attempt += 1) {
    let res;
    try {
      res = await fetchImpl(`https://api.github.com${path}`, {
        method,
        headers: {
          authorization: `Bearer ${token}`,
          accept: 'application/vnd.github+json',
          'x-github-api-version': '2022-11-28',
          'user-agent': 'myweli-production-checks',
          ...(body ? { 'content-type': 'application/json' } : {}),
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
    } catch (e) {
      last = `cannot reach the GitHub API: ${e.message}`;
      if (attempt < 3) await sleep(attempt * 2000);
      continue;
    }
    if (res.ok) return res.status === 204 ? null : res.json();
    last = `GitHub answered ${res.status} to ${method} ${path}`;
    if (res.status < 500) break;
    if (attempt < 3) await sleep(attempt * 2000);
  }
  throw new Error(last);
}

/// Runs the check. Returns the exit code; never calls process.exit, so the
/// tests can run it with a stand-in `fetch`.
export async function main({
  env = process.env,
  fetchImpl = globalThis.fetch,
  log = console.log,
  sleep = (ms) => new Promise((r) => setTimeout(r, ms)),
  bot = TRIGGER_BOT,
} = {}) {
  const fail = (msg) => {
    log(`  ✗ ${msg}`);
    log(`::error::${msg}`);
    return 1;
  };
  for (const name of ['GH_REPO', 'GH_TOKEN', 'RUN_ID', 'EVENT', 'REF']) {
    if (!env[name]) return fail(`${name} is not set — the workflow step passes it`);
  }
  const repo = env.GH_REPO;
  const ctx = { fetchImpl, token: env.GH_TOKEN, sleep };

  try {
    const run = await api(ctx, 'GET', `/repos/${repo}/actions/runs/${env.RUN_ID}`);
    let dayRuns = [];
    if (env.EVENT === 'schedule') {
      const d = morningOf(new Date(run.created_at));
      const listed = await api(
        ctx,
        'GET',
        `/repos/${repo}/actions/workflows/${run.workflow_id}/runs?event=workflow_dispatch&branch=main&created=${d}&per_page=100`,
      );
      dayRuns = listed.workflow_runs ?? [];
    }

    const verdict = decide({
      event: env.EVENT,
      ref: env.REF,
      startedBy: env.STARTED_BY,
      createdAt: run.created_at,
      bot,
      dayRuns,
    });
    log(`  ${verdict.action === 'open' ? '!' : '✓'} ${verdict.say}`);
    if (verdict.action === 'none') return 0;

    // Exact title, like the alarm's lookup: a title that merely contains it
    // is someone else's issue.
    const q = encodeURIComponent(`repo:${repo} is:issue in:title "${ISSUE_TITLE}"`);
    const found = await api(ctx, 'GET', `/search/issues?q=${q}&per_page=20`);
    const issue = (found.items ?? [])
      .filter((i) => i.title === ISSUE_TITLE && !i.pull_request)
      .sort((a, b) => a.number - b.number)[0];

    const runUrl = env.RUN_URL ?? '';
    if (verdict.action === 'open') {
      const body = [
        `${OWNER_MENTION} ${verdict.say}.`,
        '',
        runUrl,
        '',
        'This issue is about **when** the morning check starts, not what it finds:',
        'production failures open « Production checks are failing ». It closes on the',
        'next morning run that starts on time.',
        '(docs/design/infra-production-checks-on-time.md §13.2)',
      ].join('\n');
      if (!issue) {
        const made = await api(ctx, 'POST', `/repos/${repo}/issues`, { title: ISSUE_TITLE, body });
        log(`    opened #${made.number}`);
      } else if (issue.state === 'closed') {
        await api(ctx, 'PATCH', `/repos/${repo}/issues/${issue.number}`, { state: 'open' });
        await api(ctx, 'POST', `/repos/${repo}/issues/${issue.number}/comments`, { body });
        log(`    reopened #${issue.number}`);
      } else {
        // No comment: a daily e-mail about a lateness already open is noise.
        log(`    #${issue.number} is already open, left as it is`);
      }
      return 0;
    }

    if (issue && issue.state === 'open') {
      await api(ctx, 'POST', `/repos/${repo}/issues/${issue.number}/comments`, {
        body: `${OWNER_MENTION} ${verdict.say}, so this is closed. The next late morning reopens it.\n\n${runUrl}`,
      });
      await api(ctx, 'PATCH', `/repos/${repo}/issues/${issue.number}`, {
        state: 'closed',
        state_reason: 'completed',
      });
      log(`    closed #${issue.number}`);
    } else {
      log(issue ? `    #${issue.number} is already closed` : '    no lateness issue, nothing to close');
    }
    return 0;
  } catch (e) {
    return fail(`${e.message} — nothing was learned about this run's start; re-run the job`);
  }
}

// `pathToFileURL`, not a hand-built `file://${argv[1]}`: the repository lives
// under a path with a space, and the hand-built URL never matched there.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exit(await main());
}
