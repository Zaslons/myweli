import 'package:equatable/equatable.dart';
import '../core/utils/salon_id.dart';

enum AppointmentStatus { pending, confirmed, cancelled, completed, noShow }

/// The number the client of a booking gave on their account, for its salon to
/// reach them (decision 297 — docs/design/client-phone-for-salon.md §3.2).
///
/// The number and whether it was proven travel together: an unproven one is
/// shown as such, so the salon checks who it is speaking to.
class ClientContact extends Equatable {
  const ClientContact({required this.phone, required this.verified});

  final String phone;
  final bool verified;

  /// Null for anything but `{phone: "…", verified: …}`: a booking must open
  /// whatever this says. « Proven » is the server's plain `true`, and nothing
  /// else.
  static ClientContact? tryParse(Object? json) {
    if (json is! Map) return null;
    final phone = json['phone'];
    if (phone is! String || phone.isEmpty) return null;
    return ClientContact(phone: phone, verified: json['verified'] == true);
  }

  Map<String, dynamic> toJson() => {'phone': phone, 'verified': verified};

  @override
  List<Object?> get props => [phone, verified];
}

/// A service of a booking and the name it had when it was booked, kept with the
/// booking (`serviceLines` in the contract) so that it outlives the service
/// (docs/design/pro-booking-names-services.md §3.2).
class BookedService extends Equatable {
  const BookedService({required this.serviceId, required this.name});

  final String serviceId;
  final String name;

  /// The readable lines of [json], in order. A booking opens whatever this
  /// says: a line that names no service, or gives it no name, keeps nothing.
  static List<BookedService> listFrom(Object? json) => [
    if (json is List)
      for (final line in json)
        if (line case {
          'serviceId': final String id,
          'name': final String name,
        } when name.trim().isNotEmpty)
          BookedService(serviceId: id, name: name),
  ];

  Map<String, dynamic> toJson() => {'serviceId': serviceId, 'name': name};

  @override
  List<Object?> get props => [serviceId, name];
}

class Appointment extends Equatable {
  final String id;
  final String userId;
  final SalonId providerId;
  final List<String> serviceIds;

  /// The names [serviceIds] had when they were booked. Empty on a booking made
  /// before 2026-11-26, which kept none. MyWeli Pro reads them through
  /// `bookedServiceNames`; the client app's own names are [serviceNames].
  final List<BookedService> serviceLines;
  final String? artistId; // The artist assigned to this appointment
  final DateTime appointmentDate;
  final AppointmentStatus status;
  final double totalPrice;
  final double depositAmount;
  final double balanceDue;

  /// Snapshot of the provider's cancellation window (hours) at booking time, so
  /// the policy that governs this appointment can't change underneath the user.
  final int cancellationWindowHours;

  /// Walk-in client details for a manually-entered booking (no app account).
  /// Null for bookings made by an app user.
  final String? clientName;

  /// Who the booking is FOR, as the salon should see it (A13).
  ///
  /// **Not the same field as [clientName], deliberately.** `clientName` is the
  /// name the SALON typed on a manually-created booking — the pro app gates its
  /// « Réservé par votre salon » badge on it being non-null — and the backend writes
  /// it as `null` for every app-originated booking. So the pro app rendered the
  /// literal « Client » for every booking made through the consumer app.
  ///
  /// The backend resolves this one from the salon's own client record, which is
  /// written at booking time and anonymised when the user erases their account.
  /// **Absent when the salon may not see it**: it is stripped together with
  /// `clientPhone` on off-day bookings for an own-scope Collaborateur.
  final String? clientDisplayName;

  /// The number the SALON typed, on a booking it entered itself. Null for
  /// every booking made by a client: it is the key of a guest's card, so a
  /// client's own number never enters it. [clientContact] is theirs.
  final String? clientPhone;

  /// PROVIDER VIEW OF ONE BOOKING ONLY (`ProServiceInterface.getAppointment`):
  /// no list carries it. Null when there is none to give.
  final ClientContact? clientContact;
  final String? notes;

  /// Proof-of-deposit screenshot the client optionally attached (the deposit is
  /// paid directly to the salon; Myweli doesn't process it).
  final String? depositScreenshotUrl;
  final DateTime createdAt;

