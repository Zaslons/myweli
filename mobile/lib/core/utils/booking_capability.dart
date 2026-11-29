import '../../models/service.dart';

/// Whether [artistId] can be booked for the services [serviceIds] name, among
/// [services] — the capability rule, ONE rule on three sides: this, the
/// website's `artistCanDoServices` (`web/lib/booking/state.ts`) and the
/// server's (`backend/lib/src/slot_service.dart`). Taken out of the booking
/// hub, where it was private, so the salon page asks the same question
/// (docs/design/salon-team-and-reviews.md §2.2, §2.4, §5).
///
/// - nothing selected → capable;
/// - a selection holding any unrestricted service (no `artistIds`) → capable.
///   This is the rule's recorded leniency (§13): one « tous » service accepts
///   any specialist for the whole booking, as the server does;
/// - otherwise the specialist must be listed on every selected service.
bool artistCanDoServices(
  List<Service> services,
  String artistId,
  Iterable<String> serviceIds,
) {
  final ids = serviceIds.toSet();
  final selected = services.where((s) => ids.contains(s.id)).toList();
  if (selected.isEmpty) return true;
  if (selected.any((s) => s.artistIds.isEmpty)) return true;
  return selected.every((s) => s.artistIds.contains(artistId));
}

/// Whether [artistId] does at least one of [services] on its own — what a
/// team row's « Réserver » needs (§2.2): a person who does no active service
/// would lead to a hub where nothing can be ticked.
bool artistDoesAnyService(List<Service> services, String artistId) =>
    services.any((s) => artistCanDoServices(services, artistId, [s.id]));
