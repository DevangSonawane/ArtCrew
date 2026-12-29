import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../data/uploads.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../shared/booking_sheets.dart';
import 'media_viewer.dart';

typedef PickedFile = ({String path, String name});

/// Originals from the phone's gallery or its files. Tests swap [pick].
class MediaPicker {
  MediaPicker._();
  static Future<List<PickedFile>> Function({required bool files, required bool photosOnly}) pick = _pick;

  static Future<List<PickedFile>> _pick({required bool files, required bool photosOnly}) async {
    if (files) {
      final l = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', if (!photosOnly) ...['heic', 'heif', 'mp4', 'm4v', 'mov']],
      );
      return [for (final f in l) if (f.path != null) (path: f.path!, name: f.name)];
    }
    // No resizing: the client gets the original.
    final l = photosOnly
        ? await ImagePicker().pickMultiImage(requestFullMetadata: false)
        : await ImagePicker().pickMultipleMedia(requestFullMetadata: false);
    return [for (final x in l) (path: x.path, name: x.name)];
  }
}

/// Asks where from, picks, queues, and says which files were refused.
Future<void> addUploads(BuildContext context, UploadTarget target) async {
  final files = await showModalBottomSheet<bool>(
    context: context,
    builder: (c) => SheetContainer(
      child: Column(children: [
        for (final (v, icon, label) in [(false, Icons.photo_library_outlined, tr('From this phone\'s gallery')), (true, Icons.folder_open_rounded, tr('From files'))])
          Material(
            type: MaterialType.transparency,
            child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon, color: AppColors.text), title: Text(label, style: Txt.body), onTap: () => Navigator.pop(c, v)),
          ),
      ]),
    ),
  );
  if (files == null || !context.mounted) return;
  final List<PickedFile> picked;
  try {
    picked = await MediaPicker.pick(files: files, photosOnly: target.isAlbum);
  } catch (_) {
    if (context.mounted) showToast(context, tr('Those files couldn\'t be opened.'), icon: Icons.error_outline_rounded);
    return;
  }
  if (picked.isEmpty) return;
  final refused = await UploadQueue.instance.add(target, picked);
  if (refused.isEmpty || !context.mounted) return;
  await askReason(
    context,
    title: tr('{0} left out', [countLabel(refused.length, 'file')]),
    body: [...refused.take(5), if (refused.length > 5) tr('and {0} more', [refused.length - 5])].join('\n'),
    confirm: 'OK',
    withReason: false,
  );
}

/// One folder of the partner's gallery: upload, look, delete.
class PartnerFolderScreen extends StatefulWidget {
  final String galleryId;
  final GalleryFolder folder;
  const PartnerFolderScreen({super.key, required this.galleryId, required this.folder});

  @override
  State<PartnerFolderScreen> createState() => _PartnerFolderScreenState();
}

class _PartnerFolderScreenState extends State<PartnerFolderScreen> {
  late final _target = UploadTarget.folder(widget.galleryId, widget.folder.id);
  late final _pager = MediaPager((page) => GalleryApi.media(widget.galleryId, folderId: widget.folder.id, page: page));

  @override
  void initState() {
    super.initState();
    UploadQueue.instance.added.addListener(_pager.reload);
    _pager.reload();
  }

  @override
  void dispose() {
    UploadQueue.instance.added.removeListener(_pager.reload);
    _pager.dispose();
    super.dispose();
  }

  Future<bool> _delete(BuildContext context, GalleryMedia m) async {
    final ok = await askReason(
      context,
      title: m.isVideo ? tr('Delete this video?') : tr('Delete this photo?'),
      body: tr('The client will no longer see it, and its faces are removed from search. This can\'t be undone.'),
      confirm: tr('Delete'),
      withReason: false,
    );
    if (ok == null || !context.mounted) return false;
    try {
      await GalleryApi.deleteMedia(widget.galleryId, m.id);
      _pager.removeItem(m.id);
      return true;
    } catch (e) {
      if (context.mounted) showToast(context, partnerError(e), icon: Icons.error_outline_rounded);
      return false;
    }
  }

