import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/secure_session_store.dart';

/// The browser's storage as `flutter_secure_storage_web` 2.1.1 works it: a
/// write encrypts first and lands later ([land]); an erasure and a read act at
/// once. docs/design/backend-session-end.md §17.
class _WebStorage extends Mock implements FlutterSecureStorage {
  String? value;
  final _encrypting = <Completer<void>>[];
  bool failNextWrite = false;

  /// Ends the encryption of every write asked so far.
  Future<void> land() async {
    while (_encrypting.isNotEmpty) {
      _encrypting.removeAt(0).complete();
      await pumpEventQueue();
    }
  }

  void stub() {
    when(
      () => write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      if (failNextWrite) {
        failNextWrite = false;
        throw StateError('quota');
      }
      final encrypted = Completer<void>();
      _encrypting.add(encrypted);
      await encrypted.future;
      value = call.namedArguments[#value] as String?;
    });
    when(() => read(key: any(named: 'key'))).thenAnswer((_) async => value);
    when(
      () => delete(key: any(named: 'key')),
    ).thenAnswer((_) async => value = null);
  }
}

void main() {
  var n = 0;
  late String key;
  late _WebStorage storage;
  setUp(() {
    key = 'session_${n++}'; // the order is kept per key, for the process
    storage = _WebStorage()..stub();
  });

  SecureSessionStore store({bool inOrder = true}) =>
      SecureSessionStore(storage: storage, key: key, inOrder: inOrder);

  test('an erasure asked while a write is out comes after it', () async {
    final saved = store().save('renewed');
    // Another service's instance, over the same session.
    final cleared = store().clear();
    await pumpEventQueue();

    await storage.land();
    await Future.wait([saved, cleared]);

    expect(storage.value, isNull);
  });

  test(
    'CONTROL: left to the plugin, the write lands last and undoes it',
    () async {
      final saved = store(inOrder: false).save('renewed');
      final cleared = store(inOrder: false).clear();
      await storage.land();
      await Future.wait([saved, cleared]);

      expect(storage.value, 'renewed');
    },
  );

  test('a read waits for the write before it', () async {
    final saved = store().save('renewed');
    final read = store().read();
    await pumpEventQueue();
    await storage.land();
    await saved;

    expect(await read, 'renewed');
  });

  test('a write that failed holds nothing back', () async {
    storage.failNextWrite = true;
    await expectLater(store().save('x'), throwsStateError);

    storage.value = 'old';
    await store().clear();

    expect(storage.value, isNull);
  });

  test('another session does not wait', () async {
    unawaited(store().save('renewed')); // its encryption never ends
    final other = SecureSessionStore(
      storage: storage,
      key: '${key}_other',
      inOrder: true,
    );
    storage.value = 'theirs';

    expect(await other.read(), 'theirs');
  });

  test('a sign-out during a renewal: the session does not come back', () async {
    storage.value = jsonEncode({'token': 'a1', 'refreshToken': 'r1'});
    final c = MockClient((req) async {
      if (req.url.path == '/admin/auth/refresh') {
        return http.Response(
          jsonEncode({'accessToken': 'a2', 'refreshToken': 'r2'}),
          200,
        );
      }
      return http.Response('', req.url.path.endsWith('logout') ? 204 : 401);
    });
    final client = RefreshingHttpClient(
      client: c,
      baseUrl: 'http://x',
      store: store(),
      refreshPath: '/admin/auth/refresh',
    );
    final read = client.send(
      (t) =>
          c.get(Uri.parse('http://x/admin/kyc'), headers: {'Authorization': t}),
    );
    await pumpEventQueue();
    expect(storage._encrypting, hasLength(1), reason: 'the pair, being saved');

    final out = client.signOut('/admin/auth/logout');
    await pumpEventQueue();
    await storage.land();
    await Future.wait([read, out]);

    expect(storage.value, isNull);
  });

  // A test runs on the Dart VM, where `kIsWeb` is false: what the console gets
  // is read from the source.
  test('in order on the web, by default, for every store', () {
    final src = File(
      'lib/services/secure_session_store.dart',
    ).readAsStringSync();
    expect(src, contains('this._inOrder = kIsWeb,'));
    final overrides = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('inOrder:'))
        .map((f) => f.path);
    expect(overrides, isEmpty);
  });
}
