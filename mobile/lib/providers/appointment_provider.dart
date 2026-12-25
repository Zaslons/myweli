import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/access/account_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/app_clock.dart';
import '../core/utils/client_booking_rule.dart';
import '../core/utils/deposit_refusal.dart';
import '../core/utils/salon_id.dart';
import '../core/utils/submission_key.dart';
import '../models/api_response.dart';
import '../models/appointment.dart';
import '../services/interfaces/appointment_service_interface.dart';

/// What the funnel says when it could not ASK the salon — as opposed to when
/// the salon answered « rien de libre ». French, and a sentence rather than an
/// exception's `toString()` (§14).
const String kSlotsError =
    'Impossible de charger les créneaux. Vérifiez votre connexion.';

class AppointmentProvider extends ChangeNotifier implements AccountScoped {
  final AppointmentServiceInterface _appointmentService =
      serviceLocator.appointmentService;

  /// Whose bookings these are — moved by [resetForAccountChange]. Each read
  /// and write takes it before it awaits and writes nothing when it moved
  /// meanwhile: the answer is the previous account's
  /// (docs/design/consumer-account-scope.md §2.3).
  int _account = 0;

  /// The account changed (B9.13): « Mes rendez-vous », the home strip, the
  /// detail and « Donner mon avis » all read this store, and it lives for the
  /// whole app.
  @override
  void resetForAccountChange() {
    _account++;
    _appointments = [];
    _selectedAppointment = null;
    _selectedId = null;
    _isLoading = false;
    _error = null;
    _errorCode = null;
    _listError = null;
    _timePassedByServer.clear();
    _depositsLeaving.clear();
    _changesLeaving.clear();
    // The same form under the next account is another submission.
    _bookingKey.settle();
    notifyListeners();
  }

  /// One Idempotency-Key per booking submission — the same on « Réessayer »,
  /// a new one once the booking changed or after it succeeded
  /// (docs/design/write-idempotency.md §4). Held here, not by the screen, so
  /// it survives the sheet closing and opening again on the same booking.
  final SubmissionKey _bookingKey = SubmissionKey();

  List<Appointment> _appointments = [];
  Appointment? _selectedAppointment;
  String? _selectedId;
  bool _isLoading = false;
  String? _error;

  /// The machine code behind [_error], kept because a sentence alone cannot
  /// say whether the refusal has a way out (§21 row 82). Same shape as
  /// `ProTeamProvider._inviteErrorCode`, which the invite sheet reads to
  /// pick its `offer_required` sentence.
  String? _errorCode;

  /// The list's own failure. [error] belongs to every operation here — a
  /// cancel, a deposit, a booking — so « Mes rendez-vous » reading it would
  /// show « Erreur lors de l’annulation » as the reason its list is empty
  /// (B9.8). It had no error state at all: a failed load said « Aucun
  /// rendez-vous ».
  String? _listError;

  /// The bookings whose time the SERVER said has come, by refusing a deposit
  /// proof with `appointment_passed`
  /// (docs/design/deposit-proof-late-or-not-due.md §3.3), each with the time
  /// it was refused for. Kept until the app is closed or the account changes,
  /// and read by the booking's page ([timePassedByServer]): a phone whose
  /// clock runs late would otherwise offer « Envoyer l’acompte » again after
  /// each refusal.
  final Map<String, DateTime> _timePassedByServer = {};

  /// Whether the server said the time of booking [id] has come — the time it
  /// was refused for, or an earlier one. The device's clock may still say
  /// otherwise; the server's word wins (`instantForBooking`).
  ///
  /// **A booking moved to a later time is another time**, of which the server
  /// said nothing: a salon can move a booking still waiting for its answer to
  /// the next day, and that booking is ahead, with its deposit still to send.
  bool timePassedByServer(String id, DateTime bookingTime) {
    final refused = _timePassedByServer[id];
    return refused != null && !bookingTime.isAfter(refused);
  }

