import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants/failure_messages.dart';
import '../../core/utils/salon_id.dart';
import '../../models/admin_client.dart';
import '../../models/admin_salon_offer.dart';
import '../../models/admin_salon_validation.dart';
import '../../models/api_response.dart';
import '../../models/salon_validation.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_client_outcome.dart';
import 'admin_payment_outcome.dart';
import 'admin_salon_validation_count_provider.dart';
import 'admin_session_end.dart';

/// Where the second read of the salon's page stands: its offer, its request
/// and its owner (docs/design/admin-salon-page-offer-payment.md §2.10). Its
/// own state: the salon's card and its bookings never wait for it, and its
/// failure is that of the cards it feeds alone.
enum AdminSalonViewRead {
  /// No salon asked for yet.
  idle,

  /// Out, with nothing to show: the cards' skeletons.
  loading,

  /// Answered: [AdminProviderDetailProvider.offer], `validation` and `owner`
  /// are the salon's, or null — no offer, never asked, « sans propriétaire ».
  loaded,

  /// It failed: each card says so with « Réessayer »
  /// ([AdminProviderDetailProvider.retryView]).
  failed,

  /// The server has no such route (a local server from before B0.18): the
  /// cards are not drawn.
  routeMissing,
}

/// The action bar's actions, for the loader on the button pressed.
enum AdminSalonAction { feature, suspend, restore, pay }

/// Salon support view: the provider entity + its recent bookings, plus the
/// suspend / restore / feature / payment actions. Design:
/// docs/design/admin-console-ui.md §3.
///
/// **The offer, the request and the owner are a second read**
/// (docs/design/admin-salon-page-offer-payment.md §5.2), of
/// `GET /admin/salons/{id}/validation`, asked beside the salon's and keyed
/// to the same id: [viewRead], [offer], [validation], [owner], [timezone],
/// [viewError], [retryView].
///
/// **The offer is never written into the salon**: both have a `status`, and
/// a payment's answer laid over the salon made its pill read « Payé ».
///
/// **An answer belongs to the salon it was asked for.** One that comes when
/// another salon is held is written nowhere.
///
/// **Emptied when the session ends**: the owner's address and phone are in
/// it, and this store outlives the page. Only [latePayment] stays.
class AdminProviderDetailProvider extends ChangeNotifier {
  AdminProviderDetailProvider({
    AdminService? service,
    this._validationCount,
    AdminAuthProvider? auth,
  }) : _service = service ?? adminService {
    _sessionEnd = AdminSessionEnd(auth, clear);
  }

  final AdminService _service;
  late final AdminSessionEnd _sessionEnd;

  /// Re-read after a suspension or a lift, which take a pending request out
  /// of « Salons à valider » and bring it back (B0.18 §3.5), and after a
  /// payment.
  final AdminSalonValidationCountProvider? _validationCount;

  // --- the salon -------------------------------------------------------------

  bool _isLoading = false;
  String? _error;
  String? _errorCode;
  Map<String, dynamic>? _provider;
  AdminBookings? _bookings;

  bool get isLoading => _isLoading;
  String? get error => _error;

  /// The code of [error]: `not_found` is a salon that does not exist, a state
  /// of its own where « Réessayer » cannot succeed (§2.10).
  String? get errorCode => _errorCode;
  Map<String, dynamic>? get provider => _provider;

  /// The salon's bookings, upcoming and past, each with its client; null
  /// before the salon is read, and from a server that does not send them
  /// (docs/design/admin-clients-page-erase.md §3.8, §3.12).
  AdminBookings? get bookings => _bookings;

  /// Whose entity this is. The provider is app-wide and outlives the screen,
  /// so without it the way to B showed A — A's name, A's status, and an
  /// action bar acting on B's id — until B answered, and for good when B's
  /// read failed (B9.8, docs/design/hygiene-batch9.md §14).
  SalonId? _id;
  SalonId? get id => _id;

  /// Bumped by every read of the salon and when it is let go of: only the
  /// latest one writes.
  int _salonSeq = 0;

  // --- its offer, its request, its owner -------------------------------------

  AdminSalonViewRead _viewRead = AdminSalonViewRead.idle;
  bool _viewBusy = false;
  String? _viewError;
  AdminSalonOffer? _offer;
  SalonValidation? _validation;
  ValidationOwner? _owner;
  String? _timezone;

