// Main packages, combos, scoped add-ons and portfolio albums
// (PACKAGES_PORTFOLIO_API.md), against a small fake server.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/mappers.dart';
import 'package:tangoproductions/data/discovery.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/auth/creator_signup_screen.dart';
import 'package:tangoproductions/screens/customer/booking_flow_screen.dart';
import 'package:tangoproductions/screens/customer/package_group_screen.dart';
import 'package:tangoproductions/screens/customer/vendor_detail_screen.dart';
import 'package:tangoproductions/screens/vendor/main_package_screens.dart';
import 'package:tangoproductions/screens/vendor/packages_screen.dart';
import 'package:tangoproductions/screens/vendor/portfolio_albums_screen.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/widgets/package_widgets.dart';

Map<String, dynamic> _profile() => {
      'id': 'p1',
      'type': 'freelancer',
      'name': 'Aman Lens',
      'status': 'live',
      'day_rate': 16000,
      'cover_url': 'https://cdn/1.jpg',
      'avatar_url': 'https://cdn/me.jpg',
      'portfolio': ['https://cdn/1.jpg', 'https://cdn/2.jpg', 'https://cdn/3.jpg'],
      'portfolio_albums': [
        {'name': 'Maternity', 'photos': ['https://cdn/1.jpg', 'https://cdn/2.jpg']},
        {'name': 'New Born', 'photos': ['https://cdn/3.jpg']},
      ],
      'package_groups': [
        {
          'id': 'g1',
          'name': 'Maternity Shoots',
          'category': 'maternity',
          'description': 'Studio maternity sessions.',
          'cover_url': null,
          'booking_amount': 2000,
          'starting_price': 12000,
          'facilities': [
            {'name': 'Studio setups', 'description': 'Themed', 'optional': false},
            {'name': 'Hair & makeup', 'description': null, 'optional': true},
          ],
          'terms': [
            {'title': 'Delivery', 'points': ['Within 10 working days.']},
          ],
          'packages': [
            {
              'id': 's1', 'name': 'Signature', 'badge': 'Most popular', 'category': 'maternity', 'price': 25000, 'combo': false, 'duration': '2 hours',
              'deliverables': [{'count': 40, 'label': 'edited photos'}, {'label': 'Short reel'}], 'inclusions': ['3 setups'], 'bonuses': ['Frame'], 'parts': [],
              'addons': [{'id': 'a1', 'name': 'Hair and makeup', 'price': 2000, 'kind': 'makeup', 'package_id': 's1'}],
            },
            {
              'id': 's2', 'name': 'Bump to Baby Combo', 'price': 45000, 'combo': true, 'duration': '',
              'deliverables': [], 'inclusions': [], 'bonuses': [],
              'parts': [
                {'id': 'x1', 'name': 'Maternity shoot', 'price': null, 'duration': '2 hours', 'deliverables': [{'label': '30+ edited photos'}]},
                {'id': 'x2', 'name': 'Newborn shoot', 'price': null, 'inclusions': ['Props included']},
              ],
              'addons': [],
            },
          ],
          'addons': [{'id': 'a2', 'name': 'Home shoot', 'price': 2500, 'kind': 'travel', 'group_id': 'g1'}],
        },
      ],
      'packages': [
        {'id': 's1', 'name': 'Signature', 'price': 25000},
        {'id': 's2', 'name': 'Bump to Baby Combo', 'price': 45000, 'parts': [{'id': 'x1', 'name': 'Maternity shoot'}, {'id': 'x2', 'name': 'Newborn shoot'}]},
        {'id': 's3', 'name': 'Birthday', 'occasion': 'Birthday', 'price': 9000, 'duration': '4 hours'},
      ],
      'addons': [
        {'id': 'a1', 'name': 'Hair and makeup', 'price': 2000, 'kind': 'makeup', 'package_id': 's1'},
        {'id': 'a2', 'name': 'Home shoot', 'price': 2500, 'kind': 'travel', 'group_id': 'g1'},
        {'id': 'a3', 'name': 'Extra lights', 'price': 500, 'kind': 'lighting'},
      ],
    };