  /// A booking as the server just answered it, **and as its page now holds
  /// it**. Where the server's word is kept for it on a LATER time than this
  /// one, the word is brought down to this one.
  ///
  /// The time kept at a refusal is the one held here then, and it can be out
  /// of date: the salon had moved the booking from tomorrow to this morning,
  /// the app had not read it since, and the server refused this morning's
  /// time. Kept on tomorrow's, the word would cover a later move to this
  /// evening, which the server never refused.
  ///
  /// Bringing the word down never makes a time read « past » that did not
  /// before. It does not always land on the time the server refused: the
  /// refusal does not carry that time, and a booking moved again before any
  /// read succeeds is read at its newest time
  /// (docs/design/deposit-proof-late-or-not-due.md §10).
  ///
  /// **Only from what replaces the booking its page shows**: a read
  /// ([loadAppointmentById], [_readAgainQuietly]) or a write's answer
  /// ([_takeAnswer]). The list's read does not replace it: brought down by
  /// that read, the word would sit under a page still holding the later time,
  /// and give its button back on the time the server had just refused — one
  /// upload and one refusal per press.
  ///
  /// Two cases beside that rule. A read of the page that crossed her accepted
  /// move is laid with her move's time put back on it ([_answersTakenFor]),
  /// and the word follows the read as the server answered it
  /// ([loadAppointmentById]). And a quiet read brings the word down when the
  /// page shown is another booking's: nothing of this booking is on a page
  /// then.
  void _serverShows(Appointment booking) {
    final kept = _timePassedByServer[booking.id];
    if (kept != null && booking.appointmentDate.isBefore(kept)) {
      _timePassedByServer[booking.id] = booking.appointmentDate;
    }
  }

  /// How many deposit proofs are leaving for each booking, right now.
  final Map<String, int> _depositsLeaving = {};

  /// Whether a deposit proof is leaving for booking [id]: its page keeps
  /// « Envoyer l’acompte » busy until that sending has ended.
  ///
  /// Not [isLoading]: that is one flag for every operation here, and the
  /// first to end clears it. A page opened again while a capture was still
  /// leaving read its booking, and the end of that read gave the button back
  /// over a sending still out.
  bool depositLeaving(String id) => (_depositsLeaving[id] ?? 0) > 0;

  /// How many moves and cancellations are leaving for each booking, right now.
  final Map<String, int> _changesLeaving = {};

  /// Whether a write about booking [id] is out — a move, a cancellation or a
  /// deposit proof: its page keeps « Reporter », « Annuler le rendez-vous »
  /// and « Envoyer l’acompte » busy until it has come back
  /// (docs/design/booking-reads-and-answers.md §3, item 3).
  ///
  /// Not [isLoading], for the reason [depositLeaving] gives: the end of any
  /// other request cleared it, and the page gave « Reporter » back while a
  /// move was still out. A second move then left, and of the two the one
  /// answered last showed, whichever the server held (BACKLOG B12.18).
  bool writeLeaving(String id) =>
      depositLeaving(id) || (_changesLeaving[id] ?? 0) > 0;

  static void _leaves(Map<String, int> out, String id) =>
      out[id] = (out[id] ?? 0) + 1;

  static void _isBack(Map<String, int> out, String id) {
    final still = (out[id] ?? 1) - 1;
    if (still > 0) {
      out[id] = still;
    } else {
      out.remove(id);
    }
  }

  /// What each write the server ACCEPTED changed of its booking — a move its
  /// time, a deposit proof its proof, a cancellation its status — in the order
  /// the answers were taken here. A read notes how many there are when it
  /// leaves.
  ///
  /// **A read that crossed an accepted write is laid with that write's own
  /// change put back on it** (docs/design/booking-reads-and-answers.md §3,
  /// item 2). Asked before the write's answer was taken and answered after
  /// it, the read may be the older of the two, served before the write was
  /// recorded, and nothing in it says so. Laid as it came, it showed a proof
  /// just recorded as not sent and offered « Envoyer l’acompte » again, gave a
  /// booking just cancelled back as « en attente », and put one just moved
  /// back at its old time.
  ///
  /// It may as well be the NEWER of the two, served after the write: then it
  /// holds that change already, and putting it back changes nothing — unless
  /// the same thing was written again after hers by a write this store does
  /// not count (the salon's, one of hers nobody answered or sent under the
  /// sign-in before): her change then covers that one until the read asked
  /// after is laid (docs/design/booking-reads-and-answers.md §10, limit 3).
  /// Either way the read is laid as it always was, in the page as in the
  /// list, and what she just did is not undone. This is what [_takeAnswer] already does
  /// when the two come the other way round, the read first and the answer
  /// after it: the read, and the write's own change on it.
  ///
  /// Then the booking is read again, quietly, by a request asked once that
  /// read is back ([_readAgainAfter]): served after both, it brings what
  /// neither could say — a time the salon gave the booking after her move,
  /// which her own change had just covered.
  ///
  /// **Nothing here depends on what is held, nothing is asked in a loop, and
  /// no failure is made here.** Two earlier builds did otherwise. One threw
  /// the read away and asked again, up to three times: when the next ask
  /// reached nobody, a page ended on « Chargement impossible » and a list on
  /// nothing, over a read that had come back whole and right. The other kept
  /// what was held instead of the read: but what is held may be an older read
  /// laid a moment before, or a booking just made, which carries none of the
  /// salon's facts — and the read that had them was passed over.
  ///
  /// **By booking.** A proof accepted for one booking says nothing about
  /// another's: counted in one sum, it made the page of another booking throw
  /// away a read that had come back whole.
  final Map<String, List<Appointment Function(Appointment)>> _answersTakenFor =
      {};

