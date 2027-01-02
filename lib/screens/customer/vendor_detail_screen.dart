import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/catalogue_widgets.dart';
import '../../widgets/common.dart';
import '../enquiries/send_enquiry_screen.dart';
import '../../widgets/package_widgets.dart';
import 'booking_flow_screen.dart';
import 'package_group_screen.dart';
import 'reviews_screen.dart';
import 'shortlists_screen.dart';
import '../../data/api/api_client.dart';

class VendorDetailScreen extends StatefulWidget {
  final Vendor vendor;

  /// Hero tag of the card that opened this page, so the cover image flies in from it.
  final String? heroTag;
  const VendorDetailScreen({super.key, required this.vendor, this.heroTag});

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  Vendor get vendor => widget.vendor;
  String? get heroTag => widget.heroTag;
  List<DayAvailability>? _days;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// GET /partners/{id} for the full profile, then the next 30 days of availability.
  Future<void> _load() async {
    final s = context.read<AppState>();
    if (vendor.id == s.myVendorId && s.myVendor != null) return; // own preview: already loaded
    setState(() => _error = null);
    try {
      await s.loadPartner(vendor.id);
    } on ApiException catch (e) {
      if (mounted && s.detailFor(vendor.id) == null) setState(() => _error = e.userMessage);
      return;
    }
    try {
      final days = await s.availability(vendor.id, days: 30);
      if (mounted) setState(() => _days = days);
    } catch (_) {
      // Availability is a nice-to-have on this page.
    }
  }

  /// Chats belong to a booking, so there is nothing to open before one is paid.
  void _openChat(BuildContext context) => showToast(
        context,
        tr('Chat opens once you pay the advance. To ask something first, tap Get quotes.'),
        icon: Icons.info_outline_rounded,
      );

