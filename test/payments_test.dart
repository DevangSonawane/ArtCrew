// Payments, Refund Tracking, Receipts, Partner Earnings, Transactions, Payouts & Statements (PAYMENTS_APP_API.md).
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/api/art_crew_api.dart';
import 'package:tangoproductions/data/comms.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/payments.dart';
import 'package:tangoproductions/main.dart';
import 'package:tangoproductions/screens/customer/payments_screen.dart';
import 'package:tangoproductions/screens/shared/profile_screen.dart';
import 'package:tangoproductions/screens/shared/push_router.dart';
import 'package:tangoproductions/screens/vendor/dashboard_screen.dart';
import 'package:tangoproductions/screens/vendor/earnings_screen.dart';
import 'package:tangoproductions/screens/vendor/monthly_statement_screen.dart';
import 'package:tangoproductions/screens/vendor/partner_transactions_screen.dart';
import 'package:tangoproductions/screens/vendor/payout_detail_screen.dart';
import 'package:tangoproductions/state/app_state.dart';

import 'fake_payments_api.dart';

const _client = AppUser(id: 'u1', name: 'Simran Kaur', email: 's@example.com', role: 'customer');
const _owner = AppUser(id: 'u2', name: 'Harpreet', email: 'h@example.com', role: 'vendor_owner');
const _member = AppUser(id: 'u3', name: 'Team Member', email: 'm@example.com', role: 'vendor_member');

