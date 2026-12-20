import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/api/api_client.dart';
import '../data/api/gallery_api.dart';
import '../data/gallery.dart';

/// Set after a `gallery_*`, `selection_*` or `album_*` push: open screens reload.
final galleryRev = ValueNotifier<int>(0);

/// The server said 503 FACE_SEARCH_DISABLED: every "Find my photos" hides.
final faceSearchOff = ValueNotifier<bool>(false);

/// Pages of files for a grid and its full-screen viewer.
class MediaPager extends ChangeNotifier {
  final Future<MediaPage> Function(int page) fetch;
  MediaPager(this.fetch);

  /// A fixed list (face search results): [refresh] gets new links for it.
  MediaPager.fixed(List<GalleryMedia> items, Future<List<GalleryMedia>> Function() refresh)
      : fetch = ((page) async => MediaPage(await refresh(), 1, 1)) {
    this.items = [...items];
    _page = _pages = 1;
    loaded = true;
  }

  List<GalleryMedia> items = [];
  bool loading = false;
  bool loaded = false;
  ApiException? error;
  int? total;
  int _page = 0;
  int _pages = 1;
  int _gen = 0;
  bool _gone = false;
  final _pageOf = <String, int>{};
  final _renewed = <int, DateTime>{};

  bool get hasMore => _page < _pages;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  Future<void> reload() async {
    _gen++;
    _page = 0;
    _pages = 1;
    loading = false;
    await more(reset: true);
  }

  Future<void> more({bool reset = false}) async {
    if (loading || !hasMore) return;
    final gen = _gen;
    loading = true;
    error = null;
    _tell();
    try {
      final p = await fetch(_page + 1);
      if (gen != _gen) return;
      if (reset) {
        items = [];
        _pageOf.clear();
        _renewed.clear();
      }
      _page++;
      _pages = p.totalPages;
      total = p.total ?? total;
      for (final m in p.items) {
        if (!_pageOf.containsKey(m.id)) items.add(m);
        _pageOf[m.id] = _page;
      }
      loaded = true;
    } on ApiException catch (e) {
      if (gen == _gen) error = e;
    } finally {
      if (gen == _gen) {
        loading = false;
        _tell();
      }
    }
  }

  /// A link stopped loading (they last an hour): fetches its page again.
  /// At most once a minute per page.
  Future<void> renew(String mediaId) async {
    final page = _pageOf[mediaId] ?? 1;
    final last = _renewed[page];
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 1)) return;
    _renewed[page] = DateTime.now();
    final gen = _gen;
    try {
      final fresh = {for (final m in (await fetch(page)).items) m.id: m};
      if (gen != _gen) return;
      items = [for (final m in items) fresh[m.id] ?? m];
      _tell();
    } on ApiException catch (e) {
      if (e.isNetwork) _renewed.remove(page);
    }
  }

  void removeItem(String id) {
    items = [for (final m in items) if (m.id != id) m];
    _tell();
  }
}

/// The client's marks on one gallery, shared by the grid, the viewer, "My
/// picks" and the face search results.
///
/// Taps show at once and are sent together: a few seconds after the last one,
/// when the screen closes, and when the app is minimised.
class PickController extends ChangeNotifier {
  final String galleryId;
  int? limit;
  PickController(this.galleryId, {this.limit, this.onError}) {
    final left = _left.remove(galleryId);
    if (left != null) {
      _server.addAll(left.$1);
      _now.addAll(left.$2);
      _timer = Timer(sendAfter, () => unawaited(flush()));
    }
    _life = AppLifecycleListener(onPause: () => unawaited(flush()));
  }

  /// Called with the message to show when the server refuses a change.
  void Function(String message)? onError;
  late final AppLifecycleListener _life;
  SelectionSummary? _summary;
  final _server = <String, Picks>{};
  final _now = <String, Picks>{};
  Timer? _timer;
  Future<void>? _sending;
  bool _gone = false;

  /// Marks that couldn't be sent when the screen closed (no connection).
  static final _left = <String, (Map<String, Picks>, Map<String, Picks>)>{};
  static void forgetAll() => _left.clear();

  static const sendAfter = Duration(seconds: 3);

  SelectionSummary? get raw => _summary;

  /// The server's numbers plus what hasn't been sent yet.
  SelectionSummary get summary {
    final s = _summary ?? SelectionSummary(limit: limit);
    var f = s.favourites, a = s.album, r = s.rejected;
    _now.forEach((id, p) {
      final b = _server[id]!;
      f += (p.favourite ? 1 : 0) - (b.favourite ? 1 : 0);
      a += (p.forAlbum ? 1 : 0) - (b.forAlbum ? 1 : 0);
      r += (p.rejected ? 1 : 0) - (b.rejected ? 1 : 0);
    });
    return SelectionSummary(favourites: f, album: a, rejected: r, limit: limit ?? s.limit, submittedAt: s.submittedAt);
  }

  Picks of(GalleryMedia m) => _now[m.id] ?? _server[m.id] ?? m.picks;
  bool get hasUnsent => _now.isNotEmpty;

