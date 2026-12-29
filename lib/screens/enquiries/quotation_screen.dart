import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/enquiries.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../customer/booking_success_screen.dart';
import '../shared/account_screens.dart';
import '../shared/booking_detail_screen.dart';
import '../shared/booking_sheets.dart';
import '../shared/pay_booking.dart';
import 'enquiry_widgets.dart';
import 'quotation_editor_screen.dart';

/// One quotation (GET /quotations/{id}).
///
/// Clients accept (→ hold → pay → confirmed) or decline with a reason.
/// Partners revise, renew or withdraw it.
class QuotationScreen extends StatefulWidget {
  final String quotationId;
  const QuotationScreen({super.key, required this.quotationId});

  @override
  State<QuotationScreen> createState() => _QuotationScreenState();
}

class _QuotationScreenState extends State<QuotationScreen> {
  Quotation? _q;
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
      final q = await context.read<AppState>().quotation(widget.quotationId);
      if (mounted) {
        setState(() {
          _q = q;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _run(String name, Future<void> Function() action, {String? done}) async {
    if (_busy != null) return;
    setState(() => _busy = name);
    await runAction(context, action, done: done);
    if (mounted) await _load();
    if (mounted) setState(() => _busy = null);
  }

  // ── client ──

  Future<void> _reject(Quotation q) async {
    final state = context.read<AppState>();
    final reason = await askReason(
      context,
      title: tr('Decline or ask for changes'),
      body: tr('{0} sees your message and can send a better quotation.', [q.partner?.name ?? tr('The partner')]),
      hint: tr('e.g. Over our budget, can you do it for ₹75,000?'),
      confirm: tr('Send'),
      requireReason: true,
      maxLength: 500,
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    await _run('reject', () => state.rejectQuotation(q, reason), done: tr('Sent. We\'ll let you know if they reply.'));
  }

  Future<void> _accept(Quotation q) async {
    if (_busy != null) return;
    final state = context.read<AppState>();
    setState(() => _busy = 'accept');
    try {
      final a = await state.acceptQuotation(q);
      if (!mounted) return;
      setState(() => _q = a.quotation.id.isEmpty ? q : a.quotation);
      await _pay(a.booking);
    } on ApiException catch (e) {
      if (!mounted) return;
      _acceptRefused(e);
      await _load();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Pays the held booking with the instant-booking payment code.
  Future<void> _pay(Booking b) async {
    final state = context.read<AppState>();
    final r = await payForBooking(context, b);
    if (!mounted) return;
    unawaited(state.loadEnquiries());
    if (r is PaySettled && (r.booking.status == BookingStatus.confirmed || r.booking.status == BookingStatus.pending)) {
      await Navigator.of(context).pushReplacement(fadeRoute(BookingSuccessScreen(booking: r.booking)));
    } else {
      await _load();
    }
  }

  void _acceptRefused(ApiException e) {
    final msg = switch (e.code) {
      'QUOTATION_EXPIRED' => tr('This quote has expired. Ask the partner to renew it.'),
      'INVALID_STATUS' => tr('This quotation changed. Here\'s the latest.'),
      'NOT_AVAILABLE' || 'SLOT_TAKEN' => tr('The partner is no longer free on these dates.'),
      'VALIDATION_ERROR' => tr('The quoted date has passed. Ask the partner for new dates.'),
      'PAYMENTS_DISABLED' => tr('Payments are unavailable right now. Please try again later.'),
      'PHONE_NOT_VERIFIED' => tr('Add and verify your phone number to book.'),
      _ => e.userMessage,
    };
    showToast(context, msg, icon: Icons.info_outline_rounded);
    if (e.code == 'PHONE_NOT_VERIFIED') Navigator.of(context).push(fadeRoute(const ChangePhoneScreen()));
  }

  // ── partner ──

  Future<void> _edit(Quotation q) async {
    final state = context.read<AppState>();
    final saved = await Navigator.of(context).push<Quotation>(
      fadeRoute(QuotationEditorScreen(enquiry: state.enquiryById(q.enquiryId), quotation: q)),
    );
    if (saved != null && mounted) await _load();
  }

  Future<void> _withdraw(Quotation q) async {
    final state = context.read<AppState>();
    final ok = await askReason(
      context,
      title: tr('Withdraw this quotation?'),
      body: tr('The client can no longer accept it. The enquiry goes back to open, so you can send a new one.'),
      confirm: tr('Withdraw'),
      withReason: false,
    );
    if (ok == null || !mounted) return;
    await _run('withdraw', () => state.withdrawQuotation(q), done: tr('Quotation withdrawn'));
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    if (q == null) return LoadingScaffold(title: tr('Quotation'), error: _error, onRetry: _load);
    final state = context.watch<AppState>();
    final partner = state.role == Role.vendor;
    final prev = q.previous;
    final booking = q.booking == null ? null : (state.bookingById(q.booking!.id) ?? q.booking!);
    final heldHere = booking != null && booking.status == BookingStatus.held && state.orderFor(booking) != null;
    final who = partner ? q.client?.name ?? tr('Client') : q.partner?.name ?? tr('Partner');

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          ScreenHeader(q.code.isEmpty ? tr('Quotation') : tr('Quotation {0}', [q.code]), trailing: QuoteStatusPill(q.status)),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.text,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  Row(children: [
                    Avatar(url: partner ? q.client?.avatar : q.partner?.avatar, name: who, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(who, style: Txt.h2, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          if (!partner && (q.partner?.verified ?? false)) ...[
                            const SizedBox(width: 4),
                            Icon(Icons.verified_rounded, size: 16, color: AppColors.info),
                          ],
                        ]),
                        Text(
                          partner
                              ? [if (q.shootType.isNotEmpty) tr(q.shootType), if (q.enquiryCode.isNotEmpty) tr('Enquiry {0}', [q.enquiryCode])].join(' · ')
                              : [
                                  if (q.partner != null) q.partner!.type.label,
                                  if ((q.partner?.reviewCount ?? 0) > 0) '★ ${q.partner!.rating.toStringAsFixed(1)} (${q.partner!.reviewCount})',
                                ].join(' · '),
                          style: Txt.small,
                        ),
                      ]),
                    ),
                  ]).animate().fadeIn(duration: 300.ms),
                  if (q.title.isNotEmpty) ...[const SizedBox(height: 18), Text(q.title, style: Txt.h1)],
                  if (prev != null && prev.total != q.total) ...[
                    const SizedBox(height: 10),
                    _Banner(
                      icon: prev.total > q.total ? Icons.trending_down_rounded : Icons.trending_up_rounded,
                      color: prev.total > q.total ? AppColors.success : AppColors.secondary,
                      text: prev.total > q.total
                          ? tr('Price dropped from {0} to {1}', [money(prev.total), money(q.total)])
                          : tr('Price changed from {0} to {1}', [money(prev.total), money(q.total)]),
                    ),
                  ] else if (q.revision > 1) ...[
                    const SizedBox(height: 10),
                    _Banner(icon: Icons.edit_note_rounded, color: AppColors.info, text: tr('Updated quotation (version {0})', [q.revision])),
                  ],
                  ..._statusNote(q, partner, booking),
                  if (!partner && booking != null && booking.status == BookingStatus.held && booking.holdExpiresAt != null) ...[
                    const SizedBox(height: 6),
                    HoldCountdown(booking.holdExpiresAt!, onDone: _load),
                  ],
                  const SizedBox(height: 18),
                  _ItemsCard(q),
                  const SizedBox(height: 16),
                  KvSection(rows: [
                    (q.dates.length > 1 ? tr('Dates') : tr('Date'), q.dates.isEmpty ? '—' : q.dates.map(dateLabel).join(', ')),
                    if (q.isHourly) (tr('Time'), '${hourLabel(q.startHour!)} – ${hourLabel(q.endHour ?? q.startHour! + q.hours!)}'),
                    if (q.location.isNotEmpty) (tr('Location'), q.location),
                    if (q.validUntil != null) (tr('Valid till'), dateLabel(q.validUntil!)),
                  ]),
                  if (q.terms.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(tr('Terms'), style: Txt.h3),
                    const SizedBox(height: 8),
                    Card2(child: Text(q.terms, style: Txt.body.copyWith(height: 1.5))),
                  ],
                  if (q.revisions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _Revisions(q),
                  ],
                  const SizedBox(height: 10),
                  if (booking != null)
                    ActionRow(
                      Icons.event_available_rounded,
                      tr('Booking {0}', [booking.code]),
                      onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: booking.id))),
                    ),
                  ActionRow(Icons.picture_as_pdf_outlined, tr('Download PDF'), busy: _busy == 'pdf', onTap: () async {
                    if (_busy != null) return;
                    setState(() => _busy = 'pdf');
                    await openQuotationPdf(context, q);
                    if (mounted) setState(() => _busy = null);
                  }),
                  if (partner && q.status == QuotationStatus.sent)
                    ActionRow(Icons.undo_rounded, tr('Withdraw quotation'), color: AppColors.danger, busy: _busy == 'withdraw', onTap: () => _withdraw(q)),
                ],
              ),
            ),
          ),
          if (!partner && q.canAccept)
            BottomBar(children: [
              OutlineBtn(label: tr('Decline'), height: 50, onTap: _busy != null ? null : () => _reject(q)),
              GradientButton(
                label: tr('Book · {0}', [money(q.advance)]),
                icon: Icons.lock_rounded,
                loading: _busy == 'accept',
                onTap: () => _accept(q),
              ),
            ])
          else if (!partner && heldHere)
            BottomBar(children: [
              GradientButton(
                label: tr('Pay {0}', [money(booking.advance)]),
                icon: Icons.lock_rounded,
                loading: _busy == 'pay',
                onTap: () async {
                  if (_busy != null) return;
                  setState(() => _busy = 'pay');
                  await _pay(booking);
                  if (mounted) setState(() => _busy = null);
                },
              ),
            ])
          else if (partner && (q.status == QuotationStatus.sent || q.status == QuotationStatus.expired))
            BottomBar(children: [
              GradientButton(
                label: q.status == QuotationStatus.expired ? tr('Renew quotation') : tr('Revise quotation'),
                icon: Icons.edit_rounded,
                onTap: _busy != null ? null : () => _edit(q),
              ),
            ]),
        ]),
      ),
    );
  }

  List<Widget> _statusNote(Quotation q, bool partner, Booking? booking) {
    final name = partner ? q.client?.name ?? tr('The client') : q.partner?.name ?? tr('The partner');
    final text = switch (q.status) {
      QuotationStatus.sent when q.canAccept || partner => partner
          ? tr('Waiting for {0} to reply.', [name])
          : tr('Pay {0} now to book. You pay the {1} balance to {2} directly. Your booking is confirmed straight away.', [money(q.advance), money(q.balance), name]),
      QuotationStatus.sent => null,
      QuotationStatus.accepted => switch (booking?.status) {
          BookingStatus.held => partner ? tr('{0} accepted and is paying the advance.', [name]) : tr('Your dates are held. Pay the advance to confirm.'),
          BookingStatus.confirmed || BookingStatus.completed => partner ? tr('Accepted and paid. It\'s on your calendar.') : tr('Accepted and paid. You\'re booked.'),
          BookingStatus.cancelled => tr('Accepted, then the booking was cancelled.'),
          _ => partner ? tr('{0} accepted this quotation.', [name]) : tr('You accepted this quotation.'),
        },
      QuotationStatus.rejected => q.rejectReason == null
          ? (partner ? tr('{0} declined this quotation.', [name]) : tr('You declined this quotation.'))
          : (partner ? tr('{0} said: "{1}"', [name, q.rejectReason]) : tr('You said: "{0}"', [q.rejectReason])),
      QuotationStatus.withdrawn => partner ? tr('You withdrew this quotation.') : tr('{0} withdrew this quotation.', [name]),
      QuotationStatus.expired => partner
          ? tr('This quotation expired. Renew it with a new "valid till" date.')
          : tr('This quote has expired. Ask {0} to renew it.', [name]),
    };
    if (text == null) return const [];
    return [const SizedBox(height: 14), Text(text, style: Txt.bodyMuted)];
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Banner({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600))),
        ]),
      );
}

