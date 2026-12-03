import 'package:flutter/foundation.dart';

import '../core/access/pro_access_guard.dart';
import '../core/access/pro_salon_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../models/appointment.dart';
import '../services/interfaces/pro_service_interface.dart';

/// Where the read of the booking stands.
enum ProBookingRead {
  /// Not asked yet, or on its way.
  loading,

  /// The server answered: [ProBookingProvider.booking] is its answer.
  done,

  /// It did not answer, or not usably: [ProBookingProvider.error] says which.
  failed,

  /// Not a booking of the open salon, or one that is not this member's.
  gone,
}

/// ONE booking, for « Détails » in MyWeli Pro
/// (docs/design/client-phone-for-salon.md §3.5).
///
/// The page used to read the salon's WHOLE list to show one row of it. A failed
/// read emptied that list, and the page then drew an invented booking,
/// « Client », « En attente », with « Accepter » and « Rejeter ». It also left
/// the « En attente » tab under it holding every booking. This reads the one
/// booking — the only read that carries the client's number — and keeps it to
/// itself.
///
/// **As long as its page, and no longer.** The screen makes it, tracks it and
/// disposes it: a client's number stays in no store of the app.
class ProBookingProvider extends ChangeNotifier implements HearsBookingChanges {
  /// [known] is the row the list or « Ma journée » already holds: the booking
  /// shows at once, and the read brings the number and what changed since.
  ProBookingProvider(this.appointmentId, {Appointment? known})
    : _booking = known;

  final String appointmentId;
  final ProServiceInterface _service = serviceLocator.proService;

  Appointment? _booking;
  Appointment? get booking => _booking;

  ProBookingRead _read = ProBookingRead.loading;
  ProBookingRead get read => _read;

  /// The failure, worded — set while [read] is [ProBookingRead.failed].
  String? _error;
  String? get error => _error;

  /// Moved by each read and by a salon change: an answer is applied only when
  /// nothing did meanwhile (docs/design/pro-account-scope.md §2.2).
  int _request = 0;
  bool _disposed = false;

  /// The changes heard while the read is out. The server accepted each one, and
  /// may have written the answer before it: they are laid over that answer, or
  /// « Client arrivé » would come back under the thumb that just pressed it.
  final List<BookingChange> _heard = [];

  /// True once the server's answer is the one shown; false when something came
  /// before it (another read, another salon, the page gone).
  Future<bool> load() async {
    final request = ++_request;
    _heard.clear();
    _waiting();
    try {
      final r = await _service.getAppointment(appointmentId);
      if (request != _request) return false;
      final booking = r.data;
      if (r.success && booking != null) {
        _booking = _heard.fold<Appointment>(booking, (b, c) => c.applyTo(b));
        _read = ProBookingRead.done;
      } else if (r.code == 'not_found' || r.code == 'forbidden') {
        // Shown a moment ago or not, it is no longer this person's to read.
        _booking = null;
        _read = ProBookingRead.gone;
        ProAccessGuard.report(r.code);
      } else {
        _error = r.error ?? kGenericErrorMessage;
        _read = ProBookingRead.failed;
        ProAccessGuard.report(r.code);
      }
    } catch (_) {
      if (request != _request) return false;
      _error = kGenericErrorMessage;
      _read = ProBookingRead.failed;
    }
    notifyListeners();
    return true;
  }

  /// The app is changing to this booking's own salon, and [load] follows: the
  /// page waits, rather than keep a « Réessayer » that can be pressed again.
  void changingSalon() {
    _request++;
    _waiting();
  }

  void _waiting() {
    _read = ProBookingRead.loading;
    _error = null;
    notifyListeners();
  }

  /// The salon could not be changed to this booking's own: nothing was asked.
  void failedBefore(String message) {
    _request++;
    _error = message;
    _read = ProBookingRead.failed;
    notifyListeners();
  }

  /// This booking changed — by this page's own buttons, or under it. Found by
  /// its id alone, which no two salons share: « Client arrivé » on a page
  /// opened from a notification is announced by a « Ma journée » that has not
  /// opened yet, and knows no salon.
  @override
  void bookingChanged(BookingChange change) {
    if (change.appointmentId != appointmentId) return;
    if (_read == ProBookingRead.loading) _heard.add(change);
    final booking = _booking;
    if (booking == null) return;
    _booking = change.applyTo(booking);
    notifyListeners();
  }

  /// Another salon, or another person, over this page: the booking is not
  /// theirs to read. When the page itself asked for the change (a notification
  /// about another salon), its [load] follows before a frame is drawn.
  @override
  void resetForSalonSwitch() {
    _request++;
    _booking = null;
    _error = null;
    _read = ProBookingRead.gone;
    notifyListeners();
  }

  /// [ProSalonScope] holds its stores weakly and may still reach one whose page
  /// is gone.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    _booking = null;
    super.dispose();
  }
}
