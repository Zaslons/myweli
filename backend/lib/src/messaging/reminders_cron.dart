import 'reminder_scheduler.dart';

/// What `POST /internal/cron/reminders` does once `CronAuth` has let the
/// call in, and the body it answers: the 24h/2h reminders, then the
/// admin's place-change summaries that are due (B0.18, decision 133 —
/// docs/design/salon-go-live-approval.md §5.1). The summaries ride this
/// 15-minute tick rather than a Scheduler job of their own. So do, since
/// decision 324, the bookings the store-review account left at real salons
/// ([demoClientBookings], docs/design/client-review-account.md §5.6).
///
/// **The reminders come first and never depend on the two others.** Each of
/// those is best effort: if it throws, the tick still answers the reminders'
/// counts with a 0 in its place, and the failure is logged as its type only —
/// no salon, no address.
///
/// **Nor do they depend on the reminders.** A reminders failure still fails the
/// tick, exactly as before, but only once the two others have run: the cap holds a salon's changes until a summary sends them, so a
/// reminders step that keeps failing must not silence the admin.
Future<Map<String, int>> runRemindersCron({
  required Future<ReminderTickResult> Function(DateTime now) reminders,
  required Future<int> Function(DateTime now) placeChangeSummaries,
  required Future<int> Function(DateTime now) demoClientBookings,
  required DateTime now,
  void Function(String)? log,
}) async {
  ReminderTickResult? r;
  Object? failed;
  StackTrace? trace;
  try {
    r = await reminders(now);
  } catch (e, s) {
    failed = e;
    trace = s;
  }
  Future<int> bestEffort(
    String step,
    Future<int> Function(DateTime now) run,
  ) async {
    try {
      return await run(now);
    } catch (e) {
      (log ?? print)(
        'cron_reminders step=$step outcome=failed error=${e.runtimeType}',
      );
      return 0;
    }
  }

  final summaries = await bestEffort(
    'place_change_summaries',
    placeChangeSummaries,
  );
  final demo = await bestEffort('demo_client_bookings', demoClientBookings);
  if (failed != null) Error.throwWithStackTrace(failed, trace!);
  return {
    'reminder24h': r!.reminder24h,
    'reminder2h': r.reminder2h,
    'placeChangeSummaries': summaries,
    'demoClientBookingsCancelled': demo,
  };
}