class _ItemsCard extends StatelessWidget {
  final Quotation q;
  const _ItemsCard(this.q);

  @override
  Widget build(BuildContext context) {
    Widget line(String k, String v, {bool strong = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(k, style: strong ? Txt.h3 : Txt.small)),
            Text(v, style: (strong ? Txt.h2 : Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500)).copyWith(color: color)),
          ]),
        );

    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, it) in q.items.indexed) ...[
          if (i > 0) Divider(height: 18, color: AppColors.border),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                if (it.description != null) Text(it.description!, style: Txt.small),
                if (it.quantity > 1) Text('${it.quantity} × ${money(it.unitPrice)}', style: Txt.small),
              ]),
            ),
            const SizedBox(width: 12),
            Text(money(it.amount), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
          ]),
        ],
        Divider(height: 24, color: AppColors.border),
        if (q.discount > 0) ...[
          line(tr('Subtotal'), money(q.subtotal)),
          line(tr('Discount'), '− ${money(q.discount)}', color: AppColors.success),
        ],
        line(tr('Total'), money(q.total), strong: true),
        const SizedBox(height: 6),
        line(tr('Advance ({0}%) · on Art Crew', [q.advancePercent]), money(q.advance)),
        line(tr('Balance · paid to the partner'), money(q.balance)),
      ]),
    );
  }
}

class _Revisions extends StatelessWidget {
  final Quotation q;
  const _Revisions(this.q);

  @override
  Widget build(BuildContext context) {
    final list = [...q.revisions]..sort((a, b) => b.revision.compareTo(a.revision));
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Card2(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          iconColor: AppColors.muted,
          collapsedIconColor: AppColors.muted,
          title: Text(tr('Earlier versions ({0})', [list.length]), style: Txt.h3),
          children: [
            for (final r in list)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Version {0}', [r.revision]), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                      Text(
                        [
                          if (r.discount > 0) tr('{0} off', [money(r.discount)]),
                          if (r.replacedAt != null) tr('replaced {0}', [relativeDay(r.replacedAt!).toLowerCase()]),
                        ].join(' · '),
                        style: Txt.small,
                      ),
                    ]),
                  ),
                  Text(money(r.total), style: Txt.body.copyWith(decoration: TextDecoration.lineThrough, color: AppColors.muted)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
