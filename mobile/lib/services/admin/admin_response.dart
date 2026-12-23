import '../../core/constants/failure_messages.dart';
import '../../models/api_response.dart';

/// An admin call's answer, typed — [ApiResponse] plus what an error body of
/// the salon-validation routes carries (B0.18 —
/// docs/design/salon-go-live-approval.md §4.3):
///
/// - [missing]: the go-live gate's keys of a 409 `incomplete` (`photos`,
///   `availability`, …, and `offer` for an offer that is no longer live) —
///   [ApiResponse] has no slot for them, and the sentence alone cannot tell
///   the bar which steps to name;
/// - [routeMissing]: the server has no such route — it predates B0.18 (§9.2:
///   the console goes live before the backend). A typed outcome, never the
///   generic « Une erreur est survenue. »;
/// - [details]: the whole body of a client route's refusal, for what sits
///   beside its code (docs/design/admin-clients-page-erase.md §5.2);
/// - [isUnanswered]: a write nothing confirmed and nothing refused.
class AdminResponse<T> extends ApiResponse<T> {
  AdminResponse._({
    required super.success,
    super.data,
    super.error,
    super.code,
    List<String> missing = const [],
    Map<String, dynamic> details = const {},
  }) : missing = List.unmodifiable(missing),
       details = Map.unmodifiable(details);

  factory AdminResponse.ok(T data) =>
      AdminResponse._(success: true, data: data);

  factory AdminResponse.failure(
    String error, {
    String? code,
    List<String> missing = const [],
    Map<String, dynamic> details = const {},
  }) => AdminResponse._(
    success: false,
    error: error,
    code: code,
    missing: missing,
    details: details,
  );

  /// The request left, and nothing says whether it was done.
  factory AdminResponse.unanswered() =>
      AdminResponse.failure(kMaybeSavedMessage, code: kUnansweredCode);

  /// The gate's keys of a 409 `incomplete`; empty otherwise.
  final List<String> missing;

  /// The raw body of a client route's refusal (`bookings`, `total`,
  /// `disputes`, `disputeId`); empty otherwise.
  final Map<String, dynamic> details;

  /// The route is absent — a server from before B0.18.
  bool get routeMissing => code == kRouteMissingCode;

  /// The write may have been done. A caller tests this, never the sentence.
  bool get isUnanswered => code == kUnansweredCode;
}

/// The code of [AdminResponse.unanswered]. Not a server code.
const kUnansweredCode = 'unanswered';

/// The code an admin call answers when the server has no such route. Not a
/// server code: the server before B0.18 answers an unknown route with
/// dart_frog's plain-text 404 (`Route not found`), which carries no `error`.
const kRouteMissingCode = 'route_missing';