  /// "Get quotes": a custom quotation instead of the listed price.
  void _getQuotes(BuildContext context, Vendor v, {Package? package}) {
    final state = context.read<AppState>();
    if (state.user == null) return;
    Navigator.of(context).push(fadeRoute(SendEnquiryScreen(
      partners: [v],
      shootType: package?.occasion,
      details: package == null ? null : tr('I\'m interested in your "{0}" package. ', [package.name]),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final own = vendor.id == state.myVendorId && state.myVendor != null;
    final v = own ? state.myVendor! : (state.detailFor(vendor.id) ?? vendor);
    final loaded = own || state.detailFor(vendor.id) != null;
    final catalogue = state.catalogueFor(v.id);
    final addOns = catalogue.addOns;
    final packages = v.isStudio ? const <Package>[] : catalogue.packages;
    void book([Package? p]) {
      // Packages, hours and add-ons come with the full profile.
      if (loaded) Navigator.of(context).push(fadeRoute(BookingFlowScreen(vendor: v, initialPackage: p)));
    }
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverAppBar(
                expandedHeight: v.isStudio ? 380 : 64,
                pinned: true,
                stretch: true,
                backgroundColor: AppColors.bg,
                automaticallyImplyLeading: false,
                leading: Padding(
                  padding: const EdgeInsets.all(6),
                  child: GlassButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: () => Navigator.pop(context),
                  ),
                ),
                actions: [
                  if (state.role != Role.vendor) ...[
                    Semantics(
                      label: tr('Save to list'),
                      button: true,
                      child: GlassButton(
                        icon: Icons.playlist_add_rounded,
                        onTap: () => showSaveToShortlistSheet(context, v),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  FavButton(v.id, size: 44),
                  const SizedBox(width: 12),
                ],
                flexibleSpace: v.isStudio
                    ? FlexibleSpaceBar(
                        stretchModes: const [StretchMode.zoomBackground],
                        background: Stack(
                          fit: StackFit.expand,
                          children: [
                            NetImg(v.cover),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: [0, 0.3, 0.75, 1],
                                  colors: [
                                    Color(0x99000000),
                                    Colors.transparent,
                                    Colors.transparent,
                                    AppColors.bg,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : null,
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 140),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accentSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              v.typeLabel.toUpperCase(),
                              style: Txt.tiny.copyWith(
                                color: AppColors.accent,
                                letterSpacing: Txt.sp(1),
                              ),
                            ),
                          ),
                          if (v.isNew)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                tr('NEW ON ART CREW'),
                                style: Txt.tiny.copyWith(
                                  color: AppColors.success,
                                  letterSpacing: Txt.sp(1),
                                ),
                              ),
                            )
                          else
                            RatingPill(v.rating, count: v.reviewCount),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Flexible(child: Text(v.name, style: Txt.h1)),
                          if (v.verified) ...[
                            const SizedBox(width: 8),
                            Icon(
                              Icons.verified_rounded,
                              color: AppColors.accent,
                              size: 22,
                            ),
                          ],
                        ],
                      ),
                      if (v.isCreator && v.handle != null) ...[
                        const SizedBox(height: 6),
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(20)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.camera_alt_outlined, size: 14, color: AppColors.accent),
                              const SizedBox(width: 5),
                              Text(v.handle!, overflow: TextOverflow.ellipsis, style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          Flexible(child: Text(tr('{0} followers · {1} {2}', [v.followers, v.shootsDone, v.shootsDone == 1 ? tr('collab') : tr('collabs')]), style: Txt.small, overflow: TextOverflow.ellipsis)),
                        ]),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: 16,
                            color: AppColors.muted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              v.tagline.isEmpty ? v.area : '${v.area}  ·  ${v.tagline}',
                              style: Txt.bodyMuted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      if (v.isStudio) ...[
                        const SizedBox(height: 20),
                        // Stats
                        Row(
                          children: [
                            _Stat(
                              v.isStudio
                                  ? tr('{0} yrs', [v.experienceYears])
                                  : tr('{0} yrs', [v.experienceYears]),
                              v.isStudio ? tr('Operating') : tr('Experience'),
                              Icons.workspace_premium_rounded,
                            ),
                            _Stat(
                              '${v.shootsDone}',
                              tr('Shoots done'),
                              Icons.camera_rounded,
                            ),
                            if (v.responseTime.isNotEmpty)
                              _Stat(
                                v.responseTime,
                              tr('Responds'),
                              Icons.bolt_rounded,
                            ),
                          ],
                        ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.2),
                        const SizedBox(height: 16),
                        // Contact
                        Row(
                          children: [
                            Expanded(
                              child: OutlineBtn(
                                label: tr('Message'),
                                icon: Icons.chat_bubble_outline_rounded,
                                onTap: () => _openChat(context),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlineBtn(
                                label: tr('Call'),
                                icon: Icons.call_rounded,
                                color: AppColors.success,
                                onTap: () => showComingSoon(context, tr('Calling')),
                              ),
                            ),
                          ],
                        ).animate().fadeIn(delay: 160.ms),
                        const SizedBox(height: 26),
                        Text(v.bio.isEmpty ? (v.isStudio ? tr('Best suited for') : tr('Specialties')) : tr('About'), style: Txt.h2),
                        const SizedBox(height: 8),
                        if (v.bio.isNotEmpty) ...[
                          Text(
                            v.bio,
                            style: Txt.bodyMuted.copyWith(height: 1.55),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in v.specialties)
                              Tag(s, icon: Icons.auto_awesome_rounded),
                          ],
                        ),
                      ],
                      if (v.isStudio && v.sizeSqft != null) ...[
                        const SizedBox(height: 26),
                        Text(tr('The space'), style: Txt.h2),
                        const SizedBox(height: 12),
                        Card2(
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  _SpaceFact(
                                    Icons.square_foot_rounded,
                                    tr('{0} ft²', [money(v.sizeSqft!).substring(1)]),
                                    tr('Floor area'),
                                  ),
                                  _SpaceFact(
                                    Icons.view_quilt_rounded,
                                    '${v.sets ?? 1}',
                                    (v.sets ?? 1) > 1 ? tr('Sets') : tr('Set'),
                                  ),
                                  _SpaceFact(
                                    Icons.groups_rounded,
                                    '${v.capacity ?? '-'}',
                                    tr('Max people'),
                                  ),
                                  _SpaceFact(
                                    Icons.timelapse_rounded,
                                    tr('{0} hr', [v.minHours]),
                                    tr('Minimum'),
                                  ),
                                ],
                              ),
                              if (v.ownerName != null) ...[
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Divider(
                                    height: 1,
                                    color: AppColors.border,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Avatar(name: v.ownerName!, size: 32),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tr('Hosted by {0}', [v.ownerName]),
                                            style: Txt.h3,
                                          ),
                                          Text(
                                            tr('Studio owner'),
                                            style: Txt.small,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (v.isStudio && v.studioTypes.isNotEmpty) ...[
                        const SizedBox(height: 26),
                        Text(tr('Studio type'), style: Txt.h2),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in v.studioTypes)
                              Tag(a, icon: Icons.check_circle_rounded),
                          ],
                        ),
                      ],
                      if (v.amenities.isNotEmpty) ...[
                        const SizedBox(height: 26),
                        Text(tr('Amenities'), style: Txt.h2),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in v.amenities)
                              Tag(a, icon: Icons.check_circle_rounded),
                          ],
                        ),
                      ],
                      if (v.isStudio && v.equipment.isNotEmpty) ...[
                        const SizedBox(height: 26),
                        Text(tr('Equipment included'), style: Txt.h2),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in v.equipment)
                              Tag(a, icon: Icons.check_circle_rounded),
                          ],
                        ),
                      ],
                      const SizedBox(height: 26),
                      SectionTitle(
                        tr('Portfolio'),
                        action: tr('{0} photos', [v.portfolio.length]),
                      ),
                      const SizedBox(height: 12),
                      _Portfolio(v),
                      if (!v.isStudio) ...[
                        const SizedBox(height: 22),
                        Divider(height: 1, color: AppColors.border),
                        const SizedBox(height: 22),
                      ] else
                        const SizedBox(height: 26),
                      if (v.isStudio) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _PriceCard(
                                tr('Hourly'),
                                money(v.hourlyRate),
                                tr('per hour · min {0} hr', [v.minHours]),
                                Icons.schedule_rounded,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _PriceCard(
                                tr('Full day'),
                                money(v.dayRate),
                                tr('10 hrs · best value'),
                                Icons.wb_sunny_rounded,
                                highlight: true,
                              ),
                            ),
                          ],
                        ),
                        if (addOns.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          SectionTitle(
                            tr('Add-ons'),
                            action: '${addOns.length} ${addOns.length == 1 ? 'extra' : 'extras'}',
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tr('Pick these while booking. Charged once per booking.'),
                            style: Txt.small,
                          ),
                          const SizedBox(height: 10),
                          Card2(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Column(
                              children: [
                                for (final (i, a) in addOns.indexed) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      color: AppColors.border,
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          a.icon,
                                          size: 18,
                                          color: AppColors.accent,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(a.name, style: Txt.body),
                                        ),
                                        Text(
                                          '+${money(a.price)}',
                                          style: Txt.h3,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ] else ...[
                        // Custom full-day coverage is only relevant when this
                        // photographer has not published bookable packages.
                        if (packages.isEmpty)
                          Pressable(
                            onTap: () => book(),
                            child: _PriceCard(
                              tr('Custom coverage'),
                              money(v.dayRate),
                              tr('Whole-day coverage · pick any free date'),
                              Icons.wb_sunny_rounded,
                              highlight: true,
                              horizontal: true,
                            ),
                          ),
                        if (packages.isNotEmpty) ...[
                          SectionTitle(
                            tr('Packages'),
                            action: tr('{0} on offer', [packages.length]),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tr('Choose a complete package or book only the services you need.'),
                            style: Txt.small,
                          ),
                          const SizedBox(height: 12),
                          for (final g in catalogue.groups)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: GroupCard(
                                g,
                                catalogue: catalogue,
                                fallbackCover: v.cover,
                                onTap: () => Navigator.of(context).push(fadeRoute(PackageGroupScreen(
                                  vendor: v,
                                  groupId: g.id,
                                  onBook: state.role == Role.vendor ? null : book,
                                  onEnquire: state.role == Role.vendor ? null : (p) => _getQuotes(context, v, package: p),
                                ))),
                              ),
                            ),
                          if (catalogue.loosePackages.isNotEmpty) Card2(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              children: [
                                for (final (i, p) in catalogue.loosePackages.indexed) ...[
                                  if (i > 0)
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: Divider(
                                        height: 1,
                                        color: AppColors.border,
                                      ),
                                    ),
                                  PackageCard(
                                        p,
                                        flat: true,
                                        collapsible: true,
                                        addOns: [for (final a in addOns) if (a.packageId == p.id) a],
                                        actionLabel: tr('Book'),
                                        onAction: () => book(p),
                                        secondaryLabel: tr('Enquire'),
                                        onSecondary: () => _getQuotes(context, v, package: p),
                                      )
                                      .animate()
                                      .fadeIn(delay: (60 * i).ms)
                                      .slideY(begin: 0.08),
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        Divider(height: 1, color: AppColors.border),
                        const SizedBox(height: 26),
                        Row(
                          children: [
                            Expanded(
                              child: OutlineBtn(
                                label: tr('Message'),
                                icon: Icons.chat_bubble_outline_rounded,
                                onTap: () => _openChat(context),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlineBtn(
                                label: tr('Call'),
                                icon: Icons.call_rounded,
                                color: AppColors.success,
                                onTap: () => showComingSoon(context, tr('Calling')),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Divider(height: 1, color: AppColors.border),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            _Stat(
                              tr('{0} yrs', [v.experienceYears]),
                              tr('Experience'),
                              Icons.workspace_premium_rounded,
                            ),
                            _Stat(
                              '${v.shootsDone}',
                              tr('Shoots done'),
                              Icons.camera_rounded,
                            ),
                            if (v.responseTime.isNotEmpty)
                              _Stat(
                                v.responseTime,
                              tr('Responds'),
                              Icons.bolt_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Divider(height: 1, color: AppColors.border),
                        const SizedBox(height: 26),
                        Text(v.bio.isEmpty ? (v.isStudio ? tr('Best suited for') : tr('Specialties')) : tr('About'), style: Txt.h2),
                        const SizedBox(height: 8),
                        if (v.bio.isNotEmpty) ...[
                          Text(
                            v.bio,
                            style: Txt.bodyMuted.copyWith(height: 1.55),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in v.specialties)
                              Tag(s, icon: Icons.auto_awesome_rounded),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Divider(height: 1, color: AppColors.border),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.success.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.shield_rounded,
                              color: AppColors.success,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr('Pay 30% to book and the rest to them directly. Full refund up to 7 days before the shoot.'),
                                style: Txt.small.copyWith(
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 26),
                      if (_days != null && _days!.isNotEmpty) ...[
                        SectionTitle(tr('Availability')),
                        const SizedBox(height: 12),
                        _AvailabilityStrip(_days!),
                        const SizedBox(height: 26),
                      ],
                      SectionTitle(
                        tr('Reviews'),
                        action: v.reviewCount == 0 ? null : tr('See all {0}', [v.reviewCount]),
                        onAction: () => Navigator.of(context).push(fadeRoute(ReviewsScreen(vendor: v))),
                      ),
                      const SizedBox(height: 12),
                      if (v.reviews.isEmpty)
                        Text(
                          v.reviewCount == 0 ? tr('No reviews yet. Reviews appear after completed bookings.') : tr('Tap See all to read them.'),
                          style: Txt.bodyMuted,
                        ),
                      for (final r in v.reviews) ...[
                        ReviewTile(r, partnerName: v.name),
                        const SizedBox(height: 10),
                      ],
                      if (!loaded && _error != null) ...[
                        const SizedBox(height: 16),
                        ErrorRetry(message: _error!, onRetry: _load),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          // Sticky booking bar (clients only; partners can't book)
          if (state.role != Role.vendor) Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child:
                Container(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    14,
                    20,
                    14 + MediaQuery.of(context).padding.bottom,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    border: Border(
                      top: BorderSide(color: AppColors.border),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.4),
                        blurRadius: 30,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      if (MediaQuery.sizeOf(context).width >= 360) ...[Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Starting from'), style: Txt.small),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: money(state.startingPrice(v)),
                                  style: Txt.h2,
                                ),
                                if (v.isStudio)
                                  TextSpan(text: tr(' /hr'), style: Txt.small),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 12)],
                      Expanded(
                        child: Row(children: [
                          Expanded(
                            child: OutlineBtn(
                              label: tr('Get quotes'),
                              height: 50,
                              onTap: () => _getQuotes(context, v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GradientButton(
                              label: tr('Book now'),
                              onTap: loaded ? () => book() : null,
                            ),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ).animate().slideY(
                  begin: 1,
                  duration: 500.ms,
                  curve: Curves.easeOutCubic,
                ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  const _Stat(this.value, this.label, this.icon);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.accent, size: 20),
            const SizedBox(height: 6),
            Text(value, style: Txt.h3),
            Text(label, style: Txt.small.copyWith(fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class _SpaceFact extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _SpaceFact(this.icon, this.value, this.label);

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Icon(icon, size: 19, color: AppColors.accent),
        const SizedBox(height: 6),
        Text(
          value,
          style: Txt.h3,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(label, style: Txt.small.copyWith(fontSize: 11)),
      ],
    ),
  );
}

class _PriceCard extends StatelessWidget {
  final String title;
  final String price;
  final String sub;
  final IconData icon;
  final bool highlight;
  final bool horizontal;
  const _PriceCard(
    this.title,
    this.price,
    this.sub,
    this.icon, {
    this.highlight = false,
    this.horizontal = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        gradient: highlight
            ? LinearGradient(colors: [AppColors.accentSoft, AppColors.surface])
            : null,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: highlight ? AppColors.accent : AppColors.border,
        ),
      ),
      child: horizontal
          ? Row(
              children: [
                Icon(icon, color: AppColors.accent, size: 24),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Txt.h3),
                      const SizedBox(height: 2),
                      Text(sub, style: Txt.small.copyWith(fontSize: 11.5)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(price, style: Txt.h2),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: AppColors.accent, size: 22),
                const SizedBox(height: 10),
                Text(title, style: Txt.small),
                Text(price, style: Txt.h2),
                const SizedBox(height: 2),
                Text(sub, style: Txt.small.copyWith(fontSize: 11)),
              ],
            ),
    );
  }
}

/// The portfolio, with a chip per album when the partner made some.
class _Portfolio extends StatefulWidget {
  final Vendor v;
  const _Portfolio(this.v);

  @override
  State<_Portfolio> createState() => _PortfolioState();
}

class _PortfolioState extends State<_Portfolio> {
  String? _album;

  @override
  Widget build(BuildContext context) {
    final albums = widget.v.albums;
    final open = albums.where((a) => a.name == _album).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (albums.isNotEmpty) ...[
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            children: [
              for (final a in [null, ...albums])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(a == null ? tr('All photos') : '${a.name} ${a.photos.length}'),
                    showCheckmark: false,
                    labelStyle: Txt.small.copyWith(color: open == a ? AppColors.onPrimary : AppColors.text, fontWeight: FontWeight.w600),
                    selected: open == a,
                    onSelected: (_) => setState(() => _album = a?.name),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      _PortfolioGrid(open?.photos ?? widget.v.portfolio, key: ValueKey(open?.name)),
    ]);
  }
}

class _PortfolioGrid extends StatelessWidget {
  final List<String> photos;
  const _PortfolioGrid(this.photos, {super.key});

  @override
  Widget build(BuildContext context) {
    void open(int i) =>
        Navigator.of(context)
            .push(fadeRoute(_PhotoViewer(photos: photos, initial: i)));
    Widget tile(int i) => Pressable(
      onTap: () => open(i),
      child: SizedBox.expand(
        child: Hero(
          tag: 'photo-${photos[i]}-$i',
          child: NetImg(photos[i], radius: BorderRadius.circular(18)),
        ),
      ),
    );
    if (photos.length < 6) {
      return GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [for (var i = 0; i < photos.length; i++) tile(i)],
      );
    }
    return Column(
      children: [
        SizedBox(
          height: 230,
          child: Row(
            children: [
              Expanded(flex: 3, child: tile(0)),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    Expanded(child: tile(1)),
                    const SizedBox(height: 8),
                    Expanded(child: tile(2)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: Row(
            children: [
              Expanded(child: tile(3)),
              const SizedBox(width: 8),
              Expanded(child: tile(4)),
              const SizedBox(width: 8),
              Expanded(child: tile(5)),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  final List<String> photos;
  final int initial;
  const _PhotoViewer({required this.photos, required this.initial});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late int _i = widget.initial;
  late final _c = PageController(initialPage: widget.initial);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _c,
            onPageChanged: (i) => setState(() => _i = i),
            itemCount: widget.photos.length,
            itemBuilder: (_, i) => InteractiveViewer(
              child: Center(
                child: Hero(
                  tag: 'photo-${widget.photos[i]}-$i',
                  child: NetImg(
                    widget.photos[i].replaceAll('w=800', 'w=1400'),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  GlassButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_i + 1} / ${widget.photos.length}',
                      style: Txt.small.copyWith(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Next 30 days: open, busy or off. From GET /partners/{id}/availability.
class _AvailabilityStrip extends StatelessWidget {
  final List<DayAvailability> days;
  const _AvailabilityStrip(this.days);

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final open = days.where((d) => d.available).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('{0} of {1} days open in the next month', [open, days.length]), style: Txt.small),
      const SizedBox(height: 10),
      SizedBox(
        height: 66,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: days.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final d = days[i];
            final partly = d.available && d.busyHours.isNotEmpty;
            return Tooltip(
              message: d.available ? (partly ? tr('Some hours booked') : trIn('status', 'Open')) : (d.reason ?? tr('Not available')),
              child: Container(
                width: 48,
                decoration: BoxDecoration(
                  color: d.available ? AppColors.surface : AppColors.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: d.available ? AppColors.border : Colors.transparent),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(tr(_wd[d.date.weekday - 1]), style: Txt.tiny.copyWith(color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Text('${d.date.day}',
                      style: Txt.h3.copyWith(
                        color: d.available ? AppColors.text : AppColors.muted,
                        decoration: d.available ? null : TextDecoration.lineThrough,
                      )),
                  const SizedBox(height: 4),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: !d.available ? Colors.transparent : (partly ? AppColors.accent : AppColors.success),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}