  /// How many accepted writes about booking [id] have been taken here.
  int _taken(String id) => _answersTakenFor[id]?.length ?? 0;

  /// [read] as it is laid: itself when no accepted write about its booking
  /// was taken since it left — [taken] were, then — and else with the own
  /// change of each one taken since, in order ([_answersTakenFor]).
  Appointment _withAnswersSince(Appointment read, int taken) {
    final since = _answersTakenFor[read.id]?.skip(taken);
    if (since == null) return read;
    var booking = read;
    for (final itsOwn in since) {
      booking = itsOwn(booking);
    }
    return booking;
  }

  /// The server accepted a write about booking [id], and its answer has been
  /// taken: the booking is read again behind its page, saying nothing — as
  /// after a refused write, and as the website does after each write
  /// (docs/design/booking-reads-and-answers.md §0, answer 1).
  ///
  /// The answer shows at once, and stays if this read fails. What the read
  /// adds is what no answer can say. Asked once the answer is taken, it is
  /// served after the write was recorded: it brings the time the salon gave
  /// the booking while a move was out, the second of two moves, a fact the
  /// salon removed since the last read. It is laid only where no read was
  /// laid since it left ([_listLaid]), and on the booking's page only if
  /// that page was not asked for since ([_pageAsks]).
  ///
  /// [itsOwn] is what this write changed of the booking, and nothing else:
  /// put back on a read that crossed its answer ([_answersTakenFor]).
  void _accepted(String id, Appointment Function(Appointment) itsOwn) {
    (_answersTakenFor[id] ??= []).add(itsOwn);
    unawaited(_readAgainQuietly(id, afterAnAcceptedWrite: true));
  }

