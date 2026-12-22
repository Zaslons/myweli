import 'dart:async';

import 'package:http/http.dart' as http;

// How long the server waits for the services outside it
// (docs/design/network-time-limits.md §3).
//
// **Whoever waits gives up last**: each of these is shorter than what the
// phone and the website wait for the server, so that a person never reads
// « no answer » about something still being done.
// `test/infra/outside_limits_test.dart` compares them with the phone's.

/// Google's and Apple's sign-in keys, Apple's token exchange. Reached: the
/// keys already held stay in use; without any, the sign-in is refused.
const Duration kSignInKeysLimit = Duration(seconds: 5);

/// An e-mail handed to the provider. Reached: a failed send.
const Duration kEmailLimit = Duration(seconds: 10);

/// One call to storage. Reached: the call failed.
const Duration kStorageCallLimit = Duration(seconds: 5);

/// All of one request's calls to storage together — a photo claimed is a
/// check, a copy and a delete. Under the 15 s the phone gives a booking that
/// carries a deposit screenshot. Reached: `storage_unavailable`.
const Duration kStorageRequestLimit = Duration(seconds: 10);

/// One person's push notification on all their devices, or one SMS or
/// WhatsApp message. Reached: counted as failed, and the next one is sent.
const Duration kSendLimit = Duration(seconds: 10);

/// How long an action waits for the website's rebuild to be ACCEPTED: Vercel
/// took 7.7 to 8.7 s, every time (spec §2.5). The call itself is not limited:
/// it is left to finish (`HttpSiteRebuildNotifier`).
const Duration kRebuildWait = Duration(seconds: 2);

/// An [http.Client] that gives up on a request after [limit], its whole answer
/// included, with a [TimeoutException] — which every caller already treats as
/// « the service did not answer ».
///
/// Raced AND aborted, as the app does (`mobile/lib/core/net/
/// network_limits.dart`): the library's abort does nothing while a connection
/// is being opened, and a race alone would leave the connection of a service
/// that never answers open for ever.
///
/// The answer is read whole before it is handed on: everything the server asks
/// of an outside service fits in memory (keys, a send's receipt, one page of a
/// listing). Not for downloading a file.
class LimitedClient extends http.BaseClient {
  LimitedClient(this.limit, {http.Client? inner})
    : _inner = inner ?? http.Client();

  final Duration limit;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final stop = Completer<void>();
    return _whole(request, stop.future).timeout(
      limit,
      onTimeout: () {
        stop.complete();
        // Without the address: a signed storage url and the rebuild hook are
        // secrets, and an exception ends up in a log line.
        throw TimeoutException('no answer in time', limit);
      },
    );
  }

  Future<http.StreamedResponse> _whole(
    http.BaseRequest request,
    Future<void> stop,
  ) async {
    final sent =
        http.AbortableRequest(request.method, request.url, abortTrigger: stop)
          ..headers.addAll(request.headers)
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects
          ..persistentConnection = request.persistentConnection
          ..bodyBytes = await request.finalize().toBytes();
    final answer = await _inner.send(sent);
    final body = await answer.stream.toBytes();
    return http.StreamedResponse(
      Stream.value(body),
      answer.statusCode,
      contentLength: answer.contentLength,
      request: request,
      headers: answer.headers,
      isRedirect: answer.isRedirect,
      persistentConnection: answer.persistentConnection,
      reasonPhrase: answer.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// What is left of [limit] for several calls that must ALL fit in it.
class SharedLimit {
  SharedLimit(this.limit);

  final Duration limit;
  final Stopwatch _clock = Stopwatch()..start();

  /// A call was given up on. A timer drops the fractions of a millisecond, so
  /// it can ring before the clock says so — and one more call would start.
  bool _over = false;

  Duration get left => _over ? Duration.zero : limit - _clock.elapsed;

  /// [call], given up when the time runs out — and not even started once it
  /// has. A call given up on may still finish behind our back.
  Future<T> run<T>(Future<T> Function() call) async {
    final left = this.left;
    if (left <= Duration.zero) {
      throw TimeoutException('no time left', limit);
    }
    return call().timeout(
      left,
      onTimeout: () {
        _over = true;
        throw TimeoutException('no answer in time', limit);
      },
    );
  }
}
