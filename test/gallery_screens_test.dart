// The gallery and album screens on a small phone (320 x 640): the main flows
// for each role, and no layout overflow in light, dark or large text.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/gallery_api.dart';
import 'package:tangoproductions/data/downloads.dart';
import 'package:tangoproductions/data/discovery.dart';
import 'package:tangoproductions/data/gallery.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/transfers.dart';
import 'package:tangoproductions/screens/albums/album_screen.dart';
import 'package:tangoproductions/screens/auth/auth_screen.dart';
import 'package:tangoproductions/screens/galleries/client_gallery_screen.dart';
import 'package:tangoproductions/screens/galleries/delivery_section.dart';
import 'package:tangoproductions/screens/galleries/find_photos_screen.dart';
import 'package:tangoproductions/screens/galleries/gallery_picks_screen.dart';
import 'package:tangoproductions/screens/galleries/gallery_settings_screen.dart';
import 'package:tangoproductions/screens/galleries/media_viewer.dart';
import 'package:tangoproductions/screens/galleries/partner_folder_screen.dart';
import 'package:tangoproductions/screens/galleries/partner_gallery_screen.dart';
import 'package:tangoproductions/screens/galleries/share_links_screen.dart';
import 'package:tangoproductions/screens/galleries/shared_gallery_screen.dart';
import 'package:tangoproductions/screens/shared/deep_links.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/state/gallery_state.dart';
import 'package:tangoproductions/widgets/gallery_widgets.dart';

import 'fake_gallery_api.dart';

final _booking = Booking(
  id: 'confirmed',
  code: 'AC1042',
  status: BookingStatus.completed,
  shootType: 'Wedding',
  partnerId: 'p1',
  partnerName: 'Lens Light',
  clientName: 'Simran Kaur Gill Dhaliwal',
  dates: [DateTime(2026, 12, 1)],
  location: 'Ludhiana',
  items: const [],
  total: 100,
  advance: 30,
  balance: 70,
);

AppState _as(Role role) => AppState()
  ..debugSeed(
    user: AppUser(id: 'u1', name: 'Simran', email: 's@example.com', phone: '+919876543210', role: role == Role.vendor ? 'vendor_owner' : 'customer', area: 'Ludhiana', phoneVerified: true),
    role: role,
  );

