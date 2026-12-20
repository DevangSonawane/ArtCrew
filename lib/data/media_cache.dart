import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'api/api_client.dart';

/// A signed link that no longer loads: fetch the page again for a new one.
class LinkExpired implements Exception {
  const LinkExpired();
}

/// Full-size gallery files on the phone, named by media id (the URL changes
/// on every call). Oldest files go first once [maxBytes] is reached.
class MediaCache {
  MediaCache._();

  static const maxBytes = 1024 * 1024 * 1024;
  static const _parallel = 4;

  /// Tests only.
  @visibleForTesting
  static Directory? debugDir;

  static Directory? _dir;
  static int _size = 0;
  static int _running = 0;
  static final _queue = <Completer<void>>[];
  static final _loading = <String, Future<File>>{};

  static Future<Directory> _folder() async {
    if (debugDir != null) return debugDir!;
    if (_dir != null) return _dir!;
    final d = Directory('${(await getTemporaryDirectory()).path}/gallery');
    await d.create(recursive: true);
    var size = 0;
    await for (final f in d.list()) {
      if (f is File) size += await f.length();
    }
    _size = size;
    return _dir = d;
  }

  // The braces matter: returning the removed future would wait on itself.
  static Future<File> get(String key, String url) => _loading[key] ??= _get(key, url).whenComplete(() {
        _loading.remove(key);
      });

  static Future<File> _get(String key, String url) async {
    final file = File('${(await _folder()).path}/${key.replaceAll(RegExp(r'[^\w-]'), '_')}');
    if (await file.exists()) {
      unawaited(file.setLastModified(DateTime.now()).catchError((_) {}));
      return file;
    }
    // The newest request goes first: it is the one on screen.
    if (_running >= _parallel) {
      final turn = Completer<void>();
      _queue.add(turn);
      await turn.future;
    }
    _running++;
    final part = File('${file.path}.part');
    try {
      if (url.isEmpty) throw const LinkExpired();
      final res = await ApiClient.instance.fetchUrl(url);
      if (const {400, 401, 403, 404, 410}.contains(res.statusCode)) throw const LinkExpired();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      await res.stream.pipe(part.openWrite());
      await part.rename(file.path);
      _size += await file.length();
      if (_size > maxBytes) unawaited(_trim());
      return file;
    } catch (_) {
      if (part.existsSync()) part.deleteSync();
      rethrow;
    } finally {
      _running--;
      if (_queue.isNotEmpty) _queue.removeLast().complete();
    }
  }

  static Future<void> _trim() async {
    try {
      final files = [await for (final f in (await _folder()).list()) if (f is File && !f.path.endsWith('.part')) (f, await f.stat())]
        ..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final (f, st) in files) {
        if (_size < maxBytes * 0.8) break;
        await f.delete();
        _size -= st.size;
      }
    } catch (_) {}
  }

  /// On sign-out: nothing of this account's galleries stays behind.
  static Future<void> clear() async {
    try {
      final d = await _folder();
      await for (final f in d.list()) {
        await f.delete();
      }
      _size = 0;
    } catch (_) {}
  }
}

/// A gallery photo, identified by [id] (media id) and decoded at [width]
/// pixels, never at full size.
@immutable
class MediaImage extends ImageProvider<MediaImage> {
  final String id;
  final String url;
  final int width;

  /// Tiles are cropped, so their shorter side has to reach [width].
  final bool cover;
  const MediaImage(this.id, this.url, {required this.width, this.cover = true});

  @override
  Future<MediaImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(MediaImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1, debugLabel: 'media $id');

  Future<ui.Codec> _load(MediaImage key, ImageDecoderCallback decode) async {
    try {
      final file = await MediaCache.get(id, url);
      try {
        final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
        return await decode(buffer, getTargetSize: (w, h) {
          final basis = cover && h < w ? h : w;
          if (basis <= width) return ui.TargetImageSize(width: w, height: h);
          final k = width / basis;
          return ui.TargetImageSize(width: (w * k).round(), height: (h * k).round());
        });
      } catch (_) {
        // Damaged on disk: fetch it again next time.
        if (file.existsSync()) file.deleteSync();
        rethrow;
      }
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is MediaImage && other.id == id && other.width == width && other.cover == cover;
  @override
  int get hashCode => Object.hash(id, width, cover);
}
