import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';
import 'api/api_client.dart';
import 'api/gallery_api.dart';
import 'gallery.dart';
import 'transfers.dart';

/// A gallery folder, or an album's next version.
@immutable
class UploadTarget {
  final String id;

  /// Null = album pages.
  final String? folderId;
  const UploadTarget.folder(this.id, String this.folderId);
  const UploadTarget.album(this.id) : folderId = null;

  bool get isAlbum => folderId == null;

  Future<List<UploadTicket>> tickets(List<({String type, int size})> files) =>
      isAlbum ? GalleryApi.albumTickets(id, files) : GalleryApi.galleryTickets(id, folderId!, files);

  @override
  bool operator ==(Object other) => other is UploadTarget && other.id == id && other.folderId == folderId;
  @override
  int get hashCode => Object.hash(id, folderId);
}

/// [uploaded]: in storage, not in the gallery yet (album pages stop here).
enum UploadState { waiting, uploading, uploaded, failed }

class UploadItem {
  final String id;
  final String path;
  final String name;
  final String type;
  final int size;
  UploadState state;

  /// Storage key of the last ticket.
  String? key;
  UploadTicket? ticket;
  String? error;

  /// Failed for want of a connection: tried again when the app comes back.
  bool offline = false;
  final progress = ValueNotifier<double>(0);

  UploadItem(this.id, this.path, this.name, this.type, this.size, {this.state = UploadState.waiting, this.key});

  Map<String, dynamic> toJson() => {'id': id, 'path': path, 'name': name, 'type': type, 'size': size, 'state': state.name, 'key': key};
  factory UploadItem.fromJson(Map<String, dynamic> j) => UploadItem(
        '${j['id']}',
        '${j['path']}',
        '${j['name']}',
        '${j['type']}',
        (j['size'] as num).toInt(),
        state: UploadState.values.byName('${j['state']}'),
        key: j['key'] as String?,
      );
}

/// Every upload of the signed-in partner, outliving the screens.
///
/// Batches of 50: tickets → PUTs, 4 at a time → POST /media → next batch.
/// The queue is saved on the phone, so it carries on after a restart.
class UploadQueue extends ChangeNotifier {
  static final instance = UploadQueue();

  final _items = <UploadTarget, List<UploadItem>>{};
  final _done = <UploadTarget, int>{};
  final _running = <UploadTarget>{};
  String? _user;
  int _gen = 0;

  /// Bumped when files land in a gallery, so open screens reload.
  final added = ValueNotifier<int>(0);

  @visibleForTesting
  static Duration retryDelay = const Duration(seconds: 3);
  @visibleForTesting
  static Directory? debugDir;

  List<UploadItem> itemsFor(UploadTarget t) => List.unmodifiable(_items[t] ?? const []);
  int doneFor(UploadTarget t) => _done[t] ?? 0;
  bool busy(UploadTarget t) => _running.contains(t);
  int failedFor(UploadTarget t) => itemsFor(t).where((i) => i.state == UploadState.failed).length;

  /// Files of a whole gallery still on their way.
  int pendingIn(String galleryId) => _items.entries
      .where((e) => e.key.id == galleryId && !e.key.isAlbum)
      .fold(0, (n, e) => n + e.value.where((i) => i.state != UploadState.failed).length);

  // ───────────────────────── Adding ─────────────────────────

  /// Checks each file by its first bytes and queues it. Returns "name: why"
  /// for the ones that can't be uploaded.
  Future<List<String>> add(UploadTarget t, List<({String path, String name})> files) async {
    final gen = _gen;
    final refused = <String>[];
    final good = <UploadItem>[];
    for (final f in files) {
      try {
        final file = File(f.path);
        final size = await file.length();
        final raf = await file.open();
        final List<int> head;
        try {
          head = await raf.read(16);
        } finally {
          await raf.close();
        }
        final type = mediaTypeOf(head);
        final problem = fileProblem(type, size, albumPage: t.isAlbum);
        if (problem != null) {
          refused.add('${f.name}: $problem');
          unawaited(_discard(f.path));
        } else {
          good.add(UploadItem(_newId(), f.path, f.name, type!, size));
        }
      } on FileSystemException {
        refused.add(tr('{0}: Couldn\'t be opened', [f.name]));
      }
    }
    if (gen != _gen || good.isEmpty) return refused;
    if (!busy(t) && itemsFor(t).isEmpty) _done.remove(t);
    (_items[t] ??= []).addAll(good);
    _changed();
    unawaited(_pump(t));
    return refused;
  }