  /// PROVIDER VIEW ONLY (module clients C1): the salon-client row this booking
  /// resolves to, and the client's no-show count at this salon (the badge —
  /// neutral at 1, red from 2). Null on consumer payloads.
  final String? salonClientId;
  final int? clientNoShowCount;

  /// Journal J1b: the in-day « Client arrivé » stamp + total service duration
  /// (for grid geometry). Provider-view/enriched fields.
  final DateTime? arrivedAt;
  final int? durationMinutes;

  /// Multi-pays MP2 (multi-pays-end-version.md §3–4): the record's stamped
  /// currency + the salon's market facts enriched onto consumer reads —
  /// every display renders the SALON's clock and currency.
  final String? currency;
  final String? providerTimezone;
  final String? providerCurrency;

  /// The SALON's own facts, enriched onto consumer reads
  /// (`salon-state-and-refusals.md` §5, Decision C).
  ///
  /// **Why they are here and not fetched.** Rendering a booking used to mean a
  /// second call to the public `GET /providers/{id}` — this screen alone made
  /// six — and that route stops serving a salon that is `draft` or
  /// `suspended`. A client's own booking is authenticated data about a salon
  /// they have a relationship with, so the endpoint that owns the
  /// relationship serves the facts instead. Nothing here is fetched twice, and
  /// nothing here disappears when the salon leaves the public listing.
  ///
  /// [providerStatus] is the one that changes behaviour rather than text: it
  /// is why « Réserver à nouveau » and « Reporter » can be withheld for a
  /// salon that would refuse them, instead of offering a button that fails.
  final String? providerName;
  final String? providerSlug;
  final String? providerStatus;
  final String? providerPhone;
  final String? providerWhatsapp;
  final String? providerAddress;
  final String? providerCountryCode;

  /// The salon's place and cover (A2, appointment-detail-complete.md §2.1),
  /// read live by the server. The position is a pair — both set or both null —
  /// so « Itinéraire » never gets half a coordinate. The photo is null for a
  /// salon that is not live: a stopped salon's cover reaches nobody.
  final double? providerLatitude;
  final double? providerLongitude;
  final String? providerCommune;
  final String? providerCity;
  final String? providerPhotoUrl;
  final String? artistName;

  /// The specialist's name **kept with the booking** (`artistNameKept` in the
  /// contract): written by the server with [artistId], when the booking was
  /// made or given to them. Not [artistName], the LIVE roster name a read
  /// adds.
  ///
  /// The stored row carries it, so a write's answer does. It is read for one
  /// thing: a write's answer that says ANOTHER specialist than the booking
  /// held here, where the live name is not known yet ([completedFrom]). No
  /// screen reads it: a read shows the live name, as before
  /// (docs/design/booking-reads-and-answers.md §0, answer 2).
  final String? artistNameKept;
  final List<String> serviceNames;
  final String? depositMobileMoneyOperator;
  final String? depositMobileMoneyNumber;

  /// The salon's booking window (A14d), so the reschedule picker asks the
  /// salon's own rule instead of falling back to a year. The server
  /// substitutes the documented defaults, so these are never null on a
  /// consumer read.
  final int? providerBookingHorizonDays;
  final int? providerMinimumNoticeMinutes;

  /// Is the salon still taking appointments?
  ///
  /// **The NULL trap, said once.** A salon with no stored status is live —
  /// seeded salons carry no `status` and Postgres reads NULL as active — and
  /// a pre-enrichment payload has no field at all. Spelling this
  /// `providerStatus == 'active'` at a call site would hide « Réserver à
  /// nouveau » on every one of them. There is exactly one place to get it
  /// wrong, and it is here.
  bool get salonIsLive => providerStatus == null || providerStatus == 'active';

  /// Does the booking carry the salon's position?
  bool get hasPosition => providerLatitude != null && providerLongitude != null;

  /// Did the salon enter this booking itself (a walk-in or a phone booking)?
  ///
  /// The server stores those under `userId: 'manual'`
  /// (`booking_service.dart`), and the web reads exactly that
  /// (`web/lib/bff.ts`). The app used to guess from `clientName != null`,
  /// which misses a booking the salon typed without a name
  /// (appointment-detail-complete.md §1).
  bool get isSalonEntered => userId == 'manual';