  Future<bool> _cover(BuildContext context, GalleryMedia m) async {
    if (m.isVideo) {
      showToast(context, tr('Choose a photo for the cover.'), icon: Icons.info_outline_rounded);
      return false;
    }
    try {
      await GalleryApi.updateSettings(widget.galleryId, {'cover_media_id': m.id});
      if (context.mounted) showToast(context, tr('Set as the gallery cover'));
    } catch (e) {
      if (context.mounted) showToast(context, partnerError(e), icon: Icons.error_outline_rounded);
    }
    return false;
  }

  String? _info(GalleryMedia m) => [?m.faceLabel, if (m.sizeBytes != null) fileSize(m.sizeBytes!)].join(' · ');

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            GalleryHeader(widget.folder.name),
            Expanded(
              child: LoadMoreOnScroll(
                pager: _pager,
                child: RefreshIndicator(
                  color: AppColors.text,
                  onRefresh: _pager.reload,
                  child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                    SliverToBoxAdapter(child: UploadPanel(target: _target)),
                    MediaGrid(
                      pager: _pager,
                      error: partnerError,
                      empty: (tr('No files yet'), tr('Add photos up to 50 MB and videos up to 2 GB.')),
                      note: (m) => m.faceLabel,
                      onTap: (m) => Navigator.of(context).push(fadeRoute(MediaViewer(pager: _pager, startId: m.id, info: _info, actions: [
                        ViewerAction(Icons.wallpaper_rounded, tr('Use as cover'), _cover),
                        ViewerAction(Icons.delete_outline_rounded, tr('Delete'), _delete),
                      ]))),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ]),
                ),
              ),
            ),
            BottomBar(child: GradientButton(label: tr('Add photos and videos'), onTap: () => addUploads(context, _target))),
          ]),
        ),
      );
}

/// Files on their way: overall progress, then each file with its own bar.
class UploadPanel extends StatelessWidget {
  final UploadTarget target;
  const UploadPanel({super.key, required this.target});

  static const _shown = 20;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: UploadQueue.instance,
        builder: (context, _) {
          final q = UploadQueue.instance;
          final items = q.itemsFor(target);
          if (items.isEmpty) return const SizedBox.shrink();
          final failed = q.failedFor(target);
          final done = q.doneFor(target);
          // What's moving and what needs attention comes first.
          final order = [UploadState.uploading, UploadState.failed, UploadState.uploaded, UploadState.waiting];
          final list = [...items]..sort((a, b) => order.indexOf(a.state).compareTo(order.indexOf(b.state)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Card2(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      failed == items.length ? tr('{0} didn\'t upload', [countLabel(failed, 'file')]) : tr('Uploaded {0} of {1}', [done, done + items.length]),
                      style: Txt.h3,
                    ),
                  ),
                  if (failed > 0) TextButton(onPressed: () => q.retry(target), child: Text(tr('Retry {0}', [failed]), style: Txt.h3)),
                ]),
                if (failed < items.length) Text(tr('Keeps going when you leave the app.'), style: Txt.small),
                const SizedBox(height: 6),
                for (final i in list.take(_shown)) UploadRow(i, key: ValueKey(i.id), onRetry: () => q.retry(target, i), onRemove: () => q.remove(target, i)),
                if (list.length > _shown) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('and {0} more', [list.length - _shown]), style: Txt.small)),
              ]),
            ),
          );
        },
      );
}

class UploadRow extends StatelessWidget {
  final UploadItem item;
  final VoidCallback onRetry, onRemove;
  const UploadRow(this.item, {super.key, required this.onRetry, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final failed = item.state == UploadState.failed;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.small.copyWith(color: AppColors.text)),
            const SizedBox(height: 4),
            if (failed)
              Text(item.error ?? tr('Upload failed'), style: Txt.small.copyWith(color: AppColors.danger))
            else
              ValueListenableBuilder(
                valueListenable: item.progress,
                builder: (_, p, _) => Semantics(
                  label: tr('{0} percent uploaded', [(p * 100).round()]),
                  child: LinearProgressIndicator(value: item.state == UploadState.waiting ? 0 : p, minHeight: 3, color: AppColors.text, backgroundColor: AppColors.surface2),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 6),
        if (failed) IconButton(tooltip: tr('Try again'), visualDensity: VisualDensity.compact, onPressed: onRetry, icon: Icon(Icons.refresh_rounded, size: 20, color: AppColors.text)),
        IconButton(tooltip: tr('Remove'), visualDensity: VisualDensity.compact, onPressed: onRemove, icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted)),
      ]),
    );
  }
}
