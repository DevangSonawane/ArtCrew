import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';

import '../core/l10n.dart';

/// How a file transfer ended. [refused]: the server said no to the signed
/// link (usually expired), so a new link is needed.
enum TransferEnd { done, refused, failed, canceled }

/// Moves files in the background. Tests swap [instance].
abstract class Transfers {
  static Transfers instance = BackgroundTransfers();

  Future<void> start();

  /// PUTs the raw bytes of [path]. Runs 4 at a time.
  Future<TransferEnd> upload({
    required String id,
    required String url,
    required Map<String, String> headers,
    required String path,
    void Function(double)? onProgress,
  });

  /// After a restart: the ends of uploads the phone kept running, for the ids
  /// it still knows.
  Future<Map<String, Future<TransferEnd>>> reattach(List<String> ids);

  Future<void> cancel(List<String> ids);

  /// Puts the notification texts in the app's language.
  void retitle() {}

  /// Asks for access to the phone's photo gallery. False when refused.
  Future<bool> canSave();

  /// Downloads [url] and saves it to the phone's gallery.
  Future<TransferEnd> save({required String id, required String url, required String fileName, required bool video});
}

/// The phone's own background uploader/downloader: keeps going when the app
/// is minimised (Android foreground service, iOS background session).
class BackgroundTransfers extends Transfers {
  static const _up = 'gallery-upload';
  static const _down = 'gallery-download';

  final _waiting = <String, Completer<TransferEnd>>{};
  final _progress = <String, void Function(double)>{};

  /// Uploads that finished while no one was waiting (the app was closed).
  final _finished = <String, TransferEnd>{};
  Future<void>? _started;

  @override
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    final fd = FileDownloader();
    await fd.configure(
      globalConfig: [(Config.holdingQueue, (8, null, 4))],
      androidConfig: [(Config.runInForeground, Config.always)],
    );
    fd
      ..registerCallbacks(group: _up, taskStatusCallback: _onUpload, taskProgressCallback: (u) {
        if (u.progress >= 0) _progress[u.task.taskId]?.call(u.progress);
      })
      ..registerCallbacks(group: _down, taskStatusCallback: _onDownload);
    retitle();
    await fd.start(doTrackTasks: false, doRescheduleKilledTasks: false);
  }

  @override
  void retitle() {
    if (_started == null) return;
    FileDownloader()
      ..configureNotificationForGroup(_up,
          running: TaskNotification(tr('Uploading to the gallery'), tr('{numFinished} of {numTotal}')),
          complete: TaskNotification(tr('Upload finished'), tr('{numFinished} files uploaded')),
          progressBar: true,
          groupNotificationId: _up)
      ..configureNotificationForGroup(_down,
          running: TaskNotification(tr('Saving to your phone'), tr('{numFinished} of {numTotal}')),
          complete: TaskNotification(tr('Saved to your phone'), tr('{numFinished} files saved')),
          progressBar: true,
          groupNotificationId: _down);
  }

  static TransferEnd? _end(TaskStatusUpdate u) {
    final code = u.responseStatusCode ?? (u.exception is TaskHttpException ? (u.exception! as TaskHttpException).httpResponseCode : 0);
    return switch (u.status) {
      TaskStatus.complete => TransferEnd.done,
      TaskStatus.canceled => TransferEnd.canceled,
      TaskStatus.notFound => TransferEnd.refused,
      TaskStatus.failed => code >= 400 && code < 500 ? TransferEnd.refused : TransferEnd.failed,
      _ => null,
    };
  }

  void _finish(String id, TransferEnd end) {
    _progress.remove(id);
    final c = _waiting.remove(id);
    c == null ? _finished[id] = end : c.complete(end);
  }

  void _onUpload(TaskStatusUpdate u) {
    final end = _end(u);
    if (end != null) _finish(u.task.taskId, end);
  }

  /// Also runs for downloads that finished while the app was closed: the file
  /// is moved to the phone's gallery either way.
  Future<void> _onDownload(TaskStatusUpdate u) async {
    var end = _end(u);
    if (end == null) return;
    final task = u.task;
    if (end == TransferEnd.done && task is DownloadTask) {
      final where = task.metaData == 'video' ? SharedStorage.video : SharedStorage.images;
      final saved = await FileDownloader().moveToSharedStorage(task, where, directory: 'Art Crew');
      if (saved == null) end = TransferEnd.failed;
    }
    _finish(task.taskId, end);
  }

  Future<TransferEnd> _run(Task task) async {
    final c = _waiting[task.taskId] = Completer();
    if (!await FileDownloader().enqueue(task)) _finish(task.taskId, TransferEnd.failed);
    return c.future;
  }

  @override
  Future<TransferEnd> upload({
    required String id,
    required String url,
    required Map<String, String> headers,
    required String path,
    void Function(double)? onProgress,
  }) async {
    await start();
    if (onProgress != null) _progress[id] = onProgress;
    final type = headers.entries.where((e) => e.key.toLowerCase() == 'content-type').firstOrNull?.value;
    return _run(UploadTask.fromFile(
      taskId: id,
      file: File(path),
      url: url,
      httpRequestMethod: 'PUT',
      post: 'binary',
      mimeType: type,
      // Exactly the signed headers: an extra one would break the signature.
      headers: {
        for (final e in headers.entries)
          if (e.key.toLowerCase() != 'content-type') e.key: e.value,
        'Content-Disposition': '',
      },
      group: _up,
      updates: Updates.statusAndProgress,
    ));
  }

  @override
  Future<Map<String, Future<TransferEnd>>> reattach(List<String> ids) async {
    await start();
    final active = (await FileDownloader().allTaskIds(group: _up)).toSet();
    final known = <String, Future<TransferEnd>>{};
    for (final id in ids) {
      if (_finished.remove(id) case final end?) {
        known[id] = Future.value(end);
      } else if (active.contains(id)) {
        known[id] = (_waiting[id] ??= Completer()).future;
      }
    }
    return known;
  }

  @override
  Future<void> cancel(List<String> ids) async {
    if (ids.isNotEmpty) await FileDownloader().cancelTasksWithIds(ids);
  }

  @override
  Future<bool> canSave() async {
    final p = FileDownloader().permissions;
    final type = defaultTargetPlatform == TargetPlatform.iOS ? PermissionType.iosAddToPhotoLibrary : PermissionType.androidSharedStorage;
    bool ok(PermissionStatus s) => s == PermissionStatus.granted || s == PermissionStatus.partial;
    return ok(await p.status(type)) || ok(await p.request(type));
  }

  @override
  Future<TransferEnd> save({required String id, required String url, required String fileName, required bool video}) async {
    await start();
    return _run(DownloadTask(
      taskId: id,
      url: url,
      filename: fileName.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_'),
      directory: 'saving/$id',
      baseDirectory: BaseDirectory.applicationSupport,
      group: _down,
      metaData: video ? 'video' : 'image',
      retries: 3,
    ));
  }
}
