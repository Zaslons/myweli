import 'dart:io';

import 'package:myweli_backend/src/security/origin_front_door.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Every operation under `/auth/`, `/admin/auth/` and `/me/email/` documents
/// a 429.
///
/// The per-IP limit of the origin front door (10 per minute per address,
/// `docs/design/infra-cloudflare-front-door.md` §3) applies to the whole
/// prefix, so a 429 is now possible on every one of these paths — where before
/// only the four `otp/request` routes and two admin ones could refuse. A path
/// added tomorrow under either prefix inherits the limit by construction
/// (`isIpLimitedPath` is a prefix test), so it must inherit the documentation
/// too; this is what makes that a test failure rather than a contract drift.
///
/// **Selected by the limiter's own rule** (`isIpLimitedPath`) since F3: the
/// three logout paths sit under these prefixes but OUTSIDE the limit
/// (docs/design/backend-session-end.md §3.6, decision 311), and a copy of the
/// prefixes here would demand a 429 they can no longer answer.
void main() {
  final doc = loadYaml(File('../docs/api/openapi.yaml').readAsStringSync());
  final paths = (doc as YamlMap)['paths'] as YamlMap;

  final limited = [
    for (final k in paths.keys)
      if (isIpLimitedPath(k as String)) k,
  ];

  test('the three logout paths are in the contract, outside the limit, and '
      'document no 429', () {
    for (final path in kIpUnlimitedLogoutPaths) {
      final item = paths[path] as YamlMap?;
      expect(item, isNotNull, reason: path);
      final responses = (item!['post'] as YamlMap)['responses'] as YamlMap;
      expect(responses.keys.map((k) => k.toString()).toSet(), {
        '204',
        '400',
        '405',
      }, reason: path);
      expect(limited, isNot(contains(path)));
    }
  });

  test('the scope is the twenty paths the specs count', () {
    // 15 under /auth/, 3 under /admin/auth/ — spec §3, less the two Pro phone
    // sign-in paths removed by B8.5 (docs/design/product-questions-batch8.md
    // §2.5) — and 2 under /me/email/ (B16.3, account-email-change.md §3.1).
    // The limiter is a prefix test. A change here is not a failure, it is a
    // prompt to re-read the scope of the limiter.
    expect(limited, hasLength(20), reason: limited.join(', '));
  });

  for (final path in limited) {
    final item = paths[path] as YamlMap;
    for (final method in item.keys) {
      final op = item[method];
      if (op is! YamlMap || !op.containsKey('responses')) continue;
      test('$method $path documents 429', () {
        final responses = op['responses'] as YamlMap;
        expect(
          responses.keys.map((k) => k.toString()),
          contains('429'),
          reason:
              'the origin front door can answer 429 rate_limited on any '
              '/auth/*, /admin/auth/* or /me/email/* path; add '
              "'429': { \$ref: '#/components/responses/RateLimited' }",
        );
      });
    }
  }

  test('origin_required is documented once, in the shared Error schema', () {
    final error =
        ((doc['components'] as YamlMap)['schemas'] as YamlMap)['Error']
            as YamlMap;
    final description = error['description'] as String?;
    expect(description, isNotNull);
    expect(description, contains('origin_required'));
    expect(description, contains('/health'));
  });
}
