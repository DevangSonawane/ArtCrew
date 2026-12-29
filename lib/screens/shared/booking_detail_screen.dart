import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../customer/booking_success_screen.dart';
import '../customer/payments_screen.dart';
import '../galleries/delivery_section.dart';
import 'booking_sheets.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'dispute_screens.dart';
import 'invoice.dart';
import 'pay_booking.dart';
import 'raise_ticket_screen.dart';

/// One booking, for the client or the partner. Buttons come from the server's
/// `actions`, so the rules live in one place.
class BookingDetailScreen extends StatefulWidget {
  final String bookingId;
  const BookingDetailScreen({super.key, required this.bookingId});

  @override
  State<BookingDetailScreen> createState() => _BookingDetailScreenState();
}

class _BookingDetailScreenState extends State<BookingDetailScreen> {
  String? _error;

  /// The action in progress, so only its button spins.
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await context.read<AppState>().refreshBooking(widget.bookingId);
      if (mounted) setState(() => _error = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _run(String name, Future<void> Function() action, {String? done}) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    await runAction(context, action, done: done);
    // Fetch the full detail (payments, refunds), and on failure the true status.
    if (mounted) await _load();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _pay(Booking b) async {
    if (_busy != null) return;
    setState(() => _busy = 'pay');
    final r = await payForBooking(context, b);
    if (!mounted) return;
    setState(() => _busy = null);
    if (r is PaySettled && r.booking.status == BookingStatus.pending) {
      unawaited(Navigator.of(context).pushReplacement(fadeRoute(BookingSuccessScreen(booking: r.booking))));
    }
  }

  Future<void> _cancel(Booking b, bool partner) async {
    final state = context.read<AppState>();
    final held = b.status == BookingStatus.held;
    final refund = b.cancelPreview;
    final reason = await askReason(
      context,
      title: held ? tr('Release this time?') : tr('Cancel this booking?'),
      body: held
          ? tr('Nothing has been paid. Others will be able to book it.')
          : partner
              ? tr('{0} gets the full {1} advance back.', [b.clientName, money(b.advance)])
              : refund == null
                  ? tr('Your refund depends on how close the shoot is.')
                  : refund.amount == 0
                      ? tr('It\'s too close to the shoot, so the {0} advance isn\'t refunded.', [money(b.advance)])
                      : tr('You\'ll get {0} back ({1}% of the advance).', [money(refund.amount), refund.percent]),
      confirm: held ? tr('Release time') : tr('Cancel booking'),
      withReason: !held,
    );
    if (reason == null || !mounted) return;
    await _run('cancel', () => state.cancelBooking(b, reason: reason.isEmpty ? null : reason), done: held ? tr('Time released') : tr('Booking cancelled'));
  }

  Future<void> _decline(Booking b) async {
    final state = context.read<AppState>();
    final reason = await askReason(
      context,
      title: tr('Decline this request?'),
      body: tr('{0} gets the full {1} advance back.', [b.clientName, money(b.advance)]),
      confirm: tr('Decline'),
    );
    if (reason == null || !mounted) return;
    await _run('decline', () => state.declineBooking(b, reason: reason.isEmpty ? null : reason), done: tr('Declined. The client will be refunded.'));
  }

  Future<void> _sheet(Future<bool?> sheet, String done) async {
    final ok = await sheet;
    if (ok != true || !mounted) return;
    showToast(context, done);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final b = state.bookingById(widget.bookingId);
    if (b == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(children: [
            const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn())),
            Expanded(
              child: Center(
                child: _error == null ? CircularProgressIndicator(strokeWidth: 2, color: AppColors.text) : ErrorRetry(message: _error!, onRetry: _load),
              ),
            ),
          ]),
        ),
      );
    }

    final partner = state.role == Role.vendor;
    final name = partner ? b.clientName : b.partnerName;
    final a = b.actions;
    final note = _note(b, partner);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
              child: Row(
                children: [
                  const BackBtn(),
                  const SizedBox(width: 4),
                  Expanded(child: Text(tr('Booking {0}', [b.code]), style: Txt.h3)),
                  StatusChip(b.status),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    Row(
                      children: [
                        Avatar(url: partner ? b.clientAvatar : b.partnerAvatar, name: name, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: Txt.h2),
                              Text(
                                [if (b.shootType.isNotEmpty) tr(b.shootType), partner ? tr('Client') : b.partnerType.label].join(' · '),
                                style: Txt.small,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ).animate().fadeIn(duration: 300.ms),
                    if (b.status == BookingStatus.held && b.holdExpiresAt != null) ...[
                      const SizedBox(height: 14),
                      HoldCountdown(b.holdExpiresAt!, onDone: _load),
                    ] else if (note != null) ...[
                      const SizedBox(height: 14),
                      Text(note, style: Txt.bodyMuted),
                    ],
                    const SizedBox(height: 18),
                    _Section(
                      rows: [
                        (b.dates.length > 1 ? tr('Dates') : tr('Date'), b.dates.map(dateLabel).join(', ')),
                        (b.packageName != null ? tr('Package') : tr('Time'), b.isHourly ? tr('{0} · {1} hr{2}', [b.slotLabel, b.hours, b.hours == 1 ? '' : 's']) : b.slotLabel),
                        if (b.location.isNotEmpty) (tr('Location'), b.location),
                        if (b.notes.isNotEmpty) (tr('Notes'), b.notes),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _Section(
                      title: tr('Payment'),
                      rows: [
                        for (final i in b.items)
                          if (i.amount > 0) (i.label, money(i.amount)),
                        (tr('Total'), money(b.total)),
                        (b.paidAt == null ? tr('Advance') : (partner ? tr('Advance received') : tr('Advance paid')), money(b.advance)),
                        if (b.isActive || b.status == BookingStatus.completed)
                          (partner ? tr('Client pays you directly') : tr('Pay partner directly'), money(b.balance)),
                        for (final p in b.payments)
                          if (p.isRefund)
                            (
                              tr('Refund'),
                              '${money(p.amount)} · ${switch (p.status) {
                                'processed' => tr('refund sent'),
                                'failed' => tr('delayed, our team is on it'),
                                _ => tr('on its way'),
                              }}',
                            ),
                        if (b.refundAmount > 0 && !b.payments.any((p) => p.isRefund)) (tr('Refund'), money(b.refundAmount)),
                      ],
                    ),
                    if (partner && b.earnings != null && b.status != BookingStatus.cancelled) ...[
                      const SizedBox(height: 16),
                      _Section(
                        title: tr('Your earnings'),
                        rows: [
                          (tr('Art Crew fee ({0}%)', [b.earnings!.commissionPercent]), money(b.earnings!.commission)),
                          (tr('Paid out by Art Crew'), money(b.earnings!.payoutFromPlatform)),
                          (tr('Collect from client'), money(b.earnings!.balanceToCollect)),
                        ],
                      ),
                    ],
                    if (b.status == BookingStatus.confirmed || b.status == BookingStatus.completed) ...[
                      const SizedBox(height: 16),
                      DeliverySection(booking: b, partner: partner),
                    ],
                    const SizedBox(height: 18),
                    // Chat opens once the advance is paid and stays readable after a cancellation.
                    if (b.paidAt != null || const [BookingStatus.pending, BookingStatus.confirmed, BookingStatus.completed].contains(b.status))
                      _LinkRow(
                        Icons.chat_bubble_outline_rounded,
                        tr('Chat with {0}', [partner ? b.clientName : b.partnerName]),
                        busy: _busy == 'chat',
                        badge: state.threadForBooking(b.id)?.unread ?? 0,
                        onTap: () async {
                          if (_busy != null) return;
                          setState(() => _busy = 'chat');
                          await openBookingChat(context, b.id);
                          if (mounted) setState(() => _busy = null);
                        },
                      ),
                    if ((b.status == BookingStatus.pending || b.status == BookingStatus.confirmed) && state.callsAvailable)
                      _LinkRow(
                        Icons.call_outlined,
                        tr('Call {0}', [partner ? b.clientName : b.partnerName]),
                        onTap: () => startBookingCall(
                          context,
                          bookingId: b.id,
                          name: name,
                          avatar: partner ? b.clientAvatar : b.partnerAvatar,
                          onSuggestChat: () => openBookingChat(context, b.id),
                        ),
                      ),
                    if (a.reschedule)
                      _LinkRow(Icons.event_repeat_rounded, tr('Move to another date'), onTap: () => _sheet(showRescheduleSheet(context, b), tr('Booking moved'))),
                    if (a.invoice)
                      _LinkRow(Icons.receipt_long_outlined, tr('Invoice'), busy: _busy == 'invoice', onTap: () async {
                        if (_busy != null) return;
                        setState(() => _busy = 'invoice');
                        await openInvoice(context, b);
                        if (mounted) setState(() => _busy = null);
                      }),
                    if (!partner && b.paidAt != null)
                      _LinkRow(
                        Icons.payments_outlined,
                        tr('Payments & receipts'),
                        onTap: () => Navigator.of(context).push(fadeRoute(const ClientPaymentsScreen())),
                      ),
                    _LinkRow(
                      Icons.help_outline_rounded,
                      tr('Help & support'),
                      onTap: () => Navigator.of(context).push(
                        fadeRoute(RaiseTicketScreen(initialBookingId: b.id, initialCategory: TicketCategory.booking)),
                      ),
                    ),
                    if (_canAccessDispute(state, b, partner)) ...[
                      if (state.openDisputeForBooking(b.id) case final existing?)
                        _LinkRow(
                          Icons.flag_outlined,
                          tr('View dispute ({0})', [existing.code]),
                          onTap: () => Navigator.of(context).push(fadeRoute(DisputeDetailScreen(disputeId: existing.id))),
                        )
                      else if (_withinDisputeWindow(b))
                        _LinkRow(
                          Icons.flag_outlined,
                          tr('Report a problem'),
                          onTap: () => Navigator.of(context).push(fadeRoute(RaiseDisputeScreen(booking: b))),
                        ),
                    ],
                    if (a.cancel)
                      _LinkRow(
                        Icons.close_rounded,
                        b.status == BookingStatus.held ? tr('Release this time') : tr('Cancel booking'),
                        color: AppColors.danger,
                        busy: _busy == 'cancel',
                        onTap: () => _cancel(b, partner),
                      ),
                  ],
                ),
              ),
            ),
            if (a.pay || a.accept || a.decline || a.complete || a.review)
              Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    if (a.decline) ...[
                      Expanded(child: OutlineBtn(label: tr('Decline'), height: 50, onTap: _busy != null ? null : () => _decline(b))),
                      const SizedBox(width: 10),
                    ],
                    if (a.accept)
                      Expanded(
                        child: GradientButton(
                          label: tr('Accept'),
                          loading: _busy == 'accept',
                          onTap: () => _run('accept', () => state.acceptBooking(b), done: tr('Accepted. It\'s on your calendar.')),
                        ),
                      ),
                    if (a.complete)
                      Expanded(
                        child: GradientButton(
                          label: tr('Mark shoot as done'),
                          loading: _busy == 'complete',
                          onTap: () => _run('complete', () => state.completeBooking(b), done: tr('Marked as done')),
                        ),
                      ),
                    if (a.pay)
                      Expanded(
                        child: GradientButton(
                          label: tr('Pay {0}', [money(b.advance)]),
                          icon: Icons.lock_rounded,
                          loading: _busy == 'pay',
                          onTap: () => _pay(b),
                        ),
                      ),
                    if (a.review)
                      Expanded(
                        child: GradientButton(label: tr('Leave a review'), onTap: () => _sheet(showReviewSheet(context, b), tr('Thanks for your review'))),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One line on where the booking stands.
  String? _note(Booking b, bool partner) {
    final by = b.respondBy == null ? tr('within 24 hours') : tr('by {0}, {1}', [timeLabel(b.respondBy!), relativeDay(b.respondBy!).toLowerCase()]);
    switch (b.status) {
      case BookingStatus.pending:
        return partner ? tr('Answer {0}, or the client is refunded automatically.', [by]) : tr('{0} will answer {1}. If they can\'t, you get a full refund.', [b.partnerName, by]);
      case BookingStatus.completed:
        return b.reviewed && !partner ? tr('You reviewed this shoot. Thank you.') : null;
      case BookingStatus.cancelled:
        final who = switch (b.cancelledBy) {
          'client' => partner ? tr('Cancelled by the client') : tr('You cancelled this booking'),
          // The server says the same for a declined request and a later cancellation.
          'partner' => partner ? tr('You couldn\'t take this booking') : tr('{0} couldn\'t take this booking', [b.partnerName]),
          'system' => tr('Cancelled automatically'),
          'admin' => tr('Cancelled by Art Crew'),
          _ => tr('Cancelled'),
        };
        return b.cancelReason == null ? '$who.' : '$who: ${b.cancelReason}';
      case BookingStatus.expired:
        return tr('This hold ran out before it was paid. Nothing was charged.');
      case BookingStatus.held || BookingStatus.confirmed:
        return null;
    }
  }

  bool _canAccessDispute(AppState state, Booking b, bool partner) {
    if (state.isStaff) return false;
    if (partner && !state.isVendorOwner) return false;
    return b.paidAt != null || const [BookingStatus.pending, BookingStatus.confirmed, BookingStatus.completed].contains(b.status);
  }

  bool _withinDisputeWindow(Booking b) {
    final last = b.dates.isNotEmpty
        ? b.dates.reduce((a, c) => a.isAfter(c) ? a : c)
        : b.createdAt;
    final cutoff = DateTime(last.year, last.month, last.day, 23, 59, 59).add(const Duration(days: disputeWindowDays));
    return !DateTime.now().isAfter(cutoff);
  }
}

