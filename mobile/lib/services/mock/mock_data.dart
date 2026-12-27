import '../../core/utils/app_clock.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/salon_time.dart';
import '../../models/appointment.dart';
import '../../models/artist.dart';
import '../../models/availability.dart';
import '../../models/before_after_pair.dart';
import '../../models/provider.dart';
import '../../models/provider_user.dart';
import '../../models/review.dart';
import '../../models/salon_validation.dart';
import '../../models/service.dart';
import '../../models/team_invitation.dart';
import '../../models/team_member.dart';
import '../../models/user.dart';

class MockData {
  // Sample Users
  static final List<User> users = [
    User(
      id: 'user1',
      phoneNumber: '+2250707123456',
      name: 'Jean Kouassi',
      createdAt: DateTime(2024, 1, 1),
    ),
    User(
      id: 'user2',
      phoneNumber: '+2250505987654',
      name: 'Marie Diallo',
      createdAt: DateTime(2024, 1, 15),
    ),
  ];

  // Sample Provider Users (providerId links to consumer Provider)
  static final List<ProviderUser> providerUsers = [
    ProviderUser(
      id: 'provider_user1',
      phoneNumber: '+2250711223344',
      name: 'Jean Kouassi',
      businessName: 'Salon Excellence',
      // R6: the demo owner signs in by email (matches the owner roster rows
      // on provider1 AND provider2 — the multi-salon switcher demo).
      email: 'jean@salon-excellence.test',
      businessType: BusinessType.barber,
      address: 'Cocody, Angré 7ème Tranche',
      verificationStatus: VerificationStatus.verified,
      createdAt: DateTime(2024, 1, 1),
      providerId: SalonId('provider1'),
    ),
    ProviderUser(
      id: 'provider_user2',
      phoneNumber: '+2250544556677',
      name: 'Marie Diallo',
      businessName: 'Beauté Divine',
      businessType: BusinessType.salon,
      address: 'Marcory, Zone 4',
      verificationStatus: VerificationStatus.verified,
      createdAt: DateTime(2024, 1, 15),
      providerId: SalonId('provider2'),
    ),
    // Team-member accounts (access R4b): BARE — no providerId (that field
    // means salon OWNERSHIP); their salon resolves via the roster rows.
    // Email-OTP login (code 123456) as each demos the role-shaped app.
    ProviderUser(
      id: 'member_awa',
      phoneNumber: '',
      name: 'Awa Traoré',
      businessName: '',
      businessType: BusinessType.other,
      email: 'awa.manager@myweli.test',
      createdAt: DateTime(2026, 6, 2),
    ),
    ProviderUser(
      id: 'member_fatou',
      phoneNumber: '',
      name: 'Fatou Bamba',
      businessName: '',
      businessType: BusinessType.other,
      email: 'fatou.reception@myweli.test',
      createdAt: DateTime(2026, 6, 10),
    ),
    ProviderUser(
      id: 'member_sonia',
      phoneNumber: '',
      name: 'Sonia Koné',
      businessName: '',
      businessType: BusinessType.other,
      email: 'sonia.staff@myweli.test',
      createdAt: DateTime(2026, 6, 15),
    ),
    // A FORMER member, re-invited (docs/design/pro-rejoin-gate.md): her
    // Beauté Divine row was revoked, then invited again on the same row.
    // Signing in lands on « Invitations » instead of a sign-out.
    ProviderUser(
      id: 'member_ancien',
      phoneNumber: '',
      name: 'Mariam Ouattara',
      businessName: '',
      businessType: BusinessType.other,
      email: 'ancien.membre@myweli.test',
      createdAt: DateTime(2026, 5, 20),
    ),
    // The account behind `MockAuthService.mockProLinkedElsewhereEmail`
    // (B16.4b): linked to another Google account, so a Google or Apple
    // sign-in with its address is refused — and its e-mail code, the way in
    // the refusal points to, signs it in, as on the server.
    ProviderUser(
      id: 'provider_linked_elsewhere',
      phoneNumber: '+2250700000099',
      name: 'Aya Traoré',
      businessName: 'Salon Aya',
      businessType: BusinessType.salon,
      email: 'relie.ailleurs@salon.test',
      verificationStatus: VerificationStatus.verified,
      createdAt: DateTime(2026, 11, 1),
      // provider4: a salon no other account owns or manages.
      providerId: SalonId('provider4'),
    ),
  ];

  // Build a simple per-day working-hours map (one range per listed weekday).
  static Map<int, List<TimeSlot>> _weekdayHours({
    required int startHour,
    required int endHour,
    required List<int> days,
  }) {
    return {
      for (final d in days)
        d: [
          TimeSlot(
            startTime: DateTime(2000, 1, 1, startHour),
            endTime: DateTime(2000, 1, 1, endHour),
            isAvailable: true,
          ),
        ],
    };
  }

