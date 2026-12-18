import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import 'payouts_screen.dart';

/// Month totals from GET /partners/me/earnings.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  late DateTime _month;
  MonthEarnings? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
    _load();
  }

  Future<void> _load() async {
    final month = _month;
    try {
      final e = await context.read<AppState>().earnings(month);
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
    _load();
  }

  @override
  Widget build(BuildContext context) {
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
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              const Align(alignment: Alignment.centerLeft, child: BackBtn()),
              const SizedBox(height: 12),
              Text('Earnings', style: Txt.display),
              const SizedBox(height: 12),
              Card2(
                onTap: () => Navigator.of(context).push(fadeRoute(const PayoutsScreen())),
                child: Row(children: [
                  Icon(Icons.account_balance_outlined, size: 20, color: AppColors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Payouts', style: Txt.h3),
                      Text('What Art Crew owes you, and transfers sent', style: Txt.small),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: Text('${monthLong(_month.month)} ${_month.year}', style: Txt.h2)),
                IconBtn(icon: Icons.chevron_left_rounded, onTap: () => _shift(-1)),
                IconBtn(icon: Icons.chevron_right_rounded, onTap: () => _shift(1)),
              ]),
              const SizedBox(height: 12),
              if (_error != null)
                ErrorRetry(message: _error!, onRetry: _load)
              else if (e == null)
                const ShimmerBox(height: 260, radius: 14)
              else ...[
                Card2(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('You earn', style: Txt.small),
                    const SizedBox(height: 2),
                    Text(money(e.payoutFromPlatform + e.balanceToCollect), style: Txt.h1.copyWith(fontSize: 28)),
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
