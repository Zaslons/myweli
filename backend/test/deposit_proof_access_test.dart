import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/dispute_service.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:test/test.dart';

import '../routes/appointments/[id]/deposit-screenshot.dart' as view_route;

class _MockRequestContext extends Mock implements RequestContext {}

/// **Our team sees a deposit proof in a dispute, and nowhere else (F1).**
///
/// The privacy policy says a proof is seen by the client, the salon « et, en
/// cas de litige, par notre équipe », and the contract of
/// `GET /appointments/{id}/deposit-screenshot` says only the two parties may
/// read it. The server answered any admin's token there, for any booking, with
/// no dispute and no record. Now the address knows the two parties, and the
/// dispute's page is the one road from an admin to a proof.
///
/// Design: docs/design/deposit-proof-admin-access.md.
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late InMemoryAppointmentRepository appts;
  late InMemoryDisputesRepository disputes;
  late InMemoryAuditLogRepository audit;
  late DepositService deposit;
  late DisputeService disputeSvc;
  late String salonAccountId;

  Future<void> seed(String id, {String? screenshot}) => appts.create({
    'id': id,
    'userId': 'user_A',
    'providerId': 'provider1',
    'serviceIds': const ['service1'],
    'artistId': null,
    'appointmentDate': DateTime.utc(2030, 6, 10, 9).toIso8601String(),
    'durationMinutes': 60,
    'status': 'confirmed',
    'totalPrice': 15000,
    'depositAmount': 4500,
    'balanceDue': 10500,
    'depositScreenshotUrl': screenshot,
    'createdAt': DateTime.utc(2030).toIso8601String(),
  });

  setUp(() async {
    appts = InMemoryAppointmentRepository();
    disputes = InMemoryDisputesRepository();
    audit = InMemoryAuditLogRepository();
    final providerAuth = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    final reg = await providerAuth.register(
      email: 'proof@test.pro',
      authProvider: 'google',
      googleSub: 'proof-sub',
      phoneNumber: '+2250500000331',
      businessName: 'Salon',
      businessType: 'salon',
      providerId: 'provider1',
    );
    salonAccountId = reg.provider!.id;
    deposit = DepositService(
      appts,
      MembershipService(InMemoryMembershipRepository(), providerAuth),
      FakeStorageService(),
    );
    disputeSvc = DisputeService(disputes, appts, deposit, audit);
  });

  Future<int> get(String bearer) async {
    final c = _MockRequestContext();
    when(() => c.request).thenReturn(
      Request.get(
        Uri.parse('http://localhost/appointments/a1/deposit-screenshot'),
        headers: {'Authorization': 'Bearer $bearer'},
      ),
    );
    when(() => c.read<TokenService>()).thenReturn(tokens);
    when(() => c.read<DepositService>()).thenReturn(deposit);
    return (await view_route.onRequest(c, 'a1')).statusCode;
  }

  String token(String sub, String role) =>
      tokens.issueAccessToken(subject: sub, role: role).token;

  group('GET /appointments/{id}/deposit-screenshot', () {
    test('the two parties get the proof; an admin token gets 403', () async {
      await seed('a1', screenshot: 'deposit/user_A/x.jpg');
      // The control: the same booking, the same proof, readable by its two
      // parties — so the 403 below is about who asks, not about the proof.
      expect(await get(token('user_A', 'user')), HttpStatus.ok);
      expect(await get(token(salonAccountId, 'provider')), HttpStatus.ok);
      expect(await get(token('admin_1', 'admin')), HttpStatus.forbidden);
    });

    test('an open dispute on the booking does not open this road', () async {
      await seed('a1', screenshot: 'deposit/user_A/x.jpg');
      final opened = await disputeSvc.open('admin_1', 'a1', 'Acompte contesté');
      expect(opened.ok, isTrue);
      expect(await get(token('admin_1', 'admin')), HttpStatus.forbidden);
      // The dispute's page, for the same admin, has it.
      final id = (opened.data! as Map)['id'] as String;
      final page = (await disputeSvc.detail('admin_1', id)).data! as Map;
      expect(page['depositScreenshotUrl'], isA<String>());
    });

    test('deny by default: a role it does not know is refused', () async {
      await seed('a1', screenshot: 'deposit/user_A/x.jpg');
      // `user_A` is the client's id: only the role differs from the 200 above.
      for (final role in ['admin', 'support', '']) {
        final r = await deposit.screenshotUrl('a1', sub: 'user_A', role: role);
        expect(r.error, 'forbidden', reason: 'role "$role"');
      }
    });
  });

  group("a dispute's page", () {
    Future<Map<dynamic, dynamic>> page(String appointmentId) async {
      final opened = await disputeSvc.open('admin_1', appointmentId, 'r');
      final id = (opened.data! as Map)['id'] as String;
      return (await disputeSvc.detail('admin_1', id)).data! as Map;
    }

    test('shows the proof while the dispute is open', () async {
      await seed('a1', screenshot: 'deposit/user_A/x.jpg');
      final d = await page('a1');
      expect(d['depositScreenshotUrl'], contains('deposit/user_A/x.jpg'));
    });

    test('still shows it once resolved (decision 331)', () async {
      await seed('a1', screenshot: 'deposit/user_A/x.jpg');
      final opened = await disputeSvc.open('admin_1', 'a1', 'r');
      final id = (opened.data! as Map)['id'] as String;
      expect((await disputeSvc.resolve('admin_1', id, 'Remboursé')).ok, isTrue);
      final d = (await disputeSvc.detail('admin_1', id)).data! as Map;
      expect((d['dispute'] as Map)['status'], 'resolved');
      expect(d['depositScreenshotUrl'], contains('deposit/user_A/x.jpg'));
    });

    test('has no proof to show when none was attached', () async {
      await seed('a1');
      final d = await page('a1');
      expect(d.containsKey('depositScreenshotUrl'), isTrue);
      expect(d['depositScreenshotUrl'], isNull);
    });

    test("never presigns someone else's file", () async {
      // The booking is user_A's; the column names user_B's object. Both roads
      // share the last check, so neither presigns it.
      await seed('a1', screenshot: 'deposit/user_B/x.jpg');
      expect((await page('a1'))['depositScreenshotUrl'], isNull);
      expect(
        (await deposit.screenshotUrl('a1', sub: 'user_A', role: 'user')).error,
        'not_found',
      );
      expect((await deposit.disputeProofUrl('a1')).error, 'not_found');
    });
  });

  group('the source', () {
    /// Crude on purpose (`//` to end of line, `/* … */`): a comment that names
    /// the method to explain it must not count as a caller.
    String stripComments(String source) => source
        .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
        .replaceAll(RegExp(r'//[^\n]*'), '');

    test('only DisputeService calls disputeProofUrl', () {
      final files = [
        for (final dir in ['lib', 'routes'])
          ...Directory(dir)
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart')),
      ];
      // Not vacuous: the scan reads the tree it is meant to read.
      expect(files.length, greaterThan(100));

      // Every mention of the name in code, not only `.disputeProofUrl(`: a
      // tear-off (`deposit.disputeProofUrl`) or a call from inside the class
      // would be a second road too. The declaration is the one other mention.
      final mentions = <String, int>{};
      for (final f in files) {
        final code = stripComments(f.readAsStringSync());
        final n = RegExp(r'\bdisputeProofUrl\b').allMatches(code).length;
        if (n > 0) mentions[f.path.replaceAll(r'\', '/')] = n;
      }
      expect(mentions, {
        'lib/src/deposit_service.dart': 1,
        'lib/src/admin/dispute_service.dart': 1,
      });
    });
  });
}
