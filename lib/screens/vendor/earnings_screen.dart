import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../data/payments.dart' show istDateLabel, toIst;
import '../../data/payouts.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'monthly_statement_screen.dart';
import 'partner_transactions_screen.dart';
import 'payout_detail_screen.dart';
import 'payouts_screen.dart';

/// Partner Money & Earnings dashboard (`GET /partners/me/earnings/summary`
/// plus existing `GET /partners/me/earnings?month=` for bookings received).
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  PartnerEarningsSummary? _summary;
  String? _summaryError;
  int? _selectedBar;

  late DateTime _month;
  MonthEarnings? _data;
  String? _error;

  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
    _state.payoutsRev.addListener(_onRev);
    _loadAll();
  }

  @override
  void dispose() {
    _state.payoutsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _loadAll();
  }

  Future<void> _loadAll() => Future.wait([_loadSummary(), _loadMonth()]);

  Future<void> _loadSummary() async {
    try {
      final s = await _state.earningsSummary();
      if (!mounted) return;
      setState(() {
        _summary = s;
        _summaryError = null;
        if (s.monthly.isNotEmpty) {
          _selectedBar ??= s.monthly.length - 1;
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _summaryError = e.userMessage);
    }
  }

  Future<void> _loadMonth() async {
    final month = _month;
    try {
      final e = await _state.earnings(month);
      if (mounted && month == _month) {
        setState(() {
          _data = e;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted && month == _month) setState(() => _error = e.userMessage);
    }
  }

  void _shift(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _data = null;
      _error = null;
    });
    _loadMonth();
  }

  void _open(Widget w) => Navigator.of(context).push(fadeRoute(w));

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final e = _data;

    Widget row(String k, String v, {String? hint}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k, style: Txt.body),
                if (hint != null) Text(hint, style: Txt.small),
              ]),
            ),
            const SizedBox(width: 12),
            Text(v, style: Txt.h3),
          ]),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _loadAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              const Align(alignment: Alignment.centerLeft, child: BackBtn()),
              const SizedBox(height: 12),
              Text('Earnings', style: Txt.display),
              const SizedBox(height: 4),
              Text(
                'Completed shoots count toward your monthly earnings. Art Crew pays your share after each shoot is done; '
                'you collect the balance from the client directly.',
                style: Txt.small.copyWith(height: 1.4),
              ),
              const SizedBox(height: 16),
              if (_summaryError != null && s == null)
                ErrorRetry(message: _summaryError!, onRetry: _loadSummary)
              else if (s == null)
                const ShimmerBox(height: 280, radius: 14)
              else ...[
                // Big card: this_month.your_total
                Card2(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Earned in ${monthYearLabel(s.month)}', style: Txt.small),
                      const SizedBox(height: 4),
                      Text(money(s.thisMonth.yourTotal), style: Txt.display),
                      const SizedBox(height: 6),
                      Text(
                        '${s.thisMonth.bookings} completed shoot${s.thisMonth.bookings == 1 ? '' : 's'} · '
                        '${money(s.thisMonth.fromArtCrew)} from Art Crew · '
                        '${money(s.thisMonth.collectedDirectly)} direct',
                        style: Txt.small,
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: AppColors.border),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: Text('All-time earned (${s.allTime.bookings} shoots)', style: Txt.small)),
                          Text(money(s.allTime.yourTotal), style: Txt.h3),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Due now card -> transactions with payout_status=due
                Card2(
                  onTap: () => _open(const PartnerTransactionsScreen(initialStatus: PartnerPayoutStatus.due)),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.schedule_rounded, size: 20, color: AppColors.secondary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${money(s.dueNowAmount)} due from Art Crew', style: Txt.h3),
                            Text(
                              s.dueNowBookings == 0
                                  ? 'Nothing due right now'
                                  : '${s.dueNowBookings} completed booking${s.dueNowBookings == 1 ? '' : 's'} waiting for payout',
                              style: Txt.small,
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Upcoming card -> transactions with payout_status=upcoming
                Card2(
                  onTap: () => _open(const PartnerTransactionsScreen(initialStatus: PartnerPayoutStatus.upcoming)),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
                        child: Icon(Icons.event_available_outlined, size: 20, color: AppColors.accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${money(s.upcomingYourTotal)} coming from ${s.upcomingBookings} booking${s.upcomingBookings == 1 ? '' : 's'}',
                              style: Txt.h3,
                            ),
                            Text('${money(s.upcomingFromArtCrew)} from Art Crew once completed', style: Txt.small),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Paid out card -> last payout detail or payouts list
                Card2(
                  onTap: () => s.lastPayout != null
                      ? _open(PayoutDetailScreen(payoutId: s.lastPayout!.id))
                      : _open(const PayoutsScreen()),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.south_west_rounded, size: 20, color: AppColors.success),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${money(s.paidOutAmount)} paid out (${s.paidOutCount} payouts)', style: Txt.h3),
                            Text(
                              s.lastPayout == null
                                  ? 'Transfers sent by Art Crew appear here'
                                  : 'Last payout ${money(s.lastPayout!.amount)}'
                                      '${s.lastPayout!.paidAt != null ? ' on ${istDateLabel(toIst(s.lastPayout!.paidAt!))}' : ''}',
                              style: Txt.small,
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                    ],
                  ),
                ),
                if (s.monthly.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Last 12 months', style: Txt.h2),
                  const SizedBox(height: 10),
                  _MonthlyChartCard(
                    points: s.monthly,
                    selected: _selectedBar,
                    onSelect: (i) => setState(() => _selectedBar = i),
                  ),
                ],
              ],
              const SizedBox(height: 20),
              Text('Money tools', style: Txt.h2),
              const SizedBox(height: 10),
              Card2(
                onTap: () => _open(const PartnerTransactionsScreen()),
                child: Row(children: [
                  Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Transactions', style: Txt.h3),
                      Text('Money breakdown per booking (Due · Paid · Upcoming)', style: Txt.small),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
              const SizedBox(height: 10),
              Card2(
                onTap: () => _open(const PayoutsScreen()),
                child: Row(children: [
                  Icon(Icons.account_balance_outlined, size: 20, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Payouts', style: Txt.h3),
                      Text('What Art Crew owes you, and transfers with UTR', style: Txt.small),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
              const SizedBox(height: 10),
              Card2(
                onTap: () => _open(const MonthlyStatementScreen()),
                child: Row(children: [
                  Icon(Icons.description_outlined, size: 20, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Monthly statements', style: Txt.h3),
                      Text('Download PDF or Excel statements for your accountant', style: Txt.small),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
              const SizedBox(height: 24),
              Text('Bookings received (by payment date)', style: Txt.h2),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: Text('${monthLong(_month.month)} ${_month.year}', style: Txt.h3)),
                IconBtn(icon: Icons.chevron_left_rounded, onTap: () => _shift(-1)),
                IconBtn(icon: Icons.chevron_right_rounded, onTap: () => _shift(1)),
              ]),
              const SizedBox(height: 12),
              if (_error != null)
                ErrorRetry(message: _error!, onRetry: _loadMonth)
              else if (e == null)
                const ShimmerBox(height: 220, radius: 14)
              else ...[
                Card2(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('From bookings received this month', style: Txt.small),
                    const SizedBox(height: 2),
                    Text(money(e.payoutFromPlatform + e.balanceToCollect), style: Txt.h1.copyWith(fontSize: 26)),
                    const SizedBox(height: 4),
                    Text(
                      '${e.bookings} booking${e.bookings == 1 ? '' : 's'} · ${e.completed} done · ${e.cancelled} cancelled',
                      style: Txt.small,
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                Card2(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: Column(children: [
                    row('Collect from clients', money(e.balanceToCollect), hint: 'Paid to you directly'),
                    Divider(height: 1, color: AppColors.border),
                    row('Paid out by Art Crew', money(e.payoutFromPlatform), hint: 'Advances minus our fee'),
                  ]),
                ),
                const SizedBox(height: 12),
                Card2(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: Column(children: [
                    row('Booking value', money(e.bookingValue)),
                    Divider(height: 1, color: AppColors.border),
                    row('Advances collected', money(e.advanceCollected)),
                    Divider(height: 1, color: AppColors.border),
                    row('Art Crew fee (${e.commissionPercent}%)', money(e.commission)),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthlyChartCard extends StatelessWidget {
  final List<MonthlyEarningPoint> points;
  final int? selected;
  final ValueChanged<int> onSelect;
  const _MonthlyChartCard({required this.points, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final maxVal = max(1, points.map((p) => p.yourTotal).reduce(max));
    final idx = (selected ?? points.length - 1).clamp(0, points.length - 1);
    final active = points[idx];

    return Card2(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(monthYearLabel(active.month), style: Txt.small),
                    Text(money(active.yourTotal), style: Txt.h2),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  '${active.bookings} shoot${active.bookings == 1 ? '' : 's'} · ${money(active.fromArtCrew)} from Art Crew',
                  style: Txt.small,
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 110,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, p) in points.indexed) ...[
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelect(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            height: p.yourTotal == 0 ? 4 : max(10, 84 * (p.yourTotal / maxVal)),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: i == idx ? AppColors.text : AppColors.accent.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            p.month.length >= 7 ? monthShort(int.tryParse(p.month.substring(5, 7)) ?? 1) : p.month,
                            style: Txt.tiny.copyWith(
                              fontSize: 9.5,
                              color: i == idx ? AppColors.text : AppColors.muted,
                              fontWeight: i == idx ? FontWeight.w700 : FontWeight.w500,
                            ),
                            maxLines: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
