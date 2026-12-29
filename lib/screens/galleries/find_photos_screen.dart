import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/downloads.dart';
import '../../data/gallery.dart';
import '../../state/app_state.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../shared/booking_sheets.dart';
import 'media_viewer.dart';

/// Takes a selfie with the front camera, about 1080 px. Null = cancelled.
Future<Uint8List?> _camera() async {
  final x = await ImagePicker().pickImage(
    source: ImageSource.camera,
    preferredCameraDevice: CameraDevice.front,
    maxWidth: 1080,
    maxHeight: 1440,
    imageQuality: 85,
  );
  if (x == null) return null;
  final bytes = await x.readAsBytes();
  // "Your selfie is not saved": not here either.
  try {
    await File(x.path).delete();
  } catch (_) {}
  return bytes;
}

/// A smaller copy as PNG, for a selfie that is too big or not JPEG/PNG.
Future<Uint8List> shrinkSelfie(Uint8List bytes, int width) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
  final image = (await codec.getNextFrame()).image;
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

enum _Step { loading, consent, selfie, searching, results }

/// "Find my photos": consent → selfie → the photos you're in.
/// Pops with true when face search is off for this gallery.
class FindPhotosScreen extends StatefulWidget {
  final GallerySource source;
  final bool? consented;

  /// The client's own gallery: results can be picked as usual.
  final PickController? picks;
  final bool canDownload;
  const FindPhotosScreen({super.key, required this.source, this.consented, this.picks, this.canDownload = false});

  /// Tests swap the camera.
  @visibleForTesting
  static Future<Uint8List?> Function() takeSelfie = _camera;

  @override
  State<FindPhotosScreen> createState() => _FindPhotosScreenState();
}

class _FindPhotosScreenState extends State<FindPhotosScreen> {
  _Step _step = _Step.loading;
  bool _busy = false;
  String? _error;
  FaceMatches? _found;
  MediaPager? _pager;

  /// Kept in memory only while this screen is open, to renew old links.
  Uint8List? _selfie;

  String get _user => context.read<AppState>().user?.id ?? '';

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void dispose() {
    _pager?.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final yes = widget.consented ?? await FaceConsent.given(_user, widget.source);
    if (mounted) setState(() => _step = yes ? _Step.selfie : _Step.consent);
  }

