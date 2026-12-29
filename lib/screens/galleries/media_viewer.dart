import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/gallery.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';

/// An extra button under the photo.
class ViewerAction {
  final IconData icon;
  final String label;

  /// Closes the viewer when it returns true.
  final Future<bool> Function(BuildContext context, GalleryMedia m) run;
  const ViewerAction(this.icon, this.label, this.run);
}

/// Full screen: swipe through the photos, play the videos.
class MediaViewer extends StatefulWidget {
  final MediaPager pager;
  final String startId;

  /// The client's marks; null for guests and partners.
  final PickController? picks;
  final List<ViewerAction> actions;
  final String? Function(GalleryMedia)? info;
  const MediaViewer({super.key, required this.pager, required this.startId, this.picks, this.actions = const [], this.info});

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late int _i = widget.pager.items.indexWhere((m) => m.id == widget.startId).clamp(0, 1 << 30);
  late final _pages = PageController(initialPage: _i);
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _mark(GalleryMedia m, {bool? favourite, bool? forAlbum, bool? rejected}) {
    final ok = widget.picks!.mark([m], favourite: favourite, forAlbum: forAlbum, rejected: rejected);
    if (!ok) showToast(context, tr('You can pick {0} photos for the album', [widget.picks!.limit]), icon: Icons.info_outline_rounded);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: Listenable.merge([widget.pager, widget.picks]),
          builder: (context, _) {
            final items = widget.pager.items;
            if (items.isEmpty) return const SizedBox.shrink();
            final m = items[_i.clamp(0, items.length - 1)];
            final p = widget.picks?.of(m);
            final info = widget.info?.call(m);
            return Column(children: [
              SafeArea(
                bottom: false,
                child: Row(children: [
                  IconButton(tooltip: tr('Close'), icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(context)),
                  Expanded(
                    child: Text(info ?? '', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.small.copyWith(color: Colors.white70)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 16, left: 8),
                    child: Text('${_i + 1} / ${widget.pager.total ?? items.length}', style: Txt.small.copyWith(color: Colors.white70)),
                  ),
                ]),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                  itemCount: items.length,
                  onPageChanged: (i) {
                    setState(() => _i = i);
                    if (i > items.length - 10) widget.pager.more();
                  },
                  itemBuilder: (_, i) => items[i].isVideo
                      ? _Video(items[i], key: ValueKey(items[i].url), active: i == _i, onExpired: () => widget.pager.renew(items[i].id))
                      : _Zoomable(
                          onZoom: (z) => setState(() => _zoomed = z),
                          child: MediaView(id: items[i].id, url: items[i].url, fit: BoxFit.contain, onBlack: true, onExpired: () => widget.pager.renew(items[i].id)),
                        ),
                ),
              ),
              if (p != null || widget.actions.isNotEmpty)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      if (p != null) ...[
                        _Btn(p.favourite ? Icons.favorite_rounded : Icons.favorite_border_rounded, tr('Favourite'), p.favourite, () => _mark(m, favourite: !p.favourite)),
                        _Btn(p.forAlbum ? Icons.auto_stories_rounded : Icons.auto_stories_outlined, tr('Album'), p.forAlbum, () => _mark(m, forAlbum: !p.forAlbum)),
                        _Btn(Icons.block_rounded, tr('Reject'), p.rejected, () => _mark(m, rejected: !p.rejected)),
                      ],
                      for (final a in widget.actions)
                        _Btn(a.icon, a.label, false, () async {
                          if (await a.run(context, m) && context.mounted) Navigator.pop(context);
                        }),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

class _Btn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Btn(this.icon, this.label, this.on, this.onTap);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Semantics(
          selected: on,
          child: Pressable(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: on ? Colors.white : Colors.white60, size: 24),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.small.copyWith(color: on ? Colors.white : Colors.white60)),
              ]),
            ),
          ),
        ),
      );
}

class _Zoomable extends StatefulWidget {
  final Widget child;
  final ValueChanged<bool> onZoom;
  const _Zoomable({required this.child, required this.onZoom});

  @override
  State<_Zoomable> createState() => _ZoomableState();
}

class _ZoomableState extends State<_Zoomable> {
  final _t = TransformationController();
  bool _zoomed = false;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: _t,
        maxScale: 4,
        panEnabled: _zoomed,
        onInteractionEnd: (_) {
          final z = _t.value.getMaxScaleOnAxis() > 1.01;
          if (z != _zoomed) {
            setState(() => _zoomed = z);
            widget.onZoom(z);
          }
        },
        child: widget.child,
      );
}

/// Streams the video; nothing is downloaded first.
class _Video extends StatefulWidget {
  final GalleryMedia media;
  final bool active;
  final VoidCallback onExpired;
  const _Video(this.media, {super.key, required this.active, required this.onExpired});

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) unawaited(_open());
  }

  @override
  void didUpdateWidget(_Video old) {
    super.didUpdateWidget(old);
    if (widget.active && _c == null) unawaited(_open());
    if (!widget.active) _c?.pause();
  }

  Future<void> _open() async {
    final c = _c = VideoPlayerController.networkUrl(Uri.parse(widget.media.url));
    try {
      await c.initialize();
      if (!mounted) return;
      setState(() => _failed = false);
      if (widget.active) await c.play();
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      // Most likely an old link: the page is fetched again, and a new URL
      // rebuilds this player.
      widget.onExpired();
    }
  }

  Future<void> _again() async {
    final old = _c;
    setState(() {
      _c = null;
      _failed = false;
    });
    await old?.dispose();
    if (mounted) await _open();
  }

  @override
  void dispose() {
    unawaited(_c?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed) {
      return Center(
        child: TextButton.icon(
          onPressed: _again,
          icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          label: Text(tr('Couldn\'t play this video. Try again'), style: Txt.body.copyWith(color: Colors.white)),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54));
    return Stack(alignment: Alignment.center, children: [
      GestureDetector(
        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
        child: Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
      ),
      ValueListenableBuilder(
        valueListenable: c,
        builder: (_, v, _) => v.isBuffering
            ? const CircularProgressIndicator(strokeWidth: 2, color: Colors.white54)
            : v.isPlaying
                ? const SizedBox.shrink()
                : const IgnorePointer(child: Icon(Icons.play_circle_fill_rounded, size: 64, color: Colors.white70)),
      ),
      Positioned(
        left: 16,
        right: 16,
        bottom: 12,
        child: VideoProgressIndicator(
          c,
          allowScrubbing: true,
          padding: const EdgeInsets.symmetric(vertical: 10),
          colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white38, backgroundColor: Colors.white24),
        ),
      ),
    ]);
  }
}
