// Renders every screen on a small phone (320 x 640) and fails on layout
// overflow, so "RenderFlex overflowed" bugs are caught before a device run.
// The app state is seeded locally; network calls fail quietly in tests.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/format.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/discovery.dart';
import 'package:tangoproductions/data/kyc.dart';
import 'package:tangoproductions/data/mock_data.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/admin/admin_kyc_screens.dart';
import 'package:tangoproductions/screens/auth/auth_screen.dart';
import 'package:tangoproductions/screens/auth/creator_signup_screen.dart';
import 'package:tangoproductions/screens/auth/welcome_widgets.dart';
import 'package:tangoproductions/screens/customer/booking_flow_screen.dart';
import 'package:tangoproductions/screens/customer/booking_success_screen.dart';
import 'package:tangoproductions/screens/customer/customer_shell.dart';
import 'package:tangoproductions/screens/customer/vendor_detail_screen.dart';
import 'package:tangoproductions/screens/shared/account_screens.dart';
import 'package:tangoproductions/screens/shared/booking_detail_screen.dart';
import 'package:tangoproductions/screens/shared/booking_sheets.dart';
import 'package:tangoproductions/screens/shared/chat_list_screen.dart';
import 'package:tangoproductions/screens/shared/my_bookings_screen.dart';
import 'package:tangoproductions/screens/shared/notifications_screen.dart';
import 'package:tangoproductions/screens/shared/profile_screen.dart';
import 'package:tangoproductions/screens/vendor/calendar_screen.dart';
import 'package:tangoproductions/screens/vendor/earnings_screen.dart';
import 'package:tangoproductions/screens/vendor/kyc_screen.dart';
import 'package:tangoproductions/screens/vendor/packages_screen.dart';
import 'package:tangoproductions/screens/vendor/vendor_shell.dart';
import 'package:tangoproductions/state/app_state.dart';

const _size = Size(320, 640);

AppUser _user(String role) => AppUser(
      id: 'u1',
      name: 'Simran Kaur Gill',
      email: 'simran.kaur.gill@example.com',
      phone: '+919876543210',
      role: role,
      area: 'Sarabha Nagar',
      phoneVerified: true,
    );

/// One booking per status, with long names and every button on.
List<Booking> _bookings({bool hourly = false}) => [
      for (final st in BookingStatus.values)
        Booking(
          id: st.name,
          code: 'AC1042',
          status: st,
          shootType: 'Pre-wedding',
          partnerId: mockVendors.first.id,
          partnerName: 'Focus Wedding Photographers Ludhiana',
          clientName: 'Simran Kaur Gill Dhaliwal',
          packageName: hourly ? null : 'Complete Wedding Functions Package',
          dates: [for (var i = 0; i < (hourly ? 1 : 3); i++) dayOnly(DateTime.now()).add(Duration(days: i))],
          startHour: hourly ? 11 : null,
          hours: hourly ? 3 : null,
          location: 'Rakh Bagh main gate, Civil Lines, Ludhiana, Punjab 141001',
          notes: 'Cake cutting at 7 pm',
          items: const [BookingItem(kind: 'event', name: 'Haldi and Mehendi evening', unitPrice: 150000, quantity: 2, amount: 300000)],
          total: 1250000,
          advance: 375000,
          balance: 875000,
          refundAmount: st == BookingStatus.cancelled ? 375000 : 0,
          holdExpiresAt: DateTime.now().add(const Duration(minutes: 9)),
          respondBy: DateTime.now().add(const Duration(hours: 20)),
          paidAt: DateTime.now(),
          cancelledBy: 'partner',
          cancelReason: 'Equipment trouble on the day of the shoot',
          actions: const BookingActions(pay: true, cancel: true, reschedule: true, accept: true, decline: true, invoice: true),
          earnings: const BookingEarnings(commissionPercent: 10, commission: 125000, payoutFromPlatform: 250000, balanceToCollect: 875000),
        ),
    ];

AppState _customer() => AppState()
  ..debugSeed(
    user: _user('customer'),
    role: Role.customer,
    vendors: mockVendors,
    packages: seedPackages(),
    bookings: _bookings(),
  );

