// Galleries, face search and albums (GALLERY_APP_API.md): models, JSON,
// file-type detection and what to say for each error code.
import '../core/l10n.dart';
import '../core/format.dart';
import 'api/api_client.dart' show ApiException;

// ───────────────────────── JSON helpers ─────────────────────────

String _s(Object? v, [String or = '']) => v == null ? or : '$v';
String? _sn(Object? v) => v == null || '$v'.isEmpty ? null : '$v';
int _i(Object? v, [int or = 0]) => v is num ? v.toInt() : int.tryParse('$v') ?? or;
int? _in(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
DateTime? _dt(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<Map<String, dynamic>> _l(Object? v) => v is List ? [for (final x in v) if (x is Map) Map<String, dynamic>.from(x)] : const [];

/// "20 Dec 2027"
String dayYear(DateTime d) => '${d.day} ${monthShort(d.month)} ${d.year}';

String countLabel(int n, String one, [String? many]) => tr('{0} ${n == 1 ? one : many ?? '${one}s'}', [n]);

/// "640 photos · 4 videos"
String mediaCounts(int photos, int videos) => [
      if (photos > 0 || videos == 0) countLabel(photos, 'photo'),
      if (videos > 0) countLabel(videos, 'video'),
    ].join(' · ');

String fileSize(int bytes) {
  if (bytes >= 1 << 30) return tr('{0} GB', [(bytes / (1 << 30)).toStringAsFixed(1)]);
  if (bytes >= 1 << 20) return tr('{0} MB', [(bytes / (1 << 20)).toStringAsFixed(1)]);
  return tr('{0} KB', [(bytes / 1024).ceil()]);
}

// ───────────────────────── Delivery progress ─────────────────────────

class DeliveryStep {
  final String key;
  final String label;
  final bool done;
  final DateTime? at;
  const DeliveryStep(this.key, this.label, this.done, [this.at]);
}

/// GET /bookings/{id}/delivery
class Delivery {
  final DateTime? expectedDate;
  final String? galleryId;
  final String? galleryStatus;
  final int photoCount;
  final int videoCount;
  final String? albumId;
  final AlbumStatus? albumStatus;
  final List<DeliveryStep> steps;
  const Delivery({
    this.expectedDate,
    this.galleryId,
    this.galleryStatus,
    this.photoCount = 0,
    this.videoCount = 0,
    this.albumId,
    this.albumStatus,
    this.steps = const [],
  });

  bool get galleryPublished => galleryStatus == 'published';

  factory Delivery.fromJson(Map<String, dynamic> j) {
    final g = _m(j['gallery']);
    final a = _m(j['album']);
    return Delivery(
      expectedDate: _dt(j['expected_delivery_date']),
      galleryId: _sn(g['id']),
      galleryStatus: _sn(g['status']),
      photoCount: _i(g['photo_count']),
      videoCount: _i(g['video_count']),
      albumId: _sn(a['id']),
      albumStatus: a['id'] == null ? null : AlbumStatusX.parse(_sn(a['status'])),
      steps: [for (final s in _l(j['steps'])) DeliveryStep(_s(s['key']), _s(s['label']), s['done'] == true, _dt(s['at']))],
    );
  }
}

// ───────────────────────── Galleries ─────────────────────────

class GalleryFolder {
  final String id;
  final String name;
  final int sortOrder;
  final int mediaCount;
  final String? coverUrl;
  const GalleryFolder({required this.id, required this.name, this.sortOrder = 0, this.mediaCount = 0, this.coverUrl});

  factory GalleryFolder.fromJson(Map<String, dynamic> j) => GalleryFolder(
        id: _s(j['id']),
        name: _s(j['name']),
        sortOrder: _i(j['sort_order']),
        mediaCount: _i(j['media_count']),
        coverUrl: _sn(j['cover_url']),
      );

  static List<GalleryFolder> listFrom(Object? raw) =>
      [for (final f in _l(raw)) GalleryFolder.fromJson(f)]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// The link changes on every call; the file it points at does not.
  String get coverKey => 'cover-$id-${Uri.tryParse(coverUrl ?? '')?.path.hashCode ?? 0}';
}

class GallerySettings {
  final bool downloadsAllowed;
  final bool clientCanShare;
  final bool faceSearchEnabled;

  /// Null = no limit.
  final int? albumPickLimit;
  final String? coverMediaId;
  const GallerySettings({
    this.downloadsAllowed = true,
    this.clientCanShare = true,
    this.faceSearchEnabled = true,
    this.albumPickLimit,
    this.coverMediaId,
  });

  factory GallerySettings.fromJson(Map<String, dynamic> j) => GallerySettings(
        downloadsAllowed: j['downloads_allowed'] != false,
        clientCanShare: j['client_can_share'] != false,
        faceSearchEnabled: j['face_search_enabled'] != false,
        albumPickLimit: _in(j['album_pick_limit']),
        coverMediaId: _sn(j['cover_media_id']),
      );
}

/// GET /galleries/{id}
class Gallery {
  final String id;
  final String? bookingId;
  final String title;
  final String status;
  final String partnerName;
  final int photoCount;
  final int videoCount;
  final DateTime? expectedDate;
  final DateTime? publishedAt;
  final DateTime? expiresAt;
  final GallerySettings settings;
  final bool faceSearchAvailable;

  /// The client has already agreed to face search here, when the server says so.
  final bool? faceConsented;
  final DateTime? submittedAt;
  final List<GalleryFolder> folders;
  const Gallery({
    required this.id,
    this.bookingId,
    this.title = '',
    this.status = 'draft',
    this.partnerName = '',
    this.photoCount = 0,
    this.videoCount = 0,
    this.expectedDate,
    this.publishedAt,
    this.expiresAt,
    this.settings = const GallerySettings(),
    this.faceSearchAvailable = false,
    this.faceConsented,
    this.submittedAt,
    this.folders = const [],
  });

  bool get published => status == 'published';
  bool get expired => status == 'expired' || (published && expiresAt != null && expiresAt!.isBefore(DateTime.now()));
  int get mediaCount => photoCount + videoCount;

  factory Gallery.fromJson(Map<String, dynamic> j) {
    final face = _m(j['face_search']);
    final consent = face['consented'] ?? face['consent_given'];
    return Gallery(
      id: _s(j['id']),
      bookingId: _sn(j['booking_id']) ?? _sn(_m(j['booking'])['id']),
      title: _s(j['title']),
      status: _s(j['status'], 'draft'),
      partnerName: _s(_m(j['partner'])['name']),
      photoCount: _i(j['photo_count']),
      videoCount: _i(j['video_count']),
      expectedDate: _dt(j['expected_delivery_date']),
      publishedAt: _dt(j['published_at']),
      expiresAt: _dt(j['expires_at']),
      settings: GallerySettings.fromJson(_m(j['settings'])),
      faceSearchAvailable: face['available'] == true,
      faceConsented: consent is bool ? consent : null,
      submittedAt: _dt(j['selection_submitted_at']),
      folders: GalleryFolder.listFrom(j['folders']),
    );
  }
}

/// GET /public/g/{token}
class SharedGallery {
  final String title;
  final String partnerName;
  final int photoCount;
  final int videoCount;
  final bool canDownload;
  final bool faceSearchAvailable;
  final List<GalleryFolder> folders;
  const SharedGallery({
    this.title = '',
    this.partnerName = '',
    this.photoCount = 0,
    this.videoCount = 0,
    this.canDownload = false,
    this.faceSearchAvailable = false,
    this.folders = const [],
  });

  factory SharedGallery.fromJson(Map<String, dynamic> j) {
    final p = j['partner'];
    return SharedGallery(
      title: _s(j['title']),
      partnerName: p is Map ? _s(p['name']) : _s(p),
      photoCount: _i(j['photo_count']),
      videoCount: _i(j['video_count']),
      canDownload: j['can_download'] == true,
      faceSearchAvailable: _m(j['face_search'])['available'] == true,
      folders: GalleryFolder.listFrom(j['folders']),
    );
  }
}

/// The client's marks on one file.
class Picks {
  final bool favourite;
  final bool forAlbum;
  final bool rejected;
  const Picks({this.favourite = false, this.forAlbum = false, this.rejected = false});

  @override
  bool operator ==(Object other) =>
      other is Picks && other.favourite == favourite && other.forAlbum == forAlbum && other.rejected == rejected;
  @override
  int get hashCode => Object.hash(favourite, forAlbum, rejected);
}

class GalleryMedia {
  final String id;
  final String folderId;
  final bool isVideo;
  final String contentType;

  /// Signed, good for an hour. Cache by [id], never by this.
  final String url;
  final Picks picks;
  final DateTime? createdAt;

  /// Face search results only: 0–100.
  final double? similarity;

  /// Partner only.
  final String? faceStatus;
  final int? facesCount;
  final int? sizeBytes;
  const GalleryMedia({
    required this.id,
    this.folderId = '',
    this.isVideo = false,
    this.contentType = '',
    this.url = '',
    this.picks = const Picks(),
    this.createdAt,
    this.similarity,
    this.faceStatus,
    this.facesCount,
    this.sizeBytes,
  });

  factory GalleryMedia.fromJson(Map<String, dynamic> j) => GalleryMedia(
        id: _s(j['id']),
        folderId: _s(j['folder_id']),
        isVideo: j['kind'] == 'video' || _s(j['content_type']).startsWith('video/'),
        contentType: _s(j['content_type']),
        url: _s(j['url']),
        picks: Picks(favourite: j['favourite'] == true, forAlbum: j['for_album'] == true, rejected: j['rejected'] == true),
        createdAt: _dt(j['created_at']),
        similarity: (j['similarity'] as num?)?.toDouble(),
        faceStatus: _sn(j['face_status']),
        facesCount: _in(j['faces_count']),
        sizeBytes: _in(j['size_bytes']),
      );

  /// What to tell the partner about face search on this file.
  String? get faceLabel => switch (faceStatus) {
        'pending' || 'processing' => tr('Finding faces'),
        'indexed' => facesCount == null ? tr('Faces ready') : facesCount == 0 ? tr('No faces') : countLabel(facesCount!, 'face'),
        'failed' => tr('Faces not read'),
        'skipped' || 'unsupported' || 'not_supported' => tr('Not searched for faces'),
        _ => null,
      };
}

class MediaPage {
  final List<GalleryMedia> items;
  final int page;
  final int totalPages;
  final int? total;
  const MediaPage(this.items, this.page, this.totalPages, [this.total]);
}

/// `?filter=` on the media list.
enum PickFilter { favourites, album, rejected }

extension PickFilterX on PickFilter {
  String get label => switch (this) {
        PickFilter.favourites => tr('Favourites'),
        PickFilter.album => tr('Album'),
        PickFilter.rejected => tr('Rejected'),
      };

  bool matches(Picks p) => switch (this) {
        PickFilter.favourites => p.favourite,
        PickFilter.album => p.forAlbum,
        PickFilter.rejected => p.rejected,
      };
}

/// GET or PUT /galleries/{id}/selections
class SelectionSummary {
  final int favourites;
  final int album;
  final int rejected;
  final int? limit;
  final DateTime? submittedAt;
  const SelectionSummary({this.favourites = 0, this.album = 0, this.rejected = 0, this.limit, this.submittedAt});

  factory SelectionSummary.fromJson(Map<String, dynamic> j) => SelectionSummary(
        favourites: _i(j['favourites']),
        album: _i(j['album']),
        rejected: _i(j['rejected']),
        limit: _in(j['album_pick_limit']),
        submittedAt: _dt(j['submitted_at']),
      );

  int count(PickFilter f) => switch (f) {
        PickFilter.favourites => favourites,
        PickFilter.album => album,
        PickFilter.rejected => rejected,
      };
}

/// One file of POST …/download.
class DownloadLink {
  final String id;
  final bool isVideo;
  final String fileName;
  final String url;
  const DownloadLink(this.id, this.isVideo, this.fileName, this.url);

  factory DownloadLink.fromJson(Map<String, dynamic> j) =>
      DownloadLink(_s(j['id']), j['kind'] == 'video', _s(j['file_name'], '${j['id']}.jpg'), _s(j['url']));
}

class ShareLink {
  final String id;
  final String label;
  final int views;
  final String? status;
  final DateTime? expiresAt;
  final DateTime? revokedAt;
  final DateTime? createdAt;
  final bool allowDownload;

  /// Only in the answer that creates the link. Shown once, never stored.
  final String? token;
  final String? url;
  final String? webPath;
  const ShareLink({
    required this.id,
    this.label = '',
    this.views = 0,
    this.status,
    this.expiresAt,
    this.revokedAt,
    this.createdAt,
    this.allowDownload = false,
    this.token,
    this.url,
    this.webPath,
  });

  bool get expired => status == 'expired' || (expiresAt?.isBefore(DateTime.now()) ?? false);
  bool get revoked => status == 'revoked' || revokedAt != null;
  bool get active => !expired && !revoked;

  factory ShareLink.fromJson(Map<String, dynamic> j) => ShareLink(
        id: _s(j['id']),
        label: _s(j['label']),
        views: _i(j['views'] ?? j['view_count'] ?? j['views_count']),
        status: _sn(j['status']),
        expiresAt: _dt(j['expires_at']),
        revokedAt: _dt(j['revoked_at']),
        createdAt: _dt(j['created_at']),
        allowDownload: j['allow_download'] == true,
        token: _sn(j['token']),
        url: _sn(j['url']),
        webPath: _sn(j['web_path']),
      );

  /// The address to send to family. The server's own `url` when it gives one.
  String? get address => url ?? (webPath != null ? '$shareOrigin$webPath' : token != null ? '$shareOrigin/g/$token' : null);
}

const shareOrigin = 'https://tangoproduction.in';

class FaceMatches {
  final int matches;

  /// Photos still being read: try again in a few minutes.
  final int pending;
  final List<GalleryMedia> media;
  const FaceMatches(this.matches, this.pending, this.media);

  factory FaceMatches.fromJson(Map<String, dynamic> j) {
    final media = [for (final x in _l(j['media'])) GalleryMedia.fromJson(x)];
    return FaceMatches(_i(j['matches'], media.length), _i(j['pending']), media);
  }
}

// ───────────────────────── Albums ─────────────────────────

enum AlbumStatus { draft, inReview, changesRequested, approved }

extension AlbumStatusX on AlbumStatus {
  static AlbumStatus parse(String? s) => switch (s) {
        'in_review' => AlbumStatus.inReview,
        'changes_requested' => AlbumStatus.changesRequested,
        'approved' => AlbumStatus.approved,
        _ => AlbumStatus.draft,
      };

  String labelFor({required bool partner}) => switch (this) {
        AlbumStatus.draft => partner ? tr('Not sent yet') : tr('Being designed'),
        AlbumStatus.inReview => partner ? tr('With the client') : tr('Ready to review'),
        AlbumStatus.changesRequested => tr('Changes requested'),
        AlbumStatus.approved => tr('Approved'),
      };
}

class AlbumPage {
  final int page;
  final String url;
  const AlbumPage(this.page, this.url);
}

class AlbumVersion {
  final int version;
  final String note;
  final DateTime? submittedAt;
  final List<AlbumPage> pages;
  const AlbumVersion(this.version, this.note, this.submittedAt, this.pages);
}

class AlbumFeedback {
  final String id;
  final int version;

  /// Null = about the whole album.
  final int? page;
  final String comment;
  final String authorName;
  final DateTime? createdAt;
  const AlbumFeedback(this.id, this.version, this.page, this.comment, this.authorName, this.createdAt);
}

/// GET /albums/{id}
class Album {
  final String id;
  final String? bookingId;
  final String title;
  final AlbumStatus status;
  final int currentVersion;

  /// Latest first.
  final List<AlbumVersion> versions;
  final List<AlbumFeedback> feedback;
  final bool canReview;
  final bool canSubmit;
  const Album({
    required this.id,
    this.bookingId,
    this.title = '',
    this.status = AlbumStatus.draft,
    this.currentVersion = 0,
    this.versions = const [],
    this.feedback = const [],
    this.canReview = false,
    this.canSubmit = false,
  });

  List<AlbumFeedback> feedbackFor(int version) => [for (final f in feedback) if (f.version == version) f];

  factory Album.fromJson(Map<String, dynamic> j) {
    final status = AlbumStatusX.parse(_sn(j['status']));
    return Album(
      id: _s(j['id']),
      bookingId: _sn(j['booking_id']) ?? _sn(_m(j['booking'])['id']),
      title: _s(j['title'], 'Album'),
      status: status,
      currentVersion: _i(j['current_version']),
      versions: [
        for (final v in _l(j['versions']))
          AlbumVersion(
            _i(v['version']),
            _s(v['note']),
            _dt(v['submitted_at']),
            [for (final p in _l(v['pages'])) AlbumPage(_i(p['page']), _s(p['url']))]..sort((a, b) => a.page.compareTo(b.page)),
          ),
      ]..sort((a, b) => b.version.compareTo(a.version)),
      feedback: [
        for (final f in _l(j['feedback']))
          AlbumFeedback(_s(f['id']), _i(f['version']), _in(f['page']), _s(f['comment']), _s(_m(f['author'])['name']), _dt(f['created_at'])),
      ],
      canReview: j['can_review'] == true,
      canSubmit: j['can_submit'] is bool ? j['can_submit'] as bool : status == AlbumStatus.draft || status == AlbumStatus.changesRequested,
    );
  }
}

/// A comment the client has written but not sent.
typedef AlbumComment = ({int? page, String comment});

// ───────────────────────── Uploads ─────────────────────────

class UploadTicket {
  final String url;
  final Map<String, String> headers;
  final String key;
  final DateTime expiresAt;
  const UploadTicket(this.url, this.headers, this.key, this.expiresAt);

  /// A minute early, so a PUT never starts on a link about to run out.
  bool get stale => DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 1)));

  factory UploadTicket.fromJson(Map<String, dynamic> j, DateTime askedAt) => UploadTicket(
        _s(j['upload_url']),
        {for (final e in _m(j['headers']).entries) e.key: '${e.value}'},
        _s(j['key']),
        askedAt.add(Duration(seconds: _i(j['expires_in'], 900))),
      );

  static List<UploadTicket> listFrom(Object? data, DateTime askedAt) {
    var raw = data;
    if (raw is Map) raw = raw['uploads'] ?? raw['tickets'] ?? raw['files'] ?? raw['items'];
    return [for (final t in _l(raw)) UploadTicket.fromJson(t, askedAt)];
  }
}

