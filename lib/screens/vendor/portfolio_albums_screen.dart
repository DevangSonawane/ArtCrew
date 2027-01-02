import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../enquiries/enquiry_widgets.dart' show ScreenHeader;

class _Album {
  String name;
  final List<String> photos;
  int uploading = 0;
  _Album(this.name, [List<String> photos = const []]) : photos = [...photos];
}

/// Partner: portfolio photos grouped into albums (PATCH /partners/me).
/// The first photo of the first album is the profile's cover.
class PortfolioAlbumsScreen extends StatefulWidget {
  const PortfolioAlbumsScreen({super.key});

  @override
  State<PortfolioAlbumsScreen> createState() => _PortfolioAlbumsScreenState();
}

class _PortfolioAlbumsScreenState extends State<PortfolioAlbumsScreen> {
  late final AppState _app = context.read<AppState>();
  late final List<_Album> _albums = _load();
  bool _dirty = false, _saving = false;

  List<_Album> _load() {
    final v = _app.myVendorProfile;
    if (v.albums.isNotEmpty) return [for (final a in v.albums) _Album(a.name, a.photos)];
    // Photos from before albums start out in one they can be moved out of.
    return [
      for (var i = 0; i < v.portfolio.length; i += PortfolioAlbum.maxPhotos)
        // Saved on the server, so never translated.
        _Album(i == 0 ? 'My work' : 'My work ${i ~/ PortfolioAlbum.maxPhotos + 1}', v.portfolio.skip(i).take(PortfolioAlbum.maxPhotos).toList()),
    ];
  }

  int get _total => _albums.fold(0, (n, a) => n + a.photos.length + a.uploading);
  bool get _uploading => _albums.any((a) => a.uploading > 0);

  /// Why it can't be saved yet.
  String? get _problem {
    if (_uploading) return tr('Uploading photos…');
    final empty = _albums.where((a) => a.photos.isEmpty).firstOrNull;
    if (empty != null) return tr('Add a photo to {0}, or delete it', [empty.name]);
    return _total < 3 ? tr('Add at least 3 photos') : null;
  }

  void _change(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<void> _name([_Album? album]) async {
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NameSheet(
        initial: album?.name ?? '',
        taken: {for (final a in _albums) if (a != album) a.name.toLowerCase()},
        suggestions: _app.myVendorProfile.specialties,
      ),
    );
    if (name == null || !mounted) return;
    _change(() => album == null ? _albums.add(_Album(name)) : album.name = name);
  }

