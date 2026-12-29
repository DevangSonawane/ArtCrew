import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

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

String _monthLabel(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) return ym;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null || m < 1 || m > 12) return ym;
  return '${monthLong(m)} $y';
}

/// Monthly statement (`GET /partners/me/statements?month=&format=json|pdf|xlsx`).
class MonthlyStatementScreen extends StatefulWidget {
  final String? initialMonth;
  const MonthlyStatementScreen({super.key, this.initialMonth});

  @override
  State<MonthlyStatementScreen> createState() => _MonthlyStatementScreenState();
}

class _MonthlyStatementScreenState extends State<MonthlyStatementScreen> {
  late final List<String> _months = recentStatementMonths();
  late String _month = widget.initialMonth != null && _months.contains(widget.initialMonth)
      ? widget.initialMonth!
      : _months.first;

  MonthlyStatement? _statement;
  bool _loading = true;
  String? _busyFormat; // 'pdf' or 'xlsx'
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = _month;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final st = await context.read<AppState>().monthlyStatementJson(m);
      if (!mounted || _month != m) return;
      setState(() {
        _statement = st;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || _month != m) return;
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
    }
  }

  Future<void> _download(String format) async {
    if (kIsWeb) {
      showToast(context, tr('Statements download in the phone app.'), icon: Icons.info_outline_rounded);
      return;
    }
    if (_busyFormat != null) return;
    setState(() => _busyFormat = format);
    try {
      final res = await context.read<AppState>().monthlyStatementFile(_month, format: format);
      final dir = await getTemporaryDirectory();
      final name = (res.filename ?? 'statement-$_month.$format').replaceAll(RegExp(r'[^\w.\-]'), '');
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(res.bytes, flush: true);
      if (!mounted) return;
      setState(() => _busyFormat = null);
      await _promptShareOrOpen(file, format);
    } catch (e) {
      if (mounted) {
        setState(() => _busyFormat = null);
        showError(context, e);
      }
    }
  }

  Future<void> _promptShareOrOpen(File file, String format) async {
    final mime = format == 'pdf'
        ? 'application/pdf'
        : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SheetContainer(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Statement ready ({0})', [format.toUpperCase()]), style: Txt.h2),
              const SizedBox(height: 4),
              Text(tr('Send to your accountant or open it on this device.'), style: Txt.small),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.ios_share_rounded, color: AppColors.text),
                title: Text(tr('Send to my accountant'), style: Txt.body),
                onTap: () => Navigator.pop(ctx, 'share'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.open_in_new_rounded, color: AppColors.text),
                title: Text(tr('Open file'), style: Txt.body),
                onTap: () => Navigator.pop(ctx, 'open'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'share') {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: mime)], text: tr('Art Crew statement for {0}', [_monthLabel(_month)])),
      );
    } else if (choice == 'open') {
      final r = await OpenFilex.open(file.path, type: mime);
      if (r.type != ResultType.done && mounted) {
        showToast(
          context,
          r.type == ResultType.noAppToOpen ? tr('No app on this phone can open {0} files.', [format.toUpperCase()]) : tr('Couldn\'t open the statement.'),
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _statement;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.text,
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    const Align(alignment: Alignment.centerLeft, child: BackBtn()),
                    const SizedBox(height: 12),
                    Text(tr('Monthly statements'), style: Txt.display),
                    const SizedBox(height: 4),
                    Text(tr('Completed shoots and payouts received in IST. Download PDF or Excel for your accountant.'), style: Txt.small),
                    const SizedBox(height: 16),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (i, m) in _months.indexed) ...[
                            if (i > 0) const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(_monthLabel(m)),
                              selected: _month == m,
                              onSelected: (_) {
                                if (_month == m) return;
                                setState(() => _month = m);
                                _load();
                              },
                              labelStyle: Txt.small.copyWith(
                                color: _month == m ? AppColors.bg : AppColors.text,
                                fontWeight: _month == m ? FontWeight.w600 : FontWeight.w500,
                              ),
                              selectedColor: AppColors.text,
                              backgroundColor: AppColors.surface,
                              side: BorderSide(color: _month == m ? AppColors.text : AppColors.border),
                              showCheckmark: false,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_loading)
                      const ShimmerBox(height: 240, radius: 14)
                    else if (_error != null || st == null)
                      ErrorRetry(message: _error ?? tr('Could not load statement.'), onRetry: _load)
                    else ...[
                      _TotalsCard(totals: st.totals),
                      const SizedBox(height: 20),
                      Text(tr('Completed bookings ({0})', [st.bookings.length]), style: Txt.h3),
                      const SizedBox(height: 8),
                      if (st.bookings.isEmpty)
                        Text(tr('No completed bookings in {0}.', [_monthLabel(_month)]), style: Txt.bodyMuted)
                      else
                        for (final b in st.bookings)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card2(
                              onTap: () => Navigator.of(context).push(fadeRoute(BookingDetailScreen(bookingId: b.id))),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text([b.code, if (b.clientName.isNotEmpty) b.clientName].join(' · '), style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                                        Text(
                                          [
                                            if (b.dates.isNotEmpty) b.dates.map(istDateLabel).join(', '),
                                            tr('From Art Crew {0}', [money(b.netPayable)]),
                                            tr('Client {0}', [money(b.balance)]),
                                          ].join(' · '),
                                          style: Txt.small,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(money(b.yourTotal), style: Txt.h3),
                                ],
                              ),
                            ),
                          ),
                      const SizedBox(height: 18),
                      Text(tr('Payouts received ({0})', [st.payouts.length]), style: Txt.h3),
                      const SizedBox(height: 8),
                      if (st.payouts.isEmpty)
                        Text(tr('No payouts received in {0}.', [_monthLabel(_month)]), style: Txt.bodyMuted)
                      else
                        for (final p in st.payouts)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card2(
                              onTap: () => Navigator.of(context).push(fadeRoute(PayoutDetailScreen(payoutId: p.id))),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(p.methodLabel, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                                      ),
                                      Text(money(p.amount), style: Txt.h3.copyWith(color: AppColors.success)),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      if (p.paidAt != null) istDateTimeLabel(p.paidAt!),
                                      if (p.reference != null) 'UTR ${p.reference}',
                                      if (p.bookings.isNotEmpty) p.bookings.map((b) => b.$2).where((c) => c.isNotEmpty).join(', '),
                                    ].join(' · '),
                                    style: Txt.small,
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
              child: Row(
                children: [
                  Expanded(
                    child: GradientButton(
                      label: tr('Download PDF'),
                      icon: Icons.picture_as_pdf_outlined,
                      height: 50,
                      loading: _busyFormat == 'pdf',
                      onTap: _busyFormat != null ? null : () => _download('pdf'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlineBtn(
                      label: _busyFormat == 'xlsx' ? tr('Downloading…') : tr('Download Excel'),
                      icon: Icons.table_chart_outlined,
                      height: 50,
                      onTap: _busyFormat != null ? null : () => _download('xlsx'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  final StatementTotals totals;
  const _TotalsCard({required this.totals});

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      (tr('Completed bookings'), '${totals.bookings}'),
      (tr('Business value'), money(totals.businessValue)),
      if (totals.refunded > 0) (tr('Refunded to clients'), money(totals.refunded)),
      (tr('Art Crew commission'), money(totals.commission)),
      (tr('From Art Crew'), money(totals.fromArtCrew)),
      (tr('Collected directly'), money(totals.collectedDirectly)),
      (tr('Your total'), money(totals.yourTotal)),
      (tr('Payouts received'), money(totals.payoutsReceived)),
      (tr('Due at month end'), money(totals.dueAtMonthEnd)),
    ];
    return Card2(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  Expanded(child: Text(r.$1, style: Txt.small)),
                  Text(r.$2, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
