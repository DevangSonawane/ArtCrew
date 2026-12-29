import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/payments.dart' show istDateLabel, istDateTimeLabel;
import '../../data/payouts.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../shared/booking_detail_screen.dart';
import 'payout_detail_screen.dart';

Color _txStatusColor(PartnerPayoutStatus s) => switch (s) {
      PartnerPayoutStatus.upcoming => AppColors.muted,
      PartnerPayoutStatus.due => AppColors.secondary,
      PartnerPayoutStatus.paid => AppColors.success,
      PartnerPayoutStatus.none => AppColors.danger,
    };

/// Partner money per booking (`GET /partners/me/transactions`).
class PartnerTransactionsScreen extends StatefulWidget {
  final PartnerPayoutStatus? initialStatus;
  const PartnerTransactionsScreen({super.key, this.initialStatus});

  @override
  State<PartnerTransactionsScreen> createState() => _PartnerTransactionsScreenState();
}

class _PartnerTransactionsScreenState extends State<PartnerTransactionsScreen> {
  late PartnerPayoutStatus? _status = widget.initialStatus;
  DateTime? _from;
  DateTime? _to;

  final List<PartnerTransaction> _items = [];
  final Set<String> _expanded = {};
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _page = 0;
  int _totalPages = 1;

  late final AppState _state = context.read<AppState>();

  static const _tabs = <(PartnerPayoutStatus?, String)>[
    (null, 'All'),
    (PartnerPayoutStatus.due, 'Due'),
    (PartnerPayoutStatus.paid, 'Paid'),
    (PartnerPayoutStatus.upcoming, 'Upcoming'),
  ];

  int get _tabIndex {
    final i = _tabs.indexWhere((t) => t.$1 == _status);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    _state.payoutsRev.addListener(_onRev);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _state.payoutsRev.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _state.partnerTransactions(payoutStatus: _status, from: _from, to: _to, page: 1);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _page = page.page;
        _totalPages = page.totalPages;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _page >= _totalPages) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _state.partnerTransactions(payoutStatus: _status, from: _from, to: _to, page: _page + 1);
      if (!mounted) return;
      setState(() {
        for (final t in page.items) {
          if (!_items.any((x) => x.id == t.id)) _items.add(t);
        }
        _page = page.page;
        _totalPages = page.totalPages;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _from != null && _to != null ? DateTimeRange(start: _from!, end: _to!) : null,
    );
    if (range == null || !mounted) return;
    setState(() {
      _from = range.start;
      _to = range.end;
    });
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.text,
          onRefresh: _reload,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _loadMore();
              return false;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                Row(
                  children: [
                    const BackBtn(),
                    const Spacer(),
                    IconButton(
                      tooltip: tr('Filter by shoot dates'),
                      icon: Icon(
                        _from != null ? Icons.date_range_rounded : Icons.date_range_outlined,
                        color: _from != null ? AppColors.accent : AppColors.text,
                      ),
                      onPressed: _pickDates,
                    ),
                    if (_from != null)
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _from = null;
                            _to = null;
                          });
                          _reload();
                        },
                        child: Text(tr('Clear dates'), style: Txt.small.copyWith(color: AppColors.accent)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(tr('Transactions'), style: Txt.display),
                const SizedBox(height: 4),
                Text(tr('Money per booking, latest shoot first. Tap a row for the full breakdown.'), style: Txt.small),
                const SizedBox(height: 16),
                SegmentedToggle(
                  options: [for (final t in _tabs) tr(t.$2)],
                  index: _tabIndex,
                  onChanged: (i) {
                    setState(() => _status = _tabs[i].$1);
                    _reload();
                  },
                ),
                if (_from != null && _to != null) ...[
                  const SizedBox(height: 8),
                  Text(tr('Shoots {0} – {1}', [istDateLabel(_from!), istDateLabel(_to!)]), style: Txt.small),
                ],
                const SizedBox(height: 14),
                if (_loading && _items.isEmpty)
                  for (var i = 0; i < 4; i++)
                    const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 104, radius: 14))
                else if (_error != null && _items.isEmpty)
                  ErrorRetry(message: _error!, onRetry: _reload)
                else if (_items.isEmpty)
                  EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: tr('No transactions'),
                    subtitle: _status == null
                        ? tr('Paid bookings show up here with what Art Crew owes you and what the client pays directly.')
                        : tr('Nothing under "{0}" right now.', [tr(_tabs[_tabIndex].$2)]),
                  )
                else ...[
                  for (final t in _items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TransactionCard(
                        tx: t,
                        expanded: _expanded.contains(t.id),
                        onToggle: () => setState(() {
                          if (!_expanded.add(t.id)) _expanded.remove(t.id);
                        }),
                        onOpenBooking: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: t.id))),
                        onOpenPayout: t.payout == null
                            ? null
                            : () => Navigator.of(context).push(fadeRoute(PayoutDetailScreen(payoutId: t.payout!.id))),
                      ),
                    ),
                  if (_loadingMore)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Center(
                        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.muted)),
                      ),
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

