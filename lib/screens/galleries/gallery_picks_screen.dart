import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import 'client_gallery_screen.dart' show PickTabs;
import 'media_viewer.dart';

/// What the client picked, for the partner. The album list is what the
/// album is designed from.
class GalleryPicksScreen extends StatefulWidget {
  final String galleryId;
  const GalleryPicksScreen({super.key, required this.galleryId});

  @override
  State<GalleryPicksScreen> createState() => _GalleryPicksScreenState();
}

class _GalleryPicksScreenState extends State<GalleryPicksScreen> {
  SelectionSummary? _s;
  String? _error;
  PickFilter _filter = PickFilter.album;
  late MediaPager _pager = _make();

  MediaPager _make() {
    final f = _filter;
    return MediaPager((page) => GalleryApi.media(widget.galleryId, filter: f, page: page));
  }

  @override
  void initState() {
    super.initState();
    galleryRev.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    galleryRev.removeListener(_reload);
    _pager.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final files = _pager.reload();
    try {
      final s = await GalleryApi.selections(widget.galleryId);
      if (mounted) setState(() { _s = s; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = partnerError(e));
    }
    await files;
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(tr('Client\'s picks')),
          Expanded(
            child: s == null
                ? Center(child: _error == null ? const CenterSpinner() : ErrorRetry(message: _error!, onRetry: _reload))
                : LoadMoreOnScroll(
                    pager: _pager,
                    child: RefreshIndicator(
                      color: AppColors.text,
                      onRefresh: _reload,
                      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(
                                tr('{0} picked for the album. {1}', [s.limit == null ? '${s.album}' : '${s.album} / ${s.limit}', s.submittedAt == null ? tr('The client is still choosing.') : tr('Sent {0}.', [dayYear(s.submittedAt!)])]),
                                style: Txt.bodyMuted,
                              ),
                              const SizedBox(height: 12),
                              PickTabs(summary: s, value: _filter, onChanged: (f) {
                                final old = _pager;
                                setState(() {
                                  _filter = f;
                                  _pager = _make()..reload();
                                });
                                WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
                              }),
                            ]),
                          ),
                        ),
                        MediaGrid(
                          key: ValueKey(_pager),
                          pager: _pager,
                          error: partnerError,
                          empty: (tr('Nothing here yet'), tr('The client hasn\'t marked any.')),
                          onTap: (m) => Navigator.of(context).push(fadeRoute(MediaViewer(pager: _pager, startId: m.id))),
                        ),
                      ]),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
