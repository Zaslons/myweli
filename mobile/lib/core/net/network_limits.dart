import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// How long the app waits for the network, for every request it makes
// (docs/design/network-time-limits.md §3). Free of any platform code, like
// `net_settings.dart`: the one caller is `AppHttpTransport`'s shared client.

/// The header a creating save carries, so that the server replays its first
/// answer instead of doing the save twice (docs/design/write-idempotency.md).
const String kIdempotencyKeyHeader = 'Idempotency-Key';

/// A read. The slowest one of a week in production took 0.55 s, so nearly all
/// of this is left to the network (spec §2.5).
const Duration kReadLimit = Duration(seconds: 15);

/// A save under an [kIdempotencyKeyHeader]: the app asks again once by itself,
/// so the person waits twice this at most.
const Duration kKeyedSaveLimit = Duration(seconds: 15);

/// Any other save, a sign-in, a code: longer, because giving up on one leaves
/// a doubt that giving up on a read does not.
const Duration kSaveLimit = Duration(seconds: 30);

/// One try at renewing the session. Two of them must end inside the 30 s
/// during which the server still takes the same token
/// (`kRefreshReuseGrace`, `backend/lib/src/auth/auth_repository.dart`).
const Duration kRefreshLimit = Duration(seconds: 10);

/// The longest silence once an answer has started. A slow answer that keeps
/// coming is never cut.
const Duration kSilenceLimit = Duration(seconds: 15);

/// How long a phone may take to open a connection (`dart:io` only; Cronet and
/// the browser have their own). Past it nothing was sent, so « Pas de
/// connexion » is the whole truth.
const Duration kConnectLimit = Duration(seconds: 15);

/// The slowest line a photo is still expected to cross: about 320 kbit/s.
/// A save's limit grows by one second for each of these it carries.
const int kUploadBytesPerSecond = 40 * 1024;

/// Asking for a code, and signing in with one, with Google or with Apple: the
/// longer limit, but nothing a person could go and check afterwards — the
/// next try is simply the next try.
final RegExp _signsIn = RegExp(
  r'(/otp/request|/auth/(provider/)?(google|apple|login|(email/)?otp/verify))$',
);

/// The two limits of one request, and what giving up on it means.
@immutable
class NetworkLimits {
  const NetworkLimits({
    required this.start,
    required this.silence,
    required this.maySave,
  });

  /// Reads everything it needs from [request] itself — its method, its path,
  /// its key and its size — so that no service has a limit to remember.
  factory NetworkLimits.forRequest(http.BaseRequest request) {
    final path = request.url.path;
    if (path.endsWith('/auth/refresh') ||
        path.endsWith('/auth/provider/refresh')) {
      return const NetworkLimits(
        start: kRefreshLimit,
        silence: kRefreshLimit,
        maySave: false,
      );
    }
    final reads =
        request.method == 'GET' ||
        request.method == 'HEAD' ||
        // Asks for the right to send a photo, and changes nothing.
        path.endsWith('/uploads/sign') ||
        // The console's two searches, whose address must not be in a web
        // address.
        path.endsWith('/provider-accounts/lookup') ||
        path.endsWith('/admin/users/lookup');
    if (reads) {
      return const NetworkLimits(
        start: kReadLimit,
        silence: kSilenceLimit,
        maySave: false,
      );
    }
    if (request.headers.containsKey(kIdempotencyKeyHeader)) {
      return const NetworkLimits(
        start: kKeyedSaveLimit,
        silence: kSilenceLimit,
        maySave: true,
      );
    }
    final bytes = request.contentLength ?? 0;
    return NetworkLimits(
      start:
          kSaveLimit +
          Duration(seconds: (bytes / kUploadBytesPerSecond).round()),
      silence: kSilenceLimit,
      maySave: !_signsIn.hasMatch(path),
    );
  }

  /// Until the answer starts: connecting, sending the body, the server's work.
  final Duration start;

  /// Between two pieces of the answer.
  final Duration silence;

  /// Whether the server may have done something the app never heard about.
  final bool maySave;
}

/// The app gave up waiting: [NetworkLimits.start] or [NetworkLimits.silence]
/// was reached. Every other failure of the network keeps its own exception.
class NoAnswerException extends http.ClientException {
  /// Without the address: an exception ends up in reports.
  NoAnswerException({required this.maySave}) : super('No answer in time');

  /// See [NetworkLimits.maySave]. `RefreshingHttpClient` turns it into the
  /// sentence that says the save may be there.
  final bool maySave;
}

/// Sends [request] through [client], and gives up at its limits.
///
/// Neither half is enough alone (spec §2.4, measured): the library's abort
/// does nothing while the connection is being opened, and a limit on the start
/// alone waits for ever on an answer that stops halfway. So the wait is raced
/// AND the request aborted, and the body has its own limit.
Future<http.StreamedResponse> sendWithinLimits(
  Future<http.Client> client,
  http.BaseRequest request, {
  NetworkLimits? limits,
}) async {
  final bound = limits ?? NetworkLimits.forRequest(request);
  final stop = Completer<void>();
  NoAnswerException giveUp() {
    if (!stop.isCompleted) stop.complete();
    return NoAnswerException(maySave: bound.maySave);
  }

  final sent = _abortable(request, stop.future);
  final answer = await client
      .then((c) => c.send(sent))
      .timeout(bound.start, onTimeout: () => throw giveUp());
  return http.StreamedResponse(
    answer.stream.timeout(
      bound.silence,
      onTimeout: (sink) => sink
        ..addError(giveUp())
        ..close(),
    ),
    answer.statusCode,
    contentLength: answer.contentLength,
    request: answer.request,
    headers: answer.headers,
    isRedirect: answer.isRedirect,
    persistentConnection: answer.persistentConnection,
    reasonPhrase: answer.reasonPhrase,
  );
}

/// [request] again, stopped by [stop] — and still by its own trigger when it
/// has one: the map stops the tiles it has scrolled past.
http.BaseRequest _abortable(http.BaseRequest request, Future<void> stop) {
  final own = request is http.Abortable ? request.abortTrigger : null;
  final trigger = own == null ? stop : Future.any([own, stop]);
  final http.BaseRequest copy;
  if (request is http.Request) {
    copy = http.AbortableRequest(
      request.method,
      request.url,
      abortTrigger: trigger,
    )..bodyBytes = request.bodyBytes;
  } else {
    final streamed = http.AbortableStreamedRequest(
      request.method,
      request.url,
      abortTrigger: trigger,
    )..contentLength = request.contentLength;
    request.finalize().listen(
      streamed.sink.add,
      onError: streamed.sink.addError,
      onDone: streamed.sink.close,
      cancelOnError: true,
    );
    copy = streamed;
  }
  return copy
    ..headers.addAll(request.headers)
    ..followRedirects = request.followRedirects
    ..maxRedirects = request.maxRedirects
    ..persistentConnection = request.persistentConnection;
}
