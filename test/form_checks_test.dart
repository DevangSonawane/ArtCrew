import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tangoproductions/core/theme.dart';
import 'package:tangoproductions/widgets/auth_widgets.dart';

Future<void> _host(WidgetTester tester, Widget Function(VoidCallback rebuild) field) => tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: StatefulBuilder(builder: (_, setState) => field(() => setState(() {})))),
    ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('phone drops a pasted country code or 0', (tester) async {
    final c = TextEditingController();
    addTearDown(c.dispose);
    await _host(tester, (r) => PhoneField(controller: c, onChanged: (_) => r()));
    for (final typed in ['+91 98765 43210', '919876543210', '09876543210', '9876543210']) {
      await tester.enterText(find.byType(TextField), typed);
      expect(c.text, '9876543210', reason: typed);
    }
    // A number that itself starts with 91 is left alone.
    await tester.enterText(find.byType(TextField), '9198765432');
    expect(c.text, '9198765432');
  });

  testWidgets('any phone and password is accepted; server errors get a red outline', (tester) async {
    final phone = TextEditingController();
    final pw = TextEditingController();
    addTearDown(phone.dispose);
    addTearDown(pw.dispose);
    await _host(tester, (r) => Column(children: [
          PhoneField(controller: phone, onChanged: (_) => r()),
          PasswordField(controller: pw, onChanged: (_) => r()),
        ]));
    await tester.enterText(find.byType(TextField).first, '1234567890');
    await tester.enterText(find.byType(TextField).last, '1');
    await tester.pumpAndSettle();
    for (final d in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(d.decoration!.errorText, isNull);
    }
    final theme = Theme.of(tester.element(find.byType(TextField).first)).inputDecorationTheme;
    expect(theme.errorBorder!.borderSide.color, AppColors.danger);
  });
}