class _Server {
  final sent = <(String, Map<String, dynamic>)>[];
  http.Client get client => MockClient((r) async {
        final path = r.url.path.split('/api/v1').last;
        final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
        if (r.method != 'GET') sent.add(('${r.method} $path', body));
        http.Response ok(Object d) => http.Response(jsonEncode({'success': true, 'data': d}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        final hidden = {'id': 'g9', 'name': 'Old shoots', 'active': false, 'packages': [{'id': 's9', 'name': 'Old one', 'price': 1}], 'addons': []};
        if (r.method == 'DELETE' && path.contains('package-groups')) {
          return http.Response(jsonEncode({'success': false, 'code': 'GROUP_NOT_EMPTY', 'message': 'Move its 2 packages first.'}), 409);
        }
        if (path == '/partners/me/package-groups' && r.method == 'GET') return ok([...(_profile()['package_groups'] as List), hidden]);
        if (path == '/partners/me/blocks') return ok([]);
        if (path == '/partners/me' && r.method == 'PATCH') return ok({..._profile(), ...body});
        if (r.method == 'GET' && path.startsWith('/partners/') && !path.endsWith('availability')) return ok(_profile());
        if (r.method == 'GET') return ok([]);
        return ok({'id': path.split('/').last, ...body});
      });
}

const _owner = AppUser(id: 'u1', name: 'Aman', email: 'a@example.com', role: 'vendor_owner', phoneVerified: true);

Future<AppState> _partner() async {
  final s = AppState()..debugSeed(user: _owner, role: Role.vendor, myVendor: vendorFromJson(_profile()), status: PartnerStatus.live);
  await s.loadMyPartner();
  return s;
}

Future<void> _show(WidgetTester t, AppState s, Widget screen) async {
  await t.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(theme: buildTheme(), home: screen)));
  await t.pump(const Duration(seconds: 2));
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

void main() {
  late _Server server;
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    AppColors.dark = false;
    DiscoveryStore.debugMemory = {};
    server = _Server();
    ApiClient.instance.httpClient = server.client;
  });
  tearDown(() => DiscoveryStore.debugMemory = null);

  group('reading', () {
    final c = catalogueFromJson(_profile());

    test('main packages, sub packages and add-ons fit together', () {
      expect(c.packagesIn('g1').map((p) => p.id), ['s1', 's2']);
      expect(c.loosePackages.map((p) => p.id), ['s3']);
      expect(c.startingPrice('g1'), 25000);
      expect(c.groups.single.facilities.last.optional, isTrue);
      expect(c.packages.first.deliverables.map((d) => '$d'), ['40 edited photos', 'Short reel']);
      expect(c.packages.first.occasion, 'Maternity');
    });

    test('an add-on goes only with the packages it belongs to', () {
      String ids(String id) => c.addOnsFor(c.packages.firstWhere((p) => p.id == id)).map((a) => a.id).join(' ');
      expect((ids('s1'), ids('s2'), ids('s3')), ('a1 a2 a3', 'a2 a3', 'a3'));
      expect(c.addOnsFor(null).map((a) => a.id), ['a3']);
    });

    test('a combo has one price and nothing to pick', () {
      final p = c.packages.firstWhere((p) => p.id == 's2');
      expect((p.combo, p.hasParts, p.price, p.priceFor(const [])), (true, false, 45000, 45000));
    });

    test('albums, with the flat list kept', () {
      final v = vendorFromJson(_profile());
      expect((v.albums.map((a) => a.name).join(','), v.portfolio.length), ('Maternity,New Born', 3));
    });
  });

  group('sending', () {
    test('combo parts go without prices, with the package price', () {
      final p = catalogueFromJson(_profile()).packages.firstWhere((p) => p.id == 's2');
      final j = packageToJson(p);
      expect((j['price'], j['group_id']), (45000, 'g1'));
      expect((j['parts'] as List).any((x) => (x as Map).containsKey('price')), isFalse);
      expect(((j['parts'] as List).first as Map)['deliverables'], [{'label': '30+ edited photos'}]);
    });

    test('detaching a package and clearing a badge send null', () {
      const old = Package(id: 'x', name: 'A', occasion: 'Other', price: 1, duration: '', groupId: 'g1', badge: 'Hot');
      const now = Package(id: 'x', name: 'A', occasion: 'Other', price: 1, duration: '');
      final j = packageToJson(now, old: old);
      expect((j.containsKey('group_id'), j['group_id'], j.containsKey('badge'), j.containsKey('category')), (true, null, true, false));
      expect(packageToJson(now).containsKey('group_id'), isFalse);
    });

    test('an add-on never sends both scopes', () {
      const g = AddOn(id: 'a', name: 'A', price: 1, kind: AddOnKind.reel, groupId: 'g1');
      const p = AddOn(id: 'a', name: 'A', price: 1, kind: AddOnKind.reel, packageId: 's1');
      const all = AddOn(id: 'a', name: 'A', price: 1, kind: AddOnKind.reel);
      expect(addOnToJson(p, old: g), {'name': 'A', 'price': 1, 'kind': 'reel', 'package_id': 's1'});
      expect(addOnToJson(all, old: g), {'name': 'A', 'price': 1, 'kind': 'reel', 'group_id': null});
      expect(addOnToJson(all), {'name': 'A', 'price': 1, 'kind': 'reel'});
    });

    test('editing a main package sends only what changed', () async {
      final s = await _partner();
      final g = s.myGroups.first;
      await s.saveGroup(g.copyWith(active: false));
      expect(server.sent.last.$1, 'PATCH /partners/me/package-groups/g1');
      expect(server.sent.last.$2, {'active': false});
      server.sent.clear();
      await s.saveGroup(s.myGroups.last);
      expect(server.sent, isEmpty);
    });
  });

  test('hidden main packages load for the partner but not for clients', () async {
    final s = await _partner();
    expect(s.myGroups.map((g) => g.id), ['g1', 'g9']);
    expect(s.myPackages.map((p) => p.id).toSet(), {'s1', 's2', 's3', 's9'});
    expect(s.catalogueFor('p1').groups.map((g) => g.id), ['g1']);
    expect(s.packagesFor('p1').any((p) => p.id == 's9'), isFalse);
  });

  testWidgets('booking a combo sends no parts, and drops add-ons that stop fitting', (t) async {
    t.view.physicalSize = const Size(400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final v = vendorFromJson(_profile());
    final s = AppState()
      ..debugSeed(
        user: const AppUser(id: 'c1', name: 'Simran', email: 's@example.com'),
        role: Role.customer,
        vendors: [v],
        catalogues: {'p1': catalogueFromJson(_profile())},
      );
    await _show(t, s, BookingFlowScreen(vendor: v));
    await t.tap(find.text('Hair and makeup'));
    await t.tap(find.text('Extra lights'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('₹27,500'), findsOneWidget);
    await t.tap(find.text('Bump to Baby Combo'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Hair and makeup'), findsNothing);
    expect(find.text('Services'), findsNothing);
    expect(find.text('₹45,500'), findsOneWidget);
    await _close(t);
  });

  testWidgets('making a main package', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = (await t.runAsync(_partner))!;
    await _show(t, s, const MainPackageFormScreen());
    await t.enterText(find.byType(TextField).first, 'Newborn Shoots');
    await t.tap(find.text('Add what\'s included'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'e.g. Studio setups'), 'Props');
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add a section'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Title, e.g. Delivery'), 'Delivery');
    await t.enterText(find.widgetWithText(TextField, 'e.g. Edited photos in 10 working days'), 'In 10 days');
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('Create main package'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(server.sent.last.$1, 'POST /partners/me/package-groups');
    expect(server.sent.last.$2, {
      'name': 'Newborn Shoots',
      'facilities': [{'name': 'Props'}],
      'terms': [{'title': 'Delivery', 'points': ['In 10 days']}],
      'active': true,
      'sort_order': 1,
    });
    await _close(t);
  });

  testWidgets('a combo made in the editor has unpriced parts', (t) async {
    t.view.physicalSize = const Size(400, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Package? saved;
    const g = PackageGroup(id: 'g1', name: 'Maternity Shoots', category: 'maternity');
    await _show(t, AppState(), Builder(
      builder: (c) => Scaffold(body: TextButton(onPressed: () async => saved = await showPackageEditor(c, group: g, groups: const [g]), child: const Text('go'))),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Package price'), '45000');
    await t.tap(find.text('Combo, one price'));
    await t.pump();
    await t.tap(find.text('Add a service'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Price for this service'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Event name, e.g. Haldi'), 'Newborn shoot');
    await t.pump();
    await t.tap(find.text('Add service'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'In words, e.g. 20–25 edited photos'), '20–25 HD photos');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    // Priced separately, the part would need a price first.
    await t.tap(find.text('A price each'));
    await t.pump();
    expect(find.text('Add a price'), findsOneWidget);
    await t.tap(find.text('Combo, one price'));
    await t.pump();
    await t.tap(find.text('Add package'));
    await t.pumpAndSettle();
    expect((saved!.combo, saved!.price, saved!.groupId, saved!.category), (true, 45000, 'g1', 'maternity'));
    expect(saved!.deliverables.map((d) => (d.count, d.label)), [(null, '20–25 HD photos')]);
  });

  testWidgets('moving a photo saves albums, never the flat list', (t) async {
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = (await t.runAsync(_partner))!;
    await _show(t, s, Builder(
      builder: (c) => TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const PortfolioAlbumsScreen())), child: const Text('go')),
    ));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('COVER'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Move to New Born'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      await t.tap(find.text('Save portfolio'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    // The cover follows the first photo; the separately uploaded avatar stays.
    expect(server.sent.last.$2, {
      'portfolio_albums': [
        {'name': 'Maternity', 'photos': ['https://cdn/2.jpg']},
        {'name': 'New Born', 'photos': ['https://cdn/3.jpg', 'https://cdn/1.jpg']},
      ],
      'cover_url': 'https://cdn/2.jpg',
    });
    await _close(t);
  });

  testWidgets('saving the work step keeps the albums', (t) async {
    t.view.physicalSize = const Size(400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = (await t.runAsync(_partner))!;
    await _show(t, s, const CreatorSignupScreen(startAt: 'work'));
    expect(find.text('Edit albums'), findsOneWidget);
    await t.tap(find.text('Maternity').first);
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.textContaining('Continue').last);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(server.sent.last.$1, 'PATCH /partners/me');
    expect(server.sent.last.$2.keys.toSet().intersection({'portfolio', 'portfolio_albums', 'cover_url'}), isEmpty);
    await _close(t);
  });

  testWidgets('deleting a full main package shows the server\'s reason', (t) async {
    final s = (await t.runAsync(_partner))!;
    Object? error;
    await t.runAsync(() => s.removeGroup('g1').catchError((Object e) => error = e));
    expect((error as ApiException).userMessage, 'Move its 2 packages first.');
    expect(s.myGroups.length, 2);
  });

  for (final l in AppLang.values) {
    testWidgets('new screens fit a small phone (${l.english})', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(_partner))!..lang = l;
      final v = s.myVendor!;
      final overflow = <String>[];
      final before = FlutterError.onError;
      FlutterError.onError = (d) {
        if (d.exceptionAsString().contains('overflowed')) overflow.add(d.toString().split('\n').take(12).join('\n'));
      };
      for (final w in [
        const PackagesScreen(),
        const MainPackageScreen(groupId: 'g1'),
        MainPackageFormScreen(existing: s.myGroups.first),
        const PortfolioAlbumsScreen(),
        VendorDetailScreen(vendor: v),
        PackageGroupScreen(vendor: v, groupId: 'g1', onBook: (_) {}, onEnquire: (_) {}),
        BookingFlowScreen(vendor: v),
      ]) {
        await _show(t, s, w);
        for (var i = 0; i < 8; i++) {
          await t.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -450), warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 600));
        }
        await _close(t);
      }
      await _show(t, s, Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showAddOnEditor(c, groupId: 'g1'), child: const Text('go')))));
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await _close(t);
      FlutterError.onError = before;
      s.lang = AppLang.en;
      expect(overflow, isEmpty);
    });
  }
}
