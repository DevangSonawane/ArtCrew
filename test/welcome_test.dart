import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/screens/auth/auth_screen.dart';
import 'package:tangoproductions/screens/auth/creator_signup_screen.dart';
import 'package:tangoproductions/state/app_state.dart';

import 'fake_set5_api.dart';

Widget _app(AppState state, Widget home) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(key: UniqueKey(), theme: buildTheme(), home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  FlutterSecureStorage.setMockInitialValues({});

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.views.first.physicalSize = const Size(390, 844) * 3;
    binding.platformDispatcher.views.first.devicePixelRatio = 3;
    ApiClient.instance.httpClient = FakeSet5Api().client;
  });

  testWidgets('create account: get booked → studio → email opens the studio signup', (tester) async {
    await tester.pumpWidget(_app(AppState(), const AuthScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.byType(SignupRoleScreen), findsOneWidget);

    // Continue waits for a choice; partner types appear only after "Join as a partner".
    expect(find.text('Studio'), findsNothing);
    await tester.tap(find.text('Join as a partner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(SignupMethodScreen), findsNothing);

    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('List your studio'), findsOneWidget);

    await tester.tap(find.text('Continue with email or mobile'));
    await tester.pumpAndSettle();
    expect(tester.widget<CreatorSignupScreen>(find.byType(CreatorSignupScreen)).type, VendorType.studio);
  });

  testWidgets('create account: book a shoot → email opens the client signup', (tester) async {
    await tester.pumpWidget(_app(AppState(), const SignupRoleScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Book a shoot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with email or mobile'));
    await tester.pumpAndSettle();
    expect(find.byType(UserSignupFlow), findsOneWidget);
  });

  testWidgets('one log in for everyone; Google and Apple say not connected', (tester) async {
    await tester.pumpWidget(_app(AppState(), const AuthScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(find.textContaining('Google sign-in isn\'t connected yet'), findsOneWidget);

    await tester.tap(find.text('Continue with Apple'));
    await tester.pump();
    expect(find.textContaining('Apple sign-in isn\'t connected yet'), findsOneWidget);
  });
}
