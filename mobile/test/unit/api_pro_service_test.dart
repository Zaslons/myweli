import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/availability.dart';
import 'package:myweli/models/revenue_analytics.dart';
import 'package:myweli/models/salon_membership_info.dart';
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/services/api/api_pro_service.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/services/mock/mock_data.dart';

import '../support/revenue_fixtures.dart';

Map<String, dynamic> _svcJson({bool active = false}) => {
  'id': 'svc1',
  'name': 'Coupe',
  'description': '',
  'price': 5000,
  'priceMax': null,
  'durationMinutes': 30,
  'durationVariants': <String, dynamic>{},
  'providerId': 'provider1',
  'artistIds': <String>[],
  'active': active,
};

Map<String, dynamic> _availJson() => {
  'providerId': 'provider1',
  'weeklySchedule': <String, dynamic>{},
  'breaks': <String, dynamic>{},
  'blockedDates': <String>[],
  'bufferMinutes': 10,
};

/// An ApiProService whose persisted provider session is linked to [providerId]
/// (so the serviceId-only methods can resolve the salon path). A null
/// [providerId] is a bare member account; [selected] is the R6 selection and
/// [membershipSalon] the cached membership's salon.
ApiProService _linked(
  MockClient client, {
  String? providerId = 'provider1',
  String? selected,
  String? membershipSalon,
}) {
  final store = InMemorySessionStore();
  store.save(
    jsonEncode({
      'token': 'tok',
      'refreshToken': 'r1',
      'provider': {
        'id': 'acc1',
        'phoneNumber': '+2250500000000',
        'businessName': 'Salon',
        'businessType': 'salon',
        'verificationStatus': 'pending',
        'kycDocs': <Map<String, dynamic>>[],
        'createdAt': '2026-01-01T00:00:00.000Z',
        'providerId': ?providerId,
      },
      if (membershipSalon != null)
        'membership': {
          'role': 'manager',
          'capabilities': ['catalogue.manage'],
          'salonId': membershipSalon,
          'salonName': 'Beauté Divine',
        },
      'selectedSalonId': ?selected,
    }),
  );
  return ApiProService(
    client: client,
    baseUrl: 'http://x',
    providerSessionStore: store,
  );
}

Map<String, dynamic> _apptJson({String status = 'pending'}) => {
  'id': 'a1',
  'userId': 'u1',
  'providerId': 'provider1',
  'serviceIds': ['service1'],
  'appointmentDate': DateTime.utc(2026, 6, 25, 9).toIso8601String(),
  'status': status,
  'totalPrice': 15000,
  'depositAmount': 0,
  'balanceDue': 15000,
  'createdAt': DateTime.utc(2026).toIso8601String(),
};

/// A response whose body may hold any character (« ’ », « 🎉 »): `http`
/// encodes a String body in Latin-1 unless told otherwise, and throws on the
/// rest — which the service reads as no answer at all.
http.Response _utf8(String body, int status) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// An ApiProService backed by a provider session (token + refresh token).
ApiProService _service(MockClient client, {String? refresh = 'r1'}) {
  final store = InMemorySessionStore();
  store.save(
    jsonEncode({
      'token': 'tok',
      'refreshToken': refresh,
      'provider': {'id': 'p1'},
    }),
  );
  return ApiProService(
    client: client,
    baseUrl: 'http://x',
    providerSessionStore: store,
  );
}

