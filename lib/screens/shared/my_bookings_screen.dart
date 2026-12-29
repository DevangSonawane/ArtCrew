import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/enquiries.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../enquiries/client_enquiries_screens.dart';
import '../enquiries/partner_enquiries_screens.dart';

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
      if (partner) (tr('Requests'), state.requests, tr('No new requests'), tr('Paid requests show up here. You have 24 hours to answer each one.')),
      (
        tr('Upcoming'),
        partner ? state.confirmed : state.upcoming,
        tr('Nothing booked yet'),
        partner ? tr('Bookings you accept show up here.') : tr('Find a partner you like and book them in a minute.'),
      ),
      (tr('Past'), state.past, tr('No past bookings'), tr('Finished and cancelled bookings move here.')),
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
            Text(tr('Bookings'), style: Txt.display),
            const SizedBox(height: 16),
            _EnquiriesLink(partner: partner),
            const SizedBox(height: 14),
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

/// Quote requests (clients) or the enquiry inbox (partners), above the bookings.
class _EnquiriesLink extends StatelessWidget {
  final bool partner;
  const _EnquiriesLink({required this.partner});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final count = partner ? state.newEnquiries : state.quotesToReview;
    final active = state.enquiries.where((e) => e.status.isActive).length;
    final subtitle = partner
        ? (count > 0 ? tr('{0} new to reply to', [count]) : tr('Custom quote requests from clients'))
        : count > 0
            ? tr('{0} quote{1} to review', [count, count == 1 ? '' : 's'])
            : active > 0
                ? tr('{0} waiting for a quote', [active])
                : tr('Custom quotes for weddings and events');
    return Card2(
      onTap: () => Navigator.of(context).push(fadeRoute(partner ? const EnquiryInboxScreen() : const MyEnquiriesScreen())),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.request_quote_rounded, size: 20, color: AppColors.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(partner ? tr('Enquiries') : tr('Quote requests'), style: Txt.h3),
            Text(subtitle, style: Txt.small),
          ]),
        ),
        if (count > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.text, borderRadius: BorderRadius.circular(10)),
            child: Text('$count', style: Txt.tiny.copyWith(color: AppColors.bg, fontWeight: FontWeight.w700)),
          ),
        Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ]),
    );
  }
}