  // Sample Artists
  static List<Artist> getArtistsForProvider(SalonId providerId) {
    if (providerId == 'provider1') {
      return [
        const Artist(
          id: 'artist1',
          name: 'Kouassi Jean',
          providerId: SalonId('provider1'),
          specialization: 'Barbier',
          rating: 4.8,
          reviewCount: 45,
        ),
        const Artist(
          id: 'artist2',
          name: 'Diallo Amadou',
          providerId: SalonId('provider1'),
          specialization: 'Coiffeur',
          rating: 4.6,
          reviewCount: 32,
        ),
      ];
    } else if (providerId == 'provider2') {
      return [
        const Artist(
          id: 'artist3',
          name: 'Marie Kouassi',
          providerId: SalonId('provider2'),
          specialization: 'Coiffeuse',
          rating: 4.9,
          reviewCount: 67,
        ),
        const Artist(
          id: 'artist4',
          name: 'Fatou Diallo',
          providerId: SalonId('provider2'),
          specialization: 'Esthéticienne',
          rating: 4.7,
          reviewCount: 28,
        ),
        Artist(
          id: 'artist5',
          name: 'Aminata Traoré',
          providerId: SalonId('provider2'),
          specialization: 'Coiffeuse',
          rating: 4.5,
          reviewCount: 19,
          // Part-time: Tue–Sat 10:00–17:00, off Monday & Sunday.
          workingHours: _weekdayHours(
            startHour: 10,
            endHour: 17,
            days: const [1, 2, 3, 4, 5],
          ),
        ),
      ];
    } else if (providerId == 'provider3') {
      return [
        const Artist(
          id: 'artist6',
          name: 'Sophie Martin',
          providerId: SalonId('provider3'),
          specialization: 'Massothérapeute',
          rating: 4.8,
          reviewCount: 52,
        ),
        const Artist(
          id: 'artist7',
          name: 'Claire Dubois',
          providerId: SalonId('provider3'),
          specialization: 'Esthéticienne',
          rating: 4.6,
          reviewCount: 38,
        ),
      ];
    } else if (providerId == 'provider4') {
      return [
        const Artist(
          id: 'artist8',
          name: 'Yves Kouassi',
          providerId: SalonId('provider4'),
          specialization: 'Barbier',
          rating: 4.7,
          reviewCount: 41,
        ),
      ];
    }
    // A salon made at run time starts with no team, as on the server (it
    // used to get provider4's barber — docs/design/hygiene-batch9.md §2.5).
    return const [];
  }

  // Sample Services
  static List<Service> getServicesForProvider(SalonId providerId) {
    if (providerId == 'provider1') {
      return [
        const Service(
          id: 'service1',
          name: 'Coupe Homme',
          description: 'Coupe de cheveux pour homme',
          price: 5000,
          durationMinutes: 30,
          providerId: SalonId('provider1'),
          artistIds: ['artist1', 'artist2'], // Both artists can do this
        ),
        const Service(
          id: 'service2',
          name: 'Rasage',
          description: 'Rasage complet avec tondeuse',
          price: 3000,
          durationMinutes: 20,
          providerId: SalonId('provider1'),
          artistIds: ['artist1'], // Only artist1 can do this
        ),
        const Service(
          id: 'service3',
          name: 'Coupe + Rasage',
          description: 'Coupe et rasage complet',
          price: 7000,
          durationMinutes: 45,
          providerId: SalonId('provider1'),
          artistIds: ['artist1'], // Only artist1 can do this
        ),
      ];
    } else if (providerId == 'provider2') {
      return [
        const Service(
          id: 'service4',
          name: 'Tissage',
          description: 'Tissage de cheveux',
          price: 15000,
          priceMax: 25000,
          durationMinutes: 120,
          durationVariants: DurationVariants(court: 120, moyen: 180, long: 240),
          providerId: SalonId('provider2'),
          artistIds: ['artist3', 'artist5'], // Only these two can do this
        ),
        const Service(
          id: 'service5',
          name: 'Coloration',
          description: 'Coloration complète',
          price: 12000,
          priceMax: 18000,
          durationMinutes: 90,
          providerId: SalonId('provider2'),
          artistIds: ['artist3', 'artist4'], // These two can do this
        ),
        const Service(
          id: 'service6',
          name: 'Lissage',
          description: 'Lissage brésilien',
          price: 20000,
          durationMinutes: 150,
          providerId: SalonId('provider2'),
          artistIds: ['artist3'], // Only artist3 can do this
        ),
      ];
    } else if (providerId == 'provider3') {
      return [
        const Service(
          id: 'service7',
          name: 'Massage Relaxant',
          description: 'Massage complet du corps',
          price: 10000,
          durationMinutes: 60,
          providerId: SalonId('provider3'),
          artistIds: ['artist6'], // Only artist6 can do this
        ),
        const Service(
          id: 'service8',
          name: 'Manucure',
          description: 'Soin des ongles',
          price: 5000,
          durationMinutes: 45,
          providerId: SalonId('provider3'),
          artistIds: ['artist7'], // Only artist7 can do this
        ),
      ];
    } else if (providerId == 'provider4') {
      return [
        const Service(
          id: 'service9',
          name: 'Coupe Classique',
          description: 'Coupe traditionnelle',
          price: 4000,
          durationMinutes: 25,
          providerId: SalonId('provider4'),
          artistIds: ['artist8'], // Only artist8 can do this
        ),
        const Service(
          id: 'service10',
          name: 'Rasage à l’ancienne',
          description: 'Rasage avec rasoir',
          price: 3500,
          durationMinutes: 15,
          providerId: SalonId('provider4'),
          artistIds: ['artist8'], // Only artist8 can do this
        ),
      ];
    }
    // A salon made at run time starts with an empty catalogue, as on the
    // server (it used to get provider3's — docs/design/hygiene-batch9.md §2.5).
    return const [];
  }

