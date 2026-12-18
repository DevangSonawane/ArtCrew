// GET /partners/me/payouts: what Art Crew owes the partner now (`due`, per
// completed booking: advance − refunds − commission) and the transfers
// already sent (`payouts`, newest first, with the bank / UPI reference).

String _s(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';
String? _sn(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty || s == '…' ? null : s;
}

int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
List<Map<String, dynamic>> _maps(dynamic v) =>
    [for (final e in (v is List ? v : const [])) if (e is Map) e.map((k, v) => MapEntry('$k', v))];

/// A completed booking Art Crew hasn't paid out yet.
class DueBooking {
  final String id;
  final String code;
  final DateTime? completedAt;
  final int amountDue;
  const DueBooking({required this.id, required this.code, this.completedAt, required this.amountDue});
}

/// A transfer Art Crew sent.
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

  String get methodLabel => switch (method) {
        'bank' => 'Bank transfer',
        'upi' => 'UPI',
        _ => 'Transfer',
      };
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
    payouts: [
      for (final p in _maps(j['payouts']))
        Payout(
          id: _s(p['id']),
          amount: _i(p['amount']),
          method: _s(p['method'], 'bank'),
          reference: _sn(p['reference']),
          note: _sn(p['note']),
          paidAt: _dt(p['paid_at']),
          bookings: [for (final b in _maps(p['bookings'])) (_s(b['id']), _s(b['code']))],
        ),
    ],
    page: (meta?['page'] as num?)?.toInt() ?? page,
    totalPages: (meta?['total_pages'] as num?)?.toInt() ?? 1,
  );
}
