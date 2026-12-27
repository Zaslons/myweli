import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/constants/salon_validation_copy.dart';
import '../../core/di/dependency_injection.dart';
import '../../core/utils/app_clock.dart';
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
import '../../models/provider_user.dart';
import '../../models/revenue_analytics.dart';
import '../../models/review_summary.dart';
import '../../models/salon_membership_info.dart';
import '../../models/salon_subscription.dart';
import '../../models/salon_validation.dart';
import '../../models/service.dart';
import '../../models/team_member.dart';
import '../interfaces/pro_service_interface.dart';
import 'mock_data.dart';
import 'mock_ids.dart';
import 'mock_revenue.dart';
import 'mock_session.dart';
import 'mock_subscription_service.dart';

class MockProService implements ProServiceInterface {
  /// The current mock session's ACTIVE roster row, or null for owners /
  /// signed-out (access R4b — role-aware mock world). Resolved through the
  /// auth service like the real backend resolves through the token.
  Future<TeamMember?> _currentMemberRow() async {
    final ProviderUser? account;
    try {
      account = await serviceLocator.authService.getCurrentProvider();
    } catch (_) {
      // Locator not wired (isolated unit tests) → owner-shaped world.
      return null;
    }
    if (account == null || account.providerId != null) return null;
    for (final m in MockData.teamMembers) {
      if (m.status != TeamMemberStatus.active) continue;
      if (m.accountId == account.id ||
          (account.email != null && m.email == account.email!.toLowerCase())) {
        return m;
      }
    }
    return null;
  }

  /// R6: the account's ACTIVE row inside [salonId] — the owner scalar, an
  /// owner row, or a member row. Null = no active membership there (the
  /// uniform per-salon denial).
  Future<TeamMember?> _rowInSalon(ProviderUser account, SalonId salonId) async {
    for (final m in MockData.teamMembers) {
      if (m.providerId != salonId) continue;
      if (m.status != TeamMemberStatus.active) continue;
      if (m.accountId == account.id ||
          (account.email != null && m.email == account.email!.toLowerCase())) {
        return m;
      }
    }
    return null;
  }

