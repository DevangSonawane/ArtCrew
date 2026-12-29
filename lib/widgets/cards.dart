import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/api/art_crew_api.dart';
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
        if (state.role != Role.customer) return showToast(context, tr('Log in as a client to save partners'), icon: Icons.info_outline_rounded);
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
  if (p <= 0) return tr('Price on request');
  return v.isStudio ? tr('{0}/hr', [money(p)]) : tr('from {0}', [money(p)]);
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
                  if (!v.isNew) Text(' (${v.reviewCount})', style: Txt.small.copyWith(color: const Color(0xFF7A746C), fontSize: 11)),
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
                    v.isCreator && v.handle != null ? (v.followers == null ? v.handle! : tr('{0} · {1} followers', [v.handle, v.followers])) : v.tagline,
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
                  Text(v.isStudio ? tr('per hour') : tr('starting'), style: Txt.small.copyWith(fontSize: 11)),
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

/// One client review, with optional partner response and "⋮ → Report" menu.
class ReviewTile extends StatelessWidget {
  final Review r;
  final String? partnerName;
  final Widget? footer;
  const ReviewTile(this.r, {super.key, this.partnerName, this.footer});

  @override
  Widget build(BuildContext context) {
    final reply = r.reply;
    final who = (partnerName != null && partnerName!.trim().isNotEmpty) ? partnerName!.trim() : 'partner';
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
              if (r.id.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: tr('Review options'),
                  color: AppColors.surface,
                  icon: Icon(Icons.more_vert_rounded, size: 18, color: AppColors.muted),
                  onSelected: (v) {
                    if (v == 'report') showReportReviewSheet(context, r.id);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'report',
                      child: Row(
                        children: [
                          Icon(Icons.flag_outlined, size: 18, color: AppColors.text),
                          const SizedBox(width: 8),
                          Text(tr('Report'), style: Txt.body),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (r.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(r.text, style: Txt.bodyMuted.copyWith(height: 1.5)),
          ],
          if (reply != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(left: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Response from {0}{1}', [who, reply.isEdited ? tr(' (edited)') : '']),
                    style: Txt.tiny.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(reply.text, style: Txt.small.copyWith(color: AppColors.text, height: 1.45)),
                ],
              ),
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: 10),
            footer!,
          ],
        ],
      ),
    );
  }
}

const _reportReasons = <(String, String)>[
  ('fake', 'Fake review'),
  ('abusive', 'Abusive or offensive'),
  ('spam', 'Spam or advertising'),
  ('personal_info', 'Shares personal information'),
  ('other', 'Something else'),
];

/// Reports a review via `POST /reviews/{id}/report`.
Future<void> showReportReviewSheet(BuildContext context, String reviewId) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReportReviewSheet(reviewId: reviewId),
    );

class _ReportReviewSheet extends StatefulWidget {
  final String reviewId;
  const _ReportReviewSheet({required this.reviewId});

  @override
  State<_ReportReviewSheet> createState() => _ReportReviewSheetState();
}

class _ReportReviewSheetState extends State<_ReportReviewSheet> {
  String _reason = 'fake';
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_busy && (_reason != 'other' || _note.text.trim().isNotEmpty);

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ArtCrewApi.reportReview(widget.reviewId, reason: _reason, note: _note.text.trim());
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, tr('Thanks, our team will look at this review'));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'ALREADY_REPORTED') {
        Navigator.pop(context);
        showToast(context, tr('Thanks, our team will look at this review'));
        return;
      }
      setState(() {
        _busy = false;
        _error = e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        // Flexible, so it scrolls when the keyboard leaves little room.
        child: Flexible(
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Report review'), style: Txt.h1),
              const SizedBox(height: 4),
              Text(tr('Why are you reporting this review?'), style: Txt.bodyMuted),
              const SizedBox(height: 12),
              for (final r in _reportReasons)
                InkWell(
                  onTap: () => setState(() {
                    _reason = r.$1;
                    _error = null;
                  }),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                    child: Row(
                      children: [
                        Icon(
                          _reason == r.$1 ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: _reason == r.$1 ? AppColors.text : AppColors.muted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(tr(r.$2), style: Txt.body)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                maxLength: 500,
                maxLines: 3,
                onChanged: (_) => setState(() => _error = null),
                style: Txt.body,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: _reason == 'other' ? tr('Tell us what\'s wrong (required)') : tr('Additional note (optional)'),
                  counterText: '',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 14),
              GradientButton(
                label: tr('Submit report'),
                loading: _busy,
                onTap: _canSubmit ? _submit : null,
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}
