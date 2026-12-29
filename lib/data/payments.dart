import '../core/l10n.dart';

// Client Payment History, Refund Tracking & Receipts (PAYMENTS_APP_API.md Part A).

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty || s == '…' ? null : s;
}

int _i(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;
int? _in(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};

/// `YYYY-MM-DD` (IST) -> local calendar date without timezone shift.
DateTime? _day(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// Converts an instant to IST wall-clock time (`UTC + 5:30`) for display.
DateTime toIst(DateTime t) => t.toUtc().add(const Duration(hours: 5, minutes: 30));

const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Formats a calendar date or instant in IST, e.g. `29 Dec 2026`.
String istDateLabel(DateTime d) => '${d.day} ${tr(_monthsShort[d.month - 1])} ${d.year}';

/// Formats an ISO timestamp in IST, e.g. `19 Dec 2026, 2:42 PM`.
String istDateTimeLabel(DateTime t) {
  final ist = toIst(t);
  final h = ist.hour % 12 == 0 ? 12 : ist.hour % 12;
  final m = ist.minute.toString().padLeft(2, '0');
  final ampm = ist.hour < 12 ? 'AM' : 'PM';
  return '${ist.day} ${tr(_monthsShort[ist.month - 1])} ${ist.year}, $h:$m $ampm';
}

/// Current calendar day in IST (date-only).
DateTime istToday() {
  final ist = toIst(DateTime.now());
  return DateTime(ist.year, ist.month, ist.day);
}

enum PaymentKind { advance, refund }

extension PaymentKindX on PaymentKind {
  String get api => this == PaymentKind.refund ? 'refund' : 'advance';
  String get label => this == PaymentKind.refund ? tr('Refund') : tr('Paid to Art Crew');
  static PaymentKind parse(String? s) => s == 'refund' ? PaymentKind.refund : PaymentKind.advance;
}

class ClientPaymentsSummary {
  final int totalPaid;
  final int payments;
  final int totalRefunded;
  final int refundsInProgress;
  final int refundsInProgressCount;

  const ClientPaymentsSummary({
    this.totalPaid = 0,
    this.payments = 0,
    this.totalRefunded = 0,
    this.refundsInProgress = 0,
    this.refundsInProgressCount = 0,
  });

  factory ClientPaymentsSummary.fromJson(Map<String, dynamic> j) => ClientPaymentsSummary(
        totalPaid: _i(j['total_paid']),
        payments: _i(j['payments']),
        totalRefunded: _i(j['total_refunded']),
        refundsInProgress: _i(j['refunds_in_progress']),
        refundsInProgressCount: _i(j['refunds_in_progress_count']),
      );
}

class PaymentPartnerRef {
  final String id;
  final String name;
  final String type;
  const PaymentPartnerRef({required this.id, required this.name, this.type = ''});

  factory PaymentPartnerRef.fromJson(Map<String, dynamic> j) => PaymentPartnerRef(
        id: _s(j['id']),
        name: _s(j['name']),
        type: _s(j['type']),
      );
}

class PaymentBookingRef {
  final String id;
  final String code;
  final String status;
  final List<DateTime> dates;
  final PaymentPartnerRef? partner;
  final int? total;
  final int? advance;
  final int? balance;
  final int? refundAmount;

  const PaymentBookingRef({
    required this.id,
    required this.code,
    this.status = '',
    this.dates = const [],
    this.partner,
    this.total,
    this.advance,
    this.balance,
    this.refundAmount,
  });

  factory PaymentBookingRef.fromJson(Map<String, dynamic> j) {
    final p = j['partner'];
    return PaymentBookingRef(
      id: _s(j['id']),
      code: _s(j['code']),
      status: _s(j['status']),
      dates: [for (final d in (j['dates'] as List? ?? const [])) ?_day(d)],
      partner: p is Map ? PaymentPartnerRef.fromJson(_map(p)) : null,
      total: _in(j['total']),
      advance: _in(j['advance']),
      balance: _in(j['balance']),
      refundAmount: _in(j['refund_amount']),
    );
  }
}

class ClientPaymentItem {
  final String id;
  final PaymentKind kind;
  final int amount;
  final String status;
  final String statusLabel;
  final String? method;
  final String? gatewayPaymentId;
  final String? gatewayRefundId;
  final String? reason;
  final DateTime? refundedAt;
  final DateTime? expectedBy;
  final PaymentBookingRef? booking;
  final String? receiptUrl;
  final DateTime createdAt;
  final List<ClientPaymentItem> related;

  const ClientPaymentItem({
    required this.id,
    required this.kind,
    required this.amount,
    required this.status,
    required this.statusLabel,
    this.method,
    this.gatewayPaymentId,
    this.gatewayRefundId,
    this.reason,
    this.refundedAt,
    this.expectedBy,
    this.booking,
    this.receiptUrl,
    required this.createdAt,
    this.related = const [],
  });

  bool get isRefund => kind == PaymentKind.refund;
  bool get isAdvance => kind == PaymentKind.advance;
  bool get hasReceipt => receiptUrl != null && receiptUrl!.isNotEmpty;

  String? get reference => isRefund ? (gatewayRefundId ?? gatewayPaymentId) : gatewayPaymentId;

  String get methodLabel => switch (method) {
        'upi' => 'UPI',
        'card' => tr('Card'),
        'netbanking' => tr('Netbanking'),
        'wallet' => tr('Wallet'),
        _ => method ?? '',
      };

  /// Fallback A3 label when server leaves `status_label` empty.
  String get displayStatusLabel {
    if (statusLabel.isNotEmpty) return statusLabel;
    if (isAdvance) {
      return status == 'paid' ? tr('Paid') : tr('Payment failed, no money was taken');
    }
    return switch (status) {
      'pending' => tr('Refund on the way'),
      'processed' => tr('Refunded'),
      'failed' => tr('Refund delayed, Art Crew is retrying it'),
      _ => status,
    };
  }

  /// True when a refund is failed, or still not processed past `expected_by` (IST).
  bool get isRefundDelayed {
    if (!isRefund || status == 'processed') return false;
    if (status == 'failed') return true;
    if (expectedBy != null && istToday().isAfter(expectedBy!)) return true;
    return false;
  }

  String get receiptFileName {
    final code = booking?.code.replaceAll(RegExp(r'[^\w-]'), '') ?? id;
    final suffix = isAdvance ? 'A' : 'R';
    return 'receipt-$code-$suffix.pdf';
  }

  factory ClientPaymentItem.fromJson(Map<String, dynamic> j) {
    final b = j['booking'];
    final rel = j['related'] as List? ?? const [];
    return ClientPaymentItem(
      id: _s(j['id']),
      kind: PaymentKindX.parse(_sn(j['kind'])),
      amount: _i(j['amount']),
      status: _s(j['status']),
      statusLabel: _s(j['status_label']),
      method: _sn(j['method']),
      gatewayPaymentId: _sn(j['gateway_payment_id']),
      gatewayRefundId: _sn(j['gateway_refund_id']),
      reason: _sn(j['reason']),
      refundedAt: _dt(j['refunded_at']),
      expectedBy: _day(j['expected_by']),
      booking: b is Map ? PaymentBookingRef.fromJson(_map(b)) : null,
      receiptUrl: _sn(j['receipt_url']),
      createdAt: _dt(j['created_at']) ?? DateTime.now(),
      related: [for (final r in rel) if (r is Map) ClientPaymentItem.fromJson(_map(r))],
    );
  }
}

class ClientPaymentsPage {
  final List<ClientPaymentItem> items;
  final int page;
  final int totalPages;
  final int total;
  const ClientPaymentsPage(this.items, this.page, this.totalPages, this.total);
}
