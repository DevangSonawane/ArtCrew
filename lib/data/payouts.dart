// Partner Money: Earnings Summary, Transactions, Payouts & Monthly Statements
// (PAYMENTS_APP_API.md Part B).

import '../core/l10n.dart';
import 'payments.dart' show toIst;

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty || s == '…' ? null : s;
}

int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
DateTime? _day(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

Map<String, dynamic> _map(dynamic v) => v is Map ? v.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};
List<Map<String, dynamic>> _maps(dynamic v) =>
    [for (final e in (v is List ? v : const [])) if (e is Map) e.map((k, v) => MapEntry('$k', v))];

String payoutMethodLabel(String method) => switch (method) {
      'bank' => tr('Bank transfer'),
      'upi' => 'UPI',
      _ => tr('Transfer'),
    };

/// A completed booking Art Crew hasn't paid out yet.
class DueBooking {
  final String id;
  final String code;
  final DateTime? completedAt;
  final int amountDue;
  const DueBooking({required this.id, required this.code, this.completedAt, required this.amountDue});
}

/// A transfer Art Crew sent (summary in list or statement).
class Payout {
  final String id;
  final int amount;

  /// `bank`, `upi` or `other`.
  final String method;

  /// UTR / transaction id.
  final String? reference;
  final String? note;
  final DateTime? paidAt;

  /// The bookings it covered: (id, code).
  final List<(String, String)> bookings;
  const Payout({
    required this.id,
    required this.amount,
    this.method = 'bank',
    this.reference,
    this.note,
    this.paidAt,
    this.bookings = const [],
  });

  String get methodLabel => payoutMethodLabel(method);

  factory Payout.fromJson(Map<String, dynamic> p) {
    final rawBookings = p['bookings'];
    final rawCodes = p['booking_codes'];
    final bookings = <(String, String)>[
      for (final b in _maps(rawBookings)) (_s(b['id']), _s(b['code'])),
      if (rawBookings == null && rawCodes is List)
        for (final c in rawCodes) ('', '$c'),
    ];
    return Payout(
      id: _s(p['id']),
      amount: _i(p['amount']),
      method: _s(p['method'], 'bank'),
      reference: _sn(p['reference']),
      note: _sn(p['note']),
      paidAt: _dt(p['paid_at']),
      bookings: bookings,
    );
  }
}

class PartnerPayouts {
  final int dueAmount;
  final List<DueBooking> due;
  final List<Payout> payouts;
  final int page;
  final int totalPages;
  const PartnerPayouts({this.dueAmount = 0, this.due = const [], this.payouts = const [], this.page = 1, this.totalPages = 1});

  bool get hasMore => page < totalPages;
  int get paidTotal => payouts.fold(0, (s, p) => s + p.amount);
}

PartnerPayouts partnerPayoutsFromJson(Map<String, dynamic> j, {Map<String, dynamic>? meta, int page = 1}) {
  final due = j['due'] is Map ? (j['due'] as Map).map((k, v) => MapEntry('$k', v)) : const <String, dynamic>{};
  final dueBookings = [
    for (final b in _maps(due['bookings']))
      DueBooking(id: _s(b['id']), code: _s(b['code']), completedAt: _dt(b['completed_at']), amountDue: _i(b['amount_due'])),
  ];
  return PartnerPayouts(
    dueAmount: due.containsKey('amount') ? _i(due['amount']) : dueBookings.fold(0, (s, b) => s + b.amountDue),
    due: dueBookings,
    payouts: [for (final p in _maps(j['payouts'])) Payout.fromJson(p)],
    page: (meta?['page'] as num?)?.toInt() ?? page,
    totalPages: (meta?['total_pages'] as num?)?.toInt() ?? 1,
  );
}

// ───────────────────────── B2: Earnings summary ─────────────────────────

