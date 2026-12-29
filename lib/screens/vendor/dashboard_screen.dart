import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/kyc.dart';
import '../../data/enquiries.dart';
import '../../data/models.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/cards.dart';
import '../../widgets/common.dart';
import '../auth/creator_signup_screen.dart';
import '../customer/vendor_detail_screen.dart';
import '../enquiries/partner_enquiries_screens.dart';
import '../shared/my_bookings_screen.dart';
import '../shared/raise_ticket_screen.dart';
import 'earnings_screen.dart';
import 'kyc_screen.dart';
import 'packages_screen.dart';
import '../shared/notifications_screen.dart';

class DashboardScreen extends StatelessWidget {
  final VoidCallback onOpenCalendar;
  const DashboardScreen({super.key, required this.onOpenCalendar});

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    if (user == null) return const SizedBox.shrink();
    final v = state.myVendorProfile;
    final status = state.partnerStatus;
    void edit([String? step]) => Navigator.of(context).push(fadeRoute(CreatorSignupScreen(startAt: step)));

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.text,
        onRefresh: () => Future.wait([state.loadMyPartner(), state.loadBookings(), state.loadEnquiries(), state.loadKyc().catchError((_) {})]),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
          children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dateLabel(DateTime.now()), style: Txt.small),
                  const SizedBox(height: 2),
                  Text(tr('Hi, {0}', [user.name.split(' ').first]), style: Txt.h2),
                ]),
              ),
              Semantics(
                label: tr('Packages & add-ons'),
                button: true,
                child: IconBtn(
                  icon: Icons.sell_outlined,
                  onTap: () => Navigator.of(context).push(fadeRoute(const PackagesScreen())),
                ),
              ),
              const SizedBox(width: 8),
              IconBtn(
                icon: Icons.notifications_none_rounded,
                badge: context.select<AppState, int>((s) => s.unreadNotifications),
                onTap: () => Navigator.of(context).push(fadeRoute(const NotificationsScreen())),
              ),
            ]),
            const SizedBox(height: 16),
            if (state.loadingMyPartner && state.myVendor == null)
              const ShimmerBox(height: 150, radius: 20)
            else if (state.myVendor == null)
              ErrorRetry(message: tr('Couldn\'t load your profile.'), onRetry: state.loadMyPartner)
            else
              _StatusCard(status: status, missing: v.missing, kyc: state.kyc.status, onFinish: () => edit()).animate().fadeIn(duration: 300.ms),
            if (state.myVendor != null && status != PartnerStatus.draft && state.kyc.status != KycState.approved) ...[
              const SizedBox(height: 10),
              const KycStatusCard(),
            ],
            if (status == PartnerStatus.live || state.myBookings.isNotEmpty) ..._bookings(context, state),
            const SizedBox(height: 16),
            if (state.kyc.status == KycState.approved || status == PartnerStatus.draft) ...[
              const KycStatusCard(),
              const SizedBox(height: 10),
            ],
            Card2(
              onTap: () => Navigator.of(context).push(fadeRoute(VendorDetailScreen(vendor: v))),
              child: Row(children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: v.portfolio.isEmpty && v.cover.isEmpty
                      ? Container(
                          decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(12)),
                          child: Icon(Icons.image_outlined, color: AppColors.muted),
                        )
                      : NetImg(v.cover.isNotEmpty ? v.cover : v.portfolio.first, radius: BorderRadius.circular(12)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(v.name, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(tr('See how clients see you'), style: Txt.small),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ]),
            ),
            const SizedBox(height: 10),
            Card2(
              onTap: () => Navigator.of(context).push(fadeRoute(const PackagesScreen())),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.sell_rounded, size: 20, color: AppColors.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Packages & add-ons'), style: Txt.h3),
                    Text(
                      '${v.isStudio ? tr('{0}/hr · ', [money(v.hourlyRate)]) : '${state.myPackages.length} ${state.myPackages.length == 1 ? 'package' : 'packages'} · '}${state.myAddOns.length} ${state.myAddOns.length == 1 ? 'add-on' : 'add-ons'}',
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ]),
            ),
            const SizedBox(height: 10),
            Card2(
              onTap: onOpenCalendar,
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.schedule_rounded, size: 20, color: AppColors.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Schedule'), style: Txt.h3),
                    Text(
                      v.workDays.isEmpty
                          ? tr('Set your working days')
                          : '${(v.workDays.toList()..sort()).map((d) => tr(_wd[d - 1])).join(', ')} · ${hourLabel(v.openHour)}–${hourLabel(v.closeHour)}',
                      style: Txt.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                if (state.blocks.isNotEmpty) Text(trIn('days', '{0} off', [state.blocks.length]), style: Txt.small),
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  /// Requests to answer first, then the next shoots, then the month's money.
  List<Widget> _bookings(BuildContext context, AppState state) {
    void open(Widget w) => Navigator.of(context).push(fadeRoute(w));
    final requests = state.requests;
    final next = state.confirmed;
    final enquiries = state.enquiries.where((e) => e.status.isActive).toList();
    final fresh = state.newEnquiries;
    return [
      const SizedBox(height: 24),
      SectionTitle(
        fresh > 0 ? tr('Enquiries · {0} new', [fresh]) : tr('Enquiries'),
        action: tr('Inbox'),
        onAction: () => open(const EnquiryInboxScreen()),
      ),
      const SizedBox(height: 10),
      if (!state.enquiriesLoaded && state.enquiriesError != null)
        ErrorRetry(message: state.enquiriesError!, onRetry: state.loadEnquiries)
      else if (!state.enquiriesLoaded)
        const ShimmerBox(height: 72, radius: 14)
      else if (enquiries.isEmpty)
        Text(tr('No open enquiries. Clients who tap "Get quotes" on your profile show up here.'), style: Txt.bodyMuted)
      else
        for (final e in enquiries.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: InboxTile(e)),
      if (requests.isNotEmpty) ...[
        const SizedBox(height: 24),
        SectionTitle(
          tr('New requests'),
          action: requests.length > 3 ? tr('See all {0}', [requests.length]) : null,
          onAction: () => open(const MyBookingsScreen(showBack: true)),
        ),
        const SizedBox(height: 10),
        for (final b in requests.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: BookingCard(b)),
      ],
      const SizedBox(height: 24),
      SectionTitle(tr('Upcoming shoots'), action: tr('All bookings'), onAction: () => open(const MyBookingsScreen(showBack: true, startOnUpcoming: true))),
      const SizedBox(height: 10),
      if (!state.bookingsLoaded && state.bookingsError != null)
        ErrorRetry(message: state.bookingsError!, onRetry: state.loadBookings)
      else if (!state.bookingsLoaded)
        const ShimmerBox(height: 66, radius: 14)
      else if (next.isEmpty)
        Text(tr('Nothing booked yet.'), style: Txt.bodyMuted)
      else
        for (final b in next.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: BookingCard(b)),
      if (state.isVendorOwner) ...[
        const SizedBox(height: 14),
        Card2(
          onTap: () => open(const EarningsScreen()),
          child: Row(children: [
            Icon(Icons.account_balance_wallet_outlined, size: 20, color: AppColors.accent),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('Earnings'), style: Txt.h3)),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ]),
        ),
      ],
    ];
  }
}