  // Sample Providers
  static final List<Provider> providers = [
    Provider(
      id: SalonId('provider1'),
      name: 'Salon Excellence',
      description: 'Salon de coiffure moderne au cœur d’Abidjan',
      address: 'Cocody, Angré 7ème Tranche',
      commune: 'Cocody',
      city: 'Abidjan',
      // Multi-pays market facts (mirrors the MP1 backend seed).
      areaId: 'cocody',
      citySlug: 'abidjan',
      countryCode: 'CI',
      timezone: kSalonTz,
      currency: 'XOF',
      latitude: 5.3600,
      longitude: -4.0083,
      imageUrls: const [
        'asset:assets/images/providers/salon_excellence_photo.png',
        'asset:assets/images/providers/spa_relax_photo.png',
      ],
      beforeAfters: const [
        BeforeAfterPair(
          before: 'asset:assets/images/providers/spa_relax_photo.png',
          after: 'asset:assets/images/providers/beaute_divine_photo.png',
          caption: 'Tresses collées',
        ),
        BeforeAfterPair(
          before: 'asset:assets/images/providers/salon_excellence_photo.png',
          after: 'asset:assets/images/providers/spa_relax_photo.png',
        ),
      ],
      rating: 4.5,
      reviewCount: 120,
      services: getServicesForProvider(SalonId('provider1')),
      artists: getArtistsForProvider(SalonId('provider1')),
      availability: Availability(
        providerId: SalonId('provider1'),
        weeklySchedule: {
          0: const [], // Monday closed
          1: _generateTimeSlots(SalonId('provider1'), 9, 18), // Tuesday
          2: _generateTimeSlots(SalonId('provider1'), 9, 18), // Wednesday
          3: _generateTimeSlots(SalonId('provider1'), 9, 18), // Thursday
          4: _generateTimeSlots(SalonId('provider1'), 9, 18), // Friday
          5: _generateTimeSlots(SalonId('provider1'), 9, 16), // Saturday
          6: const [], // Sunday closed
        },
        blockedDates: const [],
        // Lunch break 13:00–14:00, Tuesday–Saturday.
        breaks: _weekdayHours(
          startHour: 13,
          endHour: 14,
          days: const [1, 2, 3, 4, 5],
        ),
      ),
      phoneNumber: '+2250711223344',
      whatsapp: '+2250711223344',
      category: 'barber',
    ),
    Provider(
      id: SalonId('provider2'),
      name: 'Beauté Divine',
      description: 'Institut de beauté pour femmes',
      address: 'Marcory, Zone 4',
      commune: 'Marcory',
      depositRequired: true,
      depositPercentage: 0.50,
      depositMobileMoneyOperator: 'wave',
      depositMobileMoneyNumber: '+2250544556677',
      city: 'Abidjan',
      // Multi-pays market facts (mirrors the MP1 backend seed).
      areaId: 'marcory',
      citySlug: 'abidjan',
      countryCode: 'CI',
      timezone: kSalonTz,
      currency: 'XOF',
      latitude: 5.2800,
      longitude: -4.0500,
      imageUrls: const [
        'asset:assets/images/providers/beaute_divine_photo.png',
      ],
      rating: 4.8,
      reviewCount: 89,
      services: getServicesForProvider(SalonId('provider2')),
      artists: getArtistsForProvider(SalonId('provider2')),
      availability: Availability(
        providerId: SalonId('provider2'),
        weeklySchedule: {
          0: _generateTimeSlots(SalonId('provider2'), 8, 17),
          1: _generateTimeSlots(SalonId('provider2'), 8, 17),
          2: _generateTimeSlots(SalonId('provider2'), 8, 17),
          3: _generateTimeSlots(SalonId('provider2'), 8, 17),
          4: _generateTimeSlots(SalonId('provider2'), 8, 17),
          5: _generateTimeSlots(SalonId('provider2'), 9, 15),
          6: const [],
        },
        blockedDates: const [],
      ),
      phoneNumber: '+2250544556677',
      whatsapp: '+2250544556677',
      category: 'salon',
    ),
    Provider(
      id: SalonId('provider3'),
      name: 'Spa Relax',
      description: 'Centre de bien-être et relaxation',
      address: 'Yopougon, Sicogi',
      commune: 'Yopougon',
      depositRequired: false,
      city: 'Abidjan',
      // Multi-pays market facts (mirrors the MP1 backend seed).
      areaId: 'yopougon',
      citySlug: 'abidjan',
      countryCode: 'CI',
      timezone: kSalonTz,
      currency: 'XOF',
      latitude: 5.3200,
      longitude: -4.0800,
      imageUrls: const ['asset:assets/images/providers/spa_relax_photo.png'],
      rating: 4.7,
      reviewCount: 156,
      services: getServicesForProvider(SalonId('provider3')),
      artists: getArtistsForProvider(SalonId('provider3')),
      availability: Availability(
        providerId: SalonId('provider3'),
        weeklySchedule: {
          0: _generateTimeSlots(SalonId('provider3'), 10, 19),
          1: _generateTimeSlots(SalonId('provider3'), 10, 19),
          2: _generateTimeSlots(SalonId('provider3'), 10, 19),
          3: _generateTimeSlots(SalonId('provider3'), 10, 19),
          4: _generateTimeSlots(SalonId('provider3'), 10, 19),
          5: _generateTimeSlots(SalonId('provider3'), 10, 18),
          6: _generateTimeSlots(SalonId('provider3'), 12, 17),
        },
        blockedDates: const [],
      ),
      phoneNumber: '+2250122334455',
      whatsapp: '+2250122334455',
      category: 'spa',
    ),
    Provider(
      id: SalonId('provider4'),
      name: 'Barber Shop Pro',
      description: 'Salon de coiffure pour hommes',
      address: 'Plateau, Avenue Franchet d’Esperey',
      commune: 'Plateau',
      city: 'Abidjan',
      // Multi-pays market facts (mirrors the MP1 backend seed).
      areaId: 'plateau',
      citySlug: 'abidjan',
      countryCode: 'CI',
      timezone: kSalonTz,
      currency: 'XOF',
      latitude: 5.3200,
      longitude: -4.0300,
      imageUrls: const [
        'asset:assets/images/providers/barber_shop_pro_photo.png',
      ],
      rating: 4.6,
      reviewCount: 203,
      services: getServicesForProvider(SalonId('provider4')),
      artists: getArtistsForProvider(SalonId('provider4')),
      availability: Availability(
        providerId: SalonId('provider4'),
        weeklySchedule: {
          0: const [],
          1: _generateTimeSlots(SalonId('provider4'), 8, 19),
          2: _generateTimeSlots(SalonId('provider4'), 8, 19),
          3: _generateTimeSlots(SalonId('provider4'), 8, 19),
          4: _generateTimeSlots(SalonId('provider4'), 8, 19),
          5: _generateTimeSlots(SalonId('provider4'), 8, 18),
          6: const [],
        },
        blockedDates: const [],
      ),
      phoneNumber: '+2250788990011',
      category: 'barber',
    ),
  ];

