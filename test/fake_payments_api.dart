// In-memory Art Crew server for PAYMENTS_APP_API.md tests.
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakePaymentsApi {
  final calls = <String>[];
  final authHeaders = <String, String?>{};
  bool isTeamMember = false;

  http.Client get client => MockClient(_handle);

  static const _json = {'content-type': 'application/json; charset=utf-8'};

  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status, headers: _json);

  http.Response _err(int status, String code, String message) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': false, 'message': message, 'code': code})), status, headers: _json);

  final Map<String, dynamic> summary = {
    'total_paid': 12000,
    'payments': 2,
    'total_refunded': 3000,
    'refunds_in_progress': 2000,
    'refunds_in_progress_count': 1,
  };

  final List<Map<String, dynamic>> payments = [
    {
      'id': 'pay-adv-1',
      'kind': 'advance',
      'amount': 6000,
      'status': 'paid',
      'status_label': 'Paid',
      'method': 'upi',
      'gateway_payment_id': 'pay_PqR7001',
      'gateway_refund_id': null,
      'reason': null,
      'refunded_at': null,
      'expected_by': null,
      'booking': {
        'id': 'b1',
        'code': 'AC1042',
        'status': 'cancelled',
        'dates': ['2026-12-28'],
        'partner': {'id': 'p1', 'name': 'Lens Light Studio', 'type': 'studio'},
        'total': 20000,
        'advance': 6000,
        'balance': 14000,
        'refund_amount': 2000,
      },
      'receipt_url': '/api/v1/payments/pay-adv-1/receipt',
      'created_at': '2026-12-18T10:00:00.000Z',
    },
    {
      'id': 'pay-ref-1',
      'kind': 'refund',
      'amount': 2000,
      'status': 'pending',
      'status_label': 'Refund on the way',
      'method': null,
      'gateway_payment_id': 'pay_PqR7001',
      'gateway_refund_id': 'rfnd_Kx9001',
      'reason': 'Booking cancelled',
      'refunded_at': null,
      'expected_by': '2025-01-10', // past date so delayed prompt appears
      'booking': {
        'id': 'b1',
        'code': 'AC1042',
        'status': 'cancelled',
        'dates': ['2026-12-28'],
        'partner': {'id': 'p1', 'name': 'Lens Light Studio', 'type': 'studio'},
        'total': 20000,
        'advance': 6000,
        'balance': 14000,
        'refund_amount': 2000,
      },
      'receipt_url': '/api/v1/payments/pay-ref-1/receipt',
      'created_at': '2026-12-18T15:40:03.000Z',
    },
    {
      'id': 'pay-fail-1',
      'kind': 'advance',
      'amount': 5000,
      'status': 'failed',
      'status_label': 'Payment failed, no money was taken',
      'method': 'card',
      'gateway_payment_id': null,
      'gateway_refund_id': null,
      'reason': null,
      'refunded_at': null,
      'expected_by': null,
      'booking': {
        'id': 'b2',
        'code': 'AC1043',
        'status': 'expired',
        'dates': ['2026-12-30'],
        'partner': {'id': 'p1', 'name': 'Lens Light Studio', 'type': 'studio'},
      },
      'receipt_url': null,
      'created_at': '2026-12-17T09:00:00.000Z',
    },
  ];

  final Map<String, dynamic> earningsSummary = {
    'month': '2026-12',
    'this_month': {
      'bookings': 3,
      'business_value': 60000,
      'commission': 6000,
      'refunded': 0,
      'from_art_crew': 12000,
      'collected_directly': 42000,
      'your_total': 54000,
    },
    'all_time': {
      'bookings': 41,
      'business_value': 812000,
      'commission': 81200,
      'refunded': 4000,
      'from_art_crew': 158400,
      'collected_directly': 568400,
      'your_total': 726800,
    },
    'due_now': {'bookings': 2, 'amount': 8000},
    'upcoming': {'bookings': 4, 'from_art_crew': 16000, 'your_total': 72000},
    'paid_out': {
      'payouts': 12,
      'amount': 150400,
      'last_payout': {
        'id': 'po-12',
        'amount': 10200,
        'method': 'bank',
        'reference': 'HDFCN52026121712345678',
        'paid_at': '2026-12-17T10:00:00.000Z',
      },
    },
    'monthly': [
      for (var m = 1; m <= 12; m++)
        {
          'month': '2026-${m.toString().padLeft(2, '0')}',
          'bookings': m == 12 ? 3 : 2,
          'business_value': m == 12 ? 60000 : 38000,
          'your_total': m == 12 ? 54000 : 34200,
          'from_art_crew': m == 12 ? 12000 : 7600,
        },
    ],
  };

  final List<Map<String, dynamic>> transactions = [
    {
      'id': 'b10',
      'code': 'AC1042',
      'status': 'completed',
      'kind': 'day',
      'shoot_type': 'Wedding',
      'dates': ['2026-12-12'],
      'client_name': 'Aman Gill',
      'total': 20000,
      'advance': 6000,
      'refund_amount': 0,
      'commission': 2000,
      'commission_percent': 10,
      'net_payable': 4000,
      'balance': 14000,
      'your_total': 18000,
      'payout_status': 'paid',
      'payout': {
        'id': 'po-12',
        'method': 'bank',
        'reference': 'HDFCN52026121712345678',
        'paid_at': '2026-12-17T10:00:00.000Z',
      },
      'paid_at': '2026-12-10T10:00:00.000Z',
      'completed_at': '2026-12-12T18:00:00.000Z',
      'cancelled_at': null,
    },
    {
      'id': 'b11',
      'code': 'AC1049',
      'status': 'completed',
      'kind': 'day',
      'shoot_type': 'Pre-wedding',
      'dates': ['2026-12-15'],
      'client_name': 'Noor Sandhu',
      'total': 15000,
      'advance': 4500,
      'refund_amount': 0,
      'commission': 1500,
      'commission_percent': 10,
      'net_payable': 3000,
      'balance': 10500,
      'your_total': 13500,
      'payout_status': 'due',
      'payout': null,
      'paid_at': '2026-12-11T10:00:00.000Z',
      'completed_at': '2026-12-15T18:00:00.000Z',
      'cancelled_at': null,
    },
  ];

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path${r.url.hasQuery ? '?${r.url.query}' : ''}');
    authHeaders['${r.method} $path'] = r.headers['Authorization'];

    if (isTeamMember && path.startsWith('/partners/me/')) {
      return _err(403, 'FORBIDDEN', 'Only vendor owners can view money and payouts.');
    }

    // Client endpoints
    if (path == '/me/payments/summary') return _ok(summary);

    if (path == '/me/payments' || path == '/me/refunds') {
      final from = r.url.queryParameters['from'];
      final to = r.url.queryParameters['to'];
      if (from != null && to != null && to.compareTo(from) < 0) {
        return _err(422, 'VALIDATION_ERROR', 'End date cannot be before start date.');
      }
      final kind = path == '/me/refunds' ? 'refund' : r.url.queryParameters['kind'];
      final status = r.url.queryParameters['status'];
      final list = payments.where((p) {
        if (kind != null && kind.isNotEmpty && p['kind'] != kind) return false;
        if (status != null && status.isNotEmpty && p['status'] != status) return false;
        return true;
      }).toList();
      return _ok(list, meta: {'page': 1, 'limit': 20, 'total': list.length, 'total_pages': 1});
    }

    final payDetail = RegExp(r'^/me/payments/([\w-]+)$').firstMatch(path);
    if (payDetail != null) {
      final id = payDetail.group(1);
      final found = payments.where((p) => p['id'] == id).firstOrNull;
      if (found == null) return _err(404, 'NOT_FOUND', 'Payment not found.');
      final related = payments.where((p) => p['id'] != id && (p['booking'] as Map?)?['id'] == (found['booking'] as Map?)?['id']).toList();
      return _ok({...found, 'related': related});
    }

    final receiptMatch = RegExp(r'^/payments/([\w-]+)/receipt$').firstMatch(path);
    if (receiptMatch != null) {
      final id = receiptMatch.group(1);
      final found = payments.where((p) => p['id'] == id).firstOrNull;
      if (found == null) return _err(404, 'NOT_FOUND', 'Payment not found.');
      if (found['status'] == 'failed') return _err(409, 'INVALID_STATUS', 'No receipt for failed payments.');
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4 receipt $id'));
      return http.Response.bytes(bytes, 200, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'attachment; filename="receipt-AC1042-A.pdf"',
      });
    }

    // Partner endpoints
    if (path == '/partners/me/earnings/summary') return _ok(earningsSummary);

    if (path == '/partners/me/earnings') {
      return _ok({
        'commission_percent': 10,
        'bookings': 3,
        'completed': 2,
        'cancelled': 0,
        'booking_value': 60000,
        'advance_collected': 18000,
        'commission': 6000,
        'payout_from_platform': 12000,
        'balance_to_collect': 42000,
      });
    }

    if (path == '/partners/me/transactions') {
      final st = r.url.queryParameters['payout_status'];
      final list = transactions.where((t) => st == null || st.isEmpty || t['payout_status'] == st).toList();
      return _ok(list, meta: {'page': 1, 'limit': 20, 'total': list.length, 'total_pages': 1});
    }

    if (path == '/partners/me/payouts') {
      return _ok({
        'due': {
          'amount': 3000,
          'bookings': [
            {'id': 'b11', 'code': 'AC1049', 'completed_at': '2026-12-15T18:00:00.000Z', 'amount_due': 3000},
          ],
        },
        'payouts': [
          {
            'id': 'po-12',
            'amount': 10200,
            'method': 'bank',
            'reference': 'HDFCN52026121712345678',
            'note': 'December batch',
            'paid_at': '2026-12-17T10:00:00.000Z',
            'bookings': [
              {'id': 'b10', 'code': 'AC1042'},
            ],
          },
        ],
      }, meta: {'page': 1, 'limit': 20, 'total': 1, 'total_pages': 1});
    }

    final payoutDetail = RegExp(r'^/partners/me/payouts/([\w-]+)$').firstMatch(path);
    if (payoutDetail != null) {
      final id = payoutDetail.group(1);
      if (id != 'po-12') return _err(404, 'NOT_FOUND', 'Payout not found.');
      return _ok({
        'id': 'po-12',
        'amount': 10200,
        'method': 'bank',
        'reference': 'HDFCN52026121712345678',
        'note': 'December batch',
        'paid_at': '2026-12-17T10:00:00.000Z',
        'bookings': [
          {
            'id': 'b10',
            'code': 'AC1042',
            'client_name': 'Aman Gill',
            'completed_at': '2026-12-12T18:00:00.000Z',
            'dates': ['2026-12-12'],
            'total': 20000,
            'advance': 6000,
            'refund_amount': 0,
            'commission': 2000,
            'amount': 4000,
          },
        ],
      });
    }

    if (path == '/partners/me/statements') {
      final month = r.url.queryParameters['month'] ?? '2026-12';
      final format = r.url.queryParameters['format'] ?? 'pdf';
      if (month == '2099-01') return _err(422, 'VALIDATION_ERROR', 'Month cannot be in the future.');
      if (format == 'json') {
        return _ok({
          'month': month,
          'generated_at': '2026-12-21T07:00:00.000Z',
          'totals': {
            'bookings': 2,
            'business_value': 35000,
            'refunded': 0,
            'commission': 3500,
            'from_art_crew': 7000,
            'collected_directly': 24500,
            'your_total': 31500,
            'payouts_received': 10200,
            'due_at_month_end': 3000,
          },
          'bookings': transactions,
          'payouts': [
            {
              'id': 'po-12',
              'amount': 10200,
              'method': 'bank',
              'reference': 'HDFCN52026121712345678',
              'note': null,
              'paid_at': '2026-12-17T10:00:00.000Z',
              'booking_codes': ['AC1042'],
            },
          ],
        });
      }
      if (format == 'xlsx') {
        return http.Response.bytes(Uint8List.fromList([0x50, 0x4B, 0x03, 0x04]), 200, headers: {
          'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'content-disposition': 'attachment; filename="statement-$month.xlsx"',
        });
      }
      return http.Response.bytes(Uint8List.fromList(utf8.encode('%PDF-1.4 statement $month')), 200, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'attachment; filename="statement-$month.pdf"',
      });
    }

    return _err(404, 'NOT_FOUND', 'Unknown path $path');
  }
}
