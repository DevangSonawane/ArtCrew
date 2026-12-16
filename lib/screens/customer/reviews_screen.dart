import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/api/art_crew_api.dart';
import '../../data/models.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';

/// All of a partner's reviews, newest first; loads more as you scroll.
class ReviewsScreen extends StatefulWidget {
  final Vendor vendor;
  const ReviewsScreen({super.key, required this.vendor});

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final List<Review> _reviews = [];
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (list, more) = await ArtCrewApi.partnerReviews(widget.vendor.id, page: _page + 1);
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
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 300 && _error == null) _next();
              return false;
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                const SizedBox(height: 12),
                Text('Reviews', style: Txt.display),
                const SizedBox(height: 4),
                Text(widget.vendor.name, style: Txt.bodyMuted),
                const SizedBox(height: 16),
                for (final r in _reviews) Padding(padding: const EdgeInsets.only(bottom: 10), child: ReviewTile(r)),
                if (_error != null)
                  ErrorRetry(message: _error!, onRetry: _next)
                else if (_loading)
                  const ShimmerBox(height: 110, radius: 14)
                else if (_reviews.isEmpty)
                  const EmptyState(icon: Icons.star_outline_rounded, title: 'No reviews yet', subtitle: 'Reviews appear after completed shoots.'),
              ],
            ),
          ),
        ),
      );
}
