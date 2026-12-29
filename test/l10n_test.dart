// Hindi: every line has a translation, nothing sent to the server is
// translated, and a switch changes screens that are already open.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tangoproductions/core/format.dart';
import 'package:tangoproductions/core/l10n.dart';
import 'package:tangoproductions/core/l10n_hi.dart';
import 'package:tangoproductions/data/api/api_client.dart';
import 'package:tangoproductions/data/discovery.dart';
import 'package:tangoproductions/data/gallery.dart';
import 'package:tangoproductions/data/mock_data.dart';
import 'package:tangoproductions/data/models.dart';
import 'package:tangoproductions/data/support.dart';
import 'package:tangoproductions/main.dart';
import 'package:tangoproductions/state/app_state.dart';
import 'package:tangoproductions/widgets/package_widgets.dart';

/// The English of every `tr('…')`, and of every message the app itself puts in
/// an ApiException. The admin screens stay in English.
Map<String, String> _used() {
  final out = <String, String>{};
  final line = RegExp(r"(?:\btr\(\s*|\btrIn\('\w+',\s*|\bmessage:\s*(?:[^',]*(?:\?\?|:)\s*)?)'((?:[^'\\]|\\.)*)'");
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart') || f.path.contains('/admin/') || f.path.contains('/l10n')) continue;
    for (final m in line.allMatches(f.readAsStringSync())) {
      final raw = m[1]!;
      if (raw.contains(RegExp(r'(?<!\\)\$')) || !raw.contains(RegExp('[A-Za-z]{2}'))) continue;
      out[raw.replaceAll(r'\n', '\n').replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!)] = f.path;
    }
  }
  return out;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => DiscoveryStore.debugMemory = {});
  tearDown(() {
    DiscoveryStore.debugMemory = null;
    L10n.code = 'en';
  });

  test('every line in the app has Hindi', () {
    final used = _used();
    expect(used.length, greaterThan(1500), reason: 'the scan found too little to mean anything');
    expect([for (final e in used.entries) if (!hindiText.containsKey(e.key)) '${e.value}: ${e.key}'], isEmpty);
  });

  test('choices that are kept in English have Hindi to show', () {
    expect([for (final s in [...Package.occasions, ...shootTypes]) if (!hindiText.containsKey(s)) s], isEmpty);
  });

  test('Hindi only fills in values the English has', () {
    final slot = RegExp(r'\{\w+\}');
    Set<String> slots(String s) => {for (final m in slot.allMatches(s)) m[0]!};
    expect([for (final e in hindiText.entries) if (!slots(e.key).containsAll(slots(e.value))) e.key], isEmpty);
    // Only plural endings may be dropped.
    expect([
      for (final e in hindiText.entries)
        for (final s in slots(e.key).difference(slots(e.value)))
          if (!e.key.contains(RegExp('[a-z]${RegExp.escape(s)}')) && !e.key.startsWith('{0} {1} taking')) e.key,
    ], isEmpty);
  });

  test('texts, dates and plurals', () {
    expect((tr('Pay {0}', ['₹500']), countLabel(1, 'photo'), countLabel(3, 'photo')), ('Pay ₹500', '1 photo', '3 photos'));
    L10n.code = 'hi';
    expect((tr('Pay {0}', ['₹500']), countLabel(3, 'photo')), ('₹500 दें', '3 फ़ोटो'));
    expect(dateLabel(DateTime(2026, 12, 29)), 'मंगल, 29 दिस');
    expect((tr('Open'), trIn('status', 'Open'), DisputeStatus.open.shortLabel), ('खोलें', 'खुला', 'खुला'));
    expect(tr('Simran Kaur'), 'Simran Kaur');
    expect(const ApiException(status: 0, code: 'NETWORK_ERROR', message: 'No internet connection.').userMessage, 'इंटरनेट कनेक्शन नहीं है।');
  });

  test('a new app state does not keep the last language', () {
    AppState().lang = AppLang.hi;
    expect(L10n.hindi, isTrue);
    AppState();
    expect(L10n.hindi, isFalse);
  });

  testWidgets('a package made in Hindi is saved in English', (t) async {
    t.view.physicalSize = const Size(400, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = AppState()..lang = AppLang.hi;
    Package? saved;
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: TextButton(onPressed: () async => saved = await showPackageEditor(c), child: const Text('go'))),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('मैटरनिटी').first);
    await t.tap(find.text('आधा दिन').first);
    await t.tap(find.text('ड्रोन शॉट').first);
    await t.enterText(find.widgetWithText(TextField, 'पैकेज की कीमत'), '9000');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('पैकेज जोड़ें').last);
    await t.pump(const Duration(seconds: 1));
    expect((saved?.occasion, saved?.duration), ('Maternity', 'Half day'));
    expect(saved?.inclusions, ['Drone shots']);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('switching the language changes the open screen and the system texts', (t) async {
    final s = AppState();
    await t.pumpWidget(ChangeNotifierProvider.value(value: s, child: const ArtCrewApp()));
    // The splash replaces the top page when it ends, so let it go first.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const _Probe()));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Bookings / Cancel'), findsOneWidget);
    s.setPlace(lang: AppLang.hi);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('बुकिंग / रद्द करें'), findsOneWidget);
    s.setPlace(lang: AppLang.en);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Bookings / Cancel'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });
}

class _Probe extends StatelessWidget {
  const _Probe();
  @override
  Widget build(BuildContext context) => Text('${tr('Bookings')} / ${MaterialLocalizations.of(context).cancelButtonLabel}');
}
