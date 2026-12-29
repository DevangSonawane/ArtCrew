import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/payouts.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';
import 'payout_detail_screen.dart';

/// Partner: money Art Crew owes now, and transfers already sent
/// (GET /partners/me/payouts).
class PayoutsScreen extends StatefulWidget {
  const PayoutsScreen({super.key});

  @override
  State<PayoutsScreen> createState() => _PayoutsScreenState();
}

class _PayoutsScreenState extends State<PayoutsScreen> {
  PartnerPayouts? _data;
  final _payouts = <Payout>[];
  String? _error;
  bool _loadingMore = false;
  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _state.payoutsRev.addListener(_onRev);
    _load();
  }

  @override
  void dispose() {
    _state.payoutsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final p = await context.read<AppState>().payouts();
      if (!mounted) return;
      setState(() {
        _data = p;
        _payouts
          ..clear()
          ..addAll(p.payouts);
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _more() async {
    final d = _data;
    if (d == null || !d.hasMore || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final p = await context.read<AppState>().payouts(page: d.page + 1);
      if (!mounted) return;
      setState(() {
        _data = PartnerPayouts(dueAmount: d.dueAmount, due: d.due, payouts: _payouts, page: p.page, totalPages: p.totalPages);
        _payouts.addAll(p.payouts);
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(String bookingId) {
    if (bookingId.isEmpty) return;
    Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: bookingId)));
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final verified = context.select<AppState, bool>((s) => s.isVerified);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 300) _more();
            return false;
          },
          child: RefreshIndicator(
            color: AppColors.text,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                const SizedBox(height: 12),
                Text(tr('Payouts'), style: Txt.display),
                const SizedBox(height: 6),
                Text(
                  tr('Art Crew keeps the advance until the shoot is done, then sends you the advance minus refunds and our fee. You collect the balance from the client directly.'),
                  style: Txt.bodyMuted,
                ),
                const SizedBox(height: 16),
                if (_error != null && d == null)
                  ErrorRetry(message: _error!, onRetry: _load)
                else if (d == null)
                  ...[const ShimmerBox(height: 120, radius: 14), const SizedBox(height: 12), const ShimmerBox(height: 180, radius: 14)]
                else ...[
                  Card2(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Due to you'), style: Txt.small),
                      const SizedBox(height: 2),
                      Text(money(d.dueAmount), style: Txt.h1.copyWith(fontSize: 28)),
                      const SizedBox(height: 4),
                      Text(
                        d.due.isEmpty
                            ? tr('Nothing due right now. Money is due once a shoot is marked as done.')
                            : tr('{0} completed booking{1} waiting to be paid out', [d.due.length, d.due.length == 1 ? '' : 's']),
                        style: Txt.small,
                      ),
                      if (!verified && d.dueAmount > 0) ...[
                        const SizedBox(height: 10),
                        Text(tr('Finish verification (Profile → Verification & payouts) so we know where to send it.'),
                            style: Txt.small.copyWith(color: AppColors.danger)),
                      ],
                    ]),
                  ),
                  if (d.due.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card2(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: Column(children: [
                        for (final (i, b) in d.due.indexed) ...[
                          if (i > 0) Divider(height: 1, color: AppColors.border),
                          InkWell(
                            onTap: () => _open(b.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(children: [
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(tr('Booking {0}', [b.code]), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                                    if (b.completedAt != null) Text(tr('Done {0}', [relativeDay(b.completedAt!).toLowerCase()]), style: Txt.small),
                                  ]),
                                ),
                                Text(money(b.amountDue), style: Txt.h3),
                              ]),
                            ),
                          ),
                        ],
                      ]),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(tr('Paid to you'), style: Txt.h2),
                  const SizedBox(height: 10),
                  if (_payouts.isEmpty)
                    EmptyState(
                      icon: Icons.account_balance_outlined,
                      title: tr('No payouts yet'),
                      subtitle: tr('Transfers from Art Crew show up here with their bank or UPI reference.'),
                    )
                  else
                    for (final p in _payouts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _PayoutTile(
                          p,
                          onBooking: _open,
                          onTap: () => Navigator.of(context).push(fadeRoute(PayoutDetailScreen(payoutId: p.id))),
                        ),
                      ),
                  if (_loadingMore)
                    Center(child: Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PayoutTile extends StatelessWidget {
  final Payout p;
  final ValueChanged<String> onBooking;
  final VoidCallback onTap;
  const _PayoutTile(this.p, {required this.onBooking, required this.onTap});

  @override
  Widget build(BuildContext context) => Card2(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.south_west_rounded, size: 18, color: AppColors.success),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.methodLabel, style: Txt.h3),
                Text(p.paidAt == null ? tr('Sent') : '${dateLabel(p.paidAt!)} ${p.paidAt!.year}', style: Txt.small),
              ]),
            ),
            Text(money(p.amount), style: Txt.h2),
          ]),
          if (p.reference != null) ...[
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: p.reference!));
                showToast(context, tr('Reference copied'));
              },
              child: Row(children: [
                Text(tr('Ref '), style: Txt.small),
                Flexible(
                  child: Text(p.reference!, style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 4),
                Icon(Icons.copy_rounded, size: 13, color: AppColors.muted),
              ]),
            ),
          ],
          if (p.note != null) ...[const SizedBox(height: 4), Text(p.note!, style: Txt.small)],
          if (p.bookings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (id, code) in p.bookings)
                ActionChip(
                  label: Text(code.isEmpty ? tr('Booking') : code),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onBooking(id),
                ),
            ]),
          ],
        ]),
      );
}