  static final _random = Random();
  static String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';

  void retry(UploadTarget t, [UploadItem? only]) {
    for (final i in only != null ? [only] : itemsFor(t)) {
      if (i.state != UploadState.failed) continue;
      i
        ..state = i.key != null ? UploadState.uploaded : UploadState.waiting
        ..error = null
        ..offline = false;
    }
    _changed();
    unawaited(_pump(t));
  }

  /// Puts everything through storage again (the server refused the files).
  void reupload(UploadTarget t) {
    for (final i in itemsFor(t)) {
      i
        ..state = UploadState.waiting
        ..key = null
        ..ticket = null;
      i.progress.value = 0;
    }
    _changed();
    unawaited(_pump(t));
  }

  void remove(UploadTarget t, UploadItem item) {
    if (!(_items[t]?.remove(item) ?? false)) return;
    unawaited(Transfers.instance.cancel([item.id]).catchError((_) {}));
    unawaited(_discard(item.path));
    _changed();
  }

  /// Album pages: their order is the page order.
  void move(UploadTarget t, int from, int to) {
    final l = _items[t];
    if (l == null) return;
    l.insert(to.clamp(0, l.length - 1), l.removeAt(from));
    _changed();
  }

  void clearTarget(UploadTarget t) {
    for (final i in itemsFor(t)) {
      remove(t, i);
    }
    _items.remove(t);
    _done.remove(t);
    _changed();
  }

  // ───────────────────────── The loop ─────────────────────────

  Future<void> _pump(UploadTarget t) async {
    if (!_running.add(t)) return;
    final gen = _gen;
    notifyListeners();
    try {
      while (gen == _gen) {
        final ready = t.isAlbum ? const <UploadItem>[] : itemsFor(t).where((i) => i.state == UploadState.uploaded).take(uploadBatch).toList();
        if (ready.isNotEmpty) {
          await _register(t, ready, gen);
          continue;
        }
        final batch = itemsFor(t).where((i) => i.state == UploadState.waiting).take(uploadBatch).toList();
        if (batch.isEmpty) break;
        try {
          final tickets = await _retrying(() => t.tickets([for (final i in batch) (type: i.type, size: i.size)]));
          if (gen != _gen) return;
          for (final (n, i) in batch.indexed) {
            i
              ..ticket = tickets[n]
              ..key = tickets[n].key
              ..state = UploadState.uploading;
          }
        } on ApiException catch (e) {
          for (final i in batch) {
            _fail(i, partnerError(e), offline: e.isNetwork);
          }
          _changed();
          continue;
        }
        _changed();
        await Future.wait([for (final i in batch) _put(t, i, gen)]);
      }
    } finally {
      if (gen == _gen) {
        _running.remove(t);
        _changed();
      }
    }
  }

  void _fail(UploadItem i, String why, {bool offline = false, bool keepKey = false}) {
    i
      ..state = UploadState.failed
      ..error = why
      ..offline = offline;
    if (!keepKey) {
      i
        ..key = null
        ..ticket = null;
    }
  }

  /// A dropped connection gets two more tries.
  Future<T> _retrying<T>(Future<T> Function() call) async {
    for (var n = 1;; n++) {
      try {
        return await call();
      } on ApiException catch (e) {
        if (!e.isNetwork || n == 3) rethrow;
        await Future<void>.delayed(retryDelay * n);
      }
    }
  }

