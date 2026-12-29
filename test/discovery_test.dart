// Home, categories, cities and autocomplete (HOME_APP_API.md): JSON, the
// AppState rules against a fake server, and the screens on a small phone.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/discovery.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/customer/categories_screen.dart';
import 'package:tangoproductions/screens/customer/home_screen.dart';
import 'package:tangoproductions/screens/customer/partners_screen.dart';
import 'package:tangoproductions/screens/customer/search_screen.dart';
import 'package:tangoproductions/screens/shared/place_screen.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/widgets/cards.dart';
import 'package:tangoproductions/widgets/discovery_widgets.dart';

const _client = AppUser(id: 'u1', name: 'Simran Kaur', email: 's@example.com');

class FakeDiscoveryApi {
  final calls = <Uri>[];
  bool offline = false;
  bool noPartners = false;
  List<Map<String, dynamic>> cities = [
    {'id': '1', 'name': 'Ludhiana', 'slug': 'ludhiana', 'state': 'Punjab', 'partner_count': 61},
    {'id': '2', 'name': 'Amritsar', 'slug': 'amritsar', 'state': 'Punjab', 'partner_count': 4},
  ];

  http.Client get client => MockClient(_handle);
  Iterable<Uri> to(String path) => calls.where((u) => u.path.endsWith(path));

  static Map<String, dynamic> partner(int i, {String type = 'studio'}) => {
        'id': 'p$i', 'type': type, 'name': 'Wedding Tales Studio and Films $i', 'tagline': 'Weddings across Punjab', 'area': 'Model Town',
        'rating': 4.8, 'review_count': 12, 'starting_price': i.isEven ? null : 125000, 'cover': null, 'avatar': null, 'verified': true,
        'specialties': ['Haldi'],
      };

  static Map<String, dynamic> category(String slug, String en, String hi, {int count = 3, List<String> types = const ['freelancer', 'studio']}) => {
        'id': slug, 'slug': slug, 'name': en, 'names': {'en': en, 'hi': hi},
        'icon_url': null, 'image_url': null, 'partner_types': types, 'partner_count': count,
      };

  static final categories = [
    category('wedding', 'Wedding', 'शादी'),
    category('corporate-events', 'Corporate & events', 'कॉर्पोरेट और इवेंट्स', count: 0),
    category('reels-content', 'Reels & content', 'रील्स', types: ['creator']),
  ];