  /// The booking held here under [id]: the open one first, the list's else.
  Appointment? _held(String id) {
    if (_selectedAppointment?.id == id) return _selectedAppointment;
    for (final a in _appointments) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// What the list and the booking's page hold of booking [id], right now.
  /// Taken when a write LEAVES; when its answer comes, [_takeAnswer] compares
  /// it with what each place holds then.
  ({Appointment? listed, Appointment? open}) _holding(String id) => (
    listed: _appointments.where((a) => a.id == id).firstOrNull,
    open: _selectedAppointment?.id == id ? _selectedAppointment : null,
  );

  /// A write about booking [id] — a move, a deposit proof — was answered with
  /// [answer]: it is taken for what it says, in the list and under the
  /// booking's page (docs/design/booking-write-answers.md §4.1).
  ///
  /// **The server answers a write with the stored row, WITHOUT the salon's
  /// facts** a read adds: its name, address, numbers, status, time zone,
  /// deposit account, services' names. Laid as it came over the booking held
  /// here, a move left a page that named « Salon », had lost « Appeler » and
  /// « Itinéraire », showed the hour on Abidjan's clock and opened the deposit
  /// on no account to pay (BACKLOG B12.17). So each fact the answer does not
  /// say stays as held ([Appointment.completedFrom]).
  ///
  /// **Each place keeps its own.** The list's booking and the page's are each
  /// completed from what that place held: the page's was read alone, and can
  /// be the newer of the two.
  ///
  /// **An answer that comes after something else gives only what its write
  /// changed.** A place that still holds the very booking it held when the
  /// write left ([leftWith]) has heard nothing since: the answer is taken
  /// whole. A place whose booking was replaced meanwhile — read again, moved,
  /// cancelled — holds something of which this answer may be the older: only
  /// what this write changed is taken ([itsOwn]), over what is held now. A
  /// proof whose answer was slow, taken whole, put a booking the client had
  /// moved since back at its old time, and one she had cancelled back to « en
  /// attente ».
  ///
  /// **Two things this does not do, and what does them**
  /// (docs/design/booking-write-answers.md §10). The stored booking carries
  /// no stamp that says which of two answers is the newer, so:
  /// - what the write changed is taken even where a read brought a newer one
  ///   since: a move's late answer sets its time over a time the salon
  ///   changed meanwhile;
  /// - a place replaced by an OLDER read while the write was out takes that
  ///   one thing only.
  ///
  /// Both last until the read behind the accepted write is laid
  /// ([_accepted]): asked once the answer is taken, it is served after the
  /// write was recorded. Where it fails, or is kept off a place
  /// ([_listLaid]), they stay until the next read laid there
  /// (docs/design/booking-reads-and-answers.md §3, §10).
  void _takeAnswer(
    String id,
    Appointment answer, {
    required ({Appointment? listed, Appointment? open}) leftWith,
    required Appointment Function(Appointment held) itsOwn,
  }) {
    Appointment taken(Appointment held, Appointment? before) =>
        identical(held, before) ? answer.completedFrom(held) : itsOwn(held);

    final index = _appointments.indexWhere((a) => a.id == id);
    if (index != -1) {
      _appointments[index] = taken(_appointments[index], leftWith.listed);
    }
    final open = _selectedAppointment;
    if (open != null && open.id == id) {
      final shown = taken(open, leftWith.open);
      // The time its page now holds came from the server, by this answer
      // or by the read that replaced the booking: its word, kept on a later
      // one, comes down to it, as after a read.
      _serverShows(shown);
      _selectedAppointment = shown;
    }
  }

  List<Appointment> get appointments => _appointments;
  Appointment? get selectedAppointment => _selectedAppointment;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get errorCode => _errorCode;
  String? get listError => _listError;

  // The three tabs of « Mes rendez-vous », by the one client rule
  // (`client_booking_rule.dart`; consumer-app-truth.md §2.7).

  /// « À venir »: open bookings still ahead, soonest first.
  List<Appointment> get upcomingAppointments =>
      _inTab(ClientBookingTab.upcoming)
        ..sort((a, b) => a.appointmentDate.compareTo(b.appointmentDate));

  /// « Passés »: completed visits, no-shows, and open bookings whose time has
  /// passed — never relabelled « Terminé » — newest first.
  List<Appointment> get pastAppointments =>
      _inTab(ClientBookingTab.past)
        ..sort((a, b) => b.appointmentDate.compareTo(a.appointmentDate));

  /// « Annulés », newest first.
  List<Appointment> get cancelledAppointments =>
      _inTab(ClientBookingTab.cancelled)
        ..sort((a, b) => b.appointmentDate.compareTo(a.appointmentDate));

  List<Appointment> _inTab(ClientBookingTab tab) {
    final now = AppClock.now();
    return _appointments.where((a) => clientTab(a, now) == tab).toList();
  }

  bool hasCompletedBookingAt(SalonId providerId, String userId) =>
      latestCompletedAppointmentId(providerId, userId) != null;

  /// The most recent completed appointment the user had at [providerId] — the
  /// visit a "leave a review" CTA reviews. Null if there is none.
  ///
  /// Returns the whole booking, not just its id, because the review sheet
  /// shows WHO served that visit and the answer rides the appointment now
  /// (Decision C) rather than being looked up in the salon's roster.
  Appointment? latestCompletedAppointment(SalonId providerId, String userId) {
    final completed =
        _appointments
            .where(
              (a) =>
                  a.providerId == providerId &&
                  a.userId == userId &&
                  a.status == AppointmentStatus.completed,
            )
            .toList()
          ..sort((a, b) => b.appointmentDate.compareTo(a.appointmentDate));
    return completed.isEmpty ? null : completed.first;
  }

  String? latestCompletedAppointmentId(SalonId providerId, String userId) =>
      latestCompletedAppointment(providerId, userId)?.id;

  Future<void> loadAppointments({AppointmentStatus? status}) async {
    final account = _account;
    final taken = {for (final id in _answersTakenFor.keys) id: _taken(id)};
    _isLoading = true;
    _error = null;
    notifyListeners();

    List<Appointment>? loaded;
    String? error;
    try {
      final response = await _appointmentService.getUserAppointments(
        status: status,
      );
      if (response.success && response.data != null) {
        loaded = response.data!;
      } else {
        error = response.error ?? kGenericErrorMessage;
      }
    } catch (e) {
      error = kGenericErrorMessage;
    }
    if (account != _account) return;
    // Each booking an accepted write was taken for while this list was out
    // is laid with that write's own change on it, and read again
    // ([_answersTakenFor]). The others are laid as they came.
    final crossed = <String>[];
    final laid = <Appointment>[];
    for (final read in loaded ?? const <Appointment>[]) {
      final before = taken[read.id] ?? 0;
      if (before != _taken(read.id)) crossed.add(read.id);
      laid.add(_withAnswersSince(read, before));
    }
    _appointments = laid;
    _listLaid++;
    _error = error;
    _listError = error;
    _isLoading = false;
    notifyListeners();
    for (final id in crossed) {
      unawaited(_readAgainAfter(id));
    }
  }

  /// The booking made, or null when it was refused or nothing answered. The
  /// booking, not a yes: « Confirmer » reads the deposit the SERVER set on it,
  /// and attaches the proof to its id
  /// (docs/design/client-book-then-deposit.md §5).
  Future<Appointment?> bookAppointment({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? artistId,
    String? notes,
    double depositAmount = 0,
    String? depositScreenshotUrl,
  }) async {
    final account = _account;
    _isLoading = true;
    _error = null;
    _errorCode = null;
    notifyListeners();

    ApiResponse<Appointment>? response;
    try {
      final key = _bookingKey.forForm({
        'providerId': providerId,
        'serviceIds': serviceIds,
        'appointmentDateTime': appointmentDateTime.toUtc().toIso8601String(),
        'artistId': artistId,
        'notes': notes,
        'depositScreenshotUrl': depositScreenshotUrl,
      });
      response = await _appointmentService.bookAppointment(
        providerId: providerId,
        serviceIds: serviceIds,
        appointmentDateTime: appointmentDateTime,
        artistId: artistId,
        notes: notes,
        depositAmount: depositAmount,
        depositScreenshotUrl: depositScreenshotUrl,
        idempotencyKey: key,
      );
    } catch (e) {
      response = null;
    }
    final made = response != null && response.success ? response.data : null;
    // Made on the previous account, which is right — and not added to the
    // next one's list.
    if (account != _account) return made;
    if (made != null) {
      _bookingKey.settle();
      _appointments.add(made);
      _error = null;
      _errorCode = null;
    } else if (response != null) {
      _error = response.error ?? 'Erreur lors de la réservation';
      _errorCode = response.code;
    } else {
      _error = kGenericErrorMessage;
      _errorCode = null;
    }
    _isLoading = false;
    notifyListeners();
    return made;
  }

  /// Pay-later: attach a deposit screenshot (already uploaded → [screenshotKey])
  /// to an existing pending booking, then refresh it in the list and on its
  /// page.
  ///
  /// Answers HOW it ended, not only whether: a refusal carries the server's
  /// code, because two of them are for good and the window closes on them
  /// (docs/design/deposit-proof-late-or-not-due.md §3.3). The value is the
  /// caller's; [error] and [errorCode] say the same, until the next operation.
  Future<DepositSending> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) async {
    final account = _account;
    final leftWith = _holding(appointmentId);
    _writeLeaves(appointmentId);
    _isLoading = true;
    _leaves(_depositsLeaving, appointmentId);
    _error = null;
    // The code of an earlier action — a refused booking's — is not this one's.
    _errorCode = null;
    notifyListeners();
    ApiResponse<Appointment>? response;
    try {
      response = await _appointmentService.submitDeposit(
        appointmentId: appointmentId,
        screenshotKey: screenshotKey,
      );
    } catch (e) {
      response = null;
    }
    final sent = response != null && response.success && response.data != null;
    final result = sent
        ? const DepositSending.sent()
        : DepositSending.notSent(code: response?.code);
    // The account changed while it was out: that account's sendings were
    // forgotten with the rest ([resetForAccountChange]), this one included.
    if (account != _account) return result;
    _isBack(_depositsLeaving, appointmentId);
    if (sent) {
      // The proof, and with it whatever else the stored booking says now: a
      // time the salon changed since the last read shows at once, where
      // nothing replaced the booking while this answer was out. Where
      // something did, the proof alone is taken ([_takeAnswer]). The salon's
      // facts, which this answer does not carry, stay as held: laid whole, it
      // would name « Salon », lose « Appeler » and « Itinéraire », and take a
      // stopped salon for a live one.
      //
      // The page reads the selection, not the list: left as it was, its row
      // kept « Acompte à envoyer » and its button over a proof just sent.
      final answer = response.data!;
      Appointment itsOwn(Appointment held) =>
          held.copyWith(depositScreenshotUrl: answer.depositScreenshotUrl);
      _takeAnswer(appointmentId, answer, leftWith: leftWith, itsOwn: itsOwn);
      _error = null;
      _accepted(appointmentId, itsOwn);
    } else {
      _error = response == null
          ? kGenericErrorMessage
          : response.error ?? 'Erreur lors de l’envoi de l’acompte';
      _errorCode = response?.code;
      if (response?.code == kDepositTimePassedCode) {
        // With the time held here when the refusal comes back: the one the
        // sending was offered on, unless a read was laid while it was out.
        // It is not always the time the server refused. Should the server
        // hold a later one, the read below brings it and the next refusal
        // records it; an earlier one, and the read brings the word down to
        // it ([_serverShows]).
        final held = _held(appointmentId);
        if (held != null) {
          _timePassedByServer[appointmentId] = held.appointmentDate;
        }
      }
      // Refused, or answered by nobody — and then perhaps recorded all the
      // same: the booking is read again behind the message, so that its page
      // shows what is true (a salon that answered, a proof that did arrive).
      unawaited(_readAgainQuietly(appointmentId));
    }
    _isLoading = false;
    notifyListeners();
    return result;
  }