  /// [notes] as it is read: without the blanks around it, and null when only
  /// blanks were typed. The client app sends the field as it was left.
  String? get writtenNote {
    final written = notes?.trim() ?? '';
    return written.isEmpty ? null : written;
  }

  const Appointment({
    required this.id,
    required this.userId,
    required this.providerId,
    required this.serviceIds,
    this.serviceLines = const [],
    this.artistId,
    required this.appointmentDate,
    required this.status,
    required this.totalPrice,
    this.depositAmount = 0,
    this.balanceDue = 0,
    this.cancellationWindowHours = 24,
    this.clientName,
    this.clientDisplayName,
    this.clientPhone,
    this.clientContact,
    this.notes,
    this.depositScreenshotUrl,
    required this.createdAt,
    this.salonClientId,
    this.clientNoShowCount,
    this.arrivedAt,
    this.durationMinutes,
    this.currency,
    this.providerTimezone,
    this.providerCurrency,
    this.providerName,
    this.providerSlug,
    this.providerStatus,
    this.providerPhone,
    this.providerWhatsapp,
    this.providerAddress,
    this.providerCountryCode,
    this.providerLatitude,
    this.providerLongitude,
    this.providerCommune,
    this.providerCity,
    this.providerPhotoUrl,
    this.artistName,
    this.artistNameKept,
    this.serviceNames = const [],
    this.depositMobileMoneyOperator,
    this.depositMobileMoneyNumber,
    this.providerBookingHorizonDays,
    this.providerMinimumNoticeMinutes,
  });

  @override
  List<Object?> get props => [
    id,
    userId,
    providerId,
    serviceIds,
    serviceLines,
    artistId,
    appointmentDate,
    status,
    totalPrice,
    depositAmount,
    balanceDue,
    cancellationWindowHours,
    clientName,
    clientDisplayName,
    clientPhone,
    clientContact,
    notes,
    depositScreenshotUrl,
    createdAt,
    salonClientId,
    clientNoShowCount,
    arrivedAt,
    durationMinutes,
    currency,
    providerTimezone,
    providerCurrency,
    providerName,
    providerSlug,
    providerStatus,
    providerPhone,
    providerWhatsapp,
    providerAddress,
    providerCountryCode,
    providerLatitude,
    providerLongitude,
    providerCommune,
    providerCity,
    providerPhotoUrl,
    artistName,
    artistNameKept,
    serviceNames,
    depositMobileMoneyOperator,
    depositMobileMoneyNumber,
    providerBookingHorizonDays,
    providerMinimumNoticeMinutes,
  ];