  Future<void> _agree() async {
    setState(() { _busy = true; _error = null; });
    try {
      await widget.source.giveFaceConsent();
      if (!mounted) return;
      await FaceConsent.set(_user, widget.source, true);
      if (mounted) setState(() => _step = _Step.selfie);
    } on ApiException catch (e) {
      if (mounted) _handle(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _withdraw() async {
    final source = widget.source;
    if (source is! OwnGallery) return;
    final ok = await askReason(
      context,
      title: tr('Withdraw consent?'),
      body: tr('We won\'t compare your selfie with this gallery again unless you agree again.'),
      confirm: tr('Withdraw'),
      withReason: false,
    );
    if (ok == null || !mounted) return;
    try {
      await source.withdrawFaceConsent();
      if (!mounted) return;
      await FaceConsent.set(_user, source, false);
      if (!mounted) return;
      showToast(context, tr('Consent withdrawn'));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showToast(context, galleryError(e), icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _take() async {
    final Uint8List? shot;
    try {
      shot = await FindPhotosScreen.takeSelfie();
    } catch (_) {
      if (mounted) setState(() => _error = tr('The camera couldn\'t be opened. Allow it in your phone\'s settings.'));
      return;
    }
    if (shot == null || !mounted) return;
    setState(() { _step = _Step.searching; _error = null; });
    try {
      final r = await _search(shot);
      if (!mounted) return;
      _pager?.dispose();
      setState(() {
        _selfie = shot;
        _found = r;
        _pager = MediaPager.fixed(r.media, () async => (await _search(_selfie!)).media);
        _step = _Step.results;
      });
    } on ApiException catch (e) {
      if (mounted) _handle(e);
    }
  }

  /// JPEG or PNG under 5 MB, as the request body itself.
  Future<FaceMatches> _search(Uint8List shot) async {
    Future<Uint8List> smaller(int w) async {
      try {
        return await shrinkSelfie(shot, w);
      } catch (_) {
        throw const ApiException(status: 422, code: 'INVALID_IMAGE', message: 'That photo couldn\'t be read.');
      }
    }

    var bytes = shot;
    final type = mediaTypeOf(shot);
    if (bytes.length >= selfieMaxBytes || (type != 'image/jpeg' && type != 'image/png')) bytes = await smaller(1080);
    if (bytes.length >= selfieMaxBytes) bytes = await smaller(720);
    try {
      return await widget.source.faceSearch(bytes, mediaTypeOf(bytes)!);
    } on ApiException catch (e) {
      if (e.code != 'FILE_TOO_LARGE' && e.status != 413) rethrow;
      return widget.source.faceSearch(await smaller(640), 'image/png');
    }
  }

  void _handle(ApiException e) {
    if (e.code == 'CONSENT_REQUIRED') {
      FaceConsent.set(_user, widget.source, false);
      return setState(() { _step = _Step.consent; _error = null; });
    }
    if (e.code == 'FACE_SEARCH_DISABLED') {
      faceSearchOff.value = true;
      showToast(context, galleryError(e), icon: Icons.info_outline_rounded);
      return Navigator.pop(context, true);
    }
    if (e.status == 403) {
      showToast(context, tr('Find my photos is turned off for this gallery.'), icon: Icons.info_outline_rounded);
      return Navigator.pop(context, true);
    }
    setState(() {
      if (_step != _Step.consent) _step = _Step.selfie;
      _error = galleryError(e);
    });
  }

  Future<void> _save(List<String> ids) => startDownload(context, () => GalleryDownloads.instance.start(widget.source, mediaIds: ids));

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            GalleryHeader(tr('Find my photos'), actions: [
              if (widget.source is OwnGallery && (_step == _Step.selfie || _step == _Step.results))
                PopupMenuButton<int>(
                  tooltip: tr('More'),
                  icon: Icon(Icons.more_horiz_rounded, color: AppColors.text),
                  color: AppColors.surface,
                  onSelected: (_) => _withdraw(),
                  itemBuilder: (_) => [PopupMenuItem(value: 0, child: Text(tr('Withdraw consent'), style: Txt.body))],
                ),
            ]),
            Expanded(
              child: switch (_step) {
                _Step.loading => const CenterSpinner(),
                _Step.searching => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const CenterSpinner(),
                    const SizedBox(height: 18),
                    Text(tr('Looking for you'), style: Txt.bodyMuted),
                  ]),
                _Step.consent => _page(
                    tr('Before we look'),
                    tr('We\'ll compare your selfie with the photos in this gallery to find the ones you\'re in. Your selfie is not saved. Face data for this gallery is deleted when the gallery expires.'),
                  ),
                _Step.selfie => _page(tr('Take a selfie'), tr('Face the camera in good light, without sunglasses. We\'ll find the photos you\'re in.')),
                _Step.results => _results(),
              },
            ),
            if (_step == _Step.results) const DownloadLine(),
            if (_step == _Step.consent)
              BottomBar(
                child: Row(children: [
                  Expanded(child: OutlineBtn(label: tr('Cancel'), height: 50, onTap: () => Navigator.pop(context))),
                  const SizedBox(width: 10),
                  Expanded(child: GradientButton(label: tr('Agree'), loading: _busy, onTap: _agree)),
                ]),
              ),
            if (_step == _Step.selfie) BottomBar(child: GradientButton(label: tr('Open camera'), onTap: _take)),
            if (_step == _Step.results)
              BottomBar(
                child: Row(children: [
                  Expanded(child: OutlineBtn(label: tr('New selfie'), height: 50, onTap: _take)),
                  if (widget.canDownload && _found!.media.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Expanded(child: GradientButton(label: tr('Save all'), onTap: () => _save([for (final m in _found!.media) m.id]))),
                  ],
                ]),
              ),
          ]),
        ),
      );

  Widget _page(String title, String body) => ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 24), children: [
        Icon(Icons.face_retouching_natural_outlined, size: 44, color: AppColors.accent),
        const SizedBox(height: 20),
        Text(title, style: Txt.display, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Text(body, style: Txt.bodyMuted, textAlign: TextAlign.center),
        if (_error != null) ...[
          const SizedBox(height: 20),
          Text(_error!, style: Txt.body.copyWith(color: AppColors.danger), textAlign: TextAlign.center),
        ],
      ]);

  Widget _results() {
    final r = _found!;
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.matches == 0 ? tr('No photos of you yet') : tr('{0} of you', [countLabel(r.matches, 'photo')]), style: Txt.display),
            if (r.pending > 0) ...[
              const SizedBox(height: 6),
              Text(tr('Some photos are still being processed. Try again in a few minutes'), style: Txt.bodyMuted),
            ],
            if (_error != null) Text(_error!, style: Txt.small.copyWith(color: AppColors.danger)),
          ]),
        ),
      ),
      MediaGrid(
        pager: _pager!,
        picks: widget.picks,
        empty: (tr('Nothing matched'), tr('Try another selfie, in good light and facing the camera.')),
        onTap: (m) => Navigator.of(context).push(fadeRoute(MediaViewer(
          pager: _pager!,
          startId: m.id,
          picks: widget.picks,
          info: (m) => m.similarity == null ? null : tr('{0}% match', [m.similarity!.round()]),
          actions: [if (widget.canDownload) ViewerAction(Icons.download_rounded, tr('Save'), (_, m) async { await _save([m.id]); return false; })],
        ))),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ]);
  }
}
