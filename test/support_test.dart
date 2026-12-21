// Help & Support (SUPPORT_APP_API.md): models, API, state, screens, and push routing.
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/support.dart';
import 'package:tangoproductions/main.dart';
import 'package:tangoproductions/screens/shared/booking_detail_screen.dart';
import 'package:tangoproductions/screens/shared/dispute_screens.dart';
import 'package:tangoproductions/screens/shared/push_router.dart';
import 'package:tangoproductions/screens/shared/raise_ticket_screen.dart';
import 'package:tangoproductions/screens/shared/support_tickets_screen.dart';
import 'package:tangoproductions/screens/shared/ticket_detail_screen.dart';
import 'package:tangoproductions/state/app_state.dart';

import 'fake_support_api.dart';

const _user = AppUser(id: 'u1', name: 'Simran Kaur', email: 's@example.com', role: 'customer');
final _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(32, 0)];
final _pdf = [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, ...List.filled(32, 0)];
final _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(32, 0)];
final _webp = [0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, ...List.filled(16, 0)];
final _heic = [0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63, ...List.filled(16, 0)];

AppState _signedIn(FakeSupportApi api, {List<Booking> bookings = const []}) {
  ApiClient.instance.httpClient = api.client;
  return AppState()..debugSeed(user: _user, role: Role.customer, bookings: bookings);
}