  Future<void> _addPhotos(_Album a) async {
    final inAlbum = PortfolioAlbum.maxPhotos - a.photos.length - a.uploading, inAll = PortfolioAlbum.maxTotal - _total;
    final left = inAlbum < inAll ? inAlbum : inAll;
    if (left <= 0) {
      return showToast(
        context,
        inAll <= 0 ? tr('You can add up to {0} photos', [PortfolioAlbum.maxTotal]) : tr('An album holds up to {0} photos', [PortfolioAlbum.maxPhotos]),
        icon: Icons.info_outline_rounded,
      );
    }
    // The picker takes a limit of two or more.
    final picked = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400, limit: left < 2 ? null : left);
    if (picked.isEmpty || !mounted) return;
    final files = picked.take(left).toList();
    setState(() => a.uploading += files.length);
    var failed = false;
    for (final x in files) {
      try {
        final url = await _app.uploadPartnerImage(File(x.path));
        if (!mounted) return;
        _change(() => a.photos.add(url));
      } catch (e) {
        if (mounted && !failed) showError(context, e);
        failed = true;
      } finally {
        if (mounted) setState(() => a.uploading--);
      }
    }
  }

  Future<void> _delete(_Album a) async {
    if (a.photos.isNotEmpty) {
      final ok = await confirmDialog(
        context,
        title: tr('Delete {0}?', [a.name]),
        body: tr('Its photos leave your portfolio too. Move any you want to keep first.'),
        action: tr('Delete'),
      );
      if (!ok || !mounted) return;
    }
    _change(() => _albums.remove(a));
  }

  void _photoMenu(_Album from, String url) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback f) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, size: 20, color: AppColors.text),
              title: Text(label, style: Txt.body, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () {
                Navigator.pop(ctx);
                _change(f);
              },
            );
        return SheetContainer(
          child: Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (from.photos.first != url)
                  item(Icons.first_page_rounded, tr('Put first in {0}', [from.name]), () => from.photos
                    ..remove(url)
                    ..insert(0, url)),
                for (final a in _albums)
                  if (a != from && a.photos.length + a.uploading < PortfolioAlbum.maxPhotos)
                    item(Icons.drive_file_move_outlined, tr('Move to {0}', [a.name]), () {
                      from.photos.remove(url);
                      a.photos.add(url);
                    }),
                item(Icons.delete_outline_rounded, tr('Remove photo'), () => from.photos.remove(url)),
              ]),
            ),
          ),
        );
      },
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final v = _app.myVendorProfile;
    final first = _albums.first.photos.first;
    // The cover follows the first photo, unless a separate one was uploaded.
    bool follows(String url) => url.isEmpty || v.portfolio.contains(url);
    try {
      await _app.savePartner({
        'portfolio_albums': [for (final a in _albums) {'name': a.name, 'photos': a.photos}],
        if (follows(v.cover)) 'cover_url': first,
        if (follows(v.avatar)) 'avatar_url': first,
      });
      if (!mounted) return;
      setState(() => _dirty = false);
      showToast(context, tr('Portfolio saved'));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, e);
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    final ok = await confirmDialog(
      context,
      title: tr('Leave without saving?'),
      body: tr('Your changes to the portfolio will be lost.'),
      action: tr('Leave'),
    );
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return PopScope(
      canPop: !_dirty && !_uploading && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            ScreenHeader(tr('Portfolio'), trailing: Text('$_total/${PortfolioAlbum.maxTotal}', style: Txt.small)),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  Text(tr('Group photos into albums, like Maternity or New Born. Tap a photo to move it.'), style: Txt.small),
                  for (final (i, a) in _albums.indexed) ..._section(i, a),
                  const SizedBox(height: 20),
                  if (_albums.length < PortfolioAlbum.maxAlbums)
                    OutlineBtn(label: tr('New album'), icon: Icons.create_new_folder_outlined, onTap: _saving ? null : _name),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (problem != null) ...[Text(problem, style: Txt.small, textAlign: TextAlign.center), const SizedBox(height: 8)],
                GradientButton(
                  label: tr('Save portfolio'),
                  icon: Icons.check_rounded,
                  loading: _saving,
                  onTap: problem == null && _dirty && !_saving ? _save : null,
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _section(int i, _Album a) => [
        const SizedBox(height: 14),
        Row(children: [
          Flexible(child: Text(a.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text('${a.photos.length}', style: Txt.small),
          const Spacer(),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz_rounded, size: 20, color: AppColors.muted),
            onSelected: (k) => switch (k) {
              'name' => _name(a),
              'up' => _change(() => _albums.insert(i - 1, _albums.removeAt(i))),
              _ => _delete(a),
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'name', child: Text(tr('Rename'))),
              if (i > 0) PopupMenuItem(value: 'up', child: Text(tr('Move up'))),
              if (a.uploading == 0) PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
            ],
          ),
        ]),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final (n, url) in a.photos.indexed)
              Pressable(
                onTap: () => _photoMenu(a, url),
                child: Stack(fit: StackFit.expand, children: [
                  NetImg(url, radius: BorderRadius.circular(14)),
                  if (i == 0 && n == 0)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                        child: Text(tr('COVER'), style: Txt.tiny.copyWith(color: Colors.white, fontSize: 9)),
                      ),
                    ),
                ]),
              ),
            for (var u = 0; u < a.uploading; u++)
              Container(
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
                child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent))),
              ),
            Pressable(
              onTap: _saving ? null : () => _addPhotos(a),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Icon(Icons.add_photo_alternate_outlined, color: AppColors.muted, semanticLabel: tr('Add photos')),
              ),
            ),
          ],
        ),
      ];
}

class _NameSheet extends StatefulWidget {
  final String initial;

  /// Lower-case names of the other albums.
  final Set<String> taken;
  final List<String> suggestions;
  const _NameSheet({required this.initial, required this.taken, required this.suggestions});

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    final taken = widget.taken.contains(name.toLowerCase());
    final ideas = [for (final s in widget.suggestions) if (!widget.taken.contains(s.toLowerCase())) s];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetContainer(
        child: Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(widget.initial.isEmpty ? tr('New album') : tr('Rename album'), style: Txt.h2),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: Txt.body,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: tr('e.g. Maternity'),
                  counterText: '',
                  errorText: taken ? tr('You already have an album with this name') : null,
                ),
              ),
              if (ideas.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final s in ideas) ActionChip(label: Text(s, style: Txt.small), onPressed: () => setState(() => _name.text = s)),
                ]),
              ],
              const SizedBox(height: 18),
              GradientButton(
                label: tr('Done'),
                icon: Icons.check_rounded,
                onTap: name.isEmpty || taken ? null : () => Navigator.pop(context, name),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
