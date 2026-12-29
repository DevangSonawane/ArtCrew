import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../data/models.dart';
import '../../data/uploads.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../shared/booking_sheets.dart';
import 'gallery_picks_screen.dart';
import 'gallery_settings_screen.dart';
import 'partner_folder_screen.dart';

/// The partner's side of a gallery: folders, uploads, settings, delivery.
class PartnerGalleryScreen extends StatefulWidget {
  final String galleryId;
  const PartnerGalleryScreen({super.key, required this.galleryId});

  @override
  State<PartnerGalleryScreen> createState() => _PartnerGalleryScreenState();
}

class _PartnerGalleryScreenState extends State<PartnerGalleryScreen> {
  Gallery? _g;
  List<GalleryFolder> _folders = const [];
  String? _error;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    galleryRev.addListener(_load);
    UploadQueue.instance.added.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    galleryRev.removeListener(_load);
    UploadQueue.instance.added.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final g = await GalleryApi.gallery(widget.galleryId);
      if (mounted) setState(() { _g = g; _folders = g.folders; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = partnerError(e));
    }
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    try {
      await action();
      if (done != null && mounted) showToast(context, done);
    } catch (e) {
      if (mounted) showToast(context, partnerError(e), icon: Icons.error_outline_rounded);
    }
    if (mounted) await _load();
  }

  Future<void> _addFolder() async {
    if (await askText(context, title: tr('New folder'), hint: tr('e.g. Mehendi'), confirm: tr('Add'), onSave: (n) => GalleryApi.addFolder(widget.galleryId, n))) await _load();
  }

  Future<void> _rename(GalleryFolder f) async {
    if (await askText(context, title: tr('Rename folder'), initial: f.name, confirm: tr('Save'), onSave: (n) => GalleryApi.updateFolder(widget.galleryId, f.id, name: n))) {
      await _load();
    }
  }

  Future<void> _delete(GalleryFolder f) async {
    final ok = await askReason(context, title: tr('Delete {0}?', [f.name]), body: tr('Only an empty folder can be deleted.'), confirm: tr('Delete'), withReason: false);
    if (ok != null && mounted) await _run(() => GalleryApi.deleteFolder(widget.galleryId, f.id), done: tr('Folder deleted'));
  }

  Future<void> _reorder(int from, int to) async {
    final l = [..._folders];
    l.insert(to, l.removeAt(from));
    setState(() => _folders = l);
    await _run(() async {
      for (final (i, f) in l.indexed) {
        if (f.sortOrder != i) await GalleryApi.updateFolder(widget.galleryId, f.id, sortOrder: i);
      }
    });
  }

  Future<void> _publish() async {
    final pending = UploadQueue.instance.pendingIn(widget.galleryId);
    final ok = await askReason(
      context,
      title: tr('Deliver this gallery?'),
      body: [
        tr('The client gets "Your photos are ready".'),
        if (pending > 0) tr('{0} still uploading will be added as they finish.', [countLabel(pending, 'file')]) else tr('You can keep adding files afterwards.'),
      ].join(' '),
      confirm: tr('Deliver'),
      withReason: false,
    );
    if (ok == null || !mounted) return;
    setState(() => _publishing = true);
    await _run(() => GalleryApi.publish(widget.galleryId), done: tr('Delivered. The client has been told.'));
    if (mounted) setState(() => _publishing = false);
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(
            g?.title.isNotEmpty == true ? g!.title : tr('Gallery'),
            actions: [
              if (g != null)
                IconBtn(
                  icon: Icons.tune_rounded,
                  onTap: () async {
                    await Navigator.of(context).push(fadeRoute(GallerySettingsScreen(gallery: g)));
                    if (mounted) await _load();
                  },
                ),
            ],
          ),
          Expanded(
            child: g == null
                ? Center(child: _error == null ? const CenterSpinner() : ErrorRetry(message: _error!, onRetry: _load))
                : RefreshIndicator(
                    color: AppColors.text,
                    onRefresh: _load,
                    child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                      Text(
                        g.expired
                            ? tr('Closed {0}. Extend it in settings.', [g.expiresAt == null ? '' : dayYear(g.expiresAt!)])
                            : g.published
                                ? tr('Delivered{0}', [g.publishedAt == null ? '' : ' ${dayYear(g.publishedAt!)}'])
                                : g.expectedDate == null
                                    ? tr('Not delivered yet')
                                    : tr('Expected {0}', [dayYear(g.expectedDate!)]),
                        style: Txt.h3,
                      ),
                      const SizedBox(height: 2),
                      Text(mediaCounts(g.photoCount, g.videoCount), style: Txt.bodyMuted),
                      if (g.published) ...[
                        const SizedBox(height: 16),
                        Card2(
                          onTap: () => Navigator.of(context).push(fadeRoute(GalleryPicksScreen(galleryId: g.id))),
                          child: Row(children: [
                            Icon(Icons.favorite_border_rounded, size: 20, color: AppColors.text),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr('Client\'s picks'), style: Txt.h3),
                                Text(g.submittedAt == null ? tr('Still choosing') : tr('Sent {0}', [dayYear(g.submittedAt!)]), style: Txt.small),
                              ]),
                            ),
                            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                          ]),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SectionTitle(tr('Folders'), action: tr('Add folder'), onAction: _addFolder),
                      const SizedBox(height: 8),
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _folders.length,
                        onReorderItem: _reorder,
                        itemBuilder: (_, i) => _FolderRow(
                          _folders[i],
                          key: ValueKey(_folders[i].id),
                          index: i,
                          galleryId: g.id,
                          onExpired: _load,
                          onTap: () async {
                            await Navigator.of(context).push(fadeRoute(PartnerFolderScreen(galleryId: g.id, folder: _folders[i])));
                            if (mounted) await _load();
                          },
                          onRename: () => _rename(_folders[i]),
                          onDelete: () => _delete(_folders[i]),
                        ),
                      ),
                    ]),
                  ),
          ),
          if (g != null && !g.published && !g.expired) BottomBar(child: GradientButton(label: tr('Deliver to client'), loading: _publishing, onTap: _publish)),
        ]),
      ),
    );
  }
}