  // Sample Reviews (per provider)
  static final List<Review> reviews = [
    Review(
      id: 'review1',
      providerId: SalonId('provider1'),
      userId: 'user2',
      userName: 'Marie Diallo',
      rating: 5,
      text: 'Très bon accueil et coupe impeccable. Je recommande.',
      verified: true,
      artistName: 'Kouassi Jean',
      photoUrls: const [
        'asset:assets/images/providers/salon_excellence_photo.png',
        'asset:assets/images/providers/spa_relax_photo.png',
      ],
      createdAt: DateTime(2025, 2, 4),
    ),
    Review(
      id: 'review2',
      providerId: SalonId('provider1'),
      userId: 'user2',
      userName: 'Marie Diallo',
      rating: 4,
      text: 'Bon salon, un peu d’attente le samedi. Service soigné.',
      verified: true,
      artistName: 'Kouassi Jean',
      createdAt: DateTime(2025, 1, 8),
    ),
    Review(
      id: 'review3',
      providerId: SalonId('provider1'),
      userId: 'user2',
      userName: 'Marie Diallo',
      rating: 5,
      text: 'Idéal pour une coupe homme. Rapide et propre.',
      createdAt: DateTime(2024, 9, 4),
    ),
    Review(
      id: 'review4',
      providerId: SalonId('provider2'),
      userId: 'user1',
      userName: 'Jean Kouassi',
      rating: 5,
      text: 'Institut très propre, équipe professionnelle.',
      verified: true,
      createdAt: DateTime(2025, 1, 15),
    ),
    Review(
      id: 'review5',
      providerId: SalonId('provider2'),
      userId: 'user2',
      userName: 'Marie Diallo',
      rating: 4,
      text: 'Beaux soins, un peu cher mais la qualité est au rendez-vous.',
      createdAt: DateTime(2024, 12, 10),
    ),
    Review(
      id: 'review6',
      providerId: SalonId('provider3'),
      userId: 'user1',
      userName: 'Jean Kouassi',
      rating: 5,
      text: 'Massage relaxant, cadre agréable. À refaire.',
      createdAt: DateTime(2025, 1, 20),
    ),
    Review(
      id: 'review7',
      providerId: SalonId('provider4'),
      userId: 'user2',
      userName: 'Marie Diallo',
      rating: 4,
      text: 'Bon rapport qualité-prix pour la barbe.',
      createdAt: DateTime(2024, 11, 5),
    ),
  ];

