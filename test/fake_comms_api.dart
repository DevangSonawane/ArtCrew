// A tiny in-memory Art Crew server for tests: the Phase 5 rules the app
// relies on (notifications, chat, photo uploads, masked calls), shaped like
// PHASE5_API.md.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeCommsApi {
  final calls = <String>[];
  final notifications = <Map<String, dynamic>>[];

  /// thread id → thread JSON (booking_status drives can_send).
  final threads = <String, Map<String, dynamic>>{};

  /// thread id → messages, newest first.
  final messages = <String, List<Map<String, dynamic>>>{};

  /// booking id → status (held bookings have no chat yet).
  final bookings = <String, String>{};

  /// Uploaded photo keys, and whether each PUT carried an auth header.
  final uploaded = <String, bool>{};
  final devices = <String>{};
  final readThreads = <String>[];

  /// What POST /bookings/{id}/call answers: `ok`, or an error code.
  String callMode = 'ok';
  int _n = 0;

  http.Client get client => MockClient(_handle);

  static const _json = {'content-type': 'application/json; charset=utf-8'};
  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status, headers: _json);
  http.Response _err(int status, String code, {Map<String, dynamic>? extra}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': false, 'message': code, 'code': code, ...?extra})), status, headers: _json);

  void addNotification(String id, String type, {bool read = false, Map<String, dynamic> data = const {}}) {
    notifications.insert(0, {
      'id': id,
      'type': type,
      'title': 'Title $id',
      'body': 'Body $id',
      'data': data,
      'read': read,
      'read_at': read ? DateTime.now().toUtc().toIso8601String() : null,
      'created_at': DateTime.now().toUtc().subtract(Duration(minutes: notifications.length)).toIso8601String(),
    });
  }

  void addThread(String id, String bookingId, {String status = 'confirmed', int unread = 0}) {
    bookings[bookingId] = status;
    threads[id] = {
      'id': id,
      'booking': {'id': bookingId, 'code': 'AC$bookingId', 'status': status, 'dates': ['2027-02-14']},
      'other': {'id': 'p-user', 'partner_id': 'p1', 'name': 'Lens Light', 'avatar': null, 'role': 'partner'},
      'last_message': null,
      'unread_count': unread,
      'can_send': status != 'cancelled',
      'image_url_ttl': 3600,
    };
    messages[id] = [];
  }

  Map<String, dynamic> addMessage(String threadId, String text, {bool mine = false, DateTime? at}) {
    final m = {
      'id': 'm${++_n}',
      'thread_id': threadId,
      'sender_id': mine ? 'u1' : 'p-user',
      'is_mine': mine,
      'kind': 'text',
      'text': text,
      'image_url': null,
      'masked': false,
      'created_at': (at ?? DateTime.now()).toUtc().toIso8601String(),
    };
    messages[threadId]!.insert(0, m);
    return m;
  }

  static final _contact = RegExp(r'(\+?\d[\d\s-]{8,}\d)|([\w.+-]+@[\w-]+\.[\w.]+)|([\w.-]+@(upi|ok\w+|ybl|paytm))');

  Future<http.Response> _handle(http.Request r) async {
    // The pre-signed photo upload goes straight to storage.
    if (r.url.host == 'storage.test') {
      uploaded[r.url.path.substring(1)] = r.headers.containsKey('Authorization');
      return http.Response('', 200);
    }
    final path = r.url.path.split('/api/v1').last;
    calls.add('${r.method} $path');
    final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;

    if (path == '/me/devices') {
      if (r.method == 'POST') devices.add(body['fcm_token'] as String);
      if (r.method == 'DELETE') devices.remove(body['fcm_token']);
      return _ok({});
    }

    if (path == '/notifications') {
      final unreadOnly = r.url.queryParameters['unread'] == 'true';
      final list = notifications.where((n) => !unreadOnly || n['read'] != true).toList();
      final unread = notifications.where((n) => n['read'] != true).length;
      return _ok(list, meta: {'page': 1, 'limit': 20, 'total': list.length, 'total_pages': 1, 'unread': unread});
    }
    if (path == '/notifications/read-all') {
      var n = 0;
      for (final x in notifications) {
        if (x['read'] != true) n++;
        x['read'] = true;
      }
      return _ok({'updated': n});
    }
    final nr = RegExp(r'^/notifications/([\w-]+)/read$').firstMatch(path);
    if (nr != null) {
      final n = notifications.where((x) => x['id'] == nr.group(1)).firstOrNull;
      if (n == null) return _err(404, 'NOT_FOUND');
      n['read'] = true;
      return _ok(n);
    }

    final bt = RegExp(r'^/bookings/([\w-]+)/(thread|call)$').firstMatch(path);
    if (bt != null) {
      final status = bookings[bt.group(1)];
      if (status == null) return _err(404, 'NOT_FOUND');
      if (bt.group(2) == 'thread') {
        if (status == 'held' || status == 'expired') return _err(409, 'CHAT_NOT_AVAILABLE');
        final t = threads.values.firstWhere((t) => (t['booking'] as Map)['id'] == bt.group(1));
        return _ok(t);
      }
      return switch (callMode) {
        'ok' => _ok({
            'status': 'connecting',
            'caller_id': '08047112233',
            'message': 'Your phone will ring in a few seconds. Pick up to be connected.',
            'max_minutes': 30,
          }),
        'CALLS_NOT_CONFIGURED' => _err(503, callMode),
        'CALL_TOO_SOON' => _err(429, callMode, extra: {'retry_after': 42}),
        'PHONE_REQUIRED' => _err(422, callMode),
        _ => _err(409, callMode),
      };
    }

    if (path == '/threads') {
      final list = threads.values.toList();
      final unread = list.fold<int>(0, (a, t) => a + (t['unread_count'] as int));
      return _ok(list, meta: {'page': 1, 'limit': 20, 'total': list.length, 'total_pages': 1, 'unread_total': unread});
    }
    final th = RegExp(r'^/threads/([\w-]+)(?:/(messages|uploads|read))?$').firstMatch(path);
    if (th != null) {
      final t = threads[th.group(1)];
      if (t == null) return _err(404, 'NOT_FOUND');
      final id = th.group(1)!;
      switch (th.group(2)) {
        case null:
          return _ok(t);
        case 'read':
          t['unread_count'] = 0;
          readThreads.add(id);
          return _ok({'thread_id': id, 'read_at': DateTime.now().toUtc().toIso8601String()});
        case 'uploads':
          final key = 'chats/${(t['booking'] as Map)['id']}/2027-01-01/p${++_n}.jpg';
          return _ok({
            'upload_url': 'https://storage.test/$key',
            'method': 'PUT',
            'headers': {'Content-Type': body['content_type']},
            'key': key,
            'expires_in': 900,
          });
        case 'messages' when r.method == 'GET':
          final before = DateTime.tryParse(r.url.queryParameters['before'] ?? '');
          final limit = int.parse(r.url.queryParameters['limit'] ?? '30');
          final older = messages[id]!.where((m) => before == null || DateTime.parse(m['created_at'] as String).isBefore(before)).toList();
          return _ok(older.take(limit).toList(), meta: {'limit': limit, 'has_more': older.length > limit});
        case 'messages':
          if (t['can_send'] != true) return _err(409, 'CHAT_CLOSED');
          final text = body['text'] as String?;
          final key = body['image_key'] as String?;
          if ((text == null) == (key == null)) return _err(422, 'VALIDATION_ERROR');
          if (key != null && !uploaded.containsKey(key)) return _err(422, 'VALIDATION_ERROR');
          if (key != null && messages[id]!.any((m) => m['key'] == key)) return _err(409, 'ALREADY_SENT');
          final masked = text != null && _contact.hasMatch(text);
          final m = {
            'id': 'm${++_n}',
            'thread_id': id,
            'sender_id': 'u1',
            'is_mine': true,
            'kind': key == null ? 'text' : 'image',
            'text': text?.replaceAll(_contact, '•••'),
            'image_url': key == null ? null : 'https://storage.test/$key?sig=1',
            'masked': masked,
            'key': ?key,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          };
          messages[id]!.insert(0, m);
          return _ok(m, status: 201);
      }
    }
    return _err(404, 'NOT_FOUND');
  }
}