AppState _partner(VendorType t, PartnerStatus status) {
  final v = mockVendors.firstWhere((v) => v.type == t);
  return AppState()
    ..debugSeed(
      user: _user('vendor_owner'),
      role: Role.vendor,
      myVendor: v,
      myPackages: seedPackages()[v.id] ?? const [],
      status: status,
      blocks: {dayOnly(DateTime.now().add(const Duration(days: 2))): 'Family function'},
      bookings: _bookings(hourly: t == VendorType.studio),
    );
}

/// The language the screens are drawn in; every screen is checked in each.
var _lang = AppLang.en;

Future<void> _render(WidgetTester tester, AppState state, Widget screen, String name,
    {Future<void> Function()? interact}) async {
  state.lang = _lang;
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
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: state,
    child: MaterialApp(theme: buildTheme(), home: screen),
  ));
  await tester.pump(const Duration(seconds: 3));
  if (interact != null) await interact();
  await tester.pumpWidget(const SizedBox()); // dispose timers / animations
  await tester.pump(const Duration(seconds: 6));
  FlutterError.onError = previous;
  expect(overflows, isEmpty, reason: overflows.join('\n'));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    AppColors.dark = false;
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.views.first.physicalSize = _size * 3;
    binding.platformDispatcher.views.first.devicePixelRatio = 3;
  });

  tearDownAll(() => AppState().lang = AppLang.en);

  for (final l in AppLang.values) {
    group(l.english, () {
      setUp(() => _lang = l);
      _screens();
    });
  }
}

