import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the app asks the phone to open, in order (« launch tel:+225… »), and
/// what the phone answers — url_launcher's own channel, so a button is judged on
/// what leaves the app.
///
/// [opens] false: nothing on the phone can open it (a tablet with no dialler, no
/// WhatsApp and no browser). `canLaunch` is recorded too, so a button that asks
/// first is seen (docs/design/pro-app-batch7.md §2.11).
List<String> stubUrlLauncher({bool opens = true}) {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final asked = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    asked.add('${call.method} ${(call.arguments as Map)['url']}');
    return opens;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return asked;
}
