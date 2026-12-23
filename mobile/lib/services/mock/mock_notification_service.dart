import '../../core/constants/app_constants.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/message_templates.dart';
import '../../models/api_response.dart';
import '../../models/app_notification.dart';
import '../../models/messaging.dart';
import '../../models/notification_preferences.dart';
import '../interfaces/notification_service_interface.dart';

class MockNotificationService implements NotificationServiceInterface {
  /// A client's feed.
  MockNotificationService() : _items = _seed();

  /// A salon's, for MyWeli Pro: what `SalonNotifier` writes, and where. Pro was
  /// handed the client's, whose rows open `/bookings` — not a page of Pro's, so
  /// « Page Not Found » (docs/design/salon-state-and-refusals.md §10.4).
  MockNotificationService.salon() : _items = _salonSeed();

  final List<AppNotification> _items;
  NotificationPreferences _prefs = const NotificationPreferences();

  static List<AppNotification> _seed() {
    final now = AppClock.now();
    return [
      AppNotification(
        id: 'notif1',
        type: AppNotificationType.bookingConfirmed,
        title: 'Rendez-vous confirmé',
        body: 'Salon Excellence · ${_dayLabel(now)} à 10:00',
        createdAt: now.subtract(const Duration(hours: 2)),
        route: '/bookings',
      ),
      AppNotification(
        id: 'notif2',
        type: AppNotificationType.depositReceived,
        // The server's words (decision 421): a proof attached is a proof
        // sent, not a deposit received. The text is built the way the
        // server builds it, so the sample cannot say something else.
        title: 'Justificatif envoyé',
        body: renderTemplate(MessageTemplate.depositReceived, {
          'provider': 'Salon Excellence',
          'deposit': Formatters.formatCurrency(6000),
        }),
        createdAt: now.subtract(const Duration(hours: 2, minutes: 1)),
        route: '/bookings',
      ),
      AppNotification(
        id: 'notif3',
        type: AppNotificationType.reminder,
        title: 'Rappel de rendez-vous',
        body: 'Demain à 10:00 chez Salon Excellence',
        createdAt: now.subtract(const Duration(days: 1)),
        read: true,
        route: '/bookings',
      ),
      AppNotification(
        id: 'notif4',
        type: AppNotificationType.reviewRequest,
        title: 'Donnez votre avis',
        body: 'Comment s’est passé votre rendez-vous ?',
        createdAt: now.subtract(const Duration(days: 3)),
        read: true,
        route: '/bookings',
      ),
    ];
  }

  static List<AppNotification> _salonSeed() {
    final now = AppClock.now();
    final day = '${_dayLabel(now)}/${now.add(const Duration(days: 2)).year}';
    return [
      AppNotification(
        id: 'salon-notif1',
        type: AppNotificationType.general,
        title: 'Nouvelle réservation',
        body: 'Nouvelle demande de réservation le $day à 10:00.',
        createdAt: now.subtract(const Duration(hours: 2)),
        route: '/pro/appointments',
      ),
      AppNotification(
        id: 'salon-notif2',
        type: AppNotificationType.depositReceived,
        title: 'Justificatif d’acompte reçu',
        body:
            'Un justificatif d’acompte a été envoyé pour le rendez-vous du '
            '$day à 10:00.',
        createdAt: now.subtract(const Duration(hours: 2, minutes: 1)),
        route: '/pro/appointments',
      ),
      AppNotification(
        id: 'salon-notif3',
        type: AppNotificationType.cancellation,
        title: 'Réservation annulée',
        body: 'Le client a annulé le rendez-vous du $day à 14:30.',
        createdAt: now.subtract(const Duration(days: 1)),
        read: true,
        route: '/pro/appointments',
      ),
    ];
  }

  static String _dayLabel(DateTime now) {
    final d = now.add(const Duration(days: 2));
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Future<ApiResponse<List<AppNotification>>> getNotifications() async {
    await Future.delayed(AppConstants.mockDelay);
    final sorted = List<AppNotification>.from(_items)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return ApiResponse.success(sorted);
  }

  @override
  Future<ApiResponse<bool>> markRead(String id) async {
    await Future.delayed(AppConstants.mockDelay);
    final index = _items.indexWhere((n) => n.id == id);
    if (index != -1) {
      _items[index] = _items[index].copyWith(read: true);
    }
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<bool>> markAllRead() async {
    await Future.delayed(AppConstants.mockDelay);
    for (var i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(read: true);
    }
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<NotificationPreferences>> getPreferences() async {
    await Future.delayed(AppConstants.mockDelay);
    return ApiResponse.success(_prefs);
  }

  @override
  Future<ApiResponse<NotificationPreferences>> updatePreferences({
    bool? reminders,
    bool? marketing,
    bool? push,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    _prefs = _prefs.copyWith(
      reminders: reminders,
      marketing: marketing,
      push: push,
    );
    return ApiResponse.success(_prefs);
  }
}