  /// Where the second read stands — the state of the three cards it feeds.
  AdminSalonViewRead get viewRead => _viewRead;

  /// The second read is out, quiet or not: the doubt line's « Réessayer »
  /// shows it, since [viewRead] stays `loaded` meanwhile.
  bool get viewBusy => _viewBusy;

  /// The second read's failure, in the service's words, while [viewRead] is
  /// `failed`.
  String? get viewError => _viewError;

  /// The salon's offer, once [viewRead] is `loaded`; null then is « aucune
  /// offre ». A payment's answer is written here and nowhere else.
  AdminSalonOffer? get offer => _offer;

  /// The salon's request to go live, once [viewRead] is `loaded`; null then
  /// means it never asked.
  SalonValidation? get validation => _validation;

  /// The salon's active owner, once [viewRead] is `loaded`. Null then means
  /// « sans propriétaire »; null in any other state means nothing.
  ValidationOwner? get owner => _owner;

  /// The salon's own time zone (IANA), for every date shown about it; null
  /// when it has none. Both reads send it: the salon's comes with its
  /// bookings, whose hours do not wait for the second one, nor need it.
  String? get timezone => switch (_provider?['timezone']) {
    final String zone => zone,
    _ => _timezone,
  };

  /// Bumped by every second read and when the salon changes: only the latest
  /// one writes.
  int _viewSeq = 0;

  /// Why « Marquer payé » cannot apply, or null when it can: the first that
  /// applies, in the order of §2.8.
  AdminPaymentBlock? get paymentBlock {
    switch (_viewRead) {
      case AdminSalonViewRead.idle || AdminSalonViewRead.loading:
        return AdminPaymentBlock.reading;
      case AdminSalonViewRead.failed:
        return AdminPaymentBlock.readFailed;
      case AdminSalonViewRead.routeMissing:
        return AdminPaymentBlock.olderServer;
      case AdminSalonViewRead.loaded:
        break;
    }
    final offer = _offer;
    final owner = _owner;
    if (offer == null) {
      return owner == null
          ? AdminPaymentBlock.noOfferNoOwner
          : AdminPaymentBlock.noOffer;
    }
    if (offer.nextPaymentFrom == null) return AdminPaymentBlock.olderServer;
    if (!offer.isReadable) return AdminPaymentBlock.unreadable;
    if (owner == null) return AdminPaymentBlock.noOwner;
    if (owner.reviewAccount) return AdminPaymentBlock.reviewAccount;
    return null;
  }

  // --- the actions -----------------------------------------------------------

  AdminSalonAction? _acting;
  String? _actionError;

  /// The salons with a payment out, by id and nothing else: kept by [load]
  /// and [clear], since the request does not stop with them.
  final _paymentsOut = <SalonId>{};

  /// The action that is out on THIS salon, or null. One left out on another
  /// salon does not busy this one's bar. A payment still out busies its
  /// salon's bar again when the salon is opened again: a second one, refused
  /// because the first moved the date, would be told as « Rien n'a été
  /// enregistré ».
  AdminSalonAction? get acting =>
      _acting ?? (_paymentsOut.contains(_id) ? AdminSalonAction.pay : null);

  /// Bumped by every action and when the salon changes: an action ends only
  /// its own [acting].
  int _actSeq = 0;

  /// The last action's failure, worded; a payment's is its outcome's.
  String? get actionError => _actionError;

  /// What the last successful « Lever la suspension » answered (B0.18 §4.4).
  RestoreOutcome? _lastRestore;
  RestoreOutcome? get lastRestore => _lastRestore;

  OfferDoubt? _offerInDoubt;
  bool _paymentUnconfirmed = false;

  /// The paid-until date a payment carried, while nobody knows whether it is
  /// still the server's (§2.3, §2.10). A read with the same date keeps it; a
  /// read with another date, a recorded payment, another salon or the
  /// session's end clears it.
  OfferDoubt? get offerInDoubt => _offerInDoubt;

  bool _statusOutdated = false;

  /// A payment put the salon back online, and the salon has not been read
  /// since: its status is the one from before. The offer's card then does not
  /// say why a paid salon is offline (§2.9).
  bool get statusOutdated => _statusOutdated;

