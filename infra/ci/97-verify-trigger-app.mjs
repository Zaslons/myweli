#!/usr/bin/env node
//
// Has the 06:00 trigger's GitHub App done anything but its one job?
// docs/design/infra-production-checks-on-time.md §4.7, §13.3 (decision 268), B19.3d.
//
// ## Why this exists
//
// The Worker that starts production-checks.yml at 06:00 holds a key whose token
// can start, re-run or disable ANY workflow of this repository. GitHub's
// environment rules keep it out of the deploys (98-verify-deploy-fence.sh reads
// them back). This is the other half: if the key leaks and someone uses it, say
// so. Detection, best effort, not a control.
//
// ## What it checks
//
//   1. In the last WINDOW_DAYS, the App started or re-ran nothing but
//      production-checks.yml on `main`, first attempt.
//   2. Every workflow file in this checkout is listed by GitHub as `active`: a
//      token with Actions: write can switch one off.
//
// The window is the dead-man check's three days (99-verify-monitor-alive.mjs):
// if no run of this job looks for three days, that check fails every PR.
//
// **Runs are read by hand, page by page, back over LOOKBACK_DAYS.** GitHub's
// `actor` filter finds who created a run, not who re-ran it, and a run can be
// re-run for 30 days: a re-run keeps its old `created_at` and moves only
// `run_started_at` (read on three real re-runs, 2026-12-20). 917 runs in 31 days
// that day, so about ten pages.
//
// ## What it cannot see
//
//   - a run the App cancelled or deleted: the API names no canceller. The
//     dead-man check catches a backup cancelled three days running;
//   - a re-run by the App that someone else re-ran after it: only the latest
//     attempt is listed;
//   - an extra dispatch of production-checks.yml on `main`: that is its job, and
//     it can only run the checks again.
//
// Exit 0 = nothing but its job. Exit 1 = it names each thing found, or it could
// not read GitHub: « I could not ask » is never « it is fine ».

import { readdirSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { TRIGGER_BOT, api } from './production-checks-ontime.mjs';

export const WINDOW_DAYS = 3;
/// 30 days of possible re-runs, plus the window.
export const LOOKBACK_DAYS = 33;
/// Four times the pages 33 days took on 2026-12-20. Reached = red, not « fine ».
export const MAX_PAGES = 40;
const ITS_JOB = '.github/workflows/production-checks.yml';
const DAY = 86_400_000;

/// `path` may carry a ref (« …/ci.yml@main »): the file is what matters.
const file = (run) => String(run.path ?? '').split('@')[0];

/// Did the App do something other than its job in this run?
export function misused(run, bot = TRIGGER_BOT) {
  const itsJob = file(run) === ITS_JOB && run.event === 'workflow_dispatch' && run.head_branch === 'main';
  const created = run.actor?.login === bot;
  // After a re-run, `triggering_actor` is who re-ran it and `actor` stays.
  const reran = run.run_attempt > 1 && run.triggering_actor?.login === bot;
  return reran || (created && !itsJob);
}

const WORKFLOWS_DIR = fileURLToPath(new URL('../../.github/workflows/', import.meta.url));

/// Runs the check. Returns the exit code; never calls process.exit, so the
/// tests can run it with a stand-in `fetch`.
export async function main({
  env = process.env,
  fetchImpl = globalThis.fetch,
  log = console.log,
  sleep = (ms) => new Promise((r) => setTimeout(r, ms)),
  now = Date.now(),
  files = readdirSync(WORKFLOWS_DIR).filter((f) => /\.ya?ml$/.test(f)),
  bot = TRIGGER_BOT,
} = {}) {
  let failed = 0;
  const bad = (msg) => {
    failed = 1;
    log(`  ✗ ${msg}`);
    log(`::error::${msg}`);
  };
  for (const name of ['GH_REPO', 'GH_TOKEN']) {
    if (!env[name]) {
      bad(`${name} is not set — the workflow step passes it`);
      return 1;
    }
  }
  const ctx = { fetchImpl, token: env.GH_TOKEN, sleep };
  const repo = env.GH_REPO;

  try {
    // 1. What the App started.
    const since = now - WINDOW_DAYS * DAY;
    const oldest = now - LOOKBACK_DAYS * DAY;
    let read = 0;
    let reached = false;
    let found = 0;
    for (let page = 1; page <= MAX_PAGES && !reached; page += 1) {
      const body = await api(ctx, 'GET', `/repos/${repo}/actions/runs?per_page=100&page=${page}`);
      if (!Array.isArray(body?.workflow_runs)) throw new Error('GitHub answered without a list of runs');
      const runs = body.workflow_runs;
      read += runs.length;
      for (const run of runs) {
        if (new Date(run.run_started_at ?? run.created_at).getTime() < since) continue;
        if (!misused(run, bot)) continue;
        found += 1;
        bad(
          `${bot} ${run.run_attempt > 1 ? 're-ran' : 'started'} ${file(run)} on ${run.head_branch} ` +
            `(${run.run_started_at ?? run.created_at}): ${run.html_url}`,
        );
      }
      reached = runs.length < 100 || new Date(runs.at(-1).created_at).getTime() < oldest;
    }
    if (read === 0) throw new Error('GitHub listed no run at all, and this is one');
    if (!reached) throw new Error(`${read} runs read in ${MAX_PAGES} pages without reaching ${LOOKBACK_DAYS} days back`);
    if (!found) log(`  ✓ ${read} runs read: in ${WINDOW_DAYS} days ${bot} did nothing but start production-checks.yml on main`);

    // 2. Every workflow still on.
    const listed = await api(ctx, 'GET', `/repos/${repo}/actions/workflows?per_page=100`);
    const state = new Map((listed?.workflows ?? []).map((w) => [w.path, w.state]));
    const off = files.filter((f) => state.get(`.github/workflows/${f}`) !== 'active');
    for (const f of off) bad(`${f} is ${state.get(`.github/workflows/${f}`) ?? 'not listed by GitHub'}, not active`);
    if (files.length === 0) bad('no workflow file in this checkout: nothing was compared');
    else if (!off.length) log(`  ✓ the ${files.length} workflows of this checkout are active`);
  } catch (e) {
    bad(`${e.message} — nothing was learned; re-run the job`);
  }

  if (failed) {
    log('  If you did not do this yourself, treat the App’s key as leaked: GitHub → Settings →');
    log('  Developer settings → GitHub Apps → « MyWeli production checks » → delete the key.');
  }
  return failed;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exit(await main());
}
