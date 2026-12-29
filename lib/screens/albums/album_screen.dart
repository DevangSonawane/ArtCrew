import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../data/models.dart';
import '../../data/uploads.dart';
import '../../state/app_state.dart';
import '../../state/gallery_state.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../galleries/partner_folder_screen.dart';
import '../shared/booking_sheets.dart';

/// One album design. The partner uploads versions; the client flips through
/// the latest one, comments and approves.
class AlbumScreen extends StatefulWidget {
  final String albumId;
  const AlbumScreen({super.key, required this.albumId});

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late final _target = UploadTarget.album(widget.albumId);
  Album? _a;
  String? _error;
  int _tab = 0;
  bool _busy = false;
  DateTime _loadedAt = DateTime(2000);

  /// Comments written but not sent yet.
  final _draft = <AlbumComment>[];
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    galleryRev.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    galleryRev.removeListener(_load);
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await GalleryApi.album(widget.albumId);
      if (mounted) {
        setState(() {
          _a = a;
          _error = null;
          _loadedAt = DateTime.now();
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = galleryError(e, album: true));
    }
  }

  /// Page links last an hour. At most one reload a minute.
  void _renew() {
    if (DateTime.now().difference(_loadedAt) > const Duration(minutes: 1)) unawaited(_load());
  }