  /// The persisted salon selection (best-effort — isolated unit tests may
  /// run without the locator wired).
  Future<SalonId?> _selection() async {
    try {
      return await serviceLocator.authService.getSelectedProviderSalon();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ApiResponse<void>> reportSalonReview(
    String reviewId, {
    String? reason,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    // The server's rules: a review of the acting salon only.
    final me = await getMyProvider();
    final salon = me.data?.salon;
    if (salon == null) {
      return ApiResponse.error(me.error ?? 'Non connecté', code: me.code);
    }
    final mine = MockData.reviews.any(
      (r) => r.id == reviewId && r.providerId == salon.id,
    );
    return mine
        ? ApiResponse.success(null)
        : ApiResponse.error('Avis introuvable.', code: 'not_found');
  }

  @override
  Future<ApiResponse<MyReviews>> getMyReviews({
    int page = 1,
    int pageSize = 50,
  }) async {
    // Resolve through `getMyProvider` rather than repeating the R6 selection
    // rules — one place decides which salon the caller is acting in, here as
    // on the server.
    final me = await getMyProvider();
    final salon = me.data?.salon;
    if (salon == null) {
      return ApiResponse.error(me.error ?? 'Non connecté', code: me.code);
    }
    final mine = MockData.reviews
        .where((r) => r.providerId == salon.id)
        .toList();
    // The server's summary, computed the server's way (one decimal), from
    // the same reviews — mock realism (salon-reviews-summary.md).
    final avg = mine.isEmpty
        ? 0.0
        : mine.map((r) => r.rating).reduce((a, b) => a + b) / mine.length;
    return ApiResponse.success(
      MyReviews(
        items: mine,
        total: mine.length,
        summary: ReviewSummary(
          average: (avg * 10).round() / 10,
          count: mine.length,
          distribution: {
            for (final star in const [5, 4, 3, 2, 1])
              star: mine.where((r) => r.rating == star).length,
          },
        ),
      ),
    );
  }

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    await Future.delayed(AppConstants.mockDelay);
    final account = await serviceLocator.authService.getCurrentProvider();
    if (account == null) {
      return ApiResponse.error('Non connecté', code: 'unauthorized');
    }

    SalonId resolvedSalonId;
    TeamRole role;
    String? artistId;
    String? artistName;
    final selected = salonId ?? await _selection();
    if (selected != null && selected.isNotEmpty) {
      // R6 explicit selection: an ACTIVE membership there or a UNIFORM
      // per-salon denial (never the sign-out signal — mirrors the backend).
      if (account.providerId == selected) {
        resolvedSalonId = selected;
        role = TeamRole.owner;
      } else {
        final row = await _rowInSalon(account, selected);
        if (row == null) {
          return ApiResponse.error(
            'Action réservée aux membres du salon.',
            code: 'forbidden',
          );
        }
        resolvedSalonId = selected;
        role = row.role;
        artistId = row.artistId;
        artistName = row.artistName;
      }
    } else if (account.providerId != null) {
      resolvedSalonId = account.providerId!;
      role = TeamRole.owner;
    } else {
      final row = await _currentMemberRow();
      if (row == null) {
        // Memberships gone → the revoked signal (mirrors the backend R4a).
        return ApiResponse.error(
          'Votre accès à ce salon a été retiré.',
          code: 'not_a_member',
        );
      }
      resolvedSalonId = row.providerId;
      role = row.role;
      artistId = row.artistId;
      artistName = row.artistName;
    }
    final salonId0 = resolvedSalonId;

    final listed = MockData.providers.firstWhere(
      (p) => p.id == salonId0,
      orElse: () => MockData.providers.first,
    );
    // The salon's lifecycle, as the server holds it (B0.18): a seeded salon
    // carries no status (null reads `active`); a draft or a suspension comes
    // from the store `GET /me/salons` reads too.
    final salon = listed.copyWith(status: MockData.salonStatusOf(listed.id));
    final capabilities = presetCapabilitiesFor(role);
    return ApiResponse.success(
      MyProviderInfo(
        salon: salon,
        membership: ProMembership(
          role: role,
          capabilities: capabilities,
          artistId: artistId,
          artistName: artistName,
          salonId: salon.id,
          salonName: salon.name,
        ),
        // A B0.18 server always sends the key — null while never asked.
        validation: await _validationView(
          salon.id,
          publisher: capabilities.contains(ProCap.salonPublish),
        ),
        validationSent: true,
      ),
    );
  }

  /// The salon side's `validation`, as the server builds it
  /// (`salonValidationViews`, backend salon_validation_view.dart): the full
  /// view — `offerLive` and the admin's note — only for a `salon.publish`
  /// holder; every other member reads the state, its times and the
  /// refusal's code. `offerLive` only for a validated salon that is not live
  /// now. Null while the salon never asked.
  Future<SalonValidation?> _validationView(
    SalonId id, {
    required bool publisher,
  }) async {
    final v = MockData.salonValidations[id];
    if (v == null) return null;
    final notLive = (MockData.salonStatusOf(id) ?? 'active') != 'active';
    final offerLive =
        publisher && v.state == SalonValidationState.approved && notLive
        ? await _hasLiveOffer(id)
        : null;
    final refusal = v.refusal;
    return SalonValidation(
      state: v.state,
      submittedAt: v.submittedAt,
      decidedAt: v.decidedAt,
      wentLive: v.wentLive,
      offerLive: offerLive,
      refusal: refusal == null
          ? null
          : SalonRefusal(
              code: refusal.code,
              isFinal: refusal.isFinal,
              note: publisher ? refusal.note : null,
            ),
    );
  }

  /// The salon holds an offer row that is live (trial, paid, grace) — the
  /// server's `hasLiveOffer`. Null when the offer cannot be read (the
  /// locator not wired in an isolated test): unsaid, as the server leaves it
  /// with no subscription service.
  Future<bool?> _hasLiveOffer(SalonId id) async {
    try {
      final sub = await serviceLocator.subscriptionService.getSalonSubscription(
        id,
      );
      if (sub.success && sub.data != null) return sub.data!.isLive;
      return sub.code == 'no_offer' ? false : null;
    } catch (_) {
      return null;
    }
  }

  /// Salons the account OWNS in the mock world: the scalar link ∪ active
  /// owner rows (the R6 mirror of the backend's owned set).
  Set<SalonId> _ownedSalonIds(ProviderUser account) => {
    if (account.providerId != null) account.providerId!,
    for (final m in MockData.teamMembers)
      if (m.role == TeamRole.owner &&
          m.status == TeamMemberStatus.active &&
          (m.accountId == account.id ||
              (account.email != null &&
                  m.email == account.email!.toLowerCase())))
        m.providerId,
  };

  bool _canAddSalon(ProviderUser account) {
    try {
      final subs = serviceLocator.subscriptionService;
      if (subs is MockSubscriptionService) {
        return subs.hasLiveReseauAmong(_ownedSalonIds(account));
      }
    } catch (_) {
      /* locator not wired (isolated tests) */
    }
    return false;
  }

  @override
  Future<ApiResponse<MySalonsResult>> getMySalons() async {
    await Future.delayed(AppConstants.mockDelay);
    final account = await serviceLocator.authService.getCurrentProvider();
    if (account == null) {
      return ApiResponse.error('Non connecté', code: 'unauthorized');
    }
    final owned = _ownedSalonIds(account);
    // Owned + member ACTIVE rows, joined against the salon list.
    final ids = <SalonId>{...owned};
    final roleById = <SalonId, TeamRole>{
      for (final id in owned) id: TeamRole.owner,
    };
    for (final m in MockData.teamMembers) {
      if (m.status != TeamMemberStatus.active) continue;
      if (m.accountId == account.id ||
          (account.email != null && m.email == account.email!.toLowerCase())) {
        ids.add(m.providerId);
        roleById.putIfAbsent(m.providerId, () => m.role);
      }
    }
    final items = <SalonMembershipInfo>[];
    for (final id in ids) {
      final salon = MockData.providers.where((p) => p.id == id).firstOrNull;
      if (salon == null) continue;
      final role = roleById[id] ?? TeamRole.staff;
      items.add(
        SalonMembershipInfo(
          salonId: id,
          salonName: salon.name,
          role: role,
          salonStatus: MockData.salonStatusOf(id) ?? 'active',
          // B0.18: every row, the owner's full view only on its own salons.
          validation: await _validationView(
            id,
            publisher: presetCapabilitiesFor(
              role,
            ).contains(ProCap.salonPublish),
          ),
          validationSent: true,
          verified: salon.verified,
          // The server prefers the logo over the first gallery photo
          // (salon_directory_service._thumbOf) — mirror it, or the picker
          // renders differently in demo mode than in production.
          imageUrl:
              salon.logoUrl ??
              (salon.imageUrls.isNotEmpty ? salon.imageUrls.first : null),
        ),
      );
    }
    items.sort((a, b) {
      final aOwner = a.isOwner ? 0 : 1;
      final bOwner = b.isOwner ? 0 : 1;
      if (aOwner != bOwner) return aOwner - bOwner;
      return a.salonName.toLowerCase().compareTo(b.salonName.toLowerCase());
    });
    return ApiResponse.success(
      MySalonsResult(items: items, canAddSalon: _canAddSalon(account)),
    );
  }

  @override
  Future<ApiResponse<DashboardStats>> getDashboardStats(
    SalonId providerId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);

    final appointments = MockData.appointments
        .where((a) => a.providerId == providerId)
        .toList();

    // §18/A10 — every one of these five boundaries was the DEVICE's, not the
    // salon's. `DateTime(today.year, today.month, today.day)` builds local
    // midnight, which §18 forbids outright; it is invisible in Abidjan (UTC+0,
    // where the two agree) and wrong in every other wave. `salonDayBoundsUtc`
    // exists for exactly this and had no caller here.
    // THIS salon's timezone, not the default. The first fix routed all five
    // boundaries through the salon-time helpers and omitted `tz:` on every one,
    // so they fell back to `kSalonTz` — correct in Abidjan and wrong in every
    // other wave, which is the exact property the violation had before. The
    // lookup is the one this file already uses at `getJournalDay`.
    final tz = MockData.providers
        .where((p) => p.id == providerId)
        .map((p) => p.timezone)
        .firstOrNull;
    final salon = salonNow(tz: tz);
    final bounds = salonDayBoundsUtc(tz: tz);
    final todayStart = bounds.startUtc;
    final todayEnd = bounds.endUtc;

    final todayAppointments = appointments.where((a) {
      final appDate = a.appointmentDate;
      return appDate.isAfter(todayStart) && appDate.isBefore(todayEnd);
    }).length;

    final pendingRequests = appointments
        .where((a) => a.status == AppointmentStatus.pending)
        .length;

    final todayRevenue = appointments
        .where((a) {
          final appDate = a.appointmentDate;
          return appDate.isAfter(todayStart) &&
              appDate.isBefore(todayEnd) &&
              a.status == AppointmentStatus.confirmed;
        })
        .fold<double>(0, (sum, a) => sum + a.totalPrice);

    // Monday-anchored, from the SALON's weekday — `today.weekday` was the
    // device's, so a salon and its owner on either side of midnight bucketed
    // into different weeks. `salonWallClockToUtc` normalises out-of-range days,
    // so `day - (weekday - 1)` crossing a month is arithmetic, not a special case.
    final weekStart = salonWallClockToUtc(
      salon.year,
      salon.month,
      salon.day - (salon.weekday - 1),
      tz: tz,
    );
    final weekEnd = salonWallClockToUtc(
      salon.year,
      salon.month,
      salon.day - (salon.weekday - 1) + 7,
      tz: tz,
    );
    final weekRevenue = appointments
        .where((a) {
          final appDate = a.appointmentDate;
          return appDate.isAfter(weekStart) &&
              appDate.isBefore(weekEnd) &&
              a.status == AppointmentStatus.confirmed;
        })
        .fold<double>(0, (sum, a) => sum + a.totalPrice);

    final monthStart = salonWallClockToUtc(salon.year, salon.month, 1, tz: tz);
    final monthEnd = salonWallClockToUtc(
      salon.year,
      salon.month + 1,
      1,
      tz: tz,
    );
    final monthRevenue = appointments
        .where((a) {
          final appDate = a.appointmentDate;
          return appDate.isAfter(monthStart) &&
              appDate.isBefore(monthEnd) &&
              a.status == AppointmentStatus.confirmed;
        })
        .fold<double>(0, (sum, a) => sum + a.totalPrice);

    // Field-gate the money figures like the server (R1): absent without
    // finances.view — absence is a valid state, not an error.
    final row = await _currentMemberRow();
    final canSeeMoney =
        row == null ||
        presetCapabilitiesFor(row.role).contains(ProCap.financesView);
    final stats = DashboardStats(
      todayAppointments: todayAppointments,
      pendingRequests: pendingRequests,
      todayRevenue: canSeeMoney ? todayRevenue : null,
      weekRevenue: canSeeMoney ? weekRevenue : null,
      monthRevenue: canSeeMoney ? monthRevenue : null,
      totalAppointments: appointments.length,
    );

    return ApiResponse.success(stats);
  }

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    await Future.delayed(AppConstants.mockDelay);

    var appointments = MockData.appointments
        .where((a) => a.providerId == providerId)
        .toList();

    // T40 mirror: a Collaborateur sees their own artist's bookings only.
    final row = await _currentMemberRow();
    if (row != null && row.role == TeamRole.staff) {
      appointments = appointments
          .where((a) => a.artistId == row.artistId)
          .toList();
    }

    if (status != null) {
      appointments = appointments.where((a) => a.status == status).toList();
    }

    if (startDate != null) {
      appointments = appointments
          .where(
            (a) =>
                a.appointmentDate.isAfter(startDate) ||
                a.appointmentDate.isAtSameMomentAs(startDate),
          )
          .toList();
    }

    if (endDate != null) {
      appointments = appointments
          .where(
            (a) =>
                a.appointmentDate.isBefore(endDate) ||
                a.appointmentDate.isAtSameMomentAs(endDate),
          )
          .toList();
    }

    // The server's order: the latest first.
    appointments.sort((a, b) => b.appointmentDate.compareTo(a.appointmentDate));

    return ApiResponse.success(appointments);
  }