/// "9:41 left to pay". Calls [onDone] once when the hold runs out.
class HoldCountdown extends StatefulWidget {
  final DateTime until;
  final VoidCallback onDone;
  const HoldCountdown(this.until, {super.key, required this.onDone});

  @override
  State<HoldCountdown> createState() => _HoldCountdownState();
}

class _HoldCountdownState extends State<HoldCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (_left > Duration.zero) _timer = Timer.periodic(const Duration(seconds: 1), _tick);
  }

  Duration get _left => widget.until.difference(DateTime.now());

  void _tick(Timer t) {
    if (_left <= Duration.zero) {
      t.cancel();
      widget.onDone();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    return Text(
      left <= Duration.zero
          ? tr('This hold has run out.')
          : tr('Held for you. {0}:{1} left to pay.', [left.inMinutes, (left.inSeconds % 60).toString().padLeft(2, '0')]),
      style: Txt.bodyMuted,
    );
  }
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final bool busy;
  final int badge;
  final VoidCallback onTap;
  const _LinkRow(this.icon, this.label, {this.color, this.busy = false, this.badge = 0, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Row(children: [
              Icon(icon, size: 19, color: color ?? AppColors.text),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: Txt.body.copyWith(color: color, fontWeight: FontWeight.w500))),
              if (badge > 0 && !busy)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.text, borderRadius: BorderRadius.circular(10)),
                  child: Text('$badge', style: Txt.tiny.copyWith(color: AppColors.bg, fontWeight: FontWeight.w700)),
                ),
              if (busy) SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted)),
            ]),
          ),
        ),
      );
}

/// A quiet key/value list inside one card.
class _Section extends StatelessWidget {
  final String? title;
  final List<(String, String)> rows;
  const _Section({this.title, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(title!, style: Txt.h3),
          const SizedBox(height: 8),
        ],
        Card2(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, color: AppColors.border),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: Text(rows[i].$1, style: Txt.small)),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: Text(
                          rows[i].$2,
                          textAlign: TextAlign.right,
                          style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