class EarningsPeriodTotals {
  final int bookings;
  final int businessValue;
  final int commission;
  final int refunded;
  final int fromArtCrew;
  final int collectedDirectly;
  final int yourTotal;

  const EarningsPeriodTotals({
    this.bookings = 0,
    this.businessValue = 0,
    this.commission = 0,
    this.refunded = 0,
    this.fromArtCrew = 0,
    this.collectedDirectly = 0,
    this.yourTotal = 0,
  });

  factory EarningsPeriodTotals.fromJson(Map<String, dynamic> j) => EarningsPeriodTotals(
        bookings: _i(j['bookings']),
        businessValue: _i(j['business_value']),
        commission: _i(j['commission']),
        refunded: _i(j['refunded']),
        fromArtCrew: _i(j['from_art_crew']),
        collectedDirectly: _i(j['collected_directly']),
        yourTotal: _i(j['your_total']),
      );
}

class MonthlyEarningPoint {
  final String month;
  final int bookings;
  final int businessValue;
  final int yourTotal;
  final int fromArtCrew;

  const MonthlyEarningPoint({
    required this.month,
    this.bookings = 0,
    this.businessValue = 0,
    this.yourTotal = 0,
    this.fromArtCrew = 0,
  });

  factory MonthlyEarningPoint.fromJson(Map<String, dynamic> j) => MonthlyEarningPoint(
        month: _s(j['month']),
        bookings: _i(j['bookings']),
        businessValue: _i(j['business_value']),
        yourTotal: _i(j['your_total']),
        fromArtCrew: _i(j['from_art_crew']),
      );
}

class PartnerEarningsSummary {
  final String month;
  final EarningsPeriodTotals thisMonth;
  final EarningsPeriodTotals allTime;
  final int dueNowBookings;
  final int dueNowAmount;
  final int upcomingBookings;
  final int upcomingFromArtCrew;
  final int upcomingYourTotal;
  final int paidOutCount;
  final int paidOutAmount;
  final Payout? lastPayout;
  final List<MonthlyEarningPoint> monthly;

  const PartnerEarningsSummary({
    required this.month,
    this.thisMonth = const EarningsPeriodTotals(),
    this.allTime = const EarningsPeriodTotals(),
    this.dueNowBookings = 0,
    this.dueNowAmount = 0,
    this.upcomingBookings = 0,
    this.upcomingFromArtCrew = 0,
    this.upcomingYourTotal = 0,
    this.paidOutCount = 0,
    this.paidOutAmount = 0,
    this.lastPayout,
    this.monthly = const [],
  });

  factory PartnerEarningsSummary.fromJson(Map<String, dynamic> j) {
    final dueNow = _map(j['due_now']);
    final upcoming = _map(j['upcoming']);
    final paidOut = _map(j['paid_out']);
    final last = paidOut['last_payout'];
    return PartnerEarningsSummary(
      month: _s(j['month']),
      thisMonth: EarningsPeriodTotals.fromJson(_map(j['this_month'])),
      allTime: EarningsPeriodTotals.fromJson(_map(j['all_time'])),
      dueNowBookings: _i(dueNow['bookings']),
      dueNowAmount: _i(dueNow['amount']),
      upcomingBookings: _i(upcoming['bookings']),
      upcomingFromArtCrew: _i(upcoming['from_art_crew']),
      upcomingYourTotal: _i(upcoming['your_total']),
      paidOutCount: _i(paidOut['payouts']),
      paidOutAmount: _i(paidOut['amount']),
      lastPayout: last is Map ? Payout.fromJson(_map(last)) : null,
      monthly: [for (final m in _maps(j['monthly'])) MonthlyEarningPoint.fromJson(m)],
    );
  }
}

// ───────────────────────── B3: Partner transactions ─────────────────────────

enum PartnerPayoutStatus { upcoming, due, paid, none }