  /// The server's one-booking read, mirrored (client-phone-for-salon.md §3):
  /// a colleague's booking is refused to a Collaborateur, and the client's
  /// number comes from their account, today only for a Collaborateur, until 30
  /// days after the appointment.
  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async {
    await Future<void>.delayed(AppConstants.mockDelay);
    final booking = MockData.appointments
        .where((a) => a.id == appointmentId)
        .firstOrNull;
    if (booking == null) {
      return ApiResponse.error('Rendez-vous introuvable', code: 'not_found');
    }
    final row = await _currentMemberRow();
    final ownOnly = row != null && row.role == TeamRole.staff;
    if (ownOnly && booking.artistId != row.artistId) {
      return ApiResponse.error('Accès refusé', code: 'forbidden');
    }
    final now = AppClock.now();
    final today = isSameSalonDay(booking.appointmentDate, now);
    final inTime = !now.isAfter(
      booking.appointmentDate.add(const Duration(days: 30)),
    );
    final client = MockData.users
        .where((u) => u.id == booking.userId)
        .firstOrNull;
    final phone = client?.phoneNumber ?? '';
    if (phone.isEmpty || !inTime || (ownOnly && !today)) {
      return ApiResponse.success(booking);
    }
    return ApiResponse.success(
      booking.copyWith(
        clientContact: ClientContact(
          phone: phone,
          verified: client!.phoneVerified,
        ),
      ),
    );
  }

