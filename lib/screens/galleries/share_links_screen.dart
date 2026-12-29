import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/gallery_api.dart';
import '../../data/gallery.dart';
import '../../widgets/common.dart';
import '../../widgets/gallery_widgets.dart';
import '../shared/booking_sheets.dart';

/// Family links to a gallery: create, list, revoke.
class ShareLinksScreen extends StatefulWidget {
  final String galleryId;
  final bool downloadsAllowed;
  const ShareLinksScreen({super.key, required this.galleryId, required this.downloadsAllowed});

  @override
  State<ShareLinksScreen> createState() => _ShareLinksScreenState();
}

class _ShareLinksScreenState extends State<ShareLinksScreen> {
  List<ShareLink>? _links;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await GalleryApi.shareLinks(widget.galleryId);
      if (mounted) setState(() { _links = l; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = galleryError(e));
    }
  }

  Future<void> _create() async {
    final link = await showModalBottomSheet<ShareLink>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CreateSheet(widget.galleryId, widget.downloadsAllowed),
    );
    if (link == null || !mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _LinkSheet(link));
    if (mounted) await _load();
  }

  Future<void> _revoke(ShareLink l) async {
    final ok = await askReason(
      context,
      title: tr('Turn off this link?'),
      body: tr('Anyone who has it will no longer see the gallery. This can\'t be undone.'),
      confirm: tr('Turn off'),
      withReason: false,
    );
    if (ok == null || !mounted) return;
    await runAction(context, () => GalleryApi.revokeShareLink(widget.galleryId, l.id), done: tr('Link turned off'));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final links = _links;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          GalleryHeader(tr('Share with family')),
          Expanded(
            child: links == null
                ? Center(child: _error == null ? const CenterSpinner() : ErrorRetry(message: _error!, onRetry: _load))
                : RefreshIndicator(
                    color: AppColors.text,
                    onRefresh: _load,
                    child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                      if (links.isEmpty)
                        EmptyState(icon: Icons.ios_share_rounded, title: tr('No links yet'), subtitle: tr('Family can open a link without an account.'))
                      else
                        for (final l in links)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Card2(
                              child: Row(children: [
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(l.label.isEmpty ? tr('Family link') : l.label, style: Txt.h3),
                                    Text(
                                      [
                                        l.revoked ? tr('Turned off') : l.expired ? tr('Expired') : l.expiresAt != null ? tr('Until {0}', [dayYear(l.expiresAt!)]) : tr('Active'),
                                        countLabel(l.views, 'view'),
                                        if (l.allowDownload) tr('downloads on'),
                                      ].join(' · '),
                                      style: Txt.small,
                                    ),
                                  ]),
                                ),
                                if (l.active) TextButton(onPressed: () => _revoke(l), child: Text(tr('Turn off'), style: Txt.h3.copyWith(color: AppColors.danger))),
                              ]),
                            ),
                          ),
                    ]),
                  ),
          ),
          BottomBar(child: GradientButton(label: tr('New link'), onTap: _create)),
        ]),
      ),
    );
  }
}

class _CreateSheet extends StatefulWidget {
  final String galleryId;
  final bool downloadsAllowed;
  const _CreateSheet(this.galleryId, this.downloadsAllowed);

  @override
  State<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends State<_CreateSheet> {
  final _label = TextEditingController();
  int _days = 60;
  bool _download = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() { _busy = true; _error = null; });
    try {
      final l = await GalleryApi.createShareLink(widget.galleryId, label: _label.text, expiresInDays: _days, allowDownload: _download && widget.downloadsAllowed);
      if (mounted) Navigator.pop(context, l);
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = galleryError(e); });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SheetContainer(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('New link'), style: Txt.h1),
            const SizedBox(height: 14),
            TextField(
              controller: _label,
              maxLength: 60,
              style: Txt.body,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr('Name, e.g. Family WhatsApp'), counterText: ''),
            ),
            const SizedBox(height: 14),
            Text(tr('Works for'), style: Txt.small),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in const [7, 30, 60, 90])
                ChoiceChip(showCheckmark: false, label: Text(tr('{0} days', [d])), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
            ]),
            if (widget.downloadsAllowed)
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Let them download'), style: Txt.body),
                  value: _download,
                  activeTrackColor: AppColors.text,
                  onChanged: (v) => setState(() => _download = v),
                ),
              ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: Txt.small.copyWith(color: AppColors.danger))),
            const SizedBox(height: 16),
            GradientButton(label: tr('Create link'), loading: _busy, onTap: _save),
          ]),
        ),
      );
}

/// The only time the link is shown.
class _LinkSheet extends StatelessWidget {
  final ShareLink link;
  const _LinkSheet(this.link);

  @override
  Widget build(BuildContext context) {
    final url = link.address ?? '';
    return SheetContainer(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Share it now'), style: Txt.h1),
        const SizedBox(height: 4),
        Text(tr('For safety, this link is shown only once.'), style: Txt.bodyMuted),
        const SizedBox(height: 14),
        Card2(color: AppColors.surface2, child: SelectableText(url, style: Txt.body)),
        const SizedBox(height: 16),
        Builder(
          builder: (c) => GradientButton(
            label: tr('Share'),
            icon: Icons.ios_share_rounded,
            onTap: () {
              final box = c.findRenderObject() as RenderBox?;
              SharePlus.instance.share(ShareParams(text: url, sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size));
            },
          ),
        ),
        const SizedBox(height: 10),
        _CopyButton(url),
      ]),
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  const _CopyButton(this.text);
  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _done = false;
  @override
  Widget build(BuildContext context) => OutlineBtn(
        label: _done ? tr('Copied') : tr('Copy link'),
        icon: _done ? Icons.check_rounded : Icons.copy_rounded,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: widget.text));
          if (mounted) setState(() => _done = true);
        },
      );
}
