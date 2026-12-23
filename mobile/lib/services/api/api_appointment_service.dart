import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/utils/booking_error_cta.dart';
import '../../core/utils/deposit_refusal.dart';
import '../../core/utils/salon_id.dart';
import '../../models/api_response.dart';
import '../../models/appointment.dart';
import '../../models/session.dart';
import '../interfaces/appointment_service_interface.dart';
import '../interfaces/session_store.dart';
import 'api_errors.dart';
import 'idempotent_write.dart';
import 'refreshing_http_client.dart';

/// Compresses [source] (a local file path) to JPEG bytes. Injected so the
/// deposit-screenshot upload is testable without the native compressor.
typedef ImageCompressor = Future<Uint8List?> Function(String source);

/// Real HTTP implementation of [AppointmentServiceInterface] (backend B-appt).
///
/// Authenticated calls go through [RefreshingHttpClient], which reads the access
/// token from the persisted [Session] (written by the auth service on login)
/// and **silently refreshes** it on a 401 — so a booking mid-session never
/// fails just because the short-lived access token expired. The server is the
/// authority on price **and availability** — booking/reschedule can come back
/// `slot_unavailable`, surfaced as a clear French message. `/availability` is
/// public (browsing before sign-in). Wired in by DI when
/// `AppConfig.useApiBackend` is true; the app is otherwise on the mock.
class ApiAppointmentService implements AppointmentServiceInterface {
  ApiAppointmentService({
    required this._client,
    String? baseUrl,
    SessionStore? sessionStore,
    ImageCompressor? compressor,
  }) : _baseUrl = baseUrl ?? AppConfig.apiBaseUrl,
       _sessionStore = sessionStore ?? InMemorySessionStore(),
       _compress = compressor ?? _defaultCompress;

  final http.Client _client;
  final String _baseUrl;
  final SessionStore _sessionStore;
  final ImageCompressor _compress;

  static Future<Uint8List?> _defaultCompress(String source) =>
      FlutterImageCompress.compressWithFile(
        source,
        minWidth: 1600,
        minHeight: 1600,
        quality: 80,
        format: CompressFormat.jpeg,
      );

  late final RefreshingHttpClient _authed = RefreshingHttpClient(
    client: _client,
    baseUrl: _baseUrl,
    store: _sessionStore,
  );