  Future<void> _act(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showToast(context, done);
    } catch (e) {
      if (mounted) showToast(context, galleryError(e, album: true), icon: Icons.error_outline_rounded);
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _comment(int? page) => askText(
        context,
        title: page == null ? tr('About the whole album') : tr('Comment on page {0}', [page]),
        hint: page == null ? tr('e.g. Darker cover please') : tr('e.g. Use the photo with Dadi'),
        confirm: tr('Add comment'),
        maxLength: 1000,
        maxLines: 4,
        onSave: (t) async => setState(() => _draft.add((page: page, comment: t))),
      );

  Future<void> _sendChanges() => _act(() async {
        await GalleryApi.albumFeedback(widget.albumId, List.of(_draft));
        _draft.clear();
      }, tr('Sent to your photographer'));

  Future<void> _approve() async {
    final ok = await askReason(
      context,
      title: tr('Approve this album?'),
      body: tr('It goes to print as it is. You can\'t ask for changes after this.{0}', [_draft.isEmpty ? '' : tr(' Your unsent comments won\'t be sent.')]),
      confirm: tr('Approve'),
      withReason: false,
    );
    if (ok != null && mounted) {
      await _act(() async {
        await GalleryApi.approveAlbum(widget.albumId);
        _draft.clear();
      }, tr('Approved. Your album is final.'));
    }
  }

  Future<void> _submit() async {
    final pages = UploadQueue.instance.itemsFor(_target);
    await _act(() async {
      try {
        await GalleryApi.submitVersion(widget.albumId, [for (final p in pages) p.key!], note: _note.text);
      } on ApiException catch (e) {
        if (e.code == 'INVALID_PAGES' && mounted) {
          // The server couldn't use them: they have to be uploaded again.
          UploadQueue.instance.reupload(_target);
        }
        rethrow;
      }
      UploadQueue.instance.clearTarget(_target);
      _note.clear();
    }, tr('Sent to the client'));
  }

  @override
  Widget build(BuildContext context) {
    final partner = context.select<AppState, bool>((s) => s.role == Role.vendor);
    final a = _a;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(a?.title ?? tr('Album'), subtitle: a?.status.labelFor(partner: partner)),
          if (a != null && (a.versions.length > 1 || a.feedback.isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: SegmentedToggle(options: [tr('Latest'), tr('History')], index: _tab, onChanged: (i) => setState(() => _tab = i)),
            ),
          Expanded(
            child: a == null
                ? Center(child: _error == null ? const CenterSpinner() : ErrorRetry(message: _error!, onRetry: _load))
                : RefreshIndicator(
                    color: AppColors.text,
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      children: _tab == 1 ? _history(a) : partner ? _partner(a) : _client(a),
                    ),
                  ),
          ),
          if (a != null && _tab == 0)
            if (!partner && a.canReview)
              BottomBar(
                child: Row(children: [
                  if (_draft.isNotEmpty) ...[
                    Expanded(child: OutlineBtn(label: tr('Approve'), height: 50, onTap: _busy ? null : _approve)),
                    const SizedBox(width: 10),
                    Expanded(child: GradientButton(label: tr('Send {0}', [countLabel(_draft.length, 'change')]), loading: _busy, onTap: _sendChanges)),
                  ] else
                    Expanded(child: GradientButton(label: tr('Approve album'), loading: _busy, onTap: _approve)),
                ]),
              )
            else if (partner && a.canSubmit)
              BottomBar(
                child: ListenableBuilder(
                  listenable: UploadQueue.instance,
                  builder: (_, _) {
                    final pages = UploadQueue.instance.itemsFor(_target);
                    final ready = pages.isNotEmpty && pages.every((p) => p.state == UploadState.uploaded);
                    return GradientButton(
                      label: pages.isEmpty ? tr('Add pages') : tr('Send version {0}', [a.currentVersion + 1]),
                      loading: _busy,
                      onTap: pages.isEmpty ? () => addUploads(context, _target) : ready ? _submit : null,
                    );
                  },
                ),
              ),
        ]),
      ),
    );
  }

  // ───────────────────────── Client ─────────────────────────

  List<Widget> _client(Album a) {
    final v = a.versions.firstOrNull;
    if (v == null || v.pages.isEmpty) {
      return [EmptyState(icon: Icons.auto_stories_outlined, title: tr('Nothing to review yet'), subtitle: tr('We\'ll let you know when the design is ready.'))];
    }
    return [
      FlipView(albumId: a.id, version: v, onExpired: _renew, onComment: a.canReview ? _comment : null),
      if (v.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(v.note, style: Txt.bodyMuted)),
      if (a.canReview) ...[
        const SizedBox(height: 14),
        OutlineBtn(label: tr('Comment on the whole album'), icon: Icons.mode_comment_outlined, onTap: () => _comment(null)),
        if (_draft.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(tr('Your changes'), style: Txt.h3),
          for (final c in _draft)
            _Comment(page: c.page, text: c.comment, onRemove: () => setState(() => _draft.remove(c))),
        ],
      ],
      if (a.feedbackFor(v.version).isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(tr('Comments sent'), style: Txt.h3),
        for (final f in a.feedbackFor(v.version)) _Comment.of(f),
      ],
    ];
  }

  // ───────────────────────── Partner ─────────────────────────

  List<Widget> _partner(Album a) {
    final v = a.versions.firstOrNull;
    final feedback = v == null ? const <AlbumFeedback>[] : a.feedbackFor(v.version);
    return [
      if (feedback.isNotEmpty) ...[
        Text(a.status == AlbumStatus.changesRequested ? tr('What the client wants changed') : tr('Comments on version {0}', [v!.version]), style: Txt.h3),
        for (final f in feedback) _Comment.of(f),
        const SizedBox(height: 20),
      ],
      if (a.canSubmit) ...[
        Text(tr('Version {0}', [a.currentVersion + 1]), style: Txt.h3),
        const SizedBox(height: 4),
        Text(tr('Pages go out in this order. Hold and drag to move one.'), style: Txt.bodyMuted),
        const SizedBox(height: 10),
        _PageEditor(target: _target),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLength: 500,
          minLines: 1,
          maxLines: 3,
          style: Txt.body,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: tr('Note for the client (optional)'), counterText: ''),
        ),
        const SizedBox(height: 22),
      ],
      if (v != null && v.pages.isNotEmpty) ...[
        Text(tr('Version {0}, as the client sees it', [v.version]), style: Txt.h3),
        const SizedBox(height: 10),
        FlipView(albumId: a.id, version: v, onExpired: _renew),
      ],
    ];
  }

  // ───────────────────────── History ─────────────────────────

  List<Widget> _history(Album a) => [
        for (final v in a.versions) ...[
          Text(tr('Version {0}', [v.version]), style: Txt.h2),
          Text([if (v.submittedAt != null) dayYear(v.submittedAt!), if (v.note.isNotEmpty) v.note].join(' · '), style: Txt.small),
          if (v.pages.isNotEmpty) ...[const SizedBox(height: 10), FlipView(albumId: a.id, version: v, onExpired: _renew)],
          for (final f in a.feedbackFor(v.version)) _Comment.of(f),
          const SizedBox(height: 26),
        ],
      ];
}

class _Comment extends StatelessWidget {
  final int? page;
  final String text;
  final String? by;
  final VoidCallback? onRemove;
  const _Comment({required this.page, required this.text, this.onRemove}) : by = null;
  _Comment.of(AlbumFeedback f) : page = f.page, text = f.comment, by = f.authorName, onRemove = null;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text([page == null ? tr('Whole album') : tr('Page {0}', [page]), if (by?.isNotEmpty ?? false) by!].join(' · '), style: Txt.small),
              Text(text, style: Txt.body),
            ]),
          ),
          if (onRemove != null) IconButton(tooltip: tr('Remove comment'), onPressed: onRemove, icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted)),
        ]),
      );
}

