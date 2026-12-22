import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/constants/salon_validation_copy.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/salon_time.dart';
import '../../core/utils/team_error_messages.dart';
import '../../models/api_response.dart';
import '../../models/appointment.dart';
import '../../models/availability.dart';
import '../../models/before_after_pair.dart';
import '../../models/journal_day.dart';
import '../../models/payment.dart';
import '../../models/pro_membership.dart';
import '../../models/provider.dart';
import '../../models/provider_session.dart';
import '../../models/revenue_analytics.dart';
import '../../models/review.dart';
import '../../models/review_summary.dart';
import '../../models/salon_membership_info.dart';
import '../../models/salon_validation.dart';
import '../../models/service.dart';
import '../interfaces/pro_service_interface.dart';
import '../interfaces/session_store.dart';
import 'api_errors.dart';
import 'idempotent_write.dart';
import 'refreshing_http_client.dart';

/// Real HTTP implementation of [ProServiceInterface] for the slices the backend
/// supports today — now the **entire** `ProServiceInterface`: the **provider
/// appointment surface** (list + accept / reject / complete / no-show +
/// **manual booking** + **reschedule**), the **catalogue** (services CRUD +
/// enable/disable, availability read/replace), the **dashboard** stats, the
/// **earnings** ledger, the **gallery** URL list, and the **deposit policy**.
/// Designs: docs/design/pro-catalogue-app-wiring.md,
/// provider-dashboard-stats.md, pro-manual-booking.md, provider-earnings.md,
/// pro-reschedule.md, pro-gallery.md, pro-deposit-policy.md.
///
/// Authenticated calls go through [RefreshingHttpClient] pointed at the
/// **provider** session (its own secure key) and `/auth/provider/refresh`, so a
/// pro acting after the ~15-min access token expires is silently
/// re-authenticated instead of bounced to sign-in. Appointment lists are scoped
/// by the token; `/providers/{id}/…` endpoints take the salon id as an argument
/// (or — for the serviceId-only edits — read it from the session), with
/// ownership re-checked server-side.
///
/// Every method now hits the backend (no mock fallback). Wired in by DI only
/// when `AppConfig.useApiBackend` is true.
class ApiProService implements ProServiceInterface {
  ApiProService({
    required this._client,
    String? baseUrl,
    SessionStore? providerSessionStore,
  }) : _baseUrl = baseUrl ?? AppConfig.apiBaseUrl,
       _providerSessionStore = providerSessionStore ?? InMemorySessionStore() {
    _authed = RefreshingHttpClient(
      client: _client,
      baseUrl: _baseUrl,
      store: _providerSessionStore,
      refreshPath: '/auth/provider/refresh',
    );
  }

  final http.Client _client;
  final String _baseUrl;
  final SessionStore _providerSessionStore;
  late final RefreshingHttpClient _authed;

  /// The salon id this account ACTS IN, read from the persisted provider
  /// session by the same rule as ProAuthProvider.activeSalonId (the R6
  /// selection, else the account's own salon, else the membership's).
  /// Used for the `serviceId`-only edit/delete/active paths. Null if not
  /// signed in or no salon is known (docs/design/services-acting-salon.md).
  Future<String?> _providerId() async => (await _session())?.actingSalonId;

  /// R6 multi-salons: the persisted salon SELECTION (null = default). The
  /// session-resolved endpoints append it as `?salonId=`; the server
  /// revalidates the membership per request (T55).
  Future<String?> _selectedSalonId() async =>
      (await _session())?.selectedSalonId;