  Future<void> loadAppointmentById(String id) async {
    // The selection is app-wide and outlives the detail screen: kept, the way
    // to B showed A's details — and A's actions — until B answered (B9.8).
    if (_selectedAppointment?.id != id) _selectedAppointment = null;
    final account = _account;
    _selectedId = id;
    final taken = _taken(id);
    _pageAsks[id] = (_pageAsks[id] ?? 0) + 1;
    _storeTurn++;
    _isLoading = true;
    _error = null;
    notifyListeners();

    Appointment? found;
    String? error;
    try {
      final response = await _appointmentService.getAppointmentById(id);
      if (response.success && response.data != null) {
        found = response.data;
      } else {
        error = response.error ?? 'Rendez-vous non trouvé';
      }
    } catch (e) {
      error = kGenericErrorMessage;
    }
    // Another booking was opened while this read was out: its answer is no
    // longer anybody's (`ProviderProvider.loadProviderById`'s guard) — nor is
    // it when the account changed, even for the same id: a push of A's
    // replayed under B opens A's id (consumer-account-scope.md §9).
    if (_selectedId != id || account != _account) return;
    // An accepted write about this booking was taken while this read was
    // out: the read is laid with that write's own change on it, and the
    // booking is read again ([_answersTakenFor]).
    final crossed = found != null && taken != _taken(id);
    final shown = found == null ? null : _withAnswersSince(found, taken);
    // The word follows the read as the SERVER answered it, not as it is laid
    // with her move put back on it. A time the server showed, earlier than
    // the one the word is kept on, may be the one it refused: the word comes
    // down to it, as it did when this read was laid as it came. Brought down
    // to her move's later time instead, it stayed on a time the server had
    // never refused, and « Reporter » and « Envoyer l’acompte » were withheld
    // on a booking still ahead once the salon moved it under that time.
    if (found != null) _serverShows(found);
    _selectedAppointment = shown;
    _pageLaid[id] = (_pageLaid[id] ?? 0) + 1;
    _error = error;
    _isLoading = false;
    notifyListeners();
    if (crossed) unawaited(_readAgainAfter(id));
  }

