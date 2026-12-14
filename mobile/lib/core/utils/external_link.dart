import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../widgets/common/app_snack_bar.dart';

/// Opening something outside the app (L1 — docs/design/legal-l1.md §5).
///
/// **A few named functions, and deliberately not one.** The `launchUrl` call
/// sites this file started from were eleven, and five different behaviours:
///
///   * `helpers.dart:37-124` is a *navigation-app chooser* — it probes five map
///     apps with `canLaunchUrl`, adds an Android `geo:` fallback, and shows a
///     picker sheet when several are present;
///   * `appointment_detail_screen` and `provider_detail_screen` are **contact**
///     actions with `tel:` ↔ `wa.me` fallback semantics;
///   * `deposit_payment_sheet` + `mobile_money.dart` are **operator deep links**.
///
/// A single `openUrl()` swallowing all five would be a lowest-common-denominator
/// wrapper that erases exactly the differences that matter, and rewriting them
/// inside a store-submission PR is unrelated risk. This file collapses the two
/// that genuinely *were* duplicates — the byte-identical `wa.me` blocks in
/// `profile_screen` and `pro_subscription_screen`, down to their duplicated
/// failure copy — and serves the new legal links. The remaining eight were
/// recorded as a follow-up rather than swept; the four `tel:` ones have since
/// moved to [callPhone] (B7.11), because two of them asked `canLaunchUrl`
/// first and so did nothing on most phones, and the client card's `wa.me` to
/// [chatOnWhatsApp], which a booking shares.
///
/// Each captures the `ScaffoldMessenger` **before** the await: the widget may be
/// gone by the time the platform answers, and reading `context` afterwards is
/// the classic use-after-dispose in this codebase.

/// Open [url] in the system browser (or the handling app).
///
/// `LaunchMode.externalApplication` matches the deliberate call sites; three
/// existing ones omit the mode and get the platform default, which on Android is
/// a Custom Tab — inconsistent, recorded, not changed here.
Future<void> openExternalUrl(
  BuildContext context,
  String url, {
  String failureMessage = 'Impossible d’ouvrir le lien.',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.tryParse(url);
  if (uri == null) {
    AppSnackBar.showOn(messenger, failureMessage, kind: SnackKind.error);
    return;
  }
  bool ok;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // A device with no browser at all, or a platform channel failure. Silence
    // here would look exactly like success.
    ok = false;
  }
  if (!ok) {
    AppSnackBar.showOn(messenger, failureMessage, kind: SnackKind.error);
  }
}

/// Open one of OUR site's pages (`AppConfig.siteBaseUrl`: the privacy policy,
/// the CGU, the mentions légales, account deletion, support) in a browser tab
/// over the app — a Chrome Custom Tab on Android, Safari's view on iPhone
/// (tester-findings-fixes.md §2.3, decision 332). Its ✕ or « OK » brings the
/// user back to the screen they left, as they left it; a half-filled sign-up
/// keeps its fields. The closed test's testers found the privacy policy
/// throwing them out to the browser.
///
/// On Android `url_launcher` itself falls back from the tab to its own web
/// view; if the in-app open still fails, the system browser is tried, then
/// the sentence. Links to other APPS (WhatsApp, `tel:`, maps, the stores,
/// Mobile Money) stay on [openExternalUrl] and its siblings.
Future<void> openSitePage(BuildContext context, String url) async {
  const failureMessage = 'Impossible d’ouvrir le lien.';
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.tryParse(url);
  if (uri == null) {
    AppSnackBar.showOn(messenger, failureMessage, kind: SnackKind.error);
    return;
  }
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
  } catch (_) {
    ok = false;
  }
  if (!ok) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
  }
  if (!ok) {
    AppSnackBar.showOn(messenger, failureMessage, kind: SnackKind.error);
  }
}

/// Call [number] — every « Appeler » in both apps (B7.11,
/// docs/design/pro-app-batch7.md §2.11).
///
/// Opens `tel:` straight away and NEVER asks `canLaunchUrl` first: on Android
/// 11+ that question answers « no » for a scheme the app has not declared, and
/// on iOS for one missing from `LSApplicationQueriesSchemes` — two buttons that
/// asked it did nothing on most phones, without a word. A device with no
/// dialer (a tablet, an emulator) gets the sentence, never silence. Spaces in
/// the stored number are dropped, as the call sites always did.
Future<void> callPhone(BuildContext context, String number) => openExternalUrl(
  context,
  'tel:${number.replaceAll(RegExp(r'\s'), '')}',
  failureMessage: 'Impossible d’ouvrir l’application.',
);

/// Write to the person at [number] on WhatsApp, with nothing prefilled — the
/// twin of [callPhone] for a salon reaching its client: the client card and a
/// booking (docs/design/client-phone-for-salon.md §3.5). The card's button
/// opened it without looking at the answer, so a phone without WhatsApp or a
/// browser did nothing, without a word. `wa.me` takes digits only.
Future<void> chatOnWhatsApp(BuildContext context, String number) =>
    openExternalUrl(
      context,
      'https://wa.me/${number.replaceAll(RegExp(r'[^0-9]'), '')}',
      failureMessage: 'Impossible d’ouvrir l’application.',
    );

/// Open a WhatsApp conversation with [number] (E.164 without `+`), prefilled
/// with [message].
///
/// An empty [number] is the un-configured build (`AppConfig.supportWhatsApp`
/// defaults to empty), and it degrades to a message rather than a dead link —
/// the behaviour both original call sites already had, written twice.
Future<void> openWhatsApp(
  BuildContext context, {
  required String number,
  required String message,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (number.isEmpty) {
    AppSnackBar.showOn(messenger, 'Contact bientôt disponible.');
    return;
  }
  final uri = Uri.parse(
    'https://wa.me/$number?text=${Uri.encodeComponent(message)}',
  );
  bool ok;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok) {
    AppSnackBar.showOn(
      messenger,
      'Impossible d’ouvrir WhatsApp.',
      kind: SnackKind.error,
    );
  }
}
