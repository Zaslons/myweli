import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/team_error_messages.dart';
import '../../models/api_response.dart';
import '../../models/review.dart';
import '../../models/review_page.dart';
import '../../models/review_summary.dart';
import '../interfaces/review_service_interface.dart';
import '../interfaces/session_store.dart';
import 'api_errors.dart';
import 'refreshing_http_client.dart';

/// Real HTTP implementation of [ReviewServiceInterface] (backend B-reviews).
/// `submitReview` reviews a **completed appointment** (`POST
/// /appointments/{id}/review`, consumer session + silent refresh) — only
/// rating/text/photos are sent; the server derives the rest from the
/// appointment. `getProviderReviews` reads the public paginated list.
/// Design: docs/design/consumer-reviews.md.
class ApiReviewService implements ReviewServiceInterface {
  ApiReviewService({
    required this._client,
    String? baseUrl,
    SessionStore? sessionStore,
  }) : _baseUrl = baseUrl ?? AppConfig.apiBaseUrl,
       _sessionStore = sessionStore ?? InMemorySessionStore();

  final http.Client _client;
  final String _baseUrl;
  final SessionStore _sessionStore;

  late final RefreshingHttpClient _authed = RefreshingHttpClient(
    client: _client,
    baseUrl: _baseUrl,
    store: _sessionStore,
  );

  @override
  Future<ApiResponse<Review>> submitReview(Review review) async {
    if (review.appointmentId.isEmpty) {
      return ApiResponse.error('Avis lié à aucun rendez-vous');
    }
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Connectez-vous pour publier un avis');
    }
    final res = await _authed.send(
      (t) => _client.post(
        _uri('/appointments/${review.appointmentId}/review'),
        headers: {
          'Authorization': 'Bearer $t',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'rating': review.rating,
          'text': review.text,
          'photoUrls': review.photoUrls,
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 201) {
      return errorFromResponse(
        res,
        // The stores' review account publishes none: it would be a false one, on
        // a real salon (docs/design/client-review-account.md §5.4).
        messageFor: (code) =>
            code == 'demo_account_locked' ? demoAccountLockedMessage : null,
      );
    }
    return ApiResponse.success(
      Review.fromJson(jsonDecode(res.body) as Map<String, dynamic>),
      message: 'Merci pour votre avis',
    );
  }

  /// The public, paged list (docs/design/salon-team-and-reviews.md §3).
  ///
  /// Three facts, three answers, as the salon list's (app-failure-messages.md
  /// §1.2): nothing answered → [networkError]; a refusal → [errorFromResponse]
  /// (a salon no longer public is `not_found`); an answer that does not read →
  /// [readOrUnreadable]. It used to call `get` bare, so a dead network threw,
  /// and it kept `items` alone, so nobody could tell whether more existed.
  /// `summary` is optional here: a server before A5-api sends none.
  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final uri = _uri(
      '/providers/$providerId/reviews',
    ).replace(queryParameters: {'page': '$page', 'pageSize': '$pageSize'});
    final http.Response res;
    try {
      res = await _client.get(uri); // public
    } catch (_) {
      return networkError();
    }
    if (res.statusCode != 200) return errorFromResponse(res);
    return readOrUnreadable(res, (json) {
      final body = json! as Map<String, dynamic>;
      final summary = body['summary'];
      return ReviewPage(
        items: (body['items']! as List)
            .map((e) => Review.fromJson(e as Map<String, dynamic>))
            .toList(),
        page: (body['page']! as num).toInt(),
        pageSize: (body['pageSize']! as num).toInt(),
        total: (body['total']! as num).toInt(),
        summary: summary is Map<String, dynamic>
            ? ReviewSummary.fromJson(summary)
            : null,
      );
    });
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');
  @override
  Future<ApiResponse<void>> reportReview(
    String reviewId, {
    String? reason,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Connectez-vous pour signaler un avis');
    }
    final res = await _authed.send(
      (t) => _client.post(
        _uri('/reviews/$reviewId/report'),
        headers: {
          'Authorization': 'Bearer $t',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
        }),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 200) return errorFromResponse(res);
    return ApiResponse.success(null, message: 'Avis signalé');
  }
}
