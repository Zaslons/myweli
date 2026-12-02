import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/services/interfaces/push_notification_service_interface.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('registerIfGranted registers only when permission is granted', () async {
    final granted = MockDeviceRegistrationService();
    await PushRegistration(
      push: MockPushNotificationService(initial: PushPermissionStatus.granted),
      devices: granted,
    ).registerIfGranted();
    expect(granted.registeredTokens, contains('mock-fcm-token'));

    final undetermined = MockDeviceRegistrationService();
    await PushRegistration(
      push: MockPushNotificationService(),
      devices: undetermined,
    ).registerIfGranted();
    expect(undetermined.registeredTokens, isEmpty);
  });

  test(
    'after first booking: accept → prompt, grant, register; asked once',
    () async {
      final devices = MockDeviceRegistrationService();
      final coord = PushRegistration(
        push: MockPushNotificationService(),
        devices: devices,
      );
      var prompts = 0;
      await coord.maybePromptOnce(() async {
        prompts++;
        return true;
      });
      expect(prompts, 1);
      expect(devices.registeredTokens, contains('mock-fcm-token'));

      // A second booking must not prompt again.
      await coord.maybePromptOnce(() async {
        prompts++;
        return true;
      });
      expect(prompts, 1);
    },
  );

  test(
    'after first booking: decline → asked set, not registered (no nag)',
    () async {
      final devices = MockDeviceRegistrationService();
      final coord = PushRegistration(
        push: MockPushNotificationService(),
        devices: devices,
      );
      var prompts = 0;
      await coord.maybePromptOnce(() async {
        prompts++;
        return false;
      });
      expect(prompts, 1);
      expect(devices.registeredTokens, isEmpty);

      await coord.maybePromptOnce(() async {
        prompts++;
        return false;
      });
      expect(prompts, 1); // not asked again
    },
  );

  test('already granted → registers without showing the rationale', () async {
    final devices = MockDeviceRegistrationService();
    var prompts = 0;
    await PushRegistration(
      push: MockPushNotificationService(initial: PushPermissionStatus.granted),
      devices: devices,
    ).maybePromptOnce(() async {
      prompts++;
      return true;
    });
    expect(prompts, 0);
    expect(devices.registeredTokens, contains('mock-fcm-token'));
  });

  test('denied → no prompt, no register', () async {
    final devices = MockDeviceRegistrationService();
    var prompts = 0;
    await PushRegistration(
      push: MockPushNotificationService(initial: PushPermissionStatus.denied),
      devices: devices,
    ).maybePromptOnce(() async {
      prompts++;
      return true;
    });
    expect(prompts, 0);
    expect(devices.registeredTokens, isEmpty);
  });

  test('unregister removes the token', () async {
    final devices = MockDeviceRegistrationService();
    final coord = PushRegistration(
      push: MockPushNotificationService(initial: PushPermissionStatus.granted),
      devices: devices,
    );
    await coord.registerIfGranted();
    expect(devices.registeredTokens, isNotEmpty);
    await coord.unregister();
    expect(devices.registeredTokens, isEmpty);
  });

  // A sign-out runs this first: before it had a bound, a network that
  // answered nothing kept « Déconnexion » waiting (backend-session-end.md
  // §16). `testWidgets` for its clock: nothing is drawn.
  testWidgets('unregister gives up after five seconds, without a word', (
    tester,
  ) async {
    final coord = PushRegistration(
      push: MockPushNotificationService(initial: PushPermissionStatus.granted),
      devices: _NoAnswerDevices(),
    );
    var done = false;
    unawaited(coord.unregister().then((_) => done = true));

    await tester.pump(kUnregisterTimeout - const Duration(milliseconds: 1));
    expect(done, isFalse);
    await tester.pump(const Duration(milliseconds: 1));

    expect(kUnregisterTimeout, const Duration(seconds: 5));
    expect(done, isTrue);
  });

  // Given up but not stopped, it went on once its token came: `unregister`
  // reads who is signed in THEN, and withdrew the next person's phone.
  testWidgets('given up while its token was awaited, it withdraws nobody', (
    tester,
  ) async {
    final devices = _CountingDevices();
    final push = _SlowTokenPush();
    final coord = PushRegistration(push: push, devices: devices);
    final out = coord.unregister();
    await tester.pump(kUnregisterTimeout);
    await out;

    push.token.complete('late-token');
    await tester.pump();

    expect(devices.unregistered, isEmpty);
  });

  testWidgets('CONTROL: a token that comes in time is withdrawn', (
    tester,
  ) async {
    final devices = _CountingDevices();
    final push = _SlowTokenPush();
    final out = PushRegistration(push: push, devices: devices).unregister();
    push.token.complete('token');
    await tester.pump(const Duration(seconds: 1));
    await out;

    expect(devices.unregistered, ['token']);
  });

  test('token refresh re-registers when granted', () async {
    final devices = MockDeviceRegistrationService();
    final push = MockPushNotificationService(
      initial: PushPermissionStatus.granted,
    );
    PushRegistration(push: push, devices: devices);
    push.emitRefresh('rotated-token');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(devices.registeredTokens, contains('rotated-token'));
  });
}

class _NoAnswerDevices extends MockDeviceRegistrationService {
  @override
  Future<ApiResponse<bool>> unregister(String token) =>
      Completer<ApiResponse<bool>>().future;
}

class _SlowTokenPush extends MockPushNotificationService {
  _SlowTokenPush() : super(initial: PushPermissionStatus.granted);
  final token = Completer<String?>();

  @override
  Future<String?> getToken() => token.future;
}

class _CountingDevices extends MockDeviceRegistrationService {
  final List<String> unregistered = [];

  @override
  Future<ApiResponse<bool>> unregister(String token) async {
    unregistered.add(token);
    return ApiResponse.success(true);
  }
}