  Appointment copyWith({
    String? id,
    String? userId,
    SalonId? providerId,
    List<String>? serviceIds,
    List<BookedService>? serviceLines,
    String? artistId,
    DateTime? appointmentDate,
    AppointmentStatus? status,
    double? totalPrice,
    double? depositAmount,
    double? balanceDue,
    int? cancellationWindowHours,
    String? clientName,
    String? clientDisplayName,
    String? clientPhone,
    ClientContact? clientContact,
    // What a list may keep of the one booking « Détails » read.
    bool clearClientContact = false,
    String? notes,
    String? depositScreenshotUrl,
    DateTime? createdAt,
    String? salonClientId,
    int? clientNoShowCount,
    DateTime? arrivedAt,
    int? durationMinutes,
    String? currency,
    String? providerTimezone,
    String? providerCurrency,
    String? providerName,
    String? providerSlug,
    String? providerStatus,
    String? providerPhone,
    String? providerWhatsapp,
    String? providerAddress,
    String? providerCountryCode,
    double? providerLatitude,
    double? providerLongitude,
    String? providerCommune,
    String? providerCity,
    String? providerPhotoUrl,
    String? artistName,
    String? artistNameKept,
    List<String>? serviceNames,
    String? depositMobileMoneyOperator,
    String? depositMobileMoneyNumber,
    int? providerBookingHorizonDays,
    int? providerMinimumNoticeMinutes,
  }) {
    return Appointment(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      providerId: providerId ?? this.providerId,
      serviceIds: serviceIds ?? this.serviceIds,
      serviceLines: serviceLines ?? this.serviceLines,
      artistId: artistId ?? this.artistId,
      appointmentDate: appointmentDate ?? this.appointmentDate,
      status: status ?? this.status,
      totalPrice: totalPrice ?? this.totalPrice,
      depositAmount: depositAmount ?? this.depositAmount,
      balanceDue: balanceDue ?? this.balanceDue,
      cancellationWindowHours:
          cancellationWindowHours ?? this.cancellationWindowHours,
      clientName: clientName ?? this.clientName,
      clientDisplayName: clientDisplayName ?? this.clientDisplayName,
      clientPhone: clientPhone ?? this.clientPhone,
      clientContact: clearClientContact
          ? null
          : clientContact ?? this.clientContact,
      notes: notes ?? this.notes,
      depositScreenshotUrl: depositScreenshotUrl ?? this.depositScreenshotUrl,
      createdAt: createdAt ?? this.createdAt,
      salonClientId: salonClientId ?? this.salonClientId,
      clientNoShowCount: clientNoShowCount ?? this.clientNoShowCount,
      arrivedAt: arrivedAt ?? this.arrivedAt,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      currency: currency ?? this.currency,
      providerTimezone: providerTimezone ?? this.providerTimezone,
      providerCurrency: providerCurrency ?? this.providerCurrency,
      providerName: providerName ?? this.providerName,
      providerSlug: providerSlug ?? this.providerSlug,
      providerStatus: providerStatus ?? this.providerStatus,
      providerPhone: providerPhone ?? this.providerPhone,
      providerWhatsapp: providerWhatsapp ?? this.providerWhatsapp,
      providerAddress: providerAddress ?? this.providerAddress,
      providerCountryCode: providerCountryCode ?? this.providerCountryCode,
      providerLatitude: providerLatitude ?? this.providerLatitude,
      providerLongitude: providerLongitude ?? this.providerLongitude,
      providerCommune: providerCommune ?? this.providerCommune,
      providerCity: providerCity ?? this.providerCity,
      providerPhotoUrl: providerPhotoUrl ?? this.providerPhotoUrl,
      artistName: artistName ?? this.artistName,
      artistNameKept: artistNameKept ?? this.artistNameKept,
      serviceNames: serviceNames ?? this.serviceNames,
      depositMobileMoneyOperator:
          depositMobileMoneyOperator ?? this.depositMobileMoneyOperator,
      depositMobileMoneyNumber:
          depositMobileMoneyNumber ?? this.depositMobileMoneyNumber,
      providerBookingHorizonDays:
          providerBookingHorizonDays ?? this.providerBookingHorizonDays,
      providerMinimumNoticeMinutes:
          providerMinimumNoticeMinutes ?? this.providerMinimumNoticeMinutes,
    );
  }

