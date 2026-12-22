import 'dart:mirrors';

import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/auth/login_throttle.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/favorites_repository.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/reviews_repository.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';

import 'verify_password_contract.dart';

/// Every call made to a store, whichever method: a read added per row cannot
/// be missed because nobody thought to count it.
class _Counted {
  _Counted(Object store, this._calls, [this._gauge]) : _store = reflect(store);

  final InstanceMirror _store;
  final List<String> _calls;
  final ReadGauge? _gauge;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    _calls.add(MirrorSystem.getName(invocation.memberName));
    final answer = _store.delegate(invocation);
    return answer is Future ? _gauge?.during(answer) ?? answer : answer;
  }
}

/// How many store calls were in flight together, at the most: each one holds a
/// connection on Postgres, and an instance has four.
class ReadGauge {
  int _now = 0;
  int most = 0;

  Future<Object?> during(Future<Object?> read) {
    if (++_now > most) most = _now;
    return read.whenComplete(() => _now--);
  }
}

class CountedAuth extends _Counted implements AuthRepository {
  CountedAuth(super.store, super.calls, [super._gauge]);
}

class CountedAppointments extends _Counted implements AppointmentRepository {
  CountedAppointments(super.store, super.calls, [super._gauge]);
}

class CountedDisputes extends _Counted implements DisputesRepository {
  CountedDisputes(super.store, super.calls, [super._gauge]);
}

class CountedProviders extends _Counted implements ProvidersRepository {
  CountedProviders(super.store, super.calls, [super._gauge]);
}

class CountedAudit extends _Counted implements AuditLogRepository {
  CountedAudit(super.store, super.calls, [super._gauge]);
}

/// The audit log, able to refuse every line.
class RefusingAuditLog extends InMemoryAuditLogRepository {
  bool refuses = false;

  @override
  void appendNow(AuditEntry entry) {
    if (refuses) throw StateError('the log is down');
    super.appendNow(entry);
  }
}

/// The admin console's Clients in memory, as `dependencies.dart` wires them:
/// one audit log, one set of bookings
/// (docs/design/admin-clients-page-erase.md §5.1). Not a test file.
class ClientsWorld {
  static const password = 'the-right-password';

  /// What no admin answer may hold (§6.7): each booking and each social
  /// sign-in made here carries them.
  static const secrets = [
    'NOTE-SECRET',
    '+12025550177',
    'KEY-SECRET',
    'PLACE-SECRET',
    'avatar-SECRET',
    'sub-SECRET',
  ];

  final tokens = TokenService(secret: 'test-secret');
  final audit = RefusingAuditLog();
  final appointments = InMemoryAppointmentRepository();
  final devices = InMemoryDeviceTokenRepository();
  final favorites = InMemoryFavoritesRepository();
  final throttle = ProbedThrottle(InMemoryLoginThrottle());
  final providers = InMemoryProvidersRepository([
    for (final n in ['1', '2'])
      {
        'id': 'salon_$n',
        'name': 'Salon $n',
        'status': 'active',
        'timezone': 'Africa/Abidjan',
        'phoneNumber': '+12025550177',
        'depositPhone': 'PLACE-SECRET',
      },
  ]);
  late final auth = InMemoryAuthRepository(
    tokens: tokens,
    echoDevCode: true,
    audit: audit,
  );
  late final disputes = InMemoryDisputesRepository(
    audit: audit,
    appointments: appointments,
  );
  late final adminAuth = InMemoryAdminAuthRepository(
    tokens: tokens,
    throttle: throttle,
  );
  late final erasure = UserErasureService(
    auth,
    devices,
    InMemoryNotificationsRepository(),
    InMemoryNotificationPrefsRepository(),
    favorites,
    InMemoryReviewsRepository(),
    appointments,
    ClientsService(
      _providerAuth,
      MembershipService(InMemoryMembershipRepository(), _providerAuth),
      auth,
      InMemoryClientsRepository(),
      appointments,
      InMemoryProviderAuditLogRepository(),
    ),
    FakeStorageService(),
  );
  late final _providerAuth = InMemoryProviderAuthRepository(
    tokens: tokens,
    echoDevCode: true,
  );
  var _n = 0;

  AdminUserService service({
    bool reviewSignInOpen = false,
    DateTime Function()? clock,
    DeviceTokenRepository? devices,
    DisputesRepository? disputes,
    AdminAuthRepository? adminAuth,

    UserErasureService? erasure,

    /// Filled with every call made to a store, when given.
    List<String>? calls,

    /// Told of those calls, when [calls] is given.
    ReadGauge? gauge,
  }) => AdminUserService(
    calls == null ? auth : CountedAuth(auth, calls, gauge),
    calls == null
        ? appointments
        : CountedAppointments(appointments, calls, gauge),
    calls == null ? audit : CountedAudit(audit, calls, gauge),
    erasure ?? this.erasure,
    devices ?? this.devices,
    providers: calls == null
        ? providers
        : CountedProviders(providers, calls, gauge),
    disputes:
        disputes ??
        (calls == null
            ? this.disputes
            : CountedDisputes(this.disputes, calls, gauge)),
    adminAuth: adminAuth ?? this.adminAuth,
    reviewSignInOpen: reviewSignInOpen,
    clock: clock,
  );

  /// The one admin, `admin_0`.
  Future<String> admin() async {
    await adminAuth.ensureSeedAdmin(
      email: 'admin@example.test',
      password: password,
    );
    return 'admin_0';
  }

  Future<String> google({
    String? email = 'client@example.test',
    bool proven = true,
    String? name = 'Awa Test',
  }) async => (await auth.loginWithSocial(
    provider: 'google',
    sub: 'sub-SECRET-${_n++}',
    email: email,
    emailVerified: proven,
    name: name,
    avatarUrl: 'https://example.test/avatar-SECRET.jpg',
  )).user!.id;

  Future<String> byEmail(String email) async => (await auth.verifyEmailOtp(
    email,
    (await auth.requestEmailOtp(email)).devCode!,
  )).user!.id;

  /// The stores' review account (T90).
  Future<String> review() async {
    await auth.loginReserved(
      id: kDemoClientId,
      email: kDemoClientEmail,
      name: kDemoClientName,
      phone: kDemoClientPhone,
    );
    return kDemoClientId;
  }

  Future<String> book(
    String userId,
    DateTime at, {
    String? id,
    String status = 'confirmed',
    String salon = 'salon_1',
    String? clientName,
    num? price = 15000,
  }) async {
    final booking = id ?? 'appt_${(_n++).toString().padLeft(4, '0')}';
    await appointments.create({
      'id': booking,
      'userId': userId,
      'providerId': salon,
      'serviceIds': ['s1'],
      'appointmentDate': at.toUtc().toIso8601String(),
      'status': status,
      'totalPrice': price,
      'currency': 'XOF',
      'clientName': clientName,
      'clientPhone': '+12025550177',
      'notes': 'NOTE-SECRET',
      'depositScreenshotUrl': 'deposit/KEY-SECRET.jpg',
      'depositPaymentPhone': 'PLACE-SECRET',
    });
    return booking;
  }

  Future<List<Map<String, dynamic>>> lines() async =>
      (await audit.list(pageSize: 1000)).items;
}
