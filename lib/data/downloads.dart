import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'api/gallery_api.dart';
import 'gallery.dart';
import 'transfers.dart';

const downloadBatch = 500;

/// Saves gallery files to the phone's photo gallery, in the background.
class GalleryDownloads extends ChangeNotifier {
  static final instance = GalleryDownloads();

  int total = 0;
  int done = 0;
  int failed = 0;
  bool preparing = false;
  final _retry = <(GallerySource, DownloadLink)>[];

  int get left => total - done - failed;
  bool get active => preparing || left > 0;

  /// Links for exactly [mediaIds], or for [folders] (each one its own call,
  /// as a call returns at most 500 files), then every file in the background.
  ///
  /// Throws the server's error (403 = downloads are off), or
  /// `SAVE_NOT_ALLOWED` when the phone's gallery is off limits.
  Future<void> start(GallerySource source, {List<String>? mediaIds, List<GalleryFolder> folders = const []}) async {
    if (!await Transfers.instance.canSave()) {
      throw const ApiException(status: 0, code: 'SAVE_NOT_ALLOWED', message: 'Allow Art Crew to save photos in your phone\'s settings.');
    }
    if (!active) total = done = failed = 0;
    preparing = true;
    notifyListeners();
    try {
      if (mediaIds != null) {
        await _byIds(source, mediaIds);
      } else {
        for (final f in folders) {
          if (f.mediaCount == 0) continue;
          if (f.mediaCount <= downloadBatch) {
            _enqueue(source, await source.download(folderId: f.id));
            continue;
          }
          final ids = <String>[];
          for (var page = 1, pages = 1; page <= pages; page++) {
            final p = await source.media(folderId: f.id, page: page);
            ids.addAll(p.items.map((m) => m.id));
            pages = p.totalPages;
          }
          await _byIds(source, ids);
        }
      }
    } finally {
      preparing = false;
      notifyListeners();
    }
  }

  Future<void> _byIds(GallerySource source, List<String> ids) async {
    for (var i = 0; i < ids.length; i += downloadBatch) {
      _enqueue(source, await source.download(mediaIds: ids.sublist(i, min(i + downloadBatch, ids.length))));
    }
  }

  void _enqueue(GallerySource source, List<DownloadLink> links) {
    total += links.length;
    notifyListeners();
    for (final l in links) {
      _save(source, l);
    }
  }

  static int _n = 0;

  Future<void> _save(GallerySource source, DownloadLink link) async {
    var l = link;
    var end = TransferEnd.failed;
    try {
      for (var n = 0; n < 2; n++) {
        end = await Transfers.instance
            .save(id: 'dl-${DateTime.now().microsecondsSinceEpoch}-${_n++}', url: l.url, fileName: l.fileName, video: l.isVideo);
        if (end != TransferEnd.refused) break;
        // The link ran out while it waited its turn: ask for a new one.
        final fresh = await source.download(mediaIds: [l.id]);
        if (fresh.isEmpty) break;
        l = fresh.first;
      }
    } catch (_) {
      end = TransferEnd.failed;
    }
    if (end == TransferEnd.done) {
      done++;
    } else {
      failed++;
      _retry.add((source, link));
    }
    notifyListeners();
  }

  /// Tries the files that failed again, with new links.
  Future<void> retryFailed() async {
    final again = List.of(_retry);
    _retry.clear();
    total -= again.length;
    failed -= again.length;
    final bySource = <GallerySource, List<String>>{};
    for (final (s, l) in again) {
      (bySource[s] ??= []).add(l.id);
    }
    for (final e in bySource.entries) {
      await start(e.key, mediaIds: e.value);
    }
  }

  /// Hides the finished progress line.
  void dismiss() {
    if (active) return;
    total = done = failed = 0;
    _retry.clear();
    notifyListeners();
  }
}
