import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/downloads.dart';
import '../../data/gallery.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../auth/auth_screen.dart';
import '../shared/booking_sheets.dart';
import '../shared/deep_links.dart';
import 'find_photos_screen.dart';
import 'media_viewer.dart';

/// A gallery opened from a family link. No account needed.
class SharedGalleryScreen extends StatefulWidget {
  final String token;

  /// Back from signing in: go straight on to "Find my photos".
  final bool findMe;
  const SharedGalleryScreen({super.key, required this.token, this.findMe = false});

  @override
  State<SharedGalleryScreen> createState() => _SharedGalleryScreenState();
}

class _SharedGalleryScreenState extends State<SharedGalleryScreen> {
  late final _source = LinkedGallery(widget.token);
  SharedGallery? _g;
  ApiException? _error;
  String? _folder;
  bool _downloadsOff = false;
  bool _faceOff = false;
  late MediaPager _pager = _make();

  MediaPager _make() {
    final folder = _folder;
    return MediaPager((page) => _source.media(folderId: folder, page: page));
  }

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.findMe && mounted && _canFind) _find();
    });
    _pager.reload();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final g = await GalleryApi.sharedGallery(widget.token);
      if (mounted) setState(() { _g = g; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  bool get _canFind => !_faceOff && (_g?.faceSearchAvailable ?? false) && !faceSearchOff.value;
  bool get _canDownload => !_downloadsOff && (_g?.canDownload ?? false);

  Future<void> _find() async {
    final state = context.read<AppState>();
    if (state.user == null) {
      final ok = await askReason(
        context,
        title: tr('Sign in to find your photos'),
        body: tr('Searching by face needs a free Art Crew account. You\'ll come straight back here.'),
        confirm: tr('Sign in'),
        withReason: false,
      );
      if (ok == null || !mounted) return;
      DeepLinks.returnTo = widget.token;
      await Navigator.of(context).push(fadeRoute(const LoginScreen(role: Role.customer)));
      // Came back without signing in.
      if (state.user == null) DeepLinks.returnTo = null;
      return;
    }
    final off = await Navigator.of(context).push<bool>(fadeRoute(FindPhotosScreen(source: _source, canDownload: _canDownload)));
    if (off == true && mounted) setState(() => _faceOff = true);
  }

  Future<void> _download({List<String>? ids}) async {
    final all = _g!.folders;
    final folders = _folder == null ? all : [for (final f in all) if (f.id == _folder) f];
    if (ids == null) {
      final ok = await askReason(
        context,
        title: _folder == null ? tr('Download everything?') : tr('Download {0}?', [folders.first.name]),
        body: tr('{0}, full size, saved to your phone\'s gallery. Wi-Fi is best.', [countLabel(folders.fold(0, (n, f) => n + f.mediaCount), 'file')]),
        confirm: tr('Download'),
        withReason: false,
      );
      if (ok == null || !mounted) return;
    }
    final ok = await startDownload(context, () => GalleryDownloads.instance.start(_source, mediaIds: ids, folders: folders));
    if (!ok && mounted) setState(() => _downloadsOff = true);
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(g?.title ?? tr('Shared gallery'), subtitle: g?.partnerName),
          Expanded(
            child: _error != null && (g == null || _error!.code == 'LINK_INVALID')
                ? Center(
                    child: _error!.code == 'LINK_INVALID' || _error!.status == 404
                        ? EmptyState(icon: Icons.link_off_rounded, title: tr('This link no longer works'), subtitle: tr('It may have expired or been turned off. Ask for a new one.'))
                        : ErrorRetry(message: galleryError(_error!), onRetry: () { _load(); _pager.reload(); }),
                  )
                : g == null
                    ? const CenterSpinner()
                    : LoadMoreOnScroll(
                        pager: _pager,
                        child: RefreshIndicator(
                          color: AppColors.text,
                          onRefresh: () => Future.wait([_load(), _pager.reload()]),
                          child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(mediaCounts(g.photoCount, g.videoCount), style: Txt.bodyMuted),
                                  const SizedBox(height: 12),
                                  ListenableBuilder(
                                    listenable: faceSearchOff,
                                    builder: (_, _) => Wrap(children: [
                                      if (_canFind) QuietAction(Icons.face_retouching_natural_outlined, tr('Find my photos'), _find),
                                      if (_canDownload) QuietAction(Icons.download_rounded, tr('Download'), _download),
                                    ]),
                                  ),
                                ]),
                              ),
                            ),
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: FolderStrip(folders: g.folders, selected: _folder, onExpired: _load, onSelect: (id) {
                                  final old = _pager;
                                  setState(() {
                                    _folder = id;
                                    _pager = _make()..reload();
                                  });
                                  WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
                                }),
                              ),
                            ),
                            MediaGrid(
                              key: ValueKey(_pager),
                              pager: _pager,
                              onTap: (m) => Navigator.of(context).push(fadeRoute(MediaViewer(pager: _pager, startId: m.id, actions: [
                                if (_canDownload) ViewerAction(Icons.download_rounded, tr('Save'), (_, m) async { await _download(ids: [m.id]); return false; }),
                              ]))),
                            ),
                            const SliverToBoxAdapter(child: SizedBox(height: 24)),
                          ]),
                        ),
                      ),
          ),
          const DownloadLine(),
        ]),
      ),
    );
  }
}

/// For links the phone opened in a browser: paste it here instead.
Future<void> openPastedLink(BuildContext context) => askText(
      context,
      title: tr('Open a shared gallery'),
      body: tr('Paste the link your family sent you.'),
      hint: 'https://…/g/…',
      confirm: tr('Open'),
      maxLength: 400,
      error: (e) => e is FormatException ? e.message : galleryError(e),
      onSave: (text) async {
        final token = DeepLinks.tokenFrom(text);
        if (token == null) throw FormatException(tr('That isn\'t a gallery link.'));
        await GalleryApi.sharedGallery(token);
        if (context.mounted) {
          scheduleMicrotask(() {
            if (context.mounted) Navigator.of(context).push(fadeRoute(SharedGalleryScreen(token: token)));
          });
        }
      },
    );
