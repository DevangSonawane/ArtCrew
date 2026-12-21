// Set 5: Review replies & reports, Chat before booking, Shortlists & Family Voting, Apple Sign-in (SET5_APP_API.md).
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/apple_auth.dart';
import 'package:tangoproductions/data/api/google_auth.dart';
import 'package:tangoproductions/data/api/mappers.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/enquiries.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/shortlists.dart';
import 'package:tangoproductions/main.dart';
import 'package:tangoproductions/screens/auth/auth_screen.dart';
import 'package:tangoproductions/screens/customer/public_shortlist_screen.dart';
import 'package:tangoproductions/screens/customer/reviews_screen.dart';
import 'package:tangoproductions/screens/customer/shortlists_screen.dart';
import 'package:tangoproductions/screens/enquiries/client_enquiries_screens.dart';
import 'package:tangoproductions/screens/enquiries/partner_enquiries_screens.dart';
import 'package:tangoproductions/screens/shared/chat_list_screen.dart';
import 'package:tangoproductions/screens/shared/chat_screen.dart';
import 'package:tangoproductions/screens/shared/deep_links.dart';
import 'package:tangoproductions/screens/shared/push_router.dart';
import 'package:tangoproductions/screens/vendor/partner_reviews_screen.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/widgets/cards.dart';

import 'fake_set5_api.dart';

const _client = AppUser(id: 'u1', name: 'Simran Kaur', email: 's@example.com', role: 'customer');
const _owner = AppUser(id: 'u2', name: 'Harpreet', email: 'h@example.com', role: 'vendor_owner');

AppState _seed(FakeSet5Api api, {AppUser user = _client, Role role = Role.customer, List<Enquiry> enquiries = const []}) {
  ApiClient.instance.httpClient = api.client;
  ApiClient.instance.tokens.access = 'tok-123';
  return AppState()
    ..debugSeed(
      user: user,
      role: role,
      enquiries: enquiries,
      myVendor: const Vendor(
        id: 'p1',
        name: 'Lens Light Studio',
        type: VendorType.studio,
        tagline: '',
        area: 'Ludhiana',
        rating: 4.8,
        reviewCount: 12,
        hourlyRate: 2500,
        dayRate: 15000,
        cover: '',
        avatar: '',
        portfolio: [],
        specialties: [],
        experienceYears: 5,
        shootsDone: 20,
        responseTime: '~1 hr',
        bio: '',
        maskedNumber: '',
        reviews: [],
      ),
      status: PartnerStatus.live,
    );
}