  /// PUTs one file: three tries, with a new ticket whenever the old one has
  /// run out or is refused.
  Future<void> _put(UploadTarget t, UploadItem i, int gen) async {
    var offline = true;
    for (var n = 1; n <= 3; n++) {
      if (gen != _gen || !itemsFor(t).contains(i)) return;
      if (!File(i.path).existsSync()) {
        _fail(i, tr('No longer on this phone. Pick it again.'));
        return _changed();
      }
      try {
        if (i.ticket == null || i.ticket!.stale) {
          i.ticket = (await t.tickets([(type: i.type, size: i.size)])).single;
          i.key = i.ticket!.key;
          unawaited(_save());
        }
      } on ApiException catch (e) {
        if (!e.isNetwork) {
          _fail(i, partnerError(e));
          return _changed();
        }
        await Future<void>.delayed(retryDelay * n);
        continue;
      }
      i.progress.value = 0;
      final end = await Transfers.instance.upload(
        id: i.id,
        url: i.ticket!.url,
        headers: i.ticket!.headers,
        path: i.path,
        onProgress: (p) => i.progress.value = p,
      );
      if (gen != _gen) return;
      switch (end) {
        case TransferEnd.done:
          _uploaded(i);
          return;
        case TransferEnd.refused:
          i.ticket = null;
          offline = false;
        case TransferEnd.failed:
          offline = true;
          if (n < 3) await Future<void>.delayed(retryDelay * n);
        case TransferEnd.canceled:
          // Removed here, or stopped from the notification.
          if (itemsFor(t).contains(i)) _fail(i, tr('Stopped'));
          return _changed();
      }
    }
    if (gen != _gen) return;
    _fail(i, tr('Upload failed'), offline: offline);
    _changed();
  }

  void _uploaded(UploadItem i) {
    i
      ..progress.value = 1
      ..ticket = null
      ..state = UploadState.uploaded;
    _changed();
  }

  void _finish(UploadTarget t, UploadItem i) {
    if (!(_items[t]?.remove(i) ?? false)) return;
    _done[t] = doneFor(t) + 1;
    unawaited(_discard(i.path));
  }

  /// POST /media. One bad file must not hold back the rest of its batch.
  Future<void> _register(UploadTarget t, List<UploadItem> batch, int gen) async {
    try {
      await _retrying(() => GalleryApi.addMedia(t.id, t.folderId!, [for (final i in batch) (key: i.key!, size: i.size)]));
      if (gen != _gen) return;
      for (final i in batch) {
        _finish(t, i);
      }
      added.value++;
    } on ApiException catch (e) {
      if (gen != _gen) return;
      final already = e.code == 'ALREADY_ADDED';
      if (!already && e.code != 'INVALID_FILES') {
        for (final i in batch) {
          _fail(i, partnerError(e), offline: e.isNetwork, keepKey: true);
        }
      } else if (batch.length == 1) {
        already ? _finish(t, batch.single) : _fail(batch.single, partnerError(e));
        if (already) added.value++;
      } else {
        final named = _blamed(e, batch);
        if (named.isEmpty || already) {
          // The answer doesn't say which: one by one tells.
          for (final i in batch) {
            await _register(t, [i], gen);
          }
        } else {
          named.forEach(_fail);
          final rest = [for (final i in batch) if (!named.containsKey(i)) i];
          if (rest.isNotEmpty) await _register(t, rest, gen);
        }
      }
    }
    if (gen == _gen) _changed();
  }

  /// `errors[]` names a file by key, by `index`, or by a field like `files[3]`.
  Map<UploadItem, String> _blamed(ApiException e, List<UploadItem> batch) {
    final out = <UploadItem, String>{};
    for (final x in (e.body['errors'] as List? ?? const [])) {
      if (x is! Map) continue;
      final why = '${x['message'] ?? x['reason'] ?? tr('Not a valid photo or video')}';
      final byKey = batch.where((i) => i.key == x['key'] || i.key == x['field']).firstOrNull;
      final n = x['index'] is num ? (x['index'] as num).toInt() : int.tryParse(RegExp(r'\d+').firstMatch('${x['field']}')?.group(0) ?? '');
      final hit = byKey ?? (n != null && n >= 0 && n < batch.length ? batch[n] : null);
      if (hit != null) out[hit] = why;
    }
    return out;
  }

