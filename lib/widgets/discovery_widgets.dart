import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/discovery.dart';
import '../screens/customer/partners_screen.dart';
import '../screens/customer/search_screen.dart';
import '../screens/customer/vendor_detail_screen.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Greyed out: nobody offers it here, while other categories do have partners.
bool isEmptyCategory(ServiceCategory c, List<ServiceCategory> all) => c.partnerCount == 0 && all.any((x) => x.partnerCount > 0);

/// The admin's icon, or a line icon until one is uploaded.
class CategoryIcon extends StatelessWidget {
  final ServiceCategory c;
  final double size;
  const CategoryIcon(this.c, {super.key, this.size = 56});

  static IconData placeholder(String slug) => switch (slug) {
        'wedding' => Icons.favorite_border_rounded,
        'pre-wedding' => Icons.volunteer_activism_outlined,
        'maternity' => Icons.pregnant_woman_rounded,
        'baby-kids' => Icons.child_care_rounded,
        'birthday' => Icons.cake_outlined,
        'family' => Icons.family_restroom_rounded,
        'corporate-events' => Icons.business_center_outlined,
        'product' => Icons.shopping_bag_outlined,
        'fashion-portfolio' => Icons.checkroom_rounded,
        'food' => Icons.restaurant_rounded,
        'cinematography' => Icons.videocam_outlined,
        'reels-content' => Icons.smart_display_outlined,
        _ => Icons.photo_camera_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(placeholder(c.slug), size: size * 0.42, color: AppColors.text);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: AppColors.surface2, shape: BoxShape.circle),
      child: c.iconUrl == null
          ? fallback
          : Image.network(c.iconUrl!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
    );
  }
}

/// Small rounded choice, filled when selected.
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;
  const ChoicePill({super.key, required this.label, this.selected = false, this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onPrimary : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
            Flexible(
              child: Text(label, style: Txt.small.copyWith(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Live banners, one per page, with dots when there are several.
class BannerCarousel extends StatefulWidget {
  final List<HomeBanner> banners;
  const BannerCarousel(this.banners, {super.key});

  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel> {
  final _pages = PageController(viewportFraction: 0.9);
  int _index = 0;

  /// A partner banner fetches the profile first.
  bool _opening = false;

  @override
  void didUpdateWidget(BannerCarousel old) {
    super.didUpdateWidget(old);
    if (_index >= widget.banners.length) _index = widget.banners.length - 1;
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _open(HomeBanner b) async {
    final state = context.read<AppState>();
    void push(Widget page) => Navigator.of(context).push(fadeRoute(page));
    switch (b.linkType) {
      case null:
        return;
      case BannerLinkType.category:
        final c = state.categoryBySlug(b.linkValue);
        push(c != null ? PartnersScreen.category(c, state.lang) : PartnersScreen(title: b.title, query: PartnerQuery(category: b.linkValue)));
      case BannerLinkType.search:
        push(SearchScreen(initial: b.linkValue));
      case BannerLinkType.url:
        final ok = await launchUrl(Uri.parse(b.linkValue), mode: LaunchMode.externalApplication).catchError((_) => false);
        if (!ok && mounted) showToast(context, tr('Could not open the link'), icon: Icons.error_outline_rounded);
      case BannerLinkType.partner:
        if (_opening) return;
        setState(() => _opening = true);
        try {
          final v = await state.loadPartner(b.linkValue);
          if (mounted) push(VendorDetailScreen(vendor: v));
        } catch (e) {
          if (mounted) showError(context, e);
        } finally {
          if (mounted) setState(() => _opening = false);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.banners;
    return Column(children: [
      SizedBox(
        height: 160,
        child: PageView.builder(
          controller: _pages,
          itemCount: list.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: _BannerCard(list[i], busy: _opening && i == _index, onTap: list[i].linkType == null ? null : () => _open(list[i])),
          ),
        ),
      ),
      if (list.length > 1) ...[
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < list.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == _index ? 16 : 5,
              height: 5,
              decoration: BoxDecoration(
                color: i == _index ? AppColors.text : AppColors.border,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ]),
      ],
    ]);
  }
}

class _BannerCard extends StatelessWidget {
  final HomeBanner b;
  final bool busy;
  final VoidCallback? onTap;
  const _BannerCard(this.b, {required this.busy, this.onTap});

  @override
  Widget build(BuildContext context) {
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(fit: StackFit.expand, children: [
        NetImg(b.imageUrl),
        if (b.title.isNotEmpty || b.subtitle.isNotEmpty) ...[
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.3, 1],
                colors: [Colors.transparent, Color(0xCC000000)],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (b.title.isNotEmpty)
                Text(b.title, style: Txt.h2.copyWith(color: Colors.white), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (b.subtitle.isNotEmpty)
                Text(
                  b.subtitle,
                  style: Txt.small.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ]),
          ),
        ],
        if (busy)
          const ColoredBox(
            color: Color(0x66000000),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))),
          ),
      ]),
    );
    return onTap == null ? card : Semantics(button: true, label: b.title, child: Pressable(onTap: onTap, child: card));
  }
}
