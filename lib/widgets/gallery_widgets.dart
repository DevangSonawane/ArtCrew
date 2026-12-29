import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/api/api_client.dart';
import '../data/downloads.dart';
import '../data/gallery.dart';
import '../data/media_cache.dart';
import '../state/gallery_state.dart';
import 'common.dart';

/// Back button, title and actions: the top of every gallery and album screen.
class GalleryHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const GalleryHeader(this.title, {super.key, this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        child: Row(children: [
          const BackBtn(),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          ...actions,
        ]),
      );
}

/// The white bar at the bottom holding a screen's main action.
class BottomBar extends StatelessWidget {
  final Widget child;
  const BottomBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
        decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
        child: child,
      );
}

class CenterSpinner extends StatelessWidget {
  const CenterSpinner({super.key});
  @override
  Widget build(BuildContext context) => Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text));
}

/// Asks for one line of text and saves it. Problems show under the field,
/// because a toast would hide behind the sheet. True once saved.
Future<bool> askText(
  BuildContext context, {
  required String title,
  String? body,
  String hint = '',
  String initial = '',
  required String confirm,
  bool optional = false,
  int maxLength = 80,
  int maxLines = 1,
  TextInputType? keyboard,
  String Function(Object e) error = galleryError,
  required Future<void> Function(String text) onSave,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TextSheet(title, body, hint, initial, confirm, optional, maxLength, maxLines, keyboard, error, onSave),
    ) ??
    false;

class _TextSheet extends StatefulWidget {
  final String title, hint, initial, confirm;
  final String? body;
  final bool optional;
  final int maxLength, maxLines;
  final TextInputType? keyboard;
  final String Function(Object) error;
  final Future<void> Function(String) onSave;
  const _TextSheet(this.title, this.body, this.hint, this.initial, this.confirm, this.optional, this.maxLength, this.maxLines, this.keyboard, this.error, this.onSave);

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(_text.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = widget.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: Txt.h1),
            if (widget.body != null) ...[const SizedBox(height: 4), Text(widget.body!, style: Txt.bodyMuted)],
            const SizedBox(height: 14),
            TextField(
              controller: _text,
              autofocus: true,
              maxLength: widget.maxLength,
              maxLines: widget.maxLines,
              minLines: 1,
              keyboardType: widget.keyboard,
              style: Txt.body,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(hintText: widget.hint, counterText: '', errorText: _error),
            ),
            const SizedBox(height: 16),
            GradientButton(label: widget.confirm, loading: _busy, onTap: !widget.optional && _text.text.trim().isEmpty ? null : _save),
          ]),
        ),
      );
}

/// A gallery photo decoded at the size it is drawn, cached by media id. When
/// its link has run out, [onExpired] asks for a new one and the image retries.
class MediaView extends StatefulWidget {
  final String id;
  final String url;
  final BoxFit fit;
  final VoidCallback? onExpired;

  /// Drawn on black (full screen).
  final bool onBlack;
  const MediaView({super.key, required this.id, required this.url, this.fit = BoxFit.cover, this.onExpired, this.onBlack = false});

  @override
  State<MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<MediaView> {
  int _try = 0;
  bool _failed = false;

  @override
  void didUpdateWidget(MediaView old) {
    super.didUpdateWidget(old);
    if (_failed && old.url != widget.url) {
      _failed = false;
      _try++;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final px = (c.maxWidth * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 4096);
        return Image(
          key: ValueKey(_try),
          image: MediaImage(widget.id, widget.url, width: px, cover: widget.fit == BoxFit.cover),
          fit: widget.fit,
          width: c.maxWidth,
          height: c.maxHeight.isFinite ? c.maxHeight : null,
          gaplessPlayback: true,
          frameBuilder: (_, child, frame, sync) => frame != null || sync
              ? child
              : widget.onBlack
                  ? const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54)))
                  : ColoredBox(color: AppColors.surface2, child: const SizedBox.expand()),
          errorBuilder: (_, e, _) {
            if (!_failed) {
              _failed = true;
              if (e is LinkExpired) WidgetsBinding.instance.addPostFrameCallback((_) => widget.onExpired?.call());
            }
            return GestureDetector(
              onTap: widget.onBlack ? () => setState(() { _failed = false; _try++; }) : null,
              child: ColoredBox(
                color: widget.onBlack ? Colors.black : AppColors.surface2,
                child: Center(child: Icon(Icons.image_not_supported_outlined, color: widget.onBlack ? Colors.white54 : AppColors.muted)),
              ),
            );
          },
        );
      });
}