  /// Each booking's turn: moved when a write about it leaves and when a
  /// quiet read of it leaves — and so when a write is answered, by the read
  /// that follows it ([_accepted]). A quiet read whose turn has moved is
  /// dropped ([_readAgainQuietly]): what left since settles the booking, and
  /// a quiet read follows it.
  ///
  /// A read of the booking's PAGE does not move it: [_pageAsks].
  ///
  /// **By booking.** It was one turn for the whole store. The read behind an
  /// accepted proof of one booking then dropped the read behind a failed
  /// cancellation of ANOTHER, which stayed « en attente » on its page while
  /// the server held it cancelled; and opening another booking dropped the
  /// read that would have put a card right.
  final Map<String, int> _turns = {};

  int _nextTurn(String id) => _turns[id] = (_turns[id] ?? 0) + 1;

  /// The ONE turn the whole store had before each booking got its own: moved
  /// when a read of any booking's page leaves, when any write leaves, and
  /// when the quiet read behind a write that FAILED leaves. Kept for one
  /// thing: [_listLaid].
  int _storeTurn = 0;

  /// A write about booking [id] leaves.
  void _writeLeaves(String id) {
    _nextTurn(id);
    _storeTurn++;
  }

  /// How many reads of each booking's PAGE have left
  /// ([loadAppointmentById]). A quiet read notes it when it leaves: where
  /// the page was asked for since, that read is the one to lay there, and
  /// this one stays off the page.
  ///
  /// **Off the page, and nowhere else.** A page's read used to move the
  /// booking's turn, and the quiet read was dropped whole. But a page's read
  /// never lays the booking's card: that card then waited for the next read
  /// of the list for what this read had brought it — a time the salon gave
  /// the booking after her move, which her own change still covered on the
  /// card ([_answersTakenFor]).
  final Map<String, int> _pageAsks = {};