class _TransactionCard extends StatelessWidget {
  final PartnerTransaction tx;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onOpenBooking;
  final VoidCallback? onOpenPayout;

  const _TransactionCard({
    required this.tx,
    required this.expanded,
    required this.onToggle,
    required this.onOpenBooking,
    this.onOpenPayout,
  });

  @override
  Widget build(BuildContext context) {
    final t = tx;
    final color = _txStatusColor(t.payoutStatus);
    final shootDates = t.dates.isEmpty ? '' : t.dates.map(istDateLabel).join(', ');

    return Card2(
      onTap: onToggle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [t.code, if (t.clientName.isNotEmpty) t.clientName].join(' · '),
                  style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(money(t.yourTotal), style: Txt.h3),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr('{0} from Art Crew + {1} from client', [money(t.netPayable), money(t.balance)]),
            style: Txt.small,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (shootDates.isNotEmpty)
                Expanded(
                  child: Text(shootDates, style: Txt.tiny, maxLines: 1, overflow: TextOverflow.ellipsis),
                )
              else
                const Spacer(),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 210),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            t.chipLabel,
                            style: Txt.tiny.copyWith(color: color),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 10),
            _Line(tr('Booking value'), money(t.total)),
            _Line(tr('Advance (online)'), money(t.advance)),
            if (t.refundAmount > 0) _Line(tr('Refunds to client'), '−${money(t.refundAmount)}'),
            _Line(tr('Art Crew commission ({0}%)', [t.commissionPercent]), '−${money(t.commission)}'),
            _Line(tr('Art Crew pays you'), money(t.netPayable), bold: true),
            _Line(tr('Collect from client directly'), money(t.balance)),
            Divider(height: 14, color: AppColors.border),
            _Line(tr('Your total'), money(t.yourTotal), bold: true),
            if (t.payout != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        t.payout!.methodLabel,
                        if (t.payout!.reference != null) 'UTR ${t.payout!.reference}',
                        if (t.payout!.paidAt != null) istDateTimeLabel(t.payout!.paidAt!),
                      ].join(' · '),
                      style: Txt.small,
                    ),
                  ),
                  if (t.payout!.reference != null)
                    IconButton(
                      tooltip: tr('Copy UTR'),
                      icon: Icon(Icons.copy_rounded, size: 16, color: AppColors.muted),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: t.payout!.reference!));
                        showToast(context, tr('UTR copied'));
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlineBtn(
                    label: tr('View booking'),
                    height: 38,
                    onTap: onOpenBooking,
                  ),
                ),
                if (onOpenPayout != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlineBtn(
                      label: tr('Payout detail'),
                      height: 38,
                      onTap: onOpenPayout,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  const _Line(this.label, this.value, {this.bold = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: bold ? Txt.body.copyWith(fontWeight: FontWeight.w600) : Txt.small)),
            Text(value, style: bold ? Txt.body.copyWith(fontWeight: FontWeight.w700) : Txt.body),
          ],
        ),
      );
}