  http.Response _send(int status, Map<String, dynamic> body) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Future<http.Response> _handle(http.Request req) async {
    if (offline) throw const SocketException('offline');
    final u = req.url, q = u.queryParameters;
    calls.add(u);
    final city = q['city'] == null ? cities.first : cities.where((c) => c['slug'] == q['city']).firstOrNull;
    if (city == null) return _send(404, {'success': false, 'message': 'City not found', 'code': 'CITY_NOT_FOUND'});
    Object? data;
    Map<String, dynamic>? meta;
    final path = u.path.split('/v1').last;
    switch (path) {
      case '/cities':
        data = cities;
      case '/home':
        data = {
          'city': city,
          'banners': [
            for (final (i, l) in [
              {'type': 'category', 'value': 'wedding'},
              {'type': 'search', 'value': 'haldi'},
              null,
            ].indexed)
              {'id': 'b$i', 'title': 'Wedding season offers $i', 'subtitle': 'Book now, up to 20% off', 'image_url': 'https://cdn/x.jpg', 'link': l},
          ],
          'categories': categories,
          'sections': noPartners
              ? []
              : [
                  {'key': 'top_rated', 'title': 'Top rated', 'type': null, 'partners': [partner(1), partner(2)]},
                  {'key': 'creators', 'title': 'Content creators', 'type': 'creator', 'partners': [partner(3, type: 'creator')]},
                  {'key': 'new', 'title': 'New on Art Crew', 'type': null, 'partners': []},
                ],
        };
      case '/categories':
        data = [for (final c in categories) if (q['type'] == null || (c['partner_types'] as List).contains(q['type'])) c];
      case '/partners':
        final page = int.parse(q['page']!), limit = int.parse(q['limit']!);
        data = [for (var i = (page - 1) * limit; i < page * limit && i < 45; i++) partner(i)];
        meta = {'page': page, 'limit': limit, 'total': 45, 'total_pages': (45 / limit).ceil()};
      case '/search/suggest':
        data = {
          'partners': [partner(1)],
          'categories': [{'slug': 'wedding', 'name': 'Wedding', 'icon_url': null}],
          'areas': [{'area': 'Model Town', 'partner_count': 12}],
        };
      case '/search':
        data = {'group_order': ['packages', 'studios'], 'packages': [], 'studios': [partner(1)], 'freelancers': [], 'creators': []};
      default:
        return _send(404, {'success': false, 'message': 'Not found', 'code': 'NOT_FOUND'});
    }
    return _send(200, {'success': true, 'data': data, 'meta': ?meta});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late FakeDiscoveryApi api;

  setUp(() {
    api = FakeDiscoveryApi();
    ApiClient.instance.httpClient = api.client;
    DiscoveryStore.debugMemory = {};
    AppColors.dark = false;
  });
  tearDown(() => DiscoveryStore.debugMemory = null);

  AppState client() => AppState()..debugSeed(user: _client, role: Role.customer);

  group('JSON', () {
    HomeBanner banner(Object? link) => HomeBanner.fromJson({'id': '1', 'image_url': 'https://cdn/x.jpg', 'link': link});
    test('banner links', () {
      expect(banner(null).linkType, isNull);
      expect(banner({'type': 'partner', 'value': 'p1'}).linkType, BannerLinkType.partner);
      expect(banner({'type': 'url', 'value': 'https://a.in'}).linkType, BannerLinkType.url);
      expect(banner({'type': 'url', 'value': 'http://a.in'}).linkType, isNull);
      expect(banner({'type': 'url', 'value': 'intent://x'}).linkType, isNull);
      expect(banner({'type': 'later', 'value': 'x'}).linkType, isNull);
    });

    test('category names fall back to English', () {
      final c = ServiceCategory.fromJson(FakeDiscoveryApi.category('wedding', 'Wedding', 'शादी'))!;
      expect([for (final l in AppLang.values) c.nameIn(l)], ['Wedding', 'शादी']);
      final untranslated = ServiceCategory.fromJson({'slug': 'x', 'name': 'Wedding', 'names': {'en': 'Wedding', 'hi': null}})!;
      expect(untranslated.nameIn(AppLang.hi), 'Wedding');
    });

    test('a saved language that is no longer offered becomes English', () async {
      DiscoveryStore.debugMemory = {'place': '{"lang":"pa","city":{"id":"2","name":"Amritsar","slug":"amritsar"}}'};
      final s = AppState();
      await s.loadPlace();
      expect((s.placeChosen, s.lang, s.city?.slug), (true, AppLang.en, 'amritsar'));
    });

    test('"See all" calls', () {
      PartnerQuery q(String key, [VendorType? t]) => HomeSection(key: key, title: '', type: t, partners: const []).seeAll;
      Map<String, dynamic> sent(PartnerQuery q) => q.toQuery()..removeWhere((_, v) => v == null);
      expect(sent(q('featured')), isEmpty);
      expect(sent(q('top_rated')), {'sort': 'rating'});
      expect(sent(q('new')), {'sort': 'newest'});
      expect(sent(q('photographers', VendorType.photographer)), {'type': 'freelancer'});
      expect(sent(q('creators', VendorType.creator)), {'type': 'creator'});
    });
  });

  group('state', () {
    test('the choice is saved and sent on every call', () async {
      final s = client();
      await s.loadCities();
      s.setPlace(lang: AppLang.hi, city: s.cities.last);
      await s.loadHome();
      await s.suggest('wed');
      await s.fetchCategories(type: VendorType.studio);
      await s.fetchPartners(const PartnerQuery(category: 'wedding'));
      for (final path in ['/home', '/search/suggest', '/categories', '/partners']) {
        expect(api.to(path).last.queryParameters['city'], 'amritsar', reason: path);
        if (path != '/partners') expect(api.to(path).last.queryParameters['lang'], 'hi', reason: path);
      }
      await pumpEventQueue();
      final next = AppState();
      await next.loadPlace();
      expect((next.placeChosen, next.lang, next.city?.slug), (true, AppLang.hi, 'amritsar'));
    });

    test('empty rows are left out', () async {
      final s = client();
      await s.loadHome();
      expect([for (final x in s.home!.sections) x.key], ['top_rated', 'creators']);
      expect(s.city?.slug, 'ludhiana');
    });

    test('offline launch shows the saved home', () async {
      await client().loadHome();
      await pumpEventQueue();
      api.offline = true;
      final s = client();
      await s.loadHome();
      expect(s.home?.sections, hasLength(2));
      expect(s.homeError, isNotNull);

      // Saved for English only.
      final hindi = client()..lang = AppLang.hi;
      await hindi.loadHome();
      expect(hindi.home, isNull);
    });

    test('a removed city goes back to the default', () async {
      final s = client();
      await s.loadCities();
      s.setPlace(city: s.cities.last);
      await s.loadHome();
      api.cities = [api.cities.first];
      final page = await s.fetchPartners(const PartnerQuery());
      expect(page.partners, isNotEmpty);
      await pumpEventQueue();
      expect(s.city?.slug, 'ludhiana');
      expect(s.home?.city?.slug, 'ludhiana');
      expect(s.canPickCity, isFalse);
      expect((await DiscoveryStore.loadPlace())!.$2?.slug, 'ludhiana');
    });

    test('partner sign-up offers the categories of its type', () async {
      final s = AppState();
      List<String> tags() => [for (final (t, _) in s.categoryTags(type: VendorType.studio, fallback: ['Portrait'], keep: ['Haldi'])) t];
      expect(tags(), ['Portrait', 'Haldi']);
      await s.loadCategories();
      expect(tags(), ['Wedding', 'Corporate & events', 'Haldi']);
    });
  });

  group('screens on a small phone', () {
    Future<void> show(WidgetTester t, AppState s, Widget screen) async {
      t.view.physicalSize = const Size(320, 640) * 3;
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(theme: buildTheme(), home: screen)));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
    }

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> tapOn(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await settle(t);
      await t.tap(f);
      await settle(t);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }

    testWidgets('home: banners, categories, rows and "See all"', (t) async {
      final s = client();
      await s.loadHome();
      await s.loadCities();
      await show(t, s, Scaffold(body: HomeScreen(onSeeBookings: () {})));
      expect(find.text('Ludhiana, Punjab'), findsOneWidget);
      expect(find.text('Wedding season offers 0'), findsOneWidget);
      expect(find.text('Wedding'), findsOneWidget);

      await t.tap(find.text('Wedding season offers 0'));
      await settle(t);
      expect(api.to('/partners').last.queryParameters['category'], 'wedding');
      Navigator.of(t.element(find.byType(PartnersScreen))).pop();
      await settle(t);

      await t.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await settle(t);
      await t.tap(find.text('See all').last);
      await settle(t);
      expect(find.byType(PartnersScreen), findsOneWidget);
      await close(t);
    });

    testWidgets('home: no partners yet, then an error without a saved copy', (t) async {
      api.noPartners = true;
      final s = client();
      await s.loadHome();
      await show(t, s, Scaffold(body: HomeScreen(onSeeBookings: () {})));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await settle(t);
      expect(find.text('Partners are joining'), findsOneWidget);

      DiscoveryStore.debugMemory = {};
      api.offline = true;
      final off = client();
      await off.loadHome();
      await show(t, off, Scaffold(body: HomeScreen(onSeeBookings: () {})));
      expect(find.text('Try again'), findsOneWidget);
      await close(t);
    });

    testWidgets('city picker only with two cities or more', (t) async {
      final s = client();
      await s.loadHome();
      await s.loadCities();
      await show(t, s, Scaffold(body: HomeScreen(onSeeBookings: () {})));
      await t.tap(find.text('Ludhiana, Punjab'));
      await settle(t);
      await t.tap(find.text('Amritsar'));
      await settle(t);
      expect(api.to('/home').last.queryParameters['city'], 'amritsar');
      expect(find.text('Amritsar, Punjab'), findsOneWidget);

      api.cities = [api.cities.first];
      final one = client();
      await one.loadHome();
      await one.loadCities();
      await show(t, one, Scaffold(body: HomeScreen(onSeeBookings: () {})));
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
      await close(t);
    });

    testWidgets('autocomplete: 2 characters, debounced, then full search', (t) async {
      final s = client();
      await s.loadHome();
      await show(t, s, const SearchScreen());
      final field = find.byType(TextField);
      await t.enterText(field, 'w');
      await t.pump(const Duration(seconds: 1));
      expect(api.to('/search/suggest'), isEmpty);
      await t.enterText(field, 'we');
      await t.pump(const Duration(milliseconds: 100));
      await t.enterText(field, 'wed');
      await settle(t);
      expect([for (final u in api.to('/search/suggest')) u.queryParameters['q']], ['wed']);
      expect(find.text('Wedding Tales Studio and Films 1'), findsOneWidget);
      expect(find.text('12 partners'), findsOneWidget);

      await t.testTextInput.receiveAction(TextInputAction.search);
      await settle(t);
      expect(api.to('/search').last.queryParameters['q'], 'wed');
      expect(find.byType(VendorListCard), findsOneWidget);

      await t.enterText(field, 'mod');
      await settle(t);
      await t.tap(find.text('Model Town'));
      await settle(t);
      expect(api.to('/partners').last.queryParameters['area'], 'Model Town');
      await close(t);
    });

    testWidgets('listing: pages, type and filters', (t) async {
      final s = client();
      await s.loadHome();
      await show(t, s, PartnersScreen.category(s.categories.first, s.lang));
      expect(api.to('/partners').single.queryParameters,
          {'category': 'wedding', 'city': 'ludhiana', 'sort': 'rating', 'page': '1', 'limit': '20'});
      expect(find.text('Creators'), findsNothing); // wedding is for studios and freelancers
      for (var i = 0; i < 12; i++) {
        await t.drag(find.byType(ListView).last, const Offset(0, -600));
        await t.pump(const Duration(milliseconds: 300));
      }
      await settle(t);
      expect([for (final u in api.to('/partners')) u.queryParameters['page']], ['1', '2', '3']);

      await tapOn(t, find.text('Studios'));
      expect(api.to('/partners').last.queryParameters['type'], 'studio');

      await t.tap(find.text('Filter & sort'));
      await settle(t);
      await t.tap(find.text('Price: low to high'));
      await t.enterText(find.byType(TextField).first, '500');
      await t.enterText(find.byType(TextField).last, '100');
      await t.ensureVisible(find.text('Show partners'));
      await t.tap(find.text('Show partners'));
      await settle(t);
      expect(find.textContaining('at least'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '9000');
      await t.ensureVisible(find.text('Show partners'));
      await settle(t);
      await t.tap(find.text('Show partners'));
      await settle(t);
      final q = api.to('/partners').last.queryParameters;
      expect((q['sort'], q['price_min'], q['price_max'], q['type'], q['category']), ('price_asc', '500', '9000', 'studio', 'wedding'));
      await close(t);
    });

    testWidgets('categories by partner type', (t) async {
      final s = client();
      await s.loadHome();
      await show(t, s, const CategoriesScreen());
      expect(find.byType(CategoryIcon), findsNWidgets(3));
      await tapOn(t, find.text('Creators'));
      expect(api.to('/categories').last.queryParameters['type'], 'creator');
      expect(find.byType(CategoryIcon), findsOneWidget);
      await close(t);
    });

    testWidgets('first launch: language and city', (t) async {
      final s = AppState();
      await s.loadCities();
      var done = false;
      await show(t, s, PlaceScreen(onDone: () => done = true));
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Punjabi'), findsNothing);
      await t.tap(find.text('हिन्दी'));
      await t.drag(find.byType(ListView), const Offset(0, -400));
      await settle(t);
      await t.tap(find.text('Amritsar'));
      await t.tap(find.text('Continue'));
      await settle(t);
      expect((done, s.placeChosen, s.lang, s.city?.slug), (true, true, AppLang.hi, 'amritsar'));
      await close(t);
    });
  });
}
