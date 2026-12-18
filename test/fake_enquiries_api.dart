// A tiny in-memory Art Crew server for tests: the enquiry → quotation →
// booking rules of ENQUIRIES_APP_API.md. Payments run in mock mode.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _d(DateTime d) => d.toIso8601String().substring(0, 10);

class FakeEnquiriesApi {
  final enquiries = <String, Map<String, dynamic>>{};
  final quotations = <String, Map<String, dynamic>>{};
  final bookings = <String, Map<String, dynamic>>{};
  final calls = <String>[];
  final bodies = <String, Map<String, dynamic>>{};

  /// Partner ids the client already asked (→ 409 ENQUIRY_EXISTS).
  final asked = <String>{};
  int _n = 1000;

  http.Client get client => MockClient(_handle);

  static final firstDay = DateTime.now().add(const Duration(days: 40));

  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status,
          headers: {'content-type': 'application/json; charset=utf-8'});
  http.Response _err(int status, String code, [Map<String, dynamic> extra = const {}]) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': false, 'message': code, 'code': code, ...extra})), status);

  static Map<String, dynamic> partner(String id, String name) => {
        'id': id,
        'name': name,
        'type': 'freelancer',
        'area': 'Model Town Extension, Ludhiana',
        'avatar': null,
        'rating': 4.8,
        'review_count': 23,
        'verified': true,
      };

  /// Seeds one request to two partners; the first has quoted.
  void seed() {
    final group = 'g1';
    for (final (i, p) in [partner('p1', 'Focus Wedding Photographers Ludhiana'), partner('p2', 'Lens Light Studio & Films')].indexed) {
      final id = 'e${i + 1}';
      enquiries[id] = {
        'id': id,
        'code': 'E${1001 + i}',
        'group_id': group,
        'status': 'open',
        'shoot_type': 'Wedding',
        'dates': [_d(firstDay), _d(firstDay.add(const Duration(days: 1)))],
        'location': 'Hotel Park Plaza, Ferozepur Road, Ludhiana',
        'area': 'Ferozepur Road',
        'guests': 400,
        'budget_min': 80000,
        'budget_max': 150000,
        'details': 'Haldi on the 14th, wedding + reception on the 15th. Candid + traditional, highlight video, 40-page album.',
        'reference_images': <String>[],
        'quotation': null,
        'partner': p,
        'client': {'id': 'u1', 'name': 'Simran Kaur Gill Dhaliwal', 'avatar': null, 'phone': null},
        'crm_status': 'new',
        'notes': <Map<String, dynamic>>[],
        'followups': <Map<String, dynamic>>[],
        'last_activity_at': DateTime.now().toUtc().subtract(Duration(hours: i)).toIso8601String(),
        'created_at': DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String(),
      };
    }
    _quote('e1', {
      'title': 'Wedding: Haldi + Wedding + Reception',
      'items': [
        {'name': 'Candid + traditional photography', 'quantity': 2, 'unit_price': 35000},
        {'name': 'Highlight video', 'description': '4–5 minutes', 'unit_price': 25000},
      ],
      'discount': 10000,
    });
    _quote('e2', {
      'items': [
        {'name': 'Full wedding coverage with drone and same-day edit', 'unit_price': 99000},
      ],
    });
  }

  Map<String, dynamic> _summary(Map<String, dynamic> q) => {
        for (final k in ['id', 'code', 'status', 'total', 'advance', 'valid_until', 'revision', 'updated_at']) k: q[k],
      };

  Map<String, dynamic> _quote(String enquiryId, Map<String, dynamic> body, {String? replace}) {
    final e = enquiries[enquiryId]!;
    final items = [
      for (final i in body['items'] as List)
        {
          'name': i['name'],
          'description': i['description'],
          'quantity': i['quantity'] ?? 1,
          'unit_price': i['unit_price'],
          'amount': (i['quantity'] ?? 1) * (i['unit_price'] as int),
        },
    ];
    final subtotal = items.fold<int>(0, (s, i) => s + (i['amount'] as int));
    final discount = body['discount'] as int? ?? 0;
    final total = subtotal - discount;
    final pct = body['advance_percent'] as int? ?? 30;
    final advance = (total * pct / 100).ceil();
    final id = replace ?? 'q${++_n}';
    final old = quotations[id];
    final q = <String, dynamic>{
      'id': id,
      'code': old?['code'] ?? 'Q$_n',
      'status': 'sent',
      'revision': ((old?['revision'] as int?) ?? 0) + 1,
      'title': body['title'] ?? old?['title'] ?? '',
      'enquiry': {'id': enquiryId, 'code': e['code'], 'shoot_type': e['shoot_type'], 'location': e['location']},
      'partner': e['partner'],
      'client': {'id': 'u1', 'name': 'Simran Kaur Gill Dhaliwal'},
      'dates': body['dates'] ?? e['dates'],
      'start_hour': null,
      'hours': null,
      'end_hour': null,
      'items': items,
      'subtotal': subtotal,
      'discount': discount,
      'total': total,
      'advance_percent': pct,
      'advance': advance,
      'balance': total - advance,
      'valid_until': body['valid_until'] ?? _d(DateTime.now().add(const Duration(days: 7))),
      'terms': body['terms'] ?? 'Edited photos within 30 days.',
      'reject_reason': null,
      'booking': null,
      'can_accept': true,
      'revisions': [
        ...?(old?['revisions'] as List?),
        if (old != null)
          {
            'revision': old['revision'],
            'total': old['total'],
            'advance': old['advance'],
            'discount': old['discount'],
            'items': old['items'],
            'dates': old['dates'],
            'valid_until': old['valid_until'],
            'replaced_at': DateTime.now().toUtc().toIso8601String(),
          },
      ],
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    quotations[id] = q;
    e['status'] = 'quoted';
    e['quotation'] = _summary(q);
    if (e['crm_status'] == 'new') e['crm_status'] = 'contacted';
    return q;
  }

  Map<String, dynamic> _enquiryDetail(Map<String, dynamic> e) => {
        ...e,
        'quotations': [
          for (final q in quotations.values.toList().reversed)
            if ((q['enquiry'] as Map)['id'] == e['id']) _summary(q),
        ],
      };

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path');
    final body = r.bodyBytes.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    bodies['${r.method} $path'] = body;

    if (path == '/enquiries' && r.method == 'POST') {
      final ids = [for (final id in body['partner_ids'] as List) '$id'];
      final dupes = ids.where(asked.contains).toList();
      if (dupes.isNotEmpty) return _err(409, 'ENQUIRY_EXISTS', {'partner_ids': dupes});
      final group = 'g${++_n}';
      final out = <Map<String, dynamic>>[];
      for (final pid in ids) {
        asked.add(pid);
        final id = 'e${++_n}';
        enquiries[id] = {
          'id': id,
          'code': 'E$_n',
          'group_id': group,
          'status': 'open',
          ...body..remove('partner_ids'),
          'quotation': null,
          'partner': partner(pid, 'Partner $pid'),
          'last_activity_at': DateTime.now().toUtc().toIso8601String(),
          'created_at': DateTime.now().toUtc().toIso8601String(),
        };
        out.add(enquiries[id]!);
      }
      return _ok(out, status: 201);
    }
    if (path == '/me/enquiries' || path == '/partners/me/enquiries') {
      return _ok(enquiries.values.toList(), meta: {'page': 1, 'total_pages': 1});
    }
    if (path == '/me/quotations/compare') {
      final ids = r.url.queryParameters['ids']!.split(',');
      return _ok([for (final id in ids) quotations[id]!]);
    }
    if (path == '/partners/me/payouts') {
      return _ok({
        'due': {
          'amount': 5100,
          'bookings': [
            {'id': 'b1', 'code': 'AC1042', 'completed_at': DateTime.now().toUtc().toIso8601String(), 'amount_due': 5100},
          ],
        },
        'payouts': [
          {
            'id': 'po1',
            'amount': 10200,
            'method': 'bank',
            'reference': 'HDFCN52026121712345678',
            'note': null,
            'paid_at': DateTime.now().toUtc().toIso8601String(),
            'bookings': [
              {'id': 'b0', 'code': 'AC1031'},
            ],
          },
        ],
      }, meta: {'page': 1, 'limit': 20, 'total': 1, 'total_pages': 1});
    }
    if (path == '/partners/me/customers') {
      return _ok([
        {'id': 'u1', 'name': 'Simran Kaur Gill Dhaliwal', 'avatar': null, 'phone': '+919876543210', 'enquiries': 2, 'bookings': 2, 'completed': 1, 'repeat_customer': true, 'last_activity_at': DateTime.now().toUtc().toIso8601String()},
        {'id': 'u2', 'name': 'Harman Gill', 'enquiries': 1, 'bookings': 0, 'completed': 0, 'repeat_customer': false},
      ], meta: {'page': 1, 'total_pages': 1});
    }
    if (path == '/payments/mock/pay') {
      final b = bookings[(body['order_id'] as String).split('_').last]!;
      b['status'] = 'confirmed';
      final q = quotations.values.firstWhere((q) => (q['booking'] as Map?)?['id'] == b['id']);
      final e = enquiries[(q['enquiry'] as Map)['id']]!;
      e['status'] = 'booked';
      e['booking_id'] = b['id'];
      e['crm_status'] = 'converted';
      for (final o in enquiries.values) {
        if (o['group_id'] == e['group_id'] && o['id'] != e['id']) o['status'] = 'closed';
      }
      return _ok(b);
    }
    if (path == '/quotations' && r.method == 'POST') {
      final e = enquiries[body['enquiry_id']];
      if (e == null) return _err(404, 'NOT_FOUND');
      if ((e['quotation'] as Map?)?['status'] == 'sent') return _err(409, 'QUOTATION_EXISTS');
      return _ok(_quote(e['id'] as String, body), status: 201);
    }

    var m = RegExp(r'^/partners/me/enquiries/(\w+)(?:/(\w+))?(?:/(\w+)/done)?$').firstMatch(path);
    if (m != null) {
      final e = enquiries[m.group(1)];
      if (e == null) return _err(404, 'NOT_FOUND');
      switch (m.group(2)) {
        case 'notes':
          (e['notes'] as List).add({'id': 'n${++_n}', 'note': body['note'], 'created_at': DateTime.now().toUtc().toIso8601String()});
        case 'followups' when m.group(3) != null:
          for (final f in e['followups'] as List) {
            if (f['id'] == m.group(3)) f['done_at'] = DateTime.now().toUtc().toIso8601String();
          }
        case 'followups':
          (e['followups'] as List).add({'id': 'f${++_n}', 'due_at': body['due_at'], 'note': body['note'], 'done_at': null});
          e['crm_status'] = 'follow_up';
        case 'decline':
          e['status'] = 'declined';
          e['decline_reason'] = body['reason'];
          e['crm_status'] = 'lost';
        case null when r.method == 'PATCH':
          e['crm_status'] = body['crm_status'];
      }
      return _ok(_enquiryDetail(e));
    }
    m = RegExp(r'^/enquiries/(\w+)(?:/(\w+))?$').firstMatch(path);
    if (m != null) {
      final e = enquiries[m.group(1)];
      if (e == null) return _err(404, 'NOT_FOUND');
      if (m.group(2) == 'cancel') {
        if (!const ['open', 'quoted'].contains(e['status'])) return _err(409, 'INVALID_STATUS');
        e['status'] = 'cancelled';
      }
      return _ok(_enquiryDetail(e));
    }
    m = RegExp(r'^/quotations/(\w+)(?:/(\w+))?$').firstMatch(path);
    if (m != null) {
      final q = quotations[m.group(1)];
      if (q == null) return _err(404, 'NOT_FOUND');
      final e = enquiries[(q['enquiry'] as Map)['id']]!;
      switch (m.group(2)) {
        case 'reject':
          q['status'] = 'rejected';
          q['reject_reason'] = body['reason'];
          q['can_accept'] = false;
          e['status'] = 'open';
          e['quotation'] = _summary(q);
        case 'withdraw':
          q['status'] = 'withdrawn';
          q['can_accept'] = false;
          e['status'] = 'open';
          e['quotation'] = _summary(q);
        case 'accept':
          if (q['can_accept'] != true) return _err(409, 'INVALID_STATUS');
          final id = 'b${++_n}';
          bookings[id] = {
            'id': id,
            'code': 'AC$_n',
            'status': 'held',
            'kind': 'quote',
            'partner': q['partner'],
            'client': q['client'],
            'shoot_type': e['shoot_type'],
            'dates': q['dates'],
            'total': q['total'],
            'advance': q['advance'],
            'balance': q['balance'],
            'items': <Map<String, dynamic>>[],
            'hold_expires_at': DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String(),
            'actions': {'pay': true, 'cancel': true},
          };
          q['status'] = 'accepted';
          q['can_accept'] = false;
          q['booking'] = {'id': id, 'code': 'AC$_n', 'status': 'held'};
          return _ok({
            'quotation': q,
            'booking': bookings[id],
            'payment': {'gateway': 'mock', 'mode': 'mock', 'order_id': 'mock_order_$id', 'amount': q['advance'], 'amount_paise': (q['advance'] as int) * 100, 'currency': 'INR'},
          });
        case null when r.method == 'PATCH':
          if (q['status'] != 'sent' && q['status'] != 'expired') return _err(409, 'INVALID_STATUS');
          final merged = {'items': q['items'], 'discount': q['discount'], 'advance_percent': q['advance_percent'], ...body};
          return _ok(_quote(e['id'] as String, merged, replace: q['id'] as String));
      }
      return _ok(q);
    }
    if (path.startsWith('/bookings/')) {
      final b = bookings[path.split('/')[2]];
      return b == null ? _err(404, 'NOT_FOUND') : _ok(b);
    }
    return _err(404, 'NOT_FOUND');
  }
}