AppState _seed(FakePaymentsApi api, {required AppUser user, required Role role}) {
  ApiClient.instance.httpClient = api.client;
  ApiClient.instance.tokens.access = 'tok-123';
  return AppState()
    ..debugSeed(
      user: user,
      role: role,
      myVendor: const Vendor(
        id: 'p1',
        name: 'Lens Light Studio',
        type: VendorType.studio,
        tagline: '',
        area: 'Ludhiana',
        rating: 4.8,
        reviewCount: 10,
        hourlyRate: 2000,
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

Widget _app(AppState state, Widget home) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues({});

  group('Models & IST formatting', () {
    test('IST timestamp formatting uses UTC+5:30', () {
      final utc = DateTime.utc(2026, 12, 19, 9, 12); // 2:42 PM IST
      expect(istDateTimeLabel(utc), '19 Dec 2026, 2:42 PM');
    });

    test('client payment item detects delayed refunds and normalizes receipt filename', () {
      final item = ClientPaymentItem.fromJson({
        'id': 'p1',
        'kind': 'refund',
        'amount': 2000,
        'status': 'pending',
        'status_label': 'Refund on the way',
        'expected_by': '2025-01-01',
        'booking': {'id': 'b1', 'code': 'AC1042', 'status': 'cancelled'},
        'receipt_url': '/api/v1/payments/p1/receipt',
        'created_at': '2026-12-18T15:40:03.000Z',
      });
      expect(item.isRefundDelayed, isTrue);
      expect(item.receiptFileName, 'receipt-AC1042-R.pdf');
    });

    test('notifKindOf maps refund_initiated, refund_processed, and payout_sent to payment', () {
      expect(notifKindOf('refund_initiated'), NotifKind.payment);
      expect(notifKindOf('refund_processed'), NotifKind.payment);
      expect(notifKindOf('payout_sent'), NotifKind.payment);
    });
  });

  group('API endpoints & auth headers', () {
    test('receipt & statement file downloads include Bearer auth and normalize /api/v1 prefix', () async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _client, role: Role.customer);

      final receipt = await s.paymentReceipt('pay-adv-1', receiptUrl: '/api/v1/payments/pay-adv-1/receipt');
      expect(receipt.filename, 'receipt-AC1042-A.pdf');
      expect(api.calls, contains('GET /payments/pay-adv-1/receipt'));
      expect(api.authHeaders['GET /payments/pay-adv-1/receipt'], 'Bearer tok-123');

      final pdf = await s.monthlyStatementFile('2026-12', format: 'pdf');
      expect(pdf.filename, 'statement-2026-12.pdf');
      expect(api.authHeaders['GET /partners/me/statements'], 'Bearer tok-123');

      final xlsx = await s.monthlyStatementFile('2026-12', format: 'xlsx');
      expect(xlsx.filename, 'statement-2026-12.xlsx');
      expect(xlsx.bytes.take(2), [0x50, 0x4B]);
    });

    test('failed payment receipt returns 409 INVALID_STATUS and team member gets 403 FORBIDDEN', () async {
      final api = FakePaymentsApi();
      _seed(api, user: _client, role: Role.customer);
      await expectLater(
        () => ArtCrewApi.paymentReceipt('pay-fail-1'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INVALID_STATUS')),
      );

      api.isTeamMember = true;
      await expectLater(
        () => ArtCrewApi.earningsSummary(),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FORBIDDEN')),
      );
    });
  });

  group('Client UI (Part A)', () {
    testWidgets('ClientPaymentsScreen renders summary, refunds in progress, delayed support link, and tabs', (tester) async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _client, role: Role.customer);

      await tester.pumpWidget(_app(s, const ClientPaymentsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Payments & refunds'), findsOneWidget);
      expect(find.text('Paid ₹12,000 · Refunded ₹3,000'), findsOneWidget);
      expect(find.text('₹2,000 refund on the way'), findsOneWidget);
      expect(find.text('Paid to Art Crew · AC1042'), findsOneWidget);
      expect(find.text('Taking longer than usual? Contact support →'), findsOneWidget);

      // Tapping refunds-in-progress banner switches to Refunds tab calling GET /me/refunds.
      await tester.tap(find.text('₹2,000 refund on the way'));
      await tester.pumpAndSettle();
      expect(api.calls.any((c) => c.startsWith('GET /me/refunds')), isTrue);
      expect(find.text('Booking cancelled'), findsOneWidget);
    });

    testWidgets('PaymentDetailScreen shows booking money box, related list, and download receipt', (tester) async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _client, role: Role.customer);

      await tester.pumpWidget(_app(s, const PaymentDetailScreen(paymentId: 'pay-adv-1')));
      await tester.pumpAndSettle();

      expect(find.text('−₹6,000'), findsOneWidget);
      expect(find.text('Booking money'), findsOneWidget);
      expect(find.text('₹20,000'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Related'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Related'), findsOneWidget);
      expect(find.text('Download receipt'), findsOneWidget);
    });
  });

  group('Partner UI & Role gating (Part B)', () {
    testWidgets('ProfileScreen and DashboardScreen hide Money menu for vendor_member and show for vendor_owner', (tester) async {
      final api = FakePaymentsApi();

      // Team member: no Earnings, Transactions, Payouts, Monthly statements.
      final memberState = _seed(api, user: _member, role: Role.vendor);
      await tester.pumpWidget(_app(memberState, const Scaffold(body: ProfileScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Earnings'), findsNothing);
      expect(find.text('Transactions'), findsNothing);
      expect(find.text('Payouts'), findsNothing);
      expect(find.text('Monthly statements'), findsNothing);

      await tester.pumpWidget(_app(memberState, Scaffold(body: DashboardScreen(onOpenCalendar: () {}))));
      await tester.pumpAndSettle();
      expect(find.text('Earnings'), findsNothing);

      // Owner: all money items visible.
      final ownerState = _seed(api, user: _owner, role: Role.vendor);
      await tester.pumpWidget(_app(ownerState, const Scaffold(body: ProfileScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Earnings'), findsOneWidget);
      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('Payouts'), findsOneWidget);
      expect(find.text('Monthly statements'), findsOneWidget);
    });

    testWidgets('EarningsScreen displays summary cards, 12-month chart, and money tools', (tester) async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _owner, role: Role.vendor);

      await tester.pumpWidget(_app(s, const EarningsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('₹54,000'), findsWidgets);
      expect(find.text('₹8,000 due from Art Crew'), findsOneWidget);
      expect(find.text('₹72,000 coming from 4 bookings'), findsOneWidget);
      expect(find.text('₹1,50,400 paid out (12 payouts)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Last 12 months'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Last 12 months'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Monthly statements'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Monthly statements'), findsOneWidget);
    });

    testWidgets('PartnerTransactionsScreen filters and expands into B1 breakdown', (tester) async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _owner, role: Role.vendor);

      await tester.pumpWidget(_app(s, const PartnerTransactionsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('AC1042 · Aman Gill'), findsOneWidget);
      expect(find.text('₹4,000 from Art Crew + ₹14,000 from client'), findsOneWidget);
      expect(find.text('Paid · UTR HDFCN52026121712345678'), findsOneWidget);

      await tester.tap(find.text('AC1042 · Aman Gill'));
      await tester.pumpAndSettle();
      expect(find.text('Art Crew commission (10%)'), findsOneWidget);
      expect(find.text('Art Crew pays you'), findsOneWidget);
      expect(find.text('Collect from client directly'), findsOneWidget);

      await tester.tap(find.text('Due'));
      await tester.pumpAndSettle();
      expect(api.calls.any((c) => c.contains('payout_status=due')), isTrue);
      expect(find.text('AC1049 · Noor Sandhu'), findsOneWidget);
    });

    testWidgets('PayoutDetailScreen and MonthlyStatementScreen render details and totals', (tester) async {
      final api = FakePaymentsApi();
      final s = _seed(api, user: _owner, role: Role.vendor);

      await tester.pumpWidget(_app(s, const PayoutDetailScreen(payoutId: 'po-12')));
      await tester.pumpAndSettle();
      expect(find.text('₹10,200'), findsOneWidget);
      expect(find.text('HDFCN52026121712345678'), findsOneWidget);
      expect(find.text('AC1042 · Aman Gill'), findsOneWidget);

      await tester.pumpWidget(_app(s, const MonthlyStatementScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Monthly statements'), findsOneWidget);
      expect(find.text('₹31,500'), findsOneWidget);
      expect(find.text('Download PDF'), findsOneWidget);
      expect(find.text('Download Excel'), findsOneWidget);
    });

    test('PushRouter routes payout, payment, payments, and refunds screens', () {
      expect(PushRouter.target({'screen': 'payout', 'payout_id': 'po-12'}, partner: true), isA<PayoutDetailScreen>());
      expect(PushRouter.target({'screen': 'payment', 'payment_id': 'pay-1'}, partner: false), isA<PaymentDetailScreen>());
      expect(PushRouter.target({'screen': 'refunds'}, partner: false), isA<ClientPaymentsScreen>());
    });
  });
}