  /// This booking as a WRITE answered it, completed from [held], the same
  /// booking as the app held it (docs/design/booking-write-answers.md §4.1).
  ///
  /// The server answers a move, a cancellation and a deposit proof with the
  /// stored row. The salon's facts are added by its two read routes only
  /// (`withProviderFacts`). Laid as it came over the booking held, a move's
  /// answer left a page that named « Salon », had lost its address, its
  /// numbers and its services, showed the hour on Abidjan's clock and opened
  /// the deposit on no account to pay (BACKLOG B12.17).
  ///
  /// - **What the row stores is the answer's**, empty or not: the time, the
  ///   status, the proof, the specialist's id, the prices.
  /// - **A fact of the salon the answer says is the answer's; one it does
  ///   not say stays as [held] has it.** No fact is taken away here, the
  ///   specialist's name below apart: a server that one day answers some of
  ///   the facts on a write, or all of them, is believed for each one it
  ///   says.
  /// - **The specialist's name stays only while the specialist is the same.**
  ///   Given to someone else meanwhile, the name is the one the answer KEEPS
  ///   with the booking ([artistNameKept], written with the new specialist's
  ///   id), until a read brings the live one; and none where the answer
  ///   keeps none. No name is better than the wrong one. The row
  ///   « Spécialiste » went from the page there (BACKLOG B12.18).
  /// - **The duration is the answer's when it has one:** a read fills it in
  ///   from the catalogue only where the row stores none.
  ///
  /// **What it cannot tell:** « not said » from « none ». A fact the salon
  /// removed since the last read stays as held until the next read, whatever
  /// a write answers. The booking parsed no longer knows which fields the
  /// answer carried (docs/design/booking-write-answers.md §10).
  ///
  /// The facts kept are those of
  /// `docs/design/fixtures/appointment-read-facts.json`: the app's test
  /// (`appointment_write_answer_test.dart`) fails when one of that list is
  /// not kept.
  Appointment completedFrom(Appointment held) {
    assert(id == held.id, 'another booking: $id is not ${held.id}');
    return copyWith(
      providerName: providerName ?? held.providerName,
      providerSlug: providerSlug ?? held.providerSlug,
      providerStatus: providerStatus ?? held.providerStatus,
      providerPhone: providerPhone ?? held.providerPhone,
      providerWhatsapp: providerWhatsapp ?? held.providerWhatsapp,
      providerAddress: providerAddress ?? held.providerAddress,
      providerLatitude: providerLatitude ?? held.providerLatitude,
      providerLongitude: providerLongitude ?? held.providerLongitude,
      providerCommune: providerCommune ?? held.providerCommune,
      providerCity: providerCity ?? held.providerCity,
      providerPhotoUrl: providerPhotoUrl ?? held.providerPhotoUrl,
      providerCountryCode: providerCountryCode ?? held.providerCountryCode,
      providerTimezone: providerTimezone ?? held.providerTimezone,
      providerCurrency: providerCurrency ?? held.providerCurrency,
      depositMobileMoneyOperator:
          depositMobileMoneyOperator ?? held.depositMobileMoneyOperator,
      depositMobileMoneyNumber:
          depositMobileMoneyNumber ?? held.depositMobileMoneyNumber,
      artistName:
          artistName ??
          (artistId == held.artistId
              ? held.artistName
              : (artistId == null ? null : artistNameKept)),
      serviceNames: serviceNames.isNotEmpty ? serviceNames : held.serviceNames,
      providerBookingHorizonDays:
          providerBookingHorizonDays ?? held.providerBookingHorizonDays,
      providerMinimumNoticeMinutes:
          providerMinimumNoticeMinutes ?? held.providerMinimumNoticeMinutes,
      durationMinutes: durationMinutes ?? held.durationMinutes,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'providerId': providerId,
      'serviceIds': serviceIds,
      if (serviceLines.isNotEmpty)
        'serviceLines': serviceLines.map((l) => l.toJson()).toList(),
      'artistId': artistId,
      'appointmentDate': appointmentDate.toIso8601String(),
      'status': status.name,
      'totalPrice': totalPrice,
      'depositAmount': depositAmount,
      'balanceDue': balanceDue,
      'cancellationWindowHours': cancellationWindowHours,
      'clientName': clientName,
      'clientDisplayName': clientDisplayName,
      'clientPhone': clientPhone,
      if (clientContact != null) 'clientContact': clientContact!.toJson(),
      'notes': notes,
      'depositScreenshotUrl': depositScreenshotUrl,
      'createdAt': createdAt.toIso8601String(),
      if (salonClientId != null) 'salonClientId': salonClientId,
      if (clientNoShowCount != null) 'clientNoShowCount': clientNoShowCount,
      if (arrivedAt != null) 'arrivedAt': arrivedAt!.toIso8601String(),
      if (durationMinutes != null) 'durationMinutes': durationMinutes,
      if (currency != null) 'currency': currency,
      if (providerTimezone != null) 'providerTimezone': providerTimezone,
      if (providerCurrency != null) 'providerCurrency': providerCurrency,
      if (providerName != null) 'providerName': providerName,
      if (providerSlug != null) 'providerSlug': providerSlug,
      if (providerStatus != null) 'providerStatus': providerStatus,
      if (providerPhone != null) 'providerPhone': providerPhone,
      if (providerWhatsapp != null) 'providerWhatsapp': providerWhatsapp,
      if (providerAddress != null) 'providerAddress': providerAddress,
      if (providerCountryCode != null)
        'providerCountryCode': providerCountryCode,
      if (providerLatitude != null) 'providerLatitude': providerLatitude,
      if (providerLongitude != null) 'providerLongitude': providerLongitude,
      if (providerCommune != null) 'providerCommune': providerCommune,
      if (providerCity != null) 'providerCity': providerCity,
      if (providerPhotoUrl != null) 'providerPhotoUrl': providerPhotoUrl,
      if (artistName != null) 'artistName': artistName,
      if (artistNameKept != null) 'artistNameKept': artistNameKept,
      if (serviceNames.isNotEmpty) 'serviceNames': serviceNames,
      if (depositMobileMoneyOperator != null)
        'depositMobileMoneyOperator': depositMobileMoneyOperator,
      if (depositMobileMoneyNumber != null)
        'depositMobileMoneyNumber': depositMobileMoneyNumber,
      if (providerBookingHorizonDays != null)
        'providerBookingHorizonDays': providerBookingHorizonDays,
      if (providerMinimumNoticeMinutes != null)
        'providerMinimumNoticeMinutes': providerMinimumNoticeMinutes,
    };
  }

