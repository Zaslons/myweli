import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/constants/app_constants.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/revenue_analytics.dart';
import 'package:myweli/models/salon_client.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_clients_provider.dart';
import 'package:myweli/providers/pro_revenue_provider.dart';
import 'package:myweli/screens/provider/clients/client_list_screen.dart';
import 'package:myweli/screens/provider/earnings/revenue_detail_screen.dart';
import 'package:myweli/screens/provider/earnings/revenue_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_pro_clients_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/revenue_fixtures.dart';
import '../support/revenue_service.dart';
import '../support/secure_storage.dart';
import '../support/sign_in.dart';
import '_a11y.dart';

/// A count stays with its noun, and a relative time stays whole
/// (docs/design/app-count-noun-glue.md, SYSTEM.md §13.3, §21 row 101).
///
/// **What was broken, measured on `main` (8c292a01)**, real font:
/// - the client list's grey line split the count from « visites » at 2× on
///   every width: 9 rows of 9 at 360, 7 at 375, 3 at 390;
/// - the same line split « il y a 25 » / « min » at the DEFAULT size on 360;
/// - « Revenus »' chart summary split « … FCFA · 1234 » / « rendez-vous » at
///   375 and 390 × 1×, and at every width at 2×.
///
/// **Neither gate could see it.** A split at a plain space is a legal break:
/// both halves fit their box, so [expectNoMidWordBreak] and
/// [expectNoGluedTokenBreaks] passed. [expectKeptTogether] asks by name.
///
/// **The data is §2's**: counts from 1 to 112 and every relative
/// form the list can draw, because the defect depends on how long the line is.
///
/// **One `testWidgets` per screen, width and size**: `layout_test.dart`'s
/// header says why a loop inside one test is green about a screen that is
/// broken.
///
/// DI: assigned by hand, never through `setupDependencyInjection()`. The
/// locator's fields are `late final`, and the clients have to be §2's.
void main() {
  /// §10's compact range.
  const widths = <double>[360, 375, 390];

  /// The default size, and §13.3's floor.
  const scales = <double>[1, 2];

  setUpAll(() async {
    AppClock.freeze(kFixedNow);
    await initializeDateFormatting('fr_FR', null);
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({'myweli_push_asked': true});
    stubSecureStorage();
    serviceLocator
      ..authService = MockAuthService()
      ..proService = MockProService()
      ..proTeamService = MockProTeamService()
      ..proClientsService = _Clients()
      ..proPushRegistration = PushRegistration(
        push: MockPushNotificationService(),
        devices: MockDeviceRegistrationService(),
      );
  });
  tearDownAll(AppClock.restore);
  setUp(() => freezeClock(kFixedNow));

  for (final width in widths) {
    for (final scale in scales) {
      final at = '${width.toInt()}dp × ${scale.toInt()}×';

      testWidgets('the client list at $at: each count with its noun, each '
          'relative time whole', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          height: 4000,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider<ProClientsProvider>(
              create: (_) => ProClientsProvider(),
            ),
          ],
          subject: const ClientListScreen(),
          rounds: 8,
        );
        final where = 'the client list at $at';
        expect(tester.takeException(), isNull, reason: 'A: $where');
        for (final c in _rows) {
          if (c.visits > 0) {
            final noun = c.visits > 1 ? 'visites' : 'visite';
            expectKeptTogether(tester, '${c.visits} $noun', where);
          }
          if (c.relative case final relative?) {
            expectKeptTogether(tester, relative, where);
          }
        }
        expectNoGluedTokenBreaks(tester, context: where);
      });

      for (final (name, subject) in <(String, Widget)>[
        ('« Revenus »', const RevenueScreen()),
        (
          'a detail of « Revenus »',
          const RevenueDetailScreen(
            axis: RevenueAxis.service,
            rowKey: 'svc_tresses',
          ),
        ),
      ]) {
        testWidgets('$name at $at: « 1234 rendez-vous » on one line', (
          tester,
        ) async {
          final auth = await signInPro(tester);
          await pumpPushedAtWidth(
            tester,
            width: width,
            scale: scale,
            height: 2400,
            providers: [
              ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
              ChangeNotifierProvider(
                create: (_) => ProRevenueProvider(
                  service: FakeRevenueService()
                    ..analytics = (_) => revenueLargeJson(),
                ),
              ),
            ],
            subject: subject,
          );
          final summary = find.textContaining('Réalisé sur la période');
          await tester.scrollUntilVisible(
            summary,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final where = '$name at $at';
          expect(tester.takeException(), isNull, reason: 'A: $where');
          expectKeptTogether(tester, '1234 rendez-vous', where);
          expectNoGluedTokenBreaks(tester, context: where);
        });
      }
    }
  }
}

/// A row of §2's base: its visits and the relative time its line draws, as a
/// reader reads it (`null`: a date or « hier », one word, or no visit yet).
typedef _Row = ({int visits, Duration? ago, String? relative});

/// §2's ten clients: 1 to 112 visits and none; every relative form the list
/// draws, a date, « hier », and no visit at all.
const List<_Row> _rows = [
  (visits: 12, ago: Duration(days: 3), relative: 'il y a 3 j'),
  (visits: 3, ago: Duration(days: 12), relative: null),
  (visits: 1, ago: null, relative: null),
  (visits: 8, ago: Duration(days: 1), relative: null),
  (visits: 2, ago: Duration(days: 40), relative: null),
  (visits: 0, ago: null, relative: null),
  (visits: 4, ago: Duration(days: 20), relative: null),
  (visits: 1, ago: Duration(minutes: 25), relative: 'il y a 25 min'),
  (visits: 112, ago: Duration(days: 5), relative: 'il y a 5 j'),
  (visits: 23, ago: Duration(hours: 23), relative: 'il y a 23 h'),
];

List<SalonClient> _base() => [
  for (final (i, row) in _rows.indexed)
    SalonClient(
      id: 'sc$i',
      displayName: 'Client ${i + 1}',
      phone: '+22507000000${(i + 1).toString().padLeft(2, '0')}',
      tags: const [],
      lastVisitAt: row.ago == null ? null : AppClock.now().subtract(row.ago!),
      linked: false,
      visits: row.visits,
      noShows: 0,
    ),
];

class _Clients extends MockProClientsService {
  @override
  Future<ApiResponse<SalonClientsPage>> listClients(
    SalonId providerId, {
    String? query,
    String? tag,
    int page = 1,
    int? pageSize,
  }) async {
    await Future<void>.delayed(AppConstants.mockDelay);
    final items = page == 1 ? _base() : <SalonClient>[];
    return ApiResponse.success(
      SalonClientsPage(
        items: items,
        page: page,
        total: _rows.length,
        pageSize: MockProClientsService.pageSize,
      ),
    );
  }
}
