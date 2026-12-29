import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/l10n.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/api/api_client.dart';
import '../../data/payments.dart';
import '../../data/support.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../enquiries/enquiry_widgets.dart' show Pill;
import '../shared/booking_detail_screen.dart';
import '../shared/invoice.dart';
import '../shared/raise_ticket_screen.dart';

Color _paymentStatusColor(ClientPaymentItem p) {
  if (p.isAdvance) {
    return p.status == 'paid' ? AppColors.success : AppColors.muted;
  }
  return switch (p.status) {
    'processed' => AppColors.success,
    'pending' || 'failed' => AppColors.secondary,
    _ => AppColors.muted,
  };
}

/// Downloads a payment or refund receipt PDF (authenticated) and opens or shares it.
Future<void> downloadPaymentReceipt(
  BuildContext context,
  ClientPaymentItem p, {
  bool share = false,
}) async {
  if (kIsWeb) {
    showToast(context, tr('Receipts open in the phone app.'), icon: Icons.info_outline_rounded);
    return;
  }
  try {
    final res = await context.read<AppState>().paymentReceipt(p.id, receiptUrl: p.receiptUrl);
    final dir = await getTemporaryDirectory();
    final rawName = res.filename ?? p.receiptFileName;
    final safeName = rawName.replaceAll(RegExp(r'[^\w.\-]'), '');
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(res.bytes, flush: true);
    if (share) {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: tr('Art Crew receipt {0}', [p.booking?.code ?? ''])));
      return;
    }
    final r = await OpenFilex.open(file.path, type: 'application/pdf');
    if (r.type != ResultType.done && context.mounted) {
      showToast(
        context,
        r.type == ResultType.noAppToOpen ? tr('Install a PDF viewer to open receipts.') : tr('Couldn\'t open the receipt.'),
        icon: Icons.error_outline_rounded,
      );
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Client payment history, refund tracking, and receipts (`GET /me/payments*`, `GET /me/refunds`).
class ClientPaymentsScreen extends StatefulWidget {
  final int initialTab;
  const ClientPaymentsScreen({super.key, this.initialTab = 0});

  @override
  State<ClientPaymentsScreen> createState() => _ClientPaymentsScreenState();
}

class _ClientPaymentsScreenState extends State<ClientPaymentsScreen> {
  late int _tab = widget.initialTab; // 0: All, 1: Payments (advance), 2: Refunds
  String? _statusFilter;
  DateTime? _from;
  DateTime? _to;

  ClientPaymentsSummary? _summary;
  final List<ClientPaymentItem> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _page = 0;
  int _totalPages = 1;
  String? _busyReceiptId;

  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _state.paymentsRev.addListener(_onRev);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _state.paymentsRev.removeListener(_onRev);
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
      final summaryFuture = _state.clientPaymentsSummary();
      final listFuture = _fetchPage(1);
      final summary = await summaryFuture;
      final page = await listFuture;
      if (!mounted) return;
      setState(() {
        _summary = summary;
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

  Future<ClientPaymentsPage> _fetchPage(int page) {
    if (_tab == 2) {
      return _state.clientRefunds(status: _statusFilter, from: _from, to: _to, page: page);
    }
    return _state.clientPayments(
      kind: _tab == 1 ? PaymentKind.advance : null,
      status: _statusFilter,
      from: _from,
      to: _to,
      page: page,
    );
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _page >= _totalPages) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetchPage(_page + 1);
      if (!mounted) return;
      setState(() {
        for (final it in page.items) {
          if (!_items.any((x) => x.id == it.id)) _items.add(it);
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

  void _setTab(int i) {
    if (_tab == i) return;
    setState(() {
      _tab = i;
      _statusFilter = null;
    });
    _reload();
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

  List<(String?, String)> get _statusOptions => switch (_tab) {
        1 => [(null, tr('All')), ('paid', tr('Paid')), ('failed', tr('Failed'))],
        2 => [(null, tr('All')), ('pending', tr('On the way')), ('processed', tr('Refunded')), ('failed', tr('Delayed'))],
        _ => const [],
      };

  @override
  Widget build(BuildContext context) {
    final s = _summary;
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
                      tooltip: tr('Filter by date'),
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
                Text(tr('Payments & refunds'), style: Txt.display),
                const SizedBox(height: 6),
                Text(
                  tr('You pay an advance online through Art Crew and the balance directly to the partner. Refunds go back to your original payment method in 5–7 working days.'),
                  style: Txt.small.copyWith(height: 1.4),
                ),
                const SizedBox(height: 16),
                if (s != null) ...[
                  _SummaryCard(
                    summary: s,
                    onTapInProgress: () => _setTab(2),
                  ),
                  const SizedBox(height: 16),
                ] else if (_loading) ...[
                  const ShimmerBox(height: 86, radius: 14),
                  const SizedBox(height: 16),
                ],
                SegmentedToggle(
                  options: [tr('All'), tr('Payments'), tr('Refunds')],
                  index: _tab,
                  onChanged: _setTab,
                ),
                if (_statusOptions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (i, opt) in _statusOptions.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(opt.$2),
                            selected: _statusFilter == opt.$1,
                            onSelected: (_) {
                              setState(() => _statusFilter = opt.$1);
                              _reload();
                            },
                            labelStyle: Txt.small.copyWith(
                              color: _statusFilter == opt.$1 ? AppColors.bg : AppColors.text,
                              fontWeight: _statusFilter == opt.$1 ? FontWeight.w600 : FontWeight.w500,
                            ),
                            selectedColor: AppColors.text,
                            backgroundColor: AppColors.surface,
                            side: BorderSide(color: _statusFilter == opt.$1 ? AppColors.text : AppColors.border),
                            showCheckmark: false,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_from != null && _to != null) ...[
                  const SizedBox(height: 8),
                  Text('${istDateLabel(_from!)} – ${istDateLabel(_to!)}', style: Txt.small),
                ],
                const SizedBox(height: 14),
                if (_loading && _items.isEmpty)
                  for (var i = 0; i < 4; i++)
                    const Padding(padding: EdgeInsets.only(bottom: 10), child: ShimmerBox(height: 112, radius: 14))
                else if (_error != null && _items.isEmpty)
                  ErrorRetry(message: _error!, onRetry: _reload)
                else if (_items.isEmpty)
                  EmptyState(
                    icon: _tab == 2 ? Icons.currency_rupee_rounded : Icons.receipt_long_outlined,
                    title: _tab == 2 ? tr('No refunds') : tr('No payments yet'),
                    subtitle: _tab == 2
                        ? tr('Any booking refunds and their bank arrival dates appear here.')
                        : tr('Advances you pay for bookings will show up here with receipts.'),
                  )
                else ...[
                  for (final (i, p) in _items.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PaymentCard(
                        item: p,
                        busyReceipt: _busyReceiptId == p.id,
                        onTap: () => Navigator.of(context).push(fadeRoute(PaymentDetailScreen(paymentId: p.id))),
                        onReceipt: p.hasReceipt
                            ? () async {
                                setState(() => _busyReceiptId = p.id);
                                await downloadPaymentReceipt(context, p);
                                if (mounted) setState(() => _busyReceiptId = null);
                              }
                            : null,
                        onContactSupport: () => Navigator.of(context).push(
                          fadeRoute(
                            RaiseTicketScreen(
                              initialCategory: TicketCategory.refund,
                              initialBookingId: p.booking?.id,
                            ),
                          ),
                        ),
                      ),
                    ).animate().fadeIn(duration: 240.ms, delay: (i.clamp(0, 8) * 25).ms),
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

class _SummaryCard extends StatelessWidget {
  final ClientPaymentsSummary summary;
  final VoidCallback onTapInProgress;
  const _SummaryCard({required this.summary, required this.onTapInProgress});

  @override
  Widget build(BuildContext context) {
    return Card2(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Paid {0} · Refunded {1}', [money(summary.totalPaid), money(summary.totalRefunded)]),
            style: Txt.h3,
          ),
          if (summary.refundsInProgressCount > 0) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: onTapInProgress,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.secondary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 16, color: AppColors.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('{0} refund on the way', [money(summary.refundsInProgress)]),
                        style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  final ClientPaymentItem item;
  final bool busyReceipt;
  final VoidCallback onTap;
  final VoidCallback? onReceipt;
  final VoidCallback onContactSupport;

  const _PaymentCard({
    required this.item,
    required this.busyReceipt,
    required this.onTap,
    required this.onReceipt,
    required this.onContactSupport,
  });

  @override
  Widget build(BuildContext context) {
    final p = item;
    final statusColor = _paymentStatusColor(p);
    final amountColor = p.isRefund ? AppColors.info : AppColors.success;
    final amountPrefix = p.isRefund ? '+' : '−';

    String? dateLine;
    if (p.isRefund && p.status == 'pending' && p.expectedBy != null) {
      dateLine = tr('Expected by {0}', [istDateLabel(p.expectedBy!)]);
    } else if (p.isRefund && p.status == 'processed' && p.refundedAt != null) {
      dateLine = tr('Refunded on {0}', [istDateLabel(toIst(p.refundedAt!))]);
    } else {
      dateLine = istDateTimeLabel(p.createdAt);
    }

    return Card2(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    p.kind.label,
                    if (p.booking != null && p.booking!.code.isNotEmpty) p.booking!.code,
                  ].join(' · '),
                  style: Txt.small.copyWith(color: AppColors.text, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$amountPrefix${money(p.amount)}',
                style: Txt.h3.copyWith(color: amountColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Flexible(child: Pill(p.displayStatusLabel, statusColor)),
              if (p.methodLabel.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(p.methodLabel, style: Txt.small),
              ],
            ],
          ),
          if (p.booking?.partner != null && p.booking!.partner!.name.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(p.booking!.partner!.name, style: Txt.body.copyWith(fontWeight: FontWeight.w500)),
          ],
          if (p.reason != null) ...[
            const SizedBox(height: 4),
            Text(p.reason!, style: Txt.small),
          ],
          const SizedBox(height: 4),
          Text(dateLine, style: Txt.small),
          if (p.reference != null || onReceipt != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (p.reference != null)
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: p.reference!));
                        showToast(context, tr('Reference copied'));
                      },
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              tr('Ref: {0}', [p.reference!]),
                              style: Txt.tiny.copyWith(color: AppColors.muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.copy_rounded, size: 12, color: AppColors.muted),
                        ],
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (onReceipt != null) ...[
                  const SizedBox(width: 8),
                  OutlineBtn(
                    label: busyReceipt ? tr('Loading…') : tr('Receipt'),
                    icon: Icons.receipt_outlined,
                    height: 32,
                    onTap: busyReceipt ? null : onReceipt,
                  ),
                ],
              ],
            ),
          ],
          if (p.isRefund && (p.status == 'failed' || p.isRefundDelayed)) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: onContactSupport,
              child: Text(
                p.status == 'failed'
                    ? tr('Contact support →')
                    : tr('Taking longer than usual? Contact support →'),
                style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Payment detail (`GET /me/payments/{id}`): amount, reference, booking money box, related & receipt.
class PaymentDetailScreen extends StatefulWidget {
  final String paymentId;
  const PaymentDetailScreen({super.key, required this.paymentId});

  @override
  State<PaymentDetailScreen> createState() => _PaymentDetailScreenState();
}

class _PaymentDetailScreenState extends State<PaymentDetailScreen> {
  ClientPaymentItem? _item;
  bool _loading = true;
  bool _downloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final item = await context.read<AppState>().clientPayment(widget.paymentId);
      if (!mounted) return;
      setState(() {
        _item = item;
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
    final p = _item;
    final b = p?.booking;
    final bookingObj = b == null ? null : context.watch<AppState>().bookingById(b.id);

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
                  Expanded(child: Text(p == null ? tr('Payment detail') : p.kind.label, style: Txt.h3)),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text))
                  : _error != null || p == null
                      ? Center(child: ErrorRetry(message: _error ?? tr('Could not load payment.'), onRetry: _load))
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
                                    Row(
                                      children: [
                                        Text(
                                          '${p.isRefund ? '+' : '−'}${money(p.amount)}',
                                          style: Txt.display.copyWith(
                                            color: p.isRefund ? AppColors.info : AppColors.success,
                                          ),
                                        ),
                                        const Spacer(),
                                        Pill(p.displayStatusLabel, _paymentStatusColor(p)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(istDateTimeLabel(p.createdAt), style: Txt.small),
                                    if (p.isRefund && (p.status == 'failed' || p.isRefundDelayed)) ...[
                                      const SizedBox(height: 10),
                                      OutlineBtn(
                                        label: p.status == 'failed'
                                            ? tr('Contact support')
                                            : tr('Taking longer than usual? Contact support'),
                                        icon: Icons.support_agent_rounded,
                                        height: 40,
                                        onTap: () => Navigator.of(context).push(
                                          fadeRoute(
                                            RaiseTicketScreen(
                                              initialCategory: TicketCategory.refund,
                                              initialBookingId: b?.id,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _KeyValueCard(
                                title: tr('Details'),
                                rows: [
                                  (tr('Type'), p.kind.label),
                                  if (p.methodLabel.isNotEmpty) (tr('Method'), p.methodLabel),
                                  if (p.reference != null) (tr('Reference'), p.reference!),
                                  if (p.reason != null) (tr('Reason'), p.reason!),
                                  if (p.expectedBy != null && p.status != 'processed')
                                    (tr('Expected by'), istDateLabel(p.expectedBy!)),
                                  if (p.refundedAt != null) (tr('Refunded on'), istDateTimeLabel(p.refundedAt!)),
                                ],
                                copyableKey: tr('Reference'),
                              ),
                              if (b != null) ...[
                                const SizedBox(height: 16),
                                _KeyValueCard(
                                  title: tr('Booking money'),
                                  trailing: TextButton(
                                    onPressed: () => Navigator.of(context).push(
                                      fadeRoute(BookingDetailScreen(bookingId: b.id)),
                                    ),
                                    child: Text(tr('Open {0} ›', [b.code]), style: Txt.small.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                                  ),
                                  rows: [
                                    if (b.partner != null && b.partner!.name.isNotEmpty) (tr('Partner'), b.partner!.name),
                                    if (b.dates.isNotEmpty) (tr('Shoot dates'), b.dates.map(istDateLabel).join(', ')),
                                    if (b.total != null) (tr('Total'), money(b.total!)),
                                    if (b.advance != null) (tr('Advance paid'), money(b.advance!)),
                                    if (b.refundAmount != null && b.refundAmount! > 0) (tr('Refunded'), money(b.refundAmount!)),
                                    if (b.balance != null) (tr('Pay partner directly'), money(b.balance!)),
                                  ],
                                ),
                              ],
                              if (p.related.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text(tr('Related'), style: Txt.h3),
                                const SizedBox(height: 8),
                                for (final r in p.related)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Card2(
                                      onTap: () => Navigator.of(context).push(
                                        fadeRoute(PaymentDetailScreen(paymentId: r.id)),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(r.kind.label, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                                                Text('${r.displayStatusLabel} · ${istDateTimeLabel(r.createdAt)}', style: Txt.small),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '${r.isRefund ? '+' : '−'}${money(r.amount)}',
                                            style: Txt.h3.copyWith(color: r.isRefund ? AppColors.info : AppColors.success),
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
            if (p != null && (p.hasReceipt || bookingObj != null))
              Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
                decoration: BoxDecoration(color: AppColors.bg, border: Border(top: BorderSide(color: AppColors.border))),
                child: Row(
                  children: [
                    if (p.hasReceipt)
                      Expanded(
                        child: GradientButton(
                          label: tr('Download receipt'),
                          icon: Icons.receipt_outlined,
                          loading: _downloading,
                          onTap: () async {
                            setState(() => _downloading = true);
                            await downloadPaymentReceipt(context, p);
                            if (mounted) setState(() => _downloading = false);
                          },
                        ),
                      ),
                    if (p.hasReceipt && bookingObj != null) const SizedBox(width: 10),
                    if (bookingObj != null)
                      Expanded(
                        child: OutlineBtn(
                          label: tr('Booking invoice'),
                          icon: Icons.picture_as_pdf_outlined,
                          height: 50,
                          onTap: () => openInvoice(context, bookingObj),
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

class _KeyValueCard extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final Widget? trailing;
  final String? copyableKey;
  const _KeyValueCard({required this.title, required this.rows, this.trailing, this.copyableKey});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: Txt.h3)),
            ?trailing,
          ],
        ),
        const SizedBox(height: 8),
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
                        child: GestureDetector(
                          onTap: rows[i].$1 == copyableKey
                              ? () {
                                  Clipboard.setData(ClipboardData(text: rows[i].$2));
                                  showToast(context, tr('{0} copied', [rows[i].$1]));
                                }
                              : null,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Text(
                                  rows[i].$2,
                                  textAlign: TextAlign.right,
                                  style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
                                ),
                              ),
                              if (rows[i].$1 == copyableKey) ...[
                                const SizedBox(width: 5),
                                Icon(Icons.copy_rounded, size: 13, color: AppColors.muted),
                              ],
                            ],
                          ),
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
