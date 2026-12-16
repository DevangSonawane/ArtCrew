// Phase 3: booking JSON, the hold/pay rules in AppState, and the booking flow.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/format.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/mappers.dart';
import 'package:tangoproductions/data/mock_data.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/customer/booking_flow_screen.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/widgets/booking_calendar.dart';

import 'fake_bookings_api.dart';

const _user = AppUser(id: 'u1', name: 'Harpreet Kaur', email: 'h@example.com', role: 'customer', area: 'Model Town');

AppState _client(FakeBookingsApi api) {
  ApiClient.instance.httpClient = api.client;
  return AppState()..debugSeed(user: _user, role: Role.customer, vendors: mockVendors, packages: seedPackages());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('JSON', () {
    test('booking from the spec', () {
      final b = bookingFromJson({
        'id': '2c4e',
        'code': 'AC1042',
        'status': 'pending',
        'kind': 'package',
        'shoot_type': 'Wedding',
        'partner': {'id': '8b1d', 'type': 'freelancer', 'name': 'Gurpreet Clicks', 'area': 'Model Town', 'avatar': null, 'cover': null},
        'client': {'id': '3f6c', 'name': 'Harpreet Kaur', 'avatar': null},
        'package': {'id': '5d7e', 'name': 'Wedding Functions'},
        'dates': ['2027-02-15', '2027-02-14'],
        'start_hour': null,
        'hours': null,
        'items': [
          {'kind': 'event', 'ref_id': 'x', 'name': 'Haldi', 'unit_price': 15000, 'quantity': 1, 'amount': 15000},
        ],
        'total': 20000,
        'advance': 6000,
        'balance': 14000,
        'refund_amount': 0,
        'respond_by': '2027-02-02T10:35:12.000Z',
        'reviewed': false,
        'created_at': '2027-02-01T10:30:00.000Z',
        'actions': {'pay': false, 'cancel': true, 'reschedule': true, 'invoice': true},
        'cancel_preview': {'refund_percent': 100, 'refund_amount': 6000},
        'payments': [
          {'kind': 'advance', 'amount': 6000, 'status': 'paid', 'method': 'upi', 'gateway': 'razorpay'},
        ],
      });
      expect(b.status, BookingStatus.pending);
      expect(b.dates, [DateTime(2027, 2, 14), DateTime(2027, 2, 15)]);
      expect(b.slotLabel, 'Wedding Functions');
      expect(b.items.single.name, 'Haldi');
      expect(b.actions.cancel, isTrue);
      expect(b.actions.accept, isFalse);
      expect(b.cancelPreview, (percent: 100, amount: 6000));
      expect(b.payments.single.isRefund, isFalse);
    });

    test('hourly and full-day studio times', () {
      Booking b(Map<String, dynamic> x) => bookingFromJson({'id': '1', 'status': 'confirmed', 'dates': ['2027-02-14'], ...x});
      expect(b({'kind': 'hourly', 'start_hour': 11, 'hours': 3}).slotLabel, '11:00 AM – 2:00 PM');
      expect(b({'kind': 'full_day', 'start_hour': 9, 'hours': 12}).slotLabel, 'Full day');
      expect(hourLabel(24), '12:00 AM');
    });

    test('requests send only what applies', () {
      final day = [DateTime(2027, 2, 14)];
      expect(bookingRequestToJson(BookingRequest(partnerId: 'p', dates: day, startHour: 11, hours: 3)), {
        'partner_id': 'p',
        'dates': ['2027-02-14'],
        'start_hour': 11,
        'hours': 3,
      });
      expect(bookingRequestToJson(BookingRequest(partnerId: 'p', dates: day, fullDay: true, notes: 'hi')), {
        'partner_id': 'p',
        'dates': ['2027-02-14'],
        'full_day': true,
      });
    });
  });

  test('a start time must fit before closing and skip busy hours', () {
    expect(hoursFree(9, 3, 21, {12}), isTrue);
    expect(hoursFree(10, 3, 21, {12}), isFalse);
    expect(hoursFree(19, 3, 21, {}), isFalse);
  });

  group('AppState', () {
    final request = BookingRequest(partnerId: 'p1', dates: [DateTime(2027, 2, 14)]);

    test('hold, failed payment, retry, then pending', () async {
      final s = _client(FakeBookingsApi());
      final held = await s.holdBooking(request);
      final order = s.orderFor(held)!;
      await expectLater(s.mockPay(order, success: false), throwsA(isA<ApiException>()));
      expect(s.bookingById(held.id)!.status, BookingStatus.held);
      expect(s.orderFor(held), isNotNull);
      await s.mockPay(order, success: true);
      expect(s.bookingById(held.id)!.status, BookingStatus.pending);
      expect(s.orderFor(held), isNull);
    });

    test('a hold whose answer was lost is released before retrying', () async {
      final api = FakeBookingsApi()..dropNextHold = true;
      final s = _client(api);
      await expectLater(s.holdBooking(request), throwsA(isA<ApiException>()));
      expect(api.bookings['b1']!['status'], 'held');
      final b = await s.holdBooking(request); // would be SLOT_TAKEN otherwise
      expect(b.id, 'b2');
      expect(api.bookings['b1']!['status'], 'expired');
    });

    test('a slow list load does not undo a newer status', () async {
      final api = FakeBookingsApi();
      final s = _client(api);
      final held = await s.holdBooking(request);
      var first = true;
      api.beforeList = () async {
        if (!first) return;
        first = false;
        await s.mockPay(s.orderFor(held)!, success: true);
      };
      await s.loadBookings();
      expect(s.bookingById(held.id)!.status, BookingStatus.pending);
    });
  });

  testWidgets('book a package: quote, hold, back releases, pay, request sent', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.dark = false;
    final api = FakeBookingsApi();
    final s = _client(api);
    final vendor = mockVendors.firstWhere((v) => seedPackages()[v.id]?.any((p) => p.hasParts) ?? false);
    final package = seedPackages()[vendor.id]!.firstWhere((p) => p.hasParts);

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(theme: buildTheme(), home: BookingFlowScreen(vendor: vendor, initialPackage: package)),
    ));
    await tester.pump(const Duration(seconds: 1));

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await tap(find.text('Continue')); // no date yet: nothing is sent
    expect(api.calls, isNot(contains('POST /bookings/quote')));

    await tap(find.byTooltip('Next month'));
    await tap(find.text('15'));
    await tap(find.text('Continue'));
    expect(find.text('Review & pay'), findsOneWidget);
    final pay = find.textContaining(RegExp(r'^Pay ₹'));

    // Close the checkout: the time stays held, and going back frees it.
    await tap(pay);
    expect(find.text('Test payment'), findsOneWidget);
    await tester.tapAt(const Offset(200, 50));
    await tester.pump(const Duration(seconds: 1));
    expect(api.bookings['b1']!['status'], 'held');
    await tap(find.byIcon(Icons.arrow_back_ios_new_rounded).first);
    expect(api.bookings['b1']!['status'], 'expired');

    await tap(find.text('Continue'));
    await tap(pay);
    await tap(find.textContaining(RegExp(r'^Pay ₹')).last);
    expect(api.bookings['b2']!['status'], 'pending');
    expect(find.text('Request sent'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
