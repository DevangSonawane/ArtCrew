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

/// All of a partner's reviews, newest first; loads more as you scroll.
/// Can be opened with a [Vendor] or directly via [partnerId] (e.g. from a `review_reply` push).
class ReviewsScreen extends StatefulWidget {
  final Vendor? vendor;
  final String? partnerId;
  final String? highlightReviewId;
  const ReviewsScreen({super.key, this.vendor, this.partnerId, this.highlightReviewId})
      : assert(vendor != null || partnerId != null);

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final List<Review> _reviews = [];
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  String? _error;
  String? _partnerName;

  late final AppState _state = context.read<AppState>();

  String get _partnerId => widget.vendor?.id ?? widget.partnerId!;

  @override
  void initState() {
    super.initState();
    _partnerName = widget.vendor?.name ?? _state.detailFor(_partnerId)?.name;
    _state.reviewsRev.addListener(_onRev);
    if (_partnerName == null) _loadPartnerName();
    _next();
  }

  @override
  void dispose() {
    _state.reviewsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _reload();
  }

  Future<void> _loadPartnerName() async {
    try {
      final v = await _state.loadPartner(_partnerId);
      if (mounted) setState(() => _partnerName = v.name);
    } catch (_) {}
  }

  Future<void> _reload() async {
    setState(() {
      _reviews.clear();
      _page = 0;
      _more = true;
      _error = null;
    });
    await _next();
  }

  Future<void> _next() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (list, more) = await ArtCrewApi.partnerReviews(_partnerId, page: _page + 1);
      _page++;
      _more = more;
      _reviews.addAll(list);
    } on ApiException catch (e) {
      _error = e.userMessage;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: AppColors.text,
            onRefresh: _reload,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 300 && _error == null) _next();
                return false;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                children: [
                  const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                  const SizedBox(height: 12),
                  Text(tr('Reviews'), style: Txt.display),
                  if (_partnerName != null && _partnerName!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(_partnerName!, style: Txt.bodyMuted),
                  ],
                  const SizedBox(height: 16),
                  for (final r in _reviews)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ReviewTile(r, partnerName: _partnerName),
                    ),
                  if (_error != null)
                    ErrorRetry(message: _error!, onRetry: _next)
                  else if (_loading)
                    const ShimmerBox(height: 110, radius: 14)
                  else if (_reviews.isEmpty)
                    EmptyState(icon: Icons.star_outline_rounded, title: tr('No reviews yet'), subtitle: tr('Reviews appear after completed shoots.')),
                ],
              ),
            ),
          ),
        ),
      );
}