  // ───────────────────────── Keeping it ─────────────────────────

  bool _saveQueued = false;
  void _changed() {
    notifyListeners();
    if (_saveQueued) return;
    _saveQueued = true;
    scheduleMicrotask(() {
      _saveQueued = false;
      unawaited(_save());
    });
  }

  Future<File> _file(String user) async =>
      File('${(debugDir ?? await getApplicationSupportDirectory()).path}/uploads_${user.replaceAll(RegExp(r'[^\w-]'), '_')}.json');

  Future<void> _saving = Future.value();
  Future<void> _save() => _saving = _saving.then((_) async {
        final user = _user;
        if (user == null) return;
        final json = jsonEncode([
          for (final e in _items.entries)
            if (e.value.isNotEmpty) {'id': e.key.id, 'folder': e.key.folderId, 'done': doneFor(e.key), 'items': e.value},
        ]);
        try {
          final f = await _file(user);
          final tmp = File('${f.path}.tmp');
          await tmp.writeAsString(json, flush: true);
          await tmp.rename(f.path);
        } catch (_) {
          // The queue still runs; it just won't survive a restart.
        }
      });

  /// After sign-in: picks up what was left, including PUTs the phone
  /// finished while the app was closed.
  Future<void> restore(String user) async {
    if (_user == user) return;
    _gen++;
    final gen = _gen;
    _items.clear();
    _done.clear();
    _running.clear();
    try {
      final f = await _file(user);
      if (gen != _gen) return;
      _user = user;
      if (!f.existsSync()) return;
      for (final j in jsonDecode(await f.readAsString()) as List) {
        final t = j['folder'] == null ? UploadTarget.album('${j['id']}') : UploadTarget.folder('${j['id']}', '${j['folder']}');
        _items[t] = [for (final i in j['items'] as List) UploadItem.fromJson(Map<String, dynamic>.from(i as Map))];
        _done[t] = (j['done'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {
      _user = user;
      return;
    }
    if (_items.isEmpty) return;
    final flying = [for (final l in _items.values) for (final i in l) if (i.state == UploadState.uploading) i];
    final known = flying.isEmpty
        ? const <String, Future<TransferEnd>>{}
        : await Transfers.instance.reattach([for (final i in flying) i.id]).catchError((_) => <String, Future<TransferEnd>>{});
    if (gen != _gen) return;
    for (final e in _items.entries) {
      for (final i in e.value) {
        if (i.state != UploadState.uploading) continue;
        final end = known[i.id];
        if (end == null) {
          i
            ..state = UploadState.waiting
            ..key = null;
          continue;
        }
        unawaited(end.then((x) {
          if (gen != _gen || !itemsFor(e.key).contains(i)) return;
          if (x == TransferEnd.done) {
            _uploaded(i);
          } else {
            i
              ..state = UploadState.waiting
              ..key = null;
          }
          _pump(e.key);
        }));
      }
    }
    _changed();
    for (final t in _items.keys.toList()) {
      unawaited(_pump(t));
    }
  }

  /// The app is back in front: files that failed offline get another go.
  void resume() {
    for (final e in _items.entries.toList()) {
      for (final i in e.value.where((i) => i.state == UploadState.failed && i.offline).toList()) {
        retry(e.key, i);
      }
    }
  }

  /// Sign-out: stops everything here. The saved list waits for this user.
  Future<void> signOut() async {
    final ids = [for (final l in _items.values) for (final i in l) if (i.state == UploadState.uploading) i.id];
    _gen++;
    _user = null;
    _items.clear();
    _done.clear();
    _running.clear();
    notifyListeners();
    if (ids.isNotEmpty) await Transfers.instance.cancel(ids).catchError((_) {});
  }

  /// Pickers copy each file into the app's cache; that copy is ours to drop.
  static Future<void> _discard(String path) async {
    try {
      final tmp = (debugDir ?? await getTemporaryDirectory()).resolveSymbolicLinksSync();
      final file = File(path);
      if (file.resolveSymbolicLinksSync().startsWith('$tmp/')) await file.delete();
    } catch (_) {}
  }
}
