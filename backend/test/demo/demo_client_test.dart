import 'dart:convert';

import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/booking_service.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/security/rate_limiter.dart';
import 'package:myweli_backend/src/validators.dart';
import 'package:test/test.dart';

import '../appointments/client_contact_contract.dart';
import 'demo_client_contract.dart';

/// The store-review account of the client app (T90), in memory, and what needs
/// no store: the seam, the two accounts side by side, the limits.
void main() {
  final tokens = TokenService(secret: 'test-secret');

  Future<DemoWorld> make() async => DemoWorld(
    ContactWorld(
      users: InMemoryAuthRepository(tokens: tokens, echoDevCode: true),
      providerAuth: InMemoryProviderAuthRepository(
        tokens: tokens,
        echoDevCode: true,
      ),
      memberships: InMemoryMembershipRepository(),
      providers: InMemoryProvidersRepository(
        (jsonDecode(jsonEncode(seedProviders)) as List)
            .cast<Map<String, dynamic>>(),
      ),
      appts: InMemoryAppointmentRepository(),
      cards: InMemoryClientsRepository(),
      audit: InMemoryProviderAuditLogRepository(),
      setTimezone: (_, _) async {},
    ),
  );

  demoClientContract(
    make,
    plantUnproven: (w, id, email) async => (w.users as InMemoryAuthRepository)
        .plantUnprovenEmailForTest(id, email),
  );

  group('the seam', () {
    test('one address, whatever its case; never a family', () {
      const seam = DemoClientSeam(kTestDemoCode);
      for (final yes in [kDemoClientEmail, ' REVUE.CLIENT@myweli.test ']) {
        expect(seam.allows(email: yes, otp: ' $kTestDemoCode '), isTrue);
      }
      for (final no in [
        'revue@myweli.test',
        'autre@myweli.test',
        'revue.client@myweli.test.evil.com',
        'x-revue.client@myweli.test',
      ]) {
        expect(
          seam.allows(email: no, otp: kTestDemoCode),
          isFalse,
          reason: no,
        );
      }
    });

    test('unset or mis-shaped, it is absent', () {
      for (final code in [null, '', '12345', '1234567', 'abcdef']) {
        final seam = DemoClientSeam(code);
        expect(seam.isActive, isFalse);
        expect(seam.allows(email: kDemoClientEmail, otp: code ?? ''), isFalse);
      }
    });

    test('neither account’s code opens the other', () {
      const pro = '271828';
      expect(
        const DemoSeam(pro).allows(email: kDemoClientEmail, otp: pro),
        isFalse,
      );
      expect(
        const DemoClientSeam(
          kTestDemoCode,
        ).allows(email: kDemoProviderEmail, otp: kTestDemoCode),
        isFalse,
      );
    });

    test('its address and its number pass the API’s own checks', () {
      expect(isValidEmail(kDemoClientEmail), isTrue);
      expect(isValidPhoneNumber(kDemoClientPhone), isTrue);
      // 555-0100 to 555-0199, the range kept for fiction.
      expect(kDemoClientPhone, matches(RegExp(r'^\+1\d{3}55501\d{2}$')));
    });
  });

  test('deleting the account gives no booking back', () async {
    final w = await make();
    final bookings = BookingService(
      w.salons.providers,
      w.salons.appts,
      SlotService(w.salons.providers, w.salons.appts),
      limiter: InMemoryRateLimiter(),
    );
    Future<String?> attempt(String userId) async => (await bookings.book(
      userId: userId,
      providerId: 'nowhere',
      serviceIds: const ['s'],
      appointmentDateTime: DateTime.now().add(const Duration(days: 1)),
    )).error;

    final id = (await w.signIn()).user!.id;
    var allowed = 0;
    while (await attempt(id) == 'provider_not_found') {
      allowed++;
    }
    expect(allowed, 10);
    expect((await w.erasure.eraseUser(id)).ok, isTrue);
    expect(await attempt((await w.signIn()).user!.id), 'rate_limited');
    // The control: another account has its own.
    expect(await attempt('somebody'), 'provider_not_found');
  });
}
