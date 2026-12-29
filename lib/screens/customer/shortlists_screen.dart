import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/mappers.dart' show apiDate;
import '../../data/models.dart';
import '../../data/shortlists.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'vendor_detail_screen.dart';

/// Client shortlists (`GET /me/shortlists`).
class ShortlistsScreen extends StatefulWidget {
  const ShortlistsScreen({super.key});

  @override
  State<ShortlistsScreen> createState() => _ShortlistsScreenState();
}

class _ShortlistsScreenState extends State<ShortlistsScreen> {
  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    try {
      await _state.loadShortlists();
    } catch (_) {}
  }

  Future<void> _create() async {
    final created = await showModalBottomSheet<Shortlist>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ShortlistFormSheet(),
    );
    if (created != null && mounted) {
      await Navigator.of(context).push(fadeRoute(ShortlistDetailScreen(shortlistId: created.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final lists = state.shortlists;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: _reload,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    Row(
                      children: [
                        const BackBtn(),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _create,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(tr('New list'), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(tr('Shortlists'), style: Txt.display),
                    const SizedBox(height: 4),
                    Text(tr('Group partners for your events, add private notes, and share with family to vote.'), style: Txt.small),
                    const SizedBox(height: 16),
                    if (!state.shortlistsLoaded && state.shortlistsError != null)
                      ErrorRetry(message: state.shortlistsError!, onRetry: _reload)
                    else if (!state.shortlistsLoaded)
                      for (var i = 0; i < 3; i++)
                        const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 92, radius: 14))
                    else if (lists.isEmpty)
                      EmptyState(
                        icon: Icons.playlist_add_check_rounded,
                        title: tr('No shortlists yet'),
                        subtitle: tr('Create a list or tap "Save to list" on any partner profile to start planning.'),
                      )
                    else
                      for (final s in lists)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ShortlistCard(
                            shortlist: s,
                            onTap: () => Navigator.of(context).push(fadeRoute(ShortlistDetailScreen(shortlistId: s.id))),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
              child: GradientButton(label: tr('Create shortlist'), icon: Icons.add_rounded, height: 50, onTap: _create),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortlistCard extends StatelessWidget {
  final Shortlist shortlist;
  final VoidCallback onTap;
  const _ShortlistCard({required this.shortlist, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = shortlist;
    final meta = [
      tr('{0} partner{1}', [s.partnerCount, s.partnerCount == 1 ? '' : 's']),
      if (s.eventDate != null) dateLabel(s.eventDate!),
      if (s.category != null) s.category!,
    ].join(' · ');

    return Card2(
      onTap: onTap,
      child: Row(
        children: [
          if (s.previewAvatars.isNotEmpty) ...[
            SizedBox(
              width: 24.0 + (s.previewAvatars.take(3).length - 1) * 16.0 + 14,
              height: 38,
              child: Stack(
                children: [
                  for (final (i, url) in s.previewAvatars.take(3).indexed)
                    Positioned(
                      left: i * 16.0,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.surface, width: 2),
                        ),
                        child: Avatar(url: url, name: s.name, size: 34),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(s.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (s.share != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(20)),
                        child: Text(tr('Shared'), style: Txt.tiny.copyWith(color: AppColors.accent)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(meta, style: Txt.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    );
  }
}

/// One shortlist (`GET /me/shortlists/{id}`): partners, notes, family votes, share link.
class ShortlistDetailScreen extends StatefulWidget {
  final String shortlistId;
  final String? highlightPartnerId;
  const ShortlistDetailScreen({super.key, required this.shortlistId, this.highlightPartnerId});

  @override
  State<ShortlistDetailScreen> createState() => _ShortlistDetailScreenState();
}

class _ShortlistDetailScreenState extends State<ShortlistDetailScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;

  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _state.shortlistsRev.addListener(_onRev);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _state.shortlistsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _state.loadShortlist(widget.shortlistId);
      if (mounted) setState(() => _loading = false);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.userMessage;
        });
      }
    }
  }

  Future<void> _edit(Shortlist s) async {
    await showModalBottomSheet<Shortlist>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ShortlistFormSheet(existing: s),
    );
  }

  Future<void> _deleteList(Shortlist s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(tr('Delete "{0}"?', [s.name]), style: Txt.h2),
        content: Text(tr('Notes, family votes and any share link will be removed.'), style: Txt.bodyMuted),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'), style: Txt.body)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Delete'), style: Txt.h3.copyWith(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _state.deleteShortlist(s.id);
      if (mounted) {
        showToast(context, tr('Shortlist deleted'));
        Navigator.pop(context);
      }
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(Shortlist s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final share = await _state.shareShortlist(s.id);
      if (!mounted) return;
      final text = tr('Help me choose {0} 📸\n{1}', [s.name, share.url]);
      await SharePlus.instance.share(ShareParams(text: text));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopSharing(Shortlist s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _state.unshareShortlist(s.id);
      if (mounted) showToast(context, tr('Sharing stopped'));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editNote(Shortlist s, ShortlistPartner entry) async {
    final ctrl = TextEditingController(text: entry.note ?? '');
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SheetContainer(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Note for {0}', [entry.partner.name]), style: Txt.h2),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLines: 3,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
                style: Txt.body,
                decoration: InputDecoration(hintText: tr('e.g. Loved their candids, check 2-day price'), counterText: ''),
              ),
              const SizedBox(height: 14),
              GradientButton(label: tr('Save note'), onTap: () => Navigator.pop(ctx, ctrl.text.trim())),
            ],
          ),
        ),
      ),
    );
    if (note == null || !mounted) return;
    await runAction(context, () => _state.addPartnerToShortlist(s.id, entry.partner.id, note: note), done: tr('Note saved'));
  }

  Future<void> _removePartner(Shortlist s, ShortlistPartner entry) async {
    await runAction(
      context,
      () => _state.removePartnerFromShortlist(s.id, entry.partner.id),
      done: tr('Removed {0}', [entry.partner.name]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>().shortlistById(widget.shortlistId);

    if (s == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn())),
              Expanded(
                child: Center(
                  child: _error != null
                      ? ErrorRetry(message: _error!, onRetry: _load)
                      : CircularProgressIndicator(strokeWidth: 2, color: AppColors.text),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    Row(
                      children: [
                        const BackBtn(),
                        const Spacer(),
                        PopupMenuButton<String>(
                          color: AppColors.surface,
                          icon: Icon(Icons.more_horiz_rounded, color: AppColors.text),
                          onSelected: (v) {
                            if (v == 'edit') _edit(s);
                            if (v == 'delete') _deleteList(s);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'edit', child: Text(tr('Edit list'), style: Txt.body)),
                            PopupMenuItem(value: 'delete', child: Text(tr('Delete list'), style: Txt.body.copyWith(color: AppColors.danger))),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(s.name, style: Txt.display),
                    const SizedBox(height: 4),
                    Text(
                      [
                        tr('{0} partner{1}', [s.partnerCount, s.partnerCount == 1 ? '' : 's']),
                        if (s.eventDate != null) dateLabel(s.eventDate!),
                        if (s.category != null) s.category!,
                      ].join(' · '),
                      style: Txt.small,
                    ),
                    if (s.share != null) ...[
                      const SizedBox(height: 14),
                      Card2(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.link_rounded, size: 18, color: AppColors.accent),
                                const SizedBox(width: 8),
                                Expanded(child: Text(tr('Family link active'), style: Txt.h3)),
                                TextButton(
                                  onPressed: _busy ? null : () => _stopSharing(s),
                                  child: Text(tr('Stop sharing'), style: Txt.small.copyWith(color: AppColors.danger, fontWeight: FontWeight.w600)),
                                ),
                              ],
                            ),
                            GestureDetector(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: s.share!.url));
                                showToast(context, tr('Link copied'));
                              },
                              child: Text(s.share!.url, style: Txt.small.copyWith(color: AppColors.accent), maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (_loading && s.partners.isEmpty)
                      const ShimmerBox(height: 140, radius: 14)
                    else if (s.partners.isEmpty)
                      EmptyState(
                        icon: Icons.storefront_outlined,
                        title: tr('No partners in this list yet'),
                        subtitle: tr('Open any photographer, studio or creator and tap "Save to list".'),
                      )
                    else
                      for (final entry in s.partners)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _ShortlistPartnerCard(
                            entry: entry,
                            highlighted: entry.partner.id == widget.highlightPartnerId,
                            onOpen: () => Navigator.of(context).push(fadeRoute(VendorDetailScreen(vendor: entry.partner))),
                            onEditNote: () => _editNote(s, entry),
                            onRemove: () => _removePartner(s, entry),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
              child: GradientButton(
                label: s.share == null ? tr('Share with family') : tr('Share link again'),
                icon: Icons.ios_share_rounded,
                height: 50,
                loading: _busy,
                onTap: () => _share(s),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortlistPartnerCard extends StatelessWidget {
  final ShortlistPartner entry;
  final bool highlighted;
  final VoidCallback onOpen;
  final VoidCallback onEditNote;
  final VoidCallback onRemove;

  const _ShortlistPartnerCard({
    required this.entry,
    required this.highlighted,
    required this.onOpen,
    required this.onEditNote,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final v = entry.partner;
    final votes = entry.votes;
    return Card2(
      color: highlighted ? AppColors.accentSoft : null,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(url: v.avatar.isNotEmpty ? v.avatar : null, name: v.name, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [v.typeLabel, if (v.area.isNotEmpty) v.area, if (v.reviewCount > 0) '★ ${v.ratingLabel}'].join(' · '),
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Remove from list'),
                icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                onPressed: onRemove,
              ),
            ],
          ),
          if (entry.note != null && entry.note!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('“${entry.note!}”', style: Txt.bodyMuted.copyWith(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text('👍 ${votes.up}  ·  👎 ${votes.down}', style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
              const Spacer(),
              TextButton.icon(
                onPressed: onEditNote,
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(entry.note == null ? tr('Add note') : tr('Edit note'), style: Txt.small.copyWith(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (votes.list.isNotEmpty) ...[
            const SizedBox(height: 6),
            Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 6),
            for (final vt in votes.list)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${vt.isUp ? '👍' : '👎'} ${vt.name}${vt.comment != null ? ': ${vt.comment}' : ''}',
                  style: Txt.small,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Bottom sheet from `"Save to list"` on a partner profile.
Future<void> showSaveToShortlistSheet(BuildContext context, Vendor partner) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SaveToShortlistSheet(partner: partner),
    );

class _SaveToShortlistSheet extends StatefulWidget {
  final Vendor partner;
  const _SaveToShortlistSheet({required this.partner});

  @override
  State<_SaveToShortlistSheet> createState() => _SaveToShortlistSheetState();
}

class _SaveToShortlistSheetState extends State<_SaveToShortlistSheet> {
  final _note = TextEditingController();
  bool _saving = false;
  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _state.loadShortlists().catchError((_) {});
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _addTo(Shortlist s) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final n = _note.text.trim();
      await _state.addPartnerToShortlist(s.id, widget.partner.id, note: n.isEmpty ? null : n);
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, tr('Saved to {0}', [s.name]));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createAndAdd() async {
    final created = await showModalBottomSheet<Shortlist>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ShortlistFormSheet(),
    );
    if (created != null && mounted) await _addTo(created);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final lists = state.shortlists;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(tr('Save to shortlist'), style: Txt.h2)),
                  TextButton.icon(
                    onPressed: _saving ? null : _createAndAdd,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(tr('New list'), style: Txt.small.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
                style: Txt.body,
                decoration: InputDecoration(hintText: tr('Add a note (optional)'), counterText: ''),
              ),
              const SizedBox(height: 12),
              if (!state.shortlistsLoaded && state.shortlistsLoading)
                const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              else if (lists.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: OutlineBtn(
                    label: tr('+ New list'),
                    height: 46,
                    onTap: _saving ? null : _createAndAdd,
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: lists.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: AppColors.border),
                    itemBuilder: (_, i) {
                      final s = lists[i];
                      final already = s.containsPartner(widget.partner.id);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(already ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded, color: AppColors.text),
                        title: Text(s.name, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                        subtitle: Text(tr('{0} partner{1}', [s.partnerCount, s.partnerCount == 1 ? '' : 's']), style: Txt.small),
                        trailing: already ? Icon(Icons.check_rounded, color: AppColors.success) : null,
                        onTap: _saving ? null : () => _addTo(s),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortlistFormSheet extends StatefulWidget {
  final Shortlist? existing;
  const _ShortlistFormSheet({this.existing});

  @override
  State<_ShortlistFormSheet> createState() => _ShortlistFormSheetState();
}

class _ShortlistFormSheetState extends State<_ShortlistFormSheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _category = TextEditingController(text: widget.existing?.category ?? '');
  late DateTime? _date = widget.existing?.eventDate;
  bool _clearDate = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: DateTime(now.year + 3),
      initialDate: _date ?? now.add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _clearDate = false;
      });
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = context.read<AppState>();
    try {
      final cat = _category.text.trim();
      final Shortlist res;
      if (widget.existing == null) {
        res = await state.createShortlist(
          name: name,
          eventDate: _date,
          category: cat.isEmpty ? null : cat,
        );
      } else {
        res = await state.updateShortlist(
          widget.existing!.id,
          name: name,
          eventDate: _date,
          clearDate: _clearDate,
          category: cat.isEmpty ? null : cat,
          clearCategory: cat.isEmpty && widget.existing!.category != null,
        );
      }
      if (mounted) Navigator.pop(context, res);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.userMessage;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.existing == null ? tr('New shortlist') : tr('Edit shortlist'), style: Txt.h1),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 80,
              onChanged: (_) => setState(() => _error = null),
              textCapitalization: TextCapitalization.sentences,
              style: Txt.body,
              decoration: InputDecoration(
                hintText: tr('List name (e.g. Wedding photographers)'),
                counterText: '',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _category,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              style: Txt.body,
              decoration: InputDecoration(
                hintText: tr('Category / occasion (optional)'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 10),
            Card2(
              onTap: _pickDate,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.event_outlined, size: 18, color: AppColors.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _date == null ? tr('Event date (optional)') : apiDate(_date!),
                      style: _date == null ? Txt.bodyMuted : Txt.body,
                    ),
                  ),
                  if (_date != null)
                    IconButton(
                      tooltip: tr('Clear date'),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                      onPressed: () => setState(() {
                        _date = null;
                        _clearDate = true;
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GradientButton(
              label: widget.existing == null ? tr('Create list') : tr('Save changes'),
              loading: _busy,
              onTap: _name.text.trim().isNotEmpty && !_busy ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}
