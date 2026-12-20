import '../gallery.dart';
import 'api_client.dart';
import 'mappers.dart' show apiDate;

/// Every endpoint of GALLERY_APP_API.md, one method each.
class GalleryApi {
  static ApiClient get _c => ApiClient.instance;

  /// Some answers wrap the object: `{gallery: {...}}`.
  static Map<String, dynamic> _obj(ApiResponse r, String key) => r.map[key] is Map<String, dynamic> ? r.map[key] as Map<String, dynamic> : r.map;

  /// The list itself, or under one of [keys].
  static List<Map<String, dynamic>> _list(ApiResponse r, List<String> keys) {
    Object? raw = r.list;
    for (final k in keys) {
      if (r.map[k] is List) raw = r.map[k];
    }
    return [for (final x in raw as List) if (x is Map<String, dynamic>) x];
  }

  // ───────────────────────── Booking ─────────────────────────

  static Future<Delivery> delivery(String bookingId) async => Delivery.fromJson((await _c.get('/bookings/$bookingId/delivery')).map);

  // ───────────────────────── Partner: galleries ─────────────────────────

  /// Only for confirmed or completed bookings; one per booking.
  static Future<Gallery> createGallery(String bookingId, {String? title, List<String> folders = const [], DateTime? expected}) async {
    final r = await _c.post('/bookings/$bookingId/galleries', body: {
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (folders.isNotEmpty) 'folders': folders,
      if (expected != null) 'expected_delivery_date': apiDate(expected),
    });
    return Gallery.fromJson(_obj(r, 'gallery'));
  }

  /// `[gallery]` or `[]`.
  static Future<Gallery?> bookingGallery(String bookingId) async {
    final l = _list(await _c.get('/bookings/$bookingId/galleries'), const ['galleries']);
    return l.isEmpty ? null : Gallery.fromJson(l.first);
  }

  static Future<Gallery> gallery(String id) async => Gallery.fromJson(_obj(await _c.get('/galleries/$id'), 'gallery'));

  static Future<void> addFolder(String id, String name) => _c.post('/galleries/$id/folders', body: {'name': name.trim()});
  static Future<void> updateFolder(String id, String folderId, {String? name, int? sortOrder}) =>
      _c.patch('/galleries/$id/folders/$folderId', body: {'name': ?name?.trim(), 'sort_order': ?sortOrder});
  static Future<void> deleteFolder(String id, String folderId) => _c.delete('/galleries/$id/folders/$folderId');

  static Future<List<UploadTicket>> galleryTickets(String id, String folderId, List<({String type, int size})> files) =>
      _tickets('/galleries/$id/uploads', {'folder_id': folderId}, files);

  static Future<List<UploadTicket>> _tickets(String path, Map<String, dynamic> extra, List<({String type, int size})> files) async {
    final askedAt = DateTime.now();
    final r = await _c.post(path, body: {
      ...extra,
      'files': [for (final f in files) {'content_type': f.type, 'size_bytes': f.size}],
    });
    final t = UploadTicket.listFrom(r.data, askedAt);
    if (t.length != files.length) {
      throw const ApiException(status: 0, code: 'BAD_RESPONSE', message: 'The server didn\'t accept the upload. Please try again.');
    }
    return t;
  }

  static Future<void> addMedia(String id, String folderId, List<({String key, int size})> files) => _c.post('/galleries/$id/media', body: {
        'folder_id': folderId,
        'files': [for (final f in files) {'key': f.key, 'size_bytes': f.size}],
      });

  static Future<void> deleteMedia(String id, String mediaId) => _c.delete('/galleries/$id/media/$mediaId');

  /// Send only what changed. A null value clears the field.
  static Future<void> updateSettings(String id, Map<String, dynamic> changes) => _c.patch('/galleries/$id/settings', body: changes);

  static Future<void> publish(String id) => _c.post('/galleries/$id/publish');

  static Future<SelectionSummary> selections(String id) async => SelectionSummary.fromJson((await _c.get('/galleries/$id/selections')).map);

  // ───────────────────────── Both: files ─────────────────────────

  static Future<MediaPage> media(String id, {String? folderId, PickFilter? filter, int page = 1, int limit = 60}) async =>
      _page(await _c.get('/galleries/$id/media', query: {'folder_id': folderId, 'filter': filter?.name, 'page': page, 'limit': limit}), page, limit);

  static MediaPage _page(ApiResponse r, int page, int limit) {
    final items = [for (final x in _list(r, const ['media', 'files'])) GalleryMedia.fromJson(x)];
    // Without `meta`, a full page means there may be another one.
    final pages = r.meta?['total_pages'] != null ? r.totalPages : (items.length < limit ? page : page + 1);
    return MediaPage(items, page, pages, (r.meta?['total'] as num?)?.toInt());
  }

  // ───────────────────────── Client ─────────────────────────

