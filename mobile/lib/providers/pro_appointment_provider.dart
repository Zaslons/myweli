import 'package:flutter/foundation.dart';

import '../core/access/pro_access_guard.dart';
import '../core/access/pro_salon_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/salon_id.dart';
import '../core/utils/submission_key.dart';
import '../models/appointment.dart';
import '../services/interfaces/pro_service_interface.dart';

class ProAppointmentProvider extends ChangeNotifier
    implements HearsBookingChanges {
  final ProServiceInterface _proService = serviceLocator.proService;

  /// One Idempotency-Key per manual-booking submission
  /// (docs/design/write-idempotency.md §4).
  final SubmissionKey _manualBookingKey = SubmissionKey();

  List<Appointment> _appointments = [];
  bool _isLoading = false;
  String? _error;

  /// The machine code behind [_error] — row 82. `ProTeamProvider` does the
  /// same for the offer gates; without it a screen can render the sentence but
  /// not the action that goes with it.
  String? _errorCode;

  List<Appointment> get appointments => _appointments;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// The load's own failure: [error] is also every write's here, so a failed
  /// save would read as the list's load error (B9.8).
  String? get loadError => _loadError;
  String? _loadError;

  /// The list itself is on its way: [isLoading] is also every write's here.
  bool _listLoading = false;
  String? get errorCode => _errorCode;

  /// What [_appointments] was last asked for — « En attente » asks for one
  /// status, « Aujourd’hui » for one day, « À venir » for everything from now.
  ///
  /// Kept so that a booking created afterwards joins the list only when the
  /// list would have contained it. It used to be appended whatever the list
  /// was, and a « Confirmé » booking appeared under « En attente »
  /// (docs/design/pro-journal-shows-new-booking.md §2.6).
  AppointmentStatus? _loadedStatus;
  DateTime? _loadedFrom;
  DateTime? _loadedTo;

  /// The same test `getProviderAppointments` applies: both bounds inclusive.
  /// The salon of the loaded list — the announcement of a change names it
  /// when the row is not in the list.
  SalonId? _loadedProviderId;

  bool _belongsToLoadedList(Appointment a) {
    final status = _loadedStatus;
    final from = _loadedFrom;
    final to = _loadedTo;
    if (status != null && a.status != status) return false;
    if (from != null && a.appointmentDate.isBefore(from)) return false;
    if (to != null && a.appointmentDate.isAfter(to)) return false;
    return true;
  }

  Future<void> loadAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final scope = _scope;
    _loadedProviderId = providerId;
    _loadedStatus = status;
    _loadedFrom = startDate;
    _loadedTo = endDate;
    _listLoading = true;
    _isLoading = true;
    _error = null;
    _loadError = null;
    notifyListeners();

    try {
      final response = await _proService.getProviderAppointments(
        providerId,
        status: status,
        startDate: startDate,
        endDate: endDate,
      );
      if (scope != _scope) return;
      if (response.success && response.data != null) {
        _appointments = response.data!;
        _error = null;
      } else {
        _error = response.error ?? 'Erreur lors du chargement des rendez-vous';
        _loadError = _error;
        ProAccessGuard.report(response.code);
        _appointments = [];
      }
    } catch (e) {
      if (scope != _scope) return;
      _error = kGenericErrorMessage;
      _loadError = _error;
      _appointments = [];
    } finally {
      if (scope == _scope) {
        _listLoading = false;
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// [known]: the booking as the page that asks shows it. « Détails » opens
  /// without this list since it reads its one booking
  /// (docs/design/client-phone-for-salon.md §3.5), and the change must still
  /// name its salon to reach « Ma journée », « Accueil » and the client card.
  Future<bool> acceptAppointment(
    String appointmentId, {
    Appointment? known,
  }) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.acceptAppointment(appointmentId);
      if (scope != _scope) return response.success;
      if (response.success) {
        _error = null;
        _announce(appointmentId, BookingChangeKind.accepted, known);
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de l’acceptation';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> rejectAppointment(
    String appointmentId,
    String? reason, {
    Appointment? known,
  }) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.rejectAppointment(
        appointmentId,
        reason,
      );
      if (scope != _scope) return response.success;
      if (response.success) {
        _error = null;
        _announce(appointmentId, BookingChangeKind.rejected, known);
        return true;
      } else {
        _error = response.error ?? 'Erreur lors du rejet';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> markComplete(String appointmentId, {Appointment? known}) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.markAppointmentComplete(appointmentId);
      if (scope != _scope) return response.success;
      if (response.success) {
        _error = null;
        _announce(appointmentId, BookingChangeKind.completed, known);
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la mise à jour';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> markNoShow(String appointmentId, {Appointment? known}) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.markNoShow(appointmentId);
      if (scope != _scope) return response.success;
      if (response.success) {
        _error = null;
        _announce(appointmentId, BookingChangeKind.noShow, known);
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la mise à jour';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> reschedule(String appointmentId, DateTime newDateTime) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.rescheduleAppointment(
        appointmentId,
        newDateTime,
      );
      if (scope != _scope) return response.success;
      if (response.success) {
        final index = _appointments.indexWhere((a) => a.id == appointmentId);
        if (index != -1) {
          _appointments[index] = _appointments[index].copyWith(
            appointmentDate: newDateTime,
          );
        }
        _error = null;
        notifyListeners();
        return true;
      } else {
        _error = response.error ?? 'Erreur lors du report';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> createManualBooking({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? clientName,
    String? clientPhone,
    String? notes,
    String? artistId,
    bool sendSmsInvite = false,
  }) async {
    final scope = _scope;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final key = _manualBookingKey.forForm({
        'providerId': providerId,
        'serviceIds': serviceIds,
        'appointmentDateTime': appointmentDateTime.toUtc().toIso8601String(),
        'clientName': clientName,
        'clientPhone': clientPhone,
        'notes': notes,
        'artistId': artistId,
        'sendSmsInvite': sendSmsInvite,
      });
      final response = await _proService.createManualBooking(
        providerId: providerId,
        serviceIds: serviceIds,
        appointmentDateTime: appointmentDateTime,
        clientName: clientName,
        clientPhone: clientPhone,
        notes: notes,
        artistId: artistId,
        sendSmsInvite: sendSmsInvite,
        idempotencyKey: key,
      );
      if (scope != _scope) return response.success;
      if (response.success && response.data != null) {
        _manualBookingKey.settle();
        final created = response.data!;
        if (_belongsToLoadedList(created)) {
          _appointments = _withRow(_appointments, created);
        }
        _error = null;
        _errorCode = null;
        // The ONE announcement of « a booking was created »: « Ma journée »,
        // the home figures and the client card each keep their own copy of
        // the salon's bookings and are still on screen, or still cached, under
        // the form. Made here, before the form closes, so the day is already
        // right when the form slides away — and so that no opener of the form
        // has to remember whom to refresh
        // (docs/design/pro-journal-shows-new-booking.md §5).
        ProSalonScope.bookingCreated(created);
        return true;
      }
      _error = response.error ?? 'Erreur lors de la création';
      _errorCode = response.code;
      return false;
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// The detail's four writes, once the server accepted them: this list first,
  /// by the rule it follows for everyone else's changes ([bookingChanged] — an
  /// accepted booking leaves « En attente »), then « Ma journée », « Accueil »
  /// and the client card (docs/design/app-pro-home-journal-fresh.md §2.1). A
  /// booking made since the list loaded has no row there: [known] brings it.
  void _announce(
    String appointmentId,
    BookingChangeKind kind,
    Appointment? known,
  ) {
    final listed = _appointments
        .where((a) => a.id == appointmentId)
        .firstOrNull;
    final row = listed ?? known;
    final providerId = row?.providerId ?? _loadedProviderId;
    if (providerId == null) return;
    final change = BookingChange(
      appointmentId: appointmentId,
      providerId: providerId,
      kind: kind,
      clientPhone: row?.clientPhone,
    );
    if (listed == null && known != null) {
      bookingRead(change.applyTo(known));
    } else {
      bookingChanged(change);
    }
    ProSalonScope.bookingChanged(change, except: this);
  }

  /// « Détails » read this booking: the server's answer is newer than the row
  /// under the page. It takes that row's place, joins the list — a booking
  /// opened from its notification was made after the list loaded — or leaves
  /// it, exactly as the list's own read would have answered
  /// (docs/design/client-phone-for-salon.md §17.2). The page used to read the
  /// whole list for this, and the list it left behind had lost its filter.
  ///
  /// **Without the client's number**, which stays in no store of the app. A list
  /// that never loaded, failed, or is on its way keeps its own answer.
  void bookingRead(Appointment read) {
    if (!_holdsItsAnswer || read.providerId != _loadedProviderId) return;
    final rows = [..._appointments];
    final i = rows.indexWhere((a) => a.id == read.id);
    final was = i == -1 ? null : rows.removeAt(i);
    if (_belongsToLoadedList(read)) {
      final row = read.copyWith(clearClientContact: true);
      _appointments = was?.appointmentDate == row.appointmentDate
          ? (rows..insert(i, row))
          : _withRow(rows, row);
    } else {
      _appointments = rows;
    }
    notifyListeners();
  }

  /// [rows] and [row], in the order the server answers them: the latest first.
  static List<Appointment> _withRow(List<Appointment> rows, Appointment row) {
    final before = rows.indexWhere(
      (a) => a.appointmentDate.isBefore(row.appointmentDate),
    );
    return [...rows]..insert(before == -1 ? rows.length : before, row);
  }

  /// « Détails » was told there is no such booking for this person: its row was
  /// an old one.
  void bookingGone(String appointmentId) {
    if (!_appointments.any((a) => a.id == appointmentId)) return;
    _appointments = [
      for (final a in _appointments)
        if (a.id != appointmentId) a,
    ];
    notifyListeners();
  }

  bool get _holdsItsAnswer =>
      _loadedProviderId != null && !_listLoading && _loadError == null;

  /// A change made here or elsewhere (« Ma journée »): the row follows, with no
  /// reload. A row its new status takes out of a filtered list leaves it.
  @override
  void bookingChanged(BookingChange change) {
    final i = _appointments.indexWhere((a) => a.id == change.appointmentId);
    if (i == -1) return;
    final current = _appointments[i];
    if (current.providerId != change.providerId) return;
    final after = change.applyTo(current);
    final rows = [..._appointments];
    if (_belongsToLoadedList(after)) {
      rows[i] = after;
    } else {
      rows.removeAt(i);
    }
    _appointments = rows;
    notifyListeners();
  }

  /// Which salon this state belongs to — moved by [resetForSalonSwitch]
  /// only. A read or a write takes it before it awaits and writes nothing
  /// when it moved meanwhile: its answer is the previous salon's, or the
  /// previous account's (docs/design/pro-account-scope.md §2.2).
  int _scope = 0;

  @override
  void resetForSalonSwitch() {
    _scope++;
    _listLoading = false;
    _loadError = null;
    _appointments = [];
    _loadedProviderId = null;
    _loadedStatus = null;
    _loadedFrom = null;
    _loadedTo = null;
    _isLoading = false;
    _error = null;
    notifyListeners();
  }
}