void main() {
  late FakeGalleryApi api;
  late FakeTransfers phone;

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    final view = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first;
    view.physicalSize = const Size(960, 1920);
    view.devicePixelRatio = 3;
    api = FakeGalleryApi();
    phone = FakeTransfers();
    Transfers.instance = phone;
    ApiClient.instance.httpClient = api.client;
    faceSearchOff.value = false;
    AppColors.dark = false;
    GalleryDownloads.instance.dismiss();
    DeepLinks.returnTo = null;
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester t, Widget screen, {Role role = Role.customer, AppState? state, double text = 1}) async {
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: state ?? _as(role),
      child: MaterialApp(
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)), child: child!),
        home: screen,
      ),
    ));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pump();
    await t.tap(f.first);
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  Widget section(bool partner) => Scaffold(body: ListView(children: [DeliverySection(booking: _booking, partner: partner)]));

  testWidgets('client: tracker opens the gallery', (t) async {
    await show(t, section(false));
    expect(find.text('Photos delivered'), findsOneWidget);
    await tap(t, find.text('Your photos'));
    expect(find.byType(MediaTile), findsWidgets);
    expect(find.text('Find my photos'), findsOneWidget);
    await close(t);
  });

  testWidgets('client: a draft says when to expect the photos', (t) async {
    api.status = 'draft';
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    expect(find.textContaining('being edited'), findsOneWidget);
    expect(find.textContaining('2027'), findsOneWidget);
    expect(api.calls.any((c) => c.contains('/media')), isFalse);
    await close(t);
  });

  testWidgets('client: an expired gallery says who can extend it', (t) async {
    api.failAlways['GET /galleries/g1'] = (410, 'GALLERY_EXPIRED', {});
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    expect(find.text('Ask your photographer to extend it.'), findsOneWidget);
    await close(t);
  });

  testWidgets('client: buttons follow the settings', (t) async {
    api
      ..settings['downloads_allowed'] = false
      ..settings['client_can_share'] = false
      ..faceAvailable = false;
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    for (final label in ['Download', 'Share', 'Find my photos']) {
      expect(find.text(label), findsNothing);
    }
    await close(t);
  });

  testWidgets('client: select, pick, see My picks, send', (t) async {
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    await t.longPress(find.byType(MediaTile).first);
    await settle(t);
    await tap(t, find.byType(MediaTile).at(1));
    await tap(t, find.byTooltip('For the album'));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await settle(t);
    await tap(t, find.text('My picks'));
    expect(find.byType(MediaTile), findsNWidgets(2));
    expect(find.textContaining('2 / 3 picked'), findsOneWidget);
    await tap(t, find.text('Done picking'));
    expect(api.submittedAt, isNotNull);
    expect(find.text('Send again'), findsOneWidget);
    await close(t);
  });

  testWidgets('client: picks in full screen are sent on leaving', (t) async {
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    await tap(t, find.byType(MediaTile));
    expect(find.byType(MediaViewer), findsOneWidget);
    await tap(t, find.text('Favourite'));
    expect(api.summary['favourites'], 0);
    await close(t);
    expect(api.summary['favourites'], 1);
  });

  testWidgets('client: more than the album limit is explained', (t) async {
    api.settings['album_pick_limit'] = 1;
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    await t.longPress(find.byType(MediaTile).first);
    await settle(t);
    await tap(t, find.byType(MediaTile).at(1));
    await t.tap(find.byTooltip('For the album'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('You can pick 1 photos for the album'), findsOneWidget);
    await close(t);
  });

  testWidgets('client: download asks first, then counts', (t) async {
    await show(t, const ClientGalleryScreen(galleryId: 'g1'));
    await tap(t, find.text('Download'));
    await tap(t, find.text('Download').last);
    expect(phone.saved.length, 70);
    expect(find.textContaining('70 files saved'), findsOneWidget);
    await close(t);
  });

  testWidgets('client: a family link is shown once, then revoked', (t) async {
    await show(t, const ShareLinksScreen(galleryId: 'g1', downloadsAllowed: true));
    await tap(t, find.text('New link'));
    await tap(t, find.text('Create link'));
    expect(find.textContaining('tok_12345678'), findsOneWidget);
    Navigator.of(t.element(find.text('Copy link'))).pop();
    await settle(t);
    expect(find.textContaining('tok_'), findsNothing);
    await tap(t, find.text('Turn off'));
    await tap(t, find.text('Turn off').last);
    expect(api.links.single['status'], 'revoked');
    await close(t);
  });

  group('find my photos', () {
    final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);
    setUp(() => FindPhotosScreen.takeSelfie = () async => jpg);

    testWidgets('consent, selfie, results', (t) async {
      api.pending = 4;
      await show(t, const FindPhotosScreen(source: OwnGallery('g1')));
      expect(find.textContaining('Your selfie is not saved'), findsOneWidget);
      await tap(t, find.text('Agree'));
      await tap(t, find.text('Open camera'));
      expect(find.text('2 photos of you'), findsOneWidget);
      expect(find.textContaining('still being processed'), findsOneWidget);
      expect(api.selfie, jpg);
      await close(t);
    });

    testWidgets('each error', (t) async {
      api.consent = true;
      Future<void> search((int, String?, Json) answer) async {
        api.failOnce['POST /galleries/g1/face-search'] = answer;
        await tap(t, find.text('Open camera'));
      }

      await show(t, const FindPhotosScreen(source: OwnGallery('g1'), consented: true));
      await search((422, 'NO_FACE_DETECTED', {}));
      expect(find.textContaining('No face found'), findsOneWidget);
      await search((422, 'INVALID_IMAGE', {}));
      expect(find.textContaining('couldn\'t be read'), findsOneWidget);
      await search((429, 'TOO_MANY_SEARCHES', {}));
      expect(find.textContaining('Try again later'), findsOneWidget);
      await search((403, 'CONSENT_REQUIRED', {}));
      expect(find.text('Agree'), findsOneWidget);
      await close(t);
    });

    testWidgets('switched off on the server: the button goes', (t) async {
      api.consent = true;
      api.failAlways['POST /galleries/g1/face-search'] = (503, 'FACE_SEARCH_DISABLED', {});
      await show(t, const ClientGalleryScreen(galleryId: 'g1'));
      await tap(t, find.text('Find my photos'));
      await tap(t, find.text('Agree'));
      await tap(t, find.text('Open camera'));
      expect(find.byType(FindPhotosScreen), findsNothing);
      expect(find.text('Find my photos'), findsNothing);
      await close(t);
    });

    testWidgets('withdraw', (t) async {
      api.consent = true;
      await show(t, const FindPhotosScreen(source: OwnGallery('g1'), consented: true));
      await tap(t, find.byTooltip('More'));
      await tap(t, find.text('Withdraw consent'));
      await tap(t, find.text('Withdraw'));
      expect(api.consent, isFalse);
      await close(t);
    });
  });

  testWidgets('guest: browses without an account, signs in to search', (t) async {
    await show(t, const SharedGalleryScreen(token: 'tok'), state: AppState());
    expect(find.byType(MediaTile), findsWidgets);
    expect(api.auth['GET /public/g/tok/media'], isNull);
    await tap(t, find.text('Find my photos'));
    expect(find.text('Sign in to find your photos'), findsOneWidget);
    await tap(t, find.text('Sign in'));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(DeepLinks.returnTo, 'tok');
    await close(t);
  });

  testWidgets('guest: a dead link', (t) async {
    api.linkValid = false;
    await show(t, const SharedGalleryScreen(token: 'tok'), state: AppState());
    expect(find.text('This link no longer works'), findsOneWidget);
    await close(t);
  });

  testWidgets('partner: creates the gallery with folders', (t) async {
    api.hasGallery = false;
    api.media.clear();
    await show(t, section(true), role: Role.vendor);
    await tap(t, find.text('Create the gallery'));
    await t.enterText(find.byType(TextField).at(1), 'Haldi');
    await tap(t, find.byTooltip('Add folder'));
    await tap(t, find.text('Create gallery'));
    expect((api.bodies['POST /bookings/confirmed/galleries'] as Json)['folders'], ['Haldi']);
    expect(find.byType(PartnerGalleryScreen), findsOneWidget);
    await tap(t, find.text('Deliver to client'));
    await tap(t, find.text('Deliver'));
    expect(find.text('Add at least one photo or video first.'), findsOneWidget);
    await close(t);
  });

  testWidgets('partner: folder rules are explained in the sheet', (t) async {
    await show(t, const PartnerGalleryScreen(galleryId: 'g1'), role: Role.vendor);
    await tap(t, find.text('Add folder'));
    await t.enterText(find.byType(TextField), 'Wedding');
    await t.pump();
    await tap(t, find.text('Add'));
    expect(find.text('There is already a folder with this name.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Reception');
    await t.pump();
    await tap(t, find.text('Add'));
    expect(api.folders.length, 3);
    await tap(t, find.byTooltip('Folder options'));
    await tap(t, find.text('Delete'));
    await tap(t, find.text('Delete').last);
    expect(find.text('Delete the files in this folder first.'), findsOneWidget);
    await close(t);
  });

  testWidgets('partner: settings send only what changed', (t) async {
    await show(t, GallerySettingsScreen(gallery: Gallery.fromJson(api.gallery)), role: Role.vendor);
    await tap(t, find.text('Client can download'));
    await t.ensureVisible(find.byType(TextField).last);
    await t.enterText(find.byType(TextField).last, '');
    await tap(t, find.text('Save'));
    expect(api.bodies['PATCH /galleries/g1/settings'], {'downloads_allowed': false, 'album_pick_limit': null});
    await close(t);
  });

  testWidgets('partner: picks files, sees progress and what was left out', (t) async {
    final dir = Directory.systemTemp.createTempSync('pick');
    final good = await t.runAsync(() => jpeg(dir, 'good.jpg'));
    MediaPicker.pick = ({required files, required photosOnly}) async => [good!, (path: '${dir.path}/missing.jpg', name: 'missing.jpg')];
    await show(t, PartnerFolderScreen(galleryId: 'g1', folder: GalleryFolder.fromJson(api.folders.first)), role: Role.vendor);
    phone.script.addAll(List.filled(3, TransferEnd.refused));
    await tap(t, find.text('Add photos and videos'));
    await t.tap(find.text('From files'));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('1 file left out'), findsOneWidget);
    expect(find.textContaining('missing.jpg'), findsOneWidget);
    await tap(t, find.text('OK'));
    expect(find.text('Upload failed'), findsOneWidget);
    expect(t.takeException(), isNull);
    await tap(t, find.byTooltip('Try again'));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(api.media.length, 71);
    await close(t);
    dir.deleteSync(recursive: true);
  });

  testWidgets('partner: deletes a file from full screen', (t) async {
    await show(t, PartnerFolderScreen(galleryId: 'g1', folder: GalleryFolder.fromJson(api.folders.first)), role: Role.vendor);
    expect(find.text('2 faces'), findsWidgets);
    await tap(t, find.byType(MediaTile));
    await tap(t, find.text('Delete'));
    await tap(t, find.text('Delete').last);
    expect(api.media.length, 69);
    expect(find.byType(MediaViewer), findsNothing);
    await close(t);
  });

  testWidgets('album: client comments, then approves', (t) async {
    api.album = FakeGalleryApi.albumJson();
    await show(t, const AlbumScreen(albumId: 'a1'));
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tap(t, find.byTooltip('Next page'));
    await tap(t, find.byTooltip('Comment on this page'));
    await t.enterText(find.byType(TextField), 'Use the photo with Dadi');
    await t.pump();
    await tap(t, find.text('Add comment'));
    await tap(t, find.text('Comment on the whole album'));
    await t.enterText(find.byType(TextField), 'Darker cover please');
    await t.pump();
    await tap(t, find.text('Add comment'));
    await tap(t, find.text('Send 2 changes'));
    expect(api.bodies['POST /albums/a1/feedback'], {
      'comments': [{'page': 2, 'comment': 'Use the photo with Dadi'}, {'comment': 'Darker cover please'}],
    });
    expect(find.text('Approve album'), findsNothing);

    api.album = FakeGalleryApi.albumJson();
    galleryRev.value++; // "Your album design is ready"
    await settle(t);
    await tap(t, find.text('Approve album'));
    await tap(t, find.text('Approve'));
    expect(api.album!['status'], 'approved');
    await close(t);
  });

  testWidgets('album: history keeps old versions and comments', (t) async {
    api.album = FakeGalleryApi.albumJson();
    await show(t, const AlbumScreen(albumId: 'a1'));
    await tap(t, find.text('History'));
    await t.drag(find.byType(ListView), const Offset(0, -500));
    await settle(t);
    expect(find.text('Use the photo with Dadi'), findsOneWidget);
    await close(t);
  });

  testWidgets('album: partner starts one', (t) async {
    await show(t, section(true), role: Role.vendor);
    await tap(t, find.text('Start the album'));
    await t.enterText(find.byType(TextField), 'Wedding album');
    await t.pump();
    await tap(t, find.text('Start'));
    expect(find.byType(AlbumScreen), findsOneWidget);
    expect(find.text('Add pages'), findsOneWidget);
    await close(t);
  });

  // Every screen in dark mode and with large text: overflow fails the test.
  for (final (name, dark, text, lang) in [('dark', true, 1.0, AppLang.en), ('large text', false, 1.3, AppLang.en), ('Hindi', false, 1.0, AppLang.hi), ('Hindi, large text', true, 1.3, AppLang.hi)]) {
    testWidgets('no overflow: $name', (t) async {
      AppColors.dark = dark;
      api.album = FakeGalleryApi.albumJson();
      final folder = GalleryFolder.fromJson(api.folders.first);
      for (final (role, screen) in <(Role, Widget)>[
        (Role.customer, section(false)),
        (Role.customer, const ClientGalleryScreen(galleryId: 'g1')),
        (Role.customer, const ShareLinksScreen(galleryId: 'g1', downloadsAllowed: true)),
        (Role.customer, const SharedGalleryScreen(token: 'tok')),
        (Role.customer, const FindPhotosScreen(source: OwnGallery('g1'))),
        (Role.customer, const FindPhotosScreen(source: OwnGallery('g1'), consented: true)),
        (Role.customer, const AlbumScreen(albumId: 'a1')),
        (Role.vendor, section(true)),
        (Role.vendor, const PartnerGalleryScreen(galleryId: 'g1')),
        (Role.vendor, PartnerFolderScreen(galleryId: 'g1', folder: folder)),
        (Role.vendor, GallerySettingsScreen(gallery: Gallery.fromJson(api.gallery))),
        (Role.vendor, const GalleryPicksScreen(galleryId: 'g1')),
        (Role.vendor, const AlbumScreen(albumId: 'a1')),
      ]) {
        await show(t, KeyedSubtree(key: UniqueKey(), child: screen), role: role, text: text, state: _as(role)..lang = lang);
        expect(t.takeException(), isNull, reason: '$screen');
      }
      await close(t);
    });
  }
}