  /// A payment got no answer and the date is being read again, inside the
  /// same [markPaid]: the dialog says so meanwhile (§2.7 step 8).
  bool get paymentUnconfirmed => _paymentUnconfirmed;

  AdminLatePayment? _latePayment;

  /// The payment whose end came after the session's: no data but the salon's
  /// id and how it ended. The one thing [clear] keeps.
  AdminLatePayment? get latePayment => _latePayment;

  /// [latePayment] when it is [id]'s, once: its page says it, and it is
  /// forgotten.
  AdminPaymentResult? takeLatePayment(SalonId id) {
    final late = _latePayment;
    if (late == null || late.id != id) return null;
    _latePayment = null;
    return late.result;
  }

  /// Bumped when the store is emptied or disposed: an answer from the
  /// session before writes nothing.
  int _epoch = 0;
  bool _disposed = false;

  // --- reading ---------------------------------------------------------------

  /// Reads the salon and, beside it, its offer, request and owner. Neither
  /// waits for the other: each tells its listeners when its own answer
  /// comes, and the future completes with the salon's.
  Future<void> load(SalonId id) {
    if (id != _id) {
      _id = id;
      _provider = null;
      _bookings = null;
      _dropView();
      _dropAction();
    }
    _isLoading = true;
    _error = null;
    _errorCode = null;
    unawaited(_readView(id));
    notifyListeners();
    return _readSalon(id);
  }

  /// The salon alone again, quietly: after a dispute was opened on one of its
  /// bookings.
  Future<void> refresh() async {
    final id = _id;
    if (id != null) await _readSalon(id, quiet: true);
  }

  /// Whether [appointmentId] has an open dispute, from one new read of the
  /// salon (docs/design/admin-clients-page-erase.md §2.12).
  ///
  /// Here only the booking's own row tells, and a section holds 20: a booking
  /// that is not among them says nothing, and that silence is never « none ».
  Future<DisputeLook> lookForDispute(
    String appointmentId, {
    required bool Function() isHere,
  }) async {
    final id = _id;
    if (id == null || !isHere()) return const DisputeLookUnknown();
    if (!await _readSalon(id, quiet: true)) return const DisputeLookUnknown();
    final booking = _bookings?.find(appointmentId);
    if (booking == null) return const DisputeLookUnknown();
    final dispute = booking.dispute;
    if (dispute == null || dispute.isResolved) return const DisputeLookNone();
    return dispute.isOpen
        ? DisputeLookOpen(dispute.id)
        : const DisputeLookUnknown();
  }

  /// One read of the salon; true when its answer was written. A [quiet] one,
  /// after an action, keeps what is shown when it fails, as a reload does,
  /// and its failure is not told — except `not_found`: the salon held no
  /// longer exists.
  Future<bool> _readSalon(SalonId id, {bool quiet = false}) async {
    final seq = ++_salonSeq;
    final epoch = _epoch;
    final res = await _service.providerDetail(id);
    // A later read, another entity, or the session's end: the answer is no
    // longer anybody's.
    if (seq != _salonSeq || id != _id || epoch != _epoch) return false;
    _isLoading = false;
    final read = res.success && res.data != null;
    if (read) {
      final d = res.data!;
      _bookings = AdminBookings.maybe(d['bookings']);
      _provider = {...d}
        ..remove('recentAppointments')
        ..remove('bookings');
      _statusOutdated = false;
      _error = null;
      _errorCode = null;
    } else if (res.code == 'not_found') {
      _letGo(res.error);
    } else if (!quiet || (_provider == null && _error == null)) {
      _error = res.error ?? kGenericErrorMessage;
      _errorCode = res.code;
    }
    notifyListeners();
    return read;
  }

  /// The salon does not exist: nothing of the one held stays (§2.10).
  void _letGo(String? error) {
    _salonSeq++;
    _isLoading = false;
    _provider = null;
    _bookings = null;
    _dropView();
    _error = error ?? kGenericErrorMessage;
    _errorCode = 'not_found';
  }

  /// « Réessayer » on a card the second read feeds: that read alone. The
  /// salon and its bookings are not asked again, unless that read shows a
  /// payment that put the salon back online ([statusOutdated]).
  Future<void> retryView() async {
    final id = _id;
    if (id == null) return;
    final read = _readView(id);
    notifyListeners();
    if (await read && _statusOutdated) {
      unawaited(_readSalon(id, quiet: true));
    }
  }

