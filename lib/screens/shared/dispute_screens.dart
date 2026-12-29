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
import '../../widgets/auth_widgets.dart';
import '../../widgets/common.dart';
import '../customer/payments_screen.dart';
import 'booking_detail_screen.dart';
import 'raise_ticket_screen.dart';
import 'support_widgets.dart';

/// Raise a dispute on a paid booking (`POST /bookings/{id}/disputes`).
class RaiseDisputeScreen extends StatefulWidget {
  final Booking booking;
  const RaiseDisputeScreen({super.key, required this.booking});

  @override
  State<RaiseDisputeScreen> createState() => _RaiseDisputeScreenState();
}

class _RaiseDisputeScreenState extends State<RaiseDisputeScreen> {
  DisputeCategory _category = DisputeCategory.late;
  final _description = TextEditingController();
  bool _submitting = false;
  bool _windowClosed = false;
  String? _windowClosedMsg;
  Map<String, String> _errors = {};

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final desc = _description.text.trim();
    final errs = <String, String>{};
    if (desc.length < disputeDescriptionMin || desc.length > disputeDescriptionMax) {
      errs['description'] = tr('Write between {0} and {1} characters.', [disputeDescriptionMin, disputeDescriptionMax]);
    }
    if (errs.isNotEmpty) {
      setState(() => _errors = errs);
      return;
    }

