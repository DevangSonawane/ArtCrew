// A tiny in-memory Art Crew server for tests: the Phase 3 booking rules the
// app relies on, shaped like PHASE3_API.md. Payments run in mock mode.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeBookingsApi {
  final bookings = <String, Map<String, dynamic>>{};
  final calls = <String>[];

  /// The next POST /bookings is saved, but its answer never arrives.
  bool dropNextHold = false;
  Future<void> Function()? beforeList;
  int _n = 0;

  http.Client get client => MockClient(_handle);

  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta}), status);
  http.Response _err(int status, String code) =>
      http.Response(jsonEncode({'success': false, 'message': code, 'code': code}), status);

  Map<String, dynamic> _quote(Map<String, dynamic> b) {
    final parts = (b['part_ids'] as List? ?? const []).length;
    final total = parts > 0 ? parts * 10000 : 20000;
    return {
      'items': [
        {'kind': 'package', 'name': 'Package', 'unit_price': parts > 0 ? 0 : total, 'quantity': 1, 'amount': parts > 0 ? 0 : total},
        for (var i = 0; i < parts; i++) {'kind': 'event', 'name': 'Event $i', 'unit_price': 10000, 'quantity': 1, 'amount': 10000},
      ],
      'total': total,
      'advance': (total * 30 / 100).ceil(),
      'balance': total - (total * 30 / 100).ceil(),
      'advance_percent': 30,
    };
  }

  bool _taken(Map<String, dynamic> body) => bookings.values.any((b) =>
      const ['held', 'pending', 'confirmed'].contains(b['status']) &&
      (b['dates'] as List).any((d) => (body['dates'] as List).contains(d)));

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path');
    final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;

    if (path.endsWith('/availability')) {
      final from = DateTime.parse(r.url.queryParameters['from']!);
      final to = DateTime.parse(r.url.queryParameters['to']!);
      return _ok({
        'days': [
          for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1))
            {'date': d.toIso8601String().substring(0, 10), 'available': true, 'busy_hours': [12]},
        ],
      });
    }
    if (path == '/bookings/quote') return _taken(body) ? _err(409, 'SLOT_TAKEN') : _ok(_quote(body));
    if (path == '/bookings' && r.method == 'POST') {
      if (_taken(body)) return _err(409, 'SLOT_TAKEN');
      final id = 'b${++_n}';
      bookings[id] = {
        'id': id,
        'code': 'AC$_n',
        'status': 'held',
        'partner': {'id': body['partner_id'], 'type': 'freelancer', 'name': 'Gurpreet Clicks'},
        'client': {'id': 'u1', 'name': 'Harpreet'},
        'dates': body['dates'],
        'location': body['location'],
        'hold_expires_at': DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String(),
        ..._quote(body),
        'actions': {'pay': true, 'cancel': true},
      };
      if (dropNextHold) {
        dropNextHold = false;
        throw http.ClientException('connection dropped');
      }
      return _ok({
        'booking': bookings[id]!,
        'payment': {'gateway': 'mock', 'order_id': 'mock_order_$id', 'amount': bookings[id]!['advance'], 'amount_paise': 1},
      }, status: 201);
    }
    if (path == '/payments/mock/pay') {
      if (body['outcome'] != 'success') return _err(402, 'PAYMENT_FAILED');
      final b = bookings[(body['order_id'] as String).split('_').last]!;
      b['status'] = 'pending';
      return _ok(b);
    }
    if (path == '/bookings') {
      final snapshot = jsonDecode(jsonEncode(bookings.values.toList())) as Object;
      await beforeList?.call();
      return _ok(snapshot, meta: {'total_pages': 1});
    }
    final m = RegExp(r'^/bookings/(\w+)(?:/(\w+))?$').firstMatch(path);
    final b = bookings[m?.group(1)];
    if (b == null) return _err(404, 'NOT_FOUND');
    switch (m!.group(2)) {
      case 'cancel':
        if (b['status'] == 'completed') return _err(409, 'INVALID_STATUS');
        b['status'] = b['status'] == 'held' ? 'expired' : 'cancelled';
      case 'accept':
        if (b['status'] != 'pending') return _err(409, 'INVALID_STATUS');
        b['status'] = 'confirmed';
    }
    return _ok(b);
  }
}
