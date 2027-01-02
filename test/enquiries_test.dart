// Enquiries & quotations (ENQUIRIES_APP_API.md): JSON, the AppState flows
// against a fake server, and every new screen on a small phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/enquiries.dart';
import 'package:tangoproductions/data/mock_data.dart';
import 'package:tangoproductions/data/order_store.dart';
import 'package:tangoproductions/data/payouts.dart';
import 'package:tangoproductions/screens/customer/booking_success_screen.dart';
import 'package:tangoproductions/screens/vendor/payouts_screen.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/enquiries/client_enquiries_screens.dart';
import 'package:tangoproductions/screens/enquiries/partner_enquiries_screens.dart';
import 'package:tangoproductions/screens/enquiries/quotation_editor_screen.dart';
import 'package:tangoproductions/screens/enquiries/quotation_screen.dart';
import 'package:tangoproductions/screens/enquiries/send_enquiry_screen.dart';
import 'package:tangoproductions/screens/shared/push_router.dart';
import 'package:tangoproductions/state/app_state.dart';

import 'fake_enquiries_api.dart';

const _client = AppUser(id: 'u1', name: 'Simran Kaur', email: 's@example.com', role: 'customer', phoneVerified: true);
const _owner = AppUser(id: 'u9', name: 'Gurpreet Singh', email: 'g@example.com', role: 'vendor_owner');

AppState _clientState(FakeEnquiriesApi api) {
  ApiClient.instance.httpClient = api.client;
  return AppState()..debugSeed(user: _client, role: Role.customer, vendors: mockVendors, packages: seedPackages());
}

