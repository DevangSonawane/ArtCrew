import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';

/// Partner: view reviews, reply (2–1000 chars), edit within 7 days, delete reply, or report.
class PartnerReviewsScreen extends StatefulWidget {
  final String? initialReviewId;
  final bool openReply;
  const PartnerReviewsScreen({super.key, this.initialReviewId, this.openReply = false});

  @override
  State<PartnerReviewsScreen> createState() => _PartnerReviewsScreenState();
}

class _PartnerReviewsScreenState extends State<PartnerReviewsScreen> {
  int _tab = 0; // 0: Needs reply (replied=false), 1: All, 2: Replied (replied=true)
  final List<Review> _reviews = [];
  int _page = 0;
  int _totalPages = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  bool _autoOpened = false;

  late final AppState _state = context.read<AppState>();

  bool? get _repliedFilter => switch (_tab) {
        0 => false,
        2 => true,
        _ => null,
      };

  @override
  void initState() {
    super.initState();
    _state.reviewsRev.addListener(_onRev);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _state.reviewsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ArtCrewApi.myReviews(replied: _repliedFilter, page: 1);
      if (!mounted) return;
      setState(() {
        _reviews
          ..clear()
          ..addAll(res.items);
        _page = res.page;
        _totalPages = res.totalPages;
        _loading = false;
      });
      if (!_autoOpened && widget.openReply && widget.initialReviewId != null) {
        _autoOpened = true;
        final target = _reviews.where((r) => r.id == widget.initialReviewId && r.reply == null).firstOrNull;
        if (target != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _replyOrEdit(target);
          });
        }
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _page >= _totalPages) return;
    setState(() => _loadingMore = true);
    try {
      final res = await ArtCrewApi.myReviews(replied: _repliedFilter, page: _page + 1);
      if (!mounted) return;
      setState(() {
        for (final r in res.items) {
          if (!_reviews.any((x) => x.id == r.id)) _reviews.add(r);
        }
        _page = res.page;
        _totalPages = res.totalPages;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _replyOrEdit(Review r) async {
    final isEdit = r.reply != null;
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReplySheet(initial: r.reply?.text ?? '', isEdit: isEdit),
    );
    if (text == null || !mounted) return;
    try {
      final updated = isEdit ? await ArtCrewApi.editReviewReply(r.id, text) : await ArtCrewApi.replyReview(r.id, text);
      if (!mounted) return;
      _applyUpdated(r, updated, wasDelete: false);
      showToast(context, isEdit ? tr('Reply updated') : tr('Reply posted'));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteReply(Review r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(tr('Delete reply?'), style: Txt.h2),
        content: Text(tr('You can write a new reply afterwards.'), style: Txt.bodyMuted),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'), style: Txt.body)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Delete'), style: Txt.h3.copyWith(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final updated = await ArtCrewApi.deleteReviewReply(r.id);
      if (!mounted) return;
      _applyUpdated(r, updated, wasDelete: true);
      showToast(context, tr('Reply deleted'));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _applyUpdated(Review old, Review returned, {required bool wasDelete}) {
    setState(() {
      final i = _reviews.indexWhere((x) => x.id == old.id);
      if (i < 0) return;
      final merged = old.copyWith(
        reply: returned.reply,
        clearReply: wasDelete || returned.reply == null,
        canEditReply: returned.canEditReply,
      );
      if ((_tab == 0 && merged.reply != null) || (_tab == 2 && merged.reply == null)) {
        _reviews.removeAt(i);
      } else {
        _reviews[i] = merged;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final partnerName = context.select<AppState, String>((s) => s.myVendorProfile.name);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _reload,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _loadMore();
              return false;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                const SizedBox(height: 12),
                Text(tr('Reviews'), style: Txt.display),
                const SizedBox(height: 4),
                Text(tr('Reply to clients, edit within 7 days, or report an unfair review.'), style: Txt.small),
                const SizedBox(height: 16),
                SegmentedToggle(
                  options: [tr('Needs reply'), tr('All'), tr('Replied')],
                  index: _tab,
                  onChanged: (i) {
                    setState(() => _tab = i);
                    _reload();
                  },
                ),
                const SizedBox(height: 16),
                if (_loading && _reviews.isEmpty)
                  for (var i = 0; i < 3; i++)
                    const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 120, radius: 14))
                else if (_error != null && _reviews.isEmpty)
                  ErrorRetry(message: _error!, onRetry: _reload)
                else if (_reviews.isEmpty)
                  EmptyState(
                    icon: Icons.rate_review_outlined,
                    title: _tab == 0 ? tr('All caught up') : tr('No reviews yet'),
                    subtitle: _tab == 0
                        ? tr('Every client review has a response.')
                        : tr('Reviews appear after clients complete their shoots.'),
                  )
                else ...[
                  for (final r in _reviews)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ReviewTile(
                        r,
                        partnerName: partnerName,
                        footer: Row(
                          children: [
                            if (r.reply == null)
                              OutlineBtn(
                                label: tr('Reply'),
                                icon: Icons.reply_rounded,
                                height: 36,
                                onTap: () => _replyOrEdit(r),
                              )
                            else ...[
                              if (r.canEditReply) ...[
                                OutlineBtn(
                                  label: tr('Edit reply'),
                                  icon: Icons.edit_outlined,
                                  height: 36,
                                  onTap: () => _replyOrEdit(r),
                                ),
                                const SizedBox(width: 8),
                              ],
                              OutlineBtn(
                                label: tr('Delete reply'),
                                icon: Icons.delete_outline_rounded,
                                color: AppColors.danger,
                                height: 36,
                                onTap: () => _deleteReply(r),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (_loadingMore)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Center(
                        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted)),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReplySheet extends StatefulWidget {
  final String initial;
  final bool isEdit;
  const _ReplySheet({required this.initial, required this.isEdit});

  @override
  State<_ReplySheet> createState() => _ReplySheetState();
}

class _ReplySheetState extends State<_ReplySheet> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final len = _ctrl.text.trim().length;
    final ok = len >= 2 && len <= 1000;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SheetContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.isEdit ? tr('Edit reply') : tr('Reply to review'), style: Txt.h1),
            const SizedBox(height: 4),
            Text(tr('Shown publicly under the review. Contact details are hidden.'), style: Txt.bodyMuted),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              onChanged: (_) => setState(() {}),
              style: Txt.body,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: tr('Write a thoughtful response (2–1000 characters)…'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 14),
            GradientButton(
              label: widget.isEdit ? tr('Save reply') : tr('Post reply'),
              onTap: ok ? () => Navigator.pop(context, _ctrl.text.trim()) : null,
            ),
          ],
        ),
      ),
    );
  }
}
