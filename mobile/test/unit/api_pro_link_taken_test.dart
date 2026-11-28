import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/models/pro_sign_up_fields.dart';
import 'package:myweli/models/provider_sign_up_result.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/services/api/api_auth_service.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// B16.4b (docs/design/auth-store-twins.md §5.6, decision 284): a Pro
/// account linked to ANOTHER Google account (Apple ID) refuses this one,
/// `409 social_link_taken`, and the app says which link it is and where the
/// way in is. The sentence names the button that was used — the code is the
/// same on both routes — on the sign-in and on the Android sign-up's check,
/// which then never registers.
void main() {
  // The spec's copy, letter for letter (§5.6).
  const google =
      'Votre compte MyWeli Pro est relié à un autre compte Google. '
      'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
  const apple =
      'Votre compte MyWeli Pro est relié à un autre identifiant Apple. '
      'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';

  const fields = ProSignUpFields(
    businessName: 'Salon Awa',
    businessType: BusinessType.nailSalon,
    phoneNumber: '+2250707010101',
    address: 'Rue des Jardins, Cocody',
  );

  /// A service whose server answers every call with [status] and [code];
  /// [paths] records the paths called.
  ApiAuthService refusing(int status, String code, List<String> paths) =>
      ApiAuthService(
        client: MockClient((req) async {
          paths.add(req.url.path);
          return http.Response(
            jsonEncode({'error': code}),
            status,
            headers: {'content-type': 'application/json'},
          );
        }),
        baseUrl: 'http://x',
        googleIdToken: () async => 'google-token-1',
        appleCredential: (_) async => const AuthorizationCredentialAppleID(
          userIdentifier: 'apple-user',
          givenName: null,
          familyName: null,
          authorizationCode: 'apple-code',
          email: null,
          identityToken: 'apple-identity-token',
          state: null,
        ),
      );

  test('the Pro Google sign-in: 409 social_link_taken says the account is '
      'linked to another Google account', () async {
    final paths = <String>[];
    final r = await refusing(
      409,
      'social_link_taken',
      paths,
    ).signInProviderWithGoogle();
    expect(r.signedIn, isFalse);
    expect(r.code, 'social_link_taken');
    expect(r.error, google, reason: 'the Google sentence, by the Google call');
    expect(paths, ['/auth/provider/google']);
  });

  test('the Pro Apple sign-in: the same refusal says Apple ID', () async {
    final paths = <String>[];
    final r = await refusing(
      409,
      'social_link_taken',
      paths,
    ).signInProviderWithApple();
    expect(r.signedIn, isFalse);
    expect(r.code, 'social_link_taken');
    expect(r.error, apple, reason: 'the Apple sentence, by the Apple call');
    expect(paths, ['/auth/provider/apple']);
  });

  test('the Android sign-up with Google: the check answers the refusal, the '
      'Google sentence is the form\'s, and register is never called', () async {
    final paths = <String>[];
    final r = await refusing(
      409,
      'social_link_taken',
      paths,
    ).signUpProviderWithGoogle(fields);
    expect(r, isA<ProviderSignUpFailure>());
    final failure = r as ProviderSignUpFailure;
    expect(failure.code, 'social_link_taken');
    expect(failure.message, google);
    expect(failure.stage, ProSignUpStage.check);
    expect(paths, [
      '/auth/provider/google',
    ], reason: 'the check stops there: never /auth/provider/register');
  });

  test('an unknown 409 on the Google sign-in keeps the generic sentence '
      '(a control: only social_link_taken gets the new one)', () async {
    final paths = <String>[];
    final r = await refusing(
      409,
      'something_else',
      paths,
    ).signInProviderWithGoogle();
    expect(r.error, kGenericErrorMessage);
  });
}
