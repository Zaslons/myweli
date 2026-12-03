import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_methods.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/auth/email_change_service.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/smoke_seam.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/demo/demo_client_service.dart';
import 'package:myweli_backend/src/email/email_provider.dart';
import 'package:myweli_backend/src/email/send_budget.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/reviews_repository.dart';
import 'package:myweli_backend/src/reviews_service.dart';
import 'package:myweli_backend/src/security/rate_limiter.dart';
import 'package:test/test.dart';

import '../../routes/appointments/[id]/review.dart' as review_route;
import '../../routes/auth/email/otp/request.dart' as request_route;
import '../../routes/auth/email/otp/verify.dart' as verify_route;
import '../../routes/me/email/otp/request.dart' as change_request;
import '../../routes/me/email/otp/verify.dart' as change_verify;
import '../appointments/client_contact_contract.dart';
import '../contract/openapi_shape.dart';
import 'demo_client_contract.dart';

class _Ctx extends Mock implements RequestContext {}

class _Recording implements EmailProvider {
  final to = <String>[];

  @override
  Future<EmailSendResult> send({
    required String to,
    required String subject,
    required String text,
    required EmailClass classification,
    String? html,
  }) async {
    this.to.add(to);
    return (ok: true, providerMessageId: 'm1', error: null);
  }
}

