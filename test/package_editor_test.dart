import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/widgets/package_widgets.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('saving a package keeps deliverables outside the usual list', (t) async {
    const p = Package(
      id: 'p1',
      name: 'Birthday Bash',
      occasion: 'Birthday',
      price: 5000,
      duration: '4 hours',
      deliverables: [Deliverable(10, 'reels'), Deliverable(80, 'edited photos')],
      inclusions: [],
    );
    Package? saved;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () async => saved = await showPackageEditor(c, existing: p), child: const Text('open')),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Edited photos'), findsOneWidget);
    await t.tap(find.text('Save package'));
    await t.pumpAndSettle();
    expect({for (final d in saved!.deliverables) d.label: d.count}, {'reels': 10, 'edited photos': 80});
    t.takeException(); // fonts aren't bundled in tests
  });
}