  factory Appointment.fromJson(Map<String, dynamic> json) {
    return Appointment(
      id: json['id'] as String,
      userId: json['userId'] as String,
      providerId: SalonId(json['providerId'] as String),
      serviceIds: List<String>.from(json['serviceIds'] as List),
      serviceLines: BookedService.listFrom(json['serviceLines']),
      artistId: json['artistId'] as String?,
      appointmentDate: DateTime.parse(json['appointmentDate'] as String),
      status: AppointmentStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => AppointmentStatus.pending,
      ),
      totalPrice: (json['totalPrice'] as num).toDouble(),
      depositAmount: (json['depositAmount'] as num?)?.toDouble() ?? 0,
      balanceDue: (json['balanceDue'] as num?)?.toDouble() ?? 0,
      cancellationWindowHours: json['cancellationWindowHours'] as int? ?? 24,
      clientName: json['clientName'] as String?,
      clientDisplayName: json['clientDisplayName'] as String?,
      clientPhone: json['clientPhone'] as String?,
      clientContact: ClientContact.tryParse(json['clientContact']),
      notes: json['notes'] as String?,
      depositScreenshotUrl: json['depositScreenshotUrl'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      salonClientId: json['salonClientId'] as String?,
      clientNoShowCount: (json['clientNoShowCount'] as num?)?.toInt(),
      arrivedAt: json['arrivedAt'] == null
          ? null
          : DateTime.tryParse(json['arrivedAt'] as String),
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      currency: json['currency'] as String?,
      providerTimezone: json['providerTimezone'] as String?,
      providerCurrency: json['providerCurrency'] as String?,
      providerName: json['providerName'] as String?,
      providerSlug: json['providerSlug'] as String?,
      providerStatus: json['providerStatus'] as String?,
      providerPhone: json['providerPhone'] as String?,
      providerWhatsapp: json['providerWhatsapp'] as String?,
      providerAddress: json['providerAddress'] as String?,
      providerCountryCode: json['providerCountryCode'] as String?,
      providerLatitude: (json['providerLatitude'] as num?)?.toDouble(),
      providerLongitude: (json['providerLongitude'] as num?)?.toDouble(),
      providerCommune: json['providerCommune'] as String?,
      providerCity: json['providerCity'] as String?,
      providerPhotoUrl: json['providerPhotoUrl'] as String?,
      artistName: json['artistName'] as String?,
      artistNameKept: json['artistNameKept'] as String?,
      serviceNames: List<String>.from(
        (json['serviceNames'] as List?) ?? const [],
      ),
      depositMobileMoneyOperator: json['depositMobileMoneyOperator'] as String?,
      depositMobileMoneyNumber: json['depositMobileMoneyNumber'] as String?,
      providerBookingHorizonDays: (json['providerBookingHorizonDays'] as num?)
          ?.toInt(),
      providerMinimumNoticeMinutes:
          (json['providerMinimumNoticeMinutes'] as num?)?.toInt(),
    );
  }
}
