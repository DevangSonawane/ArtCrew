import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../data/models.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../albums/album_screen.dart';
import 'client_gallery_screen.dart';
import 'partner_gallery_screen.dart';

/// Delivery on the booking screen: the steps, then the gallery and album.
class DeliverySection extends StatefulWidget {
  final Booking booking;
  final bool partner;
  const DeliverySection({super.key, required this.booking, required this.partner});

  @override
  State<DeliverySection> createState() => _DeliverySectionState();
}

class _DeliverySectionState extends State<DeliverySection> {
  Delivery? _d;
  ApiException? _error;

  @override
  void initState() {
    super.initState();
    galleryRev.addListener(_load);
    _load();
  }

  /// The booking reloads (pull to refresh, a new status): so does this.
  @override
  void didUpdateWidget(DeliverySection old) {
    super.didUpdateWidget(old);
    if (old.booking != widget.booking) _load();
  }

  @override
  void dispose() {
    galleryRev.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await GalleryApi.delivery(widget.booking.id);
      if (mounted) setState(() { _d = d; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(fadeRoute(page));
    if (mounted) await _load();
  }

  Future<void> _gallery() async {
    final id = _d!.galleryId ?? await showCreateGallerySheet(context, widget.booking);
    if (id != null && mounted) await _open(PartnerGalleryScreen(galleryId: id));
  }

  Future<void> _album() async {
    var id = _d!.albumId;
    if (id == null) {
      final ok = await askText(
        context,
        title: tr('Start the album'),
        body: tr('Upload the design page by page for the client to review.'),
        hint: tr('e.g. Wedding album, 40 pages'),
        confirm: trIn('button', 'Start'),
        onSave: (t) async {
          try {
            id = (await GalleryApi.createAlbum(widget.booking.id, t)).id;
          } on ApiException catch (e) {
            if (e.code != 'ALBUM_EXISTS') rethrow;
            id = (await GalleryApi.bookingAlbum(widget.booking.id))?.id;
            if (id == null) rethrow;
          }
        },
      );
      if (!ok) return;
    }
    if (id != null && mounted) await _open(AlbumScreen(albumId: id!));
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      // Nothing delivered for this booking, or not on this server.
      if (_error == null || _error!.isNotFound) return const SizedBox.shrink();
      return Row(children: [
        Expanded(child: Text(tr('Delivery progress didn\'t load.'), style: Txt.small)),
        TextButton(onPressed: _load, child: Text(tr('Try again'), style: Txt.h3)),
      ]);
    }
    final next = d.steps.indexWhere((s) => !s.done);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Delivery'), style: Txt.h3),
      const SizedBox(height: 8),
      Card2(
        child: Column(children: [
          for (final (i, s) in d.steps.indexed) _Step(s, next: i == next, last: i == d.steps.length - 1, expected: s.key == 'gallery' && !s.done ? d.expectedDate : null),
        ]),
      ),
      const SizedBox(height: 6),
      if (widget.partner) ...[
        _Row(Icons.photo_library_outlined, d.galleryId == null ? tr('Create the gallery') : tr('Gallery'), d.galleryId == null ? null : mediaCounts(d.photoCount, d.videoCount), _gallery),
        _Row(Icons.auto_stories_outlined, d.albumId == null ? tr('Start the album') : tr('Album'), d.albumStatus?.labelFor(partner: true), _album),
      ] else ...[
        if (d.galleryId != null)
          _Row(
            Icons.photo_library_outlined,
            tr('Your photos'),
            d.galleryPublished ? mediaCounts(d.photoCount, d.videoCount) : tr('Being edited'),
            () => _open(ClientGalleryScreen(galleryId: d.galleryId!, expected: d.expectedDate)),
          ),
        if (d.albumId != null) _Row(Icons.auto_stories_outlined, tr('Your album'), d.albumStatus?.labelFor(partner: false), () => _open(AlbumScreen(albumId: d.albumId!))),
      ],
    ]);
  }
}

class _Step extends StatelessWidget {
  final DeliveryStep step;
  final bool next;
  final bool last;
  final DateTime? expected;
  const _Step(this.step, {required this.next, required this.last, this.expected});

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${step.label}, ${step.done ? 'done' : tr('not yet')}',
        excludeSemantics: true,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              Icon(step.done ? Icons.check_circle_rounded : Icons.circle_outlined, size: 20, color: step.done || next ? AppColors.text : AppColors.border),
              if (!last) Expanded(child: Container(width: 1.5, margin: const EdgeInsets.symmetric(vertical: 3), color: step.done ? AppColors.text : AppColors.border)),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 16),
                child: Text(step.label, style: Txt.body.copyWith(color: step.done || next ? AppColors.text : AppColors.muted, fontWeight: next ? FontWeight.w600 : null)),
              ),
            ),
            if (step.done && step.at != null)
              Text(dayYear(step.at!), style: Txt.small)
            else if (expected != null)
              Text(tr('Expected {0}', [dayYear(expected!)]), style: Txt.small),
          ]),
        ),
      );
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? detail;
  final VoidCallback onTap;
  const _Row(this.icon, this.label, this.detail, this.onTap);

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Row(children: [
            Icon(icon, size: 19, color: AppColors.text),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: Txt.body.copyWith(fontWeight: FontWeight.w500))),
            const SizedBox(width: 10),
            if (detail != null) Expanded(child: Text(detail!, style: Txt.small, textAlign: TextAlign.right, maxLines: 2)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
          ]),
        ),
      );
}