/// One square of a grid.
class MediaTile extends StatelessWidget {
  final GalleryMedia media;
  final Picks? picks;
  final String? note;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onExpired;
  const MediaTile(this.media, {super.key, this.picks, this.note, this.selected = false, this.onTap, this.onLongPress, this.onExpired});

  @override
  Widget build(BuildContext context) {
    final p = picks ?? const Picks();
    Widget mark(IconData i) => Padding(
          padding: const EdgeInsets.only(left: 3),
          child: Icon(i, size: 16, color: Colors.white, shadows: const [Shadow(blurRadius: 5)]),
        );
    return Semantics(
      button: true,
      selected: selected,
      label: [media.isVideo ? tr('Video') : tr('Photo'), if (p.favourite) 'favourite', if (p.forAlbum) tr('for album'), if (p.rejected) 'rejected'].join(', '),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onLongPress!();
              },
        child: Stack(fit: StackFit.expand, children: [
          if (media.isVideo)
            const ColoredBox(color: Color(0xFF1B1B1B), child: Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white, size: 34)))
          else
            Opacity(opacity: p.rejected ? 0.35 : 1, child: MediaView(id: media.id, url: media.url, onExpired: onExpired)),
          Positioned(
            right: 5,
            bottom: 5,
            child: Row(children: [
              if (p.favourite) mark(Icons.favorite_rounded),
              if (p.forAlbum) mark(Icons.auto_stories_rounded),
              if (p.rejected) mark(Icons.block_rounded),
            ]),
          ),
          if (note != null)
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: Text(note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.tiny.copyWith(color: Colors.white, letterSpacing: 0, shadows: const [Shadow(blurRadius: 5)])),
            ),
          if (selected)
            Container(
              color: Colors.black45,
              alignment: Alignment.topRight,
              padding: const EdgeInsets.all(5),
              child: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 22),
            ),
        ]),
      ),
    );
  }
}

/// The photo grid: 60 at a time, more as you scroll. Use inside a
/// [CustomScrollView] wrapped by [LoadMoreOnScroll].
class MediaGrid extends StatelessWidget {
  final MediaPager pager;
  final PickController? picks;
  final PickFilter? only;
  final Set<String> selected;
  final String? Function(GalleryMedia)? note;
  final void Function(GalleryMedia) onTap;
  final void Function(GalleryMedia)? onLongPress;
  final (String, String) empty;
  final String Function(Object e) error;
  const MediaGrid({
    super.key,
    required this.pager,
    this.picks,
    this.only,
    this.selected = const {},
    this.note,
    required this.onTap,
    this.onLongPress,
    this.empty = ('Nothing here yet', 'Photos and videos show up here.'),
    this.error = galleryError,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([pager, picks]),
        builder: (context, _) {
          if (!pager.loaded) {
            return SliverToBoxAdapter(
              child: pager.error != null
                  ? ErrorRetry(message: error(pager.error!), onRetry: pager.reload)
                  : const Padding(padding: EdgeInsets.all(48), child: CenterSpinner()),
            );
          }
          picks?.learn(pager.items);
          final items = only == null || picks == null ? pager.items : [for (final m in pager.items) if (only!.matches(picks!.of(m))) m];
          if (items.isEmpty && !pager.hasMore) {
            return SliverToBoxAdapter(child: EmptyState(icon: Icons.photo_library_outlined, title: tr(empty.$1), subtitle: tr(empty.$2)));
          }
          return SliverMainAxisGroup(slivers: [
            SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140, mainAxisSpacing: 2, crossAxisSpacing: 2),
              itemCount: items.length,
              itemBuilder: (_, i) => MediaTile(
                items[i],
                key: ValueKey(items[i].id),
                picks: picks?.of(items[i]) ,
                note: note?.call(items[i]),
                selected: selected.contains(items[i].id),
                onTap: () => onTap(items[i]),
                onLongPress: onLongPress == null ? null : () => onLongPress!(items[i]),
                onExpired: () => pager.renew(items[i].id),
              ),
            ),
            if (pager.hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: pager.error != null
                      ? Center(child: TextButton(onPressed: pager.more, child: Text(tr('Load more'), style: Txt.h3)))
                      : const CenterSpinner(),
                ),
              ),
          ]);
        },
      );
}

