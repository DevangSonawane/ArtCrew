import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';

/// Every booking. Clients get Upcoming | Past, partners also Requests.
class MyBookingsScreen extends StatefulWidget {
  final bool showBack;

  /// Partners: open on Upcoming instead of Requests.
  final bool startOnUpcoming;
  const MyBookingsScreen({super.key, this.showBack = false, this.startOnUpcoming = false});

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  late int _tab = widget.startOnUpcoming ? 1 : 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadBookings();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final partner = state.role == Role.vendor;
    final tabs = <(String, List<Booking>, String, String)>[
      if (partner) ('Requests', state.requests, 'No new requests', 'Paid requests show up here. You have 24 hours to answer each one.'),
      (
        'Upcoming',
        partner ? state.confirmed : state.upcoming,
        'Nothing booked yet',
        partner ? 'Bookings you accept show up here.' : 'Find a partner you like and book them in a minute.',
      ),
      ('Past', state.past, 'No past bookings', 'Finished and cancelled bookings move here.'),
    ];
    final (_, list, emptyTitle, emptyBody) = tabs[_tab];

    final body = SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.text,
        onRefresh: state.loadBookings,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
          children: [
            if (widget.showBack) ...[const Align(alignment: Alignment.centerLeft, child: BackBtn()), const SizedBox(height: 12)],
            Text('Bookings', style: Txt.display),
            const SizedBox(height: 16),
            SegmentedToggle(options: [for (final t in tabs) t.$1], index: _tab, onChanged: (i) => setState(() => _tab = i)),
            const SizedBox(height: 16),
            if (!state.bookingsLoaded && state.bookingsError != null)
              ErrorRetry(message: state.bookingsError!, onRetry: state.loadBookings)
            else if (!state.bookingsLoaded)
              for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 66, radius: 14))
            else if (list.isEmpty)
              EmptyState(icon: Icons.event_note_outlined, title: emptyTitle, subtitle: emptyBody)
            else
              for (final b in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: BookingCard(b)),
          ],
        ),
      ),
    );
    return widget.showBack ? Scaffold(body: body) : body;
  }
}
