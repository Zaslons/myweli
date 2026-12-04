import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/widgets/common/brand_refresh.dart';
import 'package:provider/provider.dart';

import '../../core/config/feature_flags.dart';
import '../../core/constants/unnamed_salon.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../models/appointment.dart';
import '../../models/provider.dart' as models;
import '../../providers/appointment_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/provider_provider.dart';
import '../../widgets/booking/compact_appointment_tile.dart';
import '../../widgets/common/app_async_view.dart';
import '../../widgets/common/app_card.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/commune_picker_sheet.dart';
import '../../widgets/common/commune_pill.dart';
import '../../widgets/common/consumer_bottom_nav.dart';
import '../../widgets/common/section_heading.dart';
import '../../widgets/common/update_nudge_slot.dart';
import '../../widgets/home/announcement_stories.dart';
import '../../widgets/home/category_chips.dart';
import '../../widgets/home/search_bar.dart';
import '../../widgets/provider/provider_card.dart';

extension _FirstOrNullExtension<E> on Iterable<E> {
  E? get firstOrNull => isEmpty ? null : first;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = Provider.of<ProviderProvider>(context, listen: false);
      provider.loadFeaturedProviders();
      provider.restoreSelectedCommune().whenComplete(provider.loadProviders);

      // Load favorites if user is authenticated
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      if (authProvider.isAuthenticated && authProvider.user != null) {
        final favoritesProvider = Provider.of<FavoritesProvider>(
          context,
          listen: false,
        );
        favoritesProvider.loadFavorites(authProvider.user!.id);

        // Load appointments for “Derniers rendez-vous”
        final appointmentProvider = Provider.of<AppointmentProvider>(
          context,
          listen: false,
        );
        appointmentProvider.loadAppointments();
      }
    });
  }

  Future<void> _openCommunePicker(ProviderProvider provider) async {
    final choice = await showCommunePicker(
      context,
      selected: provider.selectedCommune,
    );
    if (choice == null) return;
    await provider.setCommune(choice.commune);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: BrandRefresh(
          onRefresh: () async {
            final provider = Provider.of<ProviderProvider>(
              context,
              listen: false,
            );
            final futures = <Future>[
              provider.loadFeaturedProviders(),
              provider.loadProviders(),
            ];

            final authProvider = Provider.of<AuthProvider>(
              context,
              listen: false,
            );
            if (authProvider.isAuthenticated) {
              final appointmentProvider = Provider.of<AppointmentProvider>(
                context,
                listen: false,
              );
              futures.add(appointmentProvider.loadAppointments());
            }

            await Future.wait(futures);
          },
          child: CustomScrollView(
            slivers: [
              // The update nudge, above everything: it is advice about the app
              // itself, not content, and it renders nothing in the normal case.
              const SliverToBoxAdapter(child: UpdateNudgeSlot()),
              // Search Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppTheme.spacingM),
                  child: Row(
                    children: [
                      Expanded(
                        // The list, keyboard up and the cursor in its
                        // field (consumer-search.md §2.1 step 1).
                        child: AppSearchBar(
                          onTap: () => context.push('/providers?focus=search'),
                        ),
                      ),
                      const SizedBox(width: AppTheme.spacingS),
                      // An icon alone says nothing to a screen reader (§13.4).
                      Semantics(
                        button: true,
                        label: 'Profil',
                        child: InkWell(
                          onTap: () => context.push('/profile'),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                          child: Container(
                            width: 48, // §13.2 touch target
                            height: 48, // §13.2 touch target
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.secondary,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusPill,
                              ),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: const Icon(
                              Icons.person_outline,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Commune location pill
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.spacingM,
                    0,
                    AppTheme.spacingM,
                    AppTheme.spacingS,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Consumer<ProviderProvider>(
                      builder: (context, provider, _) => CommunePill(
                        commune: provider.selectedCommune,
                        onTap: () => _openCommunePicker(provider),
                      ),
                    ),
                  ),
                ),
              ),
              // Stories (announcements / promos): hidden while they are
              // hard-coded demo content (FeatureFlags.homeStories, decision
              // 170; consumer-app-truth.md §2.1).
              if (FeatureFlags.homeStories)
                const SliverToBoxAdapter(child: AnnouncementStories()),
              const SliverToBoxAdapter(
                child: SizedBox(height: AppTheme.spacingM),
              ),
              // Categories: a chip opens the list with it on, the keyboard
              // down (consumer-search.md §2.1). « Tous » opens it bare.
              SliverToBoxAdapter(
                child: CategoryChips(
                  onSelected: (key) => context.push(
                    key == null ? '/providers' : '/providers?category=$key',
                  ),
                ),
              ),
              // Featured Section
              Consumer<ProviderProvider>(
                builder: (context, provider, _) {
                  // Two states, not four: the carousel fails in silence —
                  // « Près de vous » below carries the error.
                  if (provider.featuredLoading &&
                      provider.featuredProviders.isEmpty) {
                    return SliverToBoxAdapter(
                      child: _FeaturedSkeleton(
                        height: ProviderCard.carouselHeight(context),
                      ),
                    );
                  }

                  if (provider.featuredProviders.isEmpty) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }

                  return SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTheme.spacingM,
                            vertical: AppTheme.spacingS,
                          ),
                          child: Text(
                            'À la une',
                            style: AppTextStyles.titleLarge.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(
                          // The carousel is long, so it stays a LAZY ListView —
                          // which means it needs a bounded height. The bound was
                          // the constant 280, and the card measures 332 at 200%:
                          // a silent clip (§13.3). The card owns the arithmetic,
                          // since only it knows which share is image and which is
                          // text — a caller scaling the whole 280 drags the
                          // image's share up with it.
                          height: ProviderCard.carouselHeight(context),
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.spacingM,
                            ),
                            itemCount: provider.featuredProviders.length,
                            itemBuilder: (context, index) {
                              final p = provider.featuredProviders[index];
                              return Padding(
                                padding: const EdgeInsets.only(
                                  right: AppTheme.spacingM,
                                ),
                                child: ProviderCard(
                                  provider: p,
                                  isGrid: true,
                                  onTap: () =>
                                      context.push('/provider/${p.id}'),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // Recent bookings (only when authenticated) — placed AFTER “À la une”
              SliverToBoxAdapter(
                child: Consumer3<AuthProvider, AppointmentProvider, ProviderProvider>(
                  builder:
                      (
                        context,
                        authProvider,
                        appointmentProvider,
                        providerProvider,
                        _,
                      ) {
                        if (!authProvider.isAuthenticated) {
                          return const SizedBox.shrink();
                        }

                        final recent =
                            appointmentProvider.appointments
                                .where(
                                  (a) =>
                                      a.status != AppointmentStatus.cancelled,
                                )
                                .toList()
                              ..sort(
                                (a, b) => b.appointmentDate.compareTo(
                                  a.appointmentDate,
                                ),
                              );

                        if (recent.isEmpty) return const SizedBox.shrink();

                        final top = recent.take(3).toList();

                        return Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppTheme.spacingM,
                            AppTheme.spacingM,
                            AppTheme.spacingM,
                            0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SectionHeading(
                                title: 'Derniers rendez-vous',
                                action: TextButton(
                                  onPressed: () => context.push('/bookings'),
                                  child: const Text('Voir tout'),
                                ),
                              ),
                              const SizedBox(height: AppTheme.spacingS),
                              // At most 3 tiles, so there is nothing to virtualise —
                              // and the tile's height grows SUPER-linearly with the
                              // text scale (96 → 176 at 200%, because the title wraps),
                              // so no computed bound is safe. An intrinsic strip needs
                              // no arithmetic at all: IntrinsicHeight + stretch keeps
                              // the tiles equal-height, and the strip tracks the
                              // tallest one at every scale (§13.3).
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (final (i, a) in top.indexed) ...[
                                        if (i > 0)
                                          const SizedBox(
                                            width: AppTheme.spacingS,
                                          ),
                                        Builder(
                                          builder: (context) {
                                            final p = providerProvider.providers
                                                .where(
                                                  (p) => p.id == a.providerId,
                                                )
                                                .firstOrNull;
                                            final w = MediaQuery.of(
                                              context,
                                            ).size.width;
                                            return SizedBox(
                                              width: (w * 0.86).clamp(
                                                280.0,
                                                360.0,
                                              ),
                                              child: CompactAppointmentTile(
                                                appointment: a,
                                                // The booking's own name
                                                // first (§2.6 of
                                                // consumer-app-truth.md).
                                                providerName: salonNameOr(
                                                  a.providerName ?? p?.name,
                                                  kUnnamedSalon,
                                                ),
                                                providerImageUrl:
                                                    (p != null &&
                                                        p.imageUrls.isNotEmpty)
                                                    ? p.imageUrls.first
                                                    : null,
                                                onTap: () => context.push(
                                                  '/appointment/${a.id}',
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                ),
              ),

              const SliverToBoxAdapter(
                child: SizedBox(height: AppTheme.spacingM),
              ),
              // Favorites Section
              Consumer3<FavoritesProvider, AuthProvider, ProviderProvider>(
                builder: (context, favoritesProvider, authProvider, providerProvider, _) {
                  if (!authProvider.isAuthenticated ||
                      authProvider.user == null) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }

                  final favoriteProviders = favoritesProvider
                      .getFavoriteProviders(providerProvider.providers);

                  if (favoriteProviders.isEmpty) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }

                  return SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTheme.spacingM,
                            vertical: AppTheme.spacingS,
                          ),
                          child: SectionHeading(
                            title: 'Mes favoris',
                            action: TextButton(
                              onPressed: () => context.push('/carte'),
                              child: const Text('Voir la carte'),
                            ),
                          ),
                        ),
                        SizedBox(
                          // The carousel is long, so it stays a LAZY ListView —
                          // which means it needs a bounded height. The bound was
                          // the constant 280, and the card measures 332 at 200%:
                          // a silent clip (§13.3). The card owns the arithmetic,
                          // since only it knows which share is image and which is
                          // text — a caller scaling the whole 280 drags the
                          // image's share up with it.
                          height: ProviderCard.carouselHeight(context),
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.spacingM,
                            ),
                            itemCount: favoriteProviders.length,
                            itemBuilder: (context, index) {
                              final p = favoriteProviders[index];
                              return Padding(
                                padding: const EdgeInsets.only(
                                  right: AppTheme.spacingM,
                                ),
                                child: ProviderCard(
                                  provider: p,
                                  isGrid: true,
                                  onTap: () =>
                                      context.push('/provider/${p.id}'),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              // Nearby Section
              Consumer<ProviderProvider>(
                builder: (context, provider, _) {
                  return AppAsyncView<List<models.Provider>>(
                    sliver: true,
                    isLoading: provider.listLoading,
                    // A failed list said « Aucun salon trouvé » (B9.8).
                    error: provider.listError,
                    data: provider.providers,
                    isEmpty: (d) => d.isEmpty,
                    loading: const SkeletonCardList(
                      lead: SkeletonLead.thumbnail,
                    ),
                    empty: Center(
                      child: Text(
                        'Aucun salon trouvé',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                    onRetry: provider.loadProviders,
                    builder: (context, providers) => _nearby(providers),
                  );
                },
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const ConsumerBottomNav(
        current: ConsumerTab.accueil,
      ),
    );
  }

  Widget _nearby(List<models.Provider> providers) {
    return SliverPadding(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
              child: Text(
                'Près de vous',
                style: AppTextStyles.titleLarge.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            );
          }
          final p = providers[index - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
            child: ProviderCard(
              provider: p,
              isGrid: false,
              onTap: () => context.push('/provider/${p.id}'),
            ),
          );
        }, childCount: providers.length + 1),
      ),
    );
  }
}

/// The featured carousel on its way: two of its cards, photo over text.
class _FeaturedSkeleton extends StatelessWidget {
  const _FeaturedSkeleton({required this.height});

  final double height;

  // A carousel card's width when its row is unbounded (`ProviderCard`).
  static const _cardWidth = 280.0;

  @override
  Widget build(BuildContext context) => AppSkeleton(
    child: SizedBox(
      height: height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingM),
        children: [
          for (var i = 0; i < 2; i++)
            Padding(
              padding: const EdgeInsets.only(right: AppTheme.spacingM),
              child: SizedBox(
                width: _cardWidth,
                child: const AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: SkeletonBlock(height: double.infinity)),
                      SizedBox(height: AppTheme.spacingM),
                      SkeletonBar(widthFactor: 0.6),
                      SizedBox(height: AppTheme.spacingS),
                      SkeletonBar(widthFactor: 0.4),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
