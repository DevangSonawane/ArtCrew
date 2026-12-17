import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';
import 'vendor_detail_screen.dart';
import '../shared/notifications_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onSeeBookings;
  const HomeScreen({super.key, required this.onSeeBookings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _type = 0; // index into _types
  String _category = 'All';
  String _area = 'All of Ludhiana';
  String _query = '';
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Server search (GET /search), 350 ms after the user stops typing.
  void _onQuery(String v) {
    setState(() => _query = v.trim());
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      context.read<AppState>().search(
        _query,
        area: _area == 'All of Ludhiana' ? null : _area,
      );
    });
  }

  static const _types = [
    VendorType.studio,
    VendorType.photographer,
    VendorType.creator,
  ];
  static const _cats = {
    VendorType.photographer: [
      'All',
      'Wedding',
      'Pre-wedding',
      'Maternity',
      'Newborn',
      'Product',
      'Event',
    ],
    VendorType.studio: ['All', 'Fashion', 'Product', 'Portrait', 'Reels'],
    VendorType.creator: [
      'All',
      'Food',
      'Fashion',
      'Beauty',
      'Events',
      'Lifestyle',
    ],
  };

  VendorType get _vt => _types[_type];

  List<Vendor> _filtered(List<Vendor> all) {
    final q = _query.toLowerCase();
    return all.where((v) {
      if (q.isEmpty && v.type != _vt) return false;
      if (q.isEmpty && _category != 'All' && !v.specialties.contains(_category)) {
        return false;
      }
      if (q.isEmpty && _area != 'All of Ludhiana' && v.area != _area) {
        return false;
      }
      if (q.isNotEmpty &&
          !('${v.name} ${v.tagline} ${v.area} ${v.handle ?? ''} ${v.specialties.join(' ')}')
              .toLowerCase()
              .contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  List<Widget> _searchSlivers(AppState state) {
    final r = state.searchResults;
    if (r == null || (state.searching && r.isEmpty)) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  const ShimmerBox(height: 90, radius: 20),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ];
    }
    if (state.searchError != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: ErrorRetry(
              message: state.searchError!,
              onRetry: () => _onQuery(_search.text),
            ),
          ),
        ),
      ];
    }
    if (r.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: 'Nothing for "$_query" yet',
              subtitle: 'No partner offers this yet. New studios, freelancers and creators are joining every week.',
            ),
          ),
        ),
      ];
    }
    Widget header(String title, int count) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
      child: Row(
        children: [
          Text(title, style: Txt.h2),
          const SizedBox(width: 8),
          Text('$count', style: Txt.small.copyWith(color: AppColors.muted)),
        ],
      ),
    );
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Text(
            '${r.packages.length} packages · ${r.vendorCount} listings for "$_query"',
            style: Txt.small.copyWith(color: AppColors.muted),
          ),
        ),
      ),
      if (r.packages.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Packages', r.packages.length)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: r.packages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => SizedBox(
                width: 220,
                child: _PackageHitCard(r.packages[i]),
              ).animate().fadeIn(delay: (40 * i).ms, duration: 300.ms),
            ),
          ),
        ),
      ],
      for (final e in r.byType.entries)
        if (e.value.isNotEmpty) ...[
          SliverToBoxAdapter(child: header(e.key.plural, e.value.length)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: e.value.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) =>
                  VendorListCard(e.value[i])
                      .animate()
                      .fadeIn(delay: (40 * i).ms, duration: 300.ms),
            ),
          ),
        ],
    ];
  }

  void _pickArea(List<Vendor> all) {
    final areas = [
      'All of Ludhiana',
      ...{for (final v in all) v.area},
    ];
    showModalBottomSheet(
      context: context,
      builder: (_) => SheetContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ludhiana, Punjab', style: Txt.h1),
            const SizedBox(height: 4),
            Text('Pick a locality', style: Txt.bodyMuted),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in areas)
                  Pressable(
                    onTap: () {
                      setState(() => _area = a);
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: a == _area
                            ? AppColors.primary
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: a == _area
                              ? AppColors.primary
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        a,
                        style: Txt.small.copyWith(
                          color: a == _area
                              ? AppColors.onPrimary
                              : AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    if (user == null) return const SizedBox.shrink();
    final list = _filtered(state.vendors);
    final featured = ([
      ...list,
    ]..sort((a, b) => b.rating.compareTo(a.rating))).take(4).toList();
    final next = state.nextBooking;
    final cats = _cats[_vt]!;

    return RefreshIndicator(
      color: AppColors.text,
      onRefresh: () =>
          Future.wait([state.loadVendors(force: true), state.loadFavourites()]),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Avatar(
                          url: state.userAvatar,
                          name: user.name,
                          size: 40,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Pressable(
                            onTap: () => _pickArea(state.vendors),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${greeting()}, ${user.name.split(' ').first}',
                                  style: Txt.h3,
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.location_on_outlined,
                                      size: 13,
                                      color: AppColors.muted,
                                    ),
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: Text(
                                        _area == 'All of Ludhiana'
                                            ? 'Ludhiana, Punjab'
                                            : '$_area, Ludhiana',
                                        style: Txt.small,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: AppColors.muted,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconBtn(
                          icon: Icons.notifications_none_rounded,
                          badge: context.select<AppState, int>((s) => s.unreadNotifications),
                          onTap: () => Navigator.of(context).push(fadeRoute(const NotificationsScreen())),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Find your crew',
                      style: Txt.display.copyWith(fontSize: 28),
                    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1),
                    const SizedBox(height: 4),
                    Text(
                      'Studios, freelancers and creators near you',
                      style: Txt.bodyMuted,
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onChanged: _onQuery,
                      style: Txt.body,
                      decoration: InputDecoration(
                        hintText: 'Try "kids photographer" or "haldi"',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: AppColors.muted,
                          size: 20,
                        ),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: AppColors.muted,
                                  size: 18,
                                ),
                                onPressed: () {
                                  _search.clear();
                                  FocusScope.of(context).unfocus();
                                  _onQuery('');
                                },
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(26),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(26),
                          borderSide: BorderSide(color: AppColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(26),
                          borderSide: BorderSide(
                            color: AppColors.text,
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                    if (_query.isEmpty) ...[
                      const SizedBox(height: 20),
                      _TypeTabs(
                        types: _types,
                        index: _type,
                        onChanged: (i) => setState(() {
                          _type = i;
                          _category = 'All';
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_query.isEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 50,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  itemCount: cats.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final sel = cats[i] == _category;
                    return Pressable(
                      onTap: () => setState(() => _category = cats[i]),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sel ? AppColors.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: sel ? AppColors.primary : AppColors.border,
                          ),
                        ),
                        child: Text(
                          cats[i],
                          style: Txt.small.copyWith(
                            color: sel ? AppColors.onPrimary : AppColors.text,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          if (next != null && _query.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: _UpcomingRow(booking: next),
              ),
            ),
          if (_query.isNotEmpty)
            ..._searchSlivers(state)
          else if (state.loadingVendors)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  children: [
                    const ShimmerBox(height: 260, radius: 24),
                    const SizedBox(height: 16),
                    for (var i = 0; i < 4; i++) ...[
                      const ShimmerBox(height: 90, radius: 20),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            )
          else if (state.vendorsError != null && state.vendors.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: ErrorRetry(
                  message: state.vendorsError!,
                  onRetry: () => state.loadVendors(force: true),
                ),
              ),
            )
          else if (state.vendors.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.storefront_outlined,
                title: 'Partners are joining',
                subtitle: 'Studios, photographers and creators in Ludhiana will show up here as they go live.',
              ),
            )
          else if (list.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'No matches',
                subtitle: 'Try another category, locality or search.',
              ),
            )
          else ...[
            if (_query.isEmpty && featured.length > 1) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                  child: SectionTitle('Top rated'),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 240,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: featured.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) =>
                        SizedBox(
                              width: 190,
                              child: FeaturedVendorCard(featured[i]),
                            )
                            .animate()
                            .fadeIn(delay: (60 * i).ms, duration: 350.ms)
                            .slideX(begin: 0.1),
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                child: SectionTitle(
                  _query.isEmpty
                      ? '${_vt.plural} in ${_area == 'All of Ludhiana' ? 'Ludhiana' : _area}'
                      : '${list.length} result${list.length == 1 ? '' : 's'}',
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) =>
                    VendorListCard(list[i])
                        .animate()
                        .fadeIn(delay: (40 * i).ms, duration: 300.ms),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

/// Equal-width text tabs, centred, with a sliding underline:
/// Studios · Photographers · Creators.
class _TypeTabs extends StatelessWidget {
  final List<VendorType> types;
  final int index;
  final ValueChanged<int> onChanged;
  const _TypeTabs({
    required this.types,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth / types.length;
        return SizedBox(
          height: 44,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(height: 1, color: AppColors.border),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: w * index + w * 0.2,
                width: w * 0.6,
                bottom: 0,
                height: 2,
                child: Container(color: AppColors.text),
              ),
              Row(
                children: [
                  for (final (i, t) in types.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(i),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: Txt.h3.copyWith(
                                fontSize: 14,
                                color: i == index
                                    ? AppColors.text
                                    : AppColors.muted,
                                fontWeight: i == index
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(t.plural, maxLines: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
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

/// A bookable package (or one event inside it, e.g. Haldi) from search.
class _PackageHitCard extends StatelessWidget {
  final PackageHit hit;
  const _PackageHitCard(this.hit);

  @override
  Widget build(BuildContext context) {
    final v = hit.vendor;
    final lines = hit.part?.deliverablesLine ?? hit.package.deliverablesLine;
    return Pressable(
      onTap: () =>
          Navigator.of(context).push(fadeRoute(VendorDetailScreen(vendor: v))),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 92,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImg(v.portfolio.isNotEmpty ? v.portfolio.first : v.cover),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        v.type.label,
                        style: Txt.tiny.copyWith(
                          color: Colors.black,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.title,
                    style: Txt.h3,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    v.name,
                    style: Txt.small.copyWith(color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(money(hit.price), style: Txt.h3),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lines,
                          style: Txt.tiny.copyWith(color: AppColors.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
