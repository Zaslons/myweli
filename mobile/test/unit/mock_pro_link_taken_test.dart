import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/models/pro_sign_up_fields.dart';
import 'package:myweli/models/provider_sign_up_result.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';

/// The mock keeps B16.4's refusal as the server does (docs/design/
/// auth-store-twins.md §5.6): its linked-elsewhere identity is refused on
/// Google and on Apple, each with its own sentence; the Android sign-up stops
/// at its check; and the way in the sentence names — the e-mail code — signs
/// the account in, because an account stands behind the address.
void main() {
  const fields = ProSignUpFields(
    businessName: 'Salon Awa',
    businessType: BusinessType.nailSalon,
    phoneNumber: '+2250707010101',
    address: 'Rue des Jardins, Cocody',
  );
  const x = MockAuthService.mockProLinkedElsewhereEmail;

  late MockAuthService mock;
  setUp(() async {
    mock = MockAuthService()
      ..proGoogleEmail = x
      ..proAppleEmail = x;
    await mock.logoutProvider();
  });

  test('Google: social_link_taken, the Google sentence', () async {
    final r = await mock.signInProviderWithGoogle();
    expect(r.signedIn, isFalse);
    expect(r.code, 'social_link_taken');
    expect(r.error, kGoogleLinkTakenMessage);
  });

  test('Apple: social_link_taken, the Apple sentence', () async {
    final r = await mock.signInProviderWithApple();
    expect(r.signedIn, isFalse);
    expect(r.code, 'social_link_taken');
    expect(r.error, kAppleLinkTakenMessage);
  });

  test('the Android sign-up with Google stops at its check', () async {
    final r = await mock.signUpProviderWithGoogle(fields);
    expect(r, isA<ProviderSignUpFailure>());
    final f = r as ProviderSignUpFailure;
    expect(f.code, 'social_link_taken');
    expect(f.message, kGoogleLinkTakenMessage);
    expect(f.stage, ProSignUpStage.check);
  });

  test('the e-mail code, the way in the sentence names, signs the account '
      'in', () async {
    await mock.requestProviderEmailOtp(x);
    final r = await mock.verifyProviderEmailOtp(x, MockAuthService.demoOtp);
    expect(r.signedIn, isTrue, reason: '${r.code}: ${r.error}');
    expect(r.provider!.email, x);
  });

  test('another address on Google is not refused (a control)', () async {
    mock.proGoogleEmail = MockAuthService.mockProGoogleEmail;
    final r = await mock.signInProviderWithGoogle();
    expect(r.code, isNot('social_link_taken'));
  });
}