class _FolderRow extends StatelessWidget {
  final GalleryFolder folder;
  final int index;
  final String galleryId;
  final VoidCallback onTap, onRename, onDelete, onExpired;
  const _FolderRow(this.folder, {super.key, required this.index, required this.galleryId, required this.onTap, required this.onRename, required this.onDelete, required this.onExpired});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 48, height: 48, child: FolderCover(folder, onExpired: onExpired))),
              const SizedBox(width: 12),
              Expanded(
                child: ListenableBuilder(
                  listenable: UploadQueue.instance,
                  builder: (_, _) {
                    final left = UploadQueue.instance.itemsFor(UploadTarget.folder(galleryId, folder.id)).length;
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(folder.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text([countLabel(folder.mediaCount, 'file'), if (left > 0) tr('{0} to upload', [left])].join(' · '), style: Txt.small),
                    ]);
                  },
                ),
              ),
              PopupMenuButton<int>(
                tooltip: tr('Folder options'),
                icon: Icon(Icons.more_horiz_rounded, color: AppColors.muted),
                color: AppColors.surface,
                onSelected: (v) => v == 0 ? onRename() : onDelete(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 0, child: Text(tr('Rename'), style: Txt.body)),
                  PopupMenuItem(value: 1, child: Text(tr('Delete'), style: Txt.body.copyWith(color: AppColors.danger))),
                ],
              ),
              ReorderableDragStartListener(index: index, child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.drag_handle_rounded, color: AppColors.muted))),
            ]),
          ),
        ),
      );
}

/// Title, folders and expected date. Returns the new gallery's id, or the
/// existing one when the booking already has a gallery.
Future<String?> showCreateGallerySheet(BuildContext context, Booking b) =>
    showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (_) => _CreateSheet(b));

class _CreateSheet extends StatefulWidget {
  final Booking b;
  const _CreateSheet(this.b);

  @override
  State<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends State<_CreateSheet> {
  late final _title = TextEditingController(text: [widget.b.clientName, if (widget.b.shootType.isNotEmpty) widget.b.shootType].join(' · '));
  final _folder = TextEditingController();
  final _folders = <String>[];
  DateTime? _expected;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _folder.dispose();
    super.dispose();
  }

  void _add() {
    final n = _folder.text.trim();
    if (n.isEmpty) return;
    if (_folders.any((f) => f.toLowerCase() == n.toLowerCase())) return setState(() => _error = tr('There is already a folder with this name.'));
    setState(() { _folders.add(n); _folder.clear(); _error = null; });
  }

  Future<void> _create() async {
    _add();
    setState(() { _busy = true; _error = null; });
    try {
      final g = await GalleryApi.createGallery(widget.b.id, title: _title.text, folders: _folders, expected: _expected);
      if (mounted) Navigator.pop(context, g.id);
    } on ApiException catch (e) {
      if (e.code == 'GALLERY_EXISTS') {
        final g = await GalleryApi.bookingGallery(widget.b.id).catchError((_) => null);
        if (g != null && mounted) return Navigator.pop(context, g.id);
      }
      if (mounted) setState(() { _busy = false; _error = partnerError(e); });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('New gallery'), style: Txt.h1),
                const SizedBox(height: 14),
                TextField(controller: _title, maxLength: 120, style: Txt.body, decoration: InputDecoration(hintText: tr('Title'), counterText: '')),
                const SizedBox(height: 12),
                TextField(
                  controller: _folder,
                  maxLength: 60,
                  style: Txt.body,
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    hintText: tr('Folder, e.g. Haldi'),
                    counterText: '',
                    suffixIcon: IconButton(tooltip: tr('Add folder'), onPressed: _add, icon: const Icon(Icons.add_rounded)),
                  ),
                ),
                const SizedBox(height: 8),
                if (_folders.isEmpty)
                  Text(tr('Without any, we\'ll make one called "Photos".'), style: Txt.small)
                else
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final f in _folders) InputChip(label: Text(f), onDeleted: () => setState(() => _folders.remove(f))),
                  ]),
                const SizedBox(height: 12),
                OutlineBtn(
                  label: _expected == null ? tr('Expected delivery date') : tr('Expected {0}', [dayYear(_expected!)]),
                  icon: Icons.event_rounded,
                  onTap: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 730)), initialDate: _expected ?? now.add(const Duration(days: 30)));
                    if (d != null && mounted) setState(() => _expected = d);
                  },
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: Txt.small.copyWith(color: AppColors.danger))),
                const SizedBox(height: 16),
                GradientButton(label: tr('Create gallery'), loading: _busy, onTap: _create),
              ]),
            ),
          ),
        ),
      );
}