Widget _app(AppState state, Widget home, {GlobalKey<NavigatorState>? navigatorKey}) {
  return ChangeNotifierProvider.value(
    value: state,
    child: MaterialApp(
      key: UniqueKey(),
      navigatorKey: navigatorKey,
      theme: buildTheme(),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues({});

  group('models & byte sniffing', () {
    test('status labels match SUPPORT_APP_API.md', () {
      expect(TicketStatus.open.label, 'Waiting for support');
      expect(TicketStatus.inProgress.label, 'Support is working on it');
      expect(TicketStatus.waitingOnUser.label, 'Support replied: your turn');
      expect(TicketStatus.resolved.label, 'Solved');
      expect(TicketStatus.closed.label, 'Closed');
    });

    test('parses ticket detail with null-body attachment message', () {
      final t = supportTicketFromJson({
        'id': 'c2f1',
        'code': 'T1001',
        'category': 'payment',
        'subject': 'Money deducted, booking unpaid',
        'status': 'waiting_on_user',
        'priority': 'high',
        'booking': {'id': 'b1', 'code': 'AC2412', 'status': 'confirmed'},
        'last_message_at': '2026-12-20T11:02:41.000Z',
        'last_message_by': 'staff',
        'resolved_at': null,
        'closed_at': null,
        'satisfaction_rating': null,
        'created_at': '2026-12-20T10:40:03.000Z',
        'unread': true,
        'can_reopen': false,
        'can_rate': false,
        'messages': [
          {
            'id': 'm1',
            'author_role': 'user',
            'author': {'id': 'u1', 'name': 'Simran Kaur'},
            'body': null,
            'attachments': [
              {'content_type': 'application/pdf', 'url': 'https://signed.test/a.pdf'},
            ],
            'created_at': '2026-12-20T10:40:03.000Z',
          },
          {
            'id': 'm2',
            'author_role': 'staff',
            'author': {'id': 's1', 'name': 'Support Agent'},
            'body': 'Payment captured.',
            'attachments': const [],
            'created_at': '2026-12-20T11:02:41.000Z',
          },
          {
            'id': 'm3',
            'author_role': 'system',
            'author': null,
            'body': 'Closed by the user',
            'attachments': const [],
            'created_at': '2026-12-21T09:15:00.000Z',
          },
        ],
      });

      expect(t.code, 'T1001');
      expect(t.category, TicketCategory.payment);
      expect(t.status, TicketStatus.waitingOnUser);
      expect(t.booking?.code, 'AC2412');
      expect(t.unread, isTrue);
      expect(t.messages.length, 3);
      expect(t.messages[0].body, isNull);
      expect(t.messages[0].attachments.first.isPdf, isTrue);
      expect(t.messages[1].authorRole, TicketAuthorRole.staff);
      expect(t.messages[2].authorRole, TicketAuthorRole.system);
      expect(t.messages[2].author, isNull);
    });

    test('sniffs JPG, PNG, WebP, HEIC, PDF and rejects others', () {
      expect(supportContentTypeOf(_jpeg), 'image/jpeg');
      expect(supportContentTypeOf(_png), 'image/png');
      expect(supportContentTypeOf(_webp), 'image/webp');
      expect(supportContentTypeOf(_heic), 'image/heic');
      expect(supportContentTypeOf(_pdf), 'application/pdf');
      expect(
        () => supportContentTypeOf(List.filled(32, 0x00)),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INVALID_ATTACHMENTS')),
      );
    });

    test('notifKindOf maps ticket_reply and ticket_resolved to support', () {
      expect(notifKindOf('ticket_reply'), NotifKind.support);
      expect(notifKindOf('ticket_resolved'), NotifKind.support);
    });
  });

  group('API & AppState lifecycle', () {
    test('upload attachments without auth header, create ticket, read clears unread, reply, close, reopen, rate', () async {
      final api = FakeSupportApi();
      final s = _signedIn(api);

      final created = await s.createTicket(
        category: TicketCategory.payment,
        subject: 'UPI deducted twice',
        description: 'Paid at 4:10 pm but app still asks to pay.',
        bookingId: 'b1',
        attachments: [(bytes: _png, contentType: 'image/png'), (bytes: _pdf, contentType: 'application/pdf')],
      );

      expect(created.code, 'T1001');
      expect(api.calls, contains('POST /tickets/uploads'));
      expect(api.calls, contains('POST /tickets'));
      // PUT to pre-signed URLs must never carry Authorization header.
      expect(api.uploadedAuthHeaders.length, 2);
      expect(api.uploadedAuthHeaders.values, everyElement(isFalse));

      // Seed an unread staff reply and list tickets.
      api.seedTicket(id: 't2', code: 'T1002', status: 'waiting_on_user', unread: true, lastMessageBy: 'staff');
      await s.loadTickets();
      expect(s.unreadTickets, 1);

      // Opening ticket detail calls GET /tickets/{id} and clears unread.
      final detail = await s.loadTicket('t2');
      expect(detail.unread, isFalse);
      expect(s.unreadTickets, 0);

      // Reply on a resolved ticket reopens it.
      api.seedTicket(id: 't3', code: 'T1003', status: 'resolved', canReopen: true, canRate: true);
      final afterReply = await s.replyTicket('t3', body: 'Still not updated');
      expect(afterReply.status, TicketStatus.open);

      // Close, reopen, rate, and verify ALREADY_RATED.
      final closed = await s.closeTicket('t3');
      expect(closed.status, TicketStatus.closed);
      expect(closed.canRate, isTrue);

      // Closed ticket rejects replies with INVALID_STATUS.
      await expectLater(
        () => s.replyTicket('t3', body: 'One more thing'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INVALID_STATUS')),
      );

      final rated = await s.rateTicket('t3', rating: 5, comment: 'Quick help!');
      expect(rated.satisfactionRating, 5);
      expect(rated.canRate, isFalse);

      await expectLater(
        () => s.rateTicket('t3', rating: 4),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'ALREADY_RATED')),
      );

      // Reopen within 7 days when can_reopen is true.
      api.seedTicket(id: 't4', code: 'T1004', status: 'closed', canReopen: true);
      final reopened = await s.reopenTicket('t4', reason: 'Still shows unpaid');
      expect(reopened.status, TicketStatus.open);
    });

    test('TOO_MANY_OPEN on 6th open ticket and FORBIDDEN for staff', () async {
      final api = FakeSupportApi();
      for (var i = 1; i <= 5; i++) {
        api.seedTicket(id: 't$i', code: 'T100$i', status: 'open');
      }
      final s = _signedIn(api);

      await expectLater(
        () => s.createTicket(
          category: TicketCategory.other,
          subject: 'Sixth ticket',
          description: 'Trying to raise a 6th open ticket.',
        ),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'TOO_MANY_OPEN')),
      );

      api.forbidden = true;
      await expectLater(
        () => s.createTicket(
          category: TicketCategory.other,
          subject: 'Staff attempt',
          description: 'Staff accounts cannot raise tickets.',
        ),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FORBIDDEN')),
      );
    });

    test('live ticket_reply notification refreshes open ticket and ticket list', () async {
      final api = FakeSupportApi();
      api.seedTicket(id: 't1', code: 'T1001', status: 'open');
      final s = _signedIn(api);
      await s.loadTickets();
      s.ticketOpened('t1');

      // Simulate server adding a staff reply before socket event arrives.
      api.seedTicket(
        id: 't1',
        code: 'T1001',
        status: 'waiting_on_user',
        unread: true,
        lastMessageBy: 'staff',
        messages: [
          {
            'id': 'm1',
            'author_role': 'user',
            'author': {'id': 'u1', 'name': 'Simran Kaur'},
            'body': 'Help',
            'attachments': const [],
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
          {
            'id': 'm2',
            'author_role': 'staff',
            'author': {'id': 's1', 'name': 'Support Agent'},
            'body': 'We fixed it!',
            'attachments': const [],
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      );

      s.handleLiveEvent('notification', {
        'notification': {
          'id': 'n-t1',
          'type': 'ticket_reply',
          'title': 'Support replied on T1001',
          'body': 'We fixed it!',
          'data': {'screen': 'ticket', 'ticket_id': 't1'},
          'read': false,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(api.calls, contains('GET /tickets/t1'));
      expect(api.calls, contains('GET /me/tickets'));
      expect(s.ticketById('t1')?.messages.length, 2);
      expect(s.banner.value?.kind, NotifKind.support);
    });
  });

  group('Widgets & PushRouter', () {
    testWidgets('SupportTicketsScreen renders status labels, unread dot, and hides priority', (tester) async {
      final api = FakeSupportApi();
      api.seedTicket(
        id: 't1',
        code: 'T1001',
        category: 'payment',
        subject: 'UPI deducted twice',
        status: 'waiting_on_user',
        priority: 'urgent',
        unread: true,
        lastMessageBy: 'staff',
      );
      final s = _signedIn(api);

      await tester.pumpWidget(_app(s, const SupportTicketsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Help & support'), findsOneWidget);
      expect(find.text('UPI deducted twice'), findsOneWidget);
      expect(find.text('Support replied: your turn'), findsAtLeastNWidgets(1));
      expect(find.text('Art Crew Support replied'), findsOneWidget);
      // Priority must never be shown to the user.
      expect(find.textContaining('urgent'), findsNothing);
    });

    testWidgets('RaiseTicketScreen pre-fills booking & category and handles TOO_MANY_OPEN', (tester) async {
      final api = FakeSupportApi();
      for (var i = 1; i <= 5; i++) {
        api.seedTicket(id: 't$i', code: 'T100$i', status: 'open');
      }
      final booking = Booking(
        id: 'b99',
        code: 'AC9901',
        partnerId: 'p1',
        partnerName: 'Lens Light',
        partnerType: VendorType.studio,
        clientName: 'Simran Kaur',
        shootType: 'Wedding',
        dates: [DateTime(2027, 2, 14)],
        location: 'Ludhiana',
        total: 20000,
        advance: 5000,
        balance: 15000,
        status: BookingStatus.confirmed,
      );
      final s = _signedIn(api, bookings: [booking]);

      await tester.pumpWidget(
        _app(s, const RaiseTicketScreen(initialBookingId: 'b99', initialCategory: TicketCategory.booking)),
      );
      await tester.pumpAndSettle();

      expect(find.text('AC9901 · Lens Light'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'Need invoice GST update');
      await tester.enterText(find.byType(TextField).at(1), 'Please update GSTIN on my booking invoice.');
      await tester.pump();

      await tester.tap(find.text('Submit ticket'));
      await tester.pumpAndSettle();

      expect(find.textContaining('5 open tickets'), findsOneWidget);
      expect(find.text('Go to My tickets'), findsOneWidget);
    });

    testWidgets('TicketDetailScreen renders bubbles, Art Crew Support label, and state-specific actions', (tester) async {
      final api = FakeSupportApi();
      api.seedTicket(
        id: 't10',
        code: 'T1010',
        status: 'resolved',
        canReopen: true,
        canRate: true,
        messages: [
          {
            'id': 'm1',
            'author_role': 'user',
            'author': {'id': 'u1', 'name': 'Simran Kaur'},
            'body': 'Refund not received yet.',
            'attachments': const [],
            'created_at': '2026-12-20T10:00:00.000Z',
          },
          {
            'id': 'm2',
            'author_role': 'staff',
            'author': {'id': 's1', 'name': 'Agent'},
            'body': 'Processed now, check bank in 24h.',
            'attachments': const [],
            'created_at': '2026-12-20T11:00:00.000Z',
          },
          {
            'id': 'm3',
            'author_role': 'system',
            'author': null,
            'body': 'Marked solved by support',
            'attachments': const [],
            'created_at': '2026-12-20T11:01:00.000Z',
          },
        ],
      );
      final s = _signedIn(api);

      await tester.pumpWidget(_app(s, const TicketDetailScreen(ticketId: 't10')));
      await tester.pumpAndSettle();

      expect(find.text('T1010'), findsOneWidget);
      expect(find.text('Solved'), findsOneWidget);
      expect(find.text('Art Crew Support'), findsOneWidget);
      expect(find.text('Refund not received yet.'), findsOneWidget);
      expect(find.text('Processed now, check bank in 24h.'), findsOneWidget);
      expect(find.text('Marked solved by support'), findsOneWidget);
      // Resolved state shows: Reply box (reopens), Rate support (if can_rate), Close.
      expect(find.text('Replying will reopen this ticket.'), findsOneWidget);
      expect(find.text('Rate support'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      // Tap Close -> confirm -> moves to closed state with Reopen + Rate support.
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close ticket'));
      await tester.pumpAndSettle();

      expect(find.text('Closed'), findsOneWidget);
      expect(find.text('Reopen'), findsOneWidget);
      expect(find.text('Rate support'), findsOneWidget);
    });

    testWidgets('closed ticket with can_reopen=false and can_rate=false shows Raise a new ticket', (tester) async {
      final api = FakeSupportApi();
      api.seedTicket(
        id: 't11',
        code: 'T1011',
        status: 'closed',
        canReopen: false,
        canRate: false,
        satisfactionRating: 5,
      );
      final s = _signedIn(api);

      await tester.pumpWidget(_app(s, const TicketDetailScreen(ticketId: 't11')));
      await tester.pumpAndSettle();

      expect(find.text('Raise a new ticket'), findsOneWidget);
      expect(find.text('You rated support 5/5'), findsOneWidget);
      expect(find.text('Reopen'), findsNothing);
      expect(find.text('Rate support'), findsNothing);
    });

    test('PushRouter.target maps screen=ticket to TicketDetailScreen', () {
      final page = PushRouter.target({'screen': 'ticket', 'ticket_id': 't42'}, partner: false);
      expect(page, isA<TicketDetailScreen>());
      expect((page as TicketDetailScreen).ticketId, 't42');
    });

    testWidgets('PushRouter.open refreshes already-open TicketDetailScreen without pushing duplicate', (tester) async {
      final api = FakeSupportApi();
      api.seedTicket(id: 't1', code: 'T1001', status: 'open');
      final s = _signedIn(api);

      await tester.pumpWidget(_app(s, const TicketDetailScreen(ticketId: 't1'), navigatorKey: navKey));
      await tester.pumpAndSettle();
      PushRouter.shellReady();

      final callsBefore = api.calls.where((c) => c == 'GET /tickets/t1').length;
      PushRouter.open({'screen': 'ticket', 'ticket_id': 't1'});
      await tester.pumpAndSettle();

      final callsAfter = api.calls.where((c) => c == 'GET /tickets/t1').length;
      expect(callsAfter, callsBefore + 1);
      expect(navKey.currentState?.canPop(), isFalse);
      PushRouter.shellGone();
    });
  });

  group('Section 8: Disputes', () {
    test('DisputeCategory, DisputeStatus, and PushRouter map Section 8 spec', () {
      expect(DisputeCategory.noShow.api, 'no_show');
      expect(DisputeCategory.noShow.label, 'Didn\'t show up');
      expect(DisputeCategory.quality.label, 'Poor photo / video quality');
      expect(DisputeCategory.deliverables.label, 'Photos late or missing');
      expect(DisputeStatus.open.label, 'Received, waiting for the Art Crew team');
      expect(DisputeStatus.inReview.label, 'The team is looking into it');
      expect(DisputeStatus.resolved.label, 'Resolved');
      expect(DisputeStatus.rejected.label, 'Closed without action');
      expect(notifKindOf('dispute_opened'), NotifKind.support);
      expect(notifKindOf('dispute_closed'), NotifKind.support);

      final d = bookingDisputeFromJson({
        'id': 'd1',
        'code': 'D1001',
        'status': 'resolved',
        'category': 'late',
        'description': 'Arrived 2 hours late.',
        'raised_by_role': 'client',
        'raised_by_me': true,
        'booking': {'id': 'b1', 'code': 'AC1042', 'status': 'completed', 'dates': ['2026-12-14']},
        'resolution': 'Partial refund issued.',
        'refund_amount': 3500,
        'closed_at': '2026-12-20T12:00:00.000Z',
        'created_at': '2026-12-20T10:00:00.000Z',
        'updated_at': '2026-12-20T12:00:00.000Z',
      });
      expect(d.code, 'D1001');
      expect(d.refundAmount, 3500);
      expect(d.booking?.dates, [DateTime(2026, 12, 14)]);

      final page = PushRouter.target({'screen': 'dispute', 'dispute_id': 'd1', 'booking_id': 'b1'}, partner: false);
      expect(page, isA<DisputeDetailScreen>());
      expect((page as DisputeDetailScreen).disputeId, 'd1');
    });

    testWidgets('BookingDetailScreen shows Report a problem for recent paid bookings & hides after 30 days', (tester) async {
      final api = FakeSupportApi();
      final recentPaid = Booking(
        id: 'b-recent',
        code: 'AC2001',
        shootType: 'Wedding',
        partnerId: 'p1',
        partnerType: VendorType.studio,
        partnerName: 'Lens Light',
        partnerArea: 'Sarabha Nagar',
        clientName: 'Simran Kaur',
        dates: [DateTime.now().subtract(const Duration(days: 5))],
        total: 20000,
        advance: 6000,
        balance: 14000,
        paidAt: DateTime.now().subtract(const Duration(days: 10)),
        status: BookingStatus.completed,
      );
      final oldPaid = Booking(
        id: 'b-old',
        code: 'AC2002',
        shootType: 'Wedding',
        partnerId: 'p1',
        partnerType: VendorType.studio,
        partnerName: 'Lens Light',
        partnerArea: 'Sarabha Nagar',
        clientName: 'Simran Kaur',
        dates: [DateTime.now().subtract(const Duration(days: 45))],
        total: 20000,
        advance: 6000,
        balance: 14000,
        paidAt: DateTime.now().subtract(const Duration(days: 50)),
        status: BookingStatus.completed,
      );
      final s = _signedIn(api, bookings: [recentPaid, oldPaid]);

      await tester.pumpWidget(_app(s, const BookingDetailScreen(bookingId: 'b-recent')));
      await tester.pumpAndSettle();
      expect(find.text('Report a problem'), findsOneWidget);

      await tester.pumpWidget(_app(s, const BookingDetailScreen(bookingId: 'b-old')));
      await tester.pumpAndSettle();
      expect(find.text('Report a problem'), findsNothing);
    });

    testWidgets('RaiseDisputeScreen submits POST /bookings/{id}/disputes, handles DISPUTE_WINDOW_CLOSED and DisputesScreen/Detail', (tester) async {
      final api = FakeSupportApi();
      final booking = Booking(
        id: 'b-disp',
        code: 'AC3001',
        shootType: 'Wedding',
        partnerId: 'p1',
        partnerType: VendorType.photographer,
        partnerName: 'Lens Light',
        partnerArea: 'Sarabha Nagar',
        clientName: 'Simran Kaur',
        dates: [DateTime.now().subtract(const Duration(days: 2))],
        total: 25000,
        advance: 7500,
        balance: 17500,
        paidAt: DateTime.now().subtract(const Duration(days: 3)),
        status: BookingStatus.completed,
      );
      final s = _signedIn(api, bookings: [booking]);

      // 1) DISPUTE_WINDOW_CLOSED offers Contact support
      api.disputeWindowClosed = true;
      await tester.pumpWidget(_app(s, RaiseDisputeScreen(booking: booking)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'The photographer arrived 2 hours late and missed the haldi.');
      await tester.pump();
      await tester.tap(find.text('Submit dispute'));
      await tester.pumpAndSettle();
      expect(find.text('Dispute window closed'), findsOneWidget);
      expect(find.text('Contact support'), findsOneWidget);

      // 2) Normal submit -> POST /bookings/b-disp/disputes -> opens DisputeDetailScreen
      api.disputeWindowClosed = false;
      await tester.tap(find.text('Poor photo / video quality'));
      await tester.pump();
      await tester.tap(find.text('Submit dispute'));
      await tester.pumpAndSettle();

      expect(api.calls, contains('POST /bookings/b-disp/disputes'));
      expect(api.lastBodies['POST /bookings/b-disp/disputes']?['category'], 'quality');
      expect(find.text('Dispute D1001'), findsOneWidget);
      expect(find.text('Received, waiting for the Art Crew team'), findsOneWidget);

      // 3) DisputesScreen lists resolved dispute with refund_amount
      api.seedDispute(
        id: 'd-res',
        code: 'D1002',
        status: 'resolved',
        category: 'deliverables',
        resolution: 'Partial refund processed for late photos.',
        refundAmount: 2500,
      );
      await tester.pumpWidget(_app(s, const DisputesScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Photos late or missing'), findsOneWidget);
      await tester.tap(find.text('Photos late or missing'));
      await tester.pumpAndSettle();

      expect(find.text('Dispute D1002'), findsOneWidget);
      expect(find.text('Partial refund processed for late photos.'), findsOneWidget);
      expect(find.textContaining('Refund approved: ₹2,500'), findsOneWidget);
    });
  });
}
