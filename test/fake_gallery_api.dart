// A tiny in-memory Art Crew server for tests: the rules of GALLERY_APP_API.md,
// plus a fake phone uploader/downloader.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tangoproductions/data/transfers.dart';

typedef Json = Map<String, dynamic>;

class FakeGalleryApi {
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final auth = <String, String?>{};

  /// 'POST /galleries/g1/publish' → (status, code, extra) answered once.
  final failOnce = <String, (int, String?, Json)>{};
  final failAlways = <String, (int, String?, Json)>{};

  bool hasGallery = true;
  String status = 'published';
  Json settings = {'downloads_allowed': true, 'client_can_share': true, 'face_search_enabled': true, 'album_pick_limit': 3, 'cover_media_id': null};
  bool expired = false;
  bool faceAvailable = true;
  String? submittedAt;
  bool consent = false;
  int pending = 0;
  List<Json> folders = [
    {'id': 'f1', 'name': 'Haldi and Mehendi evening', 'sort_order': 0, 'media_count': 70, 'cover_url': 'https://storage.test/f1.jpg'},
    {'id': 'f2', 'name': 'Wedding', 'sort_order': 1, 'media_count': 0, 'cover_url': null},
  ];
  final media = <Json>[];
  final links = <Json>[];
  bool linkValid = true;
  Json? album;
  int _n = 0;
  List<int>? selfie;
  String? selfieType;

  FakeGalleryApi() {
    for (var i = 0; i < 70; i++) {
      media.add(_file('m$i', 'f1', video: i == 2));
    }
  }

  Json _file(String id, String folder, {bool video = false}) => {
        'id': id,
        'folder_id': folder,
        'kind': video ? 'video' : 'image',
        'content_type': video ? 'video/mp4' : 'image/jpeg',
        'favourite': false,
        'for_album': false,
        'rejected': false,
        'face_status': 'indexed',
        'faces_count': 2,
        'size_bytes': 8420000,
        'created_at': '2026-12-01T10:00:00Z',
      };

  http.Client get client => MockClient(_handle);

