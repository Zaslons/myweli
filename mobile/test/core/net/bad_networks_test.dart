import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:myweli/core/net/network_limits.dart';

/// The bad networks of docs/design/network-time-limits.md §2.4, on a real
/// connection to a real server, with the limits shortened. No `testWidgets`
/// here: its binding replaces `HttpClient`.
///
/// **The server must not hold back its pieces** (`bufferOutput = false`): the
/// first version of the probe did, and an answer that moved looked stalled.
void main() {
  const limits = NetworkLimits(
    start: Duration(milliseconds: 600),
    silence: Duration(milliseconds: 600),
    maySave: false,
  );
  const step = Duration(milliseconds: 250);

  late HttpServer server;
  late IOClient client;

  /// Completes when the phone's side of a request nobody answers is closed.
  late Completer<void> hungUp;

  setUp(() async {
    hungUp = Completer<void>();
    client = IOClient();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((q) async {
      q.response.bufferOutput = false;
      try {
        switch (q.uri.path) {
          case '/never':
            // Taken off the server's hands, so that the closed line is seen.
            final socket = await q.response.detachSocket(writeHeaders: false);
            socket.listen(
              (_) {},
              onError: (_) {},
              onDone: () {
                if (!hungUp.isCompleted) hungUp.complete();
                socket.destroy();
              },
            );
            return;
          case '/stall':
            q.response.contentLength = 1000;
            q.response.add(List.filled(100, 65));
            await q.response.flush();
            return; // and never the rest
          case '/moves':
            q.response.contentLength = 60;
            for (var i = 0; i < 6; i++) {
              q.response.add(List.filled(10, 65));
              await q.response.flush();
              await Future<void>.delayed(step);
            }
          case '/slow':
            await Future<void>.delayed(step);
            q.response.write('fine');
        }
        await q.response.close();
      } catch (_) {}
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  Future<(String, Duration)> ask(http.Client through, String path) async {
    final watch = Stopwatch()..start();
    String outcome;
    try {
      final res = await sendWithinLimits(
        Future.value(through),
        http.Request('GET', Uri.parse('http://127.0.0.1:${server.port}$path')),
        limits: limits,
      );
      outcome = '${(await res.stream.toBytes()).length} bytes';
    } on NoAnswerException {
      outcome = 'gave up';
    }
    return (outcome, watch.elapsed);
  }

  // Generous above, for a busy machine: what matters is that it ends.
  final soon = lessThan(const Duration(seconds: 5));

  test('no connection possible: gives up', () async {
    final (outcome, took) = await ask(_Connecting(), '/slow');
    expect(outcome, 'gave up');
    expect(took, soon);
  });

  test('connected, never an answer: gives up, and hangs up', () async {
    final (outcome, took) = await ask(client, '/never');
    expect(outcome, 'gave up');
    expect(took, soon);
    await hungUp.future.timeout(const Duration(seconds: 5));
  });

  test('an answer that stops halfway: gives up', () async {
    final (outcome, took) = await ask(client, '/stall');
    expect(outcome, 'gave up');
    expect(took, soon);
  });

  test('slow, within the limit: answered', () async {
    expect((await ask(client, '/slow')).$1, '4 bytes');
  });

  test('CONTROL: slower than both limits together, but moving: '
      'never cut', () async {
    final (outcome, took) = await ask(client, '/moves');
    expect(outcome, '60 bytes');
    expect(took, greaterThan(limits.start + limits.silence));
  });
}

/// A phone whose connection never opens. The library's « abort » is only
/// looked at once it has (`IOClient.send`), so this ignores it, as it does.
class _Connecting extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      Completer<http.StreamedResponse>().future;
}
