import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/discovery.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../../widgets/discovery_widgets.dart';
import '../auth/auth_screen.dart';
import '../shared/booking_detail_screen.dart';
import '../shared/notifications_screen.dart';
import '../shared/place_screen.dart';
import 'categories_screen.dart';
import 'partners_screen.dart';
import 'search_screen.dart';

/// The client home: everything comes from one call, GET /home.
class HomeScreen extends StatelessWidget {
  final VoidCallback onSeeBookings;
  const HomeScreen({super.key, required this.onSeeBookings});

  Future<void> _refresh(BuildContext context, AppState state) async {
    await Future.wait([state.loadHome(), state.loadFavourites(), state.loadCities()]);
    // The saved screen is still showing, so say why nothing changed.
    if (context.mounted && state.homeError != null && state.home != null) {
      showToast(context, state.homeError!, icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    if (user == null) return const SizedBox.shrink();
    final home = state.home;
    final next = state.nextBooking;
    void push(Widget page) => Navigator.of(context).push(fadeRoute(page));

    return RefreshIndicator(
      color: AppColors.text,
      onRefresh: () => _refresh(context, state),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Avatar(url: state.userAvatar, name: user.name, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Pressable(
                          onTap: state.canPickCity ? () => showCitySheet(context) : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${greeting()}, ${user.name.split(' ').first}',
                                style: Txt.h3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.location_on_outlined, size: 13, color: AppColors.muted),
                                const SizedBox(width: 2),
                                Flexible(
                                  child: Text(
                                    state.city?.label ?? 'Ludhiana, Punjab',
                                    style: Txt.small,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (state.canPickCity) Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: AppColors.muted),
                              ]),
                            ],
                          ),
                        ),
                      ),
                      IconBtn(
                        icon: Icons.notifications_none_rounded,
                        badge: state.unreadNotifications,
                        onTap: () => push(const NotificationsScreen()),
                      ),
                    ]),
                    const SizedBox(height: 22),
                    Text(tr('Find your crew'), style: Txt.display.copyWith(fontSize: 28))
                        .animate()
                        .fadeIn(duration: 400.ms)
                        .slideY(begin: 0.1),
                    const SizedBox(height: 16),
                    _SearchBar(onTap: () => push(const SearchScreen())),
                    if (next != null) ...[const SizedBox(height: 14), _UpcomingRow(booking: next)],
                  ],
                ),
              ),
            ),
          ),
          if (home == null)
            SliverToBoxAdapter(
              child: state.homeError != null && !state.loadingHome
                  ? Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: ErrorRetry(message: state.homeError!, onRetry: state.loadHome),
                    )
                  : const _HomeSkeleton(),
            )
          else ...[
            if (home.banners.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(padding: const EdgeInsets.only(top: 20), child: BannerCarousel(home.banners)),
              ),
            if (home.categories.isNotEmpty) ...[
              _title(tr('Categories'), () => push(const CategoriesScreen())),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 100,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: home.categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 4),
                    itemBuilder: (_, i) => _CategoryItem(
                      home.categories[i],
                      lang: state.lang,
                      dim: isEmptyCategory(home.categories[i], home.categories),
                    ),
                  ),
                ),
              ),
            ],
            for (final s in home.sections) ...[
              _title(tr(s.title), () => push(PartnersScreen(title: tr(s.title), query: s.seeAll))),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 240,
                  child: ListView.separated(
                    key: PageStorageKey('home-${s.key}'),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: s.partners.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => SizedBox(width: 190, child: FeaturedVendorCard(s.partners[i])),
                  ),
                ),
              ),
            ],
            if (home.sections.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.storefront_outlined,
                  title: tr('Partners are joining'),
                  subtitle:
                      tr('Studios, freelancers and creators in {0} will show up here as they go live.', [state.city?.name ?? tr('your city')]),
                ),
              ),
          ],
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: _PartnerCta(),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  Widget _title(String title, VoidCallback onSeeAll) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
          child: SectionTitle(title, action: tr('See all'), onAction: onSeeAll),
        ),
      );
}

/// Looks like the search field; opens the search screen.
class _SearchBar extends StatelessWidget {
  final VoidCallback onTap;
  const _SearchBar({required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr('Search'),
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(children: [
              Icon(Icons.search_rounded, color: AppColors.muted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Try "kids photographer" or "haldi"'),
                  style: Txt.bodyMuted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          ),
        ),
      );
}

class _CategoryItem extends StatelessWidget {
  final ServiceCategory c;
  final AppLang lang;
  final bool dim;
  const _CategoryItem(this.c, {required this.lang, required this.dim});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => Navigator.of(context).push(fadeRoute(PartnersScreen.category(c, lang))),
        child: Opacity(
          opacity: dim ? 0.45 : 1,
          child: SizedBox(
            width: 76,
            child: Column(children: [
              CategoryIcon(c, size: 56),
              const SizedBox(height: 7),
              Text(
                c.nameIn(lang),
                style: Txt.small.copyWith(color: AppColors.text, fontSize: 11, height: 1.2),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
        ),
      );
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 24, 20, 0),
        child: Column(children: [
          ShimmerBox(height: 150, radius: 18),
          SizedBox(height: 24),
          ShimmerBox(height: 84, radius: 18),
          SizedBox(height: 24),
          ShimmerBox(height: 240, radius: 18),
        ]),
      );
}

/// One-line reminder of the next booking.
class _UpcomingRow extends StatelessWidget {
  final Booking booking;
  const _UpcomingRow({required this.booking});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () =>
          Navigator.of(context)
              .push(fadeRoute(BookingDetailScreen(bookingId: booking.id))),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.event_rounded, size: 17, color: AppColors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: booking.partnerName,
                      style: Txt.h3.copyWith(fontSize: 13),
                    ),
                    TextSpan(
                      text:
                          '  ·  ${booking.datesShort}, ${booking.slotLabel}',
                      style: Txt.small,
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Small, quiet entry point for creators/partners from the customer home.
class _PartnerCta extends StatelessWidget {
  const _PartnerCta();

  @override
  Widget build(BuildContext context) {
    void openPartner({bool login = false}) {
      Navigator.of(context).push(
        fadeRoute(login ? const LoginScreen(role: Role.vendor) : const SignupRoleScreen(partner: true)),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.storefront_outlined, size: 18, color: AppColors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Are you a photographer, studio or creator?'), style: Txt.h3.copyWith(fontSize: 13)),
                const SizedBox(height: 4),
                Text(tr('List your work and get bookings on Art Crew.'), style: Txt.small),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Pressable(
                      onTap: () => openPartner(),
                      child: Text(tr('Join as partner'), style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700)),
                    ),
                    Text('·', style: Txt.small),
                    Pressable(
                      onTap: () => openPartner(login: true),
                      child: Text(tr('Partner login'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
