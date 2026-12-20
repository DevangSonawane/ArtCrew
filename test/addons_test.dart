// Add-ons: the description is optional, and the pricing step says what's missing.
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
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/auth/creator_signup_screen.dart';
import 'package:tangoproductions/screens/vendor/packages_screen.dart';
import 'package:tangoproductions/state/app_state.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('a blank description is never sent as an empty string', () {
    const a = AddOn(id: 'a1', name: 'Props charges', price: 5000, kind: AddOnKind.props);
    expect(addOnToJson(a).containsKey('description'), isFalse);
    final cleared = addOnToJson(a, clearDescription: true);
    expect(cleared.containsKey('description'), isTrue);
    expect(cleared['description'], isNull);
    expect(addOnToJson(a.copyWith(description: ' Sofas '))['description'], 'Sofas');
  });

  Future<void> openSheet(WidgetTester tester, AppState s) async {
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (c) => Scaffold(body: TextButton(onPressed: () => showAddOnEditor(c), child: const Text('open'))),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '5000');
    await tester.pump();
    await tester.tap(find.text('Add to my packages'));
    await tester.pumpAndSettle();
  }

  testWidgets('an add-on saves without a description', (tester) async {
    Map<String, dynamic>? sent;
    ApiClient.instance.httpClient = MockClient((req) async {
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode({'success': true, 'data': {'id': 's1', ...sent!}}), 201);
    });
    final s = AppState();
    await openSheet(tester, s);
    expect(sent, {'name': 'Lighting charges', 'price': 5000, 'kind': 'lighting'});
    expect(s.myAddOns.single.id, 's1');
    expect(find.text('New add-on'), findsNothing);
  });

  testWidgets('a server error shows inside the sheet', (tester) async {
    ApiClient.instance.httpClient = MockClient((_) async => http.Response(
        jsonEncode({
          'success': false,
          'code': 'VALIDATION_ERROR',
          'message': 'Invalid',
          'errors': [{'field': 'price', 'message': 'Price is too high'}],
        }),
        422));
    await openSheet(tester, AppState());
    expect(find.text('New add-on'), findsOneWidget);
    expect(find.text('Price is too high'), findsOneWidget);
  });

  testWidgets('pricing step says the full-day rate is missing', (tester) async {
    final s = AppState()
      ..debugSeed(
        user: const AppUser(id: 'u1', name: 'Aman', email: 'a@example.com', phone: '9876543210', role: 'vendor_owner'),
        role: Role.vendor,
        myVendor: vendorFromJson({'id': 'p1', 'type': 'freelancer', 'name': 'Aman Lens'}),
        myAddOns: const [AddOn(id: 'a1', name: 'Props charges', price: 5000, kind: AddOnKind.props)],
      );
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(theme: buildTheme(), home: const CreatorSignupScreen(startAt: 'pricing')),
    ));
    await tester.pump(const Duration(seconds: 3));
    const hint = 'Enter your full-day rate to continue';
    expect(find.text(hint), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '16000');
    await tester.pump();
    expect(find.text(hint), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