  // Sample Appointments
  //
  // A10: seeded through [AppClock] and RE-seedable. The list instance stays
  // `static final` on purpose — `mock_pro_service.dart:409,459` assign elements
  // (accept / decline) and `:551` appends (manual booking), so a getter that
  // recomputed per access would silently discard every write. Same shape as
  // [resetTeam]: clear the list, refill it from the seed.
  static final List<Appointment> appointments = _seedAppointments();

  /// What the server keeps with a booking: the name its service had
  /// (docs/design/pro-booking-names-services.md §3.2). Delete the service in
  /// the mock, and « Détails » still names it.
  static List<BookedService> _line(String serviceId, String name) => [
    BookedService(serviceId: serviceId, name: name),
  ];

  /// A13. These four seeded **no client name at all**, which is why
  /// `pro_journal_day.png` and `pro_appointment_list_w360.png` both photograph
  /// four rows reading « Client » — the mock faithfully reproduced the backend
  /// bug (`booking_service.dart` writes `clientName: null` for every
  /// app-originated booking) and the goldens recorded it as if it were the
  /// design.
  ///
  /// `clientDisplayName` is what the backend now resolves from the salon's own
  /// client record, so the mock sets the same thing: the name of the user who
  /// actually made the booking. `clientName` stays null — these are app
  /// bookings, not salon-entered ones, and the « Réservé par votre salon » badge
  /// must keep meaning what it says.
  static List<Appointment> _seedAppointments() => [
    Appointment(
      id: 'appointment1',
      userId: 'user1',
      providerId: SalonId('provider1'),
      serviceIds: const ['service1'],
      serviceLines: _line('service1', 'Coupe Homme'),
      appointmentDate: AppClock.now().add(const Duration(days: 2)),
      status: AppointmentStatus.confirmed,
      totalPrice: 5000,
      clientDisplayName: 'Jean Kouassi',
      createdAt: AppClock.now().subtract(const Duration(days: 1)),
    ),
    Appointment(
      id: 'appointment2',
      userId: 'user1',
      providerId: SalonId('provider2'),
      serviceIds: const ['service4'],
      serviceLines: _line('service4', 'Tissage'),
      appointmentDate: AppClock.now().add(const Duration(days: 5)),
      status: AppointmentStatus.pending,
      totalPrice: 15000,
      clientDisplayName: 'Jean Kouassi',
      createdAt: AppClock.now().subtract(const Duration(hours: 2)),
    ),
    // Completed booking so user1 can see "Donner mon avis" on Salon Excellence (provider1)
    Appointment(
      id: 'appointment_completed1',
      userId: 'user1',
      providerId: SalonId('provider1'),
      serviceIds: const ['service1'],
      serviceLines: _line('service1', 'Coupe Homme'),
      appointmentDate: AppClock.now().subtract(const Duration(days: 10)),
      status: AppointmentStatus.completed,
      totalPrice: 5000,
      clientDisplayName: 'Jean Kouassi',
      createdAt: AppClock.now().subtract(const Duration(days: 15)),
    ),
    // Completed booking so user2 can see "Donner mon avis" on Beauté Divine (provider2)
    Appointment(
      id: 'appointment_completed2',
      userId: 'user2',
      providerId: SalonId('provider2'),
      // Made before 2026-11-26: this one kept no names.
      serviceIds: const ['service4'],
      appointmentDate: AppClock.now().subtract(const Duration(days: 7)),
      status: AppointmentStatus.completed,
      totalPrice: 15000,
      clientDisplayName: 'Marie Diallo',
      createdAt: AppClock.now().subtract(const Duration(days: 10)),
    ),
  ];

  /// Re-seed the appointments at the CURRENT [AppClock] instant.
  ///
  /// The seeds are relative (`now + 2 days`, `now - 10 days`), so a frozen clock
  /// only reaches them if they are rebuilt after the freeze — otherwise the list
  /// keeps whatever instant first touched it, per isolate. `freezeClock` calls
  /// this so a freeze is never half-done.
  static void resetAppointments() {
    appointments
      ..clear()
      ..addAll(_seedAppointments());
  }

  // Helper to generate time slots
  // Note: These slots use today's date as a template, but the actual date
  // will be applied when checking availability for a specific date
  static List<TimeSlot> _generateTimeSlots(
    SalonId providerId,
    int startHour,
    int endHour,
  ) {
    final slots = <TimeSlot>[];
    final now = AppClock.now();

    // Generate 30-minute slots from startHour to endHour
    for (int hour = startHour; hour < endHour; hour++) {
      for (int minute = 0; minute < 60; minute += 30) {
        final start = DateTime(now.year, now.month, now.day, hour, minute);
        final end = start.add(const Duration(minutes: 30));

        // Make most slots available (≈90%) for better UX in mock.
        // IMPORTANT: don't use "% 10" on hour/minute (0/30) or everything becomes unavailable.
        // Use a deterministic pattern based on total minutes since midnight.
        final totalMinutes = hour * 60 + minute;
        final isAvailable =
            totalMinutes % 13 != 0; // ~92% available, stable across runs

        slots.add(
          TimeSlot(startTime: start, endTime: end, isAvailable: isAvailable),
        );
      }
    }

    return slots;
  }