/// The store-review account of the client app through the real routes
/// (docs/design/client-review-account.md §4, T90).
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late DemoWorld w;
  late _Recording mail;

  /// Counts what the e-mail budget was asked for.
  late InMemorySendBudget budget;
  late InMemoryReviewsRepository reviews;
  late InMemoryRateLimiter limiter;

  setUp(() {
    mail = _Recording();
    budget = InMemorySendBudget(ceilings: (cold: 1000, warm: 1000));
    reviews = InMemoryReviewsRepository();
    limiter = InMemoryRateLimiter();
    w = DemoWorld(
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
  });

  Future<({int status, Map<String, dynamic> body})> call(
    String path,
    Future<Response> Function(RequestContext c) route,
    Map<String, Object?> body, {
    String? as,
  }) async {
    final c = _Ctx();
    when(() => c.request).thenReturn(
      Request.post(
        Uri.parse('http://localhost$path'),
        body: jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          if (as != null)
            'authorization':
                'Bearer ${tokens.issueAccessToken(subject: as, role: 'user').token}',
        },
      ),
    );
    when(() => c.read<TokenService>()).thenReturn(tokens);
    when(() => c.read<AuthRepository>()).thenReturn(w.users);
    when(() => c.read<AuthMethods>()).thenReturn(const AuthMethods({'email'}));
    when(() => c.read<SmokeSeam>()).thenReturn(const SmokeSeam(null));
    when(
      () => c.read<EmailProvider>(),
    ).thenReturn(BudgetedEmailProvider(mail, budget, log: (_) {}));
    when(() => c.read<DemoClientService>()).thenReturn(w.service);
    when(
      () => c.read<EmailChangeService>(),
    ).thenReturn(EmailChangeService(w.users, mail, limiter: limiter));
    when(() => c.read<ReviewsService>()).thenReturn(
      ReviewsService(
        reviews,
        w.salons.appts,
        w.salons.providers,
        w.users,
        limiter: limiter,
      ),
    );
    final res = await route(c);
    final text = await res.body();
    return (
      status: res.statusCode,
      body: text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>,
    );
  }

  Future<({int status, Map<String, dynamic> body})> ask(String email) => call(
    '/auth/email/otp/request',
    request_route.onRequest,
    {'email': email},
  );
  Future<({int status, Map<String, dynamic> body})> enter(
    String email,
    String code,
  ) => call('/auth/email/otp/verify', verify_route.onRequest, {
    'email': email,
    'code': code,
  });

  group('POST /auth/email/otp/request', () {
    test('as often as asked: 202, no mail, nothing of the e-mail budget, and '
        'the sign-in still there', () async {
      for (var i = 0; i < 20; i++) {
        final r = await ask(' Revue.Client@MyWeli.test ');
        expect(r.status, HttpStatus.accepted, reason: 'call $i');
        expect(r.body['expiresInSeconds'], 300);
      }
      expect(mail.to, isEmpty);
      expect(await budget.used(EmailClass.cold), 0);
      expect((await enter(kDemoClientEmail, kTestDemoCode)).status, 200);
    });

    test('the control: an ordinary address gets its mail', () async {
      expect((await ask('awa@b.test.example')).status, HttpStatus.accepted);
      expect(mail.to, ['awa@b.test.example']);
      expect(await budget.used(EmailClass.cold), 1);
    });
  });

  group('POST /auth/email/otp/verify', () {
    test('the fixed code: a session, and the profile in the answer', () async {
      final r = await enter(' Revue.Client@MyWeli.test ', kTestDemoCode);
      expect(r.status, HttpStatus.ok);
      final user = r.body['user'] as Map<String, dynamic>;
      expect(
        (user['id'], user['name'], user['phoneNumber'], user['avatarUrl']),
        (kDemoClientId, kDemoClientName, kDemoClientPhone, null),
      );
      final access =
          (r.body['tokens'] as Map<String, dynamic>)['accessToken'] as String;
      expect(tokens.verifyAccessToken(access)?.subject, kDemoClientId);
    });

    test('another code, the repository’s own included, is the ordinary '
        'refusal', () async {
      final made = (await ask(kDemoClientEmail)).body['devCode'] as String;
      for (final code in [made, '271828']) {
        final r = await enter(kDemoClientEmail, code);
        expect((r.status, r.body['error']), (400, 'otp_invalid'));
      }
    });

    test('an ordinary address: the fixed code is a wrong code, its own signs '
        'in', () async {
      const awa = 'awa@b.test.example';
      final code = (await ask(awa)).body['devCode'] as String;
      expect((await enter(awa, kTestDemoCode)).body['error'], 'otp_invalid');
      expect((await enter(awa, code)).status, HttpStatus.ok);
    });
  });

  group('the address is never changed, nor taken', () {
    const other = 'mine@b.test.example';

    Future<String> someone() async =>
        (await w.salons.client(phone: '+2250700000101')).id;

    test('the review account: 403, and nothing sent', () async {
      await w.signIn();
      final asked = await call(
        '/me/email/otp/request',
        change_request.onRequest,
        {'email': other},
        as: kDemoClientId,
      );
      expect(asked.status, HttpStatus.forbidden);
      expect(asked.body, {'error': 'demo_account_locked'});
      final code = (await w.users.requestEmailOtp(other)).devCode!;
      final proven = await call(
        '/me/email/otp/verify',
        change_verify.onRequest,
        {'email': other, 'code': code, 'currentCode': kTestDemoCode},
        as: kDemoClientId,
      );
      expect(proven.status, HttpStatus.forbidden);
      expect(proven.body, {'error': 'demo_account_locked'});
      expect(mail.to, isEmpty);
      expect((await w.users.userById(kDemoClientId))!.email, kDemoClientEmail);
    });

    test('anyone else asking for it: 403, and the reviewer still signs '
        'in', () async {
      final awa = await someone();
      for (var i = 0; i < 6; i++) {
        final r = await call(
          '/me/email/otp/request',
          change_request.onRequest,
          {'email': 'Revue.Client@myweli.test'},
          as: awa,
        );
        expect((r.status, r.body['error']), (403, 'demo_account_locked'));
      }
      final r = await call('/me/email/otp/verify', change_verify.onRequest, {
        'email': kDemoClientEmail,
        'code': kTestDemoCode,
      }, as: awa);
      expect((r.status, r.body['error']), (403, 'demo_account_locked'));
      expect((await enter(kDemoClientEmail, kTestDemoCode)).status, 200);
    });

    test('the control: an ordinary account asks for another address', () async {
      final r = await call('/me/email/otp/request', change_request.onRequest, {
        'email': other,
      }, as: await someone());
      expect(r.status, HttpStatus.accepted);
      expect(mail.to, contains(other));
    });
  });

  group('POST /appointments/{id}/review', () {
    Future<({int status, Map<String, dynamic> body})> review(
      String id,
      String as,
    ) => call(
      '/appointments/$id/review',
      (c) => review_route.onRequest(c, id),
      {'rating': 1, 'text': 'Nul'},
      as: as,
    );

    test('refused, on a visit the salon closed: no review, no rating; an '
        'ordinary client’s is published', () async {
      await w.signIn();
      final awa = await w.salons.client(phone: '+2250700000101');
      await w.salons.booking(
        'demo',
        userId: kDemoClientId,
        status: 'completed',
      );
      await w.salons.booking('hers', userId: awa.id, status: 'completed');

      final r = await review('demo', kDemoClientId);
      expect(r.status, HttpStatus.forbidden);
      expect(r.body, {'error': 'demo_account_locked'});
      expect(await reviews.reviewByAppointment('demo'), isNull);

      expect((await review('hers', awa.id)).status, HttpStatus.created);
    });
  });

  test('the contract says the 403 on the three routes', () {
    final api = OpenApiShape();
    for (final path in [
      '/me/email/otp/request',
      '/me/email/otp/verify',
      '/appointments/{id}/review',
    ]) {
      final responses = api.operation(path, 'post')['responses'] as Map;
      expect(
        '${responses['403']}',
        contains('demo_account_locked'),
        reason: path,
      );
    }
  });
}