AppState _partnerState(FakeEnquiriesApi api, {VendorType type = VendorType.photographer}) {
  ApiClient.instance.httpClient = api.client;
  final v = mockVendors.firstWhere((v) => v.type == type);
  return AppState()..debugSeed(user: _owner, role: Role.vendor, myVendor: v, status: PartnerStatus.live);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('JSON', () {
    test('enquiry from the spec (client view)', () {
      final e = enquiryFromJson({
        'id': 'e1',
        'code': 'E1001',
        'group_id': 'g1',
        'status': 'quoted',
        'shoot_type': 'Wedding',
        'dates': ['2027-02-15', '2027-02-14'],
        'start_hour': null,
        'location': 'Hotel Park Plaza, Ludhiana',
        'guests': 400,
        'budget_min': 80000,
        'budget_max': 150000,
        'details': 'Haldi on the 14th…',
        'reference_images': ['https://cdn/x.jpg'],
        'quotation': {'id': 'q1', 'code': 'Q1001', 'status': 'sent', 'total': 85000, 'advance': 25500, 'valid_until': '2026-12-24', 'revision': 2},
        'partner': {'id': 'p1', 'name': 'Lens Light', 'type': 'freelancer', 'rating': 4.8, 'review_count': 23},
        'last_activity_at': '2026-12-17T10:00:00.000Z',
        'created_at': '2026-12-16T10:00:00.000Z',
      });
      expect(e.status, EnquiryStatus.quoted);
      expect(e.dates, [DateTime(2027, 2, 14), DateTime(2027, 2, 15)]);
      expect(e.groupId, 'g1');
      expect(e.quotation!.total, 85000);
      expect(e.quotation!.validUntil, DateTime(2026, 12, 24));
      expect(e.hasLiveQuote, isTrue);
      expect(e.partner!.rating, 4.8);
      expect(e.crmStatus, isNull, reason: 'clients never see CRM status');
      expect(e.client, isNull);
    });

    test('partner view: CRM, client, notes and follow-ups', () {
      final e = enquiryFromJson({
        'id': 'e1',
        'status': 'open',
        'crm_status': 'follow_up',
        'client': {'id': 'u1', 'name': 'Simran', 'avatar': null},
        'notes': [
          {'id': 'n1', 'note': 'Bring 2nd shooter', 'created_at': '2026-12-17T10:00:00Z'},
        ],
        'followups': [
          {'id': 'f1', 'due_at': '2026-12-20T10:00:00+05:30', 'note': 'Call', 'done_at': null},
          {'id': 'f2', 'due_at': '2026-12-19T10:00:00+05:30', 'done_at': '2026-12-19T10:05:00+05:30'},
        ],
        'quotations': [
          {'id': 'q2', 'status': 'sent', 'total': 80000},
          {'id': 'q1', 'status': 'withdrawn', 'total': 90000},
        ],
      });
      expect(e.crmStatus, CrmStatus.followUp);
      expect((e.client!.id, e.client!.name), ('u1', 'Simran'));
      expect(e.notes.single.note, 'Bring 2nd shooter');
      expect(e.openFollowups.single.id, 'f1');
      expect(e.quotation!.id, 'q2', reason: 'latest quotation falls back to the newest in the list');
      expect(e.groupId, 'e1');
    });

    test('quotation from the spec', () {
      final q = quotationFromJson({
        'id': 'q1',
        'code': 'Q1001',
        'status': 'sent',
        'revision': 2,
        'title': 'Wedding: Haldi + Wedding + Reception',
        'enquiry': {'id': 'e1', 'code': 'E1001', 'shoot_type': 'Wedding', 'location': 'Hotel Park Plaza'},
        'partner': {'id': 'p1', 'name': 'Lens Light', 'type': 'freelancer', 'verified': true},
        'client': {'id': 'u1', 'name': 'Simran Kaur'},
        'dates': ['2027-02-14', '2027-02-15'],
        'items': [
          {'name': 'Candid + traditional photography', 'description': null, 'quantity': 2, 'unit_price': 35000, 'amount': 70000},
          {'name': 'Highlight video', 'description': '4–5 minutes', 'quantity': 1, 'unit_price': 25000, 'amount': 25000},
        ],
        'subtotal': 95000,
        'discount': 10000,
        'total': 85000,
        'advance_percent': 30,
        'advance': 25500,
        'balance': 59500,
        'valid_until': '2026-12-24',
        'terms': 'Edited photos within 30 days.',
        'booking': null,
        'can_accept': true,
        'revisions': [
          {'revision': 1, 'total': 90000, 'advance': 27000, 'discount': 5000, 'items': [], 'dates': [], 'valid_until': '2026-12-24', 'replaced_at': '2026-12-17T10:00:00Z'},
        ],
      });
      expect(q.enquiryId, 'e1');
      expect(q.items.first.amount, 70000);
      expect(q.items.last.description, '4–5 minutes');
      expect(q.canAccept, isTrue);
      expect(q.partner!.verified, isTrue);
      expect(q.previous!.total, 90000);
      expect(q.booking, isNull);
    });

    test('accepted quotation carries its booking', () {
      final q = quotationFromJson({'id': 'q1', 'status': 'accepted', 'total': 1, 'booking': {'id': 'b1', 'code': 'AC1050', 'status': 'confirmed'}});
      expect(q.booking!.status, BookingStatus.confirmed);
    });

    test('enquiry request body', () {
      final j = EnquiryRequest(
        partnerIds: ['p1', 'p2'],
        shootType: ' Wedding ',
        dates: [DateTime(2027, 2, 15), DateTime(2027, 2, 14)],
        location: '',
        guests: 400,
        budgetMin: 80000,
        details: 'Haldi and wedding, candid please.',
      ).toJson();
      expect(j, {
        'partner_ids': ['p1', 'p2'],
        'shoot_type': 'Wedding',
        'dates': ['2027-02-14', '2027-02-15'],
        'guests': 400,
        'budget_min': 80000,
        'details': 'Haldi and wedding, candid please.',
      });
    });

    test('quotation draft: create body and changes-only patch', () {
      final d = QuotationDraft(
        title: 'Wedding',
        items: const [QuoteItem(name: 'Photography', quantity: 2, unitPrice: 35000), QuoteItem(name: 'Album', unitPrice: 15000)],
        discount: 5000,
        validUntil: DateTime(2026, 12, 31),
        dates: [DateTime(2027, 2, 14)],
      );
      expect(d.subtotal, 85000);
      expect(d.total, 80000);
      expect(d.advance, 24000);
      final create = d.toCreateJson('e1');
      expect(create['enquiry_id'], 'e1');
      expect(create['items'], [
        {'name': 'Photography', 'quantity': 2, 'unit_price': 35000},
        {'name': 'Album', 'quantity': 1, 'unit_price': 15000},
      ]);
      expect(create.containsKey('terms'), isFalse);
      expect(create['valid_until'], '2026-12-31');

      final was = quotationFromJson({
        'id': 'q1',
        'status': 'sent',
        'title': 'Wedding',
        'total': 85000,
        'discount': 0,
        'advance_percent': 30,
        'valid_until': '2026-12-24',
        'dates': ['2027-02-14'],
        'items': [
          {'name': 'Photography', 'quantity': 2, 'unit_price': 35000},
          {'name': 'Album', 'quantity': 1, 'unit_price': 15000},
        ],
      });
      expect(d.toPatchJson(was), {'discount': 5000, 'valid_until': '2026-12-31'});
    });

    test('IST timestamps and error partner ids', () {
      expect(istIso(DateTime.utc(2026, 12, 20, 4, 30)), '2026-12-20T10:00:00+05:30');
      const e = ApiException(status: 409, code: 'ENQUIRY_EXISTS', message: 'x', body: {'partner_ids': ['p1']});
      expect(e.partnerIds, ['p1']);
      const nested = ApiException(status: 422, code: 'PARTNER_UNAVAILABLE', message: 'x', body: {'data': {'partner_ids': ['p2']}});
      expect(nested.partnerIds, ['p2']);
    });

    test('payouts from the Swagger example', () {
      final p = partnerPayoutsFromJson({
        'due': {
          'amount': 5100,
          'bookings': [
            {'id': 'b1', 'code': 'AC1042', 'completed_at': '2026-12-17T10:00:00Z', 'amount_due': 5100},
          ],
        },
        'payouts': [
          {
            'id': 'po1',
            'amount': 10200,
            'method': 'bank',
            'reference': 'HDFCN52026121712345678',
            'note': null,
            'paid_at': '2026-12-17T10:00:00Z',
            'bookings': [
              {'id': 'b0', 'code': 'AC1031'},
            ],
          },
        ],
      }, meta: {'page': 1, 'total_pages': 2});
      expect(p.dueAmount, 5100);
      expect(p.due.single.code, 'AC1042');
      expect(p.payouts.single.reference, 'HDFCN52026121712345678');
      expect(p.payouts.single.bookings.single, ('b0', 'AC1031'));
      expect(p.payouts.single.methodLabel, 'Bank transfer');
      expect(p.hasMore, isTrue);
    });

    test('notification kinds and push targets', () {
      expect(notifKindOf('quotation_received'), NotifKind.enquiry);
      expect(notifKindOf('enquiry_received'), NotifKind.enquiry);
      expect(notifKindOf('followup_due'), NotifKind.reminder);
      expect(PushRouter.target({'screen': 'quotation', 'quotation_id': 'q1'}, partner: false), isA<QuotationScreen>());
      expect(PushRouter.target({'screen': 'enquiry', 'enquiry_id': 'e1'}, partner: false), isA<EnquiryDetailScreen>());
      expect(PushRouter.target({'screen': 'enquiry', 'enquiry_id': 'e1'}, partner: true), isA<PartnerEnquiryScreen>());
    });
  });

  group('client flow', () {
    test('send, group, compare, accept and pay → confirmed', () async {
      final api = FakeEnquiriesApi()..seed();
      final s = _clientState(api);

      final sent = await s.sendEnquiry(EnquiryRequest(
        partnerIds: ['p7', 'p8'],
        shootType: 'Birthday',
        dates: [DateTime.now().add(const Duration(days: 20))],
        details: 'First birthday, evening party at home.',
      ));
      expect(sent, hasLength(2));
      expect(sent.map((e) => e.groupId).toSet(), hasLength(1));

      await s.loadEnquiries();
      expect(s.enquiryGroups, hasLength(2));
      expect(s.quotesToReview, 2);

      final ids = [for (final e in s.enquiries.where((e) => e.hasLiveQuote)) e.quotation!.id];
      final compared = await s.compareQuotations(ids);
      expect(compared.map((q) => q.id), ids);

      final q = await s.quotation(s.enquiryById('e1')!.quotation!.id);
      expect(q.total, 85000);
      final accepted = await s.acceptQuotation(q);
      expect(accepted.booking.status, BookingStatus.held);
      final order = s.orderFor(accepted.booking);
      expect(order, isNotNull, reason: 'the instant-booking pay code finds the order');
      expect(order!.isMock, isTrue);

      final paid = await s.mockPay(order, success: true);
      expect(paid.status, BookingStatus.confirmed);
      await s.loadEnquiries();
      expect(s.enquiryById('e1')!.status, EnquiryStatus.booked);
      expect(s.enquiryById('e2')!.status, EnquiryStatus.closed, reason: 'the other partner in the request is closed');
    });

    test('a held quote can still be paid after the app restarts', () async {
      OrderStore.debugMemory = {};
      addTearDown(() => OrderStore.debugMemory = null);
      final api = FakeEnquiriesApi()..seed();
      final s = _clientState(api);
      await s.loadEnquiries();
      final q = await s.quotation(s.enquiryById('e1')!.quotation!.id);
      final a = await s.acceptQuotation(q);
      await Future<void>.delayed(Duration.zero);
      expect(OrderStore.debugMemory, isNotEmpty);

      // A fresh start: same user, nothing in memory.
      final again = _clientState(api);
      expect(again.orderFor(a.booking), isNull);
      await again.restoreOrders();
      expect(again.orderFor(a.booking)!.orderId, a.order.orderId);

      final paid = await again.mockPay(again.orderFor(a.booking)!, success: true);
      expect(paid.status, BookingStatus.confirmed);
      await Future<void>.delayed(Duration.zero);
      expect(OrderStore.debugMemory, isEmpty, reason: 'paid orders are forgotten');
    });

    test('asking the same partner twice names them', () async {
      final api = FakeEnquiriesApi()..asked.add('p1');
      final s = _clientState(api);
      try {
        await s.sendEnquiry(EnquiryRequest(partnerIds: ['p1'], shootType: 'Wedding', dates: [DateTime.now()], details: 'Two days of coverage.'));
        fail('should refuse');
      } on ApiException catch (e) {
        expect(e.code, 'ENQUIRY_EXISTS');
        expect(e.partnerIds, ['p1']);
      }
    });

    test('negotiate, then cancel', () async {
      final api = FakeEnquiriesApi()..seed();
      final s = _clientState(api);
      await s.loadEnquiries();
      final q = await s.quotation(s.enquiryById('e2')!.quotation!.id);
      await s.rejectQuotation(q, 'Over our budget, can you do ₹75,000?');
      expect(api.bodies['POST /quotations/${q.id}/reject'], {'reason': 'Over our budget, can you do ₹75,000?'});
      expect(s.enquiryById('e2')!.status, EnquiryStatus.open);

      await s.cancelEnquiry(s.enquiryById('e2')!, reason: 'Plans changed');
      expect(s.enquiryById('e2')!.status, EnquiryStatus.cancelled);
    });
  });

  group('partner flow', () {
    test('inbox badge, CRM, notes, follow-ups, quote, revise, decline', () async {
      final api = FakeEnquiriesApi()..seed();
      api.enquiries['e1']!
        ..['status'] = 'open'
        ..['quotation'] = null
        ..['crm_status'] = 'new';
      api.quotations.removeWhere((_, q) => (q['enquiry'] as Map)['id'] == 'e1');
      final s = _partnerState(api);
      await s.loadEnquiries();
      expect(s.newEnquiries, 1);

      final e = s.enquiryById('e1')!;
      await s.addEnquiryNote(e, 'Bring 2nd shooter');
      expect(s.enquiryById('e1')!.notes.single.note, 'Bring 2nd shooter');

      await s.addFollowup(e, DateTime.now().add(const Duration(days: 1)), note: 'Call about album');
      expect(s.enquiryById('e1')!.crmStatus, CrmStatus.followUp);
      expect(api.bodies['POST /partners/me/enquiries/e1/followups']!['due_at'], endsWith('+05:30'));
      await s.completeFollowup(e, s.enquiryById('e1')!.followups.single);
      expect(s.enquiryById('e1')!.followups.single.done, isTrue);

      final q = await s.createQuotation(
        s.enquiryById('e1')!,
        const QuotationDraft(items: [QuoteItem(name: 'Coverage', unitPrice: 50000)]),
      );
      expect(q.total, 50000);
      expect(s.enquiryById('e1')!.status, EnquiryStatus.quoted);
      expect(s.newEnquiries, 0);

      final revised = await s.reviseQuotation(q, {'discount': 5000});
      expect(revised.total, 45000);
      expect(revised.revisions.single.total, 50000);
      expect(api.bodies['PATCH /quotations/${q.id}'], {'discount': 5000});

      await s.setCrmStatus(s.enquiryById('e1')!, CrmStatus.lost);
      expect(s.enquiryById('e1')!.crmStatus, CrmStatus.lost);

      await s.declineEnquiry(s.enquiryById('e2')!, 'Already booked on the 15th');
      expect(s.enquiryById('e2')!.status, EnquiryStatus.declined);
      expect(s.enquiryById('e2')!.declineReason, 'Already booked on the 15th');

      final customers = await s.customers();
      expect(customers.items.first.repeatCustomer, isTrue);
    });
  });

  group('small phone', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.physicalSize = const Size(320, 640) * 3;
      binding.platformDispatcher.views.first.devicePixelRatio = 3;
    });

    Future<void> render(WidgetTester tester, AppState state, Widget screen, String name, {String? shows}) async {
      final overflows = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed')) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(details.toString())?.group(0) ?? '?';
          overflows.add('$name: ${msg.split('\n').first} @ $where');
        } else if (!msg.contains('HTTP') && !msg.contains('google_fonts') && !msg.contains('NetworkImage')) {
          previous?.call(details);
        }
      };
      await tester.pumpWidget(ChangeNotifierProvider.value(value: state, child: MaterialApp(theme: buildTheme(), home: screen)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 2));
      if (shows != null) expect(find.textContaining(shows), findsWidgets, reason: '$name should show "$shows"');
      // Build the rest of the page too, so its overflows are caught.
      final lists = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
      if (lists.evaluate().isNotEmpty) {
        await tester.drag(lists.first, const Offset(0, -5000), warnIfMissed: false);
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      FlutterError.onError = previous;
      expect(overflows, isEmpty, reason: overflows.join('\n'));
    }

    for (final dark in [false, true]) {
      testWidgets('client screens ${dark ? 'dark' : 'light'}', (tester) async {
        AppColors.dark = dark;
        final api = FakeEnquiriesApi()..seed();
        final s = _clientState(api);
        await tester.runAsync(s.loadEnquiries);
        await render(tester, s, const MyEnquiriesScreen(), 'My enquiries', shows: 'Compare 2 quotes');
        await render(tester, s, const EnquiryDetailScreen(enquiryId: 'e1'), 'Enquiry detail', shows: 'Quotation Q');
        final qid = s.enquiryById('e1')!.quotation!.id;
        await render(tester, s, QuotationScreen(quotationId: qid), 'Quotation', shows: 'Book ·');
        await render(tester, s, CompareQuotesScreen(quotationIds: [qid, s.enquiryById('e2')!.quotation!.id]), 'Compare', shows: 'Lowest price');
        await render(
          tester,
          s,
          BookingSuccessScreen(
            booking: Booking(
              id: 'b9',
              code: 'AC1050',
              status: BookingStatus.confirmed,
              shootType: 'Wedding',
              partnerId: 'p1',
              partnerName: 'Focus Wedding Photographers Ludhiana',
              dates: [DateTime.now().add(const Duration(days: 40))],
              total: 85000,
              advance: 25500,
              balance: 59500,
            ),
          ),
          'Quote booked',
          shows: "You're booked",
        );
        await render(tester, s, SendEnquiryScreen(partners: mockVendors.take(3).toList(), shootType: 'Wedding'), 'Get quotes', shows: 'Send to 3 partners');
        AppColors.dark = false;
      });

      testWidgets('partner screens ${dark ? 'dark' : 'light'}', (tester) async {
        AppColors.dark = dark;
        final api = FakeEnquiriesApi()..seed();
        final s = _partnerState(api, type: dark ? VendorType.studio : VendorType.photographer);
        await tester.runAsync(s.loadEnquiries);
        await render(tester, s, const EnquiryInboxScreen(), 'Inbox', shows: 'Simran Kaur Gill');
        await render(tester, s, const PartnerEnquiryScreen(enquiryId: 'e1'), 'Partner enquiry', shows: 'Stage');
        await render(tester, s, const CustomersScreen(), 'Customers', shows: 'Repeat');
        await render(tester, s, const PayoutsScreen(), 'Payouts', shows: 'Due to you');
        await render(tester, s, QuotationEditorScreen(enquiry: s.enquiryById('e2')), 'New quotation');
        final q = await tester.runAsync(() => s.quotation(s.enquiryById('e1')!.quotation!.id));
        await render(tester, s, QuotationEditorScreen(enquiry: s.enquiryById('e1'), quotation: q), 'Revise quotation');
        await render(tester, s, QuotationScreen(quotationId: q!.id), 'Partner quotation', shows: 'Revise quotation');
        AppColors.dark = false;
      });
    }
  });
}