  /// Both reads again after an action, quietly: what is shown stays until
  /// they answer. A read that left before the action is dropped by them.
  void _readAgain(SalonId id) {
    unawaited(_readSalon(id, quiet: true));
    unawaited(_readView(id));
  }

  /// One second read of [id]; true when its answer was written. With an
  /// answer already held for this salon the read is quiet: what is shown
  /// stays while it is out, and after a failure. The caller tells the
  /// listeners of the start — this runs up to its request before it
  /// returns — and the answer tells them itself.
  Future<bool> _readView(SalonId id) async {
    final seq = ++_viewSeq;
    final epoch = _epoch;
    final held = _viewRead == AdminSalonViewRead.loaded;
    _viewBusy = true;
    if (!held) {
      _viewRead = AdminSalonViewRead.loading;
      _viewError = null;
    }
    final res = await _service.salonValidationDetail(id);
    if (seq != _viewSeq || id != _id || epoch != _epoch) return false;
    _viewBusy = false;
    final detail = res.data;
    final answered = res.success && detail != null;
    if (answered) {
      _settleDoubt(_offer, detail.offer);
      _offer = detail.offer;
      _validation = detail.validation;
      _owner = detail.owner;
      _timezone = detail.salon.timezone;
      _viewError = null;
      _viewRead = AdminSalonViewRead.loaded;
    } else if (!held && res.routeMissing) {
      _viewRead = AdminSalonViewRead.routeMissing;
    } else if (!held) {
      _viewError = res.error ?? kGenericErrorMessage;
      _viewRead = AdminSalonViewRead.failed;
    }
    notifyListeners();
    return answered;
  }

  /// The offer was read again: another paid-until date (or no offer at all)
  /// ends the doubt; the same one leaves it, and says so. [before] is the
  /// offer held until then.
  void _settleDoubt(AdminSalonOffer? before, AdminSalonOffer? read) {
    final doubt = _offerInDoubt;
    if (doubt == null) return;
    if (read == null ||
        !AdminSalonOffer.samePaidUntil(read.paidUntilRaw, doubt.paidUntil)) {
      _offerInDoubt = null;
      _statusOutdated =
          (before?.unpublishedForBilling ?? false) &&
          read != null &&
          !read.unpublishedForBilling;
    } else if (doubt.cause == OfferDoubtCause.lostPayment) {
      _offerInDoubt = OfferDoubt(doubt.paidUntil, doubt.cause, readSame: true);
    }
  }

  /// Another salon, or nobody's: what the second read held is not this
  /// one's, and a read still out is dropped.
  void _dropView() {
    _viewSeq++;
    _viewBusy = false;
    _viewRead = AdminSalonViewRead.idle;
    _viewError = null;
    _offer = null;
    _validation = null;
    _owner = null;
    _timezone = null;
    _offerInDoubt = null;
    _statusOutdated = false;
  }

  // --- acting ----------------------------------------------------------------

  Future<bool> suspend(SalonId id, String reason) async {
    final ok = await _act(
      id,
      AdminSalonAction.suspend,
      _service.suspendProvider(id, reason),
      _whole,
    );
    if (ok) _afterMove(id);
    return ok;
  }

  /// « Lever la suspension ». Only the returned `status` enters the salon:
  /// the B0.18 answer is `{ status, reason }`, not a salon.
  ///
  /// True with a null [lastRestore]: it was lifted, and another salon is held.
  Future<bool> restore(SalonId id) async {
    _lastRestore = null;
    final ok = await _act(
      id,
      AdminSalonAction.restore,
      _service.restoreProvider(id),
      (outcome) {
        _lastRestore = outcome;
        return {'status': outcome.status};
      },
    );
    if (ok) _afterMove(id);
    return ok;
  }

  Future<bool> feature(SalonId id, bool featured) => _act(
    id,
    AdminSalonAction.feature,
    _service.featureProvider(id, featured),
    _whole,
  );

  /// The salon may have gone on- or offline: the count and, while it is the
  /// one held, both reads.
  void _afterMove(SalonId id) {
    unawaited(_validationCount?.load());
    if (id == _id) _readAgain(id);
  }

  static Map<String, dynamic> _whole(Map<String, dynamic> updated) => updated;

