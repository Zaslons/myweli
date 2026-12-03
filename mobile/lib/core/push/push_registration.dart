import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/interfaces/device_registration_service_interface.dart';
import '../../services/interfaces/push_notification_service_interface.dart';
import '../utils/app_clock.dart';
import 'push_offer.dart';

/// How long a sign-out waits for this phone's unregistration, before the
/// session itself is ended (`kLogoutTimeout`).
const kUnregisterTimeout = Duration(seconds: 5);

/// Orchestrates the app push lifecycle on top of the two seam services:
/// register-on-login-if-granted, ask-after-first-booking, re-register on token
/// refresh, and unregister-on-logout. All work is **best-effort** — it never
/// throws into the booking/auth flows. Design: docs/design/push-notifications-app.md.
///
/// **The client app no longer asks once** (consumer-signin-push.md §2.10,
/// decision 210): [maybeOfferAfterBooking] offers the sheet up to
/// [kPushOfferMax] times, at least [kPushOfferGap] apart, and Préférences can
/// ask at any time ([enableFromSettings]). [maybePromptOnce] is MyWeli Pro's
/// dashboard ask, unchanged.
class PushRegistration {
  PushRegistration({required this._push, required this._devices}) {
    _listenForRefresh();
  }

  final PushNotificationServiceInterface _push;
  final DeviceRegistrationServiceInterface _devices;
  StreamSubscription<String>? _sub;

  static const String _askedKey = 'myweli_push_asked';

  /// The client app's offers of the sheet, and when the last was made
  /// (§2.10). On the phone only.
  static const String _offerCountKey = 'myweli_push_offer_count';
  static const String _offerAtKey = 'myweli_push_offer_at';

  /// Moves at every [unregister]. Signing in starts a registration nobody
  /// awaits (`AuthProvider._syncPush`); a sign-out right after (the phone
  /// step's « Fermer », consumer-signin-push.md §2.2) could see its
  /// unregistration land FIRST, and the signed-out phone would keep receiving
  /// the account's pushes. So a registration that has not been SENT when an
  /// unregistration is asked is dropped.
  ///
  /// **A sign-out never waits for a registration.** The first version ran
  /// them in order; the suites showed a sign-out then waits for whatever is
  /// in flight — a stalled best-effort request would have left
  /// « Déconnexion » spinning.
  int _unregisterSerial = 0;

  /// On login / app-start (when authed): if permission is already granted, push
  /// the current token to the backend. Never prompts.
  Future<void> registerIfGranted() async {
    try {
      final since = _unregisterSerial;
      final granted =
          await _push.permissionStatus() == PushPermissionStatus.granted;
      if (!granted) return;
      await _registerCurrentToken(since: since);
    } catch (_) {
      /* best-effort */
    }
  }

