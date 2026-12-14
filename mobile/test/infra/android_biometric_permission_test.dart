import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// docs/design/consumer-store-packet.md §10 F5 (decision 305): neither Android
/// app asks for the fingerprint permissions.
///
/// Google sign-in's library brings them into the merged manifest, so the source
/// manifest must REMOVE them; that nothing else brings a permission is read on
/// the built APK (`tool/verify_android_permissions.sh`, guarded by
/// backend/test/infra/android_permissions_test.dart).
///
/// The second half is what makes the removal safe. `flutter_secure_storage`
/// keeps the session, and it can lock it behind a fingerprint: with that mode on
/// and no permission, Android refuses the call and nobody could stay signed in.
/// It is off by default and turned on by `AndroidOptions`, which we never pass.
void main() {
  String source(String path) => File(
    path,
  ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  for (final permission in ['USE_BIOMETRIC', 'USE_FINGERPRINT']) {
    test('src/main/ removes $permission, for both apps', () {
      final manifest = source('android/app/src/main/AndroidManifest.xml');
      final named = RegExp(r'<uses-permission[^>]*>', dotAll: true)
          .allMatches(manifest)
          .map((m) => m.group(0)!)
          .where((e) => e.contains('"android.permission.$permission"'))
          .toList();
      expect(named, hasLength(1));
      expect(named.single, contains('tools:node="remove"'));
    });

    test('no other source set brings $permission back', () {
      final others = Directory('android/app/src')
          .listSync()
          .whereType<Directory>()
          .map((d) => File('${d.path}/AndroidManifest.xml'))
          .where((f) => f.existsSync() && !f.path.contains('/main/'))
          .toList();
      expect(others, isNotEmpty, reason: 'nothing was read');
      for (final f in others) {
        expect(source(f.path), isNot(contains(permission)), reason: f.path);
      }
    });
  }

  test('the session is never locked behind a fingerprint', () {
    final dart = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final usingStorage = <String>[];
    for (final f in dart) {
      final code = f.readAsStringSync().replaceAll(RegExp(r'//[^\n]*'), '');
      if (code.contains('FlutterSecureStorage(')) usingStorage.add(f.path);
      expect(
        code,
        isNot(matches(RegExp(r'AndroidOptions|aOptions|[Bb]iometric'))),
        reason:
            '${f.path}: a fingerprint needs USE_BIOMETRIC back in '
            'android/app/src/main/AndroidManifest.xml first',
      );
    }
    expect(usingStorage, [
      'lib/services/secure_session_store.dart',
    ], reason: 'the scan must see the storage it is about');
  });
}