    setState(() {
      _submitting = true;
      _errors = {};
      _windowClosed = false;
    });
    final state = context.read<AppState>();
    try {
      final created = await state.createDispute(
        widget.booking.id,
        category: _category,
        description: desc,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(fadeRoute(DisputeDetailScreen(disputeId: created.id)));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'DISPUTE_EXISTS') {
        await state.loadDisputes().catchError((_) {});
        if (!mounted) return;
        final bodyId = (e.body['dispute_id'] ?? (e.body['data'] is Map ? (e.body['data'] as Map)['dispute_id'] : null))?.toString();
        final existing = (bodyId != null && bodyId.isNotEmpty ? state.disputeById(bodyId) : null) ??
            state.openDisputeForBooking(widget.booking.id);
        showToast(context, e.userMessage, icon: Icons.info_outline_rounded);
        if (existing != null) {
          Navigator.of(context).pushReplacement(fadeRoute(DisputeDetailScreen(disputeId: existing.id)));
        } else {
          Navigator.of(context).pushReplacement(fadeRoute(const DisputesScreen()));
        }
        return;
      }
      if (e.code == 'DISPUTE_WINDOW_CLOSED') {
        setState(() {
          _submitting = false;
          _windowClosed = true;
          _windowClosedMsg = e.userMessage;
        });
        return;
      }
      if (e.code == 'VALIDATION_ERROR' && e.errors.isNotEmpty) {
        setState(() {
          _submitting = false;
          _errors = {for (final f in e.errors) f.field: f.message};
        });
        return;
      }
      setState(() => _submitting = false);
      showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final partner = context.watch<AppState>().role == Role.vendor;
    final otherName = partner ? b.clientName : b.partnerName;
    final descLen = _description.text.trim().length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                  const SizedBox(height: 12),
                  Text(tr('Report a problem'), style: Txt.display),
                  const SizedBox(height: 6),
                  Text(
                    tr('Booking {0} · {1}', [b.code, otherName]),
                    style: Txt.bodyMuted,
                  ),
                  const SizedBox(height: 14),
                  Card2(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.shield_outlined, size: 18, color: AppColors.muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tr('Use a dispute when something went wrong with this booking and Art Crew has to review it or decide on a refund. Support may read the booking chat while investigating.'),
                            style: Txt.small.copyWith(height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_windowClosed) ...[
                    const SizedBox(height: 14),
                    Card2(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Dispute window closed'), style: Txt.h3.copyWith(color: AppColors.danger)),
                          const SizedBox(height: 4),
                          Text(
                            _windowClosedMsg ?? tr('You can raise a dispute up to {0} days after the shoot. Contact support instead and our team can still help.', [disputeWindowDays]),
                            style: Txt.small.copyWith(height: 1.4),
                          ),
                          const SizedBox(height: 12),
                          OutlineBtn(
                            label: tr('Contact support'),
                            icon: Icons.support_agent_rounded,
                            height: 44,
                            onTap: () => Navigator.of(context).pushReplacement(
                              fadeRoute(RaiseTicketScreen(initialBookingId: b.id, initialCategory: TicketCategory.booking)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  FieldLabel(tr('What happened?')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in DisputeCategory.values)
                        ChoiceChip(
                          label: Text(c.label),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                          labelStyle: Txt.small.copyWith(
                            color: _category == c ? AppColors.bg : AppColors.text,
                            fontWeight: _category == c ? FontWeight.w600 : FontWeight.w500,
                          ),
                          selectedColor: AppColors.text,
                          backgroundColor: AppColors.surface,
                          side: BorderSide(color: _category == c ? AppColors.text : AppColors.border),
                          showCheckmark: false,
                        ),
                    ],
                  ),
                  FieldLabel(tr('Details')),
                  Text(
                    tr('Tell us what happened, when, and what outcome you expect (for example, a partial refund).'),
                    style: Txt.small.copyWith(height: 1.35),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _description,
                    style: Txt.body,
                    minLines: 5,
                    maxLines: 10,
                    maxLength: disputeDescriptionMax,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() => _errors.remove('description')),
                    decoration: InputDecoration(
                      hintText: tr('The photographer arrived 2 hours late and we missed the ceremony…'),
                      counterText: '',
                      errorText: _errors['description'],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(tr('At least {0} characters', [disputeDescriptionMin]), style: Txt.tiny),
                      const Spacer(),
                      Text('$descLen / $disputeDescriptionMax', style: Txt.tiny),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
              child: GradientButton(
                label: tr('Submit dispute'),
                height: 52,
                loading: _submitting,
                onTap: _submitting ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// My disputes (`GET /disputes`), newest first.
class DisputesScreen extends StatefulWidget {
  const DisputesScreen({super.key});

  @override
  State<DisputesScreen> createState() => _DisputesScreenState();
}

class _DisputesScreenState extends State<DisputesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    try {
      await context.read<AppState>().loadDisputes();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final list = state.disputes;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _reload,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 && state.disputesHasMore && !state.disputesLoading) {
                state.loadDisputes(more: true).catchError((_) {});
              }
              return false;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                const SizedBox(height: 12),
                Text(tr('Booking disputes'), style: Txt.display),
                const SizedBox(height: 4),
                Text(tr('Problems reported on your bookings and their resolution.'), style: Txt.small),
                const SizedBox(height: 18),
                if (!state.disputesLoaded && state.disputesError != null)
                  ErrorRetry(message: state.disputesError!, onRetry: _reload)
                else if (!state.disputesLoaded)
                  for (var i = 0; i < 3; i++)
                    const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 112, radius: 14))
                else if (list.isEmpty)
                  EmptyState(
                    icon: Icons.flag_outlined,
                    title: tr('No disputes yet'),
                    subtitle: tr('Disputes on paid bookings appear here. To report a booking issue, open the booking and tap "Report a problem".'),
                  )
                else ...[
                  for (final (i, d) in list.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _DisputeCard(
                        dispute: d,
                        onTap: () => Navigator.of(context).push(fadeRoute(DisputeDetailScreen(disputeId: d.id))),
                      ),
                    ).animate().fadeIn(duration: 240.ms, delay: (i.clamp(0, 8) * 28).ms),
                  if (state.disputesLoading && state.disputesLoaded)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted))),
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

class _DisputeCard extends StatelessWidget {
  final BookingDispute dispute;
  final VoidCallback onTap;
  const _DisputeCard({required this.dispute, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = dispute;
    return Semantics(
      button: true,
      label: '${d.code}, ${d.category.label}, ${d.status.label}',
      child: Card2(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      d.code,
                      if (d.booking != null) d.booking!.code,
                      d.raisedByMe ? tr('Raised by you') : tr('Against your booking'),
                    ].join(' · '),
                    style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                DisputeStatusPill(d.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(d.category.label, style: Txt.h3),
            const SizedBox(height: 4),
            Text(d.description, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.status == DisputeStatus.resolved && d.refundAmount > 0
                        ? tr('{0} · {1} refund', [d.status.label, money(d.refundAmount)])
                        : d.status.label,
                    style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(timeAgo(d.activityAt), style: Txt.tiny),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Dispute detail (`GET /disputes/{id}`). Refreshes in place on push notifications.
class DisputeDetailScreen extends StatefulWidget {
  final String disputeId;
  const DisputeDetailScreen({super.key, required this.disputeId});

  @override
  State<DisputeDetailScreen> createState() => _DisputeDetailScreenState();
}

class _DisputeDetailScreenState extends State<DisputeDetailScreen> {
  late final AppState _state = context.read<AppState>();
  String? _error;

  @override
  void initState() {
    super.initState();
    _state.disputeOpened(widget.disputeId);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _state.disputeClosed(widget.disputeId);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await _state.loadDispute(widget.disputeId);
      if (mounted) setState(() => _error = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final d = state.disputeById(widget.disputeId);

    if (d == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(children: [
            const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(8, 4, 0, 0), child: BackBtn())),
            Expanded(
              child: Center(
                child: _error == null
                    ? CircularProgressIndicator(strokeWidth: 2, color: AppColors.text)
                    : ErrorRetry(message: _error!, onRetry: _load),
              ),
            ),
          ]),
        ),
      );
    }

    final partner = state.role == Role.vendor;
    final b = d.booking;
    final showOutcome = d.status == DisputeStatus.resolved || d.status == DisputeStatus.rejected;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Row(
                children: [
                  const BackBtn(),
                  const SizedBox(width: 4),
                  Expanded(child: Text(tr('Dispute {0}', [d.code]), style: Txt.h3)),
                  DisputeStatusPill(d.status),
                ],
              ),
              const SizedBox(height: 16),
              Text(d.category.label, style: Txt.display),
              const SizedBox(height: 6),
              Text(d.status.label, style: Txt.bodyMuted),
              if (showOutcome) ...[
                const SizedBox(height: 18),
                Card2(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.status == DisputeStatus.resolved ? tr('Resolution') : tr('Outcome'),
                        style: Txt.h3,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        d.resolution ?? (d.status == DisputeStatus.resolved ? tr('Dispute resolved by Art Crew.') : tr('Closed without action.')),
                        style: Txt.body.copyWith(height: 1.45),
                      ),
                      if (d.status == DisputeStatus.resolved && d.refundAmount > 0) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.check_circle_outline_rounded, size: 18, color: AppColors.success),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tr('Refund approved: {0}', [money(d.refundAmount)]),
                                  style: Txt.body.copyWith(color: AppColors.success, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!partner) ...[
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(fadeRoute(const ClientPaymentsScreen(initialTab: 2))),
                            style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                            child: Text(tr('View in payments & refunds'), style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Card2(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('What was reported'), style: Txt.h3),
                    const SizedBox(height: 8),
                    Text(d.description, style: Txt.body.copyWith(height: 1.45)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Card2(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoRow(tr('Raised by'), d.raisedByMe ? tr('You') : (d.raisedByRole == 'partner' ? tr('Partner') : tr('Client'))),
                    _InfoRow(tr('Submitted'), '${dateLabel(d.createdAt)} · ${timeLabel(d.createdAt)}'),
                    if (d.closedAt != null) _InfoRow(tr('Closed'), '${dateLabel(d.closedAt!)} · ${timeLabel(d.closedAt!)}'),
                    if (b != null) ...[
                      _InfoRow(tr('Booking'), b.code, onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: b.id)))),
                      if (b.dates.isNotEmpty) _InfoRow(b.dates.length > 1 ? tr('Shoot dates') : tr('Shoot date'), b.dates.map(dateLabel).join(', ')),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Card2(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.shield_outlined, size: 18, color: AppColors.muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tr('Support may read the booking chat while investigating. Both sides see the final resolution.'),
                            style: Txt.small.copyWith(height: 1.4),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    OutlineBtn(
                      label: tr('Contact support'),
                      icon: Icons.support_agent_rounded,
                      height: 44,
                      onTap: () => Navigator.of(context).push(
                        fadeRoute(RaiseTicketScreen(initialBookingId: b?.id, initialCategory: TicketCategory.booking)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  const _InfoRow(this.label, this.value, {this.onTap});

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: Txt.small),
          const Spacer(),
          Text(value, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
          ],
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: row);
  }
}
