// In-memory Art Crew server for Support tests (SUPPORT_APP_API.md).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeSupportApi {
  final calls = <String>[];
  final tickets = <Map<String, dynamic>>[];
  final disputes = <Map<String, dynamic>>[];
  final lastBodies = <String, Map<String, dynamic>>{};

  /// key -> whether PUT included Authorization header (should always be false).
  final uploadedAuthHeaders = <String, bool>{};

  int _seq = 1000;
  int _disputeSeq = 1000;
  int _msgSeq = 1;
  bool forbidden = false;
  bool rejectAttachments = false;
  bool disputeWindowClosed = false;

  http.Client get client => MockClient(_handle);

  static const _json = {'content-type': 'application/json; charset=utf-8'};

  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status, headers: _json);

  http.Response _err(int status, String code, String message, {List<Map<String, String>>? errors}) => http.Response.bytes(
        utf8.encode(jsonEncode({'success': false, 'message': message, 'code': code, 'errors': ?errors})),
        status,
        headers: _json,
      );

  Map<String, dynamic> seedDispute({
    String id = 'd1',
    String code = 'D1001',
    String status = 'open',
    String category = 'late',
    String description = 'The photographer arrived 2 hours late and missed the haldi ceremony.',
    String raisedByRole = 'client',
    bool raisedByMe = true,
    Map<String, dynamic>? booking,
    String? resolution,
    int refundAmount = 0,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    final d = <String, dynamic>{
      'id': id,
      'code': code,
      'status': status,
      'category': category,
      'description': description,
      'raised_by_role': raisedByRole,
      'raised_by_me': raisedByMe,
      'booking': booking ??
          {
            'id': 'b1',
            'code': 'AC1042',
            'status': 'completed',
            'dates': ['2026-12-14'],
          },
      'resolution': resolution,
      'refund_amount': refundAmount,
      'closed_at': status == 'resolved' || status == 'rejected' ? now : null,
      'created_at': now,
      'updated_at': now,
    };
    disputes.insert(0, d);
    return d;
  }

  Map<String, dynamic> seedTicket({
    String id = 't1',
    String code = 'T1001',
    String category = 'payment',
    String subject = 'Money deducted, booking unpaid',
    String status = 'open',
    String priority = 'high',
    Map<String, dynamic>? booking,
    bool unread = false,
    bool canReopen = false,
    bool canRate = false,
    int? satisfactionRating,
    String lastMessageBy = 'user',
    List<Map<String, dynamic>>? messages,
    DateTime? lastMessageAt,
  }) {
    final now = (lastMessageAt ?? DateTime.now()).toUtc().toIso8601String();
    final t = <String, dynamic>{
      'id': id,
      'code': code,
      'category': category,
      'subject': subject,
      'status': status,
      'priority': priority,
      'booking': booking,
      'last_message_at': now,
      'last_message_by': lastMessageBy,
      'resolved_at': status == 'resolved' || status == 'closed' ? now : null,
      'closed_at': status == 'closed' ? now : null,
      'satisfaction_rating': satisfactionRating,
      'created_at': now,
      'unread': unread,
      'can_reopen': canReopen,
      'can_rate': canRate,
      'messages': messages ??
          [
            {
              'id': 'm${_msgSeq++}',
              'author_role': 'user',
              'author': {'id': 'u1', 'name': 'Simran Kaur'},
              'body': 'Paid by UPI at 4:10 pm.',
              'attachments': <Map<String, dynamic>>[],
              'created_at': now,
            },
          ],
    };
    tickets.removeWhere((x) => x['id'] == id);
    tickets.add(t);
    return t;
  }

  Map<String, dynamic> _summary(Map<String, dynamic> t) => Map<String, dynamic>.from(t)..remove('messages');

  Future<http.Response> _handle(http.Request r) async {
    if (r.url.host == 'storage.test') {
      uploadedAuthHeaders[r.url.path.substring(1)] = r.headers.containsKey('Authorization');
      return http.Response('', 200);
    }

    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path');
    final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;

    if (forbidden && path.startsWith('/tickets')) {
      return _err(403, 'FORBIDDEN', 'Staff accounts cannot raise tickets.');
    }

    if (r.method == 'POST' && path == '/tickets/uploads') {
      final files = body['files'] as List? ?? const [];
      final out = <Map<String, dynamic>>[];
      for (var i = 0; i < files.length; i++) {
        final f = files[i] as Map;
        final ct = '${f['content_type']}';
        final sz = (f['size_bytes'] as num).toInt();
        if (sz > 10 * 1024 * 1024) {
          return _err(422, 'FILE_TOO_LARGE', 'File over 10 MB.');
        }
        final ext = ct == 'application/pdf' ? 'pdf' : 'png';
        final key = 'tickets/u1/2026-12-21/file-$i-${++_msgSeq}.$ext';
        out.add({
          'upload_url': 'https://storage.test/$key',
          'method': 'PUT',
          'headers': {'Content-Type': ct},
          'key': key,
          'expires_in': 900,
        });
      }
      return _ok(out);
    }

    if (r.method == 'POST' && path == '/tickets') {
      if (rejectAttachments) {
        return _err(422, 'INVALID_ATTACHMENTS', 'Invalid attachment', errors: [
          {'field': 'attachments', 'message': 'File not uploaded yet'},
        ]);
      }
      final openCount = tickets.where((t) => const {'open', 'in_progress', 'waiting_on_user'}.contains(t['status'])).length;
      if (openCount >= 5) {
        return _err(409, 'TOO_MANY_OPEN', 'You already have 5 open tickets. Close one before raising another.');
      }
      final subject = '${body['subject'] ?? ''}';
      final desc = '${body['description'] ?? ''}';
      if (subject.length < 5) {
        return _err(422, 'VALIDATION_ERROR', 'Subject is too short.', errors: [
          {'field': 'subject', 'message': 'Subject must be 5–150 characters.'},
        ]);
      }
      if (desc.length < 10) {
        return _err(422, 'VALIDATION_ERROR', 'Description is too short.', errors: [
          {'field': 'description', 'message': 'Description must be 10–4000 characters.'},
        ]);
      }
      final id = 't${++_seq}';
      final code = 'T$_seq';
      final atts = [
        for (final k in (body['attachments'] as List? ?? const []))
          {'content_type': '$k'.endsWith('.pdf') ? 'application/pdf' : 'image/png', 'url': 'https://storage.test/$k?signed=1'},
      ];
      final now = DateTime.now().toUtc().toIso8601String();
      final t = seedTicket(
        id: id,
        code: code,
        category: '${body['category'] ?? 'other'}',
        subject: subject,
        status: 'open',
        booking: body['booking_id'] != null ? {'id': '${body['booking_id']}', 'code': 'AC2412', 'status': 'confirmed'} : null,
        messages: [
          {
            'id': 'm${++_msgSeq}',
            'author_role': 'user',
            'author': {'id': 'u1', 'name': 'Simran Kaur'},
            'body': desc,
            'attachments': atts,
            'created_at': now,
          },
        ],
      );
      return _ok(t, status: 201);
    }

    if (r.method == 'GET' && path == '/me/tickets') {
      final status = r.url.queryParameters['status'];
      final filtered = tickets
          .where((t) => status == null || status.isEmpty || t['status'] == status)
          .map(_summary)
          .toList()
        ..sort((a, b) => '${b['last_message_at']}'.compareTo('${a['last_message_at']}'));
      return _ok(filtered, meta: {'page': 1, 'limit': 20, 'total': filtered.length, 'total_pages': 1});
    }

    final detailMatch = RegExp(r'^/tickets/([\w-]+)$').firstMatch(path);
    if (r.method == 'GET' && detailMatch != null) {
      final t = tickets.where((x) => x['id'] == detailMatch.group(1)).firstOrNull;
      if (t == null) return _err(404, 'NOT_FOUND', 'Ticket not found.');
      t['unread'] = false;
      return _ok(t);
    }

    final actionMatch = RegExp(r'^/tickets/([\w-]+)/(messages|close|reopen|feedback)$').firstMatch(path);
    if (r.method == 'POST' && actionMatch != null) {
      final t = tickets.where((x) => x['id'] == actionMatch.group(1)).firstOrNull;
      if (t == null) return _err(404, 'NOT_FOUND', 'Ticket not found.');
      final action = actionMatch.group(2);
      final now = DateTime.now().toUtc().toIso8601String();
      final msgs = t['messages'] as List<Map<String, dynamic>>;

      if (action == 'messages') {
        if (t['status'] == 'closed') {
          return _err(409, 'INVALID_STATUS', 'Cannot reply to a closed ticket.');
        }
        if (t['status'] == 'resolved') {
          t['status'] = 'open';
          t['can_reopen'] = false;
        }
        final atts = [
          for (final k in (body['attachments'] as List? ?? const []))
            {'content_type': '$k'.endsWith('.pdf') ? 'application/pdf' : 'image/png', 'url': 'https://storage.test/$k?signed=1'},
        ];
        msgs.add({
          'id': 'm${++_msgSeq}',
          'author_role': 'user',
          'author': {'id': 'u1', 'name': 'Simran Kaur'},
          'body': body['body'],
          'attachments': atts,
          'created_at': now,
        });
        t['last_message_at'] = now;
        t['last_message_by'] = 'user';
        return _ok(t);
      }

      if (action == 'close') {
        if (t['status'] == 'closed') {
          return _err(409, 'INVALID_STATUS', 'Ticket is already closed.');
        }
        t['status'] = 'closed';
        t['closed_at'] = now;
        t['can_rate'] = t['satisfaction_rating'] == null;
        msgs.add({
          'id': 'm${++_msgSeq}',
          'author_role': 'system',
          'author': null,
          'body': 'Closed by the user',
          'attachments': <Map<String, dynamic>>[],
          'created_at': now,
        });
        t['last_message_at'] = now;
        t['last_message_by'] = 'system';
        return _ok(t);
      }

      if (action == 'reopen') {
        if (t['can_reopen'] != true) {
          return _err(409, 'INVALID_STATUS', 'Ticket can no longer be reopened.');
        }
        t['status'] = 'open';
        t['can_reopen'] = false;
        final reason = body['reason'] as String?;
        msgs.add({
          'id': 'm${++_msgSeq}',
          'author_role': 'system',
          'author': null,
          'body': reason == null || reason.isEmpty ? 'Reopened by the user' : 'Reopened: $reason',
          'attachments': <Map<String, dynamic>>[],
          'created_at': now,
        });
        t['last_message_at'] = now;
        return _ok(t);
      }

      if (action == 'feedback') {
        if (t['satisfaction_rating'] != null) {
          return _err(409, 'ALREADY_RATED', 'You already rated this ticket.');
        }
        if (t['can_rate'] != true) {
          return _err(409, 'INVALID_STATUS', 'You can only rate solved or closed tickets.');
        }
        t['satisfaction_rating'] = body['rating'];
        t['can_rate'] = false;
        return _ok(t);
      }
    }

    // Section 8: Disputes
    final createDisputeMatch = RegExp(r'^/bookings/([\w-]+)/disputes$').firstMatch(path);
    if (r.method == 'POST' && createDisputeMatch != null) {
      final bid = createDisputeMatch.group(1)!;
      lastBodies['POST $path'] = body;
      if (disputeWindowClosed) {
        return _err(409, 'DISPUTE_WINDOW_CLOSED', 'You can only open a dispute within 30 days of the shoot.');
      }
      final existing = disputes.where((d) => (d['booking'] as Map?)?['id'] == bid && d['raised_by_me'] == true && (d['status'] == 'open' || d['status'] == 'in_review')).firstOrNull;
      if (existing != null) {
        return _err(409, 'DISPUTE_EXISTS', 'You already have an open dispute on this booking.');
      }
      final desc = '${body['description'] ?? ''}'.trim();
      if (desc.length < 20 || desc.length > 2000) {
        return _err(422, 'VALIDATION_ERROR', 'Validation failed', errors: [
          {'field': 'description', 'message': 'Must be 20–2000 characters.'},
        ]);
      }
      final d = seedDispute(
        id: 'd${disputes.length + 1}',
        code: 'D${++_disputeSeq}',
        category: '${body['category'] ?? 'other'}',
        description: desc,
        booking: {'id': bid, 'code': 'AC$bid', 'status': 'completed', 'dates': ['2026-12-14']},
      );
      return _ok(d, status: 201);
    }

    if (r.method == 'GET' && path == '/disputes') {
      final page = int.tryParse(r.url.queryParameters['page'] ?? '') ?? 1;
      final limit = int.tryParse(r.url.queryParameters['limit'] ?? '') ?? 20;
      final total = disputes.length;
      final totalPages = total == 0 ? 1 : (total / limit).ceil();
      final slice = disputes.skip((page - 1) * limit).take(limit).toList();
      return _ok(slice, meta: {'page': page, 'limit': limit, 'total': total, 'total_pages': totalPages});
    }

    final disputeMatch = RegExp(r'^/disputes/([\w-]+)$').firstMatch(path);
    if (r.method == 'GET' && disputeMatch != null) {
      final id = disputeMatch.group(1)!;
      final d = disputes.where((x) => x['id'] == id).firstOrNull;
      if (d == null) return _err(404, 'NOT_FOUND', 'Dispute not found.');
      return _ok(d);
    }

    return _err(404, 'NOT_FOUND', 'Unknown path $path');
  }
}