  // ---- Team access (module access R3) --------------------------------------
  // provider1's roster (« Salon Excellence ») + invitee-facing cards keyed by
  // email. Mutable so accepts/declines/revokes flow through the demo; call
  // [resetTeam] in test setUp to avoid cross-test bleed.

  static List<TeamMember> _seedTeamMembers() => [
    TeamMember(
      id: 'mem_owner1',
      providerId: SalonId('provider1'),
      email: 'jean@salon-excellence.test',
      role: TeamRole.owner,
      status: TeamMemberStatus.active,
      invitedAt: DateTime(2024, 1, 1),
      accountId: 'provider_user1',
      acceptedAt: DateTime(2024, 1, 1),
    ),
    TeamMember(
      id: 'mem_manager1',
      providerId: SalonId('provider1'),
      email: 'awa.manager@myweli.test',
      role: TeamRole.manager,
      status: TeamMemberStatus.active,
      invitedAt: DateTime(2026, 6, 1),
      accountId: 'member_awa',
      acceptedAt: DateTime(2026, 6, 2),
    ),
    TeamMember(
      id: 'mem_staff1',
      providerId: SalonId('provider1'),
      email: 'invitee@myweli.test',
      role: TeamRole.staff,
      status: TeamMemberStatus.invited,
      invitedAt: AppClock.now().subtract(const Duration(days: 2)),
      artistId: 'artist2',
      artistName: 'Diallo Amadou',
      expiresAt: AppClock.now().add(const Duration(days: 5)),
      resendsLeft: 3,
    ),
    // ACTIVE members backing the R4b role demos (accounts seeded above).
    TeamMember(
      id: 'mem_reception2',
      providerId: SalonId('provider1'),
      email: 'fatou.reception@myweli.test',
      role: TeamRole.reception,
      status: TeamMemberStatus.active,
      invitedAt: DateTime(2026, 6, 10),
      accountId: 'member_fatou',
      acceptedAt: DateTime(2026, 6, 11),
    ),
    TeamMember(
      id: 'mem_staff2',
      providerId: SalonId('provider1'),
      email: 'sonia.staff@myweli.test',
      role: TeamRole.staff,
      status: TeamMemberStatus.active,
      invitedAt: DateTime(2026, 6, 15),
      accountId: 'member_sonia',
      acceptedAt: DateTime(2026, 6, 16),
      artistId: 'artist1',
      artistName: 'Kouassi Jean',
    ),
    TeamMember(
      id: 'mem_reception1',
      providerId: SalonId('provider1'),
      email: 'retard@myweli.test',
      role: TeamRole.reception,
      status: TeamMemberStatus.invited,
      invitedAt: AppClock.now().subtract(const Duration(days: 9)),
      expiresAt: AppClock.now().subtract(const Duration(days: 2)),
      resendsLeft: 1,
      expired: true,
    ),
    // R6 multi-salons: the demo owner ALSO owns provider2 (« Beauté
    // Divine ») — the « Mes salons » switcher is demo-able offline.
    // Per-salon rosters/seats filter by providerId, so provider1's
    // counts are untouched.
    TeamMember(
      id: 'mem_owner2',
      providerId: SalonId('provider2'),
      email: 'jean@salon-excellence.test',
      role: TeamRole.owner,
      status: TeamMemberStatus.active,
      invitedAt: DateTime(2024, 1, 1),
      accountId: 'provider_user1',
      acceptedAt: DateTime(2024, 1, 1),
    ),
    // The former member's revived row (pro-rejoin-gate.md): revoked, then
    // invited again — `invited`, her account kept, as the server does it
    // (backend-team-reinvite.md). Accepting re-activates THIS row; declining
    // returns it to `revoked`. In provider2, so provider1's roster and seats
    // (and their goldens) are untouched.
    TeamMember(
      id: 'mem_ancien',
      providerId: SalonId('provider2'),
      email: 'ancien.membre@myweli.test',
      role: TeamRole.reception,
      status: TeamMemberStatus.invited,
      invitedAt: AppClock.now().subtract(const Duration(days: 1)),
      accountId: 'member_ancien',
      acceptedAt: DateTime(2026, 5, 21),
      expiresAt: AppClock.now().add(const Duration(days: 6)),
      resendsLeft: 3,
    ),
  ];