/// Fetches the next page when the scroll nears the end.
class LoadMoreOnScroll extends StatelessWidget {
  final MediaPager pager;
  final Widget child;
  const LoadMoreOnScroll({super.key, required this.pager, required this.child});

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          _check(n.metrics);
          return false;
        },
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            _check(n.metrics);
            return false;
          },
          child: child,
        ),
      );

  void _check(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < 800 && pager.loaded && pager.error == null) pager.more();
  }
}

/// Folder covers in a row. "All" comes first when there is more than one.
class FolderStrip extends StatelessWidget {
  final List<GalleryFolder> folders;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final VoidCallback? onExpired;
  const FolderStrip({super.key, required this.folders, required this.selected, required this.onSelect, this.onExpired});

  @override
  Widget build(BuildContext context) {
    if (folders.length < 2) return const SizedBox.shrink();
    Widget card(String? id, String name, int count, Widget cover) {
      final on = id == selected;
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: () => onSelect(id),
            child: SizedBox(
              width: 84,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  height: 64,
                  width: 84,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? AppColors.text : Colors.transparent, width: 1.5)),
                  child: ClipRRect(borderRadius: BorderRadius.circular(11), child: cover),
                ),
                const SizedBox(height: 4),
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.small.copyWith(color: AppColors.text, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                Text('$count', style: Txt.small.copyWith(fontSize: 11)),
              ]),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(38) + 72,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
        card(null, tr('All'), folders.fold(0, (n, f) => n + f.mediaCount), ColoredBox(color: AppColors.surface2, child: Icon(Icons.grid_view_rounded, color: AppColors.text, size: 20))),
        for (final f in folders)
          card(
            f.id,
            f.name,
            f.mediaCount,
            FolderCover(f, onExpired: onExpired),
          ),
      ]),
    );
  }
}

class FolderCover extends StatelessWidget {
  final GalleryFolder folder;
  final VoidCallback? onExpired;
  const FolderCover(this.folder, {super.key, this.onExpired});

  @override
  Widget build(BuildContext context) => folder.coverUrl == null
      ? ColoredBox(color: AppColors.surface2, child: Center(child: Icon(Icons.folder_outlined, color: AppColors.muted, size: 20)))
      : MediaView(id: folder.coverKey, url: folder.coverUrl!, onExpired: onExpired);
}

/// "Saving 12 of 210" while files go to the phone, then the result.
class DownloadLine extends StatelessWidget {
  const DownloadLine({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: GalleryDownloads.instance,
        builder: (context, _) {
          final d = GalleryDownloads.instance;
          if (!d.active && d.total == 0) return const SizedBox.shrink();
          return Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
            decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    d.active
                        ? (d.total == 0 ? tr('Getting your files ready') : tr('Saving {0} of {1}', [d.done + d.failed, d.total]))
                        : d.failed == 0
                            ? tr('{0} saved to your phone', [countLabel(d.done, 'file')])
                            : tr('{0} saved, {1} failed', [d.done, d.failed]),
                    style: Txt.small.copyWith(color: AppColors.text),
                  ),
                  if (d.active) ...[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: d.total == 0 ? null : (d.done + d.failed) / d.total,
                      minHeight: 3,
                      color: AppColors.text,
                      backgroundColor: AppColors.surface2,
                    ),
                  ],
                ]),
              ),
              if (!d.active && d.failed > 0)
                TextButton(
                  onPressed: () => d.retryFailed().catchError((Object e) {
                    if (context.mounted) showToast(context, galleryError(e), icon: Icons.error_outline_rounded);
                  }),
                  child: Text(tr('Try again'), style: Txt.h3),
                ),
              if (!d.active) IconButton(tooltip: tr('Close'), onPressed: d.dismiss, icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted)) else const SizedBox(width: 12),
            ]),
          );
        },
      );
}

/// Starts a download and says what went wrong when it can't. Returns false
/// when the photographer has turned downloads off (403).
Future<bool> startDownload(BuildContext context, Future<void> Function() start) async {
  try {
    await start();
  } on ApiException catch (e) {
    if (!context.mounted) return true;
    final off = e.status == 403;
    showToast(context, off ? tr('The photographer has turned downloads off.') : galleryError(e), icon: Icons.error_outline_rounded);
    return !off;
  }
  return true;
}

/// A quiet outlined action with an icon (Find my photos, Download, Share).
class QuietAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const QuietAction(this.icon, this.label, this.onTap, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: Pressable(onTap: onTap, child: Tag(label, icon: icon)),
      );
}