  /// [patch] turns the answer into the fields the salon takes. Completes with
  /// whether the server did it — false once the session ended.
  Future<bool> _act<T extends Object>(
    SalonId id,
    AdminSalonAction action,
    Future<ApiResponse<T>> call,
    Map<String, dynamic> Function(T data) patch,
  ) async {
    final epoch = _epoch;
    final turn = _begin(id, action);
    try {
      final res = await call;
      // The session ended meanwhile: the answer is the last session's.
      if (epoch != _epoch) return false;
      final data = res.success ? res.data : null;
      // Another salon is held: the answer is not its own.
      if (id != _id) return data != null;
      if (data == null) {
        _actionError = res.error ?? kGenericErrorMessage;
        return false;
      }
      final fields = patch(data);
      if (_provider != null) _provider = {..._provider!, ...fields};
      return true;
    } finally {
      _end(turn);
    }
  }

  /// [id]'s action starts; null when another salon is held, whose bar it
  /// does not busy.
  int? _begin(SalonId id, AdminSalonAction action) {
    if (id != _id) return null;
    _acting = action;
    _actionError = null;
    notifyListeners();
    return ++_actSeq;
  }

  void _end(int? turn) {
    if (turn != _actSeq) return;
    _acting = null;
    _paymentUnconfirmed = false;
    notifyListeners();
  }

  void _dropAction() {
    _actSeq++;
    _acting = null;
    _actionError = null;
    _lastRestore = null;
    _paymentUnconfirmed = false;
  }

  /// « Marquer payé » (§2.7 steps 5–10): records [months] with the paid-until
  /// date held, which is the one the page and the dialog show, and completes
  /// once everything about it is known. When the date had changed, or when
  /// nothing answered, the offer is read again inside this same call.
  ///
  /// **What the store holds after each outcome:**
  /// - [PaymentRecorded]: the answer's offer, no doubt; both reads are asked
  ///   again;
  /// - [PaymentFoundRecorded]: the offer read again, no doubt; the salon is
  ///   asked again;
  /// - [PaymentDateChanged]: the offer read again;
  /// - [PaymentDateUnread], [PaymentNotSeen], [PaymentUnanswered]: the offer
  ///   it had, and [offerInDoubt];
  /// - [PaymentNotPayable]: what [paymentBlock] is read from;
  /// - [PaymentNoOffer]: no offer; both reads are asked again;
  /// - [PaymentSalonGone]: no salon, [errorCode] `not_found`;
  /// - [PaymentRefused]: nothing changed;
  /// - [PaymentSessionEnded]: nothing but [latePayment], and both reads are
  ///   asked again when the next session holds the same salon.
  ///
  /// One payment at a time per salon: a second one sends nothing while the
  /// first is out.
  ///
  /// When another salon is held by the time it ends, nothing is written and
  /// [AdminPaymentOutcome.whenLeft] is what there is to say.
  Future<AdminPaymentOutcome> markPaid(
    SalonId id, {
    required int months,
    String? note,
  }) async {
    // An earlier payment of this page may have been recorded.
    final inDoubt =
        id == _id && _offerInDoubt?.cause == OfferDoubtCause.lostPayment;
    final block = id == _id ? paymentBlock : AdminPaymentBlock.reading;
    if (block != null) return PaymentNotPayable(block, inDoubt: inDoubt);
    if (!_paymentsOut.add(id)) {
      return const PaymentNotPayable(AdminPaymentBlock.reading, inDoubt: true);
    }

    final epoch = _epoch;
    final before = _offer!;
    final sent = before.paidUntilRaw;
    final wasOnline = _provider?['status'] == 'active';
    final refused = inDoubt
        ? AdminPaymentResult.unanswered
        : AdminPaymentResult.refused;
    final turn = _begin(id, AdminSalonAction.pay);
    try {
      final res = await _service.markSubscriptionPaid(
        id,
        months: months,
        note: note,
        expectedPaidUntil: sent,
      );
      final code = res.code;
      final recorded = res.success ? res.data : null;
      final lost = recorded == null && paymentInDoubt(code);
      if (epoch != _epoch) {
        return _afterSession(
          id,
          recorded != null
              ? AdminPaymentResult.recorded
              : lost
              ? AdminPaymentResult.unanswered
              : refused,
        );
      }

      if (recorded != null) {
        final outcome = PaymentRecorded(
          recorded,
          before.unpublishedForBilling && !recorded.unpublishedForBilling
              ? AdminPaidSalon.backOnline
              : wasOnline
              ? AdminPaidSalon.online
              : AdminPaidSalon.offline,
        );
        unawaited(_validationCount?.load());
        if (id != _id) return outcome;
        _offer = recorded;
        _offerInDoubt = null;
        _statusOutdated = outcome.salon == AdminPaidSalon.backOnline;
        _readAgain(id);
        return outcome;
      }

      if (lost) {
        if (id != _id) return const PaymentUnanswered();
        _offerInDoubt = OfferDoubt(sent, OfferDoubtCause.lostPayment);
        // Its dialog is gone when the salon was left and opened again.
        _paymentUnconfirmed = turn == _actSeq;
        final reading = _readView(id);
        notifyListeners();
        final read = await reading;
        if (epoch != _epoch) {
          return _afterSession(id, AdminPaymentResult.unanswered);
        }
        if (id != _id || !read) return const PaymentUnanswered();
        return _afterDoubt(id, sent);
      }

      final refusal = PaymentRefused(
        code!,
        res.error ?? kGenericErrorMessage,
        whenLeft: refused,
      );
      if (id != _id) return refusal;
      switch (code) {
        case 'paid_until_changed':
          final read = await _readView(id);
          if (epoch != _epoch) return _afterSession(id, refused);
          if (id != _id) return refusal;
          if (!read) {
            _offerInDoubt = OfferDoubt(
              sent,
              inDoubt
                  ? OfferDoubtCause.lostPayment
                  : OfferDoubtCause.unreadDate,
            );
            return PaymentDateUnread(inDoubt: inDoubt);
          }
          if (inDoubt) return _afterDoubt(id, sent);
          final block = paymentBlock;
          return block == null
              ? const PaymentDateChanged()
              : PaymentNotPayable(block, inDoubt: false);
        case 'no_offer':
          _offer = null;
          _offerInDoubt = null;
          _readAgain(id);
          return const PaymentNoOffer();
        case 'not_found':
          _letGo(res.error);
          _readAgain(id);
          return const PaymentSalonGone();
        case 'unauthorized' when !await _service.hasSession():
          // The refusal that ended the session: the dialog goes with its
          // page, and could not say it.
          return _afterSession(id, refused);
        default:
          return refusal;
      }
    } finally {
      _paymentsOut.remove(id);
      _end(turn);
      // The salon was left and opened again: [acting] was this payment's.
      if (turn != _actSeq && id == _id && !_disposed) notifyListeners();
    }
  }