  /// Up to 500 items per call; only the flags sent change.
  static Future<SelectionSummary> select(String id, List<Map<String, dynamic>> items) async =>
      SelectionSummary.fromJson((await _c.put('/galleries/$id/selections', body: {'items': items})).map);

  static Future<void> submitSelection(String id) => _c.post('/galleries/$id/selections/submit');

  static Future<List<ShareLink>> shareLinks(String id) async =>
      [for (final x in _list(await _c.get('/galleries/$id/share-links'), const ['share_links', 'links'])) ShareLink.fromJson(x)];

  static Future<ShareLink> createShareLink(String id, {String? label, int? expiresInDays, bool allowDownload = false}) async {
    final r = await _c.post('/galleries/$id/share-links', body: {
      if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
      'expires_in_days': ?expiresInDays,
      'allow_download': allowDownload,
    });
    final m = r.map;
    final inner = m['share_link'] ?? m['link'];
    return ShareLink.fromJson(inner is Map ? {...Map<String, dynamic>.from(inner), ...m} : m);
  }

  static Future<void> revokeShareLink(String id, String linkId) => _c.delete('/galleries/$id/share-links/$linkId');

  // ───────────────────────── Shared links: no account ─────────────────────────

  static Future<SharedGallery> sharedGallery(String token) async =>
      SharedGallery.fromJson(_obj(await _c.get('/public/g/$token', auth: false), 'gallery'));

  static Future<MediaPage> sharedMedia(String token, {String? folderId, int page = 1, int limit = 60}) async =>
      _page(await _c.get('/public/g/$token/media', auth: false, query: {'folder_id': folderId, 'page': page, 'limit': limit}), page, limit);

  // ───────────────────────── Albums ─────────────────────────

  static Future<Album> createAlbum(String bookingId, String title) async =>
      Album.fromJson(_obj(await _c.post('/bookings/$bookingId/albums', body: {if (title.trim().isNotEmpty) 'title': title.trim()}), 'album'));

  static Future<Album?> bookingAlbum(String bookingId) async {
    final r = await _c.get('/bookings/$bookingId/albums');
    final l = _list(r, const ['albums']);
    if (l.isNotEmpty) return Album.fromJson(l.first);
    final m = _obj(r, 'album');
    return m['id'] == null ? null : Album.fromJson(m);
  }

  static Future<Album> album(String id) async => Album.fromJson(_obj(await _c.get('/albums/$id'), 'album'));

  static Future<List<UploadTicket>> albumTickets(String id, List<({String type, int size})> files) => _tickets('/albums/$id/uploads', const {}, files);

  /// [pages] are storage keys; their order is the page order.
  static Future<void> submitVersion(String id, List<String> pages, {String? note}) => _c.post('/albums/$id/versions', body: {
        'pages': pages,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      });

  static Future<void> albumFeedback(String id, List<AlbumComment> comments) => _c.post('/albums/$id/feedback', body: {
        'comments': [for (final c in comments) {'page': ?c.page, 'comment': c.comment}],
      });

  static Future<void> approveAlbum(String id) => _c.post('/albums/$id/approve');
}

/// The two ways into a gallery's files: the client's own, or a family link.
/// Download and face search work the same on both.
sealed class GallerySource {
  const GallerySource();
  String get _path;
  bool get _auth;

  /// Names this gallery in what the phone remembers.
  String get ref;

  Future<MediaPage> media({String? folderId, int page = 1});

  /// Up to 500 files per call. Empty body = the first 500.
  Future<List<DownloadLink>> download({String? folderId, List<String>? mediaIds}) async {
    final r = await ApiClient.instance.post('$_path/download', auth: _auth, body: {'folder_id': ?folderId, 'media_ids': ?mediaIds});
    return [for (final x in GalleryApi._list(r, const ['files'])) DownloadLink.fromJson(x)];
  }

  Future<void> giveFaceConsent() => ApiClient.instance.post('$_path/face-consent');

  /// [bytes] is the request body itself.
  Future<FaceMatches> faceSearch(List<int> bytes, String contentType) async =>
      FaceMatches.fromJson((await ApiClient.instance.postBytes('$_path/face-search', bytes, contentType)).map);
}

class OwnGallery extends GallerySource {
  final String id;
  const OwnGallery(this.id);
  @override
  String get _path => '/galleries/$id';
  @override
  bool get _auth => true;
  @override
  String get ref => id;
  @override
  Future<MediaPage> media({String? folderId, int page = 1}) => GalleryApi.media(id, folderId: folderId, page: page);

  /// Only the client's own gallery has a way to withdraw.
  Future<void> withdrawFaceConsent() => ApiClient.instance.delete('$_path/face-consent');
}

class LinkedGallery extends GallerySource {
  final String token;
  const LinkedGallery(this.token);
  @override
  String get _path => '/public/g/$token';
  @override
  bool get _auth => false;
  @override
  String get ref => 'link-${token.hashCode}';
  @override
  Future<MediaPage> media({String? folderId, int page = 1}) => GalleryApi.sharedMedia(token, folderId: folderId, page: page);
}
