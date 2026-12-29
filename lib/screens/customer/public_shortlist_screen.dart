import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/shortlists.dart';
import '../../widgets/common.dart';

/// Public family shortlist view (`GET /public/shortlists/{code}`, `POST /public/shortlists/{code}/votes`).
/// Works without an account or sign-in.
class PublicShortlistScreen extends StatefulWidget {
  final String code;
  const PublicShortlistScreen({super.key, required this.code});

  @override
  State<PublicShortlistScreen> createState() => _PublicShortlistScreenState();
}

class _PublicShortlistScreenState extends State<PublicShortlistScreen> {
  PublicShortlist? _list;
  String _voterKey = '';
  String? _voterName;
  bool _loading = true;
  bool _voting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = await FamilyVoterIdentity.load();
      _voterKey = id.key;
      _voterName = id.name;
      final list = await ArtCrewApi.publicShortlist(widget.code, voterKey: _voterKey);
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  Future<void> _vote(ShortlistPartner entry, String vote) async {
    if (_voting) return;
    final res = await showModalBottomSheet<({String name, String comment})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _VoteSheet(
        partnerName: entry.partner.name,
        vote: vote,
        rememberedName: _voterName,
      ),
    );
    if (res == null || !mounted) return;

    setState(() => _voting = true);
    try {
      await FamilyVoterIdentity.save(key: _voterKey, name: res.name);
      _voterName = res.name;
      final updated = await ArtCrewApi.votePublicShortlist(
        widget.code,
        partnerId: entry.partner.id,
        voterKey: _voterKey,
        voterName: res.name,
        vote: vote,
        comment: res.comment.isEmpty ? null : res.comment,
      );
      if (!mounted) return;
      setState(() => _list = updated);
      showToast(context, tr('Vote saved'));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _voting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _list;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn())),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
                  : _error != null || s == null
                      ? Center(child: ErrorRetry(message: _error ?? tr('Shortlist unavailable.'), onRetry: _load))
                      : RefreshIndicator(
                          color: AppColors.text,
                          onRefresh: _load,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                            children: [
                              Text(s.name, style: Txt.display),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (s.ownerName.isNotEmpty) tr('Shared by {0}', [s.ownerName]),
                                  if (s.eventDate != null) dateLabel(s.eventDate!),
                                  if (s.category != null) s.category!,
                                ].join(' · '),
                                style: Txt.small,
                              ),
                              const SizedBox(height: 16),
                              for (final entry in s.partners)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: _PublicPartnerCard(
                                    entry: entry,
                                    busy: _voting,
                                    onVote: (v) => _vote(entry, v),
                                  ),
                                ),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PublicPartnerCard extends StatelessWidget {
  final ShortlistPartner entry;
  final bool busy;
  final ValueChanged<String> onVote;
  const _PublicPartnerCard({required this.entry, required this.busy, required this.onVote});

  @override
  Widget build(BuildContext context) {
    final v = entry.partner;
    final upSel = entry.myVote == 'up';
    final downSel = entry.myVote == 'down';

    return Card2(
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
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (entry.note != null && entry.note!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('“${entry.note!}”', style: Txt.bodyMuted.copyWith(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlineBtn(
                  label: '👍 ${entry.votes.up}',
                  color: upSel ? AppColors.success : AppColors.text,
                  height: 40,
                  onTap: busy ? null : () => onVote('up'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlineBtn(
                  label: '👎 ${entry.votes.down}',
                  color: downSel ? AppColors.danger : AppColors.text,
                  height: 40,
                  onTap: busy ? null : () => onVote('down'),
                ),
              ),
            ],
          ),
          if (entry.votes.list.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final vt in entry.votes.list)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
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

class _VoteSheet extends StatefulWidget {
  final String partnerName;
  final String vote;
  final String? rememberedName;
  const _VoteSheet({required this.partnerName, required this.vote, this.rememberedName});

  @override
  State<_VoteSheet> createState() => _VoteSheetState();
}

class _VoteSheetState extends State<_VoteSheet> {
  late final _name = TextEditingController(text: widget.rememberedName ?? '');
  final _comment = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _name.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('{0} Vote on {1}', [widget.vote == 'up' ? '👍' : '👎', widget.partnerName]), style: Txt.h2),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.words,
              style: Txt.body,
              decoration: InputDecoration(hintText: tr('Your name (e.g. Mummy)')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _comment,
              maxLines: 2,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              style: Txt.body,
              decoration: InputDecoration(hintText: tr('Comment (optional)'), counterText: ''),
            ),
            const SizedBox(height: 14),
            GradientButton(
              label: tr('Submit vote'),
              onTap: ok ? () => Navigator.pop(context, (name: _name.text.trim(), comment: _comment.text.trim())) : null,
            ),
          ],
        ),
      ),
    );
  }
}