  static Map<String, List<TeamInvitation>> _seedTeamInvitations() => {
    'invitee@myweli.test': [
      TeamInvitation(
        id: 'mem_staff1',
        providerId: SalonId('provider1'),
        salonName: 'Salon Excellence',
        role: TeamRole.staff,
        roleLabel: 'Collaborateur',
        expiresAt: AppClock.now().add(const Duration(days: 5)),
      ),
    ],
    'mock.google@salon.test': [
      TeamInvitation(
        id: 'mem_google1',
        providerId: SalonId('provider2'),
        salonName: 'Beauté Divine',
        role: TeamRole.manager,
        roleLabel: 'Manager',
        expiresAt: AppClock.now().add(const Duration(days: 6)),
      ),
    ],
    // The former member's re-invitation — what the rejoin gate shows.
    'ancien.membre@myweli.test': [
      TeamInvitation(
        id: 'mem_ancien',
        providerId: SalonId('provider2'),
        salonName: 'Beauté Divine',
        role: TeamRole.reception,
        roleLabel: 'Réception',
        expiresAt: AppClock.now().add(const Duration(days: 6)),
      ),
    ],
    // Expired card — the accept path's invitation_expired scenario.
    'retard@myweli.test': [
      TeamInvitation(
        id: 'mem_reception1',
        providerId: SalonId('provider1'),
        salonName: 'Salon Excellence',
        role: TeamRole.reception,
        roleLabel: 'Réception',
        expiresAt: AppClock.now().subtract(const Duration(days: 2)),
      ),
    ],
  };

  static final List<TeamMember> teamMembers = _seedTeamMembers();

  /// Invitee-facing pending cards, keyed by lowercased email.
  static final Map<String, List<TeamInvitation>> teamInvitations =
      _seedTeamInvitations();

  /// Each salon's stored lifecycle `status` — the server's
  /// `providers.status`. Read it through [salonStatusOf], never directly:
  /// a salon absent from it is a SEEDED salon's `active` (a seeded document
  /// carries no status) or a run-time salon's `draft`. `GET /me/provider`
  /// and `GET /me/salons` both read it, so the switcher and « Configuration »
  /// can never disagree (they did: a salon added on the web read `draft` in
  /// « Mes salons » and live on `/me/provider`).
  static final Map<SalonId, String> salonStatuses = {};

  /// A salon's lifecycle `status` as the server holds it: the stored one;
  /// else null — `active` — for a seeded salon, and `draft` for a salon made
  /// at run time. A run-time salon is a draft on the server until MyWeli's
  /// validation takes it live, so it never reads live here because nothing
  /// was stored: a mock register that forgets [seedNeverAsked], or a salon
  /// an earlier test left after [resetTeam] cleared the statuses (B0.18).
  static String? salonStatusOf(SalonId id) =>
      salonStatuses[id] ?? (seededSalonIds.contains(id) ? null : 'draft');

  /// The salon goes live (MyWeli's validation, a republish): a seeded salon
  /// back to no stored status, any other stored `active`.
  static void markLive(SalonId id) {
    if (seededSalonIds.contains(id)) {
      salonStatuses.remove(id);
    } else {
      salonStatuses[id] = 'active';
    }
  }

  /// The seeded salons — live, and validated by the 0044 backfill's mirror.
  static const Set<SalonId> seededSalonIds = {
    SalonId('provider1'),
    SalonId('provider2'),
    SalonId('provider3'),
    SalonId('provider4'),
  };

  /// Each salon's validation by MyWeli (B0.18 — salon-go-live-approval §2.3,
  /// §6.5), the server's `salon_validations` row. A salon absent from it
  /// never asked (`validation: null` on the reads). Seeded salons are live
  /// and `approved` with `wentLive`, as migration 0044 marked every active
  /// salon (§3.7): no queue flood, no trial touched. A salon the web made at
  /// run time is a draft that never asked.
  ///
  /// Written by `MockProService.publishSalon` (the request) and its two test
  /// hooks standing in for the admin (`validateSalonForTests`,
  /// `refuseSalonForTests`); the fixtures below seed the other states.
  static final Map<SalonId, SalonValidation> salonValidations =
      _seedValidations();

  static Map<SalonId, SalonValidation> _seedValidations() => {
    for (final id in seededSalonIds)
      id: const SalonValidation(
        state: SalonValidationState.approved,
        wentLive: true,
      ),
  };

  // --- B0.18 fixtures (salon-go-live-approval §6.5): a salon in each state.
  // Each also makes the salon a `draft`, as the server holds every one of
  // them; [resetTeam] undoes them all.

  /// Never asked: a draft with no validation (`validation: null`).
  static void seedNeverAsked(SalonId id) {
    salonStatuses[id] = 'draft';
    salonValidations.remove(id);
  }

  /// Waiting for MyWeli since [submittedAt] (default: now).
  static void seedPendingRequest(SalonId id, {DateTime? submittedAt}) {
    salonStatuses[id] = 'draft';
    salonValidations[id] = SalonValidation(
      state: SalonValidationState.pending,
      wentLive: false,
      submittedAt: submittedAt ?? AppClock.now(),
    );
  }

  /// Refused for [code] (final for `outside_ci` and `test_salon`), with the
  /// admin's [note].
  static void seedRefused(SalonId id, {String code = 'photos', String? note}) {
    final now = AppClock.now();
    salonStatuses[id] = 'draft';
    salonValidations[id] = SalonValidation(
      state: SalonValidationState.refused,
      wentLive: false,
      submittedAt: now.subtract(const Duration(days: 1)),
      decidedAt: now,
      refusal: SalonRefusal(
        code: code,
        note: note,
        isFinal: kFinalSalonRefusalCodes.contains(code),
      ),
    );
  }