/// Pages of one version, turned like a book.
class FlipView extends StatefulWidget {
  final String albumId;
  final AlbumVersion version;
  final VoidCallback onExpired;
  final void Function(int page)? onComment;
  const FlipView({super.key, required this.albumId, required this.version, required this.onExpired, this.onComment});

  @override
  State<FlipView> createState() => _FlipViewState();
}

class _FlipViewState extends State<FlipView> {
  final _c = PageController();
  int _i = 0;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _image(AlbumPage p, {BoxFit fit = BoxFit.contain, bool onBlack = false}) =>
      MediaView(id: 'album-${widget.albumId}-v${widget.version.version}-p${p.page}', url: p.url, fit: fit, onBlack: onBlack, onExpired: widget.onExpired);

  @override
  Widget build(BuildContext context) {
    final pages = widget.version.pages;
    final i = _i.clamp(0, pages.length - 1);
    return Column(children: [
      AspectRatio(
        aspectRatio: 1.25,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: AppColors.surface2,
            child: PageView.builder(
              controller: _c,
              itemCount: pages.length,
              onPageChanged: (n) => setState(() => _i = n),
              itemBuilder: (_, n) => AnimatedBuilder(
                animation: _c,
                builder: (_, child) {
                  final at = _c.hasClients && _c.position.haveDimensions ? (_c.page ?? _i.toDouble()) : _i.toDouble();
                  final d = (n - at).clamp(-1.0, 1.0);
                  return Transform(
                    alignment: d < 0 ? Alignment.centerRight : Alignment.centerLeft,
                    transform: Matrix4.identity()..setEntry(3, 2, 0.0012)..rotateY(-d * math.pi / 2.4),
                    child: child,
                  );
                },
                child: Semantics(
                  label: tr('Page {0}. Tap to open.', [pages[n].page]),
                  button: true,
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).push(fadeRoute(Scaffold(
                      backgroundColor: Colors.black,
                      body: SafeArea(
                        child: Column(children: [
                          Align(alignment: Alignment.centerLeft, child: Builder(builder: (c) => IconButton(tooltip: tr('Close'), icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(c)))),
                          Expanded(child: InteractiveViewer(maxScale: 4, child: _image(pages[n], onBlack: true))),
                        ]),
                      ),
                    ))),
                    child: _image(pages[n]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        IconButton(
          tooltip: tr('Previous page'),
          onPressed: i == 0 ? null : () => _c.previousPage(duration: const Duration(milliseconds: 420), curve: Curves.easeInOut),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(child: Text(tr('Page {0} of {1}', [pages[i].page, pages.length]), style: Txt.small, textAlign: TextAlign.center)),
        if (widget.onComment != null) IconButton(tooltip: tr('Comment on this page'), onPressed: () => widget.onComment!(pages[i].page), icon: const Icon(Icons.add_comment_outlined, size: 20)),
        IconButton(
          tooltip: tr('Next page'),
          onPressed: i == pages.length - 1 ? null : () => _c.nextPage(duration: const Duration(milliseconds: 420), curve: Curves.easeInOut),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
    ]);
  }
}

/// The next version's pages, in order, uploading as they are added.
class _PageEditor extends StatelessWidget {
  final UploadTarget target;
  const _PageEditor({required this.target});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: UploadQueue.instance,
        builder: (context, _) {
          final q = UploadQueue.instance;
          final pages = q.itemsFor(target);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: pages.length,
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => q.move(target, from, to),
              itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                key: ValueKey(pages[i].id),
                index: i,
                child: Material(
                  color: Colors.transparent,
                  child: Row(children: [
                    SizedBox(width: 26, child: Text('${i + 1}', style: Txt.h3)),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(File(pages[i].path), width: 44, height: 44, fit: BoxFit.cover, cacheWidth: 132,
                          errorBuilder: (_, _, _) => Container(width: 44, height: 44, color: AppColors.surface2, child: Icon(Icons.image_outlined, size: 18, color: AppColors.muted))),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: UploadRow(pages[i], onRetry: () => q.retry(target, pages[i]), onRemove: () => q.remove(target, pages[i]))),
                    ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.drag_handle_rounded, color: AppColors.muted))),
                  ]),
                ),
              ),
            ),
            if (pages.isNotEmpty) ...[const SizedBox(height: 10), OutlineBtn(label: tr('Add more pages'), icon: Icons.add_rounded, onTap: () => addUploads(context, target))],
          ]);
        },
      );
}