  /// How many reads have been LAID in the list, and on each booking's page.
  /// A quiet read notes both when it leaves.
  ///
  /// **Where no read was laid since it left, a quiet read is laid.** What is
  /// there was already there when it left, and this read is newer than that:
  /// it was asked after that came back.
  ///
  /// **Where a read was laid since, nothing says which of the two was served
  /// last.**
  /// - The read that follows an ACCEPTED write, which the store did not ask
  ///   before, is left out of that place. So it never makes a place older
  ///   than it would have been without it.
  /// - The read behind a write that FAILED, which the store always asked, is
  ///   laid there as it always was: only when nothing else has left since
  ///   ([_storeTurn]). Laid whatever left, it put a card back to « en
  ///   attente » over a list that had just said « confirmé ». Never laid, it
  ///   left a booking « en attente » whose cancellation, which nobody had
  ///   answered, was recorded after the list was read.
  int _listLaid = 0;
  final Map<String, int> _pageLaid = {};

  /// The last quiet read asked for each booking, out or back:
  /// [_readAgainAfter] lets it come back before it asks another.
  final Map<String, Future<void>> _quietReads = {};

  /// A save about [id] failed, perhaps only by its answer — or the server
  /// accepted it ([_accepted]): the booking is read again behind its page, so
  /// that the page shows what is true (docs/design/network-time-limits.md
  /// §4.2, docs/design/booking-reads-and-answers.md §3). Nothing is said, and
  /// a failed read changes nothing.
  Future<void> _readAgainQuietly(
    String id, {
    bool afterAnAcceptedWrite = false,
  }) => _quietReads[id] = _quietRead(
    id,
    afterAnAcceptedWrite: afterAnAcceptedWrite,
  );

  /// A read of booking [id] came back after an accepted write's answer it
  /// had left before ([_answersTakenFor]): the booking is read again, quietly,
  /// by a request asked FROM NOW ON. Whichever of that read and the write's
  /// answer was the older, this one is served after both.
  ///
  /// A quiet read still out for the booking comes back first. Asked at once,
  /// this one would move the booking's turn and drop that one's answer
  /// ([_turns]); should this one then fail, a good answer had been thrown
  /// away for nothing.
  Future<void> _readAgainAfter(String id) async {
    final account = _account;
    final out = _quietReads[id];
    if (out != null) {
      final turn = _turns[id];
      await out;
      // Something left for the booking meanwhile, and moved its turn: a
      // write, which a quiet read follows whatever the server answers, or a
      // quiet read. Asked after this point, that read is the one wanted
      // here. A read of the booking's PAGE is not: it lays no card.
      if (account != _account || turn != _turns[id]) return;
    }
    await _readAgainQuietly(id, afterAnAcceptedWrite: true);
  }

  Future<void> _quietRead(
    String id, {
    required bool afterAnAcceptedWrite,
  }) async {
    final account = _account;
    final turn = _nextTurn(id);
    final storeTurn = afterAnAcceptedWrite ? _storeTurn : ++_storeTurn;
    final pageAsks = _pageAsks[id];
    final pageLaid = _pageLaid[id];
    final listLaid = _listLaid;
    final Appointment? booking;
    try {
      booking = (await _appointmentService.getAppointmentById(id)).data;
    } catch (_) {
      return;
    }
    if (booking == null || account != _account || turn != _turns[id]) return;
    // A place where a read was laid since this one left ([_listLaid]).
    bool keptOff(bool laidSince) =>
        laidSince && (afterAnAcceptedWrite || storeTurn != _storeTurn);
    // Its page, unless that page was asked for since this read left: that
    // read is the one to lay there ([_pageAsks]). Kept off the page, this
    // read leaves the server's word where the page's time is
    // ([_serverShows]).
    final open = _selectedAppointment?.id == id;
    final offThePage =
        pageAsks != _pageAsks[id] || keptOff(pageLaid != _pageLaid[id]);
    if (!(open && offThePage)) _serverShows(booking);
    if (!keptOff(listLaid != _listLaid)) {
      final index = _appointments.indexWhere((a) => a.id == id);
      if (index != -1) _appointments[index] = booking;
    }
    if (open && !offThePage) _selectedAppointment = booking;
    notifyListeners();
  }