  /// A payment is in doubt and the offer was read again: what its date says.
  AdminPaymentOutcome _afterDoubt(SalonId id, String? sent) {
    final block = paymentBlock;
    if (block != null) return PaymentNotPayable(block, inDoubt: true);
    final offer = _offer!;
    if (AdminSalonOffer.samePaidUntil(offer.paidUntilRaw, sent)) {
      return const PaymentNotSeen();
    }
    final date = offer.paidUntil;
    // The date was taken away: no payment does that, so nothing is known.
    if (date == null) return const PaymentUnanswered();
    unawaited(_validationCount?.load());
    unawaited(_readSalon(id, quiet: true));
    return PaymentFoundRecorded(date);
  }

  PaymentSessionEnded _afterSession(SalonId id, AdminPaymentResult result) {
    if (!_disposed) {
      _latePayment = (id: id, result: result);
      // The next session holds this salon, as it was read while the payment
      // was still out.
      if (id == _id) _readAgain(id);
      notifyListeners();
    }
    return PaymentSessionEnded(result);
  }

  /// The session ended (§6): nothing of it stays — the salon, its bookings,
  /// its offer, its request, its owner's contact — and an answer still out is
  /// nobody's. [latePayment] stays, and the ids of the payments still out:
  /// they name nobody.
  void clear() {
    _epoch++;
    _id = null;
    _isLoading = false;
    _error = null;
    _errorCode = null;
    _provider = null;
    _bookings = null;
    _dropView();
    _dropAction();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++; // an answer still out is nobody's
    _actSeq++;
    _salonSeq++;
    _viewSeq++;
    _sessionEnd.dispose();
    super.dispose();
  }
}