extension PartnerPayoutStatusX on PartnerPayoutStatus {
  String get api => switch (this) {
        PartnerPayoutStatus.upcoming => 'upcoming',
        PartnerPayoutStatus.due => 'due',
        PartnerPayoutStatus.paid => 'paid',
        PartnerPayoutStatus.none => 'none',
      };

  String get label => switch (this) {
        PartnerPayoutStatus.upcoming => tr('Upcoming'),
        PartnerPayoutStatus.due => tr('Payout due'),
        PartnerPayoutStatus.paid => tr('Paid'),
        PartnerPayoutStatus.none => tr('Cancelled'),
      };

  static PartnerPayoutStatus parse(String? s) => switch (s) {
        'upcoming' => PartnerPayoutStatus.upcoming,
        'due' => PartnerPayoutStatus.due,
        'paid' => PartnerPayoutStatus.paid,
        _ => PartnerPayoutStatus.none,
      };
}

class PartnerTransaction {
  final String id;
  final String code;
  final String status;
  final String kind;
  final String shootType;
  final List<DateTime> dates;
  final String clientName;
  final int total;
  final int advance;
  final int refundAmount;
  final int commission;
  final int commissionPercent;
  final int netPayable;
  final int balance;
  final int yourTotal;
  final PartnerPayoutStatus payoutStatus;
  final Payout? payout;
  final DateTime? paidAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;

  const PartnerTransaction({
    required this.id,
    required this.code,
    this.status = '',
    this.kind = '',
    this.shootType = '',
    this.dates = const [],
    this.clientName = '',
    this.total = 0,
    this.advance = 0,
    this.refundAmount = 0,
    this.commission = 0,
    this.commissionPercent = 0,
    this.netPayable = 0,
    this.balance = 0,
    this.yourTotal = 0,
    this.payoutStatus = PartnerPayoutStatus.upcoming,
    this.payout,
    this.paidAt,
    this.completedAt,
    this.cancelledAt,
  });

  String get chipLabel {
    if (payoutStatus == PartnerPayoutStatus.paid && payout?.reference != null) {
      return tr('Paid · UTR {0}', [payout!.reference]);
    }
    return payoutStatus.label;
  }

  factory PartnerTransaction.fromJson(Map<String, dynamic> j) {
    final po = j['payout'];
    return PartnerTransaction(
      id: _s(j['id']),
      code: _s(j['code']),
      status: _s(j['status']),
      kind: _s(j['kind']),
      shootType: _s(j['shoot_type']),
      dates: [for (final d in (j['dates'] as List? ?? const [])) ?_day(d)],
      clientName: _s(j['client_name']),
      total: _i(j['total']),
      advance: _i(j['advance']),
      refundAmount: _i(j['refund_amount']),
      commission: _i(j['commission']),
      commissionPercent: _i(j['commission_percent']),
      netPayable: _i(j['net_payable']),
      balance: _i(j['balance']),
      yourTotal: _i(j['your_total']),
      payoutStatus: PartnerPayoutStatusX.parse(_sn(j['payout_status'])),
      payout: po is Map ? Payout.fromJson(_map(po)) : null,
      paidAt: _dt(j['paid_at']),
      completedAt: _dt(j['completed_at']),
      cancelledAt: _dt(j['cancelled_at']),
    );
  }
}

class PartnerTransactionPage {
  final List<PartnerTransaction> items;
  final int page;
  final int totalPages;
  final int total;
  const PartnerTransactionPage(this.items, this.page, this.totalPages, this.total);
}

// ───────────────────────── B5: Payout detail ─────────────────────────

class PayoutDetailBooking {
  final String id;
  final String code;
  final String clientName;
  final DateTime? completedAt;
  final List<DateTime> dates;
  final int total;
  final int advance;
  final int refundAmount;
  final int commission;
  final int amount;

  const PayoutDetailBooking({
    required this.id,
    required this.code,
    this.clientName = '',
    this.completedAt,
    this.dates = const [],
    this.total = 0,
    this.advance = 0,
    this.refundAmount = 0,
    this.commission = 0,
    this.amount = 0,
  });