  http.Response _ok(Object? data, {int status = 200, Json? meta}) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'ok', 'data': data, 'meta': ?meta})), status, headers: {'content-type': 'application/json; charset=utf-8'});
  http.Response _err(int status, String? code, [Json extra = const {}]) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': false, 'message': code ?? 'Forbidden', 'code': ?code, ...extra})), status);

  Json get gallery => {
        'id': 'g1',
        'booking_id': 'confirmed',
        'title': 'Harpreet & Simran · Wedding and Reception',
        'status': status,
        'partner': {'id': 'p1', 'name': 'Focus Wedding Photographers Ludhiana'},
        'photo_count': 69,
        'video_count': 1,
        'expected_delivery_date': '2027-03-01',
        'expires_at': expired ? '2020-01-01T00:00:00Z' : '2037-12-20T00:00:00Z',
        'settings': settings,
        'face_search': {'available': faceAvailable},
        'selection_submitted_at': submittedAt,
        'folders': folders,
        'url_ttl': 3600,
      };

  Json get summary => {
        'favourites': media.where((m) => m['favourite'] == true).length,
        'album': media.where((m) => m['for_album'] == true).length,
        'rejected': media.where((m) => m['rejected'] == true).length,
        'album_pick_limit': settings['album_pick_limit'],
        'submitted_at': submittedAt,
      };

  static Json albumJson({String status = 'in_review', int version = 2}) => {
        'id': 'a1',
        'title': 'Wedding album, 40 pages',
        'status': status,
        'current_version': version,
        'versions': [
          for (var v = version; v > 0; v--)
            {
              'version': v,
              'note': 'Draft number $v',
              'submitted_at': '2026-12-0${v}T10:00:00Z',
              'pages': [for (var p = 1; p <= 3; p++) {'page': p, 'url': 'https://storage.test/a$v-$p.jpg'}],
            },
        ],
        'feedback': [
          if (version > 1) {'id': 'c1', 'version': 1, 'page': 3, 'comment': 'Use the photo with Dadi', 'author': {'id': 'u1', 'name': 'Simran Kaur'}, 'created_at': '2026-12-01T12:00:00Z'},
        ],
        'can_review': status == 'in_review',
        'can_submit': status == 'draft' || status == 'changes_requested',
        'url_ttl': 3600,
      };

  http.Response _page(http.Request r, {bool guest = false}) {
    final q = r.url.queryParameters;
    final page = int.parse(q['page'] ?? '1'), limit = int.parse(q['limit'] ?? '60');
    final flag = {'favourites': 'favourite', 'album': 'for_album', 'rejected': 'rejected'}[q['filter']];
    final all = [
      for (final m in media)
        if ((q['folder_id'] == null || m['folder_id'] == q['folder_id']) && (flag == null || m[flag] == true)) {...m, 'url': 'https://storage.test/${m['id']}?sig=${_n++}'},
    ];
    if (guest) {
      for (final m in all) {
        m.removeWhere((k, _) => const {'favourite', 'for_album', 'rejected'}.contains(k));
      }
    }
    final items = all.skip((page - 1) * limit).take(limit).toList();
    return _ok(items, meta: {'page': page, 'limit': limit, 'total': all.length, 'total_pages': (all.length / limit).ceil()});
  }

  http.Response _download(Json b) {
    final ids = (b['media_ids'] as List?)?.cast<String>();
    final hit = media.where((m) => ids != null ? ids.contains(m['id']) : b['folder_id'] == null || m['folder_id'] == b['folder_id']).take(500);
    return _ok({
      'files': [for (final m in hit) {'id': m['id'], 'kind': m['kind'], 'file_name': 'AC1042-${m['id']}.jpg', 'url': 'https://storage.test/dl/${m['id']}?sig=${_n++}'}],
      'expires_in': 3600,
    });
  }

  http.Response _search(http.Request r) {
    selfie = r.bodyBytes;
    selfieType = r.headers['content-type'];
    if (!consent) return _err(403, 'CONSENT_REQUIRED');
    return _ok({
      'matches': 2,
      'pending': pending,
      'media': [for (final id in ['m5', 'm1']) {...media.firstWhere((m) => m['id'] == id), 'similarity': 99.4, 'url': 'https://storage.test/$id?sig=${_n++}'}],
    });
  }

  Future<http.Response> _handle(http.Request r) async {
    final path = r.url.path.replaceFirst('/api/v1', '');
    final key = '${r.method} $path';
    calls.add(r.url.hasQuery ? '$key?${r.url.query}' : key);
    auth[key] = r.headers['authorization'];
    Json b = {};
    if (r.headers['content-type']?.contains('json') ?? false) {
      if (r.body.isNotEmpty) b = jsonDecode(r.body) as Json;
      bodies[key] = b;
    }
    final fail = failOnce.remove(key) ?? failAlways[key];
    if (fail != null) return _err(fail.$1, fail.$2, fail.$3);
    final p = path.split('/').skip(1).toList();

    if (path.endsWith('/delivery')) {
      return _ok({
        'booking': {'id': p[1], 'code': 'AC1042', 'status': 'completed'},
        'expected_delivery_date': '2027-03-01',
        'gallery': hasGallery ? {'id': 'g1', 'status': status, 'photo_count': 69, 'video_count': 1} : null,
        'album': album == null ? null : {'id': 'a1', 'status': album!['status'], 'current_version': 1},
        'steps': [
          {'key': 'shoot', 'label': 'Shoot done', 'done': true},
          {'key': 'gallery', 'label': 'Photos delivered', 'done': status == 'published', 'at': status == 'published' ? '2026-12-01T10:00:00Z' : null},
          {'key': 'selection', 'label': 'Photos selected', 'done': false, 'at': null},
          {'key': 'album', 'label': 'Album approved', 'done': false, 'at': null},
        ],
      });
    }
    if (p[0] == 'bookings' && p[2] == 'galleries') {
      if (r.method == 'GET') return _ok(hasGallery ? [gallery] : []);
      if (hasGallery) return _err(409, 'GALLERY_EXISTS');
      hasGallery = true;
      status = 'draft';
      return _ok(gallery, status: 201);
    }
    if (p[0] == 'bookings' && p[2] == 'albums') {
      if (r.method == 'GET') return _ok(album == null ? [] : [album!]);
      if (album != null) return _err(409, 'ALBUM_EXISTS');
      return _ok(album = albumJson(status: 'draft', version: 0)..['title'] = b['title'], status: 201);
    }
    if (p[0] == 'public') {
      if (!linkValid) return _err(404, 'LINK_INVALID');
      return switch (p.length > 3 ? p[3] : '') {
        'media' => _page(r, guest: true),
        'download' => _download(b),
        'face-consent' => () { consent = true; return _ok({}); }(),
        'face-search' => _search(r),
        _ => _ok({
            'title': gallery['title'],
            'partner': gallery['partner'],
            'photo_count': 69,
            'video_count': 1,
            'folders': folders,
            'can_download': true,
            'face_search': {'available': faceAvailable, 'needs_login': true},
          }),
      };
    }
    if (p[0] == 'albums') {
      switch (p.length > 2 ? p[2] : '') {
        case 'uploads':
          return _tickets(b, 'albums/a1');
        case 'versions':
          final v = (album!['current_version'] as int) + 1;
          album = albumJson(version: v);
          return _ok(album);
        case 'feedback':
          album = albumJson(status: 'changes_requested');
          return _ok(album);
        case 'approve':
          album = albumJson(status: 'approved');
          return _ok(album);
      }
      return _ok(album);
    }
    if (p.length == 2) return _ok(gallery);
    switch ((r.method, p[2])) {
      case ('POST', 'folders'):
        if (folders.any((f) => f['name'] == b['name'])) return _err(409, 'FOLDER_EXISTS');
        folders = [...folders, {'id': 'f${++_n + 10}', 'name': b['name'], 'sort_order': folders.length, 'media_count': 0}];
        return _ok(folders.last, status: 201);
      case ('PATCH', 'folders'):
        folders = [for (final f in folders) f['id'] == p[3] ? {...f, ...b} : f];
        return _ok({});
      case ('DELETE', 'folders'):
        final f = folders.firstWhere((f) => f['id'] == p[3]);
        if ((f['media_count'] as int) > 0) return _err(409, 'FOLDER_NOT_EMPTY');
        if (folders.length == 1) return _err(409, 'LAST_FOLDER');
        folders = [for (final x in folders) if (x['id'] != p[3]) x];
        return _ok({});
      case ('POST', 'uploads'):
        return _tickets(b, 'galleries/g1');
      case ('POST', 'media'):
        final added = [for (final _ in b['files'] as List) _file('n${_n++}', '${b['folder_id']}')];
        media.addAll(added);
        return _ok(added, status: 201);
      case ('GET', 'media'):
        if (status != 'published') return _err(409, 'GALLERY_NOT_PUBLISHED');
        if (expired) return _err(410, 'GALLERY_EXPIRED');
        return _page(r);
      case ('DELETE', 'media'):
        media.removeWhere((m) => m['id'] == p[3]);
        return _ok({});
      case ('PATCH', 'settings'):
        settings = {...settings, for (final e in b.entries) if (settings.containsKey(e.key)) e.key: e.value};
        return _ok(gallery);
      case ('POST', 'publish'):
        if (media.isEmpty) return _err(409, 'GALLERY_EMPTY');
        if (status == 'published') return _err(409, 'ALREADY_PUBLISHED');
        status = 'published';
        return _ok(gallery);
      case ('GET', 'selections'):
        return _ok(summary);
      case ('PUT', 'selections'):
        final items = (b['items'] as List).cast<Json>();
        final limit = settings['album_pick_limit'] as int?;
        final more = items.where((i) => i['for_album'] == true).length;
        if (limit != null && (summary['album'] as int) + more > limit) return _err(422, 'ALBUM_LIMIT');
        for (final i in items) {
          final m = media.firstWhere((m) => m['id'] == i['media_id']);
          m.addAll({...i}..remove('media_id'));
          if (i['rejected'] == true) m.addAll({'favourite': false, 'for_album': false});
          if (i['favourite'] == true || i['for_album'] == true) m['rejected'] = false;
        }
        return _ok(summary);
      case ('POST', 'selections'):
        if (summary['favourites'] == 0 && summary['album'] == 0) return _err(409, 'NOTHING_SELECTED');
        submittedAt = '2026-12-20T10:00:00Z';
        return _ok(summary);
      case ('POST', 'download'):
        return settings['downloads_allowed'] == false ? _err(403, null) : _download(b);
      case ('GET', 'share-links'):
        return _ok(links);
      case ('POST', 'share-links'):
        links.add({'id': 'l${links.length + 1}', 'label': b['label'], 'views': 0, 'status': 'active', 'expires_at': '2037-02-01T00:00:00Z', 'allow_download': b['allow_download']});
        return _ok({...links.last, 'token': 'tok_12345678', 'url': 'https://tangoproduction.in/g/tok_12345678', 'web_path': '/g/tok_12345678'}, status: 201);
      case ('DELETE', 'share-links'):
        links.firstWhere((l) => l['id'] == p[3])['status'] = 'revoked';
        return _ok({});
      case ('POST', 'face-consent'):
        consent = true;
        return _ok({});
      case ('DELETE', 'face-consent'):
        consent = false;
        return _ok({});
      case ('POST', 'face-search'):
        return _search(r);
    }
    return _err(404, 'NOT_FOUND');
  }

  http.Response _tickets(Json b, String dir) => _ok([
        for (final f in b['files'] as List)
          {'upload_url': 'https://storage.test/put/${_n++}', 'method': 'PUT', 'headers': {'Content-Type': f['content_type']}, 'key': '$dir/k${_n++}.jpg', 'expires_in': 900},
      ]);
}