  /// Takes the marks that came with a fresh page.
  void learn(Iterable<GalleryMedia> items) {
    for (final m in items) {
      _server.putIfAbsent(m.id, () => m.picks);
    }
  }

  Future<void> load() async {
    try {
      _summary = await GalleryApi.selections(galleryId);
    } on ApiException {
      // Not open to clients on this server: count the lists instead.
      try {
        final n = await Future.wait([for (final f in PickFilter.values) GalleryApi.media(galleryId, filter: f, limit: 1)]);
        _summary = SelectionSummary(favourites: n[0].total ?? 0, album: n[1].total ?? 0, rejected: n[2].total ?? 0, limit: limit);
      } on ApiException {
        return; // The first change sent answers with the numbers.
      }
    }
    limit ??= _summary?.limit;
    if (!_gone) notifyListeners();
  }

  /// Rejecting clears favourite and album; marking either clears reject.
  /// False when the album is full.
  bool mark(Iterable<GalleryMedia> items, {bool? favourite, bool? forAlbum, bool? rejected}) {
    final list = items.toList();
    final max = limit;
    if (forAlbum == true && max != null) {
      final more = list.where((m) => !of(m).forAlbum).length;
      if (more > 0 && summary.album + more > max) return false;
    }
    for (final m in list) {
      final old = of(m);
      final next = rejected == true
          ? const Picks(rejected: true)
          : Picks(
              favourite: favourite ?? old.favourite,
              forAlbum: forAlbum ?? old.forAlbum,
              rejected: favourite == true || forAlbum == true ? false : rejected ?? old.rejected,
            );
      final base = _server.putIfAbsent(m.id, () => m.picks);
      next == base ? _now.remove(m.id) : _now[m.id] = next;
    }
    _timer?.cancel();
    if (_now.isNotEmpty) _timer = Timer(sendAfter, () => unawaited(flush()));
    notifyListeners();
    return true;
  }

  /// Only the flags that differ from what the server has.
  Map<String, dynamic> _diff(String id, Picks p) {
    final b = _server[id]!;
    return {
      'media_id': id,
      if (p.favourite != b.favourite) 'favourite': p.favourite,
      if (p.forAlbum != b.forAlbum) 'for_album': p.forAlbum,
      if (p.rejected != b.rejected) 'rejected': p.rejected,
    };
  }

  /// Sends everything waiting. True when nothing is left to send.
  Future<bool> flush() async {
    _timer?.cancel();
    while (_sending != null) {
      await _sending;
    }
    if (_now.isEmpty) return true;
    final done = Completer<void>();
    _sending = done.future;
    try {
      while (_now.isNotEmpty) {
        final batch = Map.fromEntries(_now.entries.take(500));
        try {
          _summary = await GalleryApi.select(galleryId, [for (final e in batch.entries) _diff(e.key, e.value)]);
          batch.forEach((id, p) {
            _server[id] = p;
            if (_now[id] == p) _now.remove(id);
          });
        } on ApiException catch (e) {
          if (e.isNetwork) {
            // Kept, and tried again shortly.
            if (!_gone) _timer = Timer(const Duration(seconds: 15), () => unawaited(flush()));
            return false;
          }
          // Put back what was refused: only the album marks when it's full.
          var undone = 0;
          batch.forEach((id, p) {
            final b = _server[id]!;
            if (e.code == 'ALBUM_LIMIT' && (!p.forAlbum || b.forAlbum)) return;
            undone++;
            final back = e.code == 'ALBUM_LIMIT' ? Picks(favourite: p.favourite, rejected: p.rejected) : b;
            back == b ? _now.remove(id) : _now[id] = back;
          });
          onError?.call(galleryError(e, limit: limit));
          if (undone == 0) return false;
        }
      }
      return true;
    } finally {
      _sending = null;
      done.complete();
      if (!_gone) notifyListeners();
    }
  }

  /// Sends what's waiting first, then tells the photographer.
  Future<void> submit() async {
    if (!await flush()) {
      throw const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'Your picks couldn\'t be sent. Check your connection.');
    }
    await GalleryApi.submitSelection(galleryId);
    final s = summary;
    _summary = SelectionSummary(favourites: s.favourites, album: s.album, rejected: s.rejected, limit: s.limit, submittedAt: DateTime.now());
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    unawaited(flush().then((_) {
      if (_now.isNotEmpty) _left[galleryId] = (_server, _now);
    }));
    _gone = true;
    onError = null;
    _timer?.cancel();
    _life.dispose();
    super.dispose();
  }
}

/// Which galleries this account has agreed to face search in, so the consent
/// screen shows once. The server has the last word (403 CONSENT_REQUIRED).
class FaceConsent {
  FaceConsent._();
  static const _storage = FlutterSecureStorage();
  static String _key(String user, GallerySource s) => 'ac_face_${user}_${s.ref}';

  static Future<bool> given(String user, GallerySource s) async {
    try {
      return await _storage.read(key: _key(user, s)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> set(String user, GallerySource s, bool yes) async {
    try {
      yes ? await _storage.write(key: _key(user, s), value: '1') : await _storage.delete(key: _key(user, s));
    } catch (_) {}
  }
}
