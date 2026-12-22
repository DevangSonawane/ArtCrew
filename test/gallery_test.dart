// Galleries, uploads, picks, downloads, face search and albums against a fake
// server that follows GALLERY_APP_API.md.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/gallery_api.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/downloads.dart';
import 'package:tangoproductions/data/gallery.dart';
import 'package:tangoproductions/data/media_cache.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/transfers.dart';
import 'package:tangoproductions/data/uploads.dart';
import 'package:tangoproductions/screens/albums/album_screen.dart';
import 'package:tangoproductions/screens/galleries/client_gallery_screen.dart';
import 'package:tangoproductions/screens/galleries/partner_gallery_screen.dart';
import 'package:tangoproductions/screens/shared/deep_links.dart';
import 'package:tangoproductions/screens/shared/push_router.dart';
import 'package:tangoproductions/state/gallery_state.dart';

import 'fake_gallery_api.dart';

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 400 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ok(), isTrue, reason: 'timed out');
}

ApiException err(String? code, [int status = 409]) => ApiException(status: status, code: code ?? '', message: 'Server words');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeGalleryApi api;
  late FakeTransfers phone;
  late Directory dir;
  late UploadQueue q;
  const folder = UploadTarget.folder('g1', 'f1');

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    api = FakeGalleryApi();
    phone = FakeTransfers();
    Transfers.instance = phone;
    ApiClient.instance.httpClient = api.client;
    dir = Directory.systemTemp.createTempSync('gallery');
    UploadQueue.debugDir = MediaCache.debugDir = dir;
    UploadQueue.retryDelay = Duration.zero;
    q = UploadQueue();
  });
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    dir.deleteSync(recursive: true);
  });

  Future<List<({String path, String name})>> files(int n) async => [for (var i = 0; i < n; i++) await jpeg(dir, 'p$i.jpg')];

  group('reading the server', () {
    test('delivery, gallery, media and shared link', () async {
      final d = await GalleryApi.delivery('b1');
      expect(d.steps.map((s) => s.key), ['shoot', 'gallery', 'selection', 'album']);
      expect(d.galleryId, 'g1');
      expect(d.albumId, isNull);
      expect(dayYear(d.expectedDate!), contains('2027'));
      final g = await GalleryApi.gallery('g1');
      expect((g.published, g.expired, g.faceSearchAvailable, g.settings.albumPickLimit), (true, false, true, 3));
      final p = await GalleryApi.media('g1', folderId: 'f1');
      expect((p.items.length, p.totalPages, p.total), (60, 2, 70));
      expect(p.items[2].isVideo, isTrue);
      expect(p.items[0].faceLabel, '2 faces');
      final s = await GalleryApi.sharedGallery('tok');
      expect((s.canDownload, s.faceSearchAvailable), (true, true));
      expect(api.auth['GET /public/g/tok'], isNull);
    });

    test('album: latest first, comments per version', () {
      final a = Album.fromJson(FakeGalleryApi.albumJson());
      expect(a.versions.first.version, 2);
      expect(a.feedbackFor(1).single.page, 3);
      expect(a.feedbackFor(2), isEmpty);
      expect((a.canReview, a.canSubmit), (true, false));
    });

    test('file type comes from the bytes', () {
      List<int> box(String s) => [0, 0, 0, 24, ...s.codeUnits];
      expect(mediaTypeOf([0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
      expect(mediaTypeOf([0x89, 0x50, 0x4E, 0x47]), 'image/png');
      expect(mediaTypeOf('RIFF0000WEBP'.codeUnits), 'image/webp');
      expect(mediaTypeOf(box('ftypheic')), 'image/heic');
      expect(mediaTypeOf(box('ftypmp42')), 'video/mp4');
      expect(mediaTypeOf(box('ftypqt  ')), 'video/quicktime');
      expect(mediaTypeOf('GIF89a'.codeUnits), isNull);
    });

    test('size limits', () {
      expect(fileProblem('image/jpeg', photoMaxBytes), isNull);
      expect(fileProblem('image/jpeg', photoMaxBytes + 1), 'Over 50 MB');
      expect(fileProblem('video/mp4', videoMaxBytes + 1), 'Over 2 GB');
      expect(fileProblem('image/heic', 10, albumPage: true), isNotNull);
      expect(fileProblem('video/mp4', 10, albumPage: true), isNotNull);
    });

    test('every error code of section 8 has its own words', () {
      for (final c in [
        'GALLERY_EXISTS', 'ALBUM_EXISTS', 'INVALID_STATUS', 'GALLERY_NOT_PUBLISHED', 'GALLERY_EXPIRED', 'GALLERY_EMPTY', 'ALREADY_PUBLISHED',
        'FOLDER_EXISTS', 'FOLDER_NOT_EMPTY', 'LAST_FOLDER', 'INVALID_FILES', 'INVALID_PAGES', 'ALREADY_ADDED', 'ALBUM_LIMIT', 'NOTHING_SELECTED',
        'LINK_INVALID', 'CONSENT_REQUIRED', 'NO_FACE_DETECTED', 'INVALID_IMAGE', 'TOO_MANY_SEARCHES', 'FACE_SEARCH_DISABLED', 'FILE_TOO_LARGE',
      ]) {
        expect(galleryError(err(c)), isNot('Server words'), reason: c);
      }
      expect(galleryError(err('ALBUM_LIMIT'), limit: 300), 'You can pick 300 photos for the album');
      expect(galleryError(err('GALLERY_EXPIRED')), contains('Ask your photographer to extend it'));
      expect(partnerError(err('GALLERY_EXPIRED')), contains('settings'));
    });
  });

  group('uploads', () {
    test('120 files go in batches of 50, 50 and 20', () async {
      expect(await q.add(folder, await files(120)), isEmpty);
      await until(() => q.itemsFor(folder).isEmpty && !q.busy(folder));
      expect(q.doneFor(folder), 120);
      expect(api.calls.where((c) => c == 'POST /galleries/g1/uploads').length, 3);
      expect(api.calls.where((c) => c == 'POST /galleries/g1/media').length, 3);
      expect((api.bodies['POST /galleries/g1/media'] as Json)['folder_id'], 'f1');
      // Only the signed headers: never the app's own token.
      expect(phone.uploads.every((u) => u.headers.keys.join() == 'Content-Type'), isTrue);
    });

    test('unsupported files are named and left out', () async {
      final bad = File('${dir.path}/notes.jpg')..writeAsStringSync('hello there');
      final refused = await q.add(folder, [(path: bad.path, name: 'notes.jpg'), await jpeg(dir, 'ok.jpg')]);
      expect(refused.single, startsWith('notes.jpg:'));
      await until(() => q.doneFor(folder) == 1);
    });

    test('a refused link gets a new ticket', () async {
      phone.script.add(TransferEnd.refused);
      await q.add(folder, await files(1));
      await until(() => q.doneFor(folder) == 1);
      expect(phone.uploads.length, 2);
      expect(phone.uploads[0].url, isNot(phone.uploads[1].url));
      expect(api.calls.where((c) => c == 'POST /galleries/g1/uploads').length, 2);
    });

    test('three failures stop, retry works', () async {
      phone.script.addAll(List.filled(3, TransferEnd.failed));
      await q.add(folder, await files(1));
      await until(() => q.failedFor(folder) == 1 && !q.busy(folder));
      q.retry(folder);
      await until(() => q.doneFor(folder) == 1);
    });

    test('INVALID_FILES drops only the bad file', () async {
      api.failOnce['POST /galleries/g1/media'] = (422, 'INVALID_FILES', {'errors': [{'index': 1, 'message': 'Not a photo'}]});
      await q.add(folder, await files(3));
      await until(() => !q.busy(folder) && q.doneFor(folder) == 2);
      expect(q.itemsFor(folder).single.error, 'Not a photo');
    });

    test('ALREADY_ADDED counts as added', () async {
      api.failOnce['POST /galleries/g1/media'] = (409, 'ALREADY_ADDED', {});
      await q.add(folder, await files(1));
      await until(() => q.doneFor(folder) == 1);
      expect(q.itemsFor(folder), isEmpty);
    });

    test('carries on after the app was closed', () async {
      final f = await files(2);
      File('${dir.path}/uploads_u1.json').writeAsStringSync(jsonEncode([
        {'id': 'g1', 'folder': 'f1', 'done': 5, 'items': [
          {'id': 'x1', 'path': f[0].path, 'name': 'a', 'type': 'image/jpeg', 'size': 44, 'state': 'uploading', 'key': 'galleries/g1/old.jpg'},
          {'id': 'x2', 'path': f[1].path, 'name': 'b', 'type': 'image/jpeg', 'size': 44, 'state': 'uploading', 'key': 'galleries/g1/lost.jpg'},
        ]},
      ]));
      phone.known['x1'] = TransferEnd.done;
      await q.restore('u1');
      await until(() => q.doneFor(folder) == 7);
      // The finished one is not sent twice.
      expect(phone.uploads.map((u) => u.id), ['x2']);
    });

    test('album pages wait for a version, in the order chosen', () async {
      api.album = FakeGalleryApi.albumJson(status: 'draft', version: 0);
      const t = UploadTarget.album('a1');
      await q.add(t, await files(3));
      await until(() => !q.busy(t) && q.itemsFor(t).every((i) => i.state == UploadState.uploaded));
      q.move(t, 0, 2);
      expect(q.itemsFor(t).map((i) => i.name), ['p1.jpg', 'p2.jpg', 'p0.jpg']);
      await GalleryApi.submitVersion('a1', [for (final i in q.itemsFor(t)) i.key!], note: ' ');
      final b = api.bodies['POST /albums/a1/versions'] as Json;
      expect(b['pages'], [for (final i in q.itemsFor(t)) i.key]);
      expect(b.containsKey('note'), isFalse);
      expect(api.calls.any((c) => c.contains('/media')), isFalse);
    });
  });

  group('picks', () {
    late PickController picks;
    late List<GalleryMedia> m;
    final said = <String>[];
    setUp(() async {
      said.clear();
      m = (await GalleryApi.media('g1')).items;
      picks = PickController('g1', limit: 3, onError: said.add);
      await picks.load();
    });

    test('many taps, one call, only changed flags', () async {
      picks.mark([m[0]], favourite: true);
      picks.mark([m[1]], forAlbum: true);
      picks.mark([m[1]], favourite: true);
      expect(picks.summary.album, 1);
      expect(api.calls.where((c) => c.startsWith('PUT')), isEmpty);
      expect(await picks.flush(), isTrue);
      expect(api.calls.where((c) => c.startsWith('PUT')).length, 1);
      expect((api.bodies['PUT /galleries/g1/selections'] as Json)['items'], [
        {'media_id': 'm0', 'favourite': true},
        {'media_id': 'm1', 'favourite': true, 'for_album': true},
      ]);
      expect((picks.summary.favourites, picks.summary.album), (2, 1));
    });

    test('rejecting clears the rest, and the other way round', () {
      picks.mark([m[0]], favourite: true, forAlbum: true);
      picks.mark([m[0]], rejected: true);
      expect(picks.of(m[0]), const Picks(rejected: true));
      picks.mark([m[0]], forAlbum: true);
      expect(picks.of(m[0]), const Picks(forAlbum: true));
      picks.mark([m[0]], forAlbum: false);
      expect(picks.hasUnsent, isFalse);
    });

    test('album limit is checked here and on the server', () async {
      expect(picks.mark(m.take(4), forAlbum: true), isFalse);
      expect(picks.mark(m.take(3), forAlbum: true), isTrue);
      picks.mark([m[5]], favourite: true);
      api.settings['album_pick_limit'] = 1; // Lowered meanwhile.
      expect(await picks.flush(), isTrue);
      expect(said.single, contains('for the album'));
      expect(picks.of(m[0]).forAlbum, isFalse);
      // The favourite still went through.
      expect(api.summary['favourites'], 1);
    });

    test('submit sends what is waiting first; nothing picked is refused', () async {
      await expectLater(picks.submit(), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NOTHING_SELECTED')));
      picks.mark([m[0]], forAlbum: true);
      await picks.submit();
      expect(api.calls.sublist(api.calls.length - 2), ['PUT /galleries/g1/selections', 'POST /galleries/g1/selections/submit']);
      expect(picks.summary.submittedAt, isNotNull);
    });
  });

  group('downloads', () {
    final folders = [const GalleryFolder(id: 'f1', name: 'A', mediaCount: 70), const GalleryFolder(id: 'f2', name: 'B')];

    test('one call per folder, empty ones skipped', () async {
      final d = GalleryDownloads();
      await d.start(const OwnGallery('g1'), folders: folders);
      await until(() => d.done == 70);
      expect(api.calls.where((c) => c.endsWith('/download')).length, 1);
      expect(phone.saved.where((s) => s.video).length, 1);
    });

    test('folders over 500 go by id, 500 at a time', () async {
      api.media.addAll([for (var i = 0; i < 530; i++) {...api.media.first, 'id': 'b$i'}]);
      final d = GalleryDownloads();
      await d.start(const LinkedGallery('tok'), folders: [const GalleryFolder(id: 'f1', name: 'A', mediaCount: 600)]);
      await until(() => d.done == 600);
      expect(api.calls.where((c) => c == 'POST /public/g/tok/download').length, 2);
      expect(api.auth['POST /public/g/tok/download'], isNull);
    });

    test('an expired link is renewed; failures can be retried', () async {
      phone.saveScript.addAll([TransferEnd.refused, TransferEnd.failed]);
      final d = GalleryDownloads();
      await d.start(const OwnGallery('g1'), mediaIds: ['m1']);
      await until(() => !d.active);
      expect((d.failed, phone.saved.length), (1, 2));
      await d.retryFailed();
      await until(() => d.done == 1);
      expect((d.failed, d.total), (0, 1));
    });

    test('downloads off (403) and no permission', () async {
      final d = GalleryDownloads();
      api.settings['downloads_allowed'] = false;
      await expectLater(d.start(const OwnGallery('g1'), mediaIds: ['m1']), throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)));
      expect(d.active, isFalse);
      phone.allowed = false;
      await expectLater(d.start(const OwnGallery('g1'), mediaIds: ['m1']), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'SAVE_NOT_ALLOWED')));
    });
  });

  test('an expired photo link fetches its own page again', () async {
    final pager = MediaPager((p) => GalleryApi.media('g1', page: p));
    await pager.reload();
    await pager.more();
    expect((pager.items.length, pager.hasMore), (70, false));
    final old = pager.items[65].url;
    await pager.renew('m65');
    await pager.renew('m66');
    expect(pager.items[65].url, isNot(old));
    expect(api.calls.where((c) => c.contains('page=2')).length, 2); // First load + one renewal.
  });

  test('photos are cached by id, whatever the link', () async {
    api.failAlways['GET /m1'] = (403, null, {});
    await expectLater(MediaCache.get('m1', 'https://storage.test/m1'), throwsA(isA<LinkExpired>()));
    File('${dir.path}/m2').writeAsStringSync('x');
    expect((await MediaCache.get('m2', 'https://storage.test/other')).readAsStringSync(), 'x');
    expect(const MediaImage('a', 'u1', width: 10), const MediaImage('a', 'u2', width: 10));
  });

  test('selfie goes as the raw body', () async {
    await const OwnGallery('g1').giveFaceConsent();
    final r = await const OwnGallery('g1').faceSearch([0xFF, 0xD8, 0xFF, 7], 'image/jpeg');
    expect((r.matches, r.media.first.similarity), (2, 99.4));
    expect(api.selfie, [0xFF, 0xD8, 0xFF, 7]);
    expect(api.selfieType, 'image/jpeg');
  });

  test('share link: token from the create answer, none in the list', () async {
    final l = await GalleryApi.createShareLink('g1', label: ' ', expiresInDays: 60);
    expect(l.address, endsWith('/g/tok_12345678'));
    expect(api.bodies['POST /galleries/g1/share-links'], {'expires_in_days': 60, 'allow_download': false});
    expect((await GalleryApi.shareLinks('g1')).single.address, isNull);
    await GalleryApi.revokeShareLink('g1', 'l1');
    expect((await GalleryApi.shareLinks('g1')).single.active, isFalse);
  });

  test('share links open from any spelling', () {
    expect(DeepLinks.tokenOf(Uri.parse('https://tangoproduction.in/g/abc_1-2')), 'abc_1-2');
    expect(DeepLinks.tokenOf(Uri.parse('artcrew://g/abc')), 'abc');
    expect(DeepLinks.tokenOf(Uri.parse('https://tangoproduction.in/about')), isNull);
    expect(DeepLinks.tokenFrom('See https://tangoproduction.in/g/abc123 !'), 'abc123');
    expect(DeepLinks.tokenFrom('hello'), isNull);
    // What the server hands out today, as a phone keyboard may type it.
    expect(DeepLinks.tokenFrom('Https://api.tangoproduction.in/api/v1/public/g/aB_1-2'), 'aB_1-2');
    expect(DeepLinks.tokenOf(Uri.parse('https://api.tangoproduction.in/api/v1/public/shortlists/abc')), isNull);
  });

  test('all five notifications open the right screen', () {
    for (final (type, screen, partner, isRight) in [
      ('gallery_published', 'gallery', false, isA<ClientGalleryScreen>()),
      ('selection_submitted', 'gallery', true, isA<PartnerGalleryScreen>()),
      ('album_ready', 'album', false, isA<AlbumScreen>()),
      ('album_changes_requested', 'album', true, isA<AlbumScreen>()),
      ('album_approved', 'album', true, isA<AlbumScreen>()),
    ]) {
      expect(PushRouter.target({'type': type, 'screen': screen, '${screen}_id': 'x', 'booking_id': 'b'}, partner: partner), isRight, reason: type);
      expect(notifKindOf(type), NotifKind.gallery);
    }
  });
}