  @override
  Future<ApiResponse<Appointment>> bookAppointment({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? artistId,
    String? notes,
    double depositAmount = 0,
    String? depositScreenshotUrl,
    String? idempotencyKey,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Connectez-vous pour réserver');
    }
    // Note: depositAmount is computed server-side from the provider's policy.
    // Under its key, a lost answer is asked again once: the server replays
    // the booking (docs/design/write-idempotency.md §4).
    final res = await sendIdempotent(
      _authed,
      (token, key) => _client.post(
        _uri('/appointments'),
        headers: {..._authHeaders(token), ...key},
        body: jsonEncode({
          'providerId': providerId,
          'serviceIds': serviceIds,
          'appointmentDateTime': appointmentDateTime.toUtc().toIso8601String(),
          'artistId': ?artistId,
          'notes': ?notes,
          'depositScreenshotUrl': ?depositScreenshotUrl,
        }),
      ),
      key: idempotencyKey,
    );
    // Nothing answered, even asked again (owner Q4): « Réessayer » is safe —
    // it sends the same key, and the server replays what it did.
    if (res == null) return networkError();
    if (res.statusCode != 201) return _refused(res);
    return ApiResponse.success(Appointment.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<String>> uploadDepositScreenshot({
    required String source,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Connectez-vous pour réserver');
    }
    final Uint8List? bytes;
    try {
      bytes = await _compress(source);
    } catch (_) {
      return ApiResponse.error('Image invalide');
    }
    if (bytes == null || bytes.isEmpty) {
      return ApiResponse.error('Image invalide');
    }

    // 1. Presign a private, single-use upload to the deposit bucket.
    final signRes = await _authed.send(
      (token) => _client.post(
        _uri('/uploads/sign'),
        headers: _authHeaders(token),
        body: jsonEncode({'contentType': 'image/jpeg', 'purpose': 'deposit'}),
      ),
    );
    if (signRes == null) return networkError();
    if (signRes.statusCode != 200) return _refused(signRes);
    // The deposit sheet calls this directly: an unreadable ticket is
    // `unreadable`, never a throw (docs/design/app-failure-messages.md §2.1).
    final read = readOrUnreadable(
      signRes,
      (json) => json! as Map<String, dynamic>,
    );
    if (!read.success) return unreadable();
    final ticket = read.data!;

    // 2. PUT the bytes straight to storage (the presign is the auth — no
    //    bearer here). Cloudflare R2 does not implement presigned POST and
    //    answers one with 501 NotImplemented, so this is a PUT of the raw
    //    body. The signature covers `headers` — sending a different
    //    content-type than the one signed is a 403 from storage, so send
    //    exactly these and nothing else.
    //    docs/design/backend-r2-presigned-put.md.
    final http.Response uploaded;
    try {
      uploaded = await _client.put(
        Uri.parse(ticket['uploadUrl'] as String),
        headers: (ticket['headers'] as Map).map(
          (k, v) => MapEntry(k as String, v as String),
        ),
        body: bytes,
      );
    } catch (_) {
      return ApiResponse.error('Échec de l’envoi. Réessayez.');
    }
    if (uploaded.statusCode < 200 || uploaded.statusCode >= 300) {
      return ApiResponse.error('Échec de l’envoi. Réessayez.');
    }
    // Only the opaque private key is kept; bytes never went through our API.
    return ApiResponse.success(ticket['key'] as String);
  }

  @override
  Future<ApiResponse<Appointment>> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/appointments/$appointmentId/deposit'),
        headers: _authHeaders(token),
        body: jsonEncode({'screenshotKey': screenshotKey}),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Appointment.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<String>> depositScreenshotUrl({
    required String appointmentId,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.get(
        _uri('/appointments/$appointmentId/deposit-screenshot'),
        headers: _authHeaders(token),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    // Read by the booking detail directly: unreadable, never a throw.
    return readOrUnreadable(
      res,
      (json) => (json! as Map<String, dynamic>)['url']! as String,
    );
  }

  @override
  Future<ApiResponse<List<Appointment>>> getUserAppointments({
    AppointmentStatus? status,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final uri = _uri(
      '/appointments',
    ).replace(queryParameters: {if (status != null) 'status': status.name});
    final res = await _authed.send(
      (token) => _client.get(uri, headers: _authHeaders(token)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    final items = (_decode(res.body)['items'] as List)
        .map((e) => Appointment.fromJson(e as Map<String, dynamic>))
        .toList();
    return ApiResponse.success(items);
  }

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) =>
          _client.get(_uri('/appointments/$id'), headers: _authHeaders(token)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Appointment.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<void>> cancelAppointment(String id) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/appointments/$id/cancel'),
        headers: _authHeaders(token),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(null, message: 'Rendez-vous annulé');
  }

  @override
  Future<ApiResponse<Appointment>> rescheduleAppointment({
    required String id,
    required DateTime newDateTime,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/appointments/$id/reschedule'),
        headers: _authHeaders(token),
        body: jsonEncode({
          'newDateTime': newDateTime.toUtc().toIso8601String(),
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Appointment.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<List<DateTime>>> getAvailableTimeSlots({
    required SalonId providerId,
    required DateTime date,
    List<String>? serviceIds,
    String? artistId,
    int? durationMinutes,
  }) async {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final uri = _uri('/availability').replace(
      queryParameters: {
        'providerId': providerId,
        'date': dateStr,
        if (serviceIds != null && serviceIds.isNotEmpty)
          'serviceIds': serviceIds.join(','),
        if (durationMinutes != null) 'durationMinutes': '$durationMinutes',
        // Capacity model (K1): the chosen artist's own calendar governs.
        'artistId': ?artistId,
      },
    );
    final res = await _send(() => _client.get(uri)); // public
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    final slots = (_decode(res.body)['slots'] as List)
        .map((s) => DateTime.parse(s as String))
        .toList();
    return ApiResponse.success(slots);
  }

  // ---- helpers --------------------------------------------------------------

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _authHeaders(String token) => {
    'content-type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  Future<http.Response?> _send(Future<http.Response> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _decode(String body) =>
      jsonDecode(body) as Map<String, dynamic>;

  /// A refusal, worded: this service's codes keep their sentences, anything
  /// else is the generic one (docs/design/app-failure-messages.md §2.1).
  ApiResponse<T> _refused<T>(http.Response res) =>
      errorFromResponse(res, messageFor: _messageFor);

  /// The codes with words of their own; anything else is the generic sentence
  /// (`errorFromResponse`).
  String? _messageFor(String? code) {
    switch (code) {
      case 'slot_unavailable':
        return 'Ce créneau n’est plus disponible. Choisissez un autre horaire.';
      case 'not_found':
        return 'Rendez-vous introuvable.';
      case 'forbidden':
        return 'Action non autorisée.';
      case 'invalid_state':
        return 'Cette action n’est plus possible.';
      // A deposit proof sent once the booking's time has come
      // (docs/design/deposit-proof-late-or-not-due.md). The window closes on
      // it; these are its words wherever else the refusal is read.
      case kDepositTimePassedCode:
        return kDepositRefusedForGood[kDepositTimePassedCode];
      case 'unauthorized':
        return 'Veuillez vous reconnecter.';
      case 'invalid_input':
        return 'Informations de réservation invalides.';
      // Row 82. Two states, two sentences, and the tense carries the whole
      // distinction: « pas encore » has never been live, « ne … plus » was
      // stopped. Neither offers a retry — §12 carves the retry control out for
      // exactly the refusals retrying cannot fix.
      case 'provider_not_published':
        return 'Ce salon n’accepte pas encore de réservations en ligne.';
      case 'provider_suspended':
        return 'Ce salon ne prend plus de rendez-vous sur MyWeli.';
      // Decision C: `/availability` answers this for a salon it will no longer
      // serve, indistinguishably from an unknown id (T51's no-oracle rule —
      // the browse route is the one that answers to anyone). It used to fall
      // to « Une erreur est survenue. ».
      case 'provider_not_found':
        return kSalonUnavailableMessage;
      // A14d shipped these two on web and never here, so a window breach read
      // « Une erreur est survenue. » on the phone and named its reason in the
      // browser. Same wording as `web/lib/booking/window.ts` — one voice.
      case 'beyond_horizon':
        return 'Ce salon n’accepte pas encore les réservations à cette date.';
      case 'too_soon':
        return 'Ce salon demande plus de délai avant un rendez-vous. '
            'Choisissez une date plus tardive.';
      default:
        return null;
    }
  }
}