/// Where the profile is: draft → pending review → live (or suspended),
/// with the server's checklist of what is still missing.
class _StatusCard extends StatelessWidget {
  final PartnerStatus status;
  final List<String> missing;
  final KycState kyc;
  final VoidCallback onFinish;
  const _StatusCard({required this.status, required this.missing, required this.kyc, required this.onFinish});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String title, String body, Color color) = switch (status) {
      PartnerStatus.draft => (
          Icons.edit_note_rounded,
          tr('Finish your profile'),
          missing.isEmpty ? tr('Everything is in place. Submit it for review.') : tr('A few things left before you can submit.'),
          AppColors.accent,
        ),
      PartnerStatus.pendingKyc => (
          Icons.hourglass_top_rounded,
          tr('In review'),
          switch (kyc) {
            KycState.notSubmitted => tr('Verify your identity to go live. It takes a few minutes.'),
            KycState.rejected => tr('Your verification needs changes. Fix it and submit again to go live.'),
            _ => tr('Our team is checking your verification, usually within 1–2 working days. You\'ll go live once it\'s approved.'),
          },
          AppColors.info,
        ),
      PartnerStatus.live => (
          Icons.check_circle_rounded,
          tr('You\'re live'),
          tr('Clients can find you in search and on the home page.'),
          AppColors.success,
        ),
      PartnerStatus.suspended => (
          Icons.pause_circle_rounded,
          tr('Profile paused'),
          tr('Your profile is hidden from clients. Contact Art Crew support to restore it.'),
          AppColors.danger,
        ),
    };
    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: Txt.h3)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
            child: Text(status.label.toUpperCase(), style: Txt.tiny.copyWith(color: color)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(body, style: Txt.bodyMuted),
        if (status == PartnerStatus.draft) ...[
          for (final m in missing.take(5))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Icons.radio_button_unchecked_rounded, size: 16, color: AppColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(m, style: Txt.small.copyWith(color: AppColors.text))),
              ]),
            ),
          const SizedBox(height: 14),
          GradientButton(label: missing.isEmpty ? tr('Review & submit') : tr('Continue setup'), height: 46, onTap: onFinish),
        ] else if (status == PartnerStatus.suspended) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlineBtn(
              label: tr('Contact support'),
              icon: Icons.support_agent_rounded,
              height: 40,
              onTap: () => Navigator.of(context).push(
                fadeRoute(const RaiseTicketScreen(initialCategory: TicketCategory.account)),
              ),
            ),
          ),
        ] else ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlineBtn(label: tr('Edit profile'), icon: Icons.edit_outlined, height: 40, onTap: onFinish),
          ),
        ],
      ]),
    );
  }
}