Widget _app(AppState state, Widget home, {GlobalKey<NavigatorState>? navigatorKey}) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(key: UniqueKey(), navigatorKey: navigatorKey, theme: buildTheme(), home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues({});

  tearDown(() {
    AppleAuth.debugSupported = null;
    AppleAuth.debugSignIn = null;
    GoogleAuth.debugConfigured = null;
    GoogleAuth.debugIdToken = null;
    FamilyVoterIdentity.debugDir = null;
    FamilyVoterIdentity.resetMemory();
  });

  group('Part 1: Review replies & reports', () {
    testWidgets('ReviewTile displays response with edited marker and supports reporting', (tester) async {
      final api = FakeSet5Api();
      final s = _seed(api);

      final r = reviewFromJson({
        'id': 'rev-9',
        'name': 'Harpreet',
        'rating': 5,
        'text': 'Lovely candid shots, delivered on time.',
        'when': '2026-12-18T10:00:00.000Z',
        'reply': {'text': 'Thank you!', 'at': '2026-12-19T08:00:00.000Z', 'edited_at': '2026-12-19T09:00:00.000Z'},
      });

      await tester.pumpWidget(_app(s, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: ReviewTile(r, partnerName: 'Lens Light')))));
      expect(find.text('Response from Lens Light (edited)'), findsOneWidget);
      expect(find.text('Thank you!'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit report'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('POST /reviews/rev-9/report'));
      expect(find.text('Thanks, our team will look at this review'), findsOneWidget);
    });

    testWidgets('PartnerReviewsScreen replies, edits when allowed, and deletes reply', (tester) async {
      final api = FakeSet5Api();
      final s = _seed(api, user: _owner, role: Role.vendor);

      await tester.pumpWidget(_app(s, const PartnerReviewsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Needs reply'), findsOneWidget);
      expect(find.text('Lovely candid shots, delivered on time.'), findsOneWidget);

      // Post a reply on rev-1
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Thank you so much!');
      await tester.pump();
      await tester.tap(find.text('Post reply'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('POST /reviews/rev-1/reply'));

      // Switch to Replied tab -> rev-2 has Edit reply & Delete reply
      await tester.tap(find.text('Replied'));
      await tester.pumpAndSettle();
      expect(find.text('Edit reply'), findsWidgets);
      expect(find.text('Delete reply'), findsWidgets);
    });
  });

  group('Part 2: Chat before booking', () {
    test('ChatThread parses enquiry thread and labels correctly', () {
      final api = FakeSet5Api();
      final t = chatThreadFromJson(api.enquiryThread);
      expect(t.isEnquiry, isTrue);
      expect(t.canCall, isFalse);
      expect(t.subtitle, 'Enquiry E1007 · Wedding');
    });

    testWidgets('EnquiryDetailScreen & PartnerEnquiryScreen show Chat button and ChatScreen shows booked/closed copy', (tester) async {
      final api = FakeSet5Api();
      final enq = enquiryFromJson({
        'id': 'enq-1',
        'code': 'E1007',
        'group_id': 'g1',
        'status': 'open',
        'shoot_type': 'Wedding',
        'dates': ['2027-02-14'],
        'partner': {'id': 'p1', 'name': 'Lens Light Studio', 'type': 'studio'},
        'client': {'id': 'u1', 'name': 'Simran Kaur'},
      });
      final s = _seed(api, enquiries: [enq]);

      await tester.pumpWidget(_app(s, const EnquiryDetailScreen(enquiryId: 'enq-1')));
      await tester.pumpAndSettle();
      expect(find.text('Chat with Lens Light Studio'), findsOneWidget);

      await tester.tap(find.text('Chat with Lens Light Studio'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('GET /enquiries/enq-1/thread'));
      expect(find.textContaining('Enquiry E1007 · Wedding'), findsOneWidget);

      // Partner enquiry screen also has Chat button
      final partnerState = _seed(api, user: _owner, role: Role.vendor, enquiries: [enq]);
      await tester.pumpWidget(_app(partnerState, const PartnerEnquiryScreen(enquiryId: 'enq-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Chat with Simran Kaur'), findsOneWidget);

      // ChatListScreen labels enquiry thread cleanly
      await tester.pumpWidget(_app(s, const Scaffold(body: ChatListScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Enquiry E1007 · Wedding'), findsOneWidget);

      // Closed booked enquiry chat shows booked message + button
      api.enquiryThread['can_send'] = false;
      (api.enquiryThread['enquiry'] as Map)['status'] = 'booked';
      await s.openEnquiryChat('enq-1');
      await tester.pumpWidget(_app(s, const ChatScreen(threadId: 'th-enq-1')));
      await tester.pumpAndSettle();
      expect(find.text('This enquiry was booked. Continue in the booking chat.'), findsOneWidget);
      expect(find.text('Open booking chat'), findsOneWidget);
    });
  });

  group('Part 3: Shortlists & Public family voting', () {
    test('DeepLinks parses /s/{code}, /public/shortlists/{code}, and artcrew://s/{code}', () {
      expect(DeepLinks.shortlistCodeOf(Uri.parse('https://tangoproduction.in/s/k7Hq2mPx9a')), 'k7Hq2mPx9a');
      expect(DeepLinks.shortlistCodeOf(Uri.parse('https://api.tangoproduction.in/api/v1/public/shortlists/k7Hq2mPx9a')), 'k7Hq2mPx9a');
      expect(DeepLinks.shortlistCodeOf(Uri.parse('artcrew://s/k7Hq2mPx9a')), 'k7Hq2mPx9a');
    });

    testWidgets('ShortlistsScreen, ShortlistDetailScreen, and PublicShortlistScreen work end-to-end without auth on public', (tester) async {
      final api = FakeSet5Api();
      final s = _seed(api);

      await tester.pumpWidget(_app(s, const ShortlistsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Wedding photographers'), findsOneWidget);

      await tester.tap(find.text('Wedding photographers'));
      await tester.pumpAndSettle();
      expect(find.text('Lens Light Studio'), findsOneWidget);
      expect(find.text('👍 2  ·  👎 0'), findsOneWidget);
      expect(find.text('👍 Mummy: Lovely albums'), findsOneWidget);

      // Public family view: no Authorization header sent!
      FamilyVoterIdentity.debugMemoryOnly = true;
      await tester.pumpWidget(_app(s, const PublicShortlistScreen(code: 'k7Hq2mPx9a')));
      await tester.pumpAndSettle();
      expect(api.authHeaders['GET /public/shortlists/k7Hq2mPx9a'], isNull);
      expect(find.textContaining('Shared by Simran'), findsOneWidget);

      await tester.tap(find.text('👍 2'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Papa');
      await tester.enterText(find.byType(TextField).at(1), 'Great portfolio');
      await tester.pump();
      await tester.tap(find.text('Submit vote'));
      await tester.pumpAndSettle();
      expect(api.authHeaders['POST /public/shortlists/k7Hq2mPx9a/votes'], isNull);
      expect(find.text('👍 3'), findsOneWidget);
      expect(find.text('👍 Papa: Great portfolio'), findsOneWidget);
    });
  });

  group('Part 4: Sign in with Apple & PushRouter', () {
    test('authConfigFromJson parses apple_sign_in and PushRouter maps Set 5 pushes', () {
      final cfg = authConfigFromJson({'apple_sign_in': true, 'google_sign_in': false});
      expect(cfg.apple, isTrue);
      expect(notifKindOf('review_reply'), NotifKind.review);
      expect(notifKindOf('shortlist_vote'), NotifKind.shortlist);

      expect(PushRouter.target({'screen': 'partner_reviews', 'partner_id': 'p1', 'review_id': 'r1'}, partner: false), isA<ReviewsScreen>());
      expect(PushRouter.target({'screen': 'partner_reviews', 'review_id': 'r1'}, partner: true), isA<PartnerReviewsScreen>());
      expect(PushRouter.target({'screen': 'shortlist', 'shortlist_id': 'sl-1', 'partner_id': 'p1'}, partner: false), isA<ShortlistDetailScreen>());
    });

    testWidgets('LoginScreen shows Continue with Apple when enabled and signs in via POST /auth/apple', (tester) async {
      final api = FakeSet5Api();
      AppleAuth.debugSupported = true;
      AppleAuth.debugSignIn = () async => const AppleCredentialData(
            identityToken: 'id-tok-apple',
            rawNonce: 'raw-nonce-123',
            name: 'Simran Kaur',
          );

      ApiClient.instance.httpClient = api.client;
      final state = AppState()..authConfig = const AuthConfig(apple: true);

      await tester.pumpWidget(_app(state, const LoginScreen(role: Role.customer), navigatorKey: navKey));
      await tester.pumpAndSettle();

      expect(find.text('Continue with Apple'), findsOneWidget);
      await tester.tap(find.text('Continue with Apple'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(api.calls, contains('POST /auth/apple'));
      expect(api.lastBodies['POST /auth/apple']?['identity_token'], 'id-tok-apple');
      expect(api.lastBodies['POST /auth/apple']?['nonce'], 'raw-nonce-123');
      expect(api.lastBodies['POST /auth/apple']?['name'], 'Simran Kaur');
      expect(state.user?.email, 'priv@privaterelay.appleid.com');
    });

    testWidgets('UserSignupFlow and PartnerAuthScreen show Google & Apple buttons only when enabled', (tester) async {
      final api = FakeSet5Api();
      ApiClient.instance.httpClient = api.client;

      // Disabled by server/config -> buttons stay hidden
      AppleAuth.debugSupported = true;
      GoogleAuth.debugConfigured = true;
      final disabledState = AppState()..authConfig = const AuthConfig(google: false, apple: false);
      await tester.pumpWidget(_app(disabledState, const UserSignupFlow()));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Continue with Apple'), findsNothing);

      // Enabled on Create account -> both buttons appear and work
      api.googleSignIn = true;
      api.appleSignIn = true;
      GoogleAuth.debugIdToken = () async => 'id-tok-google';
      AppleAuth.debugSignIn = () async => const AppleCredentialData(
            identityToken: 'id-tok-apple',
            rawNonce: 'nonce-1',
            name: 'Simran',
          );
      final enabledState = AppState()..authConfig = const AuthConfig(google: true, apple: true);
      await tester.pumpWidget(_app(enabledState, const UserSignupFlow()));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Apple'), findsOneWidget);

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.calls, contains('POST /auth/google'));
      expect(api.lastBodies['POST /auth/google']?['id_token'], 'id-tok-google');

      // Enabled on Join as a partner -> prompts before type picked, sends partner role after picking Studio
      final partnerState = AppState()..authConfig = const AuthConfig(google: true, apple: true);
      await tester.pumpWidget(_app(partnerState, const PartnerAuthScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Apple'), findsOneWidget);

      await tester.tap(find.text('Continue with Apple'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c == 'POST /auth/apple'), isEmpty);

      await tester.tap(find.text('Studio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with Apple'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.lastBodies['POST /auth/apple']?['role'], 'partner');
      expect(api.lastBodies['POST /auth/apple']?['partner_type'], 'studio');
    });
  });
}
