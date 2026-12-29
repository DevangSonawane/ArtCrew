import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/downloads.dart';
import '../../data/gallery.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../shared/booking_sheets.dart';
import 'find_photos_screen.dart';
import 'media_viewer.dart';
import 'share_links_screen.dart';

/// The client's delivered photos: browse, pick, download, share.
class ClientGalleryScreen extends StatefulWidget {
  final String galleryId;

  /// From the booking's delivery progress, for "expected …".
  final DateTime? expected;
  const ClientGalleryScreen({super.key, required this.galleryId, this.expected});

  @override
  State<ClientGalleryScreen> createState() => _ClientGalleryScreenState();
}

class _ClientGalleryScreenState extends State<ClientGalleryScreen> {
  late final OwnGallery _source = OwnGallery(widget.galleryId);
  Gallery? _g;
  DateTime? _expected;
  String? _error;
  bool _closed = false;
  bool _downloadsOff = false;
  bool _faceOff = false;

  /// 0 = photos, 1 = my picks.
  int _tab = 0;
  String? _folder;
  PickFilter _filter = PickFilter.album;
  final _selected = <String, GalleryMedia>{};
  bool _submitting = false;

  MediaPager? _pager;
  PickController? _picks;

  @override
  void initState() {
    super.initState();
    _expected = widget.expected;
    galleryRev.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    galleryRev.removeListener(_load);
    _pager?.dispose();
    _picks?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final g = await GalleryApi.gallery(widget.galleryId);
      if (!mounted) return;
      setState(() {
        _g = g;
        _error = null;
        _closed = g.expired;
        _expected = g.expectedDate ?? _expected;
      });
      if (g.published && !g.expired) {
        if (_picks == null) {
          _picks = PickController(g.id, limit: g.settings.albumPickLimit, onError: (m) {
            if (mounted) showToast(context, m, icon: Icons.info_outline_rounded);
          });
          unawaited(_picks!.load());
        } else {
          _picks!.limit = g.settings.albumPickLimit;
        }
        if (_pager == null) _open();
      } else if (!g.published && _expected == null && g.bookingId != null) {
        final d = await GalleryApi.delivery(g.bookingId!);
        if (mounted) setState(() => _expected = d.expectedDate);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _closed = e.code == 'GALLERY_EXPIRED';
        _error = galleryError(e);
      });
    }
  }

  void _open() {
    final old = _pager;
    final filter = _tab == 1 ? _filter : null;
    final folder = _tab == 1 ? null : _folder;
    final pager = MediaPager((page) => GalleryApi.media(widget.galleryId, folderId: folder, filter: filter, page: page));
    pager.addListener(() {
      // The gallery can close while it's open.
      if (pager.error?.code == 'GALLERY_EXPIRED' && mounted && !_closed) setState(() => _closed = true);
    });
    setState(() {
      _pager = pager;
      _selected.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    unawaited(() async {
      // "My picks" comes from the server: send what's waiting first.
      if (filter != null) await _picks?.flush();
      if (_pager == pager) await pager.reload();
    }());
  }

  void _tap(GalleryMedia m) {
    if (_selected.isNotEmpty) return _toggle(m);
    Navigator.of(context).push(fadeRoute(MediaViewer(pager: _pager!, startId: m.id, picks: _picks, actions: [
      if (_canDownload) ViewerAction(Icons.download_rounded, tr('Save'), (_, m) async { await _download([m.id]); return false; }),
    ])));
  }

  void _toggle(GalleryMedia m) => setState(() => _selected.remove(m.id) == null ? _selected[m.id] = m : null);

  bool get _canDownload => !_downloadsOff && (_g?.settings.downloadsAllowed ?? false);
  bool get _canFind => !_faceOff && (_g?.faceSearchAvailable ?? false) && !faceSearchOff.value;

  Future<void> _download(List<String>? ids) async {
    final folders = _g!.folders;
    final ok = await startDownload(
      context,
      () => GalleryDownloads.instance.start(_source, mediaIds: ids, folders: _folder == null ? folders : [for (final f in folders) if (f.id == _folder) f]),
    );
    if (!ok && mounted) setState(() => _downloadsOff = true);
  }

  Future<void> _downloadAll() async {
    final g = _g!;
    final f = g.folders.where((f) => f.id == _folder).firstOrNull;
    final ok = await askReason(
      context,
      title: f == null ? tr('Download everything?') : tr('Download {0}?', [f.name]),
      body: tr('{0}, full size, saved to your phone\'s gallery. Wi-Fi is best.', [countLabel(f?.mediaCount ?? g.mediaCount, 'file')]),
      confirm: tr('Download'),
      withReason: false,
    );
    if (ok != null && mounted) await _download(null);
  }

  Future<void> _find() async {
    final off = await Navigator.of(context).push<bool>(fadeRoute(FindPhotosScreen(source: _source, consented: _g!.faceConsented, picks: _picks, canDownload: _canDownload)));
    if (off == true && mounted) setState(() => _faceOff = true);
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      await _picks!.submit();
      if (mounted) showToast(context, tr('Sent to {0}', [_g!.partnerName.isEmpty ? tr('your photographer') : _g!.partnerName]));
    } catch (e) {
      if (mounted) showToast(context, galleryError(e), icon: Icons.info_outline_rounded);
    }
    if (mounted) setState(() => _submitting = false);
  }

  void _markSelected({bool? favourite, bool? forAlbum, bool? rejected}) {
    if (!_picks!.mark(_selected.values, favourite: favourite, forAlbum: forAlbum, rejected: rejected)) {
      return showToast(context, tr('You can pick {0} photos for the album', [_picks!.limit]), icon: Icons.info_outline_rounded);
    }
    setState(_selected.clear);
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(g?.title.isNotEmpty == true ? g!.title : tr('Your photos'), subtitle: g?.partnerName),
          Expanded(child: _body(g)),
          const DownloadLine(),
          if (_selected.isNotEmpty) _selectionBar() else if (_tab == 1 && _picks != null && !_closed) _submitBar(),
        ]),
      ),
    );
  }

  Widget _body(Gallery? g) {
    if (_closed) {
      return Center(child: EmptyState(icon: Icons.lock_clock_outlined, title: tr('This gallery has closed'), subtitle: tr('Ask your photographer to extend it.')));
    }
    if (g == null) return Center(child: _error == null ? const CenterSpinner() : ErrorRetry(message: _error!, onRetry: _load));
    if (!g.published) {
      return RefreshIndicator(
        color: AppColors.text,
        onRefresh: _load,
        child: ListView(children: [
          const SizedBox(height: 60),
          EmptyState(
            icon: Icons.auto_fix_high_rounded,
            title: tr('Your photos are being edited'),
            subtitle: _expected == null ? tr('We\'ll let you know the moment they\'re ready.') : tr('Expected {0}', [dayYear(_expected!)]),
          ),
        ]),
      );
    }
    final pager = _pager;
    if (pager == null) return const CenterSpinner();
    return LoadMoreOnScroll(
      pager: pager,
      child: RefreshIndicator(
        color: AppColors.text,
        onRefresh: () async {
          await _picks?.flush();
          await Future.wait([_load(), pager.reload()]);
        },
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([mediaCounts(g.photoCount, g.videoCount), if (g.expiresAt != null) tr('open until {0}', [dayYear(g.expiresAt!)])].join(' · '), style: Txt.bodyMuted),
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: faceSearchOff,
                  builder: (_, _) => Wrap(children: [
                    if (_canFind) QuietAction(Icons.face_retouching_natural_outlined, tr('Find my photos'), _find),
                    if (_canDownload) QuietAction(Icons.download_rounded, tr('Download'), _downloadAll),
                    if (g.settings.clientCanShare)
                      QuietAction(Icons.ios_share_rounded, tr('Share'), () => Navigator.of(context).push(fadeRoute(ShareLinksScreen(galleryId: g.id, downloadsAllowed: _canDownload)))),
                  ]),
                ),
                const SizedBox(height: 4),
                SegmentedToggle(options: [tr('Photos'), tr('My picks')], index: _tab, onChanged: (i) {
                  if (i == _tab) return;
                  _tab = i;
                  _open();
                }),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _tab == 0
                  ? FolderStrip(folders: g.folders, selected: _folder, onExpired: _load, onSelect: (id) {
                      _folder = id;
                      _open();
                    })
                  : _filters(),
            ),
          ),
          MediaGrid(
            key: ValueKey(pager),
            pager: pager,
            picks: _picks,
            only: _tab == 1 ? _filter : null,
            selected: _selected.keys.toSet(),
            onTap: _tap,
            onLongPress: _toggle,
            empty: _tab == 0 ? (tr('No photos here'), tr('This folder is empty.')) : (tr('Nothing here yet'), tr('Open a photo, or hold one to pick several.')),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ]),
      ),
    );
  }

  Widget _filters() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: ListenableBuilder(
          listenable: _picks!,
          builder: (_, _) => PickTabs(summary: _picks!.summary, value: _filter, onChanged: (f) {
            _filter = f;
            _open();
          }),
        ),
      );

  Widget _submitBar() => BottomBar(
        child: ListenableBuilder(
          listenable: _picks!,
          builder: (context, _) {
            final s = _picks!.summary;
            final at = s.submittedAt ?? _g!.submittedAt;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                tr('{0} for the album{1}', [s.limit == null ? tr('{0} picked', [s.album]) : tr('{0} / {1} picked', [s.album, s.limit]), at == null ? '' : tr('. Sent {0}; you can still change them.', [dayYear(at)])]),
                style: Txt.small,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              GradientButton(label: at == null ? tr('Done picking') : tr('Send again'), loading: _submitting, onTap: _submit),
            ]);
          },
        ),
      );

  Widget _selectionBar() => BottomBar(
        child: Row(children: [
          IconButton(tooltip: tr('Stop selecting'), onPressed: () => setState(_selected.clear), icon: const Icon(Icons.close_rounded)),
          Expanded(child: Text('${_selected.length}', style: Txt.h3)),
          IconButton(tooltip: tr('Favourite'), onPressed: () => _markSelected(favourite: true), icon: const Icon(Icons.favorite_border_rounded)),
          IconButton(tooltip: tr('For the album'), onPressed: () => _markSelected(forAlbum: true), icon: const Icon(Icons.auto_stories_outlined)),
          IconButton(tooltip: tr('Reject'), onPressed: () => _markSelected(rejected: true), icon: const Icon(Icons.block_rounded)),
          if (_canDownload)
            IconButton(
              tooltip: tr('Download'),
              onPressed: () {
                final ids = _selected.keys.toList();
                setState(_selected.clear);
                _download(ids);
              },
              icon: const Icon(Icons.download_rounded),
            ),
        ]),
      );
}

/// Album · Favourites · Rejected, with counts.
class PickTabs extends StatelessWidget {
  final SelectionSummary summary;
  final PickFilter value;
  final ValueChanged<PickFilter> onChanged;
  const PickTabs({super.key, required this.summary, required this.value, required this.onChanged});

  static const _order = [PickFilter.album, PickFilter.favourites, PickFilter.rejected];

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in _order)
          ChoiceChip(
            showCheckmark: false,
            label: Text('${f.label} ${summary.count(f)}'),
            selected: f == value,
            onSelected: (_) => onChanged(f),
          ),
      ]);
}
