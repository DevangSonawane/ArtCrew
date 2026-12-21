// In-memory Art Crew server for SET5_APP_API.md tests.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeSet5Api {
  final calls = <String>[];
  final authHeaders = <String, String?>{};
  final lastBodies = <String, Map<String, dynamic>>{};

  String? appleErrorCode;
  bool googleSignIn = false;
  bool appleSignIn = false;
  bool limitReached = false;
  bool alreadyReported = false;
  bool ownReview = false;

  final List<Map<String, dynamic>> myReviews = [
    {
      'id': 'rev-1',
      'name': 'Harpreet',
      'avatar': null,
      'rating': 5,
      'text': 'Lovely candid shots, delivered on time.',
      'when': '2026-12-18T10:00:00.000Z',
      'reply': null,
      'can_edit_reply': false,
    },
    {
      'id': 'rev-2',
      'name': 'Aman',
      'avatar': null,
      'rating': 4,
      'text': 'Great lighting and punctual.',
      'when': '2026-12-15T10:00:00.000Z',
      'reply': {
        'text': 'Thank you Aman!',
        'at': '2026-12-16T08:00:00.000Z',
        'edited_at': '2026-12-16T09:00:00.000Z',
      },
      'can_edit_reply': true,
    },
  ];

  final List<Map<String, dynamic>> shortlists = [
    {
      'id': 'sl-1',
      'name': 'Wedding photographers',
      'event_date': '2027-02-14',
      'category': 'wedding',
      'share': null,
      'partner_count': 1,
      'preview_avatars': <String>[],
      'partners': [
        {
          'partner': {
            'id': 'p1',
            'type': 'studio',
            'display_name': 'Lens Light Studio',
            'area': 'Sarabha Nagar',
            'rating': 4.8,
            'review_count': 12,
            'hourly_rate': 2500,
          },
          'note': 'Loved their candids',
          'added_at': '2026-12-20T10:00:00.000Z',
          'votes': {
            'up': 2,
            'down': 0,
            'list': <Map<String, dynamic>>[
              {'name': 'Mummy', 'vote': 'up', 'comment': 'Lovely albums', 'at': '2026-12-20T11:00:00.000Z'},
            ],
          },
        },
      ],
    },
  ];

  final Map<String, dynamic> enquiryThread = {
    'id': 'th-enq-1',
    'kind': 'enquiry',
    'booking': null,
    'enquiry': {
      'id': 'enq-1',
      'code': 'E1007',
      'status': 'open',
      'shoot_type': 'Wedding',
      'dates': ['2027-02-14'],
    },
    'other': {'id': 'u-p1', 'partner_id': 'p1', 'name': 'Lens Light Studio', 'avatar': null, 'role': 'partner'},
    'last_message': null,
    'unread_count': 0,
    'can_send': true,
    'image_url_ttl': 3600,
  };

  http.Client get client => MockClient(_handle);

  static const _json = {'content-type': 'application/json; charset=utf-8'};
  http.Response _ok(Object data, {int status = 200, Map<String, dynamic>? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status, headers: _json);
  http.Response _err(int status, String code, String message) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': false, 'message': message, 'code': code})), status, headers: _json);

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path.split('/api/v1').last;
    final key = '${r.method} $path';
    calls.add('$key${r.url.hasQuery ? '?${r.url.query}' : ''}');
    authHeaders[key] = r.headers['Authorization'];
    final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    lastBodies[key] = body;

    // Part 4: Auth config, Apple & Google Sign-in
    if (r.method == 'GET' && path == '/auth/config') {
      return _ok({
        'password_login': true,
        'signup_phone_otp_required': false,
        'phone_otp_available': false,
        'google_sign_in': googleSignIn,
        'apple_sign_in': appleSignIn,
      });
    }
    if (r.method == 'POST' && (path == '/auth/apple' || path == '/auth/google')) {
      final isApple = path == '/auth/apple';
      if (isApple && appleErrorCode != null) {
        final status = switch (appleErrorCode) {
          'APPLE_EMAIL_REQUIRED' => 400,
          'INVALID_APPLE_TOKEN' => 401,
          'APPLE_NOT_CONFIGURED' => 501,
          _ => 403,
        };
        return _err(status, appleErrorCode!, 'Error $appleErrorCode');
      }
      return _ok({
        'user': {
          'id': isApple ? 'u-apple' : 'u-google',
          'name': body['name'] ?? (isApple ? 'Apple User' : 'Google User'),
          'email': isApple ? 'priv@privaterelay.appleid.com' : 'simran@gmail.com',
          'role': body['role'] == 'partner' ? 'vendor_owner' : 'customer',
        },
        if (body['role'] == 'partner') 'partner': {'id': 'p-new', 'type': body['partner_type'] ?? 'studio', 'status': 'draft'},
        'tokens': {'access_token': 'acc-social', 'refresh_token': 'ref-social'},
        'is_new_user': true,
      }, status: 201);
    }

    // Part 1: Reviews
    if (r.method == 'GET' && path == '/partners/me/reviews') {
      final rep = r.url.queryParameters['replied'];
      final list = myReviews.where((rv) {
        if (rep == 'false') return rv['reply'] == null;
        if (rep == 'true') return rv['reply'] != null;
        return true;
      }).toList();
      return _ok(list, meta: {'page': 1, 'limit': 20, 'total': list.length, 'total_pages': 1});
    }

    final revReply = RegExp(r'^/reviews/([\w-]+)/reply$').firstMatch(path);
    if (revReply != null) {
      final rv = myReviews.where((x) => x['id'] == revReply.group(1)).firstOrNull;
      if (rv == null) return _err(404, 'NOT_FOUND', 'Review not found.');
      if (r.method == 'POST') {
        if (rv['reply'] != null) return _err(409, 'ALREADY_REPLIED', 'Already replied.');
        rv['reply'] = {'text': body['text'], 'at': DateTime.now().toUtc().toIso8601String(), 'edited_at': null};
        rv['can_edit_reply'] = true;
      } else if (r.method == 'PATCH') {
        if (rv['can_edit_reply'] != true) return _err(409, 'EDIT_WINDOW_CLOSED', 'Edit window closed.');
        rv['reply'] = {
          'text': body['text'],
          'at': (rv['reply'] as Map)['at'],
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        };
      } else if (r.method == 'DELETE') {
        rv['reply'] = null;
        rv['can_edit_reply'] = false;
      }
      return _ok({
        'review_id': rv['id'],
        'rating': rv['rating'],
        'text': rv['text'],
        'reply': rv['reply'],
        'can_edit_reply': rv['can_edit_reply'],
      });
    }

    final revReport = RegExp(r'^/reviews/([\w-]+)/report$').firstMatch(path);
    if (r.method == 'POST' && revReport != null) {
      if (ownReview) return _err(409, 'OWN_REVIEW', 'You cannot report your own review.');
      if (alreadyReported) return _err(409, 'ALREADY_REPORTED', 'Already reported.');
      return _ok({'review_id': revReport.group(1), 'reported': true}, status: 201);
    }

    // Part 2: Enquiry chat
    if (r.method == 'GET' && (path == '/enquiries/enq-1' || path == '/partners/me/enquiries/enq-1')) {
      return _ok({
        'id': 'enq-1',
        'code': 'E1007',
        'group_id': 'g1',
        'status': 'open',
        'shoot_type': 'Wedding',
        'dates': ['2027-02-14'],
        'partner': {'id': 'p1', 'name': 'Lens Light Studio', 'type': 'studio'},
        'client': {'id': 'u1', 'name': 'Simran Kaur'},
      });
    }
    final enqThread = RegExp(r'^/enquiries/([\w-]+)/thread$').firstMatch(path);
    if (r.method == 'GET' && enqThread != null) {
      return _ok(enquiryThread);
    }
    if (r.method == 'GET' && path == '/threads') {
      return _ok([enquiryThread], meta: {'page': 1, 'limit': 20, 'total': 1, 'total_pages': 1, 'unread_total': 0});
    }
    if (r.method == 'GET' && path == '/threads/th-enq-1/messages') {
      return _ok(<Map<String, dynamic>>[], meta: {'has_more': false});
    }
    if (r.method == 'POST' && path == '/threads/th-enq-1/read') {
      return _ok({'read_at': DateTime.now().toUtc().toIso8601String()});
    }

    // Part 3: Shortlists
    if (r.method == 'GET' && path == '/me/shortlists') {
      return _ok(shortlists);
    }
    if (r.method == 'POST' && path == '/me/shortlists') {
      if (limitReached) return _err(409, 'LIMIT_REACHED', 'Up to 20 shortlists allowed.');
      final sl = <String, dynamic>{
        'id': 'sl-${shortlists.length + 1}',
        'name': body['name'],
        'event_date': body['event_date'],
        'category': body['category'],
        'share': null,
        'partner_count': 0,
        'preview_avatars': <String>[],
        'partners': <Map<String, dynamic>>[],
      };
      shortlists.insert(0, sl);
      return _ok(sl, status: 201);
    }

    final slShare = RegExp(r'^/me/shortlists/([\w-]+)/share$').firstMatch(path);
    if (slShare != null) {
      final sl = shortlists.where((x) => x['id'] == slShare.group(1)).firstOrNull;
      if (sl == null) return _err(404, 'NOT_FOUND', 'Shortlist not found.');
      if (r.method == 'POST') {
        sl['share'] ??= {
          'code': 'k7Hq2mPx9a',
          'url': 'https://api.tangoproduction.in/api/v1/public/shortlists/k7Hq2mPx9a',
          'web_path': '/s/k7Hq2mPx9a',
          'shared_at': DateTime.now().toUtc().toIso8601String(),
        };
        return _ok(sl['share']!);
      }
      if (r.method == 'DELETE') {
        sl['share'] = null;
        return _ok({});
      }
    }

    final slPartner = RegExp(r'^/me/shortlists/([\w-]+)/partners/([\w-]+)$').firstMatch(path);
    if (slPartner != null) {
      final sl = shortlists.where((x) => x['id'] == slPartner.group(1)).firstOrNull;
      if (sl == null) return _err(404, 'NOT_FOUND', 'Shortlist not found.');
      final pid = slPartner.group(2)!;
      final list = sl['partners'] as List<Map<String, dynamic>>;
      if (r.method == 'PUT') {
        final idx = list.indexWhere((e) => (e['partner'] as Map)['id'] == pid);
        if (idx >= 0) {
          if (body.containsKey('note')) list[idx]['note'] = body['note'];
        } else {
          list.add({
            'partner': {'id': pid, 'type': 'studio', 'display_name': 'Studio $pid', 'area': 'Ludhiana', 'rating': 4.9, 'review_count': 5},
            'note': body['note'],
            'added_at': DateTime.now().toUtc().toIso8601String(),
            'votes': {'up': 0, 'down': 0, 'list': <Map<String, dynamic>>[]},
          });
        }
        sl['partner_count'] = list.length;
        return _ok(sl);
      }
      if (r.method == 'DELETE') {
        list.removeWhere((e) => (e['partner'] as Map)['id'] == pid);
        sl['partner_count'] = list.length;
        return _ok(sl);
      }
    }

    final slDetail = RegExp(r'^/me/shortlists/([\w-]+)$').firstMatch(path);
    if (slDetail != null) {
      final sl = shortlists.where((x) => x['id'] == slDetail.group(1)).firstOrNull;
      if (sl == null) return _err(404, 'NOT_FOUND', 'Shortlist not found.');
      if (r.method == 'GET') return _ok(sl);
      if (r.method == 'PATCH') {
        if (body.containsKey('name')) sl['name'] = body['name'];
        if (body.containsKey('event_date')) sl['event_date'] = body['event_date'];
        if (body.containsKey('category')) sl['category'] = body['category'];
        return _ok(sl);
      }
      if (r.method == 'DELETE') {
        shortlists.removeWhere((x) => x['id'] == slDetail.group(1));
        return _ok({});
      }
    }

    // Part 3d: Public shortlist (no auth)
    if (r.method == 'GET' && path == '/public/shortlists/k7Hq2mPx9a') {
      final sl = shortlists.first;
      return _ok({
        'name': sl['name'],
        'event_date': sl['event_date'],
        'category': sl['category'],
        'owner_name': 'Simran',
        'partners': [
          for (final p in (sl['partners'] as List<Map<String, dynamic>>)) {...p, 'my_vote': null},
        ],
      });
    }
    if (r.method == 'POST' && path == '/public/shortlists/k7Hq2mPx9a/votes') {
      final sl = shortlists.first;
      final pid = body['partner_id'];
      final list = sl['partners'] as List<Map<String, dynamic>>;
      final entry = list.firstWhere((e) => (e['partner'] as Map)['id'] == pid);
      final votes = entry['votes'] as Map<String, dynamic>;
      votes['up'] = (votes['up'] as int) + (body['vote'] == 'up' ? 1 : 0);
      votes['down'] = (votes['down'] as int) + (body['vote'] == 'down' ? 1 : 0);
      (votes['list'] as List).add({
        'name': body['voter_name'],
        'vote': body['vote'],
        'comment': body['comment'],
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      return _ok({
        'name': sl['name'],
        'event_date': sl['event_date'],
        'category': sl['category'],
        'owner_name': 'Simran',
        'partners': [
          for (final p in list) {...p, 'my_vote': (p['partner'] as Map)['id'] == pid ? body['vote'] : null},
        ],
      });
    }

    return _err(404, 'NOT_FOUND', 'Unknown $key');
  }
}
