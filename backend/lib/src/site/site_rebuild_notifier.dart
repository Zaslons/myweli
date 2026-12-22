import 'dart:async';
import 'dart:io';

import '../net/outside_limits.dart';

/// One build per minute, per process.
///
/// **Denial of wallet is the risk this bounds** (BACKEND.md §7 T68): builds cost
/// money, and a suspend/restore loop would otherwise trigger one each time.
///
/// ~~A dropped event is safe — the next build reads the listable set fresh, so
/// it picks up everything that happened during the window.~~ **That sentence
/// was the root error (2026-08-25): there is no "next build".** Every trigger
/// is a set change; if the last one in a burst is dropped, nothing else ever
/// fires, and with publish as a trigger a second salon publishing inside the
/// window would 404 indefinitely. In-window requests are therefore COALESCED
/// into one trailing fire at window expiry, never dropped. The wallet bound is
/// unchanged: at most one build per cooldown per process.
const Duration kRebuildCooldown = Duration(seconds: 60);

/// Asks the web host to rebuild, because the set of publicly listable salons
/// changed.
///
/// The web's `/[slug]` route sets `dynamicParams = false` — the only thing that
/// makes Next serve a real 404 in the HTML rather than a 44-character shell —
/// so its slug set is fixed at BUILD time. Without this, a salon that becomes
/// listable after the last build 404s until the next one.
/// Design: docs/design/backend-web-rebuild-hook.md
abstract interface class SiteRebuildNotifier {
  /// Never throws and never blocks the caller's outcome. [reason] is for the
  /// log only.
  Future<void> requestRebuild(String reason);
}

/// The default. Wired whenever `WEB_DEPLOY_HOOK_URL` is unset — dev, CI, and
/// any self-hosted run — so absent configuration changes nothing.
class NoopSiteRebuildNotifier implements SiteRebuildNotifier {
  @override
  Future<void> requestRebuild(String reason) async {}
}

/// POSTs an empty body to a Vercel Deploy Hook.
class HttpSiteRebuildNotifier implements SiteRebuildNotifier {
  HttpSiteRebuildNotifier(
    this._hookUrl, {
    HttpClient? client,
    DateTime Function()? clock,
    Duration cooldown = kRebuildCooldown,
    Duration wait = kRebuildWait,
    void Function(String)? log,
  }) : _client = client ?? HttpClient(),
       _clock = clock ?? DateTime.now,
       _cooldown = cooldown,
       _wait = wait,
       _log = log ?? print;

  final Uri _hookUrl;
  final HttpClient _client;
  final DateTime Function() _clock;
  final Duration _cooldown;
  final Duration _wait;
  final void Function(String) _log;
  DateTime? _lastFired;

  /// The trailing fire (see [kRebuildCooldown]): in-window requests overwrite
  /// [_pendingReason]; the timer consumes it exactly once (nulling it before
  /// re-entering), which is what holds the one-build-per-window bound — proven
  /// by mutating `??=` to `=` below: the stacked timers all run, and every one
  /// after the first finds nothing pending. `??=` only keeps timers from
  /// stacking at all.
  Timer? _trailing;
  String? _pendingReason;

  @override
  Future<void> requestRebuild(String reason) async {
    final now = _clock().toUtc();
    final last = _lastFired;
    if (last != null && now.difference(last) < _cooldown) {
      // **`skipped` is kept as the log token** — the alert filter and both
      // runbooks grep `site_rebuild (sent|FAILED|skipped)`, and a new token
      // would put deferral outside every existing filter. What changed is
      // what the word means: the request is coalesced into the trailing fire
      // below, not dropped.
      _log('site_rebuild skipped reason=$reason cause=cooldown');
      _pendingReason = reason;
      // Real wall-clock, deliberately, where the window test above uses the
      // injected [_clock]: a Timer cannot be driven by a fake clock, so the
      // trailing path is tested with short REAL cooldowns instead. If the
      // instance dies before the timer lands, the fire is lost — the same
      // outcome the old drop guaranteed, so strictly no worse.
      _trailing ??= Timer(_cooldown - now.difference(last), () {
        _trailing = null;
        final pending = _pendingReason;
        _pendingReason = null;
        if (pending != null) requestRebuild(pending);
      });
      return;
    }
    _lastFired = now;
    final call = _Call();
    // [_wait] at most, and the call is NOT cancelled: Vercel takes about 8 s to
    // answer, and the person who suspended a salon has nothing to learn from
    // that answer (docs/design/network-time-limits.md §5.4).
    await _ask(reason, call).timeout(
      _wait,
      onTimeout: () {
        call.late = true;
        // Two different things, and the alert must hear the second one. The
        // whole request is out: Vercel has it, whatever happens to us. Or it
        // is not, and nothing says it will ever leave: between two requests
        // Cloud Run takes the processor away.
        _log(
          call.out
              ? 'site_rebuild sent reason=$reason status=unanswered'
              : 'site_rebuild FAILED reason=$reason error=not_sent_in_time',
        );
      },
    );
  }

  /// Never throws: the write that triggered it already succeeded.
  Future<void> _ask(String reason, _Call call) async {
    try {
      final req = await _client.postUrl(_hookUrl);
      req.headers.contentType = ContentType.json;
      req.write('{}');
      final wasLate = call.late;
      // Sends all of it at once; what it answers later is Vercel's answer.
      final answer = req.close();
      call.out = true;
      final res = await answer;
      await res.drain<void>();
      // **The URL is a secret** — anyone holding it can trigger unlimited
      // builds — so the reason and the status are logged and the URL never is.
      final status = res.statusCode;
      if (status < 200 || status >= 300) {
        // A revoked or wrong hook answers a 4xx: no build starts. It used to
        // read `sent`, which the alert does not hear.
        _log('site_rebuild FAILED reason=$reason status=$status');
      } else if (call.late && !wasLate) {
        // Already said `sent`: the answer, under a word no filter counts as a
        // second rebuild.
        _log('site_rebuild answered reason=$reason status=$status');
      } else {
        _log('site_rebuild sent reason=$reason status=$status');
      }
    } catch (e) {
      // **Fails open, loudly.** The write that triggered this already
      // succeeded; refusing a correct admin action because Vercel could not be
      // reached would be a self-inflicted outage. The residual is written down
      // in the design doc: the salon's page 404s until the next deploy.
      //
      // The TYPE only: `HttpException` prints `uri = …`, and the URL is the
      // secret above.
      _log(
        call.late && call.out
            // Vercel has the request, and `sent` is already said: a connection
            // that breaks while we are not looking is no failed rebuild.
            ? 'site_rebuild unanswered reason=$reason error=${e.runtimeType}'
            : 'site_rebuild FAILED reason=$reason error=${e.runtimeType}',
      );
    }
  }
}

/// Where one call to the hook is.
class _Call {
  /// The whole request has left: Vercel can start the build without us.
  bool out = false;

  /// [HttpSiteRebuildNotifier._wait] has passed: the caller is gone.
  bool late = false;
}