  /// Validated, never live: the admin's validation interrupted before it
  /// took the salon public (§3.2) — the salon reads « En cours de
  /// validation », and a retry finishes it.
  static void seedFinishing(SalonId id) {
    final now = AppClock.now();
    salonStatuses[id] = 'draft';
    salonValidations[id] = SalonValidation(
      state: SalonValidationState.approved,
      wentLive: false,
      submittedAt: now.subtract(const Duration(days: 1)),
      decidedAt: now,
    );
  }

  /// Validated and live once, back to `draft` (an unpaid offer, a lifted
  /// suspension): « Remettre en ligne » with a live offer, the billing
  /// pointer without one.
  static void seedOffline(SalonId id) {
    salonStatuses[id] = 'draft';
    salonValidations[id] = const SalonValidation(
      state: SalonValidationState.approved,
      wentLive: true,
    );
  }

  /// Suspended by an admin; its validation is left as it is.
  static void seedSuspended(SalonId id) => salonStatuses[id] = 'suspended';

  /// A salon made at run time (registration, « Ajouter un salon »), the way
  /// the server makes one (`draftSalonDocument`, backend
  /// providers_repository.dart): an empty listing, no catalogue, no team, no
  /// hours, and **no deposit** (0 %, off). Both used to copy
  /// `providers.first`, so a new salon opened with Salon Excellence's
  /// services, photos, 4,5 rating and 30 % deposit — and the « Acompte &
  /// annulation » step looked already chosen (docs/design/hygiene-batch9.md
  /// §2.5).
  static Provider newSalon({
    required SalonId id,
    required String name,
    required BusinessType businessType,
    String phoneNumber = '',
    String? address,
    bool verified = false,
  }) => Provider(
    id: id,
    name: name,
    description: '',
    address: address ?? '',
    city: 'Abidjan',
    countryCode: 'CI',
    timezone: kSalonTz,
    currency: 'XOF',
    imageUrls: const [],
    rating: 0,
    reviewCount: 0,
    services: const [],
    availability: Availability(
      providerId: id,
      weeklySchedule: const {},
      blockedDates: const [],
    ),
    phoneNumber: phoneNumber,
    whatsapp: phoneNumber,
    category: switch (businessType) {
      // The server's `SalonProvisioningService.categoryFor`.
      BusinessType.barber => 'barber',
      BusinessType.spa => 'spa',
      BusinessType.nailSalon => 'nails',
      BusinessType.massage => 'massage',
      BusinessType.salon || BusinessType.other => 'salon',
    },
    verified: verified,
    depositRequired: false,
    depositPercentage: 0,
  );

  /// The daily invitation counters (server T37), keyed `<UTC day>|<bucket>`.
  /// Written by `MockProTeamService.inviteMember`; cleared with the roster.
  static final Map<String, int> inviteBuckets = {};

  /// The seeded salons' services and artists, as seeded. The catalogue fakes
  /// write into [providers] — one store, read by the Pro screens and the
  /// client's alike, as on the server — so [resetTeam] restores it too.
  static void resetCatalogue() {
    for (var i = 0; i < providers.length; i++) {
      final id = providers[i].id;
      if (!seededSalonIds.contains(id)) continue;
      providers[i] = providers[i].copyWith(
        services: getServicesForProvider(id),
        artists: getArtistsForProvider(id),
      );
    }
  }

  /// Seats in use — owner + active + unexpired pending, PER SALON (R6
  /// multi-salons). NOT quite the backend's rule: the server counts expired
  /// invitations too (they hold their seat until revoked or invited again —
  /// docs/design/backend-team-reinvite.md §11).
  static int teamSeatsUsed({SalonId providerId = const SalonId('provider1')}) =>
      teamMembers
          .where(
            (m) =>
                m.providerId == providerId &&
                (m.status == TeamMemberStatus.active ||
                    (m.isPending && !m.expired)),
          )
          .length;

  /// Restore the seeded roster/cards (tests: call in setUp), the day's
  /// invitation counters, the seeded catalogues ([resetCatalogue]) and every
  /// salon's lifecycle — its status and its validation (B0.18). Also
  /// re-seeds the member ACCOUNTS (the R4b role demos and the former member)
  /// if a test stripped them.
  static void resetTeam() {
    salonStatuses.clear();
    salonValidations
      ..clear()
      ..addAll(_seedValidations());
    inviteBuckets.clear();
    resetCatalogue();
    teamMembers
      ..clear()
      ..addAll(_seedTeamMembers());
    teamInvitations
      ..clear()
      ..addAll(_seedTeamInvitations());
    for (final email in const [
      'awa.manager@myweli.test',
      'fatou.reception@myweli.test',
      'sonia.staff@myweli.test',
      'ancien.membre@myweli.test',
    ]) {
      if (!providerUsers.any((p) => p.email == email)) {
        final id = 'member_${email.split('.').first}';
        providerUsers.add(
          ProviderUser(
            id: id,
            phoneNumber: '',
            businessName: '',
            businessType: BusinessType.other,
            email: email,
            createdAt: DateTime(2026, 6, 1),
          ),
        );
      }
    }
  }
}