void _screens() {
  for (final dark in [false, true]) {
    testWidgets('auth screens ${dark ? 'dark' : 'light'}', (tester) async {
      final s = AppState();
      AppColors.dark = dark;
      await _render(tester, s, const AuthScreen(), 'Welcome');
      await _render(tester, s, const LoginScreen(role: Role.customer), 'Login');
      await _render(tester, s, const LoginScreen(role: Role.vendor, partner: VendorType.studio), 'Partner login');
      await _render(tester, s, const ForgotPasswordScreen(), 'Forgot password');
      await _render(tester, s, const UserSignupFlow(), 'User signup');
      await _render(tester, s, const PartnerAuthScreen(), 'Partner auth');
      await _render(tester, s, const SignupRoleScreen(), 'Signup role');
      await _render(tester, s, const SignupRoleScreen(partner: true), 'Signup role (partner)');
      for (final j in Joiner.values) {
        await _render(tester, s, SignupMethodScreen(joiner: j), 'Signup method ${j.name}');
      }
      for (final t in VendorType.values) {
        await _render(tester, s, CreatorSignupScreen(type: t), 'Signup ${t.name}');
      }
    });
  }

  testWidgets('customer screens', (tester) async {
    final s = _customer();
    AppColors.dark = false;
    await _render(tester, s, const CustomerShell(), 'Customer home');
    await _render(tester, s, const MyBookingsScreen(showBack: true), 'My bookings');
    await _render(tester, s, const ChatListScreen(showBack: true), 'Chats');
    await _render(tester, s, const NotificationsScreen(), 'Notifications');
    await _render(tester, s, const Scaffold(body: ProfileScreen()), 'Profile');
    await _render(tester, s, const EditProfileScreen(), 'Edit profile');
    await _render(tester, s, const ChangePhoneScreen(), 'Change phone');
    await _render(tester, s, const SecurityScreen(), 'Security');
    await _render(tester, s, const ChangePasswordScreen(), 'Change password');
    await _render(tester, s, const AddressesScreen(), 'Addresses');
    await _render(tester, s, const PreferencesScreen(), 'Preferences');
    await _render(tester, s, const SavedPartnersScreen(), 'Saved');
    for (final v in mockVendors) {
      await _render(tester, s, VendorDetailScreen(vendor: v), 'Vendor ${v.name}');
      await _render(tester, s, BookingFlowScreen(vendor: v), 'Book ${v.name}');
    }
    for (final b in s.myBookings) {
      await _render(tester, s, BookingDetailScreen(bookingId: b.id), 'Booking ${b.status.name}');
    }
    final b = s.myBookings.first;
    await _render(tester, s, BookingSuccessScreen(booking: b), 'Request sent');
    for (final (name, open) in <(String, void Function(BuildContext))>[
      ('Reschedule', (c) => showRescheduleSheet(c, b)),
      ('Review', (c) => showReviewSheet(c, b)),
      ('Cancel', (c) => askReason(c, title: 'Cancel this booking?', body: 'You\'ll get money back.', confirm: 'Cancel booking')),
    ]) {
      await _render(tester, s, Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => open(c), child: const Text('open')))), name,
          interact: () async {
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(seconds: 1));
      });
    }
  });

  for (final t in VendorType.values) {
    for (final status in PartnerStatus.values) {
      testWidgets('partner screens ${t.name} ${status.name}', (tester) async {
        final s = _partner(t, status);
        AppColors.dark = t == VendorType.studio;
        await _render(tester, s, const VendorShell(), 'Dashboard');
        if (status != PartnerStatus.draft) return;
        await _render(tester, s, const Scaffold(body: CalendarScreen()), 'Calendar');
        await _render(tester, s, const Scaffold(body: ProfileScreen()), 'Partner profile');
        await _render(tester, s, const PackagesScreen(), 'Packages');
        await _render(tester, s, const EarningsScreen(), 'Earnings');
        await _render(tester, s, const MyBookingsScreen(showBack: true), 'Partner bookings');
        for (final b in s.myBookings) {
          await _render(tester, s, BookingDetailScreen(bookingId: b.id), 'Partner booking ${b.status.name}');
        }
        await _render(tester, s, VendorDetailScreen(vendor: s.myVendorProfile), 'Own preview');
        for (final step in ['work', 'pricing', 'availability', 'review']) {
          await _render(tester, s, CreatorSignupScreen(startAt: step), 'Edit $step');
        }
      });
    }
  }

  for (final k in KycState.values) {
    testWidgets('KYC screens ${k.name}', (tester) async {
      final s = _partner(VendorType.studio, PartnerStatus.pendingKyc);
      AppColors.dark = k == KycState.rejected;
      s.debugSeed(
        user: _user('vendor_owner'),
        role: Role.vendor,
        myVendor: s.myVendor,
        status: PartnerStatus.pendingKyc,
        kyc: k == KycState.notSubmitted
            ? KycStatus.none
            : KycStatus(
                status: k,
                canSubmit: k == KycState.rejected,
                rejectionReason: k == KycState.rejected ? 'PAN photo is blurry. Please upload a clear scan of the full card.' : null,
                submittedAt: DateTime.now(),
                details: const KycDetails(
                  legalName: 'Simran Kaur Gill Dhaliwal',
                  aadhaar: 'XXXX XXXX 0124',
                  pan: 'XXXXXX234F',
                  gstin: '03ABCPS1234F1Z5',
                  bankAccountName: 'Simran Kaur Gill Dhaliwal',
                  bankAccount: 'XXXXXXXX6789',
                  bankIfsc: 'HDFC0001234',
                ),
                documents: [
                  for (final t in KycDocType.values)
                    KycDocument(type: t, docType: t.api, label: t.label, contentType: 'application/pdf', uploadedAt: DateTime.now()),
                ],
              ),
      );
      await _render(tester, s, const KycScreen(), 'KYC ${k.name}');
      await _render(tester, s, const VendorShell(), 'Dashboard KYC ${k.name}');
      if (k == KycState.notSubmitted) {
        await _render(tester, s, const KycFormScreen(), 'KYC form');
        await _render(tester, s, const CreatorSignupScreen(startAt: 'kyc'), 'Sign-up KYC step');
      }
    });
  }

  testWidgets('admin KYC queue', (tester) async {
    final s = AppState()..debugSeed(user: _user('admin'), role: Role.customer);
    await _render(tester, s, const AdminShell(), 'Admin queue');
    await _render(tester, s, const AdminKycDetailScreen(id: 'k1'), 'Admin detail');
  });
}
