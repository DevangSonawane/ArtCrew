import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../screens/customer/vendor_detail_screen.dart';
import '../screens/shared/booking_detail_screen.dart';
import '../state/app_state.dart';
import 'common.dart';

class FavButton extends StatelessWidget {
  final String vendorId;
  final double size;
  const FavButton(this.vendorId, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final fav = context.select<AppState, bool>(
      (s) => s.favourites.contains(vendorId),
    );
    return GlassButton(
      size: size,
      icon: fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      color: fav ? const Color(0xFFF87171) : Colors.white,
      onTap: () async {
        final state = context.read<AppState>();
        if (state.role != Role.customer) return showToast(context, 'Log in as a client to save partners', icon: Icons.info_outline_rounded);
        try {
          await state.toggleFavourite(vendorId);
        } catch (e) {
          if (context.mounted) showError(context, e);
        }
      },
    );
  }
}

String _priceLine(BuildContext context, Vendor v) {
  final p = context.read<AppState>().startingPrice(v);
  if (p <= 0) return 'Price on request';
  return v.isStudio ? '${money(p)}/hr' : 'from ${money(p)}';
}

/// Tall image-led card for the "Top rated" carousel.
class FeaturedVendorCard extends StatelessWidget {
  final Vendor v;
  const FeaturedVendorCard(this.v, {super.key});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => Navigator.of(context).push(
        fadeRoute(VendorDetailScreen(vendor: v, heroTag: 'cover-featured-${v.id}')),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetImg(v.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.35, 1],
                  colors: [Colors.transparent, Color(0xD9000000)],
                ),
              ),
            ),
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.star_rounded, size: 13, color: Colors.black),
                  const SizedBox(width: 3),
                  Text(v.ratingLabel, style: Txt.small.copyWith(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 11.5)),
                  Text(' (${v.reviewCount})', style: Txt.small.copyWith(color: const Color(0xFF7A746C), fontSize: 11)),
                ]),
              ),
            ),
            Positioned(top: 8, right: 8, child: FavButton(v.id, size: 34)),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (v.isCreator && v.handle != null)
                    Text(v.followers == null ? v.handle! : '${v.handle} · ${v.followers}', style: Txt.small.copyWith(color: Colors.white.withValues(alpha: 0.75), fontSize: 11)),
                  Text(
                    v.name,
                    style: Txt.h2.copyWith(color: Colors.white, fontSize: 15.5, height: 1.25),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    v.area,
                    style: Txt.small.copyWith(color: Colors.white.withValues(alpha: 0.75), fontSize: 11.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(_priceLine(context, v), style: Txt.small.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// List card: thumbnail, name, one meta line, rating and price.
class VendorListCard extends StatelessWidget {
  final Vendor v;
  const VendorListCard(this.v, {super.key});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => Navigator.of(context).push(
        fadeRoute(VendorDetailScreen(vendor: v, heroTag: 'cover-list-${v.id}')),
      ),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 64,
              height: 64,
              child: v.isCreator
                  ? ClipOval(child: NetImg(v.avatar))
                  : NetImg(v.cover, radius: BorderRadius.circular(12)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(child: Text(v.name, style: Txt.h3, overflow: TextOverflow.ellipsis)),
                    if (v.verified && !v.isNew) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.verified_rounded, size: 14, color: AppColors.text),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    v.isCreator && v.handle != null ? (v.followers == null ? v.handle! : '${v.handle} · ${v.followers} followers') : v.tagline,
                    style: Txt.small,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.star_rounded, color: AppColors.text, size: 13),
                      Flexible(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: ' ${v.ratingLabel}', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700)),
                            TextSpan(text: '  ·  ${v.area}'),
                          ]),
                          style: Txt.small.copyWith(fontSize: 11.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (context.read<AppState>().startingPrice(v) case final p when p > 0) ...[
                  Text(money(p), style: Txt.h3),
                  Text(v.isStudio ? 'per hour' : 'starting', style: Txt.small.copyWith(fontSize: 11)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact booking row for the client or the partner.
class BookingCard extends StatelessWidget {
  final Booking b;
  const BookingCard(this.b, {super.key});

  @override
  Widget build(BuildContext context) {
    final partner = context.select<AppState, bool>((s) => s.role == Role.vendor);
    final name = partner ? b.clientName : b.partnerName;
    return Card2(
      padding: const EdgeInsets.all(12),
      onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: b.id))),
      child: Row(
        children: [
          Avatar(url: partner ? b.clientAvatar : b.partnerAvatar, name: name, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${b.datesShort} · ${b.slotLabel}', style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(money(b.total), style: Txt.h3),
              const SizedBox(height: 4),
              StatusChip(b.status),
            ],
          ),
        ],
      ),
    );
  }
}

/// One client review.
class ReviewTile extends StatelessWidget {
  final Review r;
  const ReviewTile(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    return Card2(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(url: r.avatar, name: r.name, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, style: Txt.h3),
                    Text(r.when, style: Txt.small.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Row(
                children: List.generate(
                  5,
                  (i) => Icon(
                    i + 1 <= r.rating
                        ? Icons.star_rounded
                        : (i + 0.5 <= r.rating
                              ? Icons.star_half_rounded
                              : Icons.star_outline_rounded),
                    size: 15,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
          ),
          if (r.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(r.text, style: Txt.bodyMuted.copyWith(height: 1.5)),
          ],
        ],
      ),
    );
  }
}
