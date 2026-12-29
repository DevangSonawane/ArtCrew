import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/gallery_api.dart';
import '../../data/api/mappers.dart' show apiDate;
import '../../data/gallery.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';

/// PATCH /galleries/{id}/settings, sending only what changed.
/// The cover is chosen from a photo itself, and can be cleared here.
class GallerySettingsScreen extends StatefulWidget {
  final Gallery gallery;
  const GallerySettingsScreen({super.key, required this.gallery});

  @override
  State<GallerySettingsScreen> createState() => _GallerySettingsScreenState();
}

class _GallerySettingsScreenState extends State<GallerySettingsScreen> {
  late final _g = widget.gallery;
  late final _title = TextEditingController(text: _g.title);
  late final _limit = TextEditingController(text: _g.settings.albumPickLimit?.toString() ?? '');
  late bool _downloads = _g.settings.downloadsAllowed;
  late bool _share = _g.settings.clientCanShare;
  late bool _faces = _g.settings.faceSearchEnabled;
  late DateTime? _expires = _g.expiresAt;
  late DateTime? _expected = _g.expectedDate;
  late String? _cover = _g.settings.coverMediaId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _limit.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _changes {
    final s = _g.settings;
    final limit = int.tryParse(_limit.text.trim());
    final title = _title.text.trim();
    bool moved(DateTime? a, DateTime? b) => a != null && (b == null || !sameDay(a, b));
    return {
      if (title.isNotEmpty && title != _g.title) 'title': title,
      if (_downloads != s.downloadsAllowed) 'downloads_allowed': _downloads,
      if (_share != s.clientCanShare) 'client_can_share': _share,
      if (_faces != s.faceSearchEnabled) 'face_search_enabled': _faces,
      if (limit != s.albumPickLimit) 'album_pick_limit': limit,
      // Open until the end of the chosen day.
      if (moved(_expires, _g.expiresAt)) 'expires_at': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59, 59).toUtc().toIso8601String(),
      if (moved(_expected, _g.expectedDate)) 'expected_delivery_date': apiDate(_expected!),
      if (_cover != s.coverMediaId) 'cover_media_id': _cover,
    };
  }

  Future<void> _save() async {
    final limit = _limit.text.trim();
    if (limit.isNotEmpty && (int.tryParse(limit) ?? 0) < 1) return setState(() => _error = tr('Enter a number of photos, or leave it empty for no limit.'));
    setState(() { _busy = true; _error = null; });
    try {
      final c = _changes;
      if (c.isNotEmpty) await GalleryApi.updateSettings(_g.id, c);
      if (!mounted) return;
      showToast(context, trIn('toast', 'Saved'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = partnerError(e); });
    }
  }

  Future<void> _pick(DateTime? now, ValueChanged<DateTime> set) async {
    final today = dayOnly(DateTime.now());
    final d = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 3650)),
      initialDate: now == null || now.isBefore(today) ? today.add(const Duration(days: 30)) : now,
    );
    if (d != null && mounted) setState(() => set(d));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            GalleryHeader(tr('Gallery settings')),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                Text(tr('Title'), style: Txt.small),
                const SizedBox(height: 6),
                TextField(controller: _title, maxLength: 120, style: Txt.body, decoration: const InputDecoration(counterText: '')),
                const SizedBox(height: 12),
                _toggle(tr('Client can download'), null, _downloads, (v) => _downloads = v),
                _toggle(tr('Client can share with family'), null, _share, (v) => _share = v),
                _toggle(tr('Find my photos'), tr('Guests find themselves with a selfie. Turning it on later also covers photos already here.'), _faces, (v) => _faces = v),
                const SizedBox(height: 12),
                Text(tr('Album pick limit'), style: Txt.small),
                const SizedBox(height: 6),
                TextField(controller: _limit, keyboardType: TextInputType.number, maxLength: 5, style: Txt.body, decoration: InputDecoration(hintText: tr('No limit'), counterText: '')),
                const SizedBox(height: 16),
                _date(tr('Expected delivery'), _expected, () => _pick(_expected, (d) => _expected = d), or: tr('Not set')),
                _date(tr('Gallery closes'), _expires, () => _pick(_expires, (d) => _expires = d), or: tr('1 year after delivery')),
                Text(tr('Face data is deleted when the gallery closes.'), style: Txt.small),
                if (_cover != null) ...[
                  const SizedBox(height: 14),
                  OutlineBtn(label: tr('Remove the chosen cover'), onTap: () => setState(() => _cover = null)),
                ],
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: Txt.body.copyWith(color: AppColors.danger))),
              ]),
            ),
            BottomBar(child: GradientButton(label: tr('Save'), loading: _busy, onTap: _save)),
          ]),
        ),
      );

  Widget _toggle(String title, String? sub, bool value, ValueChanged<bool> set) => SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: Txt.body),
        subtitle: sub == null ? null : Text(sub, style: Txt.small),
        value: value,
        activeTrackColor: AppColors.text,
        onChanged: (v) => setState(() => set(v)),
      );

  Widget _date(String label, DateTime? d, VoidCallback onTap, {required String or}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [
            Expanded(child: Text(label, style: Txt.body)),
            const SizedBox(width: 10),
            Expanded(child: Text(d == null ? or : dayYear(d), style: Txt.body.copyWith(fontWeight: FontWeight.w600), textAlign: TextAlign.right)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ]),
        ),
      );
}