void main() {
  // The one read that carries a client's own number
  // (docs/design/client-phone-for-salon.md §3.1).
  group('getAppointment', () {
    test(
      'GETs that booking for the open salon, and reads its contact',
      () async {
        final store = InMemorySessionStore();
        await store.save(
          jsonEncode({
            'token': 'tok',
            'refreshToken': 'r1',
            'provider': {
              'id': 'acc1',
              'phoneNumber': '',
              'businessName': 'Salon',
              'businessType': 'salon',
              'createdAt': '2026-01-01T00:00:00.000Z',
            },
            'selectedSalonId': 'provider2',
          }),
        );
        final service = ApiProService(
          baseUrl: 'http://x',
          providerSessionStore: store,
          client: MockClient((req) async {
            expect(req.method, 'GET');
            expect(req.url.path, '/appointments/a1');
            expect(req.url.queryParameters, {'salonId': 'provider2'});
            expect(
              req.headers['Authorization'] ?? req.headers['authorization'],
              'Bearer tok',
            );
            return http.Response(
              jsonEncode({
                ..._apptJson(),
                'clientContact': {'phone': '+2250700000101', 'verified': false},
              }),
              200,
            );
          }),
        );
        final r = await service.getAppointment('a1');
        expect(r.success, isTrue, reason: r.error);
        expect(
          r.data!.clientContact,
          const ClientContact(phone: '+2250700000101', verified: false),
        );
      },
    );

    test('an id stays in its place in the path', () async {
      final service = _service(
        MockClient((req) async {
          expect(req.url.toString(), 'http://x/appointments/..%2Fme');
          return http.Response(jsonEncode({'error': 'not_found'}), 404);
        }),
      );
      expect((await service.getAppointment('../me')).code, 'not_found');
    });

    test('a refusal keeps its code; a page or a cut body is « unreadable »; no '
        'answer is « network »', () async {
      for (final (res, code) in [
        (http.Response(jsonEncode({'error': 'forbidden'}), 403), 'forbidden'),
        (http.Response(jsonEncode({'error': 'not_found'}), 404), 'not_found'),
        (http.Response('<html>', 200), 'unreadable'),
        (http.Response('{}', 200), 'unreadable'),
        (http.Response('[]', 200), 'unreadable'),
      ]) {
        final r = await _service(
          MockClient((_) async => res),
        ).getAppointment('a1');
        expect((r.success, r.code), (false, code), reason: res.body);
        expect(r.data, isNull);
      }
      final cut = await _service(
        MockClient((_) async => throw http.ClientException('offline')),
      ).getAppointment('a1');
      expect(cut.code, 'network');
    });
  });

  test(
    'getProviderAppointments GETs /appointments with bearer + status',
    () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/appointments');
        expect(req.url.queryParameters['status'], 'pending');
        expect(
          req.headers['Authorization'] ?? req.headers['authorization'],
          'Bearer tok',
        );
        return http.Response(
          jsonEncode({
            'items': [_apptJson()],
            'total': 1,
          }),
          200,
        );
      });

      final res = await _service(client).getProviderAppointments(
        SalonId('provider1'),
        status: AppointmentStatus.pending,
      );

      expect(res.success, isTrue);
      expect(res.data!.single.id, 'a1');
    },
  );

  test(
    'accept / reject / complete / no-show hit their endpoints → true',
    () async {
      final paths = <String>[];
      MockClient client() => MockClient((req) async {
        paths.add(req.url.path);
        return http.Response(jsonEncode(_apptJson(status: 'confirmed')), 200);
      });

      expect(
        (await _service(client()).acceptAppointment('a1')).success,
        isTrue,
      );
      expect(
        (await _service(client()).rejectAppointment('a1', 'busy')).success,
        isTrue,
      );
      expect(
        (await _service(client()).markAppointmentComplete('a1')).success,
        isTrue,
      );
      expect((await _service(client()).markNoShow('a1')).success, isTrue);

      expect(paths, [
        '/appointments/a1/accept',
        '/appointments/a1/reject',
        '/appointments/a1/complete',
        '/appointments/a1/no-show',
      ]);
    },
  );

  test('a cross-salon transition surfaces forbidden', () async {
    final client = MockClient(
      (req) async => http.Response(jsonEncode({'error': 'forbidden'}), 403),
    );

    final res = await _service(client).acceptAppointment('a1');

    expect(res.success, isFalse);
    expect(res.code, 'forbidden');
  });

  test(
    'a 401 triggers provider silent refresh (/auth/provider/refresh) + retry',
    () async {
      var refreshed = false;
      final client = MockClient((req) async {
        if (req.url.path == '/auth/provider/refresh') {
          refreshed = true;
          return http.Response(
            jsonEncode({
              'accessToken': 'tok2',
              'refreshToken': 'r2',
              'expiresAt': DateTime(2030).toIso8601String(),
            }),
            200,
          );
        }
        final auth =
            req.headers['Authorization'] ?? req.headers['authorization'];
        if (auth == 'Bearer tok2') {
          return http.Response(jsonEncode({'items': [], 'total': 0}), 200);
        }
        return http.Response(jsonEncode({'error': 'unauthorized'}), 401);
      });

      final res = await _service(
        client,
      ).getProviderAppointments(SalonId('provider1'));

      expect(res.success, isTrue);
      expect(refreshed, isTrue);
    },
  );

  test('with no provider session, calls fail fast without any HTTP', () async {
    final client = MockClient(
      (req) async => throw Exception('should not be called'),
    );
    final service = ApiProService(
      client: client,
      baseUrl: 'http://x',
      providerSessionStore: InMemorySessionStore(),
    );

    expect((await service.acceptAppointment('a1')).success, isFalse);
    expect(
      (await service.getProviderAppointments(SalonId('p'))).success,
      isFalse,
    );
  });

  test(
    'getDepositPolicy GETs /providers/{id}/deposit-policy + parses',
    () async {
      final client = MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, '/providers/provider1/deposit-policy');
        return http.Response(
          jsonEncode({
            'depositRequired': true,
            'depositPercentage': 0.4,
            'cancellationWindowHours': 24,
            'mobileMoneyOperator': 'orangeMoney',
            'mobileMoneyNumber': '+2250700000000',
          }),
          200,
        );
      });
      final res = await _linked(client).getDepositPolicy(SalonId('provider1'));
      expect(res.success, isTrue);
      expect(res.data!.depositRequired, isTrue);
      expect(res.data!.depositPercentage, 0.4);
      expect(res.data!.mobileMoneyOperator, 'orangeMoney');
    },
  );

  test('updateDepositPolicy PUTs the policy (operator by wire name)', () async {
    Map<String, dynamic>? body;
    final client = MockClient((req) async {
      expect(req.method, 'PUT');
      expect(req.url.path, '/providers/provider1/deposit-policy');
      body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(body), 200);
    });
    final res = await _linked(client).updateDepositPolicy(
      SalonId('provider1'),
      depositRequired: true,
      depositPercentage: 0.5,
      cancellationWindowHours: 48,
      mobileMoneyOperator: 'wave',
      mobileMoneyNumber: '+2250700000000',
    );
    expect(res.success, isTrue);
    expect(body!['mobileMoneyOperator'], 'wave');
    expect(body!['depositPercentage'], 0.5);
    expect(res.data!.mobileMoneyOperator, 'wave');
  });

  test(
    'getEarnings GETs /providers/{id}/earnings with the range + parses',
    () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/providers/provider1/earnings');
        expect(req.url.queryParameters['startDate'], isNotNull);
        return http.Response(
          jsonEncode({
            'totalEarnings': 15000,
            'currency': 'XAF', // the MP1 stamp
            'transactions': [
              {
                'id': 'transaction_a1',
                'appointmentId': 'a1',
                'amount': 15000,
                'date': DateTime.utc(2030, 6, 10).toIso8601String(),
                'status': 'completed',
              },
            ],
          }),
          200,
        );
      });
      final res = await _linked(
        client,
      ).getEarnings(SalonId('provider1'), startDate: DateTime.utc(2030, 6, 1));
      expect(res.success, isTrue);
      expect(res.data!.totalEarnings, 15000);
      expect(res.data!.currency, 'XAF');
      expect(res.data!.transactions.single.appointmentId, 'a1');
    },
  );

  // docs/design/pro-revenue-analytics.md §7.1, §7.2, §13.2.
  group('revenue analytics', () {
    test('GETs …/analytics/revenue with the period, its comparison and '
        'filter; parses', () async {
      late Uri seen;
      final client = MockClient((req) async {
        seen = req.url;
        expect(req.method, 'GET');
        return http.Response(jsonEncode(revenueAnalyticsJson()), 200);
      });
      final res = await _linked(client).getRevenueAnalytics(
        SalonId('provider1'),
        RevenueQuery(
          period: RevenuePeriod.week,
          date: revenueDay(2026, 11, 25),
          compare: RevenueCompare.year,
          artistId: RevenueQuery.kNoArtist,
        ),
      );
      expect(seen.path, '/providers/provider1/analytics/revenue');
      expect(seen.queryParameters, {
        'period': 'week',
        'date': '2026-11-25',
        'compare': 'year',
        'artistId': 'none',
      });
      expect(res.success, isTrue);
      expect(res.data!.groups.single.current.completedAmount, 1250000);
    });

    test('the ledger: status, page, size and the figures’ asOf — no '
        'comparison', () async {
      late Uri seen;
      final client = MockClient((req) async {
        seen = req.url;
        return http.Response(jsonEncode(revenueLedgerJson(total: 48)), 200);
      });
      final res = await _linked(client).getRevenueLedger(
        SalonId('provider1'),
        const RevenueQuery().filteredOn(RevenueAxis.service, 'svc1'),
        status: RevenueLedgerStatus.toClose,
        page: 3,
        asOf: DateTime.utc(2026, 11, 25, 14, 30),
      );
      expect(seen.path, '/providers/provider1/analytics/revenue/appointments');
      expect(seen.queryParameters, {
        'period': 'month',
        'serviceId': 'svc1',
        'status': 'toClose',
        'page': '3',
        'pageSize': '20',
        'asOf': '2026-11-25T14:30:00.000Z',
      });
      expect(res.data!.total, 48);
    });

    test(
      'a 403 keeps its code: the screen’s « Réservé au propriétaire »',
      () async {
        final client = MockClient(
          (req) async => http.Response(jsonEncode({'error': 'forbidden'}), 403),
        );
        final res = await _linked(
          client,
        ).getRevenueAnalytics(SalonId('provider1'), const RevenueQuery());
        expect(res.success, isFalse);
        expect(res.code, 'forbidden');
      },
    );

    test('a 200 without its parts is unreadable, never zeros', () async {
      final client = MockClient(
        (req) async => http.Response(
          jsonEncode(revenueAnalyticsJson()..remove('groups')),
          200,
        ),
      );
      final res = await _linked(
        client,
      ).getRevenueAnalytics(SalonId('provider1'), const RevenueQuery());
      expect(res.code, 'unreadable');
      final ledger = MockClient(
        (req) async => http.Response(jsonEncode({'items': []}), 200),
      );
      final page = await _linked(
        ledger,
      ).getRevenueLedger(SalonId('provider1'), const RevenueQuery());
      expect(page.code, 'unreadable');
    });
  });

  test('getEarnings tolerates a pre-MP1 payload without currency', () async {
    final client = MockClient(
      (req) async => http.Response(
        jsonEncode({'totalEarnings': 0, 'transactions': <Object>[]}),
        200,
      ),
    );
    final res = await _linked(client).getEarnings(SalonId('provider1'));
    expect(res.success, isTrue);
    expect(res.data!.currency, isNull);
  });

  // docs/design/pro-app-batch7.md §2.8 (B7.8), #630's rule: the server always
  // sends `totalEarnings` and the `transactions` list. A 200 without them is
  // a failed read — `transactions` read as « none » would export as a salon
  // that earned nothing.
  group('getEarnings: a 200 without its parts is unreadable', () {
    final bodies = <String, Object>{
      'no transactions': {'totalEarnings': 5000},
      'transactions not a list': {'totalEarnings': 5000, 'transactions': 'x'},
      'no total': {'transactions': <Object>[]},
      'a total that is not a number': {
        'totalEarnings': '5000',
        'transactions': <Object>[],
      },
      'an empty object': <String, Object>{},
    };
    for (final MapEntry(key: name, value: body) in bodies.entries) {
      test(name, () async {
        final client = MockClient(
          (req) async => http.Response(jsonEncode(body), 200),
        );
        final res = await _linked(client).getEarnings(SalonId('provider1'));
        expect(res.success, isFalse);
        expect(res.code, 'unreadable');
      });
    }

    test('not JSON at all (a portal’s page)', () async {
      final client = MockClient(
        (req) async => http.Response('<html>portail</html>', 200),
      );
      final res = await _linked(client).getEarnings(SalonId('provider1'));
      expect(res.success, isFalse);
      expect(res.code, 'unreadable');
    });
  });

  test('getDashboardStats GETs /providers/{id}/dashboard + parses', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/providers/provider1/dashboard');
      expect(
        req.headers['Authorization'] ?? req.headers['authorization'],
        'Bearer tok',
      );
      return http.Response(
        jsonEncode({
          'todayAppointments': 3,
          'pendingRequests': 1,
          'todayRevenue': 15000,
          'weekRevenue': 20000,
          'monthRevenue': 50000,
          'totalAppointments': 42,
        }),
        200,
      );
    });
    final res = await _linked(client).getDashboardStats(SalonId('provider1'));
    expect(res.success, isTrue);
    expect(res.data!.todayAppointments, 3);
    expect(res.data!.monthRevenue, 50000);
  });

  // ---- catalogue (services + availability) ----------------------------------

  test('getProviderServices GETs the salon services + parses active', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/providers/provider1/services');
      expect(
        req.headers['Authorization'] ?? req.headers['authorization'],
        'Bearer tok',
      );
      return http.Response(
        jsonEncode({
          'items': [_svcJson()],
          'total': 1,
        }),
        200,
      );
    });
    final res = await _linked(client).getProviderServices(SalonId('provider1'));
    expect(res.success, isTrue);
    expect(res.data!.single.active, false);
  });

  test('createService POSTs the body → Service', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/providers/provider1/services');
      expect((jsonDecode(req.body) as Map)['name'], 'Coupe');
      return http.Response(jsonEncode(_svcJson(active: true)), 201);
    });
    final res = await _linked(client).createService(SalonId('provider1'), {
      'name': 'Coupe',
      'price': 5000,
      'durationMinutes': 30,
    });
    expect(res.success, isTrue);
    expect(res.data!.active, true);
  });

  test(
    'updateService PATCHes the salon-scoped path (providerId from session)',
    () async {
      String? path;
      final client = MockClient((req) async {
        path = req.url.path;
        return http.Response(jsonEncode(_svcJson()), 200);
      });
      final res = await _linked(client).updateService('svc1', {'price': 6000});
      expect(res.success, isTrue);
      expect(path, '/providers/provider1/services/svc1');
    },
  );

  test('deleteService → 204 → true', () async {
    final client = MockClient((req) async {
      expect(req.method, 'DELETE');
      expect(req.url.path, '/providers/provider1/services/svc1');
      return http.Response('', 204);
    });
    expect((await _linked(client).deleteService('svc1')).success, isTrue);
  });

  test('setServiceActive PATCHes {active}', () async {
    Map<String, dynamic>? body;
    final client = MockClient((req) async {
      body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(_svcJson()), 200);
    });
    final res = await _linked(client).setServiceActive('svc1', false);
    expect(res.success, isTrue);
    expect(body!['active'], false);
  });

  test(
    'serviceId-only methods fail fast when the account is unlinked',
    () async {
      // _service stores a minimal provider with no providerId → no salon path.
      final client = MockClient(
        (req) async => throw Exception('should not call'),
      );
      expect((await _service(client).deleteService('svc1')).success, isFalse);
    },
  );

  // The serviceId-only edits pick their salon from the session the same way
  // ProAuthProvider.activeSalonId does — selection → the account's own
  // salon → the membership's (docs/design/services-acting-salon.md).
  group('the serviceId-only edits act in the session\'s acting salon', () {
    Future<void> editToggleDelete(ApiProService service) async {
      final updated = await service.updateService('svc1', {'price': 6000});
      expect(updated.success, isTrue, reason: updated.error);
      final toggled = await service.setServiceActive('svc1', false);
      expect(toggled.success, isTrue, reason: toggled.error);
      final deleted = await service.deleteService('svc1');
      expect(deleted.success, isTrue, reason: deleted.error);
    }

    MockClient recorder(List<String> calls) => MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      return req.method == 'DELETE'
          ? http.Response('', 204)
          : http.Response(jsonEncode(_svcJson()), 200);
    });

    // Already held before the shared rule (this resolver read the
    // selection); kept so it cannot regress.
    test('an owner switched to their second salon edits THAT salon\'s '
        'catalogue', () async {
      final calls = <String>[];
      await editToggleDelete(
        _linked(
          recorder(calls),
          providerId: 'provider1',
          selected: 'provider2',
        ),
      );
      expect(calls, [
        'PATCH /providers/provider2/services/svc1',
        'PATCH /providers/provider2/services/svc1',
        'DELETE /providers/provider2/services/svc1',
      ]);
    });

    test('a bare member account (no salon of its own) acts in its '
        'membership\'s salon instead of being refused client-side', () async {
      final calls = <String>[];
      await editToggleDelete(
        _linked(
          recorder(calls),
          providerId: null,
          membershipSalon: 'provider2',
        ),
      );
      expect(calls, [
        'PATCH /providers/provider2/services/svc1',
        'PATCH /providers/provider2/services/svc1',
        'DELETE /providers/provider2/services/svc1',
      ]);
    });
  });

  test('availability GET + PUT round-trip', () async {
    final client = MockClient((req) async {
      if (req.method == 'PUT') {
        expect(req.url.path, '/providers/provider1/availability');
      }
      return http.Response(jsonEncode(_availJson()), 200);
    });
    final svc = _linked(client);
    expect(
      (await svc.getProviderAvailability(SalonId('provider1'))).success,
      isTrue,
    );
    final put = await svc.updateAvailability(
      SalonId('provider1'),
      Availability.fromJson(_availJson()),
    );
    expect(put.success, isTrue);
  });

  test('a 401 on a catalogue call triggers provider silent refresh', () async {
    var refreshed = false;
    final client = MockClient((req) async {
      if (req.url.path == '/auth/provider/refresh') {
        refreshed = true;
        return http.Response(
          jsonEncode({
            'accessToken': 'tok2',
            'refreshToken': 'r2',
            'expiresAt': DateTime(2030).toIso8601String(),
          }),
          200,
        );
      }
      final auth = req.headers['Authorization'] ?? req.headers['authorization'];
      if (auth == 'Bearer tok2') {
        return http.Response(jsonEncode({'items': [], 'total': 0}), 200);
      }
      return http.Response(jsonEncode({'error': 'unauthorized'}), 401);
    });
    final res = await _linked(client).getProviderServices(SalonId('provider1'));
    expect(res.success, isTrue);
    expect(refreshed, isTrue);
  });

  test('forbidden (cross-salon) maps to a clear error code', () async {
    final client = MockClient(
      (req) async => http.Response(jsonEncode({'error': 'forbidden'}), 403),
    );
    final res = await _linked(client).getProviderServices(SalonId('provider1'));
    expect(res.success, isFalse);
    expect(res.code, 'forbidden');
  });

  test(
    'createManualBooking POSTs /providers/{id}/appointments → Appointment',
    () async {
      Map<String, dynamic>? body;
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/providers/provider1/appointments');
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(_apptJson(status: 'confirmed')), 201);
      });
      final res = await _linked(client).createManualBooking(
        providerId: SalonId('provider1'),
        serviceIds: ['service1'],
        appointmentDateTime: DateTime.utc(2030, 6, 25, 9),
        clientName: 'Awa',
        clientPhone: '+2250700000000',
        artistId: 'artist1',
      );
      expect(res.success, isTrue);
      expect(res.data!.status, AppointmentStatus.confirmed);
      expect(body!['clientName'], 'Awa');
      expect(body!['serviceIds'], ['service1']);
      // Audit 1.11: the journal gap prefill carries the filtered artist.
      expect(body!['artistId'], 'artist1');
    },
  );

  test(
    'rescheduleAppointment POSTs /appointments/{id}/reschedule → true',
    () async {
      Map<String, dynamic>? body;
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/appointments/a1/reschedule');
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(_apptJson(status: 'confirmed')), 200);
      });
      final res = await _linked(
        client,
      ).rescheduleAppointment('a1', DateTime.utc(2030, 6, 25, 10));
      expect(res.success, isTrue);
      expect(res.data, isTrue);
      expect(body!['newDateTime'], '2030-06-25T10:00:00.000Z');
    },
  );

  test(
    'rescheduleAppointment surfaces a conflict (slot_unavailable)',
    () async {
      final client = MockClient(
        (req) async =>
            http.Response(jsonEncode({'error': 'slot_unavailable'}), 409),
      );
      final res = await _linked(
        client,
      ).rescheduleAppointment('a1', DateTime.utc(2030, 6, 25, 10));
      expect(res.success, isFalse);
      expect(res.code, 'slot_unavailable');
    },
  );

  test('getGalleryPhotos GETs /providers/{id}/gallery → imageUrls', () async {
    final client = MockClient((req) async {
      expect(req.method, 'GET');
      expect(req.url.path, '/providers/provider1/gallery');
      return http.Response(
        jsonEncode({
          'imageUrls': ['https://cdn/a.jpg', 'https://cdn/b.jpg'],
        }),
        200,
      );
    });
    final res = await _linked(client).getGalleryPhotos(SalonId('provider1'));
    expect(res.success, isTrue);
    expect(res.data, ['https://cdn/a.jpg', 'https://cdn/b.jpg']);
  });

  test('updateGalleryPhotos PUTs {imageUrls} → parsed list', () async {
    Map<String, dynamic>? body;
    final client = MockClient((req) async {
      expect(req.method, 'PUT');
      expect(req.url.path, '/providers/provider1/gallery');
      body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'imageUrls': ['https://cdn/x.jpg'],
        }),
        200,
      );
    });
    final res = await _linked(
      client,
    ).updateGalleryPhotos(SalonId('provider1'), ['https://cdn/x.jpg']);
    expect(res.success, isTrue);
    expect(res.data, ['https://cdn/x.jpg']);
    expect(body!['imageUrls'], ['https://cdn/x.jpg']);
  });

  test('depositScreenshotUrl GETs the signed deposit-screenshot URL', () async {
    final client = MockClient((req) async {
      expect(req.method, 'GET');
      expect(req.url.path, '/appointments/a1/deposit-screenshot');
      return http.Response(jsonEncode({'url': 'https://signed/proof'}), 200);
    });
    final res = await _linked(client).depositScreenshotUrl('a1');
    expect(res.success, isTrue);
    expect(res.data, 'https://signed/proof');
  });
  group('what the SALON is told about its own state (§21 row 82)', () {
    Future<String?> manualBookingError(String code) async {
      final client = MockClient(
        (req) async => http.Response(jsonEncode({'error': code}), 409),
      );
      final res = await _linked(client).createManualBooking(
        providerId: SalonId('provider1'),
        serviceIds: const ['service1'],
        appointmentDateTime: DateTime.utc(2030, 6, 25, 9),
        clientName: 'Awa',
      );
      return res.error;
    }

    test(
      'a suspended salon is told so, and that its bookings survived',
      () async {
        // Row 82's pro sentence. Not the client's — a salon owner is not
        // shopping for another salon, and the « intacts » clause is the
        // reassurance `pro_subscription_screen.dart` proved is needed.
        expect(
          await manualBookingError('provider_suspended'),
          'Votre salon est suspendu. Contactez MyWeli pour le réactiver — vos rendez-vous sont intacts.',
        );
      },
    );

    test(
      'a taken slot finally says so — it read « Une erreur est survenue. »',
      () async {
        // Not row 82, and shipped with it deliberately: this is the MOST likely
        // manual-booking refusal, it lives in the same switch, and
        // `pro_manual_booking_screen.dart` already comments « The server's
        // refusal here is a slot conflict » — the comment and the copy
        // disagreed until now.
        expect(
          await manualBookingError('slot_unavailable'),
          'Ce créneau est déjà pris. Choisissez un autre horaire.',
        );
      },
    );

    test(
      'invalid_phone names the field — same French as the web, verbatim',
      () async {
        // Defence in depth behind the E.164 field: reaching this code means a
        // bypass, and « Une erreur est survenue » would hide WHICH field.
        expect(
          await manualBookingError('invalid_phone'),
          'Numéro invalide (format international, ex. +2250700000000).',
        );
      },
    );

    test('an unknown code still falls back', () async {
      expect(
        await manualBookingError('something_new'),
        // The approved generic sentence (docs/design/app-failure-messages.md
        // §8) — the tables' own « Une erreur est survenue. » is retired.
        'Une erreur est survenue. Réessayez.',
      );
    });
  });

  // The Pro app never sells (App Store 3.1.1): a refusal states a fact and
  // points nowhere. Design: docs/design/pro-companion-path.md §2.2.
  group('publish and « Ajouter un salon » refusals are neutral', () {
    Future<({String? error, String? code})> publish(
      int status,
      Map<String, dynamic> body,
    ) async {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/providers/provider1/publish');
        return http.Response(jsonEncode(body), status);
      });
      final res = await _linked(client).publishSalon(SalonId('provider1'));
      return (error: res.error, code: res.code);
    }

    test('409 missing offer (an EXPIRED offer, or a validated salon with no '
        'live offer to come back on): the neutral sentence, code '
        'offer_required', () async {
      final res = await publish(409, {
        'error': 'incomplete',
        'missing': ['offer'],
      });
      expect(res.code, 'offer_required');
      expect(
        res.error,
        'La mise en ligne est indisponible : l’offre de votre salon n’est '
        'plus active.',
      );
    });

    test('409 with other missing keys stays « incomplete »', () async {
      final res = await publish(409, {
        'error': 'incomplete',
        'missing': ['photos'],
      });
      expect(res.code, 'incomplete');
      expect(
        res.error,
        'Complétez les étapes requises avant la mise en ligne.',
      );
    });

    test('403 demo_account_locked: the demo sentence the review notes '
        'promise — it read « Une erreur est survenue. »', () async {
      final res = await publish(403, {'error': 'demo_account_locked'});
      expect(res.code, 'demo_account_locked');
      expect(
        res.error,
        'Compte de démonstration — cette action est désactivée.',
      );
    });
  });

  // B0.18 — docs/design/salon-go-live-approval.md §3.1, openapi publish:
  // 200 is live, 202 a request. Before, every status but 200 was a refusal: a
  // 202 read « Une erreur est survenue. Réessayez. » for a request the server
  // had recorded, and a 409 `validation_refused_final` (no `missing`) read
  // « Complétez les étapes requises… ».
  group('publish — 200 is live, 202 a request (B0.18)', () {
    Future<ApiResponse<PublishOutcome>> publish(int status, String body) {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/providers/provider1/publish');
        return _utf8(body, status);
      });
      return _linked(client).publishSalon(SalonId('provider1'));
    }

    Future<ApiResponse<PublishOutcome>> accepted(Object? validation) =>
        publish(202, jsonEncode({'validation': validation}));

    test('200 → live, and only a 200 says so', () async {
      final res = await publish(
        200,
        jsonEncode(MockData.providers.first.toJson()),
      );
      expect(res.success, isTrue);
      expect(res.data, const PublishOutcome.live());
      expect(res.data!.isLive, isTrue);
      expect(res.data!.saysRequestSent, isFalse);
    });

    test('202 pending → a request, its validation read, « Demande '
        'envoyée » said', () async {
      final res = await accepted({
        'state': 'pending',
        'submittedAt': '2026-11-13T09:30:00.000Z',
        'wentLive': false,
      });
      expect(res.success, isTrue, reason: 'a 202 is not a refusal');
      expect(res.error, isNull);
      final out = res.data!;
      expect(out.isLive, isFalse);
      expect(out.validationRead, isTrue);
      expect(out.validation!.state, SalonValidationState.pending);
      expect(out.validation!.submittedAt, DateTime.utc(2026, 11, 13, 9, 30));
      expect(out.saysRequestSent, isTrue);
    });

    test('202 approved, never live (the admin\'s validation finishing) → a '
        'request, said as one', () async {
      final out = (await accepted({
        'state': 'approved',
        'wentLive': false,
      })).data!;
      expect(out.isLive, isFalse);
      expect(out.validation!.isFinishing, isTrue);
      expect(out.saysRequestSent, isTrue);
    });

    test('202 refused (MyWeli decided at that very moment) → the state, no '
        '« Demande envoyée » (decision 136 item 7)', () async {
      final res = await accepted({
        'state': 'refused',
        'wentLive': false,
        'refusal': {'code': 'photos', 'note': 'Floues', 'final': false},
      });
      expect(res.success, isTrue);
      final out = res.data!;
      expect(out.validation!.state, SalonValidationState.refused);
      expect(
        out.validation!.refusal,
        const SalonRefusal(code: 'photos', note: 'Floues', isFinal: false),
      );
      expect(out.saysRequestSent, isFalse);
    });

    test('202 with a null validation (the request vanished) → read, null, '
        'no « Demande envoyée »', () async {
      final out = (await accepted(null)).data!;
      expect(out.isLive, isFalse);
      expect(out.validationRead, isTrue);
      expect(out.validation, isNull);
      expect(out.saysRequestSent, isFalse);
    });

    test('202 with a body this build cannot read → still a request (it IS '
        'recorded), never the generic error', () async {
      for (final body in [
        'pas du JSON',
        '[]',
        '{}',
        jsonEncode({'validation': 'pending'}),
        '',
      ]) {
        final res = await publish(202, body);
        expect(res.success, isTrue, reason: body);
        expect(res.data, const PublishOutcome.requestedUnread(), reason: body);
        expect(res.data!.saysRequestSent, isTrue, reason: body);
      }
    });

    test('409 validation_refused_final (no `missing`) → « Mise en ligne '
        'refusée », its own code — not the gate\'s sentence', () async {
      final res = await publish(
        409,
        jsonEncode({'error': 'validation_refused_final'}),
      );
      expect(res.success, isFalse);
      expect(res.code, 'validation_refused_final');
      expect(res.error, 'Mise en ligne refusée');
    });

    test('CONTROL: the gate\'s 409s are unchanged — `incomplete` and the '
        'offer', () async {
      final gate = await publish(
        409,
        jsonEncode({
          'error': 'incomplete',
          'missing': ['profile'],
        }),
      );
      expect(gate.code, 'incomplete');
      expect(
        gate.error,
        'Complétez les étapes requises avant la mise en ligne.',
      );
      final offer = await publish(
        409,
        jsonEncode({
          'error': 'incomplete',
          'missing': ['offer'],
        }),
      );
      expect(offer.code, 'offer_required');
      final unreadable = await publish(409, 'pas du JSON');
      expect(unreadable.code, 'incomplete');
    });

    test('403 provider_suspended → today\'s sentence (a server before B0.18 '
        'and this one say it alike)', () async {
      final res = await publish(
        403,
        jsonEncode({'error': 'provider_suspended'}),
      );
      expect(res.success, isFalse);
      expect(res.code, 'provider_suspended');
      expect(
        res.error,
        'Votre salon est suspendu. Contactez MyWeli pour le réactiver — vos '
        'rendez-vous sont intacts.',
      );
    });
  });

  // B0.18 — the `validation` key, kept apart from its value: absent is a
  // server before B0.18 (today's screens, decision 136 item 10), null is a
  // salon that never asked.
  group('/me/provider and /me/salons carry the validation (B0.18)', () {
    Map<String, dynamic> meProvider(Map<String, dynamic> extra) => {
      'account': {'id': 'acc1'},
      'provider': MockData.providers.first.toJson(),
      'membership': {
        'role': 'owner',
        'capabilities': ['salon.publish'],
      },
      ...extra,
    };

    Future<MyProviderInfo> readMe(Map<String, dynamic> body) async {
      final client = MockClient((req) async {
        expect(req.url.path, '/me/provider');
        return _utf8(jsonEncode(body), 200);
      });
      final res = await _service(client).getMyProvider();
      expect(res.success, isTrue, reason: res.error);
      return res.data!;
    }

    test(
      '/me/provider without the key (a server before B0.18) → not sent',
      () async {
        final me = await readMe(meProvider(const {}));
        expect(me.validationSent, isFalse);
        expect(me.validation, isNull);
      },
    );

    test('/me/provider with `validation: null` → sent, never asked', () async {
      final me = await readMe(meProvider({'validation': null}));
      expect(me.validationSent, isTrue);
      expect(me.validation, isNull);
    });

    test('/me/provider with a validation → sent and read, the owner\'s full '
        'view', () async {
      final me = await readMe(
        meProvider({
          'validation': {
            'state': 'approved',
            'submittedAt': '2026-11-01T08:00:00.000Z',
            'decidedAt': '2026-11-02T08:00:00.000Z',
            'wentLive': true,
            'offerLive': false,
          },
        }),
      );
      expect(me.validationSent, isTrue);
      expect(me.validation!.state, SalonValidationState.approved);
      expect(me.validation!.wentLive, isTrue);
      expect(me.validation!.offerLive, isFalse);
      expect(me.salon.id, MockData.providers.first.id);
    });

    test('/me/provider with a validation this build cannot read → sent, no '
        'state claimed; the rest of the read survives', () async {
      final me = await readMe(meProvider({'validation': 'pending'}));
      expect(me.validationSent, isTrue);
      expect(me.validation, isNull);
      final typed = await readMe(
        meProvider({
          'validation': {
            'state': 'refused',
            'wentLive': false,
            'offerLive': 'yes',
            'refusal': {'code': 7, 'note': 3, 'final': true},
          },
        }),
      );
      expect(typed.validation!.offerLive, isNull);
      expect(typed.validation!.refusal!.code, '');
      expect(typed.validation!.refusal!.note, isNull);
      expect(typed.validation!.refusal!.isFinal, isTrue);
    });

    Future<List<SalonMembershipInfo>> readSalons(
      List<Map<String, dynamic>> items,
    ) async {
      final client = MockClient((req) async {
        expect(req.url.path, '/me/salons');
        return _utf8(jsonEncode({'items': items, 'canAddSalon': false}), 200);
      });
      final res = await _service(client).getMySalons();
      expect(res.success, isTrue, reason: res.error);
      return res.data!.items;
    }

    Map<String, dynamic> row(String id, Map<String, dynamic> extra) => {
      'salonId': id,
      'salonName': 'Salon $id',
      'role': 'owner',
      'salonStatus': 'draft',
      'verified': false,
      ...extra,
    };

    test('/me/salons: each row keeps « absent », « null » and a validation '
        'apart', () async {
      final rows = await readSalons([
        row('a', const {}),
        row('b', {'validation': null}),
        row('c', {
          'validation': {
            'state': 'refused',
            'wentLive': false,
            'refusal': {'code': 'outside_ci', 'final': true},
          },
        }),
      ]);
      expect(rows[0].validationSent, isFalse);
      expect(rows[0].validation, isNull);
      expect(rows[1].validationSent, isTrue);
      expect(rows[1].validation, isNull);
      expect(rows[2].validationSent, isTrue);
      expect(rows[2].validation!.refusal!.isFinal, isTrue);
      expect(rows[2].validation!.refusal!.note, isNull);
    });
  });

  // Design: docs/design/demo-account-deletion-lock.md §7.1.
  group('account deletion (DELETE /me/provider)', () {
    Future<ApiResponse<void>> delete(int status, [Object? body]) {
      final client = MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.path, '/me/provider');
        expect(req.headers['Authorization'], 'Bearer tok');
        return http.Response(body == null ? '' : jsonEncode(body), status);
      });
      return _linked(client).deleteProviderAccount();
    }

    test('204 → success', () async {
      final res = await delete(204);
      expect(res.success, isTrue);
    });

    test('403 demo_account_locked: the code, and the demo sentence — the '
        'shared App Review account cannot delete itself', () async {
      final res = await delete(403, {'error': 'demo_account_locked'});
      expect(res.success, isFalse);
      expect(res.code, 'demo_account_locked');
      expect(res.error, demoAccountLockedMessage);
    });

    test('CONTROL: 403 forbidden is not the demo lock', () async {
      final res = await delete(403, {'error': 'forbidden'});
      expect(res.success, isFalse);
      expect(res.code, 'forbidden');
      expect(res.error, isNot(demoAccountLockedMessage));
    });

    test('CONTROL: 409 future_bookings keeps its code (the screen owns the '
        'sentence)', () async {
      final res = await delete(409, {'error': 'future_bookings'});
      expect(res.success, isFalse);
      expect(res.code, 'future_bookings');
      expect(res.error, isNot(demoAccountLockedMessage));
    });
  });

  /// docs/design/web-pro-no-connection-copy.md §5 — the salon switch probe
  /// says WHY it failed: no answer carries `code: 'network'` (the convention
  /// `api_provider_service` already uses), so `switchSalonOutcome` can tell
  /// it from a refusal. Before: no code at all — the picker read a dropped
  /// connection as « votre accès à ce salon a peut-être été retiré ».
  group('getMyProvider — no answer vs a refusal', () {
    test('a transport failure → code network', () async {
      final client = MockClient(
        (req) async => throw http.ClientException('Failed host lookup'),
      );
      final res = await _service(
        client,
      ).getMyProvider(salonId: SalonId('provider2'));
      expect(res.success, isFalse);
      expect(res.code, 'network');
    });

    test('CONTROL: a 403 not_a_member keeps its code', () async {
      final client = MockClient(
        (req) async =>
            http.Response(jsonEncode({'error': 'not_a_member'}), 403),
      );
      final res = await _service(
        client,
      ).getMyProvider(salonId: SalonId('provider2'));
      expect(res.success, isFalse);
      expect(res.code, 'not_a_member');
    });
  });
}