/// Records transfers; [script] answers upload attempts in turn, then all done.
class FakeTransfers extends Transfers {
  final uploads = <({String id, String url, Map<String, String> headers, String path})>[];
  final saved = <({String url, String fileName, bool video})>[];
  final script = <TransferEnd>[];
  final saveScript = <TransferEnd>[];
  final known = <String, TransferEnd>{};
  final canceled = <String>[];
  bool allowed = true;
  int running = 0, most = 0;

  @override
  Future<void> start() async {}
  @override
  Future<bool> canSave() async => allowed;
  @override
  Future<void> cancel(List<String> ids) async => canceled.addAll(ids);
  @override
  Future<Map<String, Future<TransferEnd>>> reattach(List<String> ids) async =>
      {for (final id in ids) if (known[id] != null) id: Future.value(known[id])};

  @override
  Future<TransferEnd> upload({required String id, required String url, required Map<String, String> headers, required String path, void Function(double)? onProgress}) async {
    uploads.add((id: id, url: url, headers: headers, path: path));
    onProgress?.call(0.5);
    await Future<void>.delayed(Duration.zero);
    return script.isEmpty ? TransferEnd.done : script.removeAt(0);
  }

  @override
  Future<TransferEnd> save({required String id, required String url, required String fileName, required bool video}) async {
    saved.add((url: url, fileName: fileName, video: video));
    return saveScript.isEmpty ? TransferEnd.done : saveScript.removeAt(0);
  }
}

/// A file with a real JPEG start.
Future<({String path, String name})> jpeg(Directory dir, String name) async {
  final f = File('${dir.path}/$name');
  await f.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(40, 1)]);
  return (path: f.path, name: name);
}