const uploadBatch = 50;
const photoMaxBytes = 50 * 1024 * 1024;
const videoMaxBytes = 2 * 1024 * 1024 * 1024;
const selfieMaxBytes = 5 * 1024 * 1024;

const photoTypes = {'image/jpeg', 'image/png', 'image/webp', 'image/heic'};
const albumPageTypes = {'image/jpeg', 'image/png', 'image/webp'};

/// The type from the file's first bytes, or null when it is not one the
/// server takes. Names lie: pickers rename and re-encode files.
String? mediaTypeOf(List<int> b) {
  bool at(int i, List<int> sig) {
    if (b.length < i + sig.length) return false;
    for (var k = 0; k < sig.length; k++) {
      if (b[i + k] != sig[k]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return 'image/webp';
  if (at(4, 'ftyp'.codeUnits) && b.length >= 12) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (const {'heic', 'heix', 'heim', 'heis', 'hevc', 'hevx', 'mif1', 'msf1'}.contains(brand)) return 'image/heic';
    if (brand == 'qt  ') return 'video/quicktime';
    if (brand.startsWith('avi') || brand.startsWith('3g') || brand.startsWith('M4A')) return null;
    return 'video/mp4';
  }
  // QuickTime files from before `ftyp` start with one of these atoms.
  for (final atom in const ['moov', 'mdat', 'wide']) {
    if (at(4, atom.codeUnits)) return 'video/quicktime';
  }
  return null;
}

/// Why this file can't be uploaded, or null when it can.
String? fileProblem(String? type, int size, {bool albumPage = false}) {
  if (type == null || (albumPage && !albumPageTypes.contains(type))) {
    return albumPage ? tr('Use JPEG, PNG or WebP pages') : tr('Not a supported photo or video');
  }
  if (size <= 0) return tr('This file is empty');
  if (type.startsWith('video/')) return size > videoMaxBytes ? tr('Over 2 GB') : null;
  return size > photoMaxBytes ? tr('Over 50 MB') : null;
}

// ───────────────────────── Errors ─────────────────────────

/// What to show for a gallery or album error. Branches on `code`, as the spec
/// asks; anything else keeps the server's own message.
String galleryError(Object e, {int? limit, bool album = false}) {
  if (e is! ApiException) return tr('Something went wrong. Please try again.');
  return switch (e.code) {
    'GALLERY_EXISTS' => tr('This booking already has a gallery.'),
    'ALBUM_EXISTS' => tr('This booking already has an album.'),
    'INVALID_STATUS' when album => tr('The album isn\'t open for this right now. Pull down to refresh.'),
    'INVALID_STATUS' => tr('The booking has to be confirmed or completed first.'),
    'GALLERY_NOT_PUBLISHED' => tr('Your photos are still being edited.'),
    'GALLERY_EXPIRED' => tr('This gallery has closed. Ask your photographer to extend it.'),
    'GALLERY_EMPTY' => tr('Add at least one photo or video first.'),
    'ALREADY_PUBLISHED' => tr('This gallery is already delivered.'),
    'FOLDER_EXISTS' => tr('There is already a folder with this name.'),
    'FOLDER_NOT_EMPTY' => tr('Delete the files in this folder first.'),
    'LAST_FOLDER' => tr('A gallery needs at least one folder.'),
    'INVALID_FILES' => e.errors.isNotEmpty && e.errors.first.message.isNotEmpty ? e.errors.first.message : tr('Some files could not be added.'),
    'INVALID_PAGES' => e.errors.isNotEmpty && e.errors.first.message.isNotEmpty ? e.errors.first.message : tr('Some pages could not be used. Upload them again.'),
    'ALREADY_ADDED' => tr('This file is already in the gallery.'),
    'ALBUM_LIMIT' => limit == null ? tr('You\'ve reached the album limit.') : tr('You can pick {0} photos for the album', [limit]),
    'NOTHING_SELECTED' => tr('Pick at least one photo first.'),
    'LINK_INVALID' => tr('This link no longer works. Ask for a new one.'),
    'CONSENT_REQUIRED' => tr('Please agree before we compare your selfie.'),
    'NO_FACE_DETECTED' => tr('No face found. Try again in good light, facing the camera'),
    'INVALID_IMAGE' => tr('That photo couldn\'t be read. Take another selfie.'),
    'TOO_MANY_SEARCHES' => tr('You can search 20 times an hour. Try again later'),
    'FACE_SEARCH_DISABLED' => tr('Find my photos isn\'t available right now.'),
    'FILE_TOO_LARGE' => tr('That file is too big.'),
    _ => e.userMessage,
  };
}

/// The same, worded for the photographer, who can reopen a closed gallery.
String partnerError(Object e) =>
    e is ApiException && e.code == 'GALLERY_EXPIRED' ? tr('This gallery has closed. Move its closing date in settings.') : galleryError(e);