  @override
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId) async {
    await Future.delayed(AppConstants.mockDelay);
    // In real implementation, update appointment status
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<String>> depositScreenshotUrl(String appointmentId) async {
    await Future.delayed(AppConstants.mockDelay);
    // A sample image stands in for the signed URL in mock mode.
    return ApiResponse.success(
      'asset:assets/images/providers/salon_excellence_photo.png',
    );
  }

  @override
  Future<ApiResponse<bool>> rejectAppointment(
    String appointmentId,
    String? reason,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    // In real implementation, update appointment status
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<bool>> markAppointmentComplete(
    String appointmentId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    // In real implementation, update appointment status
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<bool>> markNoShow(String appointmentId) async {
    await Future.delayed(AppConstants.mockDelay);
    final index = MockData.appointments.indexWhere(
      (a) => a.id == appointmentId,
    );
    if (index == -1) {
      return ApiResponse.error('Rendez-vous introuvable');
    }
    MockData.appointments[index] = MockData.appointments[index].copyWith(
      status: AppointmentStatus.noShow,
    );
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<Provider>> updateSalonProfile(
    SalonId providerId,
    Map<String, dynamic> changes,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final index = MockData.providers.indexWhere((p) => p.id == providerId);
    if (index == -1) return ApiResponse.error('Salon introuvable');
    final merged = Provider.fromJson({
      ...MockData.providers[index].toJson(),
      ...changes,
    });
    MockData.providers[index] = merged;
    return ApiResponse.success(merged, message: 'Profil enregistré');
  }

  /// The server's publish, mirrored (B0.18 — salon-go-live-approval §3.1):
  /// a REQUEST. In the server's order: a suspension refuses it; the gate's
  /// `offer` key (an offer row that is no longer live) refuses it; then the
  /// validation's state decides —
  ///
  /// | State | Answer |
  /// |---|---|
  /// | already `active` | 200, idempotent |
  /// | never asked, or refused for a reason the salon can fix | the request recorded: `pending` → 202 |
  /// | already `pending` | 202, the same body |
  /// | `approved`, never live (finishing) | 202 |
  /// | `approved`, was live, a live offer row | the republish → `active`, 200 |
  /// | `approved`, was live, no live offer row | 409 `offer` |
  /// | refused for a final reason | 409 `validation_refused_final` |
  ///
  /// **No trial starts here** (§3.6): without an earlier offer choice, the
  /// salon's one trial starts when MyWeli validates it —
  /// [validateSalonForTests] stands in for the admin. The mock does not run
  /// the gate's other steps (it never did): the screen's checklist is the
  /// client's mirror of them.
  @override
  Future<ApiResponse<PublishOutcome>> publishSalon(SalonId providerId) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final status = MockData.salonStatusOf(providerId) ?? 'active';
    if (status == 'suspended') {
      return ApiResponse.error(
        salonSuspendedMessage,
        code: 'provider_suspended',
      );
    }
    // The gate's offer rule (pro-companion-path §3.1): a row that is no
    // longer live (expired) → `offer_required`; no row is never refused for
    // it; a live row passes.
    final subs = serviceLocator.subscriptionService;
    final sub = await subs.getSalonSubscription(providerId);
    final bool offerRowLive;
    if (sub.success && sub.data != null) {
      if (!sub.data!.isLive) {
        return ApiResponse.error(
          publishOfferInactiveMessage,
          code: 'offer_required',
        );
      }
      offerRowLive = true;
    } else if (sub.code == 'no_offer') {
      offerRowLive = false;
    } else {
      return ApiResponse.error(
        sub.error ?? 'La mise en ligne a échoué',
        code: sub.code,
      );
    }

    if (status == 'active') {
      return ApiResponse.success(
        const PublishOutcome.live(),
        message: 'Votre salon est en ligne',
      );
    }
    final current = MockData.salonValidations[providerId];
    switch (current?.state) {
      case null:
        return _recordRequest(providerId);
      case SalonValidationState.refused:
        if (current!.refusal?.isFinal == true) {
          return ApiResponse.error(
            SalonValidationCopy.refusedFinalMessage,
            code: 'validation_refused_final',
          );
        }
        return _recordRequest(providerId);
      case SalonValidationState.approved when current!.wentLive:
        if (!offerRowLive) {
          // The billing pointer: a republish needs a live offer row.
          return ApiResponse.error(
            publishOfferInactiveMessage,
            code: 'offer_required',
          );
        }
        MockData.markLive(providerId); // the republish: active
        return ApiResponse.success(
          const PublishOutcome.live(),
          message: 'Votre salon est en ligne',
        );
      case SalonValidationState.pending ||
          SalonValidationState.approved ||
          SalonValidationState.unknown:
        // Already waiting, or the admin's validation finishing: no second
        // request, the same body.
        return ApiResponse.success(
          PublishOutcome.requested(
            await _validationView(providerId, publisher: true),
          ),
        );
    }
  }

  /// A new request: `pending` from now — the server's upsert, which also
  /// clears a refusal the salon has answered.
  Future<ApiResponse<PublishOutcome>> _recordRequest(SalonId providerId) async {
    MockData.salonValidations[providerId] = SalonValidation(
      state: SalonValidationState.pending,
      wentLive: false,
      submittedAt: AppClock.now(),
    );
    return ApiResponse.success(
      PublishOutcome.requested(
        await _validationView(providerId, publisher: true),
      ),
    );
  }

  /// **Test hook: the admin validates** (`POST
  /// /admin/salons/{id}/validation/approve`, §3.2), from `pending`, from
  /// `refused` (« Refusés »), or to finish an interrupted validation. In the
  /// server's order (salon_validation_service.dart `approve`): a suspension
  /// refuses it (`provider_suspended`); an offer row that is no longer live
  /// refuses it (`incomplete` — the server adds `missing: ['offer']`, which
  /// an `ApiResponse` does not carry; the mock runs no other gate step);
  /// then the decision — a salon not waiting answers
  /// `validation_not_pending`; the salon's one trial if it has no offer row
  /// — insert-if-absent, on the tier derived now (`reseau` when the owner
  /// has another salon on a live Réseau offer), so a website choice keeps
  /// its clock (§3.6); then the salon goes live. Nothing is written before
  /// the decision.
  @visibleForTesting
  Future<ApiResponse<SalonValidation>> validateSalonForTests(
    SalonId providerId,
  ) async {
    if (MockData.salonStatusOf(providerId) == 'suspended') {
      return ApiResponse.error('', code: 'provider_suspended');
    }
    final subs = serviceLocator.subscriptionService;
    final sub = await subs.getSalonSubscription(providerId);
    if (sub.success && sub.data != null && !sub.data!.isLive) {
      return ApiResponse.error('', code: 'incomplete');
    }
    final current = MockData.salonValidations[providerId];
    final waiting =
        current != null &&
        (current.state == SalonValidationState.pending ||
            current.state == SalonValidationState.refused ||
            (current.state == SalonValidationState.approved &&
                !current.wentLive));
    if (!waiting) {
      return ApiResponse.error('', code: 'validation_not_pending');
    }
    if (subs is MockSubscriptionService) {
      subs.startTrialIfAbsent(
        providerId,
        tier: await _defaultTrialTier(providerId, subs),
      );
    }
    final now = AppClock.now();
    final validated = SalonValidation(
      state: SalonValidationState.approved,
      submittedAt: current.submittedAt,
      decidedAt: current.state == SalonValidationState.approved
          ? current.decidedAt
          : now,
      wentLive: true,
    );
    MockData.salonValidations[providerId] = validated;
    MockData.markLive(providerId); // live: `active`
    return ApiResponse.success(validated);
  }

  /// **Test hook: the admin refuses** (`POST
  /// /admin/salons/{id}/validation/refuse`, §3.3), from `pending` only
  /// (`validation_not_pending` otherwise), with the server's input checks
  /// (`invalid_input`, `note_required`, `note_too_long`). The salon stays a
  /// draft — a live one is taken back to `draft`, as the server does after
  /// a rollback.
  @visibleForTesting
  Future<ApiResponse<SalonValidation>> refuseSalonForTests(
    SalonId providerId, {
    required String code,
    String? note,
  }) async {
    final inputError = refusalInputError(code: code, note: note ?? '');
    if (inputError != null) return ApiResponse.error('', code: inputError);
    final current = MockData.salonValidations[providerId];
    if (current == null || current.state != SalonValidationState.pending) {
      return ApiResponse.error('', code: 'validation_not_pending');
    }
    final trimmed = note?.trim();
    final refused = SalonValidation(
      state: SalonValidationState.refused,
      submittedAt: current.submittedAt,
      decidedAt: AppClock.now(),
      wentLive: current.wentLive,
      refusal: SalonRefusal(
        code: code,
        note: trimmed == null || trimmed.isEmpty ? null : trimmed,
        isFinal: kFinalSalonRefusalCodes.contains(code),
      ),
    );
    MockData.salonValidations[providerId] = refused;
    if ((MockData.salonStatusOf(providerId) ?? 'active') == 'active') {
      MockData.salonStatuses[providerId] = 'draft';
    }
    return ApiResponse.success(refused);
  }

  /// The server's default trial tier: `reseau` when the owner already owns
  /// ANOTHER salon on a live Réseau offer (the salon was added under Réseau),
  /// else `pro`.
  Future<SalonTier> _defaultTrialTier(
    SalonId providerId,
    MockSubscriptionService subs,
  ) async {
    ProviderUser? account;
    try {
      account = await serviceLocator.authService.getCurrentProvider();
    } catch (_) {
      account = null; // locator not wired (isolated tests)
    }
    if (account == null) return SalonTier.pro;
    final others = _ownedSalonIds(account)..remove(providerId);
    return subs.hasLiveReseauAmong(others) ? SalonTier.reseau : SalonTier.pro;
  }

  @override
  Future<ApiResponse<void>> deleteProviderAccount() async {
    await Future.delayed(AppConstants.mockDelay);
    return ApiResponse.success(null, message: 'Compte supprimé');
  }

  @override
  Future<ApiResponse<bool>> markArrived(String appointmentId) async {
    await Future.delayed(AppConstants.mockDelay);
    final index = MockData.appointments.indexWhere(
      (a) => a.id == appointmentId,
    );
    if (index == -1) return ApiResponse.error('Rendez-vous introuvable');
    MockData.appointments[index] = MockData.appointments[index].copyWith(
      arrivedAt: AppClock.now(),
    );
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    // Day keys in THIS salon's timezone (multi-pays MP2 mock fidelity).
    final tz = MockData.providers
        .where((p) => p.id == providerId)
        .map((p) => p.timezone)
        .firstOrNull;
    final key = salonDayKey(date, tz: tz);
    final row = await _currentMemberRow();
    final ownArtist = (row != null && row.role == TeamRole.staff)
        ? row.artistId
        : null;
    final all =
        MockData.appointments
            .where((a) => a.providerId == providerId)
            .where((a) => ownArtist == null || a.artistId == ownArtist)
            .where((a) => salonDayKey(a.appointmentDate, tz: tz) == key)
            .toList()
          ..sort((a, b) => a.appointmentDate.compareTo(b.appointmentDate));
    final artistIds = {
      for (final a in all)
        if (a.artistId != null) a.artistId!,
    };
    return ApiResponse.success(
      JournalDay(
        date: key,
        hours: const JournalHours(
          open: '09:00',
          close: '18:00',
          breaks: [JournalBreak(start: '12:30', end: '13:30')],
        ),
        artists: [
          for (final id in artistIds) JournalArtist(id: id, name: 'Artiste'),
        ],
        appointments: all,
      ),
    );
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
    // The mock never loses an answer, so it never sees a retry under the
    // same key: the key is accepted and has nothing to do here.
    await Future.delayed(AppConstants.mockDelay);

    if (serviceIds.isEmpty) {
      return ApiResponse.error('Sélectionnez au moins un service');
    }

    final provider = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    var total = 0.0;
    // The server answers with the booking's length — the sum of its services,
    // 30 when it comes to nothing (`BookingService.bookManual`) — and « Ma
    // journée » draws the new card's end from it before any reload
    // (docs/design/pro-journal-shows-new-booking.md §3).
    var durationMinutes = 0;
    // Kept with the booking, as the server does.
    final lines = <BookedService>[];
    for (final id in serviceIds) {
      final match = provider.services.where((s) => s.id == id);
      if (match.isNotEmpty) {
        lines.add(BookedService(serviceId: id, name: match.first.name));
        total += match.first.price;
        durationMinutes += match.first.durationMinutes;
      }
    }
    if (durationMinutes <= 0) durationMinutes = 30;

    final appointment = Appointment(
      id: MockIds.next('manual'),
      userId: 'manual',
      providerId: providerId,
      serviceIds: serviceIds,
      serviceLines: lines,
      appointmentDate: appointmentDateTime,
      durationMinutes: durationMinutes,
      status: AppointmentStatus.confirmed,
      totalPrice: total,
      // Walk-in / phone booking: no online deposit, paid in person.
      balanceDue: total,
      clientName: (clientName != null && clientName.isNotEmpty)
          ? clientName
          : null,
      clientPhone: (clientPhone != null && clientPhone.isNotEmpty)
          ? clientPhone
          : null,
      notes: notes,
      artistId: artistId,
      createdAt: AppClock.now(),
    );
    MockData.appointments.add(appointment);

    // sendSmsInvite is honoured by the notifications backend (not in the mock).
    return ApiResponse.success(appointment, message: 'Rendez-vous créé');
  }

  @override
  Future<ApiResponse<bool>> rescheduleAppointment(
    String appointmentId,
    DateTime newDateTime,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    // In real implementation, update appointment date
    return ApiResponse.success(true);
  }

  /// The server's refusal in the words `ApiProService._messageFor` gives it.
  ApiResponse<T> _refused<T>(String code) => ApiResponse.error(
    code == 'forbidden'
        ? 'Action non autorisée pour ce salon.'
        : 'Introuvable.',
    code: code,
  );

  // The catalogue lives in `MockData.providers` — one store, so what a Pro
  // writes is what the Pro screens read back and what a client books, as on
  // the server. Every write was a no-op answering success, and the reads
  // were the seed (docs/design/hygiene-batch9.md §2.5).

  int _salonAt(SalonId providerId) =>
      MockData.providers.indexWhere((p) => p.id == providerId);

  void _writeServices(int at, List<Service> services) =>
      MockData.providers[at] = MockData.providers[at].copyWith(
        services: services,
      );

  /// A write by service id acts in the salon the session acts in — the path
  /// salon `ApiProService` sends — and finds the service THERE, or answers
  /// `not_found` (the server's repository looks in the path salon only).
  Future<({int at, int index, String? refusal})> _ownService(
    String serviceId,
  ) async {
    final salonId = await mockActingSalonId();
    if (!await mockCan(salonId, ProCap.catalogueManage)) {
      return (at: -1, index: -1, refusal: 'forbidden');
    }
    final at = _salonAt(salonId);
    final index = at == -1
        ? -1
        : MockData.providers[at].services.indexWhere((s) => s.id == serviceId);
    if (index == -1) {
      return (at: -1, index: -1, refusal: 'not_found');
    }
    return (at: at, index: index, refusal: null);
  }

  @override
  Future<ApiResponse<List<Service>>> getProviderServices(
    SalonId providerId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final at = _salonAt(providerId);
    return ApiResponse.success(
      at == -1 ? <Service>[] : List.of(MockData.providers[at].services),
    );
  }

  @override
  Future<ApiResponse<Service>> createService(
    SalonId providerId,
    Map<String, dynamic> serviceData, {
    String? idempotencyKey,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    if (!await mockCan(providerId, ProCap.catalogueManage)) {
      return _refused('forbidden');
    }
    final at = _salonAt(providerId);
    if (at == -1) return _refused('not_found');
    final service = Service(
      id: MockIds.next('service'),
      name: (serviceData['name'] as String).trim(),
      description: (serviceData['description'] as String?)?.trim() ?? '',
      price: (serviceData['price'] as num).toDouble(),
      priceMax: (serviceData['priceMax'] as num?)?.toDouble(),
      durationMinutes: (serviceData['durationMinutes'] as num).toInt(),
      durationVariants: DurationVariants.fromJson(
        serviceData['durationVariants'] as Map<String, dynamic>?,
      ),
      providerId: providerId,
      artistIds: List<String>.from(
        serviceData['artistIds'] as List? ?? const <String>[],
      ),
      active: serviceData['active'] as bool? ?? true,
    );
    _writeServices(at, [...MockData.providers[at].services, service]);
    return ApiResponse.success(service);
  }

  @override
  Future<ApiResponse<Service>> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final own = await _ownService(serviceId);
    if (own.refusal != null) return _refused(own.refusal!);
    final services = [...MockData.providers[own.at].services];
    // The server's PATCH: the editable keys the body carries change, the
    // rest stays (`ProviderCatalogService.updateService`).
    const editable = [
      'name',
      'description',
      'price',
      'priceMax',
      'durationMinutes',
      'durationVariants',
      'artistIds',
      'active',
    ];
    final merged = {
      ...services[own.index].toJson(),
      for (final k in editable)
        if (serviceData.containsKey(k)) k: serviceData[k],
    };
    merged['description'] ??= '';
    final updated = Service.fromJson(merged);
    services[own.index] = updated;
    _writeServices(own.at, services);
    return ApiResponse.success(updated);
  }

  @override
  Future<ApiResponse<bool>> deleteService(String serviceId) async {
    await Future.delayed(AppConstants.mockDelay);
    final own = await _ownService(serviceId);
    if (own.refusal != null) return _refused(own.refusal!);
    _writeServices(
      own.at,
      [...MockData.providers[own.at].services]..removeAt(own.index),
    );
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<bool>> setServiceActive(
    String serviceId,
    bool active,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final own = await _ownService(serviceId);
    if (own.refusal != null) return _refused(own.refusal!);
    final services = [...MockData.providers[own.at].services];
    services[own.index] = services[own.index].copyWith(active: active);
    _writeServices(own.at, services);
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<List<String>>> getGalleryPhotos(SalonId providerId) async {
    await Future.delayed(AppConstants.mockDelay);
    final provider = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    return ApiResponse.success(List<String>.from(provider.imageUrls));
  }

  @override
  Future<ApiResponse<List<String>>> updateGalleryPhotos(
    SalonId providerId,
    List<String> imageUrls,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final index = MockData.providers.indexWhere((p) => p.id == providerId);
    if (index != -1) {
      MockData.providers[index] = MockData.providers[index].copyWith(
        imageUrls: List<String>.from(imageUrls),
      );
    }
    return ApiResponse.success(List<String>.from(imageUrls));
  }

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> getBeforeAfters(
    SalonId providerId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final provider = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    return ApiResponse.success(
      List<BeforeAfterPair>.from(provider.beforeAfters),
    );
  }

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> updateBeforeAfters(
    SalonId providerId,
    List<BeforeAfterPair> pairs,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final index = MockData.providers.indexWhere((p) => p.id == providerId);
    if (index != -1) {
      MockData.providers[index] = MockData.providers[index].copyWith(
        beforeAfters: List<BeforeAfterPair>.from(pairs),
      );
    }
    return ApiResponse.success(List<BeforeAfterPair>.from(pairs));
  }

  @override
  Future<ApiResponse<Availability>> getProviderAvailability(
    SalonId providerId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final provider = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    return ApiResponse.success(provider.availability);
  }

  @override
  Future<ApiResponse<Availability>> updateAvailability(
    SalonId providerId,
    Availability availability,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    // Persist so consumer slot computation sees the change (e.g. buffers).
    final index = MockData.providers.indexWhere((p) => p.id == providerId);
    if (index != -1) {
      MockData.providers[index] = MockData.providers[index].copyWith(
        availability: availability,
      );
    }
    return ApiResponse.success(availability);
  }

  @override
  Future<ApiResponse<EarningsData>> getEarnings(
    SalonId providerId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    await Future.delayed(AppConstants.mockDelay);

    var appointments = MockData.appointments
        .where((a) => a.providerId == providerId)
        .toList();

    if (startDate != null) {
      appointments = appointments
          .where(
            (a) =>
                a.appointmentDate.isAfter(startDate) ||
                a.appointmentDate.isAtSameMomentAs(startDate),
          )
          .toList();
    }

    if (endDate != null) {
      appointments = appointments
          .where(
            (a) =>
                a.appointmentDate.isBefore(endDate) ||
                a.appointmentDate.isAtSameMomentAs(endDate),
          )
          .toList();
    }

    final totalEarnings = appointments
        .where((a) => a.status == AppointmentStatus.completed)
        .fold<double>(0, (sum, a) => sum + a.totalPrice);

    // Multi-pays MP1 mirror: the ledger carries the salon's currency, and
    // each row the booking's own (appointment-currency-stamp.md §5.3).
    final salon = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    final transactions = appointments
        .where((a) => a.status == AppointmentStatus.completed)
        .map(
          (a) => EarningsTransaction(
            id: 'transaction_${a.id}',
            appointmentId: a.id,
            amount: a.totalPrice,
            date: a.appointmentDate,
            status: 'completed',
            currency: a.currency ?? salon.currency,
          ),
        )
        .toList();

    return ApiResponse.success(
      EarningsData(
        totalEarnings: totalEarnings,
        currency: salon.currency,
        transactions: transactions,
      ),
    );
  }

  // Revenue analytics — folded by `MockRevenueWorld` on the server's rules
  // (pro-revenue-analytics.md §3, §7.4). Owner-only, as the server: a member
  // without `finances.view` gets the same `forbidden` as another salon.
  @override
  Future<ApiResponse<RevenueAnalytics>> getRevenueAnalytics(
    SalonId providerId,
    RevenueQuery query,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    if (!await mockCan(providerId, ProCap.financesView)) {
      return _refused('forbidden');
    }
    if (MockRevenueWorld.failNext) {
      MockRevenueWorld.failNext = false;
      return ApiResponse.error(kNoConnectionMessage, code: 'network');
    }
    final r = MockRevenueWorld.analytics(providerId, query, AppClock.now());
    if (r.data == null) {
      return ApiResponse.error('Informations invalides.', code: r.error);
    }
    return ApiResponse.success(r.data!);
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
    await Future.delayed(AppConstants.mockDelay);
    if (!await mockCan(providerId, ProCap.financesView)) {
      return _refused('forbidden');
    }
    if (MockRevenueWorld.failNext) {
      MockRevenueWorld.failNext = false;
      return ApiResponse.error(kNoConnectionMessage, code: 'network');
    }
    final r = MockRevenueWorld.ledger(
      providerId,
      query,
      status,
      page,
      pageSize,
      AppClock.now(),
      asOf,
    );
    if (r.data == null) {
      return ApiResponse.error('Informations invalides.', code: r.error);
    }
    return ApiResponse.success(r.data!);
  }

  @override
  Future<ApiResponse<DepositPolicy>> getDepositPolicy(
    SalonId providerId,
  ) async {
    await Future.delayed(AppConstants.mockDelay);
    final provider = MockData.providers.firstWhere(
      (p) => p.id == providerId,
      orElse: () => MockData.providers.first,
    );
    return ApiResponse.success(
      DepositPolicy(
        depositRequired: provider.depositRequired,
        depositPercentage: provider.depositPercentage,
        cancellationWindowHours: provider.cancellationWindowHours,
        mobileMoneyOperator: provider.depositMobileMoneyOperator,
        mobileMoneyNumber: provider.depositMobileMoneyNumber,
      ),
    );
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
    await Future.delayed(AppConstants.mockDelay);
    final index = MockData.providers.indexWhere((p) => p.id == providerId);
    if (index == -1) {
      return ApiResponse.error('Prestataire introuvable');
    }
    MockData.providers[index] = MockData.providers[index].copyWith(
      depositRequired: depositRequired,
      depositPercentage: depositPercentage,
      cancellationWindowHours: cancellationWindowHours,
      depositMobileMoneyOperator: mobileMoneyOperator,
      depositMobileMoneyNumber: mobileMoneyNumber,
    );
    return ApiResponse.success(
      DepositPolicy(
        depositRequired: depositRequired,
        depositPercentage: depositPercentage,
        cancellationWindowHours: cancellationWindowHours,
        mobileMoneyOperator: mobileMoneyOperator,
        mobileMoneyNumber: mobileMoneyNumber,
      ),
    );
  }
}