  Future<bool> cancelAppointment(String id) async {
    final account = _account;
    _writeLeaves(id);
    _isLoading = true;
    _leaves(_changesLeaving, id);
    _error = null;
    notifyListeners();

    ApiResponse<void>? response;
    try {
      response = await _appointmentService.cancelAppointment(id);
    } catch (e) {
      response = null;
    }
    final cancelled = response != null && response.success;
    // The account changed while it was out: that account's writes were
    // forgotten with the rest ([resetForAccountChange]), this one included.
    if (account != _account) return cancelled;
    _isBack(_changesLeaving, id);
    if (cancelled) {
      // A cancellation answers no body: its status is all it says.
      Appointment itsOwn(Appointment held) =>
          held.copyWith(status: AppointmentStatus.cancelled);
      final index = _appointments.indexWhere((a) => a.id == id);
      if (index != -1) _appointments[index] = itsOwn(_appointments[index]);
      // Its page may still be there, under another: not with « Annuler le
      // rendez-vous » on it.
      final open = _selectedAppointment;
      if (open != null && open.id == id) _selectedAppointment = itsOwn(open);
      _error = null;
      _accepted(id, itsOwn);
    } else {
      _error = response == null
          ? kGenericErrorMessage
          : response.error ?? 'Erreur lors de l’annulation';
      unawaited(_readAgainQuietly(id));
    }
    _isLoading = false;
    notifyListeners();
    return cancelled;
  }

  /// « Reporter »: the booking moves to [newDateTime], and the list and its
  /// page show it there, **with the salon they showed before** ([_takeAnswer]).
  Future<bool> rescheduleAppointment({
    required String id,
    required DateTime newDateTime,
  }) async {
    final account = _account;
    final leftWith = _holding(id);
    _writeLeaves(id);
    _isLoading = true;
    _leaves(_changesLeaving, id);
    _error = null;
    notifyListeners();

    ApiResponse<Appointment>? response;
    try {
      response = await _appointmentService.rescheduleAppointment(
        id: id,
        newDateTime: newDateTime,
      );
    } catch (e) {
      response = null;
    }
    final moved = response != null && response.success && response.data != null;
    if (account != _account) return moved;
    _isBack(_changesLeaving, id);
    if (moved) {
      final answer = response.data!;
      // The server accepts a client's move only to a time still ahead
      // (`slot_service.dart`, the earliest start). Its word « this booking's
      // time has come », kept on that time or on a later one, is therefore
      // wrong: it was kept with the time the app held at a refusal, which
      // can be out of date ([_serverShows]). Brought down to the new time
      // instead of forgotten, it made a booking just moved read as passed,
      // with « Reporter » and « Envoyer l’acompte » withheld until the app
      // was closed (docs/design/booking-reads-and-answers.md §3, item 1).
      if (timePassedByServer(id, answer.appointmentDate)) {
        _timePassedByServer.remove(id);
      }
      Appointment itsOwn(Appointment held) =>
          held.copyWith(appointmentDate: answer.appointmentDate);
      _takeAnswer(id, answer, leftWith: leftWith, itsOwn: itsOwn);
      _error = null;
      _accepted(id, itsOwn);
    } else {
      _error = response == null
          ? kGenericErrorMessage
          : response.error ?? 'Erreur lors du report';
      unawaited(_readAgainQuietly(id));
    }
    _isLoading = false;
    notifyListeners();
    return moved;
  }

  /// The salon's free starts on [date], **and why the list is empty when it is**.
  ///
  /// **This returned a bare `List<DateTime>` and swallowed every failure into
  /// `return []`** (A14c §19). So « Aucun créneau disponible » was the sentence
  /// for a fully-booked Saturday *and* for a dead network — the screen had
  /// three states where §14 requires four, and the missing one was the only
  /// one a user can act on.
  ///
  /// The layer below always knew: `ApiResponse` carries `error` and `code`.
  /// Only this method threw it away. A record rather than the raw
  /// `ApiResponse` because callers want *"here are the slots, here is why there
  /// are none"* and never the envelope's other fields.
  Future<({List<DateTime> slots, String? error, String? code})>
  getAvailableTimeSlots({
    required SalonId providerId,
    required DateTime date,
    List<String>? serviceIds,
    String? artistId,
    int? durationMinutes,
  }) async {
    try {
      final response = await _appointmentService.getAvailableTimeSlots(
        providerId: providerId,
        date: date,
        serviceIds: serviceIds,
        artistId: artistId,
        durationMinutes: durationMinutes,
      );
      if (response.success && response.data != null) {
        return (slots: response.data!, error: null, code: null);
      }
      return (
        slots: const <DateTime>[],
        error: response.error ?? kSlotsError,
        code: response.code,
      );
    } catch (e) {
      // The message is deliberately NOT `e.toString()`: a socket exception is
      // not a sentence a client should read, and §14 wants copy, not a stack.
      return (slots: const <DateTime>[], error: kSlotsError, code: 'network');
    }
  }
}
