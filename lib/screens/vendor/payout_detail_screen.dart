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

/// Detail of a single payout (`GET /partners/me/payouts/{id}`): UTR copy + included bookings.
class PayoutDetailScreen extends StatefulWidget {
  final String payoutId;
  const PayoutDetailScreen({super.key, required this.payoutId});

  @override
  State<PayoutDetailScreen> createState() => _PayoutDetailScreenState();
}

class _PayoutDetailScreenState extends State<PayoutDetailScreen> {
  PayoutDetail? _detail;
  bool _loading = true;
  String? _error;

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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await _state.payoutDetail(widget.payoutId);
      if (!mounted) return;
      setState(() {
        _detail = d;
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

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
              child: Row(
                children: [
                  const BackBtn(),
                  const SizedBox(width: 4),
                  Expanded(child: Text(tr('Payout detail'), style: Txt.h3)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
                  : _error != null || d == null
                      ? Center(child: ErrorRetry(message: _error ?? tr('Could not load payout.'), onRetry: _load))
                      : RefreshIndicator(
                          color: AppColors.text,
                          onRefresh: _load,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                            children: [
                              Card2(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(d.methodLabel, style: Txt.small),
                                    const SizedBox(height: 2),
                                    Text(money(d.amount), style: Txt.display),
                                    if (d.paidAt != null) ...[
                                      const SizedBox(height: 4),
                                      Text(tr('Paid {0}', [istDateTimeLabel(d.paidAt!)]), style: Txt.small),
                                    ],
                                    if (d.reference != null) ...[
                                      const SizedBox(height: 12),
                                      GestureDetector(
                                        onTap: () {
                                          Clipboard.setData(ClipboardData(text: d.reference!));
                                          showToast(context, tr('UTR reference copied'));
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                          decoration: BoxDecoration(
                                            color: AppColors.surface2,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(color: AppColors.border),
                                          ),
                                          child: Row(
                                            children: [
                                              Text('UTR ', style: Txt.small),
                                              Expanded(
                                                child: Text(
                                                  d.reference!,
                                                  style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Icon(Icons.copy_rounded, size: 16, color: AppColors.text),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (d.note != null) ...[
                                      const SizedBox(height: 10),
                                      Text(d.note!, style: Txt.bodyMuted),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(tr('Bookings in this payout ({0})', [d.bookings.length]), style: Txt.h3),
                              const SizedBox(height: 10),
                              for (final b in d.bookings)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Card2(
                                    onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: b.id))),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                [b.code, if (b.clientName.isNotEmpty) b.clientName].join(' · '),
                                                style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(money(b.amount), style: Txt.h3.copyWith(color: AppColors.success)),
                                          ],
                                        ),
                                        if (b.dates.isNotEmpty || b.completedAt != null) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            [
                                              if (b.dates.isNotEmpty) tr('Shoot {0}', [b.dates.map(istDateLabel).join(', ')]),
                                              if (b.completedAt != null) tr('Completed {0}', [istDateLabel(b.completedAt!)]),
                                            ].join(' · '),
                                            style: Txt.small,
                                          ),
                                        ],
                                        const SizedBox(height: 8),
                                        Text(
                                          tr('Total {0} · Advance {1}{2} · Fee {3}', [money(b.total), money(b.advance), b.refundAmount > 0 ? tr(' · Refund {0}', [money(b.refundAmount)]) : '', money(b.commission)]),
                                          style: Txt.tiny,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