  /// The client app, after a booking (§2.10, decision 210): register when
  /// granted; offer the sheet while [pushOfferDecision] says so; otherwise
  /// nothing — Préférences keeps the way ([enableFromSettings]).
  ///
  /// The offer is counted BEFORE its answer: every offer counts.
  Future<void> maybeOfferAfterBooking(
    Future<bool> Function() showRationale,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final status = await _push.permissionStatus();
      await _migrateAskedFlag(prefs, status);
      final count = prefs.getInt(_offerCountKey) ?? 0;
      final at = DateTime.tryParse(prefs.getString(_offerAtKey) ?? '');
      final now = AppClock.now();
      switch (pushOfferDecision(
        status: status,
        offerCount: count,
        lastOfferAt: at,
        now: now,
      )) {
        case PushOfferAction.register:
          _registerMeanwhile();
        case PushOfferAction.none:
          return;
        case PushOfferAction.offer:
          await prefs.setInt(_offerCountKey, count + 1);
          await prefs.setString(_offerAtKey, now.toUtc().toIso8601String());
          if (!await showRationale()) return;
          if (await _push.requestPermission() == PushPermissionStatus.granted) {
            _registerMeanwhile();
          }
      }
    } catch (_) {
      /* best-effort */
    }
  }

  /// Registers this phone without being waited for: it is a round trip with
  /// the server, without a time limit, and the person has just booked. The
  /// confirmation stood still for as long as it took, its button free for a
  /// second booking (docs/design/consumer-account-scope.md §12.4).
  void _registerMeanwhile() =>
      unawaited(_registerCurrentToken().catchError((_) {}));

  /// Préférences' « Activer les notifications » (§2.9): the system prompt
  /// directly — the card is the explanation — and the token on « granted ».
  /// Answers what the system said; « not determined » after asking means it
  /// failed (the adapter's answer on error).
  Future<PushPermissionStatus> enableFromSettings() async {
    final status = await _push.requestPermission();
    if (status == PushPermissionStatus.granted) {
      try {
        await _registerCurrentToken();
      } catch (_) {
        /* best-effort */
      }
    }
    return status;
  }

  /// The ask-once flag of the old rule: a phone that set it while the
  /// system still says « not determined » chose « Plus tard » then — one
  /// offer, with no date, so it is offered again after its next booking.
  /// Every other case is decided by the system's answer. The key goes.
  Future<void> _migrateAskedFlag(
    SharedPreferences prefs,
    PushPermissionStatus status,
  ) async {
    if (!prefs.containsKey(_askedKey)) return;
    if ((prefs.getBool(_askedKey) ?? false) &&
        status == PushPermissionStatus.notDetermined &&
        !prefs.containsKey(_offerCountKey)) {
      await prefs.setInt(_offerCountKey, 1);
    }
    await prefs.remove(_askedKey);
  }

  /// Asks for push permission **once** at the first appropriate moment (consumer:
  /// after the first booking; pro: on the first dashboard visit). Shows
  /// [showRationale] if permission is undetermined; on accept, triggers the OS
  /// prompt and registers. Guarded by a persisted flag so we never nag.
  Future<void> maybePromptOnce(Future<bool> Function() showRationale) async {
    try {
      if (await _hasAsked()) return;
      final status = await _push.permissionStatus();
      if (status == PushPermissionStatus.granted) {
        await _registerCurrentToken();
        await _setAsked();
        return;
      }
      if (status == PushPermissionStatus.denied) {
        await _setAsked(); // already decided — don't nag
        return;
      }
      // notDetermined → explain first, then the OS prompt.
      final wantsToEnable = await showRationale();
      await _setAsked();
      if (!wantsToEnable) return;
      if (await _push.requestPermission() == PushPermissionStatus.granted) {
        await _registerCurrentToken();
      }
    } catch (_) {
      /* best-effort */
    }
  }

  /// On logout — remove this device's token before the session is cleared.
  /// [kUnregisterTimeout] at most: a sign-out never waits on a network that
  /// answers nothing (docs/design/backend-session-end.md §3.7). Given up, it
  /// sends nothing any more: `unregister` reads whoever is signed in THEN, and
  /// the next person's phone would lose its own notifications.
  Future<void> unregister() async {
    _unregisterSerial++;
    var givenUp = false;
    try {
      await () async {
        final token = await _push.getToken();
        if (token == null || givenUp) return;
        await _devices.unregister(token);
      }().timeout(kUnregisterTimeout);
    } catch (_) {
      givenUp = true; // best-effort
    }
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }

  void _listenForRefresh() {
    _sub ??= _push.onTokenRefresh.listen((token) async {
      try {
        if (await _push.permissionStatus() == PushPermissionStatus.granted) {
          await _devices.register(token, _platform());
        }
      } catch (_) {
        /* best-effort */
      }
    });
  }

  /// [since]: the [_unregisterSerial] when the work that leads here began —
  /// a sign-out asked since then drops this registration (see the field).
  Future<void> _registerCurrentToken({int? since}) async {
    final asked = since ?? _unregisterSerial;
    final token = await _push.getToken();
    if (token == null || asked != _unregisterSerial) return;
    await _devices.register(token, _platform());
  }

  Future<bool> _hasAsked() async =>
      (await SharedPreferences.getInstance()).getBool(_askedKey) ?? false;

  Future<void> _setAsked() async =>
      (await SharedPreferences.getInstance()).setBool(_askedKey, true);

  static String _platform() {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }
}