  Future<ProviderSession?> _session() async {
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      return ProviderSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Appends the R6 salon selection to a session-resolved path.
  Future<Uri> _salonScopedUri(String path) async {
    final selected = await _selectedSalonId();
    final uri = _uri(path);
    if (selected == null || selected.isEmpty) return uri;
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'salonId': selected},
    );
  }

  // ---- Appointments (real backend) -----------------------------------------

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final selected = await _selectedSalonId();
    final uri = _uri('/appointments').replace(
      queryParameters: {
        if (status != null) 'status': status.name,
        // R6: the token still scopes; the selection picks WHICH salon.
        if (selected != null && selected.isNotEmpty) 'salonId': selected,
      },
    );
    final res = await _authed.send(
      (token) => _client.get(uri, headers: _bearer(token)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    var items = (_decode(res.body)['items'] as List)
        .map((e) => Appointment.fromJson(e as Map<String, dynamic>))
        .toList();
    // The backend has no date-range filter yet; honour it client-side.
    if (startDate != null) {
      items = items
          .where((a) => !a.appointmentDate.isBefore(startDate))
          .toList();
    }
    if (endDate != null) {
      items = items.where((a) => !a.appointmentDate.isAfter(endDate)).toList();
    }
    return ApiResponse.success(items);
  }

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // The open salon only narrows here: another one's booking is a 403.
    final uri = await _salonScopedUri(
      '/appointments/${Uri.encodeComponent(appointmentId)}',
    );
    final res = await _authed.send(
      (token) => _client.get(uri, headers: _bearer(token)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return readOrUnreadable(
      res,
      (json) => Appointment.fromJson(json as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId) =>
      _transition(appointmentId, 'accept', 'Rendez-vous confirmé');

  @override
  Future<ApiResponse<bool>> rejectAppointment(
    String appointmentId,
    String? reason,
  ) => _transition(appointmentId, 'reject', 'Rendez-vous refusé');

  @override
  Future<ApiResponse<bool>> markAppointmentComplete(String appointmentId) =>
      _transition(appointmentId, 'complete', 'Rendez-vous terminé');

  @override
  Future<ApiResponse<bool>> markNoShow(String appointmentId) =>
      _transition(appointmentId, 'no-show', 'Client absent enregistré');

  @override
  Future<ApiResponse<bool>> markArrived(String appointmentId) =>
      _transition(appointmentId, 'arrive', 'Client arrivé');

  @override
  Future<ApiResponse<void>> deleteProviderAccount() async {
    final since = _authed.serial;
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.delete(_uri('/me/provider'), headers: _bearer(t)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 204) return _refused(res);
    // Its sessions went with the account: the sign-out that follows has
    // nothing left to tell the server.
    await _authed.forget(since: since);
    return ApiResponse.success(null, message: 'Compte supprimé');
  }

  @override
  Future<ApiResponse<void>> reportSalonReview(
    String reviewId, {
    String? reason,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final selected = await _selectedSalonId();
    final text = reason?.trim() ?? '';
    final res = await _authed.send(
      (t) => _client.post(
        _uri(
          '/me/provider/reviews/${Uri.encodeComponent(reviewId)}/report',
        ).replace(
          queryParameters: {
            if (selected != null && selected.isNotEmpty) 'salonId': selected,
          },
        ),
        headers: {..._bearer(t), 'Content-Type': 'application/json'},
        body: jsonEncode(text.isEmpty ? <String, dynamic>{} : {'reason': text}),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(null);
  }

  @override
  Future<ApiResponse<MyReviews>> getMyReviews({
    int page = 1,
    int pageSize = 50,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // No providerId: the salon comes from the token, honouring the R6
    // persisted selection on the way — the same shape as `getMyProvider`.
    final selected = await _selectedSalonId();
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/me/provider/reviews').replace(
          queryParameters: {
            'page': '$page',
            'pageSize': '$pageSize',
            if (selected != null && selected.isNotEmpty) 'salonId': selected,
          },
        ),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    final body = _decode(res.body);
    final items = (body['items'] as List? ?? const [])
        .map((e) => Review.fromJson(e as Map<String, dynamic>))
        .toList();
    final summary = body['summary'];
    return ApiResponse.success(
      MyReviews(
        items: items,
        total: (body['total'] as num? ?? items.length).toInt(),
        summary: summary is Map<String, dynamic>
            ? ReviewSummary.fromJson(summary)
            : null,
      ),
    );
  }

  @override
  Future<ApiResponse<Provider>> updateSalonProfile(
    SalonId providerId,
    Map<String, dynamic> changes,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.patch(
        _uri('/providers/$providerId'),
        headers: {..._bearer(token), 'Content-Type': 'application/json'},
        body: jsonEncode(changes),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(
      Provider.fromJson(_decode(res.body)),
      message: 'Profil enregistré',
    );
  }

  @override
  Future<ApiResponse<PublishOutcome>> publishSalon(SalonId providerId) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/providers/$providerId/publish'),
        headers: _bearer(token),
      ),
    );
    if (res == null) return networkError();
    // B0.18 (salon-go-live-approval §3.1): 200 is live, 202 a request.
    // Before, every status but 200 was a refusal, and a 202 read « Une
    // erreur est survenue. Réessayez. » for a request the server had
    // recorded (§3.1, Q8).
    if (res.statusCode == 200) {
      return ApiResponse.success(
        const PublishOutcome.live(),
        message: 'Votre salon est en ligne',
      );
    }
    if (res.statusCode == 202) {
      return ApiResponse.success(_requested(res.body));
    }
    if (res.statusCode == 409) {
      Object? body;
      try {
        body = jsonDecode(res.body);
      } catch (_) {
        /* keep the generic message */
      }
      final json = body is Map<String, dynamic>
          ? body
          : const <String, dynamic>{};
      // The code first: a final refusal carries no `missing`, and read as
      // the gate it said « Complétez les étapes requises… » to a salon
      // MyWeli refused for good (decision 136 item 2 — the screen then
      // re-reads and shows the refusal's reason).
      if (json['error'] == 'validation_refused_final') {
        return ApiResponse.error(
          SalonValidationCopy.refusedFinalMessage,
          code: 'validation_refused_final',
        );
      }
      // The gate's `missing` keys — `offer` gets its own code: an EXPIRED
      // offer, or a validated salon back to `draft` with no live offer. The
      // sentence states that and points nowhere (App Store 3.1.1 —
      // docs/design/pro-companion-path.md §2.2). The screen carries the same
      // sentence and falls back to this one elsewhere.
      final missing = json['missing'];
      if (missing is List && missing.contains('offer')) {
        return ApiResponse.error(
          publishOfferInactiveMessage,
          code: 'offer_required',
        );
      }
      return ApiResponse.error(
        'Complétez les étapes requises avant la mise en ligne.',
        code: 'incomplete',
      );
    }
    return _refused(res);
  }

  /// A 202's body, `{ validation: SalonValidation | null }`. One the app
  /// cannot read is still a request the server recorded:
  /// [PublishOutcome.requestedUnread], never a failure.
  PublishOutcome _requested(String raw) {
    Object? body;
    try {
      body = jsonDecode(raw);
    } catch (_) {
      return const PublishOutcome.requestedUnread();
    }
    if (body is! Map<String, dynamic>) {
      return const PublishOutcome.requestedUnread();
    }
    if (!body.containsKey('validation')) {
      return const PublishOutcome.requestedUnread();
    }
    final v = body['validation'];
    if (v == null) return const PublishOutcome.requested(null);
    if (v is! Map) return const PublishOutcome.requestedUnread();
    return PublishOutcome.requested(
      SalonValidation.fromJson(v.cast<String, dynamic>()),
    );
  }

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final day = salonDayKey(date);
    final res = await _authed.send(
      (token) => _client.get(
        _uri(
          '/providers/$providerId/journal',
        ).replace(queryParameters: {'date': day}),
        headers: _bearer(token),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(JournalDay.fromJson(_decode(res.body)));
  }

  /// POSTs a pro lifecycle transition; the backend enforces provider-role +
  /// salon ownership + the state machine.
  Future<ApiResponse<bool>> _transition(
    String id,
    String action,
    String okMessage,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/appointments/$id/$action'),
        headers: _bearer(token),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(true, message: okMessage);
  }

  @override
  Future<ApiResponse<String>> depositScreenshotUrl(String appointmentId) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (token) => _client.get(
        _uri('/appointments/$appointmentId/deposit-screenshot'),
        headers: _bearer(token),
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

  // ---- Not yet backed by an endpoint → delegate to the mock ----------------

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // An explicit [salonId] (the switch probe) wins over the persisted
    // selection; absent both → the server default.
    final selected = salonId ?? await _selectedSalonId();
    final uri = selected == null || selected.isEmpty
        ? _uri('/me/provider')
        : _uri('/me/provider').replace(queryParameters: {'salonId': selected});
    final res = await _authed.send(
      (t) => _client.get(uri, headers: _bearer(t)),
    );
    // No answer carries `network`, so the salon switch can tell it from a
    // refusal (docs/design/web-pro-no-connection-copy.md §5). Only here: the
    // other calls' callers read their codes, and none expects this one.
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    // Read by a screen directly (the salon preview) as well as by the
    // session: an unreadable answer is `unreadable`, never a throw
    // (docs/design/app-failure-messages.md §2.1).
    return readOrUnreadable(res, (json) {
      final body = json! as Map<String, dynamic>;
      final salonMap = body['provider'] as Map<String, dynamic>;
      final membership = ProMembership.fromJson({
        ...body['membership'] as Map<String, dynamic>,
        // Folded in so ONE persisted blob shapes the app offline.
        'salonId': salonMap['id'],
        'salonName': salonMap['name'],
      });
      // B0.18's fourth key — absent on a server from before B0.18, which
      // keeps today's screens (decision 136 item 10).
      final validation = readSalonValidationKey(body);
      return MyProviderInfo(
        salon: Provider.fromJson(salonMap),
        membership: membership,
        validation: validation.validation,
        validationSent: validation.sent,
      );
    });
  }

  @override
  Future<ApiResponse<MySalonsResult>> getMySalons() async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(_uri('/me/salons'), headers: _bearer(t)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(MySalonsResult.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<DashboardStats>> getDashboardStats(
    SalonId providerId,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/dashboard'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(DashboardStats.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<bool>> rescheduleAppointment(
    String appointmentId,
    DateTime newDateTime,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // Role-aware on the backend: the provider token reschedules inside its
    // acting salon (R6: the selection scopes it; the lifecycle service
    // cross-checks the appointment). Deposit/balance carry over server-side.
    final rescheduleUri = await _salonScopedUri(
      '/appointments/$appointmentId/reschedule',
    );
    final res = await _authed.send(
      (t) => _client.post(
        rescheduleUri,
        headers: _bearer(t),
        body: jsonEncode({
          'newDateTime': newDateTime.toUtc().toIso8601String(),
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(true, message: 'Rendez-vous reporté');
  }

  @override
  Future<ApiResponse<Appointment>> createManualBooking({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? clientName,
    String? clientPhone,
    String? notes,
    String? artistId,
    bool sendSmsInvite = false,
    String? idempotencyKey,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // Under its key, a lost answer is asked again once — one booking, never
    // a 409 on the slot the salon just took (docs/design/write-idempotency.md).
    final res = await sendIdempotent(
      _authed,
      (t, key) => _client.post(
        _uri('/providers/$providerId/appointments'),
        headers: {..._bearer(t), ...key},
        body: jsonEncode({
          'serviceIds': serviceIds,
          'appointmentDateTime': appointmentDateTime.toUtc().toIso8601String(),
          'clientName': ?clientName,
          'clientPhone': ?clientPhone,
          'notes': ?notes,
          'artistId': ?artistId,
          // Honoured by the notifications backend (deferred); ignored for now.
          'sendSmsInvite': sendSmsInvite,
        }),
      ),
      key: idempotencyKey,
    );
    if (res == null) return networkError();
    if (res.statusCode != 201) return _refused(res);
    return ApiResponse.success(Appointment.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<List<Service>>> getProviderServices(
    SalonId providerId,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/services'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    final items = (_decode(res.body)['items'] as List)
        .map((e) => Service.fromJson(e as Map<String, dynamic>))
        .toList();
    return ApiResponse.success(items);
  }

  @override
  Future<ApiResponse<Service>> createService(
    SalonId providerId,
    Map<String, dynamic> serviceData, {
    String? idempotencyKey,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // Asked again without its key, it was added twice (docs/design/
    // network-time-limits.md §2.2, decision 386).
    final res = await sendIdempotent(
      _authed,
      (t, key) => _client.post(
        _uri('/providers/$providerId/services'),
        headers: {..._bearer(t), ...key},
        body: jsonEncode(serviceData),
      ),
      key: idempotencyKey,
    );
    if (res == null) return networkError();
    if (res.statusCode != 201) return _refused(res);
    return ApiResponse.success(Service.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<Service>> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  ) async {
    final pid = await _providerId();
    if (pid == null) return ApiResponse.error('Compte non lié à un salon');
    final res = await _authed.send(
      (t) => _client.patch(
        _uri('/providers/$pid/services/$serviceId'),
        headers: _bearer(t),
        body: jsonEncode(serviceData),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Service.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<bool>> deleteService(String serviceId) async {
    final pid = await _providerId();
    if (pid == null) return ApiResponse.error('Compte non lié à un salon');
    final res = await _authed.send(
      (t) => _client.delete(
        _uri('/providers/$pid/services/$serviceId'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 204) return _refused(res);
    return ApiResponse.success(true, message: 'Service supprimé');
  }

  @override
  Future<ApiResponse<bool>> setServiceActive(
    String serviceId,
    bool active,
  ) async {
    final pid = await _providerId();
    if (pid == null) return ApiResponse.error('Compte non lié à un salon');
    final res = await _authed.send(
      (t) => _client.patch(
        _uri('/providers/$pid/services/$serviceId'),
        headers: _bearer(t),
        body: jsonEncode({'active': active}),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<List<String>>> getGalleryPhotos(SalonId providerId) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/gallery'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(_imageUrlsFrom(res.body));
  }

  @override
  Future<ApiResponse<List<String>>> updateGalleryPhotos(
    SalonId providerId,
    List<String> imageUrls,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.put(
        _uri('/providers/$providerId/gallery'),
        headers: _bearer(t),
        body: jsonEncode({'imageUrls': imageUrls}),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(
      _imageUrlsFrom(res.body),
      message: 'Galerie mise à jour',
    );
  }

  List<String> _imageUrlsFrom(String body) =>
      ((_decode(body)['imageUrls'] as List?) ?? const [])
          .map((e) => e as String)
          .toList();

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> getBeforeAfters(
    SalonId providerId,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/before-after'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(_beforeAftersFrom(res.body));
  }

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> updateBeforeAfters(
    SalonId providerId,
    List<BeforeAfterPair> pairs,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.put(
        _uri('/providers/$providerId/before-after'),
        headers: _bearer(t),
        body: jsonEncode({
          'beforeAfters': pairs.map((p) => p.toJson()).toList(),
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(
      _beforeAftersFrom(res.body),
      message: 'Avant / Après mis à jour',
    );
  }

  List<BeforeAfterPair> _beforeAftersFrom(String body) =>
      ((_decode(body)['beforeAfters'] as List?) ?? const [])
          .map((e) => BeforeAfterPair.fromJson(e as Map<String, dynamic>))
          .toList();

  @override
  Future<ApiResponse<Availability>> getProviderAvailability(
    SalonId providerId,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/availability'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Availability.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<Availability>> updateAvailability(
    SalonId providerId,
    Availability availability,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.put(
        _uri('/providers/$providerId/availability'),
        headers: _bearer(t),
        body: jsonEncode(availability.toJson()),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(Availability.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<EarningsData>> getEarnings(
    SalonId providerId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final uri = _uri('/providers/$providerId/earnings').replace(
      queryParameters: {
        if (startDate != null) 'startDate': startDate.toUtc().toIso8601String(),
        if (endDate != null) 'endDate': endDate.toUtc().toIso8601String(),
      },
    );
    final res = await _authed.send(
      (t) => _client.get(uri, headers: _bearer(t)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    // Read by the « Revenus » screen and the export: a body without its
    // parts is `unreadable`, never a throw nor « nothing earned » (B7.8).
    return readOrUnreadable(
      res,
      (json) => EarningsData.fromJson(json! as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiResponse<RevenueAnalytics>> getRevenueAnalytics(
    SalonId providerId,
    RevenueQuery query,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final uri = _uri(
      '/providers/$providerId/analytics/revenue',
    ).replace(queryParameters: query.toQueryParameters());
    final res = await _authed.send(
      (t) => _client.get(uri, headers: _bearer(t)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    // A body without its parts is `unreadable` — never a screen of zeros.
    return readOrUnreadable(
      res,
      (json) => RevenueAnalytics.fromJson(json! as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiResponse<RevenueLedgerPage>> getRevenueLedger(
    SalonId providerId,
    RevenueQuery query, {
    RevenueLedgerStatus status = RevenueLedgerStatus.completed,
    int page = 1,
    int pageSize = 20,
    DateTime? asOf,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    // The ledger has no comparison (the contract's parameter list, §7.2):
    // the route would validate one and then ignore it, so it is left out.
    final params = query.toQueryParameters()..remove('compare');
    final uri = _uri('/providers/$providerId/analytics/revenue/appointments')
        .replace(
          queryParameters: {
            ...params,
            'status': status.name,
            'page': '$page',
            'pageSize': '$pageSize',
            if (asOf != null) 'asOf': asOf.toUtc().toIso8601String(),
          },
        );
    final res = await _authed.send(
      (t) => _client.get(uri, headers: _bearer(t)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return readOrUnreadable(
      res,
      (json) => RevenueLedgerPage.fromJson(json! as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiResponse<DepositPolicy>> getDepositPolicy(
    SalonId providerId,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.get(
        _uri('/providers/$providerId/deposit-policy'),
        headers: _bearer(t),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(DepositPolicy.fromJson(_decode(res.body)));
  }

  @override
  Future<ApiResponse<DepositPolicy>> updateDepositPolicy(
    SalonId providerId, {
    required bool depositRequired,
    required double depositPercentage,
    required int cancellationWindowHours,
    String? mobileMoneyOperator,
    String? mobileMoneyNumber,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Non connecté');
    }
    final res = await _authed.send(
      (t) => _client.put(
        _uri('/providers/$providerId/deposit-policy'),
        headers: _bearer(t),
        body: jsonEncode({
          'depositRequired': depositRequired,
          'depositPercentage': depositPercentage,
          'cancellationWindowHours': cancellationWindowHours,
          'mobileMoneyOperator': mobileMoneyOperator,
          'mobileMoneyNumber': mobileMoneyNumber,
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(
      DepositPolicy.fromJson(_decode(res.body)),
      message: 'Politique d’acompte enregistrée',
    );
  }

  // ---- helpers --------------------------------------------------------------

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _bearer(String token) => {
    'content-type': 'application/json',
    'Authorization': 'Bearer $token',
  };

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
      case 'forbidden':
        return 'Action non autorisée pour ce salon.';
      case 'not_a_member':
        return 'Votre accès à ce salon a été retiré.';
      case 'not_found':
        return 'Introuvable.';
      case 'invalid_input':
        return 'Informations invalides.';
      case 'invalid_state':
        return 'Cette action n’est plus possible.';
      case 'unauthorized':
        return 'Veuillez vous reconnecter.';
      // Row 82's pro sentence. Deliberately NOT the client's: an owner whose
      // salon was stopped is not shopping for another one, and the « intacts »
      // clause is the reassurance `pro_subscription_screen.dart` established.
      // A draft salon never reaches here — Decision A lets it book its own
      // calendar.
      case 'provider_suspended':
        return salonSuspendedMessage;
      // Not row 82, shipped with it: this is the most likely manual-booking
      // refusal and it read « Une erreur est survenue. », while
      // `pro_manual_booking_screen.dart` commented that the refusal « here is a
      // slot conflict ». The comment was right and the copy was not.
      case 'slot_unavailable':
        return 'Ce créneau est déjà pris. Choisissez un autre horaire.';
      // Same French as the web's conflictMessage — parity. Defence in depth:
      // the field converts to E.164 before sending, so reaching this means a
      // bypass, and « Une erreur est survenue » would hide which field.
      case 'invalid_phone':
        return 'Numéro invalide (format international, ex. +2250700000000).';
      // « Ajouter un salon » (403 `reseau_required` / 409 `salon_limit` —
      // POST /me/salons, the web's alone since App Store 3.1.1) and the demo
      // account's lock (publish): the team table's
      // neutral sentences, so the mock and the API can never drift. They read
      // « Une erreur est survenue. » before — and the old mock copy pointed
      // the salon to an upgrade (docs/design/pro-companion-path.md §2.2).
      case 'reseau_required':
      case 'salon_limit':
      case 'demo_account_locked':
        return teamErrorMessage(code);
      default:
        return null;
    }
  }
}