  factory PayoutDetailBooking.fromJson(Map<String, dynamic> j) => PayoutDetailBooking(
        id: _s(j['id']),
        code: _s(j['code']),
        clientName: _s(j['client_name']),
        completedAt: _dt(j['completed_at']),
        dates: [for (final d in (j['dates'] as List? ?? const [])) ?_day(d)],
        total: _i(j['total']),
        advance: _i(j['advance']),
        refundAmount: _i(j['refund_amount']),
        commission: _i(j['commission']),
        amount: _i(j['amount']),
      );
}

class PayoutDetail {
  final String id;
  final int amount;
  final String method;
  final String? reference;
  final String? note;
  final DateTime? paidAt;
  final List<PayoutDetailBooking> bookings;

  const PayoutDetail({
    required this.id,
    this.amount = 0,
    this.method = 'bank',
    this.reference,
    this.note,
    this.paidAt,
    this.bookings = const [],
  });

  String get methodLabel => payoutMethodLabel(method);

  factory PayoutDetail.fromJson(Map<String, dynamic> j) => PayoutDetail(
        id: _s(j['id']),
        amount: _i(j['amount']),
        method: _s(j['method'], 'bank'),
        reference: _sn(j['reference']),
        note: _sn(j['note']),
        paidAt: _dt(j['paid_at']),
        bookings: [for (final b in _maps(j['bookings'])) PayoutDetailBooking.fromJson(b)],
      );
}

// ───────────────────────── B6: Monthly statement ─────────────────────────

class StatementTotals {
  final int bookings;
  final int businessValue;
  final int refunded;
  final int commission;
  final int fromArtCrew;
  final int collectedDirectly;
  final int yourTotal;
  final int payoutsReceived;
  final int dueAtMonthEnd;

  const StatementTotals({
    this.bookings = 0,
    this.businessValue = 0,
    this.refunded = 0,
    this.commission = 0,
    this.fromArtCrew = 0,
    this.collectedDirectly = 0,
    this.yourTotal = 0,
    this.payoutsReceived = 0,
    this.dueAtMonthEnd = 0,
  });

  factory StatementTotals.fromJson(Map<String, dynamic> j) => StatementTotals(
        bookings: _i(j['bookings']),
        businessValue: _i(j['business_value']),
        refunded: _i(j['refunded']),
        commission: _i(j['commission']),
        fromArtCrew: _i(j['from_art_crew']),
        collectedDirectly: _i(j['collected_directly']),
        yourTotal: _i(j['your_total']),
        payoutsReceived: _i(j['payouts_received']),
        dueAtMonthEnd: _i(j['due_at_month_end']),
      );
}

class MonthlyStatement {
  final String month;
  final DateTime? generatedAt;
  final StatementTotals totals;
  final List<PartnerTransaction> bookings;
  final List<Payout> payouts;

  const MonthlyStatement({
    required this.month,
    this.generatedAt,
    this.totals = const StatementTotals(),
    this.bookings = const [],
    this.payouts = const [],
  });

  factory MonthlyStatement.fromJson(Map<String, dynamic> j) => MonthlyStatement(
        month: _s(j['month']),
        generatedAt: _dt(j['generated_at']),
        totals: StatementTotals.fromJson(_map(j['totals'])),
        bookings: [for (final b in _maps(j['bookings'])) PartnerTransaction.fromJson(b)],
        payouts: [for (final p in _maps(j['payouts'])) Payout.fromJson(p)],
      );
}

/// Last 12 `YYYY-MM` months in IST, newest first.
List<String> recentStatementMonths({DateTime? now}) {
  final ist = toIst(now ?? DateTime.now());
  return [
    for (var i = 0; i < 12; i++)
      () {
        final d = DateTime(ist.year, ist.month - i, 1);
        return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
      }(),
  ];
}
